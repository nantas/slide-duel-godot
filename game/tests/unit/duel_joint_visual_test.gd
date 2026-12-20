extends GdUnitTestSuite


func test_marker_and_rope_modes_place_at_zero_and_positive_length_without_errors() -> void:
	for kind: String in ["hinge", "pin", "rope"]:
		for length: float in [0.0, 0.25]:
			var visual := auto_free(DuelJointVisual.new(kind)) as DuelJointVisual
			add_child(visual)
			visual.place(Vector3.ZERO, Vector3.FORWARD * 0.2, length)
			assert_int(visual.multimesh.instance_count).is_equal(7 if kind == "rope" else 1)
			assert_bool(visual.visible).is_equal(kind != "rope" or length > 0.0)
			assert_bool(visual.multimesh.get_instance_transform(0).origin.is_finite()).is_true()
