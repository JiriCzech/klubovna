class_name RecordClipProbe
extends Node
## Test tool: every frame it looks whether a record or a sleeve of the gramophone cuts through something: a
## triangle of the room round the gramophone, of a moving part (lid, tonearm, platter, buttons, drawers), of
## another record or of a sleeve.
##
## A record counts as a flat disc at its middle plane. Two tests per triangle: an edge of the triangle goes
## through the disc (further than TOLERANCE inside its rim, and not through the spindle's hole), or the disc's
## rim goes through the triangle (further than TOLERANCE behind it). A record lying on the platter or standing in
## its sleeve touches both and cuts neither.
##
## A sleeve counts as its mesh: an edge of it through a triangle of a body, or an edge of the body through one of
## its triangles. The depth is the least of how far the sleeve's triangle sticks through the plane of the body's
## triangle and how far inside the outline the edge goes through: a sleeve standing on the crate's floor at a lean
## touches it and cuts nothing.
##
##     probe.setup(room, record_player)      # a child of the game, after both are set up
##     probe.phase = "pulling out"           # clips are filed under the phase the test names
##     probe.report()                        # [{phase, what, with, depth_mm, frames, at}], the deepest first

const RIM_STEPS: int = 96
const TOLERANCE: float = 0.0005
## The spindle goes through the record's hole.
const HOLE: float = 0.006
## The part of the room a record can come near, in the turntable's frame (x along the wall, y up from the
## chest's top, z into the room).
const REACH: AABB = AABB(Vector3(-0.90, -0.03, -0.32), Vector3(1.45, 0.95, 0.80))
## A body with more triangles than this gets a grid over them.
const GRID_FROM: int = 400
const CELL: float = 0.08

## The test names what the player is doing; clips are filed under it.
var phase: String = ""
var frames_checked: int = 0
var triangle_count: int = 0

var _radius: float = 0.1515
var _frame_inverse: Transform3D = Transform3D.IDENTITY
var _bodies: Array[Body] = []
var _discs: Array[Body] = []
var _sheets: Array[Body] = []
var _clips: Dictionary[String, Dictionary] = {}
var _stamp: int = 0
var _hit_at: Vector3 = Vector3.ZERO
var _edge_at: Vector3 = Vector3.ZERO


## A mesh nothing must cut: its triangles in the node's own space.
class Body:
	extends RefCounted
	var name: String = ""
	var node: Node3D = null
	var faces: PackedVector3Array = PackedVector3Array()      # three corners per triangle
	var lows: PackedVector3Array = PackedVector3Array()
	var highs: PackedVector3Array = PackedVector3Array()
	var box: AABB = AABB()
	var cells: Dictionary[int, PackedInt32Array] = {}
	var dims: Vector3i = Vector3i.ZERO
	var seen: PackedInt32Array = PackedInt32Array()
	var last: Transform3D = Transform3D.IDENTITY
	var shown: bool = false
	var moved: bool = false
	# A record's: where its middle was and where its axis pointed when it was last looked at.
	var centre: Vector3 = Vector3.INF
	var normal: Vector3 = Vector3.ZERO

	func add(a: Vector3, b: Vector3, c: Vector3) -> void:
		var low: Vector3 = a.min(b).min(c)
		var high: Vector3 = a.max(b).max(c)
		box = AABB(low, high - low) if lows.is_empty() else box.merge(AABB(low, high - low))
		faces.append(a)
		faces.append(b)
		faces.append(c)
		lows.append(low)
		highs.append(high)

	func build_grid() -> void:
		seen.resize(lows.size())
		seen.fill(-1)
		if lows.size() < RecordClipProbe.GRID_FROM:
			return
		dims = Vector3i((box.size / RecordClipProbe.CELL).ceil()).maxi(1)
		for index: int in range(lows.size()):
			var from: Vector3i = cell_of(lows[index])
			var to: Vector3i = cell_of(highs[index])
			for z: int in range(from.z, to.z + 1):
				for y: int in range(from.y, to.y + 1):
					for x: int in range(from.x, to.x + 1):
						var key: int = x + dims.x * (y + dims.y * z)
						if not cells.has(key):
							cells[key] = PackedInt32Array()
						cells[key].append(index)

	func cell_of(point: Vector3) -> Vector3i:
		return Vector3i(((point - box.position) / RecordClipProbe.CELL).floor()).clamp(Vector3i.ZERO, dims - Vector3i.ONE)


