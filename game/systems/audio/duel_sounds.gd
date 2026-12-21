class_name DuelSounds
extends RefCounted

enum Wave {
	TRIANGLE,
	SINE,
	SQUARE,
	SAW,
}

const RATE := PcmSynth.RATE
# 试听页在这七个固定按钮后拼接音乐按钮。
const CUES := {
	"reveal": "reveal",
	"countdown_tick": "countdownTick",
	"release": "release",
	"wall_bounce": "wallBounce",
	"same_cell": "sameCell",
	"round_win": "roundWin",
	"match_win": "matchWin",
}
# 撞击类型、频率、衰减、低通、音量，滑行中心频率、Q、音量、三角波比例、调幅频率。
const TIMBRES := {
	"balloon": ["boing", 90, 0.22, 300, 1.0, 400, 1.5, 1.0, 0.35, 0],
	"sponge": ["thud", 120, 0.12, 260, 1.0, 500, 1.0, 1.0, 0.35, 0],
	"rubber_ball": ["boing", 260, 0.28, 1400, 1.0, 900, 2.0, 1.0, 0.35, 0],
	"soap": ["thud", 300, 0.10, 3200, 1.0, 4200, 4.0, 1.0, 0.35, 0],
	"mug": ["knock", 820, 0.30, 2600, 1.0, 1600, 3.0, 1.0, 0.35, 0],
	"stapler": ["click", 1800, 0.09, 6000, 1.0, 3000, 3.0, 1.0, 0.35, 0],
	"paper_ball": ["thud", 500, 0.10, 2200, 1.0, 2600, 1.5, 1.0, 0.35, 0],
	"book": ["thud", 140, 0.20, 600, 1.0, 700, 1.2, 1.0, 0.35, 0],
	"plunger": ["thud", 75, 0.15, 380, 1.0, 820, 1.8, 1.0, 0.18, 0],
	"poop_plush": ["thud", 64, 0.06, 190, 0.36, 630, 0.8, 0.26, 0.02, 0],
	"penguin_tumbler": ["knock", 530, 0.11, 1650, 1.0, 1070, 2.5, 1.0, 0.35, 5],
	"microphone": ["click", 2400, 0.045, 8400, 1.0, 2200, 1.7, 0.65, 0.08, 0],
	"piggy_bank": ["knock", 1320, 0.19, 4600, 1.0, 1970, 3.2, 1.0, 0.35, 15],
	"hotdog": ["thud", 105, 0.11, 310, 0.7, 460, 0.9, 0.38, 0.06, 0],
	"nunchaku": ["knock", 380, 0.13, 1550, 1.0, 1250, 1.6, 1.0, 0.2, 0],
}
# 每段相对起点、起频、终频（0 保持）、衰减、波形、增益、低通（0 旁路）、噪声比。
const SFX := {
	"openingStartle": [
		[0, 360, 1050, 0.085, Wave.SINE, 0.23, 3800, 0],
		[0.07, 1050, 640, 0.09, Wave.SINE, 0.16, 3200, 0],
	],
	"openingLift": [[0, 240, 980, 0.30, Wave.TRIANGLE, 0.18, 1700, 0.20]],
	"openingDrop": [[0, 930, 130, 0.38, Wave.SINE, 0.20, 2600, 0.10]],
	"openingGate": [[0, 520, 90, 0.14, Wave.TRIANGLE, 0.34, 2800, 0.42]],
	"openingRush": [
		[0, 120, 420, 0.68, Wave.SINE, 0.12, 1900, 0.95],
		[0.22, 360, 75, 0.81, Wave.SINE, 0.16, 1300, 0.95],
	],
	"openingWin": [
		[0, 523, 0, 0.12, Wave.TRIANGLE, 0.24, 2900, 0],
		[0.08, 659, 0, 0.13, Wave.TRIANGLE, 0.25, 3000, 0],
		[0.16, 784, 0, 0.24, Wave.TRIANGLE, 0.26, 3600, 0],
	],
	"uiTap": [[0, 920, 620, 0.055, Wave.TRIANGLE, 0.16, 3200, 0]],
	"itemGrab": [[0, 280, 190, 0.075, Wave.SINE, 0.24, 1400, 0]],
	"itemSelect": [
		[0, 360, 420, 0.065, Wave.TRIANGLE, 0.24, 2200, 0],
		[0.055, 540, 0, 0.09, Wave.TRIANGLE, 0.26, 2600, 0],
	],
	"trackballSpin": [[0, 640, 420, 0.045, Wave.TRIANGLE, 0.14, 2400, 0.25]],
	"vsRoll": [
		[0, 440, 0, 0.045, Wave.TRIANGLE, 0.16, 2400, 0],
		[0.075, 523, 0, 0.045, Wave.TRIANGLE, 0.18, 2600, 0],
		[0.135, 659, 0, 0.05, Wave.TRIANGLE, 0.20, 2800, 0],
		[0.185, 784, 0, 0.09, Wave.TRIANGLE, 0.24, 3200, 0],
	],
	"vsSlam": [
		[0, 140, 65, 0.22, Wave.SINE, 0.34, 600, 0.25],
		[0, 880, 0, 0.16, Wave.TRIANGLE, 0.18, 4200, 0],
	],
	"goalLine": [
		[0, 440, 0, 0.07, Wave.TRIANGLE, 0.18, 2600, 0],
		[0.09, 554, 0, 0.07, Wave.TRIANGLE, 0.20, 2800, 0],
		[0.18, 740, 0, 0.11, Wave.TRIANGLE, 0.24, 3200, 0],
	],
	"confirmWaiting": [
		[0, 523, 0, 0.11, Wave.TRIANGLE, 0.20, 2200, 0],
		[0.10, 392, 0, 0.16, Wave.SINE, 0.18, 1800, 0],
	],
	"reveal": [
		[0, 440, 0, 0.12, Wave.TRIANGLE, 0.30, 0, 0],
		[0.10, 660, 0, 0.18, Wave.TRIANGLE, 0.30, 0, 0],
	],
	"countdownTick": [[0, 1200, 0, 0.05, Wave.SQUARE, 0.22, 0, 0]],
	"go": [
		[0, 659, 0, 0.09, Wave.TRIANGLE, 0.26, 3600, 0],
		[0.08, 988, 0, 0.18, Wave.TRIANGLE, 0.30, 4200, 0],
	],
	"release": [[0, 700, 180, 0.20, Wave.SAW, 0.30, 0, 0.40]],
	"wallBounce": [[0, 200, 110, 0.18, Wave.SINE, 0.35, 0, 0]],
	"sameCell": [
		[0, 523, 0, 0.15, Wave.TRIANGLE, 0.28, 0, 0],
		[0.16, 523, 0, 0.15, Wave.TRIANGLE, 0.28, 0, 0],
	],
	"roundWin": [
		[0, 523, 0, 0.15, Wave.TRIANGLE, 0.30, 0, 0],
		[0.12, 659, 0, 0.15, Wave.TRIANGLE, 0.30, 0, 0],
		[0.24, 784, 0, 0.30, Wave.TRIANGLE, 0.32, 0, 0],
	],
	"roundLose": [
		[0, 262, 220, 0.10, Wave.SINE, 0.24, 1100, 0],
		[0.09, 196, 165, 0.13, Wave.SINE, 0.22, 900, 0],
	],
	"matchWin": [
		[0, 523, 0, 0.18, Wave.TRIANGLE, 0.32, 0, 0],
		[0.14, 659, 0, 0.18, Wave.TRIANGLE, 0.32, 0, 0],
		[0.28, 784, 0, 0.18, Wave.TRIANGLE, 0.34, 0, 0],
		[0.42, 1046, 0, 0.50, Wave.TRIANGLE, 0.36, 0, 0],
	],
	"matchLose": [
		[0, 262, 0, 0.14, Wave.SINE, 0.26, 1100, 0],
		[0.13, 220, 0, 0.15, Wave.SINE, 0.24, 950, 0],
		[0.26, 165, 130, 0.24, Wave.SINE, 0.22, 800, 0],
	],
	"upsetComeback": [
		[0, 587, 0, 0.10, Wave.TRIANGLE, 0.26, 3600, 0],
		[0.07, 740, 0, 0.10, Wave.TRIANGLE, 0.28, 3800, 0],
		[0.14, 880, 0, 0.11, Wave.TRIANGLE, 0.30, 4000, 0],
		[0.21, 1175, 0, 0.22, Wave.TRIANGLE, 0.32, 4400, 0],
	],
	"wallRebound": [
		[0, 210, 105, 0.20, Wave.SINE, 0.30, 1200, 0],
		[0.08, 130, 75, 0.28, Wave.SINE, 0.24, 700, 0],
	],
}


