class_name DuelTrack
extends Node3D

enum Side {
	NONE = 0,
	PLAYER = 1,
	AI = 2,
}

const UNIT := 0.25
const FINISH_CELLS := 35.0
const WIDTH := 5.0 * UNIT
const CENTERS := [-3.0 * UNIT, 3.0 * UNIT]
const END := FINISH_CELLS * UNIT
const RADIUS := 12.2 * UNIT
const ANGLE := 84.0 * PI / 180.0
const ARC := RADIUS * ANGLE
const FLAT_Z := RADIUS * sin(ANGLE)
const DROP := RADIUS * (1.0 - cos(ANGLE))
# 圆弧弦高误差小于 0.64 mm。过密的接触面会让薄底在多条接缝上持续下陷。
const SEGMENTS := 36
const THICKNESS := 0.14
const WALL := 0.06
const WALL_HEIGHT := 1.2
const DECK_SURFACE := Vector2(1.0, 0.0)
const WALL_SURFACE := Vector2(0.05, 0.02)
const STOP_SURFACE := Vector2(0.06, 0.86)
const CLEARANCE := 0.002
# 弧面切向承托盒与穿透恢复共用接触余量，三角网格在其下方封底。
const RECESS := CLEARANCE
const SHELL_DEPTH := 0.04
# 直道向上游延伸 0.5 m 时，端棱比弧面低约 43 mm，藏在封底层内。
const OVERLAP := 0.50
const STOP_SIZE := Vector3(WIDTH + 6.0 * UNIT + WALL * 2.0, 0.7 + THICKNESS, 0.5)
const STOP_CENTER := Vector3(0, -DROP + STOP_SIZE.y / 2.0 - THICKNESS, END + STOP_SIZE.z / 2.0)
const BOX_MIN := Vector3(-WIDTH / 2.0 + 0.015, 0.014 + 0.002, 0.02 + 0.015)
const BOX_MAX := Vector3(WIDTH / 2.0 - 0.015, 0.514, 0.66 - 0.015)
# 覆盖 36 段圆弧弦高误差（~0.64 mm）、CLEARANCE（2 mm）与空气墙接触数值容差，
# 绝不将侧墙厚度（WALL = 60 mm）或底板厚度（THICKNESS = 140 mm）当作可通行内腔。
const ENCLOSURE_TOLERANCE := 0.005

static var _deck_planes := _build_deck_planes()
static var _wall_quads := _build_wall_quads()

var air_walls: Array[StaticBody3D] = []
var backstop: StaticBody3D
var decks: Array[StaticBody3D] = []
var _side_walls: Array[Array] = [[], []]
var _lane_air_walls: Array[Array] = [[], []]
var _lane_backstops: Array[StaticBody3D] = []
var _split_backstop := false
var _standalone: bool


# 坡面距离以米计。局部 +Y 为法线，+Z 为下坡切线。
static func frame(distance: float) -> Transform3D:
	var angle := maxf(0.0, ANGLE - distance / RADIUS)
	var y := RADIUS * (1.0 - cos(angle)) - DROP
	var z := FLAT_Z - RADIUS * sin(angle) + maxf(0, distance - ARC)
	return Transform3D(Basis(Vector3.RIGHT, angle), Vector3(0, y, z))


static func distance_at(z: float) -> float:
	if z >= FLAT_Z:
		return ARC + z - FLAT_Z
	return ARC - RADIUS * asin((FLAT_Z - maxf(z, 0.0)) / RADIUS)


static func score(anchor: Vector3) -> float:
	return clampf(anchor.z / UNIT, 0.0, FINISH_CELLS)


static func measure_round(
	round_number: int,
	player_item: String,
	ai_item: String,
	player_s: float,
	ai_s: float,
	player_hit_wall: bool,
	ai_hit_wall: bool,
	player_part_id: String = "",
	ai_part_id: String = "",
	player_anchor: Vector3 = Vector3.ZERO,
	ai_anchor: Vector3 = Vector3.ZERO,
) -> Dictionary:
	var player := _measure_lane(
		player_item,
		player_s,
		player_hit_wall,
		player_item if player_part_id.is_empty() else player_part_id,
		player_anchor,
	)
	var ai := _measure_lane(
		ai_item,
		ai_s,
		ai_hit_wall,
		ai_item if ai_part_id.is_empty() else ai_part_id,
		ai_anchor,
	)
	var same_cell := floori(player_s) == floori(ai_s)
	var winner := Side.NONE
	if player.remaining != ai.remaining:
		winner = Side.PLAYER if player.remaining < ai.remaining else Side.AI
	return {
		"round_number": round_number,
		"player": player,
		"ai": ai,
		"winner": winner,
		"exact_tie": winner == Side.NONE,
		"same_cell": same_cell,
		"display_precision": 2 if same_cell else 1,
	}


