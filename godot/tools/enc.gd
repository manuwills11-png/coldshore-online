extends SceneTree
func _init():
	print("ENC base1=", Terrain3DUtil.enc_base(1), " ov1=", Terrain3DUtil.enc_overlay(1), " blend255=", Terrain3DUtil.enc_blend(255), " auto=", Terrain3DUtil.enc_auto(true), " nav=", Terrain3DUtil.enc_nav(true), " uvs=", Terrain3DUtil.enc_uv_scale(1), " hole=", Terrain3DUtil.enc_hole(true))
	quit()