static func impact(id: String, sliding: bool = false, intensity: float = 1.0) -> AudioStreamWAV:
	if not TIMBRES.has(id):
		return null
	if sliding:
		var slide := Slide.new(id)
		slide.set_speed(4.0)
		var frames := slide.render(roundi(RATE * 0.75))
		var samples := PackedFloat32Array()
		samples.resize(frames.size())
		for i: int in frames.size():
			samples[i] = frames[i].x * minf(1.0, (frames.size() - i) / (0.08 * RATE))
		return _wave(samples)
	var voice: Array = TIMBRES[id]
	var hz: float = voice[1]
	var decay: float = voice[2]
	var cutoff: float = voice[3]
	var gain: float = (0.15 + 0.5 * clampf(intensity, 0.0, 1.0)) * voice[4]
	var notes: Array = []
	match voice[0]:
		"boing":
			notes.append([0, hz, 0.6 * hz, decay, Wave.SINE, gain, cutoff, 0.2])
		"thud":
			notes.append([0, hz, 0.5 * hz, decay, Wave.SINE, gain, cutoff, 0.35])
		"click":
			notes.append([0, hz, 0, decay, Wave.SQUARE, 0.6 * gain, cutoff, 0.6])
		"knock":
			notes.append([0, hz, 0, decay, Wave.TRIANGLE, 0.7 * gain, cutoff, 0])
			notes.append([0, 2.4 * hz, 0, decay * 0.5, Wave.SINE, 0.4 * gain, cutoff * 1.5, 0])
	match id:
		"plunger":
			notes.append([0, 680, 0, 0.07, Wave.TRIANGLE, 0.28 * gain, 1500, 0.25])
		"hotdog":
			notes.append([0, 290, 0, 0.08, Wave.TRIANGLE, 0.28 * gain, 740, 0.25])
		"nunchaku":
			notes.append([0, 3100, 0, 0.055, Wave.TRIANGLE, 0.28 * gain, 7200, 0.25])
	return _mix(notes)


