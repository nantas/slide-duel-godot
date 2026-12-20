extends GdUnitTestSuite

const Generator := preload("res://tools/generate_winrates.gd")


func test_cartesian_convolution_counts_raw_ties_and_unrounded_cells() -> void:
	var result := Generator.convolve([0.0, 1.0, 1.9999, 35.0], [1.0, 1.0, 2.0, 35.0])
	assert_int(result.sampleCount).is_equal(16)
	assert_int(result.winsA).is_equal(5)
	assert_int(result.winsB).is_equal(8)
	assert_int(result.ties).is_equal(3)
	assert_float(result.winRateA).is_equal(6.5 / 16.0)
	assert_float(result.winRateB).is_equal(9.5 / 16.0)
	assert_float(result.sameCellRate).is_equal(5.0 / 16.0)


func test_runtime_has_a_verified_table_and_signed_match_catalog() -> void:
	assert_bool(FileAccess.file_exists(DuelWinrates.PATH)).is_true()
	assert_bool(DuelPool.accepts_fixtures(DuelItems.match_fixture_ids())).is_true()
	var table := DuelPhysicsCatalog.load_snapshot_from_file(DuelWinrates.PATH)
	assert_int(int(table.samplesPerItem)).is_equal(2000)
	assert_int(int(table.samplesPerPair)).is_equal(4000000)
	assert_int(int(table.totalMatches)).is_equal(480000000)
	assert_int(table.pairs.size()).is_equal(120)
	assert_int(int(table.totalAnomalies)).is_zero()
	var lookup := DuelWinrates.load_verified()
	assert_int(lookup.size()).is_equal(225)
	var ids := DuelItems.IDS + DuelItems.SAMPLE_IDS
	for a: String in ids:
		for b: String in ids:
			var forward := a + "__" + b
			var backward := b + "__" + a
			assert_bool(lookup[forward] is float).is_true()
			assert_float(lookup[forward]).is_between(0.0, 1.0)
			assert_float(lookup[forward] + lookup[backward]).is_equal(1.0)
			if a == b:
				assert_float(lookup[forward]).is_equal(0.5)
			elif a < b:
				var pair: Dictionary = table.pairs[forward]
				var expected: float = (pair.winsA + 0.5 * pair.ties) / 4000000.0
				assert_float(lookup[forward]).is_equal_approx(expected, 1e-12)


func test_rejects_missing_corrupt_or_stale_records_as_a_whole() -> void:
	var pristine := DuelPhysicsCatalog.load_snapshot_from_file(DuelWinrates.PATH)
	assert_dict(DuelWinrates.verified({ })).is_empty()
	for key: String in ["trackPhysicsHash", "configHash", "algoVersion"]:
		var stale := pristine.duplicate(true)
		stale[key] = "stale"
		assert_dict(DuelWinrates.verified(stale)).is_empty()
	for key: String in [
		"totalAnomalies",
		"samplesPerItem",
		"samplesPerPair",
		"totalMatches",
		"seed",
	]:
		var invalid := pristine.duplicate(true)
		invalid[key] += 1
		assert_dict(DuelWinrates.verified(invalid)).is_empty()
	var missing := pristine.duplicate(true)
	missing.pairs.erase("hotdog__nunchaku")
	assert_dict(DuelWinrates.verified(missing)).is_empty()
	var stale_item := pristine.duplicate(true)
	stale_item.itemPhysicsHashes.nunchaku = "stale"
	assert_dict(DuelWinrates.verified(stale_item)).is_empty()
	for value: Variant in [null, -0.5, 1.5, INF, NAN, "0.5"]:
		var broken := pristine.duplicate(true)
		broken.pairs.hotdog__nunchaku.winRateA = value
		assert_dict(DuelWinrates.verified(broken)).is_empty()
	for key: String in [
		"winsA",
		"ties",
		"hitWallRateB",
		"sameCellRate",
		"distanceSummaryA",
		"itemB",
	]:
		var incomplete := pristine.duplicate(true)
		incomplete.pairs.hotdog__nunchaku.erase(key)
		assert_dict(DuelWinrates.verified(incomplete)).is_empty()
	var biased := pristine.duplicate(true)
	biased.pairs.book__book.winsA += 1
	biased.pairs.book__book.winsB -= 1
	biased.pairs.book__book.winRateA += 1.0 / 4000000.0
	biased.pairs.book__book.winRateB -= 1.0 / 4000000.0
	assert_dict(DuelWinrates.verified(biased)).is_empty()


func test_verify_table_reports_reason_and_distinguishes_valid_table() -> void:
	var invalid := DuelWinrates.verify_table({ })
	assert_bool(invalid.ok).is_false()
	assert_str(invalid.error).is_not_empty()
	var valid := DuelWinrates.load_table()
	assert_bool(valid.ok).is_true()
	assert_str(valid.error).is_empty()
	assert_float(valid.rate("book", "book")).is_equal(0.5)


func test_runtime_rechecks_track_and_multi_body_materials() -> void:
	var active := DuelPhysicsCatalog.active_snapshot()
	var draft := active.duplicate(true)
	draft.track_surfaces.stop.bounce += 0.01
	DuelPhysicsCatalog.set_draft(draft)
	assert_dict(DuelWinrates.load_verified()).is_empty()
	draft = active.duplicate(true)
	draft.materials.wood.friction += 0.01
	DuelPhysicsCatalog.set_draft(draft)
	assert_dict(DuelWinrates.load_verified()).is_empty()
	DuelPhysicsCatalog.clear_draft()
	assert_int(DuelWinrates.load_verified().size()).is_equal(225)
