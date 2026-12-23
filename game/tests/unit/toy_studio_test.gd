extends GdUnitTestSuite

const SHELL := preload("res://scenes/preview_shell.tscn")
const STUDIO := preload("res://playtests/toy_studio.gd")
const FINISH := STUDIO.STAGE.StudioArena.Finish


func test_portrait_turntable_drag_reset_and_comparison_controls() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	assert_str(shell.active_case_id).is_equal("duel_main")
	shell.open_query("?case=toy_studio")
	var studio := shell.active_case as STUDIO
	var stage := studio.stage
	var window := get_window()
	var previous := window.size
	for screen: Vector2i in [Vector2i(360, 640), Vector2i(390, 844)]:
		window.size = screen
		await get_tree().process_frame
		await get_tree().process_frame
		assert_vector(studio.size).is_equal(Vector2(screen))
		for button: Button in studio.find_children("*", "Button", false, false):
			if button.visible:
				var rect := button.get_global_rect()
				assert_bool(studio.get_global_rect().encloses(rect)).is_true()
				assert_bool(stage.get_global_rect().intersects(rect)).is_false()
				assert_float(minf(rect.size.x, rect.size.y)).is_greater_equal(44)
	assert_str(stage.item_id).is_equal("piggy_bank")
	assert_int(stage.pixels.pixel_scale).is_equal(1)
	var model := stage.display.get_child(0) as Node3D
	var initial := model.transform
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = stage.get_global_rect().get_center()
	window.push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(40, 16)
	drag.position = touch.position + drag.relative
	window.push_input(drag, true)
	touch.position = drag.position
	touch.pressed = false
	window.push_input(touch, true)
	var turned := model.transform
	assert_bool(turned.is_equal_approx(initial)).is_false()
	var mesh := DuelItemModel.meshes(model)[0]
	var material := mesh.get_active_material(0)
	for key: Key in [KEY_P, KEY_M, KEY_B]:
		_press(key)
	assert_bool(model.transform.is_equal_approx(turned)).is_true()
	assert_int(stage.pixels.pixel_scale).is_equal(2)
	assert_bool(stage.dark and stage.arena.finish == FINISH.ORIGINAL).is_true()
	assert_bool(mesh.get_active_material(0) == material).is_false()
	_tap(studio.get_node("Reset"))
	var reset := stage.display.get_child(0) as Node3D
	assert_bool(reset.transform.is_equal_approx(initial)).is_true()
	assert_bool(stage.dark and stage.arena.finish == FINISH.ORIGINAL and stage.pixel).is_true()
	_press(KEY_M)
	assert_int(stage.arena.finish).is_equal(FINISH.PLAIN)
	var shell_mesh := reset.get_node("shell") as MeshInstance3D
	var plain := shell_mesh.get_active_material(0) as ShaderMaterial
	assert_vector(plain.get_shader_parameter("strip")).is_equal(Vector3.ZERO)
	_press(KEY_M)
	assert_int(stage.arena.finish).is_equal(FINISH.GRADIENT)
	var graded := shell_mesh.get_active_material(0) as ShaderMaterial
	assert_object(graded.shader).is_same(plain.shader)
	assert_float(graded.get_shader_parameter("strip").x).is_greater(0.0)
	shell.launch("")
	window.size = previous


func test_studio_composites_the_transparent_view_with_premultiplied_alpha() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&mode=group")
	var studio := shell.active_case as STUDIO
	var pixels := studio.stage.pixels
	var screens := pixels.find_children("*", "TextureRect", false, false)
	var screen := screens[DuelPixelViewport.PLAYER] as TextureRect
	var view := pixels.views[DuelPixelViewport.PLAYER]
	assert_object(screen.texture).is_same(view.get_texture())
	assert_bool(view.transparent_bg).is_true()
	assert_int(view.msaa_3d).is_equal(Viewport.MSAA_4X)
	var blend := screen.material as CanvasItemMaterial
	assert_object(blend).is_not_null()
	if blend != null:
		assert_int(blend.blend_mode).is_equal(CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA)
	shell.launch("")