static func cue(id: String) -> AudioStreamWAV:
	var key: String = CUES.get(id, id)
	return _mix(SFX[key]) if SFX.has(key) else null


static func triangle(phase: float) -> float:
	return PcmSynth.triangle(phase)


static func _mix(notes: Array) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	for note: Array in notes:
		var start := roundi(note[0] * RATE)
		var hz: float = note[1]
		var end_hz: float = note[2]
		var decay: float = note[3]
		var wave: Wave = note[4]
		var gain: float = note[5]
		var cutoff: float = note[6]
		var noise: float = note[7] * gain
		var count := roundi((decay + 0.02) * RATE)
		samples.resize(maxi(samples.size(), start + count))
		var pitch := pow(end_hz / hz, 1.0 / (decay * RATE)) if end_hz > 0.0 else 1.0
		var fade := pow(0.0001 / gain, 1.0 / (decay * RATE))
		var noise_fade := pow(0.0001 / noise, 1.0 / (0.8 * decay * RATE)) if noise > 0.0 else 0.0
		var low := Biquad.new()
		low.configure(cutoff, 1.122018, false)
		var band := Biquad.new()
		band.configure(cutoff if cutoff > 0.0 else 2000.0, 1.0, true)
		var rng := RandomNumberGenerator.new()
		rng.seed = 42
		var phase := 0.0
		for i: int in count:
			var value := 0.0
			value = PcmSynth.wave_sample(wave, phase)
			phase = fmod(phase + hz / RATE, 1.0)
			if i < decay * RATE:
				hz *= pitch
			if cutoff > 0.0:
				value = low.filter(value)
			samples[start + i] += value * gain
			gain = maxf(0.0001, gain * fade)
			if noise > 0.0:
				samples[start + i] += band.filter(rng.randf_range(-1.0, 1.0)) * noise
				noise = maxf(0.0001, noise * noise_fade)
	return _wave(samples)


