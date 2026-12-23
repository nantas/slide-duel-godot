extends GdUnitTestSuite


func test_high_speed_launch_stays_inside_the_lane_and_air_does_not_score() -> void:
	var track := auto_free(DuelTrack.new()) as DuelTrack
	add_child(track)
	var ball := auto_free(DuelBody.new()) as DuelBody
	ball.assemble(DuelItems.get_item("rubber_ball"))
	ball.deck = track.decks[0]
	ball.backstop = track.backstop
	add_child(ball)
	for direction: Vector3 in [
		Vector3.UP,
		Vector3.FORWARD,
		Vector3.BACK,
		Vector3.LEFT,
		Vector3.RIGHT,
		Vector3.DOWN,
	]:
		ball.freeze = true
		ball.position = Vector3(DuelTrack.CENTERS[0], 0.4, 4.0)
		ball.launch(direction * 120.0, Vector3.ZERO)
		for tick: int in 6:
			await get_tree().physics_frame
			var point := ball.position
			if (
				point.y > DuelTrack.WALL_HEIGHT or point.y < -DuelTrack.DROP
				or point.z < 0.0 or point.z > DuelTrack.END
				or absf(point.x - DuelTrack.CENTERS[0]) > DuelTrack.WIDTH * 0.5
			):
				fail("高速穿出 %s，步 %d，位置 %s" % [direction, tick, point])
				return
		assert_bool(ball.hit_wall).is_false()


func test_top_rear_sides_and_upper_finish_are_invisible_and_close_both_lanes() -> void:
	var track := auto_free(DuelTrack.new()) as DuelTrack
	add_child(track)
	await get_tree().physics_frame
	var world := track.get_world_3d().direct_space_state
	for lane: int in 2:
		var x: float = DuelTrack.CENTERS[lane]
		var point := Vector3(x, 0.4, DuelTrack.END * 0.5)
		for direction: Vector3 in [
			Vector3.UP,
			Vector3.DOWN,
			Vector3.LEFT,
			Vector3.RIGHT,
			Vector3.FORWARD,
			Vector3.BACK,
		]:
			var query := PhysicsRayQueryParameters3D.create(point, point + direction * 10.0)
			var hit := world.intersect_ray(query)
			assert_dict(hit).is_not_empty()
			if direction == Vector3.DOWN:
				assert_object(hit.collider).is_same(track.decks[lane])
			else:
				assert_bool(hit.collider in track.air_walls).is_true()
				assert_bool(hit.collider == track.backstop).is_false()
			var boundary: Vector3 = hit.position
			if direction.x != 0:
				assert_float(absf(boundary.x - x)).is_equal_approx(DuelTrack.WIDTH * 0.5, 0.00001)
			elif direction.y != 0:
				var height := DuelTrack.WALL_HEIGHT if direction.y > 0 else -DuelTrack.DROP
				assert_float(boundary.y).is_equal_approx(height, 0.00001)
			else:
				assert_float(boundary.z).is_equal_approx(
					DuelTrack.END if direction.z > 0 else 0.0,
					0.00001,
				)
		for z: float in [0.001, 0.5, DuelTrack.FLAT_Z, DuelTrack.END - 0.001]:
			var start := Vector3(x, 0.6, z)
			for side: Vector3 in [Vector3.LEFT, Vector3.RIGHT]:
				var hit := world.intersect_ray(
					PhysicsRayQueryParameters3D.create(start, start + side)
				)
				assert_bool(hit.get("collider") in track.air_walls).is_true()
		var low := Vector3(x, -DuelTrack.DROP + 0.25, DuelTrack.END - 0.5)
		var panel := world.intersect_ray(
			PhysicsRayQueryParameters3D.create(low, low + Vector3.BACK)
		)
		assert_object(panel.collider).is_same(track.backstop)


