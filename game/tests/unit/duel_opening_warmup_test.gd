extends GdUnitTestSuite

const CAST := ["piggy_bank", "penguin_tumbler", "stapler", "soap", "plunger", "rubber_ball"]
const MOTION: Animation = preload("res://levels/duel/duel_opening_motion.tres")


func test_fixed_cast_uses_independent_models_without_gameplay_bodies() -> void:
	var warmup := _warmup()
	var other := _warmup()
	var before := _poses(other)
	assert_int(warmup.get_child_count()).is_equal(6)
	assert_array(warmup.find_children("*", "CollisionObject3D", true, false)).is_empty()
	assert_array(warmup.find_children("*", "Joint3D", true, false)).is_empty()
	for id: String in CAST:
		var model := warmup.get_node(NodePath(id.to_pascal_case())) as Node3D
		assert_str(model.scene_file_path).is_equal(DuelItems.get_item(id).model_path)
		assert_bool(DuelItemModel.meshes(model).size() > 1).is_true()
	warmup.pose_at(2.45, false)
	assert_array(_poses(other)).is_equal(before)
	assert_array(_poses(warmup)).is_not_equal(before)


func test_ball_shadow_stays_on_table_and_shrinks_during_lift() -> void:
	var warmup := _warmup()
	warmup.pose_at(3.3, false)
	var ball := warmup.get_node("RubberBall") as Node3D
	var shadow := ball.get_node("Shadow") as MeshInstance3D
	var start := shadow.global_transform
	assert_object(shadow.material_override).is_instanceof(ShaderMaterial)
	warmup.pose_at(4.43, false)
	assert_float(shadow.global_position.y).is_equal_approx(start.origin.y, 0.0001)
	assert_float(shadow.global_basis.x.length()).is_less(start.basis.x.length())
	assert_float(shadow.global_basis.z.length()).is_less(start.basis.z.length())
	warmup.pose_at(3.3, false)
	assert_bool(shadow.global_transform.is_equal_approx(start)).is_true()


func test_random_seek_restores_all_parts_and_clamps_both_ends() -> void:
	var warmup := _warmup()
	var first := _poses(warmup)
	for t: float in [0.13, 0.35, 0.73, 1.18, 1.96, 2.68, 3.02, 3.21, 3.37, 4.8]:
		warmup.pose_at(t, false)
		var sample := _poses(warmup)
		warmup.pose_at(5.1, true)
		warmup.pose_at(0.12, false)
		warmup.pose_at(t, false)
		assert_array(_poses(warmup)).is_equal(sample)
	warmup.pose_at(-1.0, false)
	assert_array(_poses(warmup)).is_equal(first)
	warmup.pose_at(5.1, false)
	var last := _poses(warmup)
	warmup.pose_at(99.0, false)
	assert_array(_poses(warmup)).is_equal(last)


func test_both_closures_rotate_all_six_arm_meshes_about_real_pin() -> void:
	var warmup := _warmup()
	var stapler := warmup.get_node("Stapler") as Node3D
	var pin := stapler.get_node("hinge_pin") as MeshInstance3D
	var pivot := pin.transform * pin.get_aabb().get_center()
	var recorded_pin: Vector3 = MOTION.get_meta("hinge_pin")
	assert_bool(pivot.is_equal_approx(recorded_pin)).is_true()
	var rest := stapler.transform
	for tick: int in [0, 9, 14, 26, 31, 34]:
		warmup.pose_at(2.9 + tick * 0.4 / 34.0, false)
		assert_bool(stapler.transform.is_equal_approx(rest)).is_true()
		for id: String in ["pad", "base", "anvil", "hinge_block", "hinge_pin"]:
			var fixed := stapler.get_node(NodePath(id)) as Node3D
			assert_bool(fixed.transform.is_equal_approx(Transform3D.IDENTITY)).is_true()
		var expected: float = MOTION.track_get_key_value(2, tick)
		if tick in [9, 26]:
			assert_float(rad_to_deg(expected)).is_between(-33.0, -29.0)
		elif tick != 0:
			assert_float(rad_to_deg(expected)).is_between(4.0, 5.5)
		var parts := ["arm_lower", "arm_upper", "channel", "jaw_core", "jaw_left", "jaw_right"]
		for id: String in parts:
			var moving := stapler.get_node(NodePath(id)) as Node3D
			assert_float((moving.transform * pivot).distance_to(pivot)).is_less(0.00001)
			assert_bool(moving.basis.is_equal_approx(Basis(Vector3.RIGHT, expected))).is_true()


