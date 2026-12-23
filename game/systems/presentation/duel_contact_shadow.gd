class_name DuelContactShadow
extends RefCounted

const MAX_PARTS := 12
const MAX_ALPHA := 0.54
const BASE_SOFT := 0.019
const MAX_SOFT := 0.078
const PAD_MARGIN := 0.008
const TRACK_OFFSET := 0.008
const TABLE_OFFSET := 0.003

static var _unit_plane: PlaneMesh


static func create() -> MeshInstance3D:
	if _unit_plane == null:
		_unit_plane = PlaneMesh.new()
		_unit_plane.size = Vector2.ONE
		_unit_plane.subdivide_width = 1
		_unit_plane.subdivide_depth = 6
	var paint := ShaderMaterial.new()
	paint.shader = DuelVisuals.SHADOW_SHADER
	var bounds := PackedVector4Array()
	bounds.resize(MAX_PARTS)
	var axes := PackedVector4Array()
	axes.resize(MAX_PARTS)
	var alphas := PackedFloat32Array()
	alphas.resize(MAX_PARTS)
	paint.set_shader_parameter("part_count", 0)
	paint.set_shader_parameter("plane_size", Vector2.ONE)
	paint.set_shader_parameter("curvature", 0.0)
	paint.set_shader_parameter("max_z_curve", 10.0)
	paint.set_shader_parameter("part_bounds", bounds)
	paint.set_shader_parameter("part_axes", axes)
	paint.set_shader_parameter("part_alpha", alphas)
	var shadow := MeshInstance3D.new()
	shadow.name = "Shadow"
	shadow.mesh = _unit_plane
	shadow.material_override = paint
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.visible = false
	shadow.set_meta("shadow_bounds", bounds)
	shadow.set_meta("shadow_axes", axes)
	shadow.set_meta("shadow_alphas", alphas)
	return shadow


# 赛道圆弧段按圆心到目标点的径向最近点投影，避免高坡同 z 垂直投射离脚。
static func track_surface(point: Vector3) -> Dictionary:
	if point.z >= DuelTrack.FLAT_Z:
		var flat_dist := DuelTrack.ARC + clampf(
			point.z - DuelTrack.FLAT_Z,
			0.0,
			DuelTrack.END - DuelTrack.FLAT_Z,
		)
		var flat_frame := DuelTrack.frame(flat_dist)
		flat_frame.origin.x = point.x
		return { "frame": flat_frame, "curvature": 0.0, "flat_margin": 10.0 }
	var center_y := DuelTrack.RADIUS - DuelTrack.DROP
	var dy := center_y - point.y
	var dz := DuelTrack.FLAT_Z - point.z
	var angle := clampf(atan2(dz, dy), 0.0, DuelTrack.ANGLE)
	var distance := DuelTrack.ARC - angle * DuelTrack.RADIUS
	var arc_frame := DuelTrack.frame(distance)
	arc_frame.origin.x = point.x
	return {
		"frame": arc_frame,
		"curvature": 1.0 / DuelTrack.RADIUS,
		"flat_margin": maxf(0.0, DuelTrack.ARC - distance),
	}


# 选物桌由水平桌面和前倾斜面组成，按法向最近点择近承托面。
static func table_surface(
	point: Vector3,
	top: float,
	start_z: float,
	ramp_angle: float,
	ramp_length: float,
) -> Transform3D:
	var p_flat := Vector3(point.x, top, maxf(point.z, start_z))
	var edge := Vector3(point.x, top, start_z)
	var down_dir := Vector3(0.0, -sin(ramp_angle), -cos(ramp_angle))
	var slope_len := ramp_length / cos(ramp_angle)
	var proj := clampf((point - edge).dot(down_dir), 0.0, slope_len)
	var p_ramp := edge + down_dir * proj
	if point.distance_squared_to(p_ramp) < point.distance_squared_to(p_flat):
		return Transform3D(Basis(Vector3.RIGHT, -ramp_angle), p_ramp)
	return Transform3D(Basis.IDENTITY, p_flat)