# 严格按轨道实际内腔局部几何判定：水平在侧墙与上部侧封片内（±WIDTH/2），
# 纵向在前后空气墙与黄板内（[0, END]），顶部在顶盖内（<= WALL_HEIGHT），
# 底部位于 36 段圆弧弦面与平直滑面构成的凸滑面之上。
static func contains_point(
	lane: int,
	point: Vector3,
	tolerance: float = ENCLOSURE_TOLERANCE,
) -> bool:
	if not point.is_finite() or lane < 0 or lane >= CENTERS.size():
		return false
	if absf(point.x - CENTERS[lane]) > WIDTH * 0.5 + tolerance:
		return false
	if point.z < -tolerance or point.z > END + tolerance:
		return false
	if point.y > WALL_HEIGHT + tolerance:
		return false
	var profile := Vector3(0.0, point.y, point.z)
	for plane: Plane in _deck_planes:
		if plane.distance_to(profile) < -tolerance:
			return false
	return true


# 判断刚体部件整体是否仍在轨道封壳内：
# 质心必须严格位于内腔（contains_point）；若锚点与质心偏心（如细长柄部），
# 仅允许锚点落在真实 36+1 段实体侧墙断面（严格排除起点三角封片与上部空气封片）的 60 mm 墙厚内，
# 且仍须位于滑面之上、顶盖/前后板与侧墙外表面之内。
static func contains_part(
	lane: int,
	center_world: Vector3,
	anchor_world: Vector3,
	tolerance: float = ENCLOSURE_TOLERANCE,
) -> bool:
	if not contains_point(lane, center_world, tolerance):
		return false
	if contains_point(lane, anchor_world, tolerance):
		return true
	if anchor_world.is_equal_approx(center_world):
		return false
	if (
		not anchor_world.is_finite() or anchor_world.z < -tolerance
		or anchor_world.z > END + tolerance or anchor_world.y > WALL_HEIGHT + tolerance
	):
		return false
	if absf(anchor_world.x - CENTERS[lane]) > WIDTH * 0.5 + WALL + tolerance:
		return false
	var profile := Vector3(0.0, anchor_world.y, anchor_world.z)
	for plane: Plane in _deck_planes:
		if plane.distance_to(profile) < -tolerance:
			return false
	return _in_solid_side_wall(profile, tolerance)


# 沿碰撞网格的实际弦面消除交叠。曲率恒定，圆心到球心的方向决定最近的弦。
static func sphere_recovery(center: Vector3, radius: float) -> Vector3:
	if absf(center.x) > WIDTH * 0.5 or center.z < 0.0 or center.z > END or center.y > radius:
		return Vector3.ZERO
	var normal := Vector3.UP
	var gap := center.y + DROP
	if center.z < FLAT_Z:
		var radial := Vector3(0, RADIUS - DROP - center.y, FLAT_Z - center.z)
		var step := ANGLE / SEGMENTS
		var angle := atan2(radial.z, radial.y)
		if angle > ANGLE:
			return Vector3.ZERO
		var middle := (floorf(angle / step) + 0.5) * step
		normal = Vector3(0, cos(middle), sin(middle))
		gap = RADIUS * cos(step * 0.5) - radial.dot(normal)
	if gap < -THICKNESS:
		return Vector3.ZERO
	return normal * maxf(0.0, radius - gap - CLEARANCE)


# 圆柱的支撑点可能在端面边缘。按每个弦面的法向找极值，再由实际落点核对有限滑面。
static func cylinder_recovery(center: Vector3, axis: Vector3, half: Vector3) -> Vector3:
	var result := Vector3.ZERO
	var bound := Vector2(half.x, half.y).length()
	for plane: Plane in _deck_planes:
		if plane.distance_to(center) > bound:
			continue
		var cap := center - axis * signf(plane.normal.dot(axis)) * half.y
		var radial := plane.normal.slide(axis)
		if not radial.is_zero_approx():
			cap -= radial.normalized() * half.x
		var recovery := sphere_recovery(cap, 0.0)
		if recovery.length_squared() > result.length_squared():
			result = recovery
	return result


