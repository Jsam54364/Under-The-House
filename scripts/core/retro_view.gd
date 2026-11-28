class_name RetroView
extends Control
## Renders the 3D world into a low-res SubViewport and upscales it by a whole number with
## nearest sampling, through the post shader (15-bit colour, dither grain, vignette,
## scanlines). The scale is picked from the physical window height so every low-res
## pixel maps to an exact block of screen pixels.
##   CRISP   ~540 lines (default): pixel textures, readable text, like CloverPit
##   CLASSIC ~360 lines
##   CHUNKY  ~240 lines: full PS1
## Vertex wobble snaps to its own coarser grid so it stays PS1-ish at any resolution.

const PIXEL_MODES := [540.0, 360.0, 240.0]
const PIXEL_NAMES := ["CRISP", "CLASSIC", "CHUNKY"]
var target_height := 540.0
var wobble := 1.0
const POST_SHADER := preload("res://shaders/post_retro.gdshader")

var viewport: SubViewport
var display: TextureRect
var post: ShaderMaterial
var world_root: Node3D
var pixel_scale := 3

var _flash := 0.0
var _chroma := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.name = "World"
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_debanding = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.audio_listener_enable_3d = true
	viewport.positional_shadow_atlas_size = 256
	add_child(viewport)
	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	viewport.add_child(world_root)

	display = TextureRect.new()
	display.name = "Display"
	display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	display.stretch_mode = TextureRect.STRETCH_SCALE
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.texture = viewport.get_texture()
	post = ShaderMaterial.new()
	post.shader = POST_SHADER
	display.material = post
	add_child(display)

	get_window().size_changed.connect(_resize)
	_resize()


func _resize() -> void:
	var win := Vector2(get_window().size)
	if win.y < 1.0:
		return
	pixel_scale = maxi(1, int(round(win.y / target_height)))
	var size := Vector2i(int(ceil(win.x / pixel_scale)), int(ceil(win.y / pixel_scale)))
	viewport.size = size
	post.set_shader_parameter("low_res", Vector2(size))
	_apply_snap()


## Vertices snap to a ~300-line grid when wobble is on, else to the render pixel.
func _apply_snap() -> void:
	var size := Vector2(viewport.size)
	var grid := size * (300.0 / size.y) if wobble > 0.0 else size
	RenderingServer.global_shader_parameter_set("ps1_res", grid)
	RenderingServer.global_shader_parameter_set("ps1_jitter", 1.0)


func set_pixel_mode(i: int) -> void:
	target_height = PIXEL_MODES[clampi(i, 0, PIXEL_MODES.size() - 1)]
	if viewport:
		_resize()


func set_scanlines(on: bool) -> void:
	post.set_shader_parameter("scanlines", 0.6 if on else 0.0)


func set_jitter(amount: float) -> void:
	wobble = amount
	if viewport:
		_apply_snap()


## Brief additive flash (light surges, big wins).
func flash(amount: float, color := Color(1.0, 0.85, 0.6)) -> void:
	_flash = maxf(_flash, amount)
	post.set_shader_parameter("flash_color", color)


func chroma_kick(amount: float) -> void:
	_chroma = maxf(_chroma, amount)


func set_fade(v: float) -> void:
	post.set_shader_parameter("fade", clampf(v, 0.0, 1.0))


func set_red_tint(v: float) -> void:
	post.set_shader_parameter("red_tint", clampf(v, 0.0, 1.0))


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 2.5)
		post.set_shader_parameter("flash", _flash)
	if _chroma > 0.0:
		_chroma = maxf(0.0, _chroma - delta * 6.0)
		post.set_shader_parameter("chroma", _chroma)
