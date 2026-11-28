extends Node
## Two save files:
##   user://run.json  - the run in progress (written at the start of every round)
##   user://meta.json - settings, lifetime stats and run history (persistent)

const RUN_PATH := "user://run.json"
const META_PATH := "user://meta.json"
const HISTORY_MAX := 30

var meta: Dictionary = {}

const DEFAULT_SETTINGS := {
	"master": 0.9, "sfx": 0.9, "ambience": 0.75, "music": 0.7,
	"scanlines": false, "haptics": true, "jitter": 1.0, "show_fps": false, "pixels": 0,
}


func _ready() -> void:
	load_meta()


func settings() -> Dictionary:
	return meta["settings"]


func set_setting(key: String, value: Variant) -> void:
	meta["settings"][key] = value
	save_meta()


# ------------------------------------------------------------------ run

func save_run() -> void:
	if not GameState.run_active:
		return
	_write(RUN_PATH, GameState.to_dict())


func has_run() -> bool:
	return FileAccess.file_exists(RUN_PATH)


func load_run() -> bool:
	var d: Variant = _read(RUN_PATH)
	if d is Dictionary:
		return GameState.from_dict(d)
	return false


func clear_run() -> void:
	if FileAccess.file_exists(RUN_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RUN_PATH))


# ------------------------------------------------------------------ meta

func load_meta() -> void:
	var d: Variant = _read(META_PATH)
	meta = d if d is Dictionary else {}
	if not meta.has("settings"):
		meta["settings"] = {}
	for k in DEFAULT_SETTINGS:
		if not meta["settings"].has(k):
			meta["settings"][k] = DEFAULT_SETTINGS[k]
	for k in ["runs", "wins", "best_deadline", "best_win"]:
		if not meta.has(k):
			meta[k] = 0
	if not meta.has("history"):
		meta["history"] = []


func save_meta() -> void:
	_write(META_PATH, meta)


func record_run_end(summary: Dictionary, escaped: bool) -> void:
	meta["runs"] = int(meta["runs"]) + 1
	if escaped:
		meta["wins"] = int(meta["wins"]) + 1
	meta["best_deadline"] = maxi(int(meta["best_deadline"]), int(summary.get("deadline", 1)))
	meta["best_win"] = maxi(int(meta["best_win"]), int(summary.get("biggest_win", 0)))
	var entry := summary.duplicate()
	entry["escaped"] = escaped
	entry["date"] = Time.get_datetime_string_from_system()
	var hist: Array = meta["history"]
	hist.push_front(entry)
	while hist.size() > HISTORY_MAX:
		hist.pop_back()
	save_meta()


# ------------------------------------------------------------------ io

func _write(path: String, data: Variant) -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("SaveManager: cannot write %s" % path)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))


func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var d: Variant = JSON.parse_string(f.get_as_text())
	return d


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_meta()
		# Mid-spin saves would lose the result; the last save (before the spin) replays
		# the same spin deterministically instead, so only save when nothing is resolving.
		if GameState.run_active and not GameState.busy:
			save_run()
