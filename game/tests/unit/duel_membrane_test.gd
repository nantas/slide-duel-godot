extends GdUnitTestSuite


func test_descent_approaches_terminal_speed_and_wrap_restores_gravity() -> void:
	var body := auto_free(DuelBody.new()) as DuelBody
	body.assemble(DuelItems.get_item("balloon"))
	var response := DuelMembrane.new(body.item.material, body)
	var gravity := body.gravity_scale
	var terminal: float = DuelMembrane.MATERIALS[body.item.material].x
	var fast := Vector3.DOWN * terminal * 2.0
	var speed := response.before_step(body, fast, DuelRace.STEP, false)
	assert_float(-speed.y).is_greater(terminal)
	assert_float(-speed.y).is_less(-fast.y)
	assert_float(body.gravity_scale).is_zero()
	response.before_step(body, Vector3.DOWN * terminal * 0.5, DuelRace.STEP, false)
	assert_float(body.gravity_scale).is_greater(0.0)
	assert_float(body.gravity_scale).is_less(gravity)
	var wrapping := response.before_step(body, fast, DuelRace.STEP, true)
	assert_float(body.gravity_scale).is_equal(gravity)
	assert_vector(wrapping).is_equal(fast)


func test_soft_rebound_needs_airtime_new_impact_and_cooldown_and_limits_energy() -> void:
	var body := auto_free(DuelBody.new()) as DuelBody
	body.assemble(DuelItems.get_item("balloon"))
	var response := DuelMembrane.new(body.item.material, body)
	var incoming := Vector3.DOWN * 3.0
	var post := Vector3.ZERO
	var normal := Vector3.UP
	incoming = response.before_step(body, incoming, DuelRace.STEP, false)
	assert_vector(response.after_step(post, normal, 0, true, false)).is_equal(post)
	response.after_step(incoming, normal, 0.04, false, false)
	assert_vector(response.after_step(post, normal, 0, false, false)).is_equal(post)
	assert_vector(response.after_step(incoming, normal, 0, true, false)).is_equal(incoming)
	var rebound := response.after_step(post, normal, 0.01, true, false)
	var lift: float = DuelMembrane.MATERIALS[body.item.material].y
	var bounce := body.physics_material_override.bounce
	assert_float(rebound.y).is_equal_approx(incoming.length() * bounce * lift, 0.00001)
	assert_vector(response.after_step(post, normal, 0, true, false)).is_equal(post)
	response.after_step(incoming, normal, 0.04, false, false)
	assert_vector(response.after_step(post, normal, 0, true, false)).is_equal(post)
	for i: int in 4:
		response.after_step(incoming, normal, 0.04, false, false)
	assert_vector(response.after_step(post, normal, 0, true, true)).is_equal(post)
	var fast := response.after_step(Vector3.BACK * 3.0, normal, 0, true, false)
	assert_float(fast.length()).is_less(incoming.length())
	assert_float(fast.y).is_greater(0.0)


func test_changing_items_clears_balloon_gravity_and_impact_state() -> void:
	var body := auto_free(DuelBody.new()) as DuelBody
	body.assemble(DuelItems.get_item("balloon"))
	var params: Array = DuelBody.SURFACES[body.item.material]
	var terminal: float = DuelMembrane.MATERIALS[body.item.material].x
	body.linear_velocity = Vector3.DOWN * terminal * 2.0 * (1.0 + params[4] * DuelRace.STEP)
	body.apply_resistance(false, DuelRace.STEP)
	assert_float(body.gravity_scale).is_zero()
	body.clear()
	body.assemble(DuelItems.get_item("mug"))
	body.linear_velocity = Vector3.DOWN * 9
	body.apply_resistance(false, 1.0 / 60)
	params = DuelBody.SURFACES[body.item.material]
	assert_float(body.gravity_scale).is_equal_approx(params[2], 0.00001)
	assert_float(body.linear_velocity.y).is_equal_approx(
		-9 / (1.0 + params[4] * DuelRace.STEP),
		0.00001,
	)
	assert_int(body.contacts).is_zero()
	assert_bool(body.hit_wall).is_false()