func _init() -> void:
	# After the record player has moved the records in this frame.
	process_priority = 100


func setup(room: ClubhouseRoom, player: RecordPlayer) -> void:
	var frame: Transform3D = ClubhouseRoom.transform_from(room.data["anchors"]["turntable"])
	_frame_inverse = frame.affine_inverse()
	var reach: AABB = frame * REACH
	var model: Node = room.get_node_or_null("Model")
	var seen_nodes: Dictionary[int, bool] = {}
	for node: Node in room.find_children("*", "MeshInstance3D", true, false) + player.find_children("*", "MeshInstance3D", true, false):
		var visual: MeshInstance3D = node as MeshInstance3D
		# An outline's own mesh (`ThingOutline`) is no body: it copies its parent and goes away with the outline.
		if visual.mesh == null or seen_nodes.has(visual.get_instance_id()) or visual.has_meta(ThingOutline.META):
			continue
		seen_nodes[visual.get_instance_id()] = true
		var own: bool = visual.get_parent() == player
		var is_disc: bool = own and visual.mesh is CylinderMesh and String(visual.name).begins_with("Record")
		var is_sheet: bool = own and String(visual.name).begins_with("Sleeve")
		var fixed: bool = model != null and model.is_ancestor_of(visual)
		var xf: Transform3D = visual.global_transform
		# A moving part counts when it is anywhere near (a drawer slides, the lid swings); a record and a sleeve always.
		if not is_disc and not is_sheet and not (xf * visual.mesh.get_aabb()).grow(0.0 if fixed else 0.4).intersects(reach):
			continue
		var faces: PackedVector3Array = visual.mesh.get_faces()
		var body: Body = Body.new()
		body.name = String(visual.name)
		body.node = visual
		for index: int in range(0, faces.size(), 3):
			var a: Vector3 = faces[index]
			var b: Vector3 = faces[index + 1]
			var c: Vector3 = faces[index + 2]
			if fixed:
				# Of the room itself only what a record can come near.
				var wa: Vector3 = xf * a
				var wb: Vector3 = xf * b
				var wc: Vector3 = xf * c
				var low: Vector3 = wa.min(wb).min(wc)
				if not reach.intersects(AABB(low, wa.max(wb).max(wc) - low).grow(0.001)):
					continue
			body.add(a, b, c)
		if body.lows.is_empty():
			continue
		body.build_grid()
		body.last = Transform3D(Basis.IDENTITY, Vector3.INF)
		triangle_count += body.lows.size()
		_bodies.append(body)
		if is_disc:
			_radius = (visual.mesh as CylinderMesh).top_radius
			_discs.append(body)
		elif is_sheet:
			_sheets.append(body)


## How many records and sleeves are watched.
func subjects() -> Vector2i:
	return Vector2i(_discs.size(), _sheets.size())