func test_arc_and_horizontal_ruler_use_different_distances() -> void:
	var crest := DuelTrack.frame(0.0)
	assert_bool(crest.origin.is_zero_approx()).is_true()
	assert_float(crest.basis.z.angle_to(Vector3.BACK)).is_equal_approx(deg_to_rad(84), 0.00001)
	var tangent := DuelTrack.frame(12.2 * 0.25 * deg_to_rad(84))
	assert_float(tangent.origin.y).is_equal_approx(-2.731188, 0.00001)
	assert_float(tangent.origin.z).is_equal_approx(3.033292, 0.00001)
	assert_vector(tangent.basis.z).is_equal(Vector3.BACK)
	assert_float(DuelTrack.score(tangent.origin)).is_equal_approx(12.13317, 0.00001)
	for i: int in 36:
		var point := DuelTrack.frame(DuelTrack.distance_at(i * 0.25)).origin
		assert_float(DuelTrack.score(point)).is_equal_approx(i, 0.00001)
	assert_float(DuelTrack.score(Vector3(1.5, 6, 8.8))).is_equal(35.0)
	assert_float(DuelTrack.score(Vector3(-2.0, 0, -0.2))).is_zero()


func test_collision_shells_are_closed_and_backstop_starts_at_35u() -> void:
	var track := auto_free(DuelTrack.new()) as DuelTrack
	add_child(track)
	var decks := 0
	var walls := 0
	var supports := 0
	for body: StaticBody3D in track.get_children():
		var shape := (body.get_child(0) as CollisionShape3D).shape
		if body in track.air_walls:
			assert_int(body.get_child_count()).is_equal(1)
			assert_object(body.get_child(0)).is_instanceof(CollisionShape3D)
			continue
		if body == track.backstop:
			var box := shape as BoxShape3D
			assert_float(body.position.z - box.size.z * 0.5).is_equal(8.75)
			continue
		if body in track.decks:
			supports += 1
			var inner := body.get_children().slice(1)
			assert_int(inner.size()).is_equal(DuelTrack.SEGMENTS + 1)
			for segment: CollisionShape3D in inner:
				var box := segment.shape as BoxShape3D
				var top := segment.transform * (Vector3.UP * box.size.y * 0.5)
				var frame := DuelTrack.frame(DuelTrack.distance_at(top.z))
				assert_float((top - frame.origin).dot(frame.basis.y)).is_less(0.0)
		var faces := (shape as ConcavePolygonShape3D).get_faces()
		var edges := { }
		for offset: int in range(0, faces.size(), 3):
			for i: int in 3:
				var a := faces[offset + i]
				var b := faces[offset + (i + 1) % 3]
				edges[[a, b]] = edges.get([a, b], 0) + 1
		for edge: Array in edges:
			if edges[edge] != 1 or not edges.has([edge[1], edge[0]]):
				fail("未成对的网格边 %s" % [edge])
				return
		var width := faces[0].distance_to(faces[1])
		if is_equal_approx(width, 1.25):
			decks += 1
		else:
			walls += 1
			assert_float(width).is_equal_approx(0.06, 0.00001)
			assert_float(faces[1].distance_to(faces[2])).is_equal_approx(1.2, 0.00001)
	assert_int(decks).is_equal(2)
	assert_int(walls).is_equal(4)
	assert_int(supports).is_equal(2)


func test_book_slides_down_the_curve_without_reversing_at_support_edges() -> void:
	await _check_book_slide(DuelItems.baseline_fixture("book"))
	# 这三个带自旋的姿态分别撞过弧段内边和直道入口。
	for name: String in ["book_gp_3", "book_gp_4", "book_gp_10"]:
		await _check_book_slide(DuelItems.gameplay_fixture("book", name))


func test_deep_overlap_is_recovered_along_each_mesh_face_normal_only() -> void:
	for i: int in DuelTrack.SEGMENTS:
		var start := DuelTrack.frame(DuelTrack.ARC * i / DuelTrack.SEGMENTS).origin
		var end := DuelTrack.frame(DuelTrack.ARC * (i + 1) / DuelTrack.SEGMENTS).origin
		var normal := (end - start).cross(Vector3.RIGHT).normalized()
		for fraction: float in [0.02, 0.5, 0.98]:
			var point := start.lerp(end, fraction)
			var move := DuelTrack.sphere_recovery(point + normal * 0.010, 0.020)
			assert_float(move.dot(normal)).is_equal_approx(0.008, 0.000001)
			assert_float(move.dot((end - start).normalized())).is_equal_approx(0.0, 0.000001)
			assert_float(move.x).is_zero()
			assert_vector(DuelTrack.sphere_recovery(point + normal * 0.025, 0.020)).is_equal(
				Vector3.ZERO
			)


