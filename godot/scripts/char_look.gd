extends RefCounted
## Material pass for MPFB (MakeHuman) characters. Their GLBs export every material as alpha-blended with no detail maps;
## this makes skin, cloth, eyes and teeth opaque, hair cards alpha-hashed, gives skin subsurface scattering and a pore-level
## detail normal, and applies the character's wardrobe tints.
const PORES := preload("res://assets/tex/skin_pores_n.png")
static var _white: ImageTexture
static func _white_tex() -> ImageTexture:
	if _white == null:
		var im := Image.create(4, 4, false, Image.FORMAT_RGB8); im.fill(Color.WHITE); _white = ImageTexture.create_from_image(im)
	return _white

static func dress(model: Node, tints := {}) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		for i in m3.mesh.get_surface_count():
			var src := m3.get_active_material(i)
			if not (src is StandardMaterial3D): continue
			var m: StandardMaterial3D = (src as StandardMaterial3D).duplicate()
			var nm := (String(m.resource_name) + " " + String(m3.name)).to_lower()
			m.cull_mode = BaseMaterial3D.CULL_BACK
			if nm.contains("hair") or nm.contains("brow") or nm.contains("lash"):
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; m.alpha_scissor_threshold = 0.5 if nm.contains("hair") else 0.15
				m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE
				m.cull_mode = BaseMaterial3D.CULL_BACK if nm.contains("hair") else BaseMaterial3D.CULL_DISABLED; m.roughness = 0.55; m.metallic = 0.0
				m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX; m.metallic_specular = 0.35
				if nm.contains("hair") and tints.has("hair"): m.albedo_color = tints.hair
				if nm.contains("brow") and tints.has("hair"): m.albedo_color = (tints.hair as Color).darkened(0.15)
			else:
				m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
				if nm.contains("body") or nm.contains("base"):
					m.roughness = 0.58; m.metallic = 0.0; m.metallic_specular = 0.45
					m.subsurf_scatter_enabled = true; m.subsurf_scatter_strength = 0.32; m.subsurf_scatter_skin_mode = true
					m.detail_enabled = true; m.detail_normal = PORES; m.detail_albedo = _white_tex(); m.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL; m.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
					m.uv2_scale = Vector3(18, 18, 1)
					m.rim_enabled = true; m.rim = 0.12; m.rim_tint = 0.6
				elif nm.contains("eye") and not nm.contains("brow"):
					m.roughness = 0.08; m.metallic_specular = 0.9; m.clearcoat_enabled = true; m.clearcoat = 1.0; m.clearcoat_roughness = 0.02
				elif nm.contains("teeth") or nm.contains("tongue"):
					m.roughness = 0.35; m.albedo_color = Color(0.85, 0.82, 0.78) if nm.contains("teeth") else m.albedo_color
				else:
					m.roughness = 0.88; m.metallic = 0.0
					for k in tints:
						if k != "hair" and nm.contains(String(k)): m.albedo_color = tints[k]
			m3.set_surface_override_material(i, m)
