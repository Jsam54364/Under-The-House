class_name Synth
extends RefCounted
## Every sound in the game is synthesised here at 22,050 Hz (no samples). Each builder
## returns mono float samples; to_stream() packs them into a 16-bit AudioStreamWAV.
## The AudioManager routes them through a lo-fi distortion + small-room reverb bus.

const RATE := 22050
const TAU_F := TAU


static func to_stream(s: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(s.size() * 2)
	for i in s.size():
		data.encode_s16(i * 2, int(clampf(s[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = s.size()
	return w


static func buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * RATE))
	return b


static func lp_coef(hz: float) -> float:
	return 1.0 - exp(-TAU_F * hz / RATE)


## In-place one-pole low-pass.
static func lowpass(s: PackedFloat32Array, hz: float) -> void:
	var a := lp_coef(hz)
	var y := 0.0
	for i in s.size():
		y += a * (s[i] - y)
		s[i] = y


static func highpass(s: PackedFloat32Array, hz: float) -> void:
	var a := lp_coef(hz)
	var y := 0.0
	for i in s.size():
		y += a * (s[i] - y)
		s[i] = s[i] - y


## In-place resonant band-pass (biquad, constant 0 dB peak gain).
static func bandpass(s: PackedFloat32Array, hz: float, q: float) -> void:
	var w0 := TAU_F * hz / RATE
	var alpha := sin(w0) / (2.0 * q)
	var a0 := 1.0 + alpha
	var b0 := alpha / a0
	var b2 := -alpha / a0
	var a1 := -2.0 * cos(w0) / a0
	var a2 := (1.0 - alpha) / a0
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in s.size():
		var x := s[i]
		var y := b0 * x + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		s[i] = y


static func normalize(s: PackedFloat32Array, peak := 0.9) -> void:
	var m := 0.0001
	for v in s:
		m = maxf(m, absf(v))
	var k := peak / m
	for i in s.size():
		s[i] *= k


## Crossfade the tail into the head so the buffer loops without a click.
static func make_loop(s: PackedFloat32Array, fade_samples: int) -> PackedFloat32Array:
	var n := s.size() - fade_samples
	var out := s.slice(0, n)
	for i in fade_samples:
		var t := float(i) / fade_samples
		out[i] = s[n + i] * (1.0 - t) + s[i] * t
	return out


static func add_into(dst: PackedFloat32Array, src: PackedFloat32Array, at: int, gain := 1.0) -> void:
	for i in src.size():
		var j := at + i
		if j >= dst.size():
			break
		dst[j] += src[i] * gain


## Inharmonic struck partials (bells, coins, clangs).
static func partials(seconds: float, freqs: Array, amps: Array, decays: Array, detune := 1.0) -> PackedFloat32Array:
	var s := buf(seconds)
	for k in freqs.size():
		var f: float = freqs[k] * detune
		var a: float = amps[k]
		var d: float = decays[k]
		var ph := 0.0
		var inc := TAU_F * f / RATE
		for i in s.size():
			s[i] += sin(ph) * a * exp(-d * i / RATE)
			ph += inc
	return s


# ------------------------------------------------------------------ machine sounds

static func lever() -> PackedFloat32Array:
	var s := buf(0.62)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# Initial grab click.
	for i in int(0.02 * RATE):
		var t := float(i) / RATE
		s[i] += rng.randf_range(-1, 1) * exp(-t * 260.0) * 0.5
	# Ratchet teeth.
	for k in 9:
		var at := int((0.05 + k * 0.03) * RATE)
		var amp := 0.55 * (1.0 - k * 0.06)
		for i in int(0.018 * RATE):
			var t := float(i) / RATE
			if at + i < s.size():
				s[at + i] += (rng.randf_range(-1, 1) * 0.6 + sin(TAU_F * 2900.0 * t) * 0.6) * exp(-t * 420.0) * amp
	# The clunk at the bottom of the pull.
	var c0 := int(0.34 * RATE)
	var ph := 0.0
	for i in s.size() - c0:
		var t := float(i) / RATE
		var f := 48.0 + 60.0 * exp(-t * 22.0)
		ph += TAU_F * f / RATE
		s[c0 + i] += sin(ph) * exp(-t * 11.0) * 1.0 + rng.randf_range(-1, 1) * exp(-t * 60.0) * 0.35
	var clang := partials(0.25, [420.0, 1130.0, 1870.0], [0.25, 0.15, 0.08], [16.0, 22.0, 30.0])
	add_into(s, clang, c0)
	lowpass(s, 5200.0)
	normalize(s, 0.95)
	return s


static func reel_tick() -> PackedFloat32Array:
	var s := buf(0.03)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in s.size():
		var t := float(i) / RATE
		s[i] = sin(TAU_F * 1750.0 * t) * exp(-t * 380.0) * 0.6 + rng.randf_range(-1, 1) * exp(-t * 700.0) * 0.4
	normalize(s, 0.6)
	return s


static func reel_stop() -> PackedFloat32Array:
	var s := buf(0.42)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		ph += TAU_F * (44.0 + 50.0 * exp(-t * 30.0)) / RATE
		s[i] = sin(ph) * exp(-t * 13.0) + rng.randf_range(-1, 1) * exp(-t * 70.0) * 0.5
	lowpass(s, 2200.0)
	add_into(s, partials(0.4, [310.0, 822.0, 1390.0, 2210.0], [0.22, 0.14, 0.1, 0.05], [9.0, 14.0, 20.0, 30.0]), 0)
	normalize(s, 0.95)
	return s


static func bell() -> PackedFloat32Array:
	var s := partials(1.3, [880.0, 1760.0, 2429.0, 3582.0, 4752.0], [1.0, 0.45, 0.35, 0.18, 0.1],
		[2.6, 3.6, 5.5, 8.0, 11.0])
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in int(0.01 * RATE):
		s[i] += rng.randf_range(-1, 1) * (1.0 - i / (0.01 * RATE)) * 0.4
	normalize(s, 0.8)
	return s


static func coin(variant: int) -> PackedFloat32Array:
	var d := 1.0 + variant * 0.045
	var s := partials(0.22, [3150.0, 4720.0, 6020.0, 7300.0], [0.6, 0.4, 0.3, 0.15], [22.0, 28.0, 36.0, 45.0], d)
	var rng := RandomNumberGenerator.new()
	rng.seed = 17 + variant
	for i in int(0.004 * RATE):
		s[i] += rng.randf_range(-1, 1) * 0.5
	normalize(s, 0.55)
	return s


static func cascade() -> PackedFloat32Array:
	var s := buf(1.4)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var hits := 34
	for k in hits:
		var t := pow(rng.randf(), 1.7) * 1.15
		var c := coin(k % 6)
		add_into(s, c, int(t * RATE), rng.randf_range(0.35, 0.9))
	normalize(s, 0.85)
	return s


static func kaching() -> PackedFloat32Array:
	var s := buf(1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	# Drawer slide (filtered noise).
	var slide := buf(0.16)
	for i in slide.size():
		slide[i] = rng.randf_range(-1, 1) * sin(PI * i / slide.size())
	bandpass(slide, 1400.0, 2.0)
	add_into(s, slide, 0, 1.4)
	add_into(s, partials(0.8, [1320.0, 2640.0, 3640.0], [0.8, 0.35, 0.25], [3.5, 5.0, 7.0]), int(0.12 * RATE), 0.8)
	add_into(s, partials(0.6, [1760.0, 3520.0], [0.6, 0.3], [4.0, 6.0]), int(0.2 * RATE), 0.6)
	for k in 6:
		add_into(s, coin(k), int((0.15 + rng.randf() * 0.35) * RATE), 0.5)
	normalize(s, 0.85)
	return s


static func chomp() -> PackedFloat32Array:
	var s := buf(0.3)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	for hit in [0.0, 0.11]:
		var at := int(hit * RATE)
		for i in int(0.12 * RATE):
			var t := float(i) / RATE
			if at + i < s.size():
				s[at + i] += (sin(TAU_F * 180.0 * t) * 0.8 + rng.randf_range(-1, 1) * 0.5) * exp(-t * 45.0)
	add_into(s, partials(0.2, [690.0, 1580.0], [0.3, 0.15], [25.0, 35.0]), 0)
	lowpass(s, 3000.0)
	normalize(s, 0.9)
	return s


static func button() -> PackedFloat32Array:
	var s := buf(0.06)
	for i in s.size():
		var t := float(i) / RATE
		s[i] = (1.0 if fmod(t * 540.0, 1.0) < 0.5 else -1.0) * exp(-t * 70.0) * 0.4
	lowpass(s, 3000.0)
	return s


static func blip_soft() -> PackedFloat32Array:
	var s := buf(0.05)
	for i in s.size():
		var t := float(i) / RATE
		s[i] = sin(TAU_F * (900.0 + 500.0 * t * 20.0) * t) * exp(-t * 60.0) * 0.4
	return s


## Gibberish voice syllable: buzzy glottal source through two vowel formants.
static func voice_blip(vowel: int, base_hz: float) -> PackedFloat32Array:
	var formants := [[700.0, 1100.0], [450.0, 800.0], [325.0, 700.0], [530.0, 1840.0], [300.0, 2200.0]]
	var f1: float = formants[vowel % 5][0]
	var f2: float = formants[vowel % 5][1]
	var src := buf(0.1)
	var ph := 0.0
	for i in src.size():
		var t := float(i) / RATE
		ph += (base_hz * (1.0 + 0.03 * sin(t * 40.0))) / RATE
		src[i] = (fmod(ph, 1.0) * 2.0 - 1.0)
	var a := src.duplicate()
	var b := src.duplicate()
	bandpass(a, f1, 5.0)
	bandpass(b, f2, 7.0)
	var s := buf(0.1)
	for i in s.size():
		var env := minf(1.0, i / (0.012 * RATE)) * minf(1.0, (s.size() - i) / (0.03 * RATE))
		s[i] = (a[i] * 1.0 + b[i] * 0.6 + src[i] * 0.05) * env
	normalize(s, 0.7)
	return s


static func void_stab() -> PackedFloat32Array:
	var s := buf(1.1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 51
	var p1 := 0.0
	var p2 := 0.0
	for i in s.size():
		var t := float(i) / RATE
		p1 += 196.0 / RATE
		p2 += 277.2 / RATE
		var trem := 0.7 + 0.3 * sin(t * 38.0)
		s[i] = ((fmod(p1, 1.0) * 2.0 - 1.0) + (fmod(p2, 1.0) * 2.0 - 1.0)) * 0.35 * exp(-t * 3.0) * trem
		s[i] += rng.randf_range(-1, 1) * exp(-t * 18.0) * 0.4
	lowpass(s, 2400.0)
	normalize(s, 0.9)
	return s


static func surge() -> PackedFloat32Array:
	var s := buf(0.8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 61
	for i in s.size():
		var t := float(i) / RATE
		var gate := 1.0 if sin(TAU_F * 50.0 * t) > 0.4 else 0.25
		s[i] = (rng.randf_range(-1, 1) * 0.6 * gate + sin(TAU_F * (100.0 + t * 140.0) * t) * 0.4) * exp(-t * 4.0)
	bandpass(s, 2500.0, 0.8)
	normalize(s, 0.8)
	return s


static func thunk_soft() -> PackedFloat32Array:
	var s := buf(0.18)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		ph += TAU_F * (60.0 + 80.0 * exp(-t * 40.0)) / RATE
		s[i] = sin(ph) * exp(-t * 22.0)
	normalize(s, 0.8)
	return s


# ------------------------------------------------------------------ ambience

static func drone() -> PackedFloat32Array:
	var seconds := 4.0
	var s := buf(seconds + 0.25)
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	var n := 0.0
	var a := lp_coef(160.0)
	for i in s.size():
		var t := float(i) / RATE
		var saw1 := fmod(t * 55.0, 1.0) * 2.0 - 1.0
		var saw2 := fmod(t * 55.25, 1.0) * 2.0 - 1.0
		n += a * (rng.randf_range(-1, 1) - n)
		s[i] = (saw1 + saw2) * 0.25 + sin(TAU_F * 27.5 * t) * 0.6 + n * 2.5
	lowpass(s, 320.0)
	lowpass(s, 420.0)
	var out := make_loop(s, int(0.25 * RATE))
	normalize(out, 0.5)
	return out


static func buzz() -> PackedFloat32Array:
	var seconds := 2.0
	var s := buf(seconds + 0.1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 81
	for i in s.size():
		var t := float(i) / RATE
		var hum := sin(TAU_F * 120.0 * t) * 0.5 + sin(TAU_F * 240.0 * t) * 0.25 + sin(TAU_F * 360.0 * t) * 0.12
		var crackle := rng.randf_range(-1, 1) * (1.0 if rng.randf() < 0.004 else 0.0)
		s[i] = hum * (0.85 + 0.15 * sin(TAU_F * 0.5 * t)) + crackle * 0.8 + rng.randf_range(-1, 1) * 0.03
	highpass(s, 90.0)
	var out := make_loop(s, int(0.1 * RATE))
	normalize(out, 0.35)
	return out


static func drip() -> PackedFloat32Array:
	var s := buf(0.4)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var f := 900.0 + 1100.0 * minf(1.0, t / 0.03)
		ph += TAU_F * f / RATE
		s[i] = sin(ph) * exp(-t * 28.0) * 0.6
	var echo := s.duplicate()
	add_into(s, echo, int(0.07 * RATE), 0.3)
	add_into(s, echo, int(0.15 * RATE), 0.12)
	normalize(s, 0.5)
	return s


static func groan() -> PackedFloat32Array:
	var s := buf(2.2)
	var ph := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	for i in s.size():
		var t := float(i) / RATE
		var f := 46.0 + 7.0 * sin(t * 2.3) + 3.0 * sin(t * 5.1)
		ph += f / RATE
		var env := sin(PI * t / 2.2)
		s[i] = ((fmod(ph, 1.0) * 2.0 - 1.0) * 0.7 + rng.randf_range(-1, 1) * 0.15) * env * env
	bandpass(s, 180.0, 1.5)
	lowpass(s, 400.0)
	normalize(s, 0.6)
	return s


static func dread() -> PackedFloat32Array:
	var s := buf(4.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 101
	var n := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var k := t / 4.5
		var env := k * k * (1.0 - smoothstep(0.9, 1.0, k))
		n += lp_coef(200.0 + 1800.0 * k) * (rng.randf_range(-1, 1) - n)
		s[i] = (sin(TAU_F * 41.0 * t) + sin(TAU_F * 41.7 * t) + sin(TAU_F * 61.5 * t) * 0.5) * 0.4 * env + n * env * 1.5
	normalize(s, 0.8)
	return s


static func power_down() -> PackedFloat32Array:
	var s := buf(2.4)
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var f := 18.0 + 220.0 * exp(-t * 2.2)
		ph += f / RATE
		var x := fmod(ph, 1.0) * 2.0 - 1.0
		s[i] = (x * 0.5 + sin(TAU_F * ph) * 0.5) * (1.0 - smoothstep(1.6, 2.4, t))
	lowpass(s, 1400.0)
	normalize(s, 0.8)
	return s


static func crunch() -> PackedFloat32Array:
	var s := buf(1.2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 111
	var ph := 0.0
	for i in s.size():
		var t := float(i) / RATE
		ph += TAU_F * (38.0 + 70.0 * exp(-t * 12.0)) / RATE
		s[i] = rng.randf_range(-1, 1) * exp(-t * 7.0) * 0.8 + sin(ph) * exp(-t * 4.0) * 1.0
	lowpass(s, 1600.0)
	add_into(s, partials(1.0, [233.0, 587.0, 1041.0, 1733.0], [0.3, 0.25, 0.2, 0.1], [4.0, 6.0, 9.0, 12.0]), 0)
	normalize(s, 1.0)
	return s


## All sounds by name. Called once on a worker thread.
static func build_library() -> Dictionary:
	var lib := {}
	lib["lever"] = to_stream(lever())
	lib["tick"] = to_stream(reel_tick())
	lib["reel_stop"] = to_stream(reel_stop())
	lib["bell"] = to_stream(bell())
	for k in 6:
		lib["coin%d" % k] = to_stream(coin(k))
	lib["cascade"] = to_stream(cascade())
	lib["kaching"] = to_stream(kaching())
	lib["chomp"] = to_stream(chomp())
	lib["button"] = to_stream(button())
	lib["blip"] = to_stream(blip_soft())
	for v in 5:
		lib["voice%d" % v] = to_stream(voice_blip(v, 92.0))
	lib["void"] = to_stream(void_stab())
	lib["surge"] = to_stream(surge())
	lib["thunk"] = to_stream(thunk_soft())
	lib["drone"] = to_stream(drone(), true)
	lib["buzz"] = to_stream(buzz(), true)
	lib["drip"] = to_stream(drip())
	lib["groan"] = to_stream(groan())
	lib["dread"] = to_stream(dread())
	lib["power_down"] = to_stream(power_down())
	lib["crunch"] = to_stream(crunch())
	return lib