static func placement(item: DuelItems.Item, lane: int, pose: DuelItems.Fixture) -> Transform3D:
	var orientation := Basis(pose.quaternion)
	var half := item.dimensions * 0.5
	var center := item.collision_bounds().get_center()
	var visual := Transform3D(orientation, Vector3.ZERO) * AABB(center - half, item.dimensions)
	if item.colliders.size() == 1 and item.colliders[0].shape == "ball":
		var radius := half[half.max_axis_index()] * 1.02
		visual = AABB(-Vector3.ONE * radius, Vector3.ONE * radius * 2.0)
	var bounds := visual
	for part: DuelItems.Collider in item.colliders:
		var local := orientation * part.local_transform().basis
		var shape_basis := Basis.IDENTITY if part.shape == "ball" else local
		var part_frame := Transform3D(shape_basis, orientation * part.offset)
		bounds = bounds.merge(part_frame * AABB(-part.half_extents, part.half_extents * 2.0))
	var ratios := Vector3((pose.lateral_ratio + 1.0) * 0.5, pose.lift_ratio, pose.s_ratio)
	var point := BOX_MIN - bounds.position + (BOX_MAX - BOX_MIN - bounds.size) * ratios
	point.x += CENTERS[lane]
	return Transform3D(orientation, point)


# 断面沿环绕顺序连接，首尾封口。渲染自行决定采样数。
static func faces(
	width: float,
	bottom: float,
	top: float,
	samples: int,
	min_top_y := -INF,
) -> PackedVector3Array:
	var result := PackedVector3Array()
	var previous := PackedVector3Array()
	var half := width * 0.5
	for i: int in samples + 2:
		var distance := ARC * i / samples if i <= samples else distance_at(END)
		var section := frame(distance) * PackedVector3Array(
			[
				Vector3(-half, bottom, 0),
				Vector3(half, bottom, 0),
				Vector3(half, top, 0),
				Vector3(-half, top, 0),
			]
		)
		# 保持直道标高，让水平面向上游延伸到埋在弧坡下的交线。
		for index: int in [2, 3]:
			section[index].y = maxf(section[index].y, min_top_y)
		if i == 0:
			_quad(result, section[0], section[1], section[2], section[3])
		else:
			for j: int in 4:
				var next := (j + 1) % 4
				_quad(result, previous[j], section[j], section[next], previous[next])
		previous = section
	_quad(result, previous[3], previous[2], previous[1], previous[0])
	return result


static func _measure_lane(
	item: String,
	distance: float,
	hit_wall: bool,
	leading_part_id: String,
	anchor_world: Vector3,
) -> Dictionary:
	return {
		"item": item,
		"s": distance,
		"remaining": FINISH_CELLS - distance,
		"hit_end_wall": hit_wall,
		"leading_part_id": leading_part_id,
		"anchor_world": anchor_world,
	}


# 严格按与 faces(WALL, 0.0, WALL_HEIGHT, SEGMENTS) 同源的 37 个凸四边形断面做精确 2D 欧氏距离判定，
# 零近似误差地排除起点三角空气封片、圆弧弦顶点外侧与弧直交界上沿空气封片。
static func _in_solid_side_wall(profile: Vector3, tolerance: float) -> bool:
	var p := Vector2(profile.z, profile.y)
	var tol := maxf(tolerance, 0.0)
	var tol_sq := tol * tol
	for quad: PackedVector2Array in _wall_quads:
		var has_pos := false
		var has_neg := false
		for j: int in 4:
			var v0 := quad[j]
			var v1 := quad[(j + 1) % 4]
			var cross := (v1 - v0).cross(p - v0)
			if cross > 0.0:
				has_pos = true
			elif cross < 0.0:
				has_neg = true
		if not (has_pos and has_neg):
			return true
		if tol > 0.0:
			for j: int in 4:
				var closest := Geometry2D.get_closest_point_to_segment(
					p,
					quad[j],
					quad[(j + 1) % 4],
				)
				if p.distance_squared_to(closest) <= tol_sq:
					return true
	return false


static func _build_wall_quads() -> Array[PackedVector2Array]:
	var quads: Array[PackedVector2Array] = []
	for i: int in SEGMENTS + 1:
		var d0 := ARC * i / SEGMENTS
		var d1 := ARC * (i + 1) / SEGMENTS if i < SEGMENTS else distance_at(END)
		var f0 := frame(d0)
		var f1 := frame(d1)
		var b0 := f0.origin
		var b1 := f1.origin
		var t1 := f1 * (Vector3.UP * WALL_HEIGHT)
		var t0 := f0 * (Vector3.UP * WALL_HEIGHT)
		quads.append(
			PackedVector2Array(
				[Vector2(b0.z, b0.y), Vector2(b1.z, b1.y), Vector2(t1.z, t1.y), Vector2(t0.z, t0.y)]
			)
		)
	return quads


