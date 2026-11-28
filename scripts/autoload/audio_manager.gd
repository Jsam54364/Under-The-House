extends Node
## Plays the synthesised sound library. Buses:
##   SFX      lo-fi distortion + small-room reverb (machines, coins, bells)
##   Voice    gibberish blips for The House / the dealer, sent into SFX
##   Ambience drone, fluorescent buzz, drips and pipe groans (darker reverb)
##   Music    reserved (slider exists; no music yet)
## Sounds are generated on a worker thread at boot and cached in user://sfx_cache.

signal library_ready
signal voice_syllable(speaker: StringName)

const CACHE_DIR := "user://sfx_cache/"
const CACHE_VERSION := 3
const POOL_SIZE := 14

var lib: Dictionary = {}
var ready_sounds := false

var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _drone: AudioStreamPlayer
var _buzz: AudioStreamPlayer
var _dread: AudioStreamPlayer
var _duck: AudioEffectAmplify
var _ambience_on := false
var _drip_timer := 4.0
var _groan_timer := 12.0
var _task := -1
var _built: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)
	_drone = _make_loop_player("Ambience")
	_buzz = _make_loop_player("Ambience")
	_dread = AudioStreamPlayer.new()
	_dread.bus = "Ambience"
	add_child(_dread)
	apply_settings(SaveManager.settings())
	if not _load_cache():
		_task = WorkerThreadPool.add_task(_generate, false, "synth sounds")


func _make_loop_player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p


func _generate() -> void:
	_built = Synth.build_library()


func _process(delta: float) -> void:
	if _task != -1 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		lib = _built
		_built = {}
		_save_cache()
		_on_ready()
	if _ambience_on and ready_sounds:
		_drip_timer -= delta
		if _drip_timer <= 0.0:
			_drip_timer = randf_range(2.5, 9.0)
			play("drip", randf_range(0.8, 1.25), randf_range(-14.0, -6.0), "Ambience")
		_groan_timer -= delta
		if _groan_timer <= 0.0:
			_groan_timer = randf_range(14.0, 34.0)
			play("groan", randf_range(0.7, 1.1), -6.0, "Ambience")


func _on_ready() -> void:
	ready_sounds = true
	library_ready.emit()
	if _ambience_on:
		_start_loops()


# ------------------------------------------------------------------ buses & settings

func _setup_buses() -> void:
	for b in ["SFX", "Voice", "Ambience", "Music"]:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
	AudioServer.set_bus_send(AudioServer.get_bus_index("Voice"), "SFX")
	var sfx := AudioServer.get_bus_index("SFX")
	var dist := AudioEffectDistortion.new()
	dist.mode = AudioEffectDistortion.MODE_LOFI
	dist.drive = 0.22
	dist.post_gain = -2.0
	AudioServer.add_bus_effect(sfx, dist)
	var rev := AudioEffectReverb.new()
	rev.room_size = 0.22
	rev.damping = 0.65
	rev.spread = 0.5
	rev.predelay_msec = 14.0
	rev.dry = 1.0
	rev.wet = 0.2
	AudioServer.add_bus_effect(sfx, rev)
	var voice := AudioServer.get_bus_index("Voice")
	var vd := AudioEffectDistortion.new()
	vd.mode = AudioEffectDistortion.MODE_LOFI
	vd.drive = 0.45
	vd.post_gain = -4.0
	AudioServer.add_bus_effect(voice, vd)
	var amb := AudioServer.get_bus_index("Ambience")
	var arev := AudioEffectReverb.new()
	arev.room_size = 0.5
	arev.damping = 0.8
	arev.wet = 0.3
	AudioServer.add_bus_effect(amb, arev)
	_duck = AudioEffectAmplify.new()
	_duck.volume_db = 0.0
	AudioServer.add_bus_effect(0, _duck)


func apply_settings(s: Dictionary) -> void:
	_set_bus_linear("Master", float(s.get("master", 0.9)))
	_set_bus_linear("SFX", float(s.get("sfx", 0.9)))
	_set_bus_linear("Ambience", float(s.get("ambience", 0.75)))
	_set_bus_linear("Music", float(s.get("music", 0.7)))