func _process(_delta: float) -> void:
	for body: Body in _bodies:
		body.shown = body.node.is_visible_in_tree()
		if not body.shown:
			body.moved = false
			body.last = Transform3D(Basis.IDENTITY, Vector3.INF)
			body.centre = Vector3.INF
			continue
		var xf: Transform3D = body.node.global_transform
		body.moved = not xf.is_equal_approx(body.last)
		body.last = xf
	var checked: bool = false
	for disc: Body in _discs:
		if not disc.shown:
			continue
		var place: Transform3D = disc.last
		var centre: Vector3 = place.origin
		var normal: Vector3 = place.basis.y.normalized()
		# A record turning about its own axis (on the platter) has not moved.
		var disc_moved: bool = not centre.is_equal_approx(disc.centre) or absf(normal.dot(disc.normal)) < 0.9999999
		disc.centre = centre
		disc.normal = normal
		var side: Vector3 = place.basis.x.normalized()
		var front: Vector3 = normal.cross(side)
		var rim: PackedVector3Array = PackedVector3Array()
		for body: Body in _bodies:
			if body == disc or not body.shown or not (disc_moved or body.moved):
				continue
			checked = true
			if rim.is_empty():
				rim.resize(RIM_STEPS)
				for step: int in range(RIM_STEPS):
					var angle: float = TAU * float(step) / float(RIM_STEPS)
					rim[step] = centre + (side * cos(angle) + front * sin(angle)) * _radius
			var depth: float = _disc_depth(body, body.last.affine_inverse(), centre, normal, rim)
			if depth > TOLERANCE:
				_file(disc, body, depth)
	for sheet: Body in _sheets:
		if not sheet.shown:
			continue
		for body: Body in _bodies:
			if body == sheet or not body.shown or not (sheet.moved or body.moved):
				continue
			checked = true
			var depth: float = _sheet_depth(sheet, body, body.last.affine_inverse() * sheet.last)
			if depth > TOLERANCE:
				_file(sheet, body, depth)
	if checked:
		frames_checked += 1


## Files a clip of `what` into `body` under the phase; `_hit_at` is where, in the body's space.
func _file(what: Body, body: Body, depth: float) -> void:
	var key: String = "%s|%s|%s" % [phase, what.name, body.name]
	if not _clips.has(key):
		_clips[key] = {"phase": phase, "what": what.name, "with": body.name, "depth": 0.0, "frames": 0, "at": Vector3.ZERO}
	var clip: Dictionary = _clips[key]
	clip["frames"] = int(clip["frames"]) + 1
	if depth > float(clip["depth"]):
		clip["depth"] = depth
		clip["at"] = _frame_inverse * (body.last * _hit_at)


## Every clip so far, the deepest first: {phase, what, with, depth_mm, frames, at (turntable frame)}.
func report() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for clip: Dictionary in _clips.values():
		var at: Vector3 = clip["at"]
		out.append({"phase": clip["phase"], "what": clip["what"], "with": clip["with"], "depth_mm": snappedf(float(clip["depth"]) * 1000.0, 0.1),
				"frames": clip["frames"], "at": [snappedf(at.x, 0.001), snappedf(at.y, 0.001), snappedf(at.z, 0.001)]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["depth_mm"]) > float(b["depth_mm"]))
	return out


## The body's triangles that may meet the box `low`..`high` (the body's space).
func _near(body: Body, low: Vector3, high: Vector3) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	if body.cells.is_empty():
		for index: int in range(body.lows.size()):
			out.append(index)
		return out
	_stamp += 1
	var from: Vector3i = body.cell_of(low)
	var to: Vector3i = body.cell_of(high)
	for z: int in range(from.z, to.z + 1):
		for y: int in range(from.y, to.y + 1):
			for x: int in range(from.x, to.x + 1):
				var key: int = x + body.dims.x * (y + body.dims.y * z)
				if not body.cells.has(key):
					continue
				for index: int in body.cells[key]:
					if body.seen[index] != _stamp:
						body.seen[index] = _stamp
						out.append(index)
	return out