static func update_on_track(
	shadow: MeshInstance3D,
	colliders: Array[DuelItems.Collider],
	body_transform: Transform3D,
	offset := TRACK_OFFSET,
	max_height := 0.65,
) -> bool:
	var anchor := _colliders_center(colliders, body_transform)
	var surface := track_surface(anchor)
	# 弧坡附近按支撑面贴合，高弹时改用物体当前水平位置，避免影子滞后。
	var mode: String = shadow.get_meta("lighting", "a")
	var air_mix := 0.0
	if mode == "c" or (mode == "b" and anchor.z < DuelTrack.FLAT_Z):
		var nearest: Transform3D = surface.frame
		var gap := INF
		for part: DuelItems.Collider in colliders:
			var pose := body_transform * part.local_transform()
			var normal := nearest.basis.y
			var support := _support_extent(part, pose.basis, normal)
			gap = minf(gap, normal.dot(pose.origin - nearest.origin) - support)
		# 陡坡上垂直投影会跳到很远的下坡位置，渐入缓坡后再对齐水平刻度。
		var blend := smoothstep(0.03, 0.45, gap) * smoothstep(0.38, 0.84, nearest.basis.y.y)
		if mode == "c":
			air_mix = smoothstep(0.11, 0.43, gap)
			shadow.set_meta("native_strength", 1.0 - air_mix)
		if blend > 0.0 and anchor.z < DuelTrack.FLAT_Z:
			var z := lerpf(nearest.origin.z, anchor.z, blend)
			var distance := DuelTrack.distance_at(z)
			var foot := DuelTrack.frame(distance)
			foot.origin.x = anchor.x
			surface.frame = foot
			surface.flat_margin = DuelTrack.ARC - distance
			body_transform.origin -= foot.basis.z * foot.basis.z.dot(anchor - foot.origin)
	return update_on_surface(
		shadow,
		colliders,
		body_transform,
		surface.frame,
		offset,
		surface.curvature,
		surface.flat_margin,
		max_height,
		Vector2.ZERO,
		Transform3D.IDENTITY,
		false,
		air_mix,
	)