func _set_bus_linear(bus: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		return
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
	AudioServer.set_bus_mute(i, v <= 0.001)


# ------------------------------------------------------------------ playback

func play(sound: String, pitch := 1.0, volume_db := 0.0, bus := "SFX") -> AudioStreamPlayer:
	if not lib.has(sound):
		return null
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stop()
	p.stream = lib[sound]
	p.pitch_scale = clampf(pitch, 0.05, 8.0)
	p.volume_db = volume_db
	p.bus = bus
	p.play()
	return p


func play_coin(pitch := 1.0, volume_db := -4.0) -> void:
	play("coin%d" % (randi() % 6), pitch * randf_range(0.94, 1.06), volume_db)


## Bells that climb in pitch with each step of a chain (major-pentatonic steps).
func play_chain_bell(step: int, volume_db := -3.0) -> void:
	var scale := [0, 2, 4, 7, 9]
	var semis: int = scale[step % 5] + 12 * int(step / 5)
	play("bell", pow(2.0, semis / 12.0) * 0.75, volume_db)


## Speak `text` as pitched-down gibberish blips. Emits voice_syllable for jaw sync.
func speak(text: String, speaker: StringName = &"house", pitch := 0.75, rate := 0.07) -> void:
	var i := 0
	for ch in text:
		if not is_inside_tree():
			return
		if ch.is_valid_identifier() or ch.is_valid_int():
			if i % 2 == 0:
				var v := (ch.unicode_at(0) * 7 + i) % 5
				play("voice%d" % v, pitch * randf_range(0.88, 1.12), -2.0, "Voice")
				voice_syllable.emit(speaker)
			i += 1
			await get_tree().create_timer(rate).timeout
		elif ch == " ":
			await get_tree().create_timer(rate * 0.8).timeout
		else:
			await get_tree().create_timer(rate * 2.5).timeout


## The beat of silence right before a big payout lands.
func silence(seconds: float) -> void:
	var t := create_tween()
	t.tween_property(_duck, "volume_db", -42.0, 0.05)
	t.tween_interval(seconds)
	t.tween_property(_duck, "volume_db", 0.0, 0.02)


func dread_swell() -> void:
	if not lib.has("dread") or _dread.playing:
		return
	_dread.stream = lib["dread"]
	_dread.volume_db = -3.0
	_dread.play()


func start_ambience() -> void:
	_ambience_on = true
	if ready_sounds:
		_start_loops()


func _start_loops() -> void:
	_drone.volume_db = -6.0
	_buzz.volume_db = -16.0
	if not _drone.playing:
		_drone.stream = lib["drone"]
		_drone.play()
	if not _buzz.playing:
		_buzz.stream = lib["buzz"]
		_buzz.play()


func set_buzz_level(level: float) -> void:
	_buzz.volume_db = lerpf(-60.0, -16.0, clampf(level, 0.0, 1.0))


func stop_ambience(fade := 0.4) -> void:
	_ambience_on = false
	var t := create_tween().set_parallel()
	t.tween_property(_drone, "volume_db", -60.0, fade)
	t.tween_property(_buzz, "volume_db", -60.0, fade)
	t.chain().tween_callback(func() -> void:
		if not _ambience_on:
			_drone.stop()
			_buzz.stop())


func haptic(ms: int, strength := 0.6) -> void:
	if not bool(SaveManager.settings().get("haptics", true)):
		return
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(ms, strength)


# ------------------------------------------------------------------ cache

func _load_cache() -> bool:
	var stamp := CACHE_DIR + "version_%d.txt" % CACHE_VERSION
	if not FileAccess.file_exists(stamp):
		return false
	var names: PackedStringArray = FileAccess.get_file_as_string(stamp).split("\n", false)
	for n in names:
		var path := CACHE_DIR + n + ".res"
		if not ResourceLoader.exists(path):
			return false
		lib[n] = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	call_deferred("_on_ready")
	return true


func _save_cache() -> void:
	DirAccess.make_dir_recursive_absolute(CACHE_DIR)
	for n in lib:
		ResourceSaver.save(lib[n], CACHE_DIR + n + ".res")
	var f := FileAccess.open(CACHE_DIR + "version_%d.txt" % CACHE_VERSION, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(PackedStringArray(lib.keys())))
