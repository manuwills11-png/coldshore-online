extends Node
## Co-op connection (autoload "Net"). Talks to the relay on the ColdShore server (/godot): rooms by 4-letter code,
## one host per room (simulates the zombies, re-picked by the server if the host leaves), clock sync, and three ways to
## send: to everyone (b), to the host (h), to one player (to). Messages are small JSON dictionaries with a "k" kind.

signal status(text: String)
signal room_joined(code: String)
signal room_failed(why: String)
signal peer_joined(id: int, pname: String, look: String)
signal peer_left(id: int)
signal host_changed(id: int)
signal message(from: int, d: Dictionary)

const DEFAULT_URL := "wss://coldshore-online.onrender.com/godot"

var url := DEFAULT_URL
var ws := WebSocketPeer.new()
var my_id := 0
var host_id := 0
var code := ""
var peers := {}            # id -> {name, look}
var my_name := "Survivor"
var my_look := "PM1"
var clock_off := 0.0       # server ms - local ms, from the fastest round trip seen
var best_rtt := 1e9
var rtt := 0.0
var _want := ""            # "create" or "join:CODE" once connected
var _clk_t := 0.0
var _state := WebSocketPeer.STATE_CLOSED
var connecting := false

func online() -> bool: return code != ""
func is_host() -> bool: return not online() or my_id == host_id
func server_ms() -> float: return Time.get_ticks_msec() + clock_off

func start(action: String) -> void:
	## action: "create" or "join:CODE"
	_want = action; connecting = true
	ws = WebSocketPeer.new(); ws.inbound_buffer_size = 1 << 20; ws.outbound_buffer_size = 1 << 20
	var err := ws.connect_to_url(url)
	if err != OK:
		connecting = false; room_failed.emit("Couldn't reach the server (%s)." % error_string(err)); return
	status.emit("Connecting… (a sleeping server can take up to a minute to wake)")

func leave() -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN: _raw({"t": "leave"})
	ws.close(); code = ""; peers.clear(); host_id = 0

func send_all(d: Dictionary) -> void: if online(): _raw({"t": "b", "d": d})
func send_host(d: Dictionary) -> void: if online() and not is_host(): _raw({"t": "h", "d": d})
func send_to(id: int, d: Dictionary) -> void: if online(): _raw({"t": "to", "id": id, "d": d})

func _raw(o: Dictionary) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN: ws.send_text(JSON.stringify(o))

func _process(dt: float) -> void:
	ws.poll()
	var st := ws.get_ready_state()
	if st != _state:
		_state = st
		if st == WebSocketPeer.STATE_OPEN:
			_raw({"t": "hello", "name": my_name, "look": my_look})
			for i in 3: _raw({"t": "clk", "c": Time.get_ticks_msec()})
			if _want == "create": _raw({"t": "create"})
			elif _want.begins_with("join:"): _raw({"t": "join", "code": _want.substr(5)})
		elif st == WebSocketPeer.STATE_CLOSED:
			if connecting: room_failed.emit("Couldn't reach the server.")
			elif online(): status.emit("Disconnected from the server.")
			connecting = false; code = ""
	if st != WebSocketPeer.STATE_OPEN: return
	_clk_t -= dt
	if _clk_t <= 0:
		_clk_t = 2.0 if best_rtt > 400 else 6.0
		_raw({"t": "clk", "c": Time.get_ticks_msec()})
	while ws.get_available_packet_count() > 0:
		var m = JSON.parse_string(ws.get_packet().get_string_from_utf8())
		if typeof(m) != TYPE_DICTIONARY: continue
		match m.t:
			"welcome": my_id = int(m.id)
			"room":
				code = m.code; host_id = int(m.host); my_id = int(m.me); connecting = false
				peers.clear()
				for p in m.peers: peers[int(p.id)] = {"name": p.name, "look": p.look}
				room_joined.emit(code)
				for id in peers: peer_joined.emit(id, peers[id].name, peers[id].look)
			"err":
				if connecting: connecting = false; room_failed.emit(m.m)
				else: status.emit(m.m)
			"peer+":
				peers[int(m.id)] = {"name": m.name, "look": m.look}; peer_joined.emit(int(m.id), m.name, m.look)
				status.emit("%s joined" % m.name)
			"peer-":
				var nm: String = peers.get(int(m.id), {}).get("name", "Someone")
				peers.erase(int(m.id)); peer_left.emit(int(m.id)); status.emit("%s left" % nm)
			"host":
				host_id = int(m.id); host_changed.emit(host_id)
				status.emit("You're hosting the zombies now." if host_id == my_id else "%s is hosting the zombies now." % peers.get(host_id, {}).get("name", "Someone"))
			"clk":
				var now := float(Time.get_ticks_msec()); var r: float = now - float(m.c)
				rtt = r
				if r < best_rtt + 15:       # trust the fastest round trips
					best_rtt = minf(best_rtt, r); clock_off = float(m.s) + r * 0.5 - now
			"m":
				message.emit(int(m.f), m.d)