func test_group_and_table_show_the_three_real_models() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query(
		"?case=toy_studio&mode=group&item=rubber_ball&material=original&bg=dark&pixel=1"
	)
	var studio := shell.active_case as STUDIO
	var stage := studio.stage
	assert_str(stage.item_id).is_equal("rubber_ball")
	assert_bool(stage.dark and stage.arena.finish == FINISH.ORIGINAL and stage.pixel).is_true()
	assert_int(stage.display.get_child_count()).is_equal(3)
	for model: Node3D in stage.display.get_children():
		assert_bool(DuelItemModel.meshes(model).is_empty()).is_false()
	_press(KEY_3)
	assert_bool(stage.arena.table.is_visible_in_tree()).is_true()
	assert_vector(stage.pixels.size).is_equal(studio.size)
	for id: String in ["piggy_bank", "penguin_tumbler", "rubber_ball"]:
		var body := stage.arena.table.body_for(id)
		assert_str(body.item.id).is_equal(id)
		var point := stage.pixels.cameras[0].unproject_position(body.global_position)
		var screen := stage.pixels.global_position + point * stage.pixels.pixel_scale
		assert_bool(stage.get_global_rect().has_point(screen)).is_true()
	_press(KEY_2)
	_tap(studio.get_node("PenguinTumbler"))
	assert_str(stage.mode).is_equal("solo")
	assert_str(stage.item_id).is_equal("penguin_tumbler")
	assert_int(stage.display.get_child_count()).is_equal(1)


func test_studio_switches_sets_without_changing_view_or_material() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&item=mug&bg=dark")
	var studio := shell.active_case as STUDIO
	var stage := studio.stage
	assert_str(stage.item_id).is_equal("mug")
	assert_bool(studio.get_node("Mug").visible).is_true()
	assert_bool(studio.get_node("PiggyBank").visible).is_false()
	var body := stage.display.get_child(0).get_node("body") as MeshInstance3D
	var glaze := body.get_active_material(0) as ShaderMaterial
	assert_object(glaze.shader).is_same(DuelVisuals.TOY_SHADER)
	assert_float(glaze.get_shader_parameter("strip").x).is_greater(0.0)
	_press(KEY_S)
	assert_str(stage.item_id).is_equal("microphone")
	var grille := stage.display.get_child(0).get_node("grille") as MeshInstance3D
	var paint := grille.get_active_material(0) as ShaderMaterial
	assert_object(paint.get_shader_parameter("pattern")).is_same(
		load(DuelItems.get_item("microphone").texture_path)
	)
	_press(KEY_2)
	assert_int(stage.display.get_child_count()).is_equal(3)
	_press(KEY_M)
	assert_int(stage.arena.finish).is_equal(FINISH.ORIGINAL)
	_tap(studio.get_node("Next"))
	assert_int(stage.arena.finish).is_equal(FINISH.ORIGINAL)
	assert_str(stage.mode).is_equal("group")
	assert_int(stage.display.get_child_count()).is_equal(2)
	assert_bool(stage.dark).is_true()
	assert_bool(studio.get_node("Book").visible).is_false()
	_press(KEY_3)
	for id: String in ["stapler", "balloon"]:
		assert_str(stage.arena.table.body_for(id).item.id).is_equal(id)
	for first: String in ["paper_ball", "soap", "hotdog"]:
		_press(KEY_N)
		assert_str(stage.item_id).is_equal(first)
		assert_str(stage.mode).is_equal("table")
		assert_int(stage.arena.finish).is_equal(FINISH.ORIGINAL)
	_press(KEY_N)
	assert_str(stage.item_id).is_equal("piggy_bank")
	assert_str(stage.mode).is_equal("table")
	shell.launch("")


func test_every_item_is_selectable_in_one_studio_set() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&item=poop_plush&mode=group")
	var studio := shell.active_case as STUDIO
	var stage := studio.stage
	assert_str(stage.item_id).is_equal("poop_plush")
	var seen: Array[String] = []
	for group: int in STUDIO.STAGE.GROUPS.size():
		assert_int(stage.display.get_child_count()).is_equal(stage.lineup().size())
		for id: String in stage.lineup():
			var button := studio.get_node(NodePath(id.to_pascal_case())) as Button
			assert_bool(button.is_visible_in_tree()).is_true()
			_tap(button)
			assert_str(stage.item_id).is_equal(id)
			assert_str(stage.mode).is_equal("solo")
			assert_str(stage.display.get_child(0).scene_file_path).is_equal(
				DuelItems.get_item(id).model_path
			)
			seen.append(id)
			_press(KEY_2)
		_tap(studio.get_node("Next"))
	assert_array(seen).contains_exactly_in_any_order(DuelItems.DISPLAY_IDS + DuelItems.SAMPLE_IDS)
	shell.launch("")