func test_no_slide_recovery_for_caps_walls_and_shallow_contacts() -> void:
	var surface := Vector3(0, -DuelTrack.DROP, 5.0)
	var edge := Vector3(0, -DuelTrack.DROP, DuelTrack.END)
	for point: Vector3 in [
		surface + Vector3.RIGHT * 0.626,
		surface + Vector3.LEFT * 0.626,
		surface + Vector3.DOWN * 0.141,
		surface + Vector3.UP * 0.019,
		edge + Vector3.BACK * 0.001,
		edge + Vector3.UP * 0.021,
		Vector3.FORWARD * 0.001,
		Vector3.UP * 0.05,
	]:
		assert_vector(DuelTrack.sphere_recovery(point, 0.02)).is_equal(Vector3.ZERO)
	var near_wall := edge + Vector3.FORWARD * 0.021
	var correction := DuelTrack.sphere_recovery(near_wall, 0.02)
	assert_float(correction.y).is_equal_approx(0.018, 0.000001)
	assert_float(correction.z).is_zero()


func test_cylinder_recovers_along_deck_normal_for_axial_and_side_contacts() -> void:
	var surface := Vector3(0, -DuelTrack.DROP, 5.0)
	var half := Vector3(0.094, 0.03, 0.094)
	for axis: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3.RIGHT, Vector3(1, 0.000001, 0)]:
		var height := half.y if absf(axis.y) > 0.99 else half.x
		var center := surface + Vector3.UP * (height - 0.012)
		var correction := DuelTrack.cylinder_recovery(center, axis.normalized(), half)
		assert_bool(correction.is_finite()).is_true()
		assert_float(correction.x).is_zero()
		assert_float(correction.z).is_zero()
		assert_float(correction.y).is_equal_approx(0.010, 0.000001)
		var clear := center + Vector3.UP * 0.02
		assert_vector(DuelTrack.cylinder_recovery(clear, axis.normalized(), half)).is_equal(
			Vector3.ZERO
		)


func test_rotated_parts_fit_both_extremes_of_the_horizontal_drop_box() -> void:
	var catalog := DuelItems.validated_fixture_ids()
	for id: String in catalog:
		var spec := DuelItems.get_item(id)
		for key: String in catalog[id]:
			var pose := DuelItems.gameplay_fixture(id, key)
			for lane: int in 2:
				pose.quaternion = (
					Quaternion(Vector3.FORWARD, PI / 4) * pose.quaternion
				).normalized()
				pose.s_ratio = lane
				pose.lift_ratio = 1 - lane
				pose.lateral_ratio = 2 * lane - 1
				var launch := DuelTrack.placement(spec, lane, pose)
				launch.origin.x -= -0.75 if lane == 0 else 0.75
				for part: DuelItems.Collider in spec.colliders:
					var orientation := launch.basis * Basis.from_euler(
						part.rotation,
						EULER_ORDER_XYZ,
					)
					if part.shape == "ball":
						orientation = Basis.IDENTITY
					var frame := Transform3D(orientation, launch * part.offset)
					var box := frame * AABB(-part.half_extents, 2 * part.half_extents)
					var safe := AABB(Vector3(-0.61, 0.016, 0.035), Vector3(1.22, 0.498, 0.61))
					assert_bool(safe.grow(0.000001).encloses(box)) \
							.override_failure_message(key) \
							.is_true()