static func _build_deck_planes() -> Array[Plane]:
	var planes: Array[Plane] = []
	for i: int in SEGMENTS:
		var middle := frame(ARC * (i + 0.5) / SEGMENTS)
		planes.append(Plane(middle.basis.y, frame(ARC * i / SEGMENTS).origin))
	planes.append(Plane(Vector3.UP, -DROP))
	return planes


static func _quad(
	vertices: PackedVector3Array,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
) -> void:
	vertices.append_array(PackedVector3Array([a, b, c, a, c, d]))


func _init(standalone := true) -> void:
	_standalone = standalone


func _ready() -> void:
	var deck := ConcavePolygonShape3D.new()
	deck.set_faces(faces(WIDTH, -THICKNESS, -SHELL_DEPTH, SEGMENTS, -DROP))
	var wall := ConcavePolygonShape3D.new()
	wall.set_faces(faces(WALL, 0.0, WALL_HEIGHT, SEGMENTS))
	for lane: int in CENTERS.size():
		var center: float = CENTERS[lane]
		var surface := _static_body(deck, Vector3.RIGHT * center, DECK_SURFACE)
		_add_backing(surface)
		decks.append(surface)
		for side: float in [-1.0, 1.0]:
			var x: float = center + side * (WIDTH + WALL) * 0.5
			_side_walls[lane].append(_static_body(wall, Vector3.RIGHT * x, WALL_SURFACE))
	var shape := BoxShape3D.new()
	shape.size = STOP_SIZE
	backstop = _static_body(shape, STOP_CENTER, STOP_SURFACE)
	backstop.name = "Backstop"
	apply_surfaces()
	if _standalone:
		close_track()


func close_track() -> void:
	var width := STOP_SIZE.x
	var top := STOP_CENTER.y + STOP_SIZE.y * 0.5
	_air_box(Vector3(width, WALL_HEIGHT + THICKNESS, WALL), Vector3(0, -THICKNESS, -WALL))
	_air_box(Vector3(width, WALL_HEIGHT - top, WALL), Vector3(0, top, END))
	_air_box(Vector3(width, WALL, END + 2.0 * WALL), Vector3(0, WALL_HEIGHT, -WALL))
	# 原侧墙沿圆弧法线延伸。起点有一块三角缺口，直道上沿也低于水平顶盖。
	var cap := ConcavePolygonShape3D.new()
	var vertices := PackedVector3Array()
	var start := Vector3.ZERO
	for i: int in SEGMENTS + 2:
		var distance := ARC * i / SEGMENTS if i <= SEGMENTS else distance_at(END)
		var end := frame(distance) * (Vector3.UP * WALL_HEIGHT)
		_quad(
			vertices,
			start,
			end,
			Vector3(0, WALL_HEIGHT, end.z),
			Vector3(0, WALL_HEIGHT, start.z),
		)
		start = end
	cap.backface_collision = true
	cap.set_faces(vertices)
	for lane: int in CENTERS.size():
		var center: float = CENTERS[lane]
		for side: float in [-1.0, 1.0]:
			var x: float = center + side * WIDTH * 0.5
			var wall_body := _static_body(cap, Vector3.RIGHT * x, WALL_SURFACE)
			wall_body.set_meta("lane", lane)
			air_walls.append(wall_body)
			_lane_air_walls[lane].append(wall_body)
	for body: StaticBody3D in air_walls:
		body.set_meta("air_wall", true)
	apply_surfaces()


func backstop_for_lane(lane: int) -> StaticBody3D:
	if _split_backstop and lane >= 0 and lane < _lane_backstops.size():
		return _lane_backstops[lane]
	return backstop