func test_penguin_follows_low_center_of_mass_sample_and_returns_upright() -> void:
	var warmup := _warmup()
	var penguin := warmup.get_node("PenguinTumbler") as Node3D
	var center: Vector3 = MOTION.get_meta("penguin_center_of_mass")
	var item := DuelItems.get_item("penguin_tumbler")
	assert_bool(center.is_equal_approx(item.center_of_mass)).is_true()
	assert_float(center.y).is_less(0.0)
	var home := penguin.position
	warmup.pose_at(0.95 + 0.2 / 3.0, false)
	assert_float(penguin.position.x).is_less(home.x - 0.06)
	assert_float(penguin.rotation_degrees.z).is_greater(30.0)
	warmup.pose_at(0.95 + 0.7 / 3.0, false)
	assert_float(penguin.position.x).is_greater(home.x + 0.04)
	assert_float(penguin.rotation_degrees.z).is_less(-20.0)
	var sampled: Quaternion = MOTION.track_get_key_value(1, 42)
	assert_bool(penguin.basis.is_equal_approx(Basis(sampled))).is_true()
	warmup.pose_at(0.95 + 0.7 / 3.0, true)
	assert_float(absf(penguin.rotation_degrees.z)).is_less(15.0)
	warmup.pose_at(1.75, false)
	assert_float(rad_to_deg(penguin.basis.y.angle_to(Vector3.UP))).is_less(1.0)
	assert_float(absf(penguin.position.x - home.x)).is_less(0.002)


func test_visual_moves_and_stationary_reduced_camera() -> void:
	var warmup := _warmup()
	var pig := warmup.get_node("PiggyBank") as Node3D
	var soap := warmup.get_node("Soap") as Node3D
	var plunger := warmup.get_node("Plunger") as Node3D
	var start := pig.position
	var soap_start := soap.position
	var plunger_start := plunger.position
	warmup.pose_at(0.13, false)
	assert_float(pig.position.x).is_less(start.x)
	assert_float(pig.position.y).is_greater(start.y)
	warmup.pose_at(0.35, false)
	assert_float(pig.position.x).is_greater(start.x)
	warmup.pose_at(0.73, false)
	assert_float(pig.position.z).is_greater(start.z + 0.05)
	warmup.pose_at(1.96, false)
	assert_float(plunger.position.y).is_greater(plunger_start.y + 0.08)
	assert_float(absf(plunger.rotation.z)).is_greater(0.05)
	assert_bool((plunger.get_node("handle") as Node3D).transform == Transform3D.IDENTITY).is_true()
	warmup.pose_at(2.08, false)
	assert_bool(plunger.position.is_equal_approx(plunger_start)).is_true()
	var landed := plunger.basis
	assert_float(absf(landed.y.x)).is_greater(0.9)
	warmup.pose_at(2.39, false)
	assert_float(plunger.position.z).is_greater(plunger_start.z + 0.1)
	assert_float(landed.y.dot(plunger.basis.y)).is_greater(0.9)
	assert_float(landed.x.angle_to(plunger.basis.x)).is_greater(1.0)
	warmup.pose_at(2.82, false)
	assert_float(soap.position.z).is_greater(soap_start.z + 0.08)
	assert_float(soap.position.x).is_less(soap_start.x - 0.03)
	assert_float(absf(soap.rotation.y)).is_less(0.2)
	warmup.pose_at(3.3, false)
	var ball := warmup.get_node("RubberBall") as Node3D
	assert_bool(ball.visible).is_true()
	assert_float(ball.position.y).is_equal_approx(0.0816, 0.0001)
	var home := ball.position
	warmup.pose_at(3.53, false)
	assert_float(ball.position.y).is_greater(home.y + 0.04)
	warmup.pose_at(3.95, false)
	assert_float(ball.scale.y).is_between(0.84, 0.90)
	assert_float(ball.position.z).is_greater(home.z + 0.07)
	var first := ball.position
	warmup.pose_at(3.98, false)
	assert_float(ball.position.distance_to(first)).is_greater(0.001)
	warmup.pose_at(4.43, false)
	assert_float(ball.scale.y).is_greater(1.22)
	warmup.pose_at(5.1, false)
	assert_float(ball.position.y).is_greater(home.y + 0.24)
	warmup.pose_at(3.2, true)
	for model: Node3D in warmup.get_children():
		assert_bool(model.visible).is_true()
	assert_dict(warmup.camera_at(0.0, true)).is_equal(warmup.camera_at(3.2, true))