func test_contains_point_matches_local_curved_arc_and_upper_side_sheet_boundaries() -> void:
	# 评审指出的关键越壳点：圆弧下方（距弧面约 0.849 m）与越过右侧上部封片 2 cm。
	assert_bool(DuelTrack.contains_point(0, Vector3(-0.75, -2.5, 0.34))).is_false()
	assert_bool(DuelTrack.contains_point(0, Vector3(-0.105, 0.6, 4.375))).is_false()
	# 其他方向越壳：左/右侧上部封片、顶盖上方、起点后墙、终点黄板、平直段底板下、非有限。
	for bad: Vector3 in [
		Vector3(DuelTrack.CENTERS[0] - DuelTrack.WIDTH * 0.5 - 0.02, 0.6, 4.375),
		Vector3(DuelTrack.CENTERS[0], DuelTrack.WALL_HEIGHT + 0.02, 4.0),
		Vector3(DuelTrack.CENTERS[0], 0.2, -0.02),
		Vector3(DuelTrack.CENTERS[0], -DuelTrack.DROP + 0.2, DuelTrack.END + 0.02),
		Vector3(DuelTrack.CENTERS[0], -DuelTrack.DROP - 0.02, 5.0),
		Vector3(NAN, 0.0, 1.0),
		Vector3(DuelTrack.CENTERS[0], INF, 1.0),
	]:
		assert_bool(DuelTrack.contains_point(0, bad)).is_false()
	# 贴边合法点：沿圆弧 36 段各面内侧、上部侧封片内侧、顶盖内侧、平直段与起终点内侧。
	for lane: int in 2:
		var cx: float = DuelTrack.CENTERS[lane]
		for good: Vector3 in [
			Vector3(cx, 0.01, 0.0),
			Vector3(cx, 0.5, 0.34),
			Vector3(cx + DuelTrack.WIDTH * 0.5 - 0.001, 0.6, 4.375),
			Vector3(cx - DuelTrack.WIDTH * 0.5 + 0.001, 0.6, 4.375),
			Vector3(cx, DuelTrack.WALL_HEIGHT - 0.001, 4.375),
			Vector3(cx, -DuelTrack.DROP + 0.001, 5.0),
			Vector3(cx, -DuelTrack.DROP + 0.05, DuelTrack.END - 0.001),
		]:
			assert_bool(DuelTrack.contains_point(lane, good)).is_true()
		for seg: int in [0, 9, 18, 27, 35]:
			var f := DuelTrack.frame(DuelTrack.ARC * (seg + 0.5) / DuelTrack.SEGMENTS)
			var inside := f.origin + f.basis.y * 0.002 + Vector3.RIGHT * cx
			var outside := f.origin - f.basis.y * 0.02 + Vector3.RIGHT * cx
			assert_bool(DuelTrack.contains_point(lane, inside)).is_true()
			assert_bool(DuelTrack.contains_point(lane, outside)).is_false()