func test_plunger_starts_across_the_track_and_turns_around_its_shaft() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&item=plunger")
	var studio := shell.active_case as STUDIO
	var model := studio.stage.display.get_child(0) as Node3D
	var start := model.basis
	assert_float(absf(start.y.x)).is_greater(0.8)
	_press(KEY_T)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_vector(model.basis.y).is_equal(start.y)
	assert_bool(model.basis.x.is_equal_approx(start.x)).is_false()
	_press(KEY_4)
	var race := studio.stage.arena.race
	var launch: Dictionary = race.launch_record().initial[0]
	assert_float(absf(launch.transform.basis.y.x)).is_greater(0.999)
	assert_vector(launch.spin).is_equal(Vector3.ZERO)
	shell.launch("")


func test_jointed_studio_keeps_the_chain_and_all_materials_when_switching_views() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&item=nunchaku")
	var studio := shell.active_case as STUDIO
	var stage := studio.stage
	assert_str(stage.item_id).is_equal("nunchaku")
	_check_chain(stage.display)
	_press(KEY_2)
	_check_chain(stage.display)
	_press(KEY_3)
	_check_chain(stage.arena.table.body_for("nunchaku"))
	_press(KEY_4)
	var race := stage.arena.race
	assert_int(race.lane_bodies(0).size()).is_equal(2)
	_check_chain(race.lane_body(0))
	for id: String in ["nunchaku", "hotdog"]:
		_tap(studio.get_node(NodePath(id.to_pascal_case())))
		await get_tree().physics_frame
		await get_tree().physics_frame
		var bodies := race.lane_bodies(0)
		var step := race.steps
		assert_int(bodies.size()).is_equal(2)
		if id == "hotdog":
			assert_str(race.launch_record().initial[0].fixture).is_equal("hotdog_cradled")
		for mode: int in [FINISH.ORIGINAL, FINISH.PLAIN, FINISH.GRADIENT]:
			_press(KEY_M)
			assert_int(race.steps).is_equal(step)
			assert_array(race.lane_bodies(0)).is_equal(bodies)
			for body: DuelBody in bodies:
				var part := body.get_node(NodePath(body.part_id())) as Node3D
				for mesh: MeshInstance3D in DuelItemModel.meshes(part):
					for surface: int in mesh.mesh.get_surface_count():
						_check_finish(mesh.get_active_material(surface), mode)
			if id == "nunchaku":
				_check_chain(bodies[0], mode)
		_tap(studio.get_node("Reset"))
		assert_int(race.lane_bodies(0).size()).is_equal(2)
	shell.launch("")


func test_slide_keeps_the_ball_and_the_track_below_it_in_frame() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&mode=slide&item=rubber_ball")
	var studio := shell.active_case as STUDIO
	var stage := studio.stage
	var camera := stage.pixels.cameras[0]
	var body := stage.arena.race.lane_body(0)
	var radius := body.item.dimensions.y * 0.5
	var window := get_window()
	var previous := window.size
	for screen: Vector2i in [Vector2i(360, 640), Vector2i(390, 844)]:
		window.size = screen
		await get_tree().process_frame
		stage.reset()
		body = stage.arena.race.lane_body(0)
		for step: int in 120:
			if step % 6 == 0:
				stage.frame_shot()
				var center := body.global_position
				var deck := DuelTrack.frame(DuelTrack.distance_at(center.z)).origin
				deck.x = center.x
				assert_bool(camera.is_position_in_frustum(center + Vector3.UP * radius)).is_true()
				assert_bool(camera.is_position_in_frustum(deck)) \
						.override_failure_message("轨面出画 %s 第 %d 步" % [screen, step]) \
						.is_true()
			await get_tree().physics_frame
	window.size = previous


