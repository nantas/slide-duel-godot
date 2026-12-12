extends GdUnitTestSuite

# 按原型各段的起点和衰减算出主体时长，单位为毫秒。各段另留 20 ms 收尾。
const IMPACT_MS := {
	"balloon": 220,
	"sponge": 120,
	"rubber_ball": 280,
	"soap": 100,
	"mug": 300,
	"stapler": 90,
	"paper_ball": 100,
	"book": 200,
	"plunger": 150,
	"poop_plush": 60,
	"penguin_tumbler": 110,
	"microphone": 45,
	"piggy_bank": 190,
}
const CUE_MS := {
	"uiTap": 55,
	"itemGrab": 75,
	"itemSelect": 145,
	"trackballSpin": 45,
	"vsRoll": 275,
	"vsSlam": 220,
	"goalLine": 290,
	"confirmWaiting": 260,
	"reveal": 280,
	"countdownTick": 50,
	"go": 260,
	"release": 200,
	"wallBounce": 180,
	"sameCell": 310,
	"roundWin": 540,
	"roundLose": 220,
	"matchWin": 920,
	"matchLose": 500,
	"upsetComeback": 430,
	"wallRebound": 360,
}


func test_material_and_cue_auditions_have_distinct_pcm() -> void:
	var samples := { }
	for id: String in DuelItems.DISPLAY_IDS:
		_record(samples, DuelSounds.impact(id), IMPACT_MS[id] + 20)
		_record(samples, DuelSounds.impact(id, true), 750)
	for id: String in CUE_MS:
		_record(samples, DuelSounds.cue(id), CUE_MS[id] + 20)
	assert_int(samples.size()).is_equal(46)
	assert_object(DuelSounds.impact("missing")).is_null()
	assert_object(DuelSounds.cue("missing")).is_null()


func test_impact_clamps_intensity_and_layers_handle_and_knock_overtones() -> void:
	var weak := DuelSounds.impact("mug", false, 0.0).data
	var strong := DuelSounds.impact("mug", false, 1.0).data
	assert_int(hash(weak)).is_equal(hash(DuelSounds.impact("mug", false, -2.0).data))
	assert_int(hash(strong)).is_equal(hash(DuelSounds.impact("mug", false, 2.0).data))
	assert_float(_amplitude(strong, 820.0)).is_greater(_amplitude(weak, 820.0) * 3.0)
	# 陶瓷和塑料敲击在 2.4 倍基频处有正弦泛音，搋子木柄与吸盘同时起音。
	var frequencies := {
		"mug": 1968.0,
		"penguin_tumbler": 1272.0,
		"piggy_bank": 3168.0,
		"plunger": 680.0,
	}
	for id: String in frequencies:
		var pcm := DuelSounds.impact(id).data
		var hz: float = frequencies[id]
		assert_float(_amplitude(pcm, hz)).is_greater(2.0 * _amplitude(pcm, hz + 120.0))


func test_slide_speed_targets_converge_with_50ms_time_constant() -> void:
	var slide := DuelSounds.Slide.new("microphone")
	slide.set_speed(-2.0)
	assert_float(slide.center_hz).is_equal_approx(2310.0, 0.001)
	assert_float(slide.tone_hz).is_equal_approx(577.5, 0.001)
	slide.render(roundi(DuelSounds.RATE * 0.05))
	assert_float(slide.gain).is_equal_approx(0.225 * 0.65 * (1.0 - exp(-1.0)), 0.0001)
	slide.set_speed(9.0)
	slide.render(roundi(DuelSounds.RATE * 0.05))
	assert_float(slide.center_hz).is_equal_approx(3300.0 - 990.0 * exp(-1.0), 0.2)
	assert_float(slide.tone_hz).is_equal_approx(715.0 - 137.5 * exp(-1.0), 0.03)


func test_audition_keys_stay_in_label_order_before_music_buttons() -> void:
	assert_array(DuelSounds.CUES.keys()).is_equal(
		[
			"reveal",
			"countdown_tick",
			"release",
			"wall_bounce",
			"same_cell",
			"round_win",
			"match_win",
		]
	)
	for id: String in DuelSounds.CUES:
		var stream := DuelSounds.cue(id)
		assert_object(stream).is_not_null()
		assert_int(hash(stream.data)).is_equal(hash(DuelSounds.cue(id.to_camel_case()).data))


# 测量起音前 40 ms 内目标频率的幅值，避免依赖平台相关的整段 PCM 哈希。
func _amplitude(pcm: PackedByteArray, hz: float) -> float:
	var count := roundi(0.04 * DuelSounds.RATE)
	var real := 0.0
	var imaginary := 0.0
	for i: int in count:
		var phase := TAU * hz * i / DuelSounds.RATE
		var sample := pcm.decode_s16(2 * i) / 32767.0
		real += sample * cos(phase)
		imaginary += sample * sin(phase)
	return 2.0 * sqrt(real * real + imaginary * imaginary) / count


func _record(samples: Dictionary, stream: AudioStreamWAV, milliseconds: int) -> void:
	assert_object(stream).is_not_null()
	if stream == null:
		return
	assert_float(stream.get_length()).is_equal_approx(milliseconds / 1000.0, 0.0001)
	assert_int(stream.format).is_equal(AudioStreamWAV.FORMAT_16_BITS)
	var pcm := stream.data
	assert_bool(pcm.decode_s16(200) != 0 or pcm.decode_s16(400) != 0).is_true()
	samples[hash(pcm)] = true