func test_contains_part_rejects_start_triangle_and_allows_lower_wall() -> void:
	# 模拟目录 plunger 偏心距（锚点相对质心偏移 0.115 m）：
	# 1) 穿出起点三角无厚度侧封片（y=0.6, z=0.5 处位于实体侧墙起点切线之上）：必须判为越壳。
	var tri_center := Vector3(-1.280, 0.6, 0.5)
	var tri_anchor := Vector3(-1.395, 0.6, 0.5)
	assert_bool(DuelTrack.contains_point(0, tri_center)).is_true()
	assert_bool(DuelTrack.contains_point(0, tri_anchor)).is_false()
	assert_bool(DuelTrack.contains_part(0, tri_center, tri_anchor)).is_false()
	# 紧贴起点三角封片上方（z=0.5 时起点切线 y=0.05255，y=0.08 已落入空气封片）：必须拒绝。
	var near_tri := DuelTrack.contains_part(
		0,
		Vector3(-1.280, 0.08, 0.5),
		Vector3(-1.395, 0.08, 0.5),
	)
	assert_bool(near_tri).is_false()
	# 平直段上部无厚度侧封片（y=-1.4 > -DROP+WALL_HEIGHT=-1.531）与圆弧内沿上方空气封片：必须拒绝。
	var flat_upper := DuelTrack.contains_part(
		0,
		Vector3(-1.280, -1.4, 4.375),
		Vector3(-1.395, -1.4, 4.375),
	)
	assert_bool(flat_upper).is_false()
	var arc_upper := DuelTrack.contains_part(
		0,
		Vector3(-1.280, -0.5, 1.5),
		Vector3(-1.395, -0.5, 1.5),
	)
	assert_bool(arc_upper).is_false()
	# 超出下部实体侧墙外表面（WIDTH/2 + WALL = 0.685）：必须拒绝。
	var beyond_wall := DuelTrack.contains_part(
		0,
		Vector3(-1.335, -2.66, 4.375),
		Vector3(-1.45, -2.66, 4.375),
	)
	assert_bool(beyond_wall).is_false()
	# 2) 精确上沿边界检验（弧直交界、42° 圆弧弦顶点及零容差外侧，严禁近似漏报）：
	# 弧直交界平直段上沿外 5.288 mm：y=-1.5259, z=3.037 -> false；4.5 mm 内 -> true。
	var seam_out := DuelTrack.contains_part(
		0,
		Vector3(-1.280, -1.5259, 3.037),
		Vector3(-1.395, -1.5259, 3.037),
	)
	assert_bool(seam_out).is_false()
	var seam_in := DuelTrack.contains_part(
		0,
		Vector3(-1.280, -DuelTrack.DROP + DuelTrack.WALL_HEIGHT + 0.0045, 3.037),
		Vector3(-1.395, -DuelTrack.DROP + DuelTrack.WALL_HEIGHT + 0.0045, 3.037),
	)
	assert_bool(seam_in).is_true()
	# 42° 圆弧顶点上沿外 5.319 mm：y=-1.05205262, z=1.79895997 -> false。
	var arc_vertex_out := DuelTrack.contains_part(
		0,
		Vector3(-1.280, -1.05205262, 1.79895997),
		Vector3(-1.395, -1.05205262, 1.79895997),
	)
	assert_bool(arc_vertex_out).is_false()
	# 42° 圆弧顶点正上方 4.5 mm（在 5 mm 容差内）：true。
	var mid_frame := DuelTrack.frame(DuelTrack.ARC * 0.5)
	var mid_top := mid_frame * (Vector3.UP * DuelTrack.WALL_HEIGHT)
	var mid_in := mid_top + mid_frame.basis.y * 0.0045
	var arc_vertex_in := DuelTrack.contains_part(
		0,
		Vector3(-1.280, mid_in.y, mid_in.z),
		Vector3(-1.395, mid_in.y, mid_in.z),
	)
	assert_bool(arc_vertex_in).is_true()
	# 零容差检验：距弧段上沿外 0.320 mm -> false；正落上沿顶点 -> true。
	var zero_tol_out := DuelTrack.contains_part(
		0,
		Vector3(-1.280, -1.05576825, 1.79561424),
		Vector3(-1.395, -1.05576825, 1.79561424),
		0.0,
	)
	assert_bool(zero_tol_out).is_false()
	var zero_tol_on := DuelTrack.contains_part(
		0,
		Vector3(-1.280, mid_top.y, mid_top.z),
		Vector3(-1.395, mid_top.y, mid_top.z),
		0.0,
	)
	assert_bool(zero_tol_on).is_true()
	# 3) 下部实体侧墙断面内贴靠（平直段蓝轨与圆弧末端右轨实测 plunger 接触点）：合法通过。
	var flat_lower := DuelTrack.contains_part(
		0,
		Vector3(-1.280, -2.66, 4.375),
		Vector3(-1.395, -2.66, 4.375),
	)
	assert_bool(flat_lower).is_true()
	assert_bool(
		DuelTrack.contains_part(
			1,
			Vector3(1.320605, -2.664604, 2.911679),
			Vector3(1.409717, -2.723063, 2.868474),
		)
	).is_true()


func _check_book_slide(pose: DuelItems.Fixture) -> void:
	var race := auto_free(DuelRace.new()) as DuelRace
	add_child(race)
	assert_bool(race.prepare_single("book", pose)).is_true()
	assert_bool(race.release()).is_true()
	var slowest := 0.0
	var reached_flat := false
	for step: int in DuelRace.WRAP_STEP:
		await get_tree().physics_frame
		var lane := race.telemetry(0)
		var point: Vector3 = lane.anchor_world
		if point.z >= DuelTrack.FLAT_Z:
			reached_flat = true
			break
		if race.state in [DuelRace.State.ABORTED, DuelRace.State.FINISHED]:
			break
		if lane.contacts > 0:
			var tangent := DuelTrack.frame(DuelTrack.distance_at(point.z)).basis.z
			slowest = minf(slowest, tangent.dot(lane.velocity))
	assert_float(slowest).is_greater_equal(0.0)
	assert_bool(reached_flat).is_true()
	remove_child(race)