func test_slide_uses_selected_body_and_restarts_from_the_same_pose() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&mode=slide&item=piggy_bank")
	var studio := shell.active_case as STUDIO
	var race := studio.stage.arena.race
	for id: String in ["piggy_bank", "penguin_tumbler", "rubber_ball"]:
		_tap(studio.get_node(NodePath(id.to_pascal_case())))
		var doors := studio.stage.arena.get_node("LaunchDoors") as Node3D
		assert_bool(doors.is_visible_in_tree()).is_false()
		var initial: Array = race.launch_record().initial
		assert_int(initial.size()).is_equal(1)
		assert_str(initial[0].item).is_equal(id)
		for tick: int in 8:
			await get_tree().physics_frame
		assert_int(race.state).is_equal(DuelRace.State.RUNNING)
		var body := race.lane_body(0)
		assert_bool(body.position.is_equal_approx(initial[0].transform.origin)).is_false()
		var step := race.steps
		_press(KEY_M)
		assert_int(race.steps).is_equal(step)
		assert_bool(body == race.lane_body(0)).is_true()
		_tap(studio.get_node("Reset"))
		assert_int(race.state).is_equal(DuelRace.State.QUEUED)
		assert_array(race.launch_record().initial).is_equal(initial)
	for tick: int in 900:
		await get_tree().physics_frame
		if race.state in [DuelRace.State.ABORTED, DuelRace.State.FINISHED]:
			break
	assert_dict(race.first_anomaly()).is_empty()
	assert_int(race.state).is_equal(DuelRace.State.FINISHED)
	assert_float(race.telemetry(0).s).is_greater(0.0)
	_press(KEY_1)
	assert_int(race.state).is_equal(DuelRace.State.EMPTY)
	assert_str(studio.stage.item_id).is_equal("rubber_ball")


func test_hotdog_flat_slide_rolls_the_bun_from_rest_and_repeats() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&mode=slide&item=hotdog&pose=flat")
	var studio := shell.active_case as STUDIO
	var race := studio.stage.arena.race
	var initial: Array = race.launch_record().initial
	assert_str(initial[0].fixture).is_equal(DuelItems.baseline_fixture("hotdog").id)
	assert_vector(initial[0].spin).is_equal(Vector3.ZERO)
	assert_vector(initial[0].velocity).is_equal(Vector3.ZERO)
	var bun := race.lane_body(0)
	assert_str(bun.part_id()).is_equal("bun")
	var turned_over := false
	for step: int in 90:
		await get_tree().physics_frame
		if bun.basis.y.y < 0.0:
			turned_over = true
			break
	assert_bool(turned_over).is_true()
	_tap(studio.get_node("Reset"))
	assert_array(race.launch_record().initial).is_equal(initial)
	shell.launch("")


func test_nunchaku_slide_starts_sideways_across_track_and_rolls_consistently() -> void:
	var baseline := DuelItems.baseline_fixture("nunchaku")
	assert_float(absf(Basis(baseline.quaternion).y.z)).is_greater(0.999)
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&mode=slide&item=nunchaku")
	var studio := shell.active_case as STUDIO
	var race := studio.stage.arena.race
	var initial: Array = race.launch_record().initial
	assert_int(initial.size()).is_equal(1)
	assert_str(initial[0].item).is_equal("nunchaku")
	assert_vector(initial[0].velocity).is_equal(Vector3.ZERO)
	assert_vector(initial[0].spin).is_equal(Vector3.ZERO)
	var bodies := race.lane_bodies(0)
	assert_int(bodies.size()).is_equal(2)
	for body: DuelBody in bodies:
		assert_float(absf(body.basis.y.x)).is_greater(0.99)
		assert_float(absf(body.basis.y.y)).is_less(0.01)
	assert_float(absf(bodies[0].position.z - bodies[1].position.z)).is_greater(0.14)
	assert_float(absf(bodies[0].position.y - bodies[1].position.y)).is_less(0.002)
	var joints := race.lane_joint_states(0)
	assert_int(joints.size()).is_equal(1)
	assert_float(joints[0].distance).is_less_equal(joints[0].length + 0.002)
	var start_a := bodies[0].position
	var start_b := bodies[1].position
	var max_roll_a := 0.0
	var max_roll_b := 0.0
	for _tick: int in 45:
		await get_tree().physics_frame
		max_roll_a = maxf(
			max_roll_a,
			absf(bodies[0].angular_velocity.dot(bodies[0].basis.y.normalized())),
		)
		max_roll_b = maxf(
			max_roll_b,
			absf(bodies[1].angular_velocity.dot(bodies[1].basis.y.normalized())),
		)
	var disp_a := bodies[0].position.distance_to(start_a)
	var disp_b := bodies[1].position.distance_to(start_b)
	print(
		"nunchaku_side 45-step: roll_a=%.3f rad/s roll_b=%.3f rad/s disp_a=%.3f m disp_b=%.3f m"
		% [max_roll_a, max_roll_b, disp_a, disp_b]
	)
	assert_float(max_roll_a).is_greater(1.0)
	assert_float(max_roll_b).is_greater(1.0)
	assert_float(disp_a).is_greater(0.15)
	assert_float(disp_b).is_greater(0.15)
	_tap(studio.get_node("Reset"))
	assert_int(race.state).is_equal(DuelRace.State.QUEUED)
	assert_array(race.launch_record().initial).is_equal(initial)
	shell.launch("")


