extends GdUnitTestSuite

const LAB := preload("res://playtests/physics_lab_playtest.gd")
const SHELL := preload("res://scenes/preview_shell.tscn")


func test_track_edits_only_the_selected_surface_and_hides_dynamic_controls() -> void:
	var panel := _new_panel()
	var original := panel.current_draft()
	panel.set_tab("track")
	panel.select_track_surface("deck")
	assert_bool(panel.is_dynamic_controls_visible()).is_false()
	assert_bool(panel.is_static_controls_visible()).is_true()
	assert_str(panel.blast_radius_text()).contains("影响全部 13 件物品与样例")
	panel.set_track_value("friction", 0.77)
	var expected := original.duplicate(true)
	expected.track_surfaces.deck.friction = 0.77
	assert_dict(panel.current_draft()).is_equal(expected)
	panel.set_tab("item")
	assert_bool(panel.is_dynamic_controls_visible()).is_true()
	assert_bool(panel.is_static_controls_visible()).is_false()


func test_multibody_parts_keep_materials_and_dynamic_values_independent() -> void:
	var panel := _new_panel()
	var initial := panel.current_draft()
	for item_id: String in ["hotdog", "nunchaku"]:
		var ids := DuelPhysicsCatalog.item_part_ids(item_id, initial)
		assert_array(ids).is_equal(
			["bun", "sausage"] if item_id == "hotdog" else ["stick_a", "stick_b"]
		)
		panel.select_item(item_id, ids[0])
		assert_str(panel.active_part_id()).is_equal(ids[0])
		panel.set_part_material("ceramic")
		panel.set_part_value("mass", 0.215)
		var untouched := DuelPhysicsCatalog.part_profile(item_id, ids[1], panel.current_draft())
		assert_dict(untouched).is_equal(DuelPhysicsCatalog.part_profile(item_id, ids[1], initial))
		panel.select_item(item_id, ids[1])
		assert_str(panel.active_part_id()).is_equal(ids[1])
		panel.set_part_material("paper")
		var updated := panel.current_draft()
		var first := DuelPhysicsCatalog.part_profile(item_id, ids[0], updated)
		var second := DuelPhysicsCatalog.part_profile(item_id, ids[1], updated)
		assert_str(first.material_id).is_equal("ceramic")
		assert_float(first.mass).is_equal_approx(0.215, 0.0001)
		assert_str(second.material_id).is_equal("paper")


func test_material_badges_include_the_actual_referencing_parts() -> void:
	var panel := _new_panel()
	panel.set_tab("material")
	panel.select_material("ceramic")
	assert_str(panel.blast_radius_text()).contains("马克杯").contains("小猪存钱罐")
	panel.select_material("foam_plush")
	assert_str(panel.blast_radius_text()).contains("海绵").contains("粉色便便毛绒玩具").contains("热狗·面包")
	panel.select_item("hotdog", "bun")
	panel.set_tab("item")
	assert_str(panel.blast_radius_text()).contains("仅影响：热狗 · 面包")


func test_new_material_clones_and_assigns_only_to_the_current_part() -> void:
	var panel := _new_panel()
	panel.select_item("hotdog", "sausage")
	var initial := panel.current_draft()
	assert_bool(panel.create_material("soft_shell", "软壳候选")).is_true()
	assert_bool(panel.create_material("soft_shell", "重复名称")).is_false()
	var draft := panel.current_draft()
	assert_str(DuelPhysicsCatalog.validate_snapshot(draft)).is_empty()
	var references := DuelPhysicsCatalog.items_using_material("soft_shell", draft)
	assert_int(references.size()).is_equal(1)
	assert_str(references[0].item_id).is_equal("hotdog")
	assert_str(references[0].part_id).is_equal("sausage")
	var source := DuelPhysicsCatalog.part_profile("hotdog", "sausage", initial)
	var expected := DuelPhysicsCatalog.material(source.material_id, initial)
	expected.label = "软壳候选"
	expected.erase("sample_only")
	assert_dict(DuelPhysicsCatalog.material("soft_shell", draft)).is_equal(expected)


func test_review_url_configures_same_item_comparison_and_frees_previous_scene() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=physics_lab&review=mug,piggy_bank&compare=baseline")
	var lab := shell.active_case as LAB
	assert_bool(lab.is_review_mode()).is_true()
	assert_int(lab.active_mode()).is_equal(LAB.MODE_AB)
	assert_str(lab.review_item_id()).is_equal("mug")
	var arena: DuelArena = lab.get("_arena")
	var race := arena.race
	var initial: Array = race.launch_record().initial
	assert_int(initial.size()).is_equal(2)
	assert_str(initial[0].item).is_equal("mug")
	assert_str(initial[1].item).is_equal("mug")
	assert_str(initial[0].fixture).is_equal(initial[1].fixture)
	assert_str(DuelPhysicsCatalog.validate_snapshot(race.lane_catalogs[0])).is_empty()
	assert_str(DuelPhysicsCatalog.validate_snapshot(race.lane_catalogs[1])).is_empty()
	lab.call("_step_review", 1)
	assert_str(lab.review_item_id()).is_equal("piggy_bank")
	assert_str(race.launch_record().initial[1].item).is_equal("piggy_bank")
	shell.launch("")
	await get_tree().process_frame
	assert_bool(is_instance_valid(lab)).is_false()


func _new_panel() -> PhysicsLabPanel:
	var panel := auto_free(PhysicsLabPanel.new()) as PhysicsLabPanel
	add_child(panel)
	return panel
