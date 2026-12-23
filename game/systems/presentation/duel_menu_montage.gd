class_name DuelMenuMontage
extends Node3D

const SAMPLE_HZ := 30
const DUEL := ["book", "mug"]

var _models: Dictionary[String, Node3D] = { }
var _lineup: Dictionary[String, Transform3D] = { }
var _tracks: Dictionary[String, Array] = { }
var _recorders: Array[SubViewport] = []


func _ready() -> void:
	for id: String in DuelItems.DISPLAY_IDS:
		var spec := DuelItems.get_item(id)
		var model: Node3D
		if (
			DuelArena.asset_available(spec.model_path)
			and (spec.texture_path.is_empty() or DuelArena.asset_available(spec.texture_path))
		):
			model = DuelItemModel.create(spec)
		if model == null:
			model = _placeholder(spec)
		else:
			DuelVisuals.shade_model(model, spec.id)
			model.tree_exiting.connect(_detach.bind(model), CONNECT_ONE_SHOT)
		var i := _models.size()
		var x: float = DuelTrack.CENTERS[0]
		var y := -DuelTrack.DROP - spec.collision_bounds().position.y
		var z := DuelTrack.UNIT * (14.0 + 16.0 * i / (DuelItems.DISPLAY_IDS.size() - 1))
		_lineup[id] = Transform3D(Basis.IDENTITY, Vector3(x, y, z))
		_models[id] = model
		add_child(model)
	# 首次巡礼期间在独立的物理空间录制一次，正式赛道从不挂载这些刚体。
	_record("book", "book_gp_3", "mug", "mug_gp_1")
	_record("stapler", "stapler_gp_1", "rubber_ball", "rubber_ball_gp_1")
	seek(0)


func _physics_process(_delta: float) -> void:
	for viewport: SubViewport in _recorders.duplicate():
		var race := viewport.get_child(0) as DuelRace
		var ids: Array = viewport.get_meta("items")
		var limit := 6.8 if ids[0] == "book" else 1.30
		var done := (
			race.state == DuelRace.State.FINISHED or race.steps >= roundi(limit * DuelRace.HZ)
		)
		if race.steps > 0 and (race.steps % 2 == 0 or done):
			for lane: int in 2:
				_tracks[ids[lane]].append(race.telemetry(lane).transform)
		if done:
			_recorders.erase(viewport)
			viewport.queue_free()
	if _recorders.is_empty():
		set_physics_process(false)


## 只移动已挂载的模型。末帧钳位使提前停稳的物品保持最终姿态。
func seek(seconds: float) -> Array[Vector3]:
	var t := fposmod(seconds, 15.0)
	var shot := DuelCameraRig.menu_shot(t)
	var anchors: Array[Vector3] = []
	for id: String in DuelItems.DISPLAY_IDS:
		var model := _models[id]
		model.visible = t < 6 or id == shot.get("solo", "") or (t >= 9 and id in DUEL)
		if not model.visible:
			continue
		if t < 6:
			model.transform = _lineup[id]
		else:
			var frames := _tracks[id]
			var sample := minf(shot.playback * SAMPLE_HZ, frames.size() - 1)
			var current: Transform3D = frames[floori(sample)]
			model.transform = current.interpolate_with(
				frames[ceili(sample)],
				sample - floorf(sample),
			)
			if id == DUEL[0]:
				anchors.push_front(model.position)
			else:
				anchors.append(model.position)
	return anchors


func _record(player: String, fixture: String, ai: String, ai_fixture: String) -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.set_meta("items", [player, ai])
	add_child(viewport)
	_recorders.append(viewport)
	var race := DuelRace.new()
	viewport.add_child(race)
	var pose := DuelItems.gameplay_fixture(player, fixture)
	race.prepare_pair(0, 1, player, pose, ai, ai_fixture)
	_tracks[player] = [race.telemetry(0).transform]
	_tracks[ai] = [race.telemetry(1).transform]
	race.release()


func _placeholder(spec: DuelItems.Item) -> Node3D:
	var model := Node3D.new()
	var color := Color.from_hsv(
		float(DuelItems.DISPLAY_IDS.find(spec.id)) / DuelItems.DISPLAY_IDS.size(),
		0.58,
		1.0,
	)
	var material := DuelVisuals.toon_material(color)
	for part: DuelItems.Collider in spec.colliders:
		var piece := MeshInstance3D.new()
		if part.shape == "ball":
			var sphere := SphereMesh.new()
			sphere.radius = part.half_extents.x
			sphere.height = 2 * sphere.radius
			sphere.radial_segments = 12
			sphere.rings = 6
			piece.mesh = sphere
		elif part.shape == "cylinder":
			var cylinder := CylinderMesh.new()
			cylinder.height = 2 * part.half_extents.y
			cylinder.top_radius = part.half_extents.x
			cylinder.bottom_radius = part.half_extents.x
			cylinder.radial_segments = 12
			piece.mesh = cylinder
		else:
			var box := BoxMesh.new()
			box.size = part.half_extents * 2
			piece.mesh = box
		piece.transform = part.local_transform()
		piece.material_override = material
		model.add_child(piece)
	return model


func _detach(model: Node3D) -> void:
	for part: MeshInstance3D in DuelItemModel.meshes(model):
		part.mesh = null