## How deep the disc cuts into the body (0 = not at all); `_hit_at` is where, in the body's space.
func _disc_depth(body: Body, inverse: Transform3D, world_centre: Vector3, world_normal: Vector3, world_rim: PackedVector3Array) -> float:
	var centre: Vector3 = inverse * world_centre
	var normal: Vector3 = (inverse.basis * world_normal).normalized()
	var radius: float = _radius * inverse.basis.x.length()
	var reach: Vector3 = Vector3(sqrt(maxf(1.0 - normal.x * normal.x, 0.0)), sqrt(maxf(1.0 - normal.y * normal.y, 0.0)),
			sqrt(maxf(1.0 - normal.z * normal.z, 0.0))) * radius + Vector3.ONE * 0.0005
	var low: Vector3 = centre - reach
	var high: Vector3 = centre + reach
	if not body.box.intersects(AABB(low, high - low)):
		return 0.0
	var rim: PackedVector3Array = inverse * world_rim
	var worst: float = 0.0
	for index: int in _near(body, low, high):
		worst = _triangle_depth(body, index, low, high, centre, normal, radius, rim, worst)
	return worst


## The deeper of `worst` and how deep the disc cuts triangle `index` of the body.
func _triangle_depth(body: Body, index: int, low: Vector3, high: Vector3, centre: Vector3, normal: Vector3, radius: float,
		rim: PackedVector3Array, worst: float) -> float:
	var tri_low: Vector3 = body.lows[index]
	var tri_high: Vector3 = body.highs[index]
	if tri_low.x > high.x or tri_high.x < low.x or tri_low.y > high.y or tri_high.y < low.y or tri_low.z > high.z or tri_high.z < low.z:
		return worst
	var a: Vector3 = body.faces[index * 3]
	var b: Vector3 = body.faces[index * 3 + 1]
	var c: Vector3 = body.faces[index * 3 + 2]
	# 1. An edge of the triangle through the disc.
	var da: float = (a - centre).dot(normal)
	var db: float = (b - centre).dot(normal)
	var dc: float = (c - centre).dot(normal)
	for edge: Array in [[a, b, da, db], [b, c, db, dc], [c, a, dc, da]]:
		var d0: float = edge[2]
		var d1: float = edge[3]
		if d0 * d1 >= 0.0:
			continue
		var from: Vector3 = edge[0]
		var to: Vector3 = edge[1]
		var through: Vector3 = from.lerp(to, d0 / (d0 - d1))
		var off_centre: float = through.distance_to(centre)
		if off_centre > HOLE and radius - off_centre > worst:
			worst = radius - off_centre
			_hit_at = through
	# 2. The disc's rim through the triangle.
	var face_normal: Vector3 = (b - a).cross(c - a)
	var area2: float = face_normal.length()
	if area2 < 1e-12:
		return worst
	face_normal /= area2
	var centre_side: float = (centre - a).dot(face_normal)
	if absf(centre_side) >= radius:
		return worst
	var v0: Vector3 = b - a
	var v1: Vector3 = c - a
	var d00: float = v0.dot(v0)
	var d01: float = v0.dot(v1)
	var d11: float = v1.dot(v1)
	var denom: float = d00 * d11 - d01 * d01
	if absf(denom) < 1e-18:
		return worst
	var before: float = (rim[rim.size() - 1] - a).dot(face_normal)
	for step: int in range(rim.size()):
		var here: float = (rim[step] - a).dot(face_normal)
		if before * here < 0.0:
			var last: Vector3 = rim[step - 1] if step > 0 else rim[rim.size() - 1]
			var point: Vector3 = last.lerp(rim[step], before / (before - here))
			var v2: Vector3 = point - a
			var d20: float = v2.dot(v0)
			var d21: float = v2.dot(v1)
			var v: float = (d11 * d20 - d01 * d21) / denom
			var w: float = (d00 * d21 - d01 * d20) / denom
			if v >= 0.0 and w >= 0.0 and v + w <= 1.0:
				# How far the rim got behind the triangle: the end of this piece of rim on the far side from the
				# disc's middle.
				var behind: float = absf(here) if here * centre_side < 0.0 else absf(before)
				if absf(centre_side) < 1e-6:
					behind = maxf(absf(here), absf(before))
				if behind > worst:
					worst = behind
					_hit_at = point
		before = here
	return worst