static func update_on_surface(
	shadow: MeshInstance3D,
	colliders: Array[DuelItems.Collider],
	body_transform: Transform3D,
	surface: Transform3D,
	offset := TABLE_OFFSET,
	curvature := 0.0,
	flat_margin := 10.0,
	max_height := 0.65,
	light_shift := Vector2.ZERO,
	parent_inverse := Transform3D.IDENTITY,
	use_parent_inverse := false,
	air_mix := 0.0,
) -> bool:
	var paint := shadow.material_override as ShaderMaterial
	var lighting: String = shadow.get_meta("lighting", "a")
	if paint == null or colliders.is_empty() or lighting == "n":
		shadow.visible = false
		return false
	var bounds: PackedVector4Array = shadow.get_meta("shadow_bounds")
	var axes: PackedVector4Array = shadow.get_meta("shadow_axes")
	var alphas: PackedFloat32Array = shadow.get_meta("shadow_alphas")
	var count := mini(colliders.size(), MAX_PARTS)
	var sx := surface.basis.x
	var sy := surface.basis.y
	var sz := surface.basis.z
	var min_xz := Vector2(INF, INF)
	var max_xz := Vector2(-INF, -INF)
	var active := 0
	for i: int in count:
		var collider := colliders[i]
		var part_xform := body_transform * collider.local_transform()
		var rel := part_xform.origin - surface.origin
		var center_2d := Vector2(rel.dot(sx), rel.dot(sz))
		var center_h := rel.dot(sy)
		var support_h := _support_extent(collider, part_xform.basis, sy)
		var gap := maxf(0.0, center_h - support_h)
		# 长杆斜靠时，最低端接触地面，杆身仍然离地。
		if collider.shape in ["cylinder", "capsule"]:
			var axis := part_xform.basis.y
			var rise := absf(axis.dot(sy)) * collider.half_extents.y
			gap += rise * axis.slide(sy).length()
		var fade := 1.0 - smoothstep(0.0, max_height, gap)
		# 同一刚体也有高低差。贴地的吸盘边缘比悬起的木柄更深、更清楚。
		var strength := MAX_ALPHA * fade / (1.0 + gap * 8.0)
		if lighting == "b":
			# 保留腾空参照，落地时只显示同一层清晰的部件影。
			var air := 1.0 - smoothstep(1.1, 1.9, gap)
			strength = air * (0.27 + 0.33 / (1.0 + gap * 15.0))
		elif lighting == "c":
			var contact := strength * 0.56 * (1.0 - smoothstep(0.01, 0.18, gap))
			strength = lerpf(contact, 0.31, air_mix)
		if strength <= 0.002:
			continue
		var shrink := 1.0 - 0.50 * smoothstep(0.0, max_height, gap)
		var soft := minf(BASE_SOFT + gap * 0.26, MAX_SOFT)
		if lighting == "b" or air_mix > 0.0:
			shrink = 1.0 + 0.23 * smoothstep(0.05, 0.85, gap)
			soft = minf(0.018 + gap * 0.12, 0.099)
		var projected := _project_collider_2d(collider, part_xform.basis, sx, sz)
		var dir: Vector2 = projected.dir
		var half: Vector2 = projected.half * shrink
		var corner: float = projected.corner * shrink
		center_2d += light_shift * gap
		bounds[active] = Vector4(center_2d.x, center_2d.y, half.x, half.y)
		axes[active] = Vector4(dir.x, dir.y, corner, soft)
		alphas[active] = strength
		var ext_x := absf(dir.x) * half.x + absf(dir.y) * half.y + soft + PAD_MARGIN
		var ext_z := absf(dir.y) * half.x + absf(dir.x) * half.y + soft + PAD_MARGIN
		min_xz.x = minf(min_xz.x, center_2d.x - ext_x)
		min_xz.y = minf(min_xz.y, center_2d.y - ext_z)
		max_xz.x = maxf(max_xz.x, center_2d.x + ext_x)
		max_xz.y = maxf(max_xz.y, center_2d.y + ext_z)
		active += 1
	if active == 0:
		shadow.visible = false
		return false
	var mid := (min_xz + max_xz) * 0.5
	var span := (max_xz - min_xz).max(Vector2(0.04, 0.04))
	for i: int in active:
		var entry := bounds[i]
		bounds[i] = Vector4(entry.x - mid.x, entry.y - mid.y, entry.z, entry.w)
	var world_origin := surface.origin + sx * mid.x + sz * mid.y + sy * offset
	var world_basis := surface.basis * Basis.from_scale(Vector3(span.x, 1.0, span.y))
	var world_xform := Transform3D(world_basis, world_origin)
	shadow.transform = parent_inverse * world_xform if use_parent_inverse else world_xform
	paint.set_shader_parameter("part_count", active)
	paint.set_shader_parameter("plane_size", span)
	paint.set_shader_parameter("curvature", curvature)
	paint.set_shader_parameter("max_z_curve", maxf(0.0, flat_margin - mid.y))
	paint.set_shader_parameter("part_bounds", bounds)
	paint.set_shader_parameter("part_axes", axes)
	paint.set_shader_parameter("part_alpha", alphas)
	shadow.visible = true
	return true


