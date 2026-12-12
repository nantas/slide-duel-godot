extends GdUnitTestSuite


func test_descent_approaches_terminal_speed_and_wrap_restores_gravity() -> void:
	var body := auto_free(DuelBody.new()) as DuelBody
	body.assemble(DuelItems.get_item("balloon"))
	var response := DuelMembrane.new(body.item.material, body)
	var speed := response.before_step(body, Vector3.DOWN * 8, 1.0 / 60, false)
	assert_float(-speed.y).is_between(5.762, 8.0)
	assert_float(body.gravity_scale).is_zero()
	response.before_step(body, Vector3.DOWN * 3, 1.0 / 60, false)
	assert_float(body.gravity_scale).is_between(0.01, 0.17)
	var wrapping := response.before_step(body, Vector3.DOWN * 8, 1.0 / 60, true)
	assert_float(body.gravity_scale).is_equal_approx(0.173, 0.00001)
	assert_vector(wrapping).is_equal(Vector3.DOWN * 8)


func test_soft_rebound_needs_airtime_new_impact_and_cooldown_and_limits_energy() -> void:
	var body := auto_free(DuelBody.new()) as DuelBody
	body.assemble(DuelItems.get_item("balloon"))
	var response := DuelMembrane.new(body.item.material, body)
	var incoming := Vector3.DOWN * 3.0
	var post := Vector3.ZERO
	var normal := Vector3.UP
	response.before_step(body, incoming, 1.0 / 60, false)
	assert_vector(response.after_step(post, normal, 0, true, false)).is_equal(post)
	response.after_step(incoming, normal, 0.04, false, false)
	assert_vector(response.after_step(post, normal, 0, false, false)).is_equal(post)
	assert_vector(response.after_step(incoming, normal, 0, true, false)).is_equal(incoming)
	var rebound := response.after_step(post, normal, 0.01, true, false)
	assert_float(rebound.y).is_equal_approx(3.0 * 0.729 * 0.664, 0.00001)
	assert_vector(response.after_step(post, normal, 0, true, false)).is_equal(post)
	response.after_step(incoming, normal, 0.04, false, false)
	assert_vector(response.after_step(post, normal, 0, true, false)).is_equal(post)
	for i: int in 4:
		response.after_step(incoming, normal, 0.04, false, false)
	assert_vector(response.after_step(post, normal, 0, true, true)).is_equal(post)
	var fast := response.after_step(Vector3.BACK * 3.0, normal, 0, true, false)
	assert_float(fast.length()).is_equal_approx(3 * 0.98, 0.00001)
	assert_float(fast.y).is_greater(0.0)


func test_changing_items_clears_balloon_gravity_and_impact_state() -> void:
	var body := auto_free(DuelBody.new()) as DuelBody
	body.assemble(DuelItems.get_item("balloon"))
	body.linear_velocity = Vector3.DOWN * 9
	body.apply_resistance(false, 1.0 / 60)
	assert_float(body.gravity_scale).is_zero()
	body.clear()
	body.assemble(DuelItems.get_item("mug"))
	body.linear_velocity = Vector3.DOWN * 9
	body.apply_resistance(false, 1.0 / 60)
	assert_float(body.gravity_scale).is_equal(1.0)
	assert_float(body.linear_velocity.y).is_equal_approx(-9 / (1.0 + 0.3 / 60), 0.00001)
	assert_int(body.contacts).is_zero()
	assert_bool(body.hit_wall).is_false()