## How deep the sheet (a sleeve's mesh) cuts into the body; `to_body` takes the sheet's space to the body's.
func _sheet_depth(sheet: Body, body: Body, to_body: Transform3D) -> float:
	var corners: PackedVector3Array = to_body * sheet.faces
	var low: Vector3 = corners[0]
	var high: Vector3 = corners[0]
	for corner: Vector3 in corners:
		low = low.min(corner)
		high = high.max(corner)
	if not body.box.intersects(AABB(low, high - low)):
		return 0.0
	var worst: float = 0.0
	for index: int in _near(body, low, high):
		var tri_low: Vector3 = body.lows[index]
		var tri_high: Vector3 = body.highs[index]
		if tri_low.x > high.x or tri_high.x < low.x or tri_low.y > high.y or tri_high.y < low.y or tri_low.z > high.z or tri_high.z < low.z:
			continue
		var a: Vector3 = body.faces[index * 3]
		var b: Vector3 = body.faces[index * 3 + 1]
		var c: Vector3 = body.faces[index * 3 + 2]
		for corner: int in range(0, corners.size(), 3):
			var p: Vector3 = corners[corner]
			var q: Vector3 = corners[corner + 1]
			var r: Vector3 = corners[corner + 2]
			var own_low: Vector3 = p.min(q).min(r)
			var own_high: Vector3 = p.max(q).max(r)
			if tri_low.x > own_high.x or tri_high.x < own_low.x or tri_low.y > own_high.y or tri_high.y < own_low.y \
					or tri_low.z > own_high.z or tri_high.z < own_low.z:
				continue
			# How far the sheet's triangle sticks through the plane of the body's triangle, on its smaller side:
			# a sleeve standing on a floor at a lean sticks through by a fraction of a millimetre.
			var face_normal: Vector3 = (b - a).cross(c - a)
			var area2: float = face_normal.length()
			if area2 < 1e-12:
				continue
			face_normal /= area2
			var dp: float = (p - a).dot(face_normal)
			var dq: float = (q - a).dot(face_normal)
			var dr: float = (r - a).dot(face_normal)
			var through: float = minf(maxf(maxf(dp, dq), maxf(dr, 0.0)), -minf(minf(dp, dq), minf(dr, 0.0)))
			if through <= worst:
				continue
			# ... where an edge of one goes through the other, and how far inside its outline.
			var inside: float = maxf(maxf(_edge_inside(p, q, a, b, c), _edge_inside(q, r, a, b, c)), _edge_inside(r, p, a, b, c))
			inside = maxf(inside, maxf(maxf(_edge_inside(a, b, p, q, r), _edge_inside(b, c, p, q, r)), _edge_inside(c, a, p, q, r)))
			if minf(through, inside) > worst:
				worst = minf(through, inside)
				_hit_at = _edge_at
	return worst


## How far inside the outline of the triangle a, b, c the edge `from`..`to` goes through it (0 = it does not);
## `_edge_at` is where.
func _edge_inside(from: Vector3, to: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var normal: Vector3 = (b - a).cross(c - a)
	var area2: float = normal.length()
	if area2 < 1e-12:
		return 0.0
	normal /= area2
	var d0: float = (from - a).dot(normal)
	var d1: float = (to - a).dot(normal)
	if d0 * d1 >= 0.0:
		return 0.0
	var point: Vector3 = from.lerp(to, d0 / (d0 - d1))
	var inside: float = (point - a).dot(normal.cross(b - a).normalized())
	if inside <= 0.0:
		return 0.0
	inside = minf(inside, (point - b).dot(normal.cross(c - b).normalized()))
	if inside <= 0.0:
		return 0.0
	inside = minf(inside, (point - c).dot(normal.cross(a - c).normalized()))
	if inside <= 0.0:
		return 0.0
	_edge_at = point
	return inside
