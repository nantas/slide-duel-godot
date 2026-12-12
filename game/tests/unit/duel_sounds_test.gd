extends GdUnitTestSuite


func test_material_and_cue_auditions_have_distinct_pcm() -> void:
	var samples := { }
	for id: String in DuelItems.DISPLAY_IDS:
		if id in ["microphone", "plunger", "penguin_tumbler", "piggy_bank", "poop_plush"]:
			assert_object(DuelSounds.impact(id)).is_null()
			assert_object(DuelSounds.impact(id, true)).is_null()
			continue
		for sliding: bool in [true, false]:
			var stream := DuelSounds.impact(id, sliding)
			assert_bool(stream.get_length() > 0.08).is_true()
			var pcm := stream.data
			assert_bool(pcm.decode_s16(200) != 0 or pcm.decode_s16(400) != 0).is_true()
			samples[hash(stream.data)] = id
	for id: String in [
		"reveal",
		"countdown_tick",
		"release",
		"wall_bounce",
		"same_cell",
		"round_win",
		"match_win",
	]:
		var stream := DuelSounds.cue(id)
		assert_bool(stream.get_length() > 0.04).is_true()
		samples[hash(stream.data)] = id
	assert_int(samples.size()).is_equal(23)
	assert_object(DuelSounds.impact("missing")).is_null()
	assert_object(DuelSounds.cue("missing")).is_null()
