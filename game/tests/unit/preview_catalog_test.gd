extends GdUnitTestSuite


func test_catalog_contains_unique_runnable_cases() -> void:
	var ids: Array[String] = []
	for entry: Dictionary in PreviewCatalog.all_cases():
		assert_bool(ids.has(entry.id)).is_false()
		ids.append(entry.id)
		assert_bool(ResourceLoader.exists(entry.scene_path, "PackedScene")).is_true()
		assert_bool(PreviewCatalog.groups().has(entry.group)).is_true()
		assert_bool(PreviewCatalog.PROFILES.has(entry.viewport_profile)).is_true()
		assert_dict(PreviewCatalog.find_case(entry.id)).is_equal(entry)
	assert_array(ids).contains_exactly_in_any_order(
		["duel_main", "physics_lab", "toy_studio", "items", "items_tall", "duel_showcase", "smoke"]
	)


func test_query_round_trip_escapes_separators_and_unicode() -> void:
	var params := { "preset": "nunchaku", "rig": "1", "note": "双截棍 + A&B=2" }
	var query := PreviewCatalog.build_query_string("physics_lab", params)
	var result := PreviewCatalog.parse_query_string(query)
	assert_str(result.case).is_equal("physics_lab")
	result.erase("case")
	assert_dict(result).is_equal(params)


func test_invalid_fields_are_ignored_and_unknown_routes_do_not_load_paths() -> void:
	assert_dict(PreviewCatalog.parse_query_string("?case=&=bad&&preset#fragment")).is_empty()
	assert_dict(PreviewCatalog.find_case("res://scenes/main.tscn")).is_empty()
	assert_str(PreviewCatalog.build_query_string("", { })).is_empty()
