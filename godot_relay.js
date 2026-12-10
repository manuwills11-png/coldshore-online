// Relay for the Godot build's co-op (connects on /godot). The game logic lives in the clients: one player in each room is the
// host and simulates the zombies; the server only keeps rooms, picks (and re-picks) the host, syncs clocks and forwards messages.
//
// client -> server
//   {t:'hello', name, look}         -> {t:'welcome', id}
//   {t:'create'}                    -> {t:'room', code, host, me, peers:[{id,name,look}]}
//   {t:'join', code}                -> same, or {t:'err', m}
//   {t:'leave'}
//   {t:'clk', c}                    -> {t:'clk', c, s}            clock sync (c = client ms, s = server ms)
//   {t:'b', d}                      -> others get {t:'m', f:id, d}  broadcast
//   {t:'h', d}                      -> host gets {t:'m', f:id, d}
//   {t:'to', id, d}                 -> that player gets {t:'m', f:id, d}
// server -> client: also {t:'peer+', id, name, look}, {t:'peer-', id}, {t:'host', id}
const MAX = 6;
const rooms = new Map();          // code -> {code, host, players: Map<id, p>}
let nextId = 1;

function code4() {
  const A = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  for (;;) { let c = ''; for (let i = 0; i < 4; i++) c += A[Math.floor(Math.random() * A.length)]; if (!rooms.has(c)) return c; }
}
function send(p, o) { if (p.ws.readyState === 1 && p.ws.bufferedAmount < 512 * 1024) p.ws.send(typeof o === 'string' ? o : JSON.stringify(o)); }
function info(p) { return { id: p.id, name: p.name, look: p.look }; }

function enter(p, room) {
  leave(p);
  if (room.players.size >= MAX) return send(p, { t: 'err', m: 'That room is full (' + MAX + ' players).' });
  for (const q of room.players.values()) send(q, { t: 'peer+', ...info(p) });
  room.players.set(p.id, p); p.room = room;
  if (!room.host || !room.players.has(room.host)) room.host = p.id;
  send(p, { t: 'room', code: room.code, host: room.host, me: p.id, peers: [...room.players.values()].filter(q => q !== p).map(info) });
}
function leave(p) {
  const room = p.room; if (!room) return;
  room.players.delete(p.id); p.room = null;
  for (const q of room.players.values()) send(q, { t: 'peer-', id: p.id });
  if (!room.players.size) { rooms.delete(room.code); return; }
  if (room.host === p.id) {        // host migration: the longest-connected player takes over the zombies
    room.host = [...room.players.values()].sort((a, b) => a.since - b.since)[0].id;
    for (const q of room.players.values()) send(q, { t: 'host', id: room.host });
  }
}

function attach(ws) {
  const p = { ws, id: nextId++, name: 'Survivor', look: 'PM1', room: null, since: Date.now(), n: 0, nt: Date.now() };
  ws.on('message', raw => {
    const t0 = Date.now(); if (t0 - p.nt > 1000) { p.nt = t0; p.n = 0; } if (++p.n > 300) return;   // flood guard
    let m; try { m = JSON.parse(raw); } catch (e) { return; }
    const room = p.room;
    switch (m.t) {
      case 'hello':
        p.name = String(m.name || 'Survivor').replace(/[^\w .'-]/g, '').slice(0, 20) || 'Survivor';
        p.look = /^P[MF][12]$/.test(m.look) ? m.look : 'PM1';
        return send(p, { t: 'welcome', id: p.id });
      case 'create': { const room = { code: code4(), host: null, players: new Map() }; rooms.set(room.code, room); return enter(p, room); }
      case 'join': { const r = rooms.get(String(m.code || '').toUpperCase().trim()); if (!r) return send(p, { t: 'err', m: 'No room with that code.' }); return enter(p, r); }
      case 'leave': leave(p); return send(p, { t: 'left' });
      case 'clk': return send(p, { t: 'clk', c: m.c, s: Date.now() });
      case 'b': if (room) { const o = JSON.stringify({ t: 'm', f: p.id, d: m.d }); for (const q of room.players.values()) if (q !== p) send(q, o); } return;
      case 'h': if (room) { const h = room.players.get(room.host); if (h && h !== p) send(h, { t: 'm', f: p.id, d: m.d }); } return;
      case 'to': if (room) { const q = room.players.get(m.id | 0); if (q) send(q, { t: 'm', f: p.id, d: m.d }); } return;
    }
  });
  ws.on('close', () => leave(p));
}

module.exports = { attach, rooms };