# 正交转台与图鉴共用的 2D 按部件投影：以最低触地平面为基准，随姿态实时变形。
static func project_2d(
	colliders: Array[DuelItems.Collider],
	model_basis: Basis,
	floor_origin: Vector2,
	scale_px: float,
	tilt_squash := 0.28,
	model_offset := Vector3.ZERO,
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if colliders.is_empty() or scale_px <= 0.0:
		return result
	# 镜头俯角已经包含在模型姿态中。先还原到台面坐标，再把投影映回画布。
	var pitch := asin(tilt_squash)
	var floor_basis := Basis(Vector3.RIGHT, -pitch) * model_basis
	var min_y := INF
	var centers: Array[Vector3] = []
	var supports: Array[float] = []
	var bases: Array[Basis] = []
	for collider: DuelItems.Collider in colliders:
		var local := collider.local_transform()
		var center := floor_basis * (local.origin + model_offset)
		var shape_basis := floor_basis * local.basis
		var support := _support_extent(collider, shape_basis, Vector3.UP)
		min_y = minf(min_y, center.y - support)
		centers.append(center)
		supports.append(support)
		bases.append(shape_basis)
	var count := mini(colliders.size(), MAX_PARTS)
	for i: int in count:
		var collider := colliders[i]
		var center := centers[i]
		var gap := maxf(0.0, (center.y - supports[i]) - min_y)
		var fade := 1.0 - smoothstep(0.0, 0.34, gap)
		var alpha := 0.34 * fade / (1.0 + gap * 9.0)
		if alpha <= 0.01:
			continue
		var projected := _project_collider_2d(collider, bases[i], Vector3.RIGHT, Vector3.BACK)
		var dir: Vector2 = projected.dir
		var half: Vector2 = projected.half * (1.0 - 0.15 * smoothstep(0.0, 0.34, gap))
		var corner: float = projected.corner
		var screen_pos := floor_origin + Vector2(
			center.x * scale_px,
			(-min_y * cos(pitch) + center.z * tilt_squash) * scale_px,
		)
		result.append(
			{
				"pos": screen_pos,
				"dir": dir,
				"half": half * scale_px,
				"corner": corner * scale_px,
				"squash": tilt_squash,
				"alpha": alpha,
				"soft": clampf((0.023 + gap * 0.24) * scale_px, 3.0, 32.0),
			}
		)
	return result


static func draw_2d(canvas: CanvasItem, parts: Array[Dictionary], tint := DuelVisuals.INK) -> void:
	for part: Dictionary in parts:
		var half: Vector2 = part.half
		var softness: float = part.soft
		var inset := minf(softness, minf(half.x, half.y) * 0.72)
		for layer: int in 8:
			var edge := lerpf(softness, -inset, layer / 7.0)
			var poly := _rounded_poly_2d(
				part.pos,
				part.dir,
				half + Vector2.ONE * edge,
				part.corner + edge,
				part.squash,
			)
			canvas.draw_colored_polygon(poly, Color(tint, part.alpha / 8.0))


static func _rounded_poly_2d(
	origin: Vector2,
	dir: Vector2,
	half: Vector2,
	corner: float,
	squash: float,
) -> PackedVector2Array:
	var perp := Vector2(-dir.y, dir.x)
	var r := maxf(minf(corner, minf(half.x, half.y)), 0.5)
	var inner := (half - Vector2.ONE * r).max(Vector2.ZERO)
	var points := PackedVector2Array()
	if inner.x < 0.5 and inner.y < 0.5:
		var segments := 16
		for i: int in segments:
			var angle := TAU * float(i) / float(segments)
			var local := Vector2(cos(angle) * half.x, sin(angle) * half.y)
			var xz := dir * local.x + perp * local.y
			points.append(origin + Vector2(xz.x, xz.y * squash))
		return points
	var steps := 4
	var corners: Array[Vector2] = [
		Vector2(inner.x, inner.y),
		Vector2(-inner.x, inner.y),
		Vector2(-inner.x, -inner.y),
		Vector2(inner.x, -inner.y),
	]
	for c: int in 4:
		var start_angle := c * PI * 0.5
		for s: int in steps + 1:
			var angle := start_angle + (PI * 0.5) * (float(s) / steps)
			var local: Vector2 = corners[c] + Vector2(cos(angle), sin(angle)) * r
			var xz: Vector2 = dir * local.x + perp * local.y
			var pt := origin + Vector2(xz.x, xz.y * squash)
			if points.is_empty() or points[points.size() - 1].distance_squared_to(pt) > 0.25:
				points.append(pt)
	while points.size() > 3 and points[points.size() - 1].distance_squared_to(points[0]) <= 0.25:
		points.resize(points.size() - 1)
	return points


static func _colliders_center(
	colliders: Array[DuelItems.Collider],
	body_transform: Transform3D,
) -> Vector3:
	if colliders.is_empty():
		return body_transform.origin
	var sum := Vector3.ZERO
	for collider: DuelItems.Collider in colliders:
		sum += body_transform * collider.offset
	return sum / float(colliders.size())


static func _support_extent(
	collider: DuelItems.Collider,
	shape_basis: Basis,
	normal: Vector3,
) -> float:
	var n := normal.normalized()
	var half := collider.half_extents
	match collider.shape:
		"ball":
			var r := half.x
			var vx := shape_basis.x.dot(n) * r
			var vy := shape_basis.y.dot(n) * r
			var vz := shape_basis.z.dot(n) * r
			return sqrt(vx * vx + vy * vy + vz * vz)
		"capsule":
			var axis := shape_basis.y
			var axis_len := axis.length()
			var r := half.x * maxf(shape_basis.x.length(), shape_basis.z.length())
			if axis_len <= 1e-6:
				return r
			var axial := absf(n.dot(axis / axis_len))
			return axial * maxf(half.y * axis_len - r, 0.0) + r
		"cylinder":
			var axis := shape_basis.y
			var axis_len := axis.length()
			var r := half.x * maxf(shape_basis.x.length(), shape_basis.z.length())
			if axis_len <= 1e-6:
				return r
			var axial := absf(n.dot(axis / axis_len))
			var radial := sqrt(maxf(0.0, 1.0 - axial * axial))
			return axial * (half.y * axis_len) + radial * r
		_:
			var extent := 0.0
			for i: int in 3:
				extent += absf(n.dot(shape_basis[i])) * half[i]
			return extent


static func _project_collider_2d(
	collider: DuelItems.Collider,
	shape_basis: Basis,
	sx: Vector3,
	sz: Vector3,
) -> Dictionary:
	var half := collider.half_extents
	match collider.shape:
		"ball":
			var r := half.x
			var hx := sqrt(
				(shape_basis.x.dot(sx) * r) ** 2 + (shape_basis.y.dot(sx) * r) ** 2
				+ (shape_basis.z.dot(sx) * r) ** 2,
			)
			var hz := sqrt(
				(shape_basis.x.dot(sz) * r) ** 2 + (shape_basis.y.dot(sz) * r) ** 2
				+ (shape_basis.z.dot(sz) * r) ** 2,
			)
			return {
				"dir": Vector2.RIGHT,
				"half": Vector2(maxf(hx, 0.01), maxf(hz, 0.01)),
				"corner": maxf(minf(hx, hz), 0.01),
			}
		"capsule":
			var axis := shape_basis.y
			var a2 := Vector2(axis.dot(sx), axis.dot(sz))
			var proj := a2.length()
			var r := half.x * maxf(shape_basis.x.length(), shape_basis.z.length())
			if proj <= 0.001:
				return { "dir": Vector2.RIGHT, "half": Vector2(r, r), "corner": r }
			var dir := a2 / proj
			var h_long := proj * maxf(half.y - half.x, 0.0) + r
			return { "dir": dir, "half": Vector2(h_long, r), "corner": r }
		"cylinder":
			var axis := shape_basis.y
			var a2 := Vector2(axis.dot(sx), axis.dot(sz))
			var proj := a2.length()
			var r := half.x * maxf(shape_basis.x.length(), shape_basis.z.length())
			if proj <= 0.001:
				return { "dir": Vector2.RIGHT, "half": Vector2(r, r), "corner": r }
			var dir := a2 / proj
			var axis_len := maxf(axis.length(), 0.0001)
			var sin_tilt := clampf(proj / axis_len, 0.0, 1.0)
			var cos_tilt := sqrt(maxf(0.0, 1.0 - sin_tilt * sin_tilt))
			var h_long := proj * half.y + cos_tilt * r
			var corner := r * lerpf(1.0, 0.32, sin_tilt)
			return { "dir": dir, "half": Vector2(h_long, r), "corner": corner }
		_:
			var v0 := Vector2(shape_basis.x.dot(sx), shape_basis.x.dot(sz)) * half.x
			var v1 := Vector2(shape_basis.y.dot(sx), shape_basis.y.dot(sz)) * half.y
			var v2 := Vector2(shape_basis.z.dot(sx), shape_basis.z.dot(sz)) * half.z
			var primary := v0
			if v1.length_squared() > primary.length_squared():
				primary = v1
			if v2.length_squared() > primary.length_squared():
				primary = v2
			var dir := primary.normalized() if primary.length_squared() > 1e-8 else Vector2.RIGHT
			var perp := Vector2(-dir.y, dir.x)
			var hu := absf(v0.dot(dir)) + absf(v1.dot(dir)) + absf(v2.dot(dir))
			var hv := absf(v0.dot(perp)) + absf(v1.dot(perp)) + absf(v2.dot(perp))
			var min_h := minf(hu, hv)
			var corner := minf(min_h, maxf(collider.border_radius, min_h * 0.16))
			return { "dir": dir, "half": Vector2(maxf(hu, 0.01), maxf(hv, 0.01)), "corner": corner }