func test_world_camera_frames_the_featured_meshes_on_both_phone_sizes() -> void:
	var game := DuelMatch.new(DuelItems.validated_fixture_ids(), 723)
	game.start_match()
	var warmup := _warmup()
	warmup.position = Vector3(-4.0, 0.78, 1.2)
	var viewport := auto_free(SubViewport.new()) as SubViewport
	add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	var shots := {
		"piggy_bank": [0.0, 0.13, 0.35, 0.58, 0.73, 0.94],
		"penguin_tumbler": [0.95, 1.02, 1.18, 1.33, 1.74],
		"plunger": [1.75, 1.96, 2.08, 2.16, 2.39],
		"soap": [2.40, 2.54, 2.68, 2.76, 2.89],
		"stapler": [2.90, 3.01, 3.07, 3.21, 3.29],
		"rubber_ball": [3.30, 3.60, 3.94, 4.43, 4.75, 5.10],
	}
	for size: Vector2i in [Vector2i(360, 640), Vector2i(390, 844)]:
		viewport.size = size
		var hud := auto_free(DuelStageHud.new()) as DuelStageHud
		hud.size = Vector2(size)
		add_child(hud)
		hud.present(game.snapshot())
		var caption := hud.find_child("OpeningCaption", true, false) as Control
		for id: String in shots:
			var model := warmup.get_node(NodePath(id.to_pascal_case())) as Node3D
			for time: float in shots[id]:
				warmup.pose_at(time, false)
				for actor: Node3D in warmup.get_children():
					assert_bool(actor.visible).is_equal(actor == model)
				var shot := warmup.camera_at(time, false)
				camera.look_at_from_position(shot.eye, shot.target)
				camera.fov = shot.fov
				var bounds := _screen_bounds(camera, model)
				var message := "%s @ %s s, %s 超出 %s" % [id, time, bounds, size]
				assert_bool(Rect2(Vector2.ZERO, Vector2(size)).encloses(bounds)) \
						.override_failure_message(message) \
						.is_true()
				assert_float(bounds.size.x).override_failure_message(message).is_greater(
					size.x * 0.45
				)
				if id == "plunger":
					hud.seek_opening(DuelOpeningFilm.WARMUP + time)
					assert_bool(caption.visible).is_true()
					assert_float(bounds.end.y) \
							.override_failure_message("吸盘被字幕挡住 %s @ %s s" % [size, time]) \
							.is_less(caption.position.y)


