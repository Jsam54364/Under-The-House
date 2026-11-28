class_name MaterialLib
extends RefCounted
## Turns the material names baked into the .glb models into PS1 ShaderMaterials.
## The model's material name picks the texture (assets/textures/<name>.png) and any
## per-material settings below. Materials are cached and shared, so animating one
## (e.g. a marquee pulse) affects every surface that uses it.

const PS1_SHADER := preload("res://shaders/ps1.gdshader")
const CRT_SHADER := preload("res://shaders/crt_screen.gdshader")
const STATIC_SHADER := preload("res://shaders/tv_static.gdshader")
const TEX_DIR := "res://assets/textures/"

## Optional settings per material name:
##   tex: texture name if different from the material name
##   tint: Color multiplier, emission: Color, energy: float, tex_emission: float
##   affine: float (0 = no warping, for text/signs), alpha_cut: bool, ao: float
const SPECS := {
	"tile_floor": {"affine": 1.0},
	"tile_wall": {},
	"plaster": {},
	"concrete": {"tint": Color(0.8, 0.8, 0.8)},
	"brass": {"tint": Color(1.1, 1.05, 0.95)},
	"chrome": {"tint": Color(1.15, 1.15, 1.15)},
	"marquee_slots": {"tex_emission": 0.85, "affine": 0.0, "ao": 0.0},
	"marquee_blackjack": {"tex_emission": 0.35, "affine": 0.0, "ao": 0.0},
	"marquee_roulette": {"tex_emission": 0.35, "affine": 0.0, "ao": 0.0},
	"marquee_poker": {"tex_emission": 0.35, "affine": 0.0, "ao": 0.0},
	"plate_house": {"affine": 0.0},
	"roulette_layout": {"affine": 0.3, "ao": 0.15},
	"felt_green": {"ao": 0.15, "tint": Color(1.15, 1.2, 1.15)},
	"dealer_face": {"affine": 0.0},
	"door_metal": {"affine": 0.5},
	"sign_out_of_order": {"alpha_cut": true, "affine": 0.0},
	"poster_casino": {"alpha_cut": true, "affine": 0.0},
	"sign_exit": {"tex_emission": 0.6, "affine": 0.0},
	"eye_glow": {"tex": "eye_red", "alpha_cut": true, "tex_emission": 1.2, "affine": 0.0, "ao": 0.0},
	"bulb": {"tex": "white", "tint": Color(1.0, 0.85, 0.6), "emission": Color(1.0, 0.72, 0.4), "energy": 2.2, "ao": 0.0},
	"fluoro": {"tex": "white", "tint": Color(0.8, 0.95, 1.0), "emission": Color(0.75, 0.95, 1.0), "energy": 1.8, "ao": 0.0},
	"beacon": {"tex": "white", "tint": Color(0.5, 0.06, 0.05), "emission": Color(1.0, 0.12, 0.06), "energy": 0.25, "ao": 0.0},
	"glass_dark": {"tint": Color(0.9, 1.0, 0.95)},
	"coin": {"affine": 0.0, "tint": Color(1.25, 1.15, 0.95), "emission": Color(0.3, 0.22, 0.08), "energy": 0.5},
	"black": {},
	"label_minus": {"affine": 0.0, "alpha_cut": true},
	"label_plus": {"affine": 0.0, "alpha_cut": true},
	"label_max": {"affine": 0.0, "alpha_cut": true},
	"key_all": {"affine": 0.0},
	"btn_spin": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_bet_up": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_bet_down": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_max": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_deposit": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_half": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_pay": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"hazard": {"affine": 0.3},
	"key_half": {"affine": 0.0},
	"key_pay": {"affine": 0.0},
	"clock_face": {"affine": 0.0, "alpha_cut": true},
	"cards": {"affine": 0.0},
	"newspaper": {"affine": 0.0},
	"cobweb": {"affine": 0.0, "alpha_cut": true, "ao": 0.0, "tint": Color(0.75, 0.75, 0.72)},
	"stain_wall": {"alpha_cut": true, "affine": 0.0},
	"stain_rust": {"alpha_cut": true, "affine": 0.0},
	"puddle": {"alpha_cut": true, "affine": 0.0, "emission": Color(0.05, 0.07, 0.08), "energy": 0.3},
	"scratch_tally": {"alpha_cut": true, "affine": 0.0},
	"poster_missing": {"alpha_cut": true, "affine": 0.0},
	"glass_green": {"emission": Color(0.04, 0.1, 0.05), "energy": 0.4},
	"glass_brown": {"emission": Color(0.1, 0.06, 0.02), "energy": 0.4},
	"btn_full": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_short": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_buy": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"btn_reroll": {"affine": 0.0, "tint": Color(1.15, 1.1, 1.1)},
	"charms": {"alpha_cut": true, "affine": 0.0, "ao": 0.0, "tint": Color(1.2, 1.15, 1.1)},
	"charm_edge": {"tex": "charms", "affine": 0.0, "ao": 0.0, "tint": Color(0.85, 0.8, 0.78)},
	"marquee_shop": {"tex_emission": 0.6, "affine": 0.0, "ao": 0.0},
	"price_card": {"affine": 0.0},
	"velvet": {"ao": 0.4},
	"sign_no_refunds": {"alpha_cut": true, "affine": 0.0},
	"neon": {"tex": "white", "tint": Color(1.0, 0.35, 0.65), "emission": Color(1.0, 0.25, 0.6), "energy": 2.2, "ao": 0.0},
}