func apply_surfaces(snapshot: Dictionary = { }, lane_snapshots: Array[Dictionary] = []) -> void:
	var stop_coeff := _resolve_surface("stop", snapshot, STOP_SURFACE)
	var left_snap := _lane_snap(snapshot, lane_snapshots, 0)
	var right_snap := _lane_snap(snapshot, lane_snapshots, 1)
	var left_stop := _resolve_surface("stop", left_snap, STOP_SURFACE)
	var right_stop := _resolve_surface("stop", right_snap, STOP_SURFACE)
	var needs_split := (
		backstop != null and not lane_snapshots.is_empty()
		and not left_stop.is_equal_approx(right_stop)
	)
	_split_backstop = needs_split
	if needs_split:
		_ensure_lane_backstops()
		backstop.collision_layer = 0
		var stops := [left_stop, right_stop]
		for lane: int in _lane_backstops.size():
			var lane_stop := _lane_backstops[lane]
			lane_stop.collision_layer = 1
			if lane_stop.physics_material_override != null:
				lane_stop.physics_material_override.friction = stops[lane].x
				lane_stop.physics_material_override.bounce = stops[lane].y
	else:
		if backstop != null:
			backstop.collision_layer = 1
			if backstop.physics_material_override != null:
				backstop.physics_material_override.friction = stop_coeff.x
				backstop.physics_material_override.bounce = stop_coeff.y
		for lane_stop: StaticBody3D in _lane_backstops:
			lane_stop.collision_layer = 0
	var shared_wall := _resolve_surface("wall", snapshot, WALL_SURFACE)
	for body: StaticBody3D in air_walls:
		if not body.has_meta("lane") and body.physics_material_override != null:
			body.physics_material_override.friction = shared_wall.x
			body.physics_material_override.bounce = shared_wall.y
	for lane: int in decks.size():
		var lane_snap := _lane_snap(snapshot, lane_snapshots, lane)
		var deck_coeff := _resolve_surface("deck", lane_snap, DECK_SURFACE)
		var deck_body := decks[lane]
		if deck_body.physics_material_override != null:
			deck_body.physics_material_override.friction = deck_coeff.x
			deck_body.physics_material_override.bounce = deck_coeff.y
		var wall_coeff := _resolve_surface("wall", lane_snap, WALL_SURFACE)
		for side_wall: StaticBody3D in _side_walls[lane]:
			if side_wall.physics_material_override != null:
				side_wall.physics_material_override.friction = wall_coeff.x
				side_wall.physics_material_override.bounce = wall_coeff.y
		for air_wall: StaticBody3D in _lane_air_walls[lane]:
			if air_wall.physics_material_override != null:
				air_wall.physics_material_override.friction = wall_coeff.x
				air_wall.physics_material_override.bounce = wall_coeff.y


func _resolve_surface(surface_id: String, snapshot: Dictionary, fallback: Vector2) -> Vector2:
	if DuelPhysicsCatalog.has_track_surface(surface_id, snapshot):
		return DuelPhysicsCatalog.track_surface(surface_id, snapshot)
	return fallback


func _lane_snap(snapshot: Dictionary, lane_snapshots: Array[Dictionary], lane: int) -> Dictionary:
	if lane < lane_snapshots.size() and not lane_snapshots[lane].is_empty():
		return lane_snapshots[lane]
	return snapshot


func _ensure_lane_backstops() -> void:
	if _lane_backstops.size() == 2:
		return
	var half_size := Vector3(STOP_SIZE.x * 0.5, STOP_SIZE.y, STOP_SIZE.z)
	var space := PhysicsServer3D.body_get_space(backstop.get_rid())
	for lane: int in 2:
		var shape := BoxShape3D.new()
		shape.size = half_size
		var sign_x := -1.0 if lane == 0 else 1.0
		var center := Vector3(sign_x * STOP_SIZE.x * 0.25, STOP_CENTER.y, STOP_CENTER.z)
		var body := _static_body(shape, center, STOP_SURFACE)
		body.name = "BackstopLane%d" % lane
		if space.is_valid():
			PhysicsServer3D.body_set_space(body.get_rid(), space)
		_lane_backstops.append(body)


func _air_box(size: Vector3, bottom_front: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	box.margin = 0.0
	var center := bottom_front + Vector3(0, size.y, size.z) * 0.5
	air_walls.append(_static_body(box, center, WALL_SURFACE))


# 相邻承托盒在各自的切平面上延伸，薄底物品跨段时只会碰到朝上的大面。
func _add_backing(deck: StaticBody3D) -> void:
	for i: int in SEGMENTS + 1:
		var start := ARC * i / SEGMENTS
		var end := ARC * (i + 1) / SEGMENTS if i < SEGMENTS else distance_at(END)
		var center := frame((start + end) * 0.5)
		var before := OVERLAP if i > 0 else 0.0
		var after := OVERLAP if i < SEGMENTS else 0.0
		var shape := BoxShape3D.new()
		shape.margin = 0.0
		shape.size = Vector3(WIDTH, THICKNESS - RECESS, end - start + before + after)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		var offset := Vector3(0, -RECESS - shape.size.y * 0.5, (after - before) * 0.5)
		collision.transform = center.translated_local(offset)
		deck.add_child(collision)


func _static_body(shape: Shape3D, point: Vector3, coefficients: Vector2) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = point
	var surface := PhysicsMaterial.new()
	surface.friction = coefficients.x
	surface.bounce = coefficients.y
	body.physics_material_override = surface
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	return body
