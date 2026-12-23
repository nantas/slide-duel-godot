extends GdUnitTestSuite

const VIEW_TABLE := DuelPosePresets.View.TABLETOP
const VIEW_PREP := DuelPosePresets.View.PREPARE


func test_only_rubber_ball_is_hidden_and_balloon_uses_flip_template() -> void:
	var all_items: Array[String] = []
	all_items.append_array(DuelItems.IDS)
	all_items.append_array(DuelItems.SAMPLE_IDS)
	assert_int(all_items.size()).is_equal(15)
	for id: String in all_items:
		if id == "rubber_ball":
			assert_bool(DuelPosePresets.supports_item(id)).is_false()
			assert_str(DuelPosePresets.template_of(id)).is_equal("hidden")
			assert_array(DuelPosePresets.presets_for(id, VIEW_TABLE)).is_empty()
			assert_array(DuelPosePresets.presets_for(id, VIEW_PREP)).is_empty()
		else:
			assert_bool(DuelPosePresets.supports_item(id)).is_true()
			var presets := DuelPosePresets.presets_for(id, VIEW_TABLE)
			assert_int(presets.size()).is_equal(5)
			assert_array(
				presets.map(
					func(p: Dictionary) -> String:
						return p.id,
				)
			).is_equal(["left", "front", "default", "back", "right"])
			var label_map := {
				"A": ["朝左", "朝前", "原样", "朝后", "朝右"],
				"B": ["左倒", "前倾", "原样", "后倾", "右倒"],
				"C": ["左斜", "前倾", "原样", "后倾", "右斜"],
			}
			var expected_labels: Array = label_map[DuelPosePresets.template_of(id)]
			assert_array(
				presets.map(
					func(p: Dictionary) -> String:
						return p.label,
				)
			).is_equal(expected_labels)
			assert_bool(presets[2].quaternion.is_equal_approx(Quaternion.IDENTITY)).is_true()
	assert_str(DuelPosePresets.template_of("balloon")).is_equal("B")
	assert_bool(DuelPosePresets.supports_item("")).is_false()


func test_group_a_side_lying_iconic_ends_point_left_front_back_right_in_both_views() -> void:
	var iconic_axes := {
		"microphone": Vector3.UP,
		"plunger": Vector3.DOWN,
		"piggy_bank": Vector3.BACK,
		"nunchaku": Vector3.UP,
	}
	var table_dirs := {
		"left": Vector3.LEFT,
		"right": Vector3.RIGHT,
		"front": Vector3.FORWARD,
		"back": Vector3.BACK,
	}
	var prep_dirs := {
		"left": Vector3.RIGHT,
		"right": Vector3.LEFT,
		"front": Vector3.BACK,
		"back": Vector3.FORWARD,
	}
	for id: String in iconic_axes:
		assert_str(DuelPosePresets.template_of(id)).is_equal("A")
		var local_axis: Vector3 = iconic_axes[id]
		assert_bool(
			DuelPosePresets
			.orientation(id, "default", VIEW_TABLE)
			.is_equal_approx(Quaternion.IDENTITY)
		).is_true()
		for preset_id: String in table_dirs:
			var q_table := DuelPosePresets.orientation(id, preset_id, VIEW_TABLE)
			assert_bool(q_table.is_normalized()).is_true()
			var world_dir := Basis(q_table) * local_axis
			assert_bool(world_dir.is_equal_approx(table_dirs[preset_id])) \
					.override_failure_message("%s tabletop %s expected %s got %s"
			% [id, preset_id, table_dirs[preset_id], world_dir]) \
					.is_true()
			var q_prep := DuelPosePresets.orientation(id, preset_id, VIEW_PREP)
			assert_bool(q_prep.is_normalized()).is_true()
			var prep_dir := Basis(q_prep) * local_axis
			assert_bool(prep_dir.is_equal_approx(prep_dirs[preset_id])) \
					.override_failure_message("%s prepare %s expected %s got %s"
			% [id, preset_id, prep_dirs[preset_id], prep_dir]) \
					.is_true()
		# 双截棍两根棍子（局部 X 轴）在四个平躺姿态中保持水平贴面。
		if id == "nunchaku":
			for preset_id: String in table_dirs:
				var q := DuelPosePresets.orientation(id, preset_id, VIEW_TABLE)
				assert_float(absf((Basis(q) * Vector3.RIGHT).y)).is_equal_approx(0.0, 0.0001)
		# 小猪存钱罐在四个侧躺姿态中背部（局部 +Y）水平朝侧，处于侧躺状态。
		if id == "piggy_bank":
			for preset_id: String in table_dirs:
				var q := DuelPosePresets.orientation(id, preset_id, VIEW_TABLE)
				assert_float(absf((Basis(q) * Vector3.UP).y)).is_equal_approx(0.0, 0.0001)