static func _wave(samples: PackedFloat32Array) -> AudioStreamWAV:
	return PcmSynth.pcm_wave(samples, RATE)


# 二阶数字滤波器。切换中心频率时保留延迟线，避免按帧重启噪声。
class Biquad:
	var _b0: float
	var _b1: float
	var _b2: float
	var _a1: float
	var _a2: float
	var _z1 := 0.0
	var _z2 := 0.0


	func configure(hz: float, q: float, bandpass: bool) -> void:
		var w := TAU * hz / RATE
		var alpha := sin(w) / (2.0 * q)
		var scale := 1.0 / (1.0 + alpha)
		_b0 = (alpha if bandpass else (1.0 - cos(w)) * 0.5) * scale
		_b1 = 0.0 if bandpass else 2.0 * _b0
		_b2 = -_b0 if bandpass else _b0
		_a1 = -2.0 * cos(w) * scale
		_a2 = (1.0 - alpha) * scale


	func filter(input: float) -> float:
		var value := _b0 * input + _z1
		_z1 = _b1 * input - _a1 * value + _z2
		_z2 = _b2 * input - _a2 * value
		return value


class Slide:
	var item_id: String
	var gain := 0.0
	var center_hz := 0.0
	var tone_hz := 0.0
	var _center: float
	var _q: float
	var _level: float
	var _tone_mix: float
	var _pulse_hz: float
	var _phase := 0.0
	var _elapsed := 0.0
	var _filter := Biquad.new()
	var _rng := RandomNumberGenerator.new()
	var _target := Vector3.ZERO


	func _init(id: String) -> void:
		item_id = id
		var voice: Array = TIMBRES[id]
		_center = voice[5]
		_q = voice[6]
		_level = voice[7]
		_tone_mix = voice[8]
		_pulse_hz = voice[9]
		_rng.seed = 42


	func set_speed(speed: float) -> void:
		var v := clampf(absf(speed) / 4.0, 0.0, 1.0)
		_target = Vector3(
			(0.05 + 0.35 * v) * _level,
			_center * (0.6 + 0.9 * v),
			_center * 0.25 * (0.8 + 0.5 * v),
		)
		if center_hz == 0.0:
			center_hz = _target.y
			tone_hz = _target.z


	func render(count: int) -> PackedVector2Array:
		var frames := PackedVector2Array()
		frames.resize(count)
		var smooth := 1.0 - exp(-1.0 / (0.05 * RATE))
		for i: int in count:
			gain = lerpf(gain, _target.x, smooth)
			center_hz = lerpf(center_hz, _target.y, smooth)
			tone_hz = lerpf(tone_hz, _target.z, smooth)
			if i % 32 == 0:
				_filter.configure(center_hz, _q, true)
			var grain := _rng.randf_range(-1.0, 1.0)
			var tone := DuelSounds.triangle(_phase)
			var value := _filter.filter(lerpf(grain, tone, _tone_mix)) * gain
			if _pulse_hz > 0.0:
				value *= 0.7 + 0.3 * sin(TAU * _elapsed * _pulse_hz)
			frames[i] = Vector2(value, value)
			_phase = fmod(_phase + tone_hz / RATE, 1.0)
			_elapsed += 1.0 / RATE
		return frames
