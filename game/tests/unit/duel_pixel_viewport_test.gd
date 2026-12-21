extends GdUnitTestSuite


func test_configure_split_and_camera_coordinates() -> void:
	var viewport := auto_free(DuelPixelViewport.new()) as DuelPixelViewport
	viewport.size = Vector2(360, 640)
	add_child(viewport)
	await get_tree().process_frame
	assert_int(viewport.pixel_scale).is_equal(1)
	assert_vector(viewport.views[0].size).is_equal(Vector2i(360, 640))
	assert_vector(viewport.camera_point(Vector2(180, 320))).is_equal(Vector2(180, 320))
	viewport.configure(true)
	assert_vector(viewport.views[1].size).is_equal(Vector2i(360, 320))
	assert_vector(viewport.camera_point(Vector2(180, 320))).is_equal(Vector2(180, 0))
	viewport.configure(true, 4)
	assert_int(viewport.pixel_scale).is_equal(4)
	assert_vector(viewport.camera_point(Vector2(180, 320))).is_equal(Vector2(45, 0))
	assert_vector(viewport.camera_point(Vector2(180, 320), 1)).is_equal(Vector2(45, 80))
	viewport.configure(false, 2)
	assert_int(viewport.pixel_scale).is_equal(2)
	assert_vector(viewport.camera_point(Vector2(180, 320))).is_equal(Vector2(90, 160))


func test_nan_measure_clears_ruler_and_hides_pin() -> void:
	var viewport := auto_free(DuelPixelViewport.new()) as DuelPixelViewport
	viewport.size = Vector2(360, 640)
	add_child(viewport)
	await get_tree().process_frame
	viewport.measure(0, Vector3(NAN, 0, 0))
	assert_array(viewport.ruler_points(0)).is_empty()
	assert_bool(viewport.is_pin_visible(0)).is_false()