func test_group_b_flip_template_tilts_90_side_and_60_fore_aft_including_balloon() -> void:
	var expected_b := [
		"mug",
		"penguin_tumbler",
		"poop_plush",
		"paper_ball",
		"book",
		"sponge",
		"balloon",
		"hotdog",
	]
	for id: String in expected_b:
		assert_str(DuelPosePresets.template_of(id)).is_equal("B")
		var q_left := DuelPosePresets.orientation(id, "left", VIEW_TABLE)
		var q_right := DuelPosePresets.orientation(id, "right", VIEW_TABLE)
		var q_front := DuelPosePresets.orientation(id, "front", VIEW_TABLE)
		var q_back := DuelPosePresets.orientation(id, "back", VIEW_TABLE)
		assert_bool((Basis(q_left) * Vector3.UP).is_equal_approx(Vector3.LEFT)).is_true()
		assert_bool((Basis(q_right) * Vector3.UP).is_equal_approx(Vector3.RIGHT)).is_true()
		var front_up := Basis(q_front) * Vector3.UP
		var back_up := Basis(q_back) * Vector3.UP
		assert_float(front_up.angle_to(Vector3.UP)).is_equal_approx(PI / 3.0, 0.0001)
		assert_float(front_up.z).is_less(-0.8)
		assert_float(back_up.angle_to(Vector3.UP)).is_equal_approx(PI / 3.0, 0.0001)
		assert_float(back_up.z).is_greater(0.8)
		# 准备视角旋转 180° 后左右与前后严格镜像。
		var prep_left := DuelPosePresets.orientation(id, "left", VIEW_PREP)
		assert_bool(prep_left.is_equal_approx(q_right)).is_true()
		var prep_right := DuelPosePresets.orientation(id, "right", VIEW_PREP)
		assert_bool(prep_right.is_equal_approx(q_left)).is_true()
		var prep_front := DuelPosePresets.orientation(id, "front", VIEW_PREP)
		assert_bool(prep_front.is_equal_approx(q_back)).is_true()
		var prep_back := DuelPosePresets.orientation(id, "back", VIEW_PREP)
		assert_bool(prep_back.is_equal_approx(q_front)).is_true()


func test_group_c_diagonal_45_yaw_and_60_fore_aft_for_soap_and_stapler() -> void:
	for id: String in ["soap", "stapler"]:
		assert_str(DuelPosePresets.template_of(id)).is_equal("C")
		var q_left := DuelPosePresets.orientation(id, "left", VIEW_TABLE)
		var q_right := DuelPosePresets.orientation(id, "right", VIEW_TABLE)
		var q_front := DuelPosePresets.orientation(id, "front", VIEW_TABLE)
		var q_back := DuelPosePresets.orientation(id, "back", VIEW_TABLE)
		assert_bool((Basis(q_left) * Vector3.UP).is_equal_approx(Vector3.UP)).is_true()
		assert_bool((Basis(q_right) * Vector3.UP).is_equal_approx(Vector3.UP)).is_true()
		var left_fwd := Basis(q_left) * Vector3.FORWARD
		var right_fwd := Basis(q_right) * Vector3.FORWARD
		assert_float(left_fwd.angle_to(Vector3.FORWARD)).is_equal_approx(PI * 0.25, 0.0001)
		assert_float(left_fwd.x).is_less(-0.7)
		assert_float(right_fwd.angle_to(Vector3.FORWARD)).is_equal_approx(PI * 0.25, 0.0001)
		assert_float(right_fwd.x).is_greater(0.7)
		var front_up := Basis(q_front) * Vector3.UP
		var back_up := Basis(q_back) * Vector3.UP
		assert_float(front_up.angle_to(Vector3.UP)).is_equal_approx(PI / 3.0, 0.0001)
		assert_float(front_up.z).is_less(-0.8)
		assert_float(back_up.angle_to(Vector3.UP)).is_equal_approx(PI / 3.0, 0.0001)
		assert_float(back_up.z).is_greater(0.8)
		# 准备视角下前方向为 +Z，左偏 45° 依然是绕 +Y 正转 45°，前后倾互换。
		var prep_left := DuelPosePresets.orientation(id, "left", VIEW_PREP)
		assert_bool(prep_left.is_equal_approx(q_left)).is_true()
		var prep_right := DuelPosePresets.orientation(id, "right", VIEW_PREP)
		assert_bool(prep_right.is_equal_approx(q_right)).is_true()
		var prep_front := DuelPosePresets.orientation(id, "front", VIEW_PREP)
		assert_bool(prep_front.is_equal_approx(q_back)).is_true()
		var prep_back := DuelPosePresets.orientation(id, "back", VIEW_PREP)
		assert_bool(prep_back.is_equal_approx(q_front)).is_true()


func test_match_preset_handles_double_cover_and_tabletop_to_prepare_world_continuity() -> void:
	var all_items: Array[String] = []
	all_items.append_array(DuelItems.IDS)
	all_items.append_array(DuelItems.SAMPLE_IDS)
	for id: String in all_items:
		if not DuelPosePresets.supports_item(id):
			continue
		for preset_id: String in DuelPosePresets.IDS:
			var q_world := DuelPosePresets.orientation(id, preset_id, VIEW_TABLE)
			assert_str(DuelPosePresets.match_preset(id, q_world, VIEW_TABLE)).is_equal(preset_id)
			assert_str(DuelPosePresets.match_preset(id, -q_world, VIEW_TABLE)).is_equal(preset_id)
			# 世界姿态原样带入准备阶段后，必能精确命中一个准备阶段预设。
			var prep_match := DuelPosePresets.match_preset(id, q_world, VIEW_PREP)
			assert_bool(prep_match in DuelPosePresets.IDS).is_true()
			var q_prep := DuelPosePresets.orientation(id, prep_match, VIEW_PREP)
			assert_bool(Basis(q_prep).is_equal_approx(Basis(q_world))).is_true()
