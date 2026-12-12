class_name DuelSounds
extends RefCounted

const RATE := 22050
const CUES := {
	"reveal": [440, 660],
	"countdown_tick": [1200],
	"release": [700],
	"wall_bounce": [200],
	"same_cell": [523, 523],
	"round_win": [523, 659, 784],
	"match_win": [523, 659, 784, 1046],
}
# 撞击基频、衰减时间、摩擦中心频率。试听用固定强度。
const TIMBRES := {
	"sponge": [120, 0.12, 500],
	"stapler": [1800, 0.09, 3000],
	"balloon": [90, 0.22, 400],
	"mug": [820, 0.3, 1600],
	"soap": [300, 0.1, 4200],
	"rubber_ball": [260, 0.28, 900],
	"paper_ball": [500, 0.1, 2600],
	"book": [140, 0.2, 700],
}


static func impact(id: String, sliding := false) -> AudioStreamWAV:
	if not TIMBRES.has(id):
		return null
	var voice: Array = TIMBRES[id]
	var pcm := PackedByteArray()
	if sliding:
		_note(pcm, voice[2], 0.75, 0.8, 0.96)
	else:
		var bounce := id in ["balloon", "rubber_ball"]
		_note(
			pcm,
			voice[0],
			voice[1],
			0.45 if bounce else 0.96,
			0.06 if bounce or id == "mug" else 0.4,
		)
	return _wave(pcm)


static func cue(id: String) -> AudioStreamWAV:
	if not CUES.has(id):
		return null
	var pcm := PackedByteArray()
	var tones: Array = CUES[id]
	for index: int in tones.size():
		var duration := 0.14 if index < tones.size() - 1 else 0.28
		if id == "countdown_tick":
			duration = 0.05
		var end_pitch := 0.26 if id == "release" else (0.55 if id == "wall_bounce" else 1.0)
		_note(pcm, tones[index], duration, end_pitch, 0.35 if id == "release" else 0.0)
	return _wave(pcm)


static func _note(
	pcm: PackedByteArray,
	frequency: float,
	seconds: float,
	end_pitch: float,
	noise: float,
) -> void:
	var start := pcm.size()
	var samples := roundi(seconds * RATE)
	pcm.resize(start + 2 * samples)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var phase := 0.0
	var grain := 0.0
	for index: int in samples:
		var t := float(index) / samples
		phase += TAU * frequency * lerpf(1.0, end_pitch, t) / RATE
		grain = lerpf(grain, rng.randf_range(-1.0, 1.0), minf(1.0, TAU * frequency / RATE))
		var envelope := sin(PI * t) if noise > 0.9 else minf(t * 40.0, 1.0) * pow(1.0 - t, 3.0)
		var sample := lerpf(sin(phase), grain, noise) * envelope
		pcm.encode_s16(start + 2 * index, roundi(sample * 14000.0))


static func _wave(pcm: PackedByteArray) -> AudioStreamWAV:
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = RATE
	wave.data = pcm
	return wave