func test_lift_cut_matches_projected_center_outline_and_tremor() -> void:
	var warmup := _warmup()
	warmup.position = Vector3(-1.18, 0.78, -1.85)
	var film := DuelOpeningFilm.new()
	var viewport := auto_free(SubViewport.new()) as SubViewport
	add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	var actor := DuelItemModel.create(DuelItems.get_item("rubber_ball"))
	viewport.add_child(actor)
	for reduced: bool in [false, true]:
		for size: Vector2i in [Vector2i(360, 640), Vector2i(390, 844)]:
			viewport.size = size
			warmup.pose_at(5.1, reduced)
			var shot := warmup.camera_at(5.1, reduced)
			camera.look_at_from_position(shot.eye, shot.target)
			camera.fov = shot.fov
			var center := camera.unproject_position(warmup.ball_center())
			var ball := warmup.get_node("RubberBall") as Node3D
			var outline := _screen_bounds(camera, ball)
			var summit := film.camera_at(DuelOpeningFilm.frame_at(8.3), size.aspect(), reduced)
			camera.transform = summit.transform
			camera.fov = summit.fov
			actor.transform = film.actor(8.3, reduced)
			var after := camera.unproject_position(actor.position)
			assert_float(center.distance_to(after)).is_less(0.01)
			assert_float(outline.size.distance_to(_screen_bounds(camera, actor).size)).is_less(0.01)
			assert_bool(actor.basis.is_equal_approx(ball.basis)).is_true()
			# 切点两侧各取一帧，防止两个机位虽然匹配，横向摆动却掩盖转场。
			var next := film.camera_at(-16, size.aspect(), reduced)
			camera.transform = next.transform
			camera.fov = next.fov
			var next_ball := film.actor(8.3 + 1.0 / 30, reduced)
			var following := camera.unproject_position(next_ball.origin)
			warmup.pose_at(5.1 - 1.0 / 30, reduced)
			var prior := warmup.camera_at(5.1 - 1.0 / 30, reduced)
			camera.look_at_from_position(prior.eye, prior.target)
			camera.fov = prior.fov
			var before := camera.unproject_position(warmup.ball_center())
			# 两侧颤动方向相反，不能用一颗静止的球通过切点检查。
			assert_float((before.x - after.x) * (following.x - after.x)).is_greater(0.0)
			assert_float(absf(before.x - after.x)).is_greater(0.01)
			assert_float(absf(before.x - after.x)).is_less(size.x * 0.02)
			assert_float(absf(following.x - after.x)).is_less(size.x * 0.02)


func test_gate_delay_and_victory_leave_both_physics_anchors_intact() -> void:
	var film := DuelOpeningFilm.new()
	var result := film.result.duplicate(true)
	var start := film.pose(0, 0)
	var soap_start := film.pose(0, 1)
	for t: float in [9.1, 9.2, 9.4, 9.6, 9.7]:
		assert_bool(film.pose(DuelOpeningFilm.frame_at(t), 0).is_equal_approx(start)).is_true()
		assert_bool(film.pose(DuelOpeningFilm.frame_at(t), 1).is_equal_approx(soap_start)).is_true()
	assert_float(film.actor(9.19, false).basis.y.length()).is_less(0.7)
	assert_float(film.actor(9.4, false).origin.y).is_greater(start.origin.y + 0.05)
	assert_float(film.actor(10.2, false).origin.y).is_less(start.origin.y - 0.10)
	var stop := film.pose(184, 0)
	var soap_stop := film.pose(184, 1)
	for t: float in [16.33, 16.70]:
		var jump := film.actor(t, false)
		assert_float(jump.origin.y).is_greater(stop.origin.y + 0.16)
		assert_float(jump.origin.z).is_equal(stop.origin.z)
		assert_float(film.actor(t, true).origin.y).is_less(jump.origin.y)
		assert_bool(film.pose(DuelOpeningFilm.frame_at(t), 0).is_equal_approx(stop)).is_true()
		assert_bool(film.pose(DuelOpeningFilm.frame_at(t), 1).is_equal_approx(soap_stop)).is_true()
	assert_bool(film.actor(17.0, false).is_equal_approx(stop)).is_true()
	assert_dict(film.result).is_equal(result)


func _screen_bounds(camera: Camera3D, model: Node3D) -> Rect2:
	var bounds := Rect2(camera.unproject_position(model.global_position), Vector2.ZERO)
	for mesh: MeshInstance3D in DuelItemModel.meshes(model):
		if mesh.name == &"Shadow":
			continue
		var vertices: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var frame := mesh.global_transform
		for vertex: Vector3 in vertices:
			bounds = bounds.expand(camera.unproject_position(frame * vertex))
	return bounds


func _warmup() -> DuelOpeningWarmup:
	var warmup := auto_free(DuelOpeningWarmup.new()) as DuelOpeningWarmup
	add_child(warmup)
	return warmup


func _poses(warmup: DuelOpeningWarmup) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	for part: Node3D in warmup.find_children("*", "Node3D", true, false):
		poses.append(part.transform)
	return poses
