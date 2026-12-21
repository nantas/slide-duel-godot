extends SceneTree

# 在独立的 Jolt 世界录制本地位姿。游戏只读取导出的 Animation，不创建预演刚体。
const OUTPUT := "res://levels/duel/duel_opening_motion.tres"
const PENGUIN_STEPS := 144
const STAPLER_STEPS := 34


func _initialize() -> void:
	_record.call_deferred()


func _record() -> void:
	if Engine.physics_ticks_per_second != DuelRace.HZ:
		push_error("开场预演需要 60 Hz 物理时钟")
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var stage := Node3D.new()
	viewport.add_child(stage)
	var penguin := _mount_penguin(stage)
	var hinge := _stapler_hinge()
	var engine := DuelConstraintEngine.new()
	var error := _mount_stapler(stage, engine, hinge)
	if not error.is_empty():
		push_error(error)
		quit(1)
		return
	var clip := Animation.new()
	clip.length = PENGUIN_STEPS * DuelRace.STEP
	clip.step = DuelRace.STEP
	clip.set_meta("hinge_pin", hinge.frame_a.origin)
	clip.set_meta("penguin_center_of_mass", penguin.center_of_mass)
	var position_track := clip.add_track(Animation.TYPE_POSITION_3D)
	var rotation_track := clip.add_track(Animation.TYPE_ROTATION_3D)
	var angle_track := clip.add_track(Animation.TYPE_VALUE)
	clip.track_set_path(position_track, ^"PenguinTumbler")
	clip.track_set_path(rotation_track, ^"PenguinTumbler")
	clip.track_set_path(angle_track, ^"Stapler:opening_angle")
	await physics_frame
	var spin := Vector3.BACK * 5.6
	penguin.launch(spin.cross(penguin.position + penguin.center_of_mass), spin)
	print("企鹅质心 %s，订书机销轴 %s" % [penguin.center_of_mass, hinge.frame_a.origin])
	for step: int in PENGUIN_STEPS + 1:
		var time := step * DuelRace.STEP
		clip.position_track_insert_key(position_track, time, penguin.position)
		clip.rotation_track_insert_key(rotation_track, time, penguin.quaternion)
		if step <= STAPLER_STEPS:
			var angle := engine.views()[0].angle
			clip.track_insert_key(angle_track, time, angle)
			print("铰链 %d  %.2f°" % [step, rad_to_deg(angle)])
		if step % 6 == 0:
			print("企鹅 %d  %s  %.2f°" % [step, penguin.position, penguin.rotation_degrees.z])
		if step == PENGUIN_STEPS:
			break
		var opening := step < STAPLER_STEPS and step % 17 < 9
		var target := hinge.lower_angle if opening else hinge.upper_angle
		var remaining := target - engine.views()[0].angle
		hinge.angular_actuator.target_velocity = clampf(remaining / DuelRace.STEP, -4.8, 8.0)
		engine.pre_step(DuelRace.STEP)
		penguin.apply_resistance(step >= 65, DuelRace.STEP)
		await physics_frame
		engine.post_step(DuelRace.STEP)
	engine.clear()
	viewport.free()
	var result := ResourceSaver.save(clip, OUTPUT)
	if result != OK:
		push_error("热身轨迹写入失败 %s" % error_string(result))
		quit(1)
		return
	print("已写入 %s" % OUTPUT)
	quit()


func _mount_penguin(stage: Node3D) -> DuelBody:
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(floor_shape)
	stage.add_child(floor_body)
	var body := DuelBody.new()
	body.assemble(DuelItems.get_item("penguin_tumbler"))
	body.position.y = body.assembly.part.deck_support_extent(Basis.IDENTITY, Vector3.UP)
	stage.add_child(body)
	return body


func _stapler_hinge() -> DuelConstraintSpec:
	var model := DuelItemModel.create(DuelItems.get_item("stapler"))
	var pin := model.get_node("hinge_pin") as MeshInstance3D
	var hinge := DuelConstraintSpec.new()
	hinge.id = "stapler_pin"
	hinge.kind = "hinge"
	hinge.part_a = "base"
	hinge.part_b = "arm"
	hinge.frame_a.origin = pin.transform * pin.get_aabb().get_center()
	hinge.frame_b = hinge.frame_a
	hinge.limits_enabled = true
	hinge.lower_angle = deg_to_rad(-32.0)
	hinge.upper_angle = deg_to_rad(5.0)
	hinge.angular_actuator.type = DuelConstraintSpec.ActuatorType.MOTOR
	hinge.angular_actuator.motor_max_force = 0.45
	model.free()
	return hinge


func _mount_stapler(
	stage: Node3D,
	engine: DuelConstraintEngine,
	hinge: DuelConstraintSpec,
) -> String:
	# 只在预演中把正式单刚体的两块碰撞盒拆作固定底座、活动压臂。
	var item := DuelItems.get_item("stapler")
	var bodies := { }
	for index: int in 2:
		var id := hinge.part_a if index == 0 else hinge.part_b
		var box := item.colliders[index]
		var part := DuelAssembly.PartSpec.custom(
			id,
			[box],
			item.material,
			item.collider_mass(box),
			Transform3D.IDENTITY,
			Vector3.ZERO,
			box.offset,
		)
		var body := DuelBody.new()
		body.assemble_part(part)
		body.position = Vector3(1, 0.2, 0)
		body.freeze = index == 0
		stage.add_child(body)
		bodies[id] = body
	return engine.configure(stage, [hinge], bodies)
