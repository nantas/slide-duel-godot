class_name PcmSynth
extends RefCounted

enum Wave {
	TRIANGLE,
	SINE,
	SQUARE,
	SAW,
}

const RATE := 22050


static func triangle(phase: float) -> float:
	return 1.0 - 4.0 * absf(fmod(phase + 0.25, 1.0) - 0.5)


static func wave_sample(wave: int, phase: float) -> float:
	match wave:
		Wave.TRIANGLE:
			return triangle(phase)
		Wave.SINE:
			return sin(TAU * phase)
		Wave.SQUARE:
			return 1.0 if phase < 0.5 else -1.0
		Wave.SAW:
			return 2.0 * (phase - floorf(phase + 0.5))
	return 0.0


static func envelope(age: float, decay: float) -> float:
	if age < 0.0 or decay <= 0.0:
		return 0.0
	return exp(-6.0 * age / decay)


static func synthesize(notes: Array, rate: int = RATE) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	for note: Array in notes:
		var start: int = roundi(float(note[0]) * rate)
		var hz: float = note[1]
		var decay: float = note[3]
		var wave: int = int(note[4])
		var gain: float = note[5]
		var count := roundi((decay + 0.02) * rate)
		samples.resize(maxi(samples.size(), start + count))
		var phase := 0.0
		for i: int in count:
			var value := wave_sample(wave, phase) * gain * envelope(float(i) / rate, decay)
			samples[start + i] += value
			phase = fmod(phase + hz / rate, 1.0)
	return samples


static func pcm_wave(samples: PackedFloat32Array, rate: int = RATE) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i: int in samples.size():
		pcm.encode_s16(i * 2, roundi(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = rate
	wave.data = pcm
	return wave
