extends GdUnitTestSuite


func test_parse_calibration_args_accepts_items_and_rejects_unknown_options() -> void:
	var parsed := DuelToolSupport.parse_calibration_args(
		PackedStringArray(["--items", "mug, book", "--mode", "baseline"]),
		"res://report.json",
	)
	assert_array(parsed.items).is_equal(["mug", "book"])
	assert_str(parsed.mode).is_equal("baseline")
	var bad_option := DuelToolSupport.parse_calibration_args(PackedStringArray(["--bad"]), "out")
	assert_dict(bad_option).is_empty()
	var bad_mode := DuelToolSupport.parse_calibration_args(
		PackedStringArray(["--mode", "bad"]),
		"out",
	)
	assert_dict(bad_mode).is_empty()


func test_replay_args_and_manifest_collect_single_bin() -> void:
	var path := "user://duel_tool_support_test.bin"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_var({ "ok": true })
	file.close()
	var parsed := DuelToolSupport.parse_replay_args(PackedStringArray([path]), "physics_lab")
	assert_str(parsed.input).is_equal(path)
	assert_array(DuelToolSupport.collect_replay_files(path)).is_equal([path])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_quantiles_and_aggregate_keep_order_and_anomalies() -> void:
	var runs: Array[Dictionary] = [
		{ "settled": true, "distance": 1.0, "curve_speed_ratio": 0.5, "hit_wall": false },
		{ "settled": false, "anomalies": ["timeout"], "fixture_id": "bad", "hit_wall": true },
		{ "settled": true, "distance": 3.0, "curve_speed_ratio": 0.7, "hit_wall": true },
		{ "settled": true, "distance": 2.0, "curve_speed_ratio": 0.6, "hit_wall": false },
	]
	var summary := DuelToolSupport.summarize_distances(runs)
	assert_float(summary.p10).is_less_equal(summary.median)
	assert_float(summary.median).is_less_equal(summary.p90)
	assert_int(summary.valid_count).is_equal(3)
	assert_float(summary.median).is_equal(2.0)
	assert_int(summary.anomalies.size()).is_equal(1)
	assert_float(DuelToolSupport.quantile([], 0.5)).is_equal(0.0)
