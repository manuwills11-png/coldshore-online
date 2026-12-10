extends SceneTree
func _init():
	for f in ["res://scripts/fx.gd", "res://scripts/zombie.gd", "res://scripts/player.gd", "res://scripts/explosive.gd", "res://scripts/hud.gd", "res://scripts/world_builder.gd", "res://scripts/game.gd", "res://scripts/net.gd", "res://scripts/remote_player.gd", "res://scripts/menu.gd"]:
		var s = load(f)
		print("LOAD ", f, " ", s != null and s.can_instantiate())
	quit()
