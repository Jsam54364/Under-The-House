extends Node
## Seeded randomness. Each system draws from its own named stream ("slots", "cards",
## "wheel", "shop", "deals" ...) so a seed reproduces a run, and one system's draws
## never shift another's. Stream states are saved with the run.

var seed_value: int = 0
var _streams: Dictionary = {}


func set_seed(s: int) -> void:
	seed_value = s
	_streams.clear()


func stream(stream_name: String) -> RandomNumberGenerator:
	if not _streams.has(stream_name):
		var r := RandomNumberGenerator.new()
		r.seed = hash("%d:%s" % [seed_value, stream_name])
		_streams[stream_name] = r
	return _streams[stream_name]


func randf_in(stream_name: String) -> float:
	return stream(stream_name).randf()


func randi_range_in(stream_name: String, lo: int, hi: int) -> int:
	return stream(stream_name).randi_range(lo, hi)


## Pick an index from a list of non-negative weights.
func weighted_index(stream_name: String, weights: Array) -> int:
	var total := 0.0
	for w in weights:
		total += maxf(0.0, float(w))
	if total <= 0.0:
		return 0
	var roll := stream(stream_name).randf() * total
	for i in weights.size():
		roll -= maxf(0.0, float(weights[i]))
		if roll < 0.0:
			return i
	return weights.size() - 1


func get_state() -> Dictionary:
	var states := {}
	for k in _streams:
		states[k] = str((_streams[k] as RandomNumberGenerator).state)
	return {"seed": str(seed_value), "streams": states}


func set_state(d: Dictionary) -> void:
	set_seed(int(str(d.get("seed", "0"))))
	var states: Dictionary = d.get("streams", {})
	for k in states:
		stream(k).state = int(str(states[k]))


func new_random_seed() -> int:
	var r := RandomNumberGenerator.new()
	r.randomize()
	return r.randi() & 0x7fffffff


func daily_seed() -> int:
	var d := Time.get_date_dict_from_system()
	return hash("daily-%04d-%02d-%02d" % [d.year, d.month, d.day]) & 0x7fffffff


## Seeds are shown and typed as short codes (base 36), e.g. "3KX9QZ".
func seed_to_code(s: int) -> String:
	const DIGITS := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	if s == 0:
		return "0"
	var out := ""
	var v := absi(s)
	while v > 0:
		out = DIGITS[v % 36] + out
		v /= 36
	return out


func code_to_seed(code: String) -> int:
	const DIGITS := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	code = code.strip_edges().to_upper()
	if code.is_empty():
		return new_random_seed()
	var v := 0
	for ch in code:
		var d := DIGITS.find(ch)
		if d < 0:
			return hash(code) & 0x7fffffff
		v = v * 36 + d
		if v > 0x7fffffff:
			return hash(code) & 0x7fffffff
	return v