static var _cache: Dictionary = {}


static func get_material(mat_name: String) -> ShaderMaterial:
	if _cache.has(mat_name):
		return _cache[mat_name]
	if mat_name == "tv_static":
		var st := ShaderMaterial.new()
		st.shader = STATIC_SHADER
		st.resource_name = mat_name
		_cache[mat_name] = st
		return st
	var spec: Dictionary = SPECS.get(mat_name, {})
	var tex_name: String = spec.get("tex", mat_name)
	var path := TEX_DIR + tex_name + ".png"
	var mat := ShaderMaterial.new()
	mat.shader = PS1_SHADER
	if ResourceLoader.exists(path):
		mat.set_shader_parameter("albedo_tex", load(path))
	else:
		mat.set_shader_parameter("albedo_tex", load(TEX_DIR + "white.png"))
		if mat_name != "":
			push_warning("MaterialLib: no texture for material '%s'" % mat_name)
	mat.set_shader_parameter("tint", spec.get("tint", Color.WHITE))
	mat.set_shader_parameter("emission_color", spec.get("emission", Color.BLACK))
	mat.set_shader_parameter("emission_energy", spec.get("energy", 0.0))
	mat.set_shader_parameter("tex_emission", spec.get("tex_emission", 0.0))
	mat.set_shader_parameter("affine_amount", spec.get("affine", 1.0))
	mat.set_shader_parameter("alpha_cut", spec.get("alpha_cut", false))
	mat.set_shader_parameter("ao_strength", spec.get("ao", 1.0))
	mat.resource_name = mat_name
	_cache[mat_name] = mat
	return mat


static func make_screen_material(tex: Texture2D, tex_size: Vector2, tint := Color.WHITE) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = CRT_SHADER
	mat.set_shader_parameter("screen_tex", tex)
	mat.set_shader_parameter("tex_size", tex_size)
	mat.set_shader_parameter("tint", Color(tint.r, tint.g, tint.b))
	return mat


## Replace every imported material under `root` with its PS1 version.
## Surfaces whose material name starts with "screen_" are returned so the owner can
## give them a live CRT material; until then they show dark glass.
static func apply(root: Node) -> Dictionary:
	var screens := {}
	for node in _all_meshes(root):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var mat_name := src.resource_name if src != null else ""
			if mat_name.begins_with("screen_"):
				screens[mat_name] = {"mesh": mi, "surface": i}
				mi.set_surface_override_material(i, get_material("glass_dark"))
			else:
				mi.set_surface_override_material(i, get_material(mat_name))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return screens


static func _all_meshes(root: Node) -> Array:
	var out := []
	if root is MeshInstance3D:
		out.append(root)
	for c in root.get_children():
		out.append_array(_all_meshes(c))
	return out