func test_original_finish_keeps_native_shadows_on_slide_and_restart() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	for mode: String in ["n", "c"]:
		shell.open_query(
			"?case=toy_studio&mode=slide&item=plunger&material=original&lighting=" + mode
		)
		var studio := shell.active_case as STUDIO
		var arena := studio.stage.arena
		for action: String in ["start", "restart", "switch"]:
			if action == "restart":
				_tap(studio.get_node("Reset"))
			elif action == "switch":
				for _i: int in FINISH.size():
					_press(KEY_M)
			var meshes := DuelItemModel.meshes(arena.race.lane_body(0))
			assert_bool(meshes.is_empty()).is_false()
			for mesh: MeshInstance3D in meshes:
				_check_finish(mesh.get_active_material(0), FINISH.ORIGINAL)
				assert_int(mesh.cast_shadow).is_equal(GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	shell.launch("")


func test_plunger_slide_shadow_conforms_to_cup_and_handle_parts() -> void:
	var shell := auto_free(SHELL.instantiate()) as PreviewShell
	add_child(shell)
	shell.open_query("?case=toy_studio&mode=slide&item=plunger")
	var studio := shell.active_case as STUDIO
	var stage := studio.stage
	var arena := stage.arena
	var race := arena.race
	var body := race.lane_body(0)
	await get_tree().process_frame
	var shadow := _race_shadow(arena)
	assert_object(shadow).is_not_null()
	var paint := shadow.material_override as ShaderMaterial
	assert_object(paint).is_not_null()
	var part_count := int(paint.get_shader_parameter("part_count"))
	assert_int(part_count).is_equal(4)
	var bounds: PackedVector4Array = paint.get_shader_parameter("part_bounds")
	assert_int(bounds.size()).is_greater_equal(4)
	var cup_radius := maxf(bounds[0].z, bounds[0].w)
	var handle_width := minf(bounds[2].z, bounds[2].w)
	var handle_length := maxf(bounds[2].z, bounds[2].w)
	assert_float(cup_radius).is_greater(handle_width * 3.0)
	assert_float(handle_length).is_greater(handle_width * 4.0)
	var first_origin := shadow.global_position
	for _tick: int in 18:
		await get_tree().physics_frame
	await get_tree().process_frame
	assert_float(shadow.global_position.distance_to(first_origin)).is_greater(0.05)
	assert_float(shadow.global_position.distance_to(body.global_position)).is_less(0.35)
	shell.launch("")


func _race_shadow(arena: DuelArena) -> MeshInstance3D:
	for child: Node in arena.get_children():
		if child is MeshInstance3D:
			var mesh := child as MeshInstance3D
			var mat := mesh.material_override as ShaderMaterial
			if mat != null and mat.shader == DuelVisuals.SHADOW_SHADER:
				return mesh
	return null


func _check_chain(root: Node, mode := FINISH.GRADIENT) -> void:
	var links := root.find_children("*", "MultiMeshInstance3D", true, false)
	assert_int(links.size()).is_equal(1)
	if links.size() == 1:
		var chain := links.front() as DuelJointVisual
		assert_int(chain.multimesh.instance_count).is_equal(7)
		_check_finish(chain.material_override, mode)


func _check_finish(material: Material, mode: int) -> void:
	var paint := material as ShaderMaterial
	assert_object(paint).is_not_null()
	if mode == FINISH.ORIGINAL:
		assert_vector(paint.get_shader_parameter("bands")).is_equal(Vector4(72, 150, 214, 255))
	else:
		assert_object(paint.shader).is_same(DuelVisuals.TOY_SHADER)
		var strip: Vector3 = paint.get_shader_parameter("strip")
		if mode == FINISH.GRADIENT:
			assert_float(strip.x).is_greater(0.0)
		else:
			assert_vector(strip).is_equal(Vector3.ZERO)


func _press(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	get_window().push_input(key, true)


func _tap(button: Button) -> void:
	for down: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = button.get_global_rect().get_center()
		touch.pressed = down
		get_window().push_input(touch, true)
