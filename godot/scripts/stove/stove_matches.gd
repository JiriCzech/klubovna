class_name StoveMatches
extends RefCounted
## The matchbox and the match as the game shows them: a printed box (our own label in the manner of old Czech
## safety matches, `tools/matchbox_art.py`) and a match that can burn down (`shaders/stove_match.gdshader`).
##
## The room build gives both as plain blocks (`RoomDevices` parts "matchbox" and "match"); `dress` swaps their
## meshes for these, so every scene with the room shows them. Sizes and frames stay the room build's: the box
## lies with its label up (+y), its striking sides at +z and -z, its drawer's ends at +x and -x; the match
## lies along +x with its bare end at the origin and its head at `MATCH_HEAD`.

const PRINT: Texture2D = preload("res://assets/stove/matchbox.png")
const MATCH_SHADER: Shader = preload("res://shaders/stove_match.gdshader")
## Half sizes of the box (m).
const BOX_HALF: Vector3 = Vector3(0.0265, 0.0075, 0.0183)
## The prints on the picture, in pixels (x, y, width, height); the same rectangles as in `tools/matchbox_art.py`.
const PRINT_SIZE: Vector2 = Vector2(1024.0, 512.0)
const PRINT_TOP: Rect2 = Rect2(0.0, 0.0, 530.0, 360.0)
const PRINT_SIDE: Rect2 = Rect2(0.0, 362.0, 530.0, 150.0)
const PRINT_END: Rect2 = Rect2(532.0, 362.0, 360.0, 150.0)
const PRINT_BOTTOM: Rect2 = Rect2(532.0, 0.0, 492.0, 334.0)
## The match: the stick's length and thickness, where the head's middle is, the head's size, the far end of all.
const STICK_LENGTH: float = 0.044
const STICK_THICK: float = 0.0022
const MATCH_HEAD: float = 0.045
const HEAD_RADIUS: float = 0.0019
const HEAD_LONG: float = 0.0030
const MATCH_TIP: float = MATCH_HEAD + HEAD_LONG
const STICK_STEPS: int = 18
const WOOD: Color = Color(0.86, 0.74, 0.52)
const HEAD: Color = Color(0.36, 0.10, 0.07)


## Gives the room's matchbox and match their game look. Returns the match's material (its `burnt` and `glow`
## are the burning match's), or null when the room has no match.
static func dress(devices: RoomDevices) -> ShaderMaterial:
	if devices.has_part(StoveView.MATCHBOX):
		_swap(devices.part(StoveView.MATCHBOX), box_mesh())
	if not devices.has_part(StoveView.MATCH):
		return null
	var part: MeshInstance3D = devices.part(StoveView.MATCH)
	var existing: ShaderMaterial = part.mesh.surface_get_material(0) as ShaderMaterial
	if existing != null and existing.shader == MATCH_SHADER:
		return existing
	var mesh: ArrayMesh = match_mesh()
	_swap(part, mesh)
	return mesh.surface_get_material(0) as ShaderMaterial


static func _swap(part: MeshInstance3D, mesh: Mesh) -> void:
	part.mesh = mesh
	for surface: int in range(mesh.get_surface_count()):
		part.set_surface_override_material(surface, null)


## The printed box, its middle at the origin.
static func box_mesh() -> ArrayMesh:
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h: Vector3 = BOX_HALF
	# Each side: its top left corner as seen from outside, the way to the right, the way down, its print.
	_side(tool, Vector3(-h.x, h.y, -h.z), Vector3(2.0 * h.x, 0.0, 0.0), Vector3(0.0, 0.0, 2.0 * h.z), PRINT_TOP)
	_side(tool, Vector3(-h.x, -h.y, h.z), Vector3(2.0 * h.x, 0.0, 0.0), Vector3(0.0, 0.0, -2.0 * h.z), PRINT_BOTTOM)
	_side(tool, Vector3(-h.x, h.y, h.z), Vector3(2.0 * h.x, 0.0, 0.0), Vector3(0.0, -2.0 * h.y, 0.0), PRINT_SIDE)
	_side(tool, Vector3(h.x, h.y, -h.z), Vector3(-2.0 * h.x, 0.0, 0.0), Vector3(0.0, -2.0 * h.y, 0.0), PRINT_SIDE)
	_side(tool, Vector3(h.x, h.y, h.z), Vector3(0.0, 0.0, -2.0 * h.z), Vector3(0.0, -2.0 * h.y, 0.0), PRINT_END)
	_side(tool, Vector3(-h.x, h.y, -h.z), Vector3(0.0, 0.0, 2.0 * h.z), Vector3(0.0, -2.0 * h.y, 0.0), PRINT_END)
	var paper: StandardMaterial3D = StandardMaterial3D.new()
	paper.resource_name = "M_MatchboxPrint"
	paper.albedo_texture = PRINT
	paper.roughness = 0.82
	paper.metallic_specular = 0.25
	paper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	tool.set_material(paper)
	return tool.commit()


static func _side(tool: SurfaceTool, corner: Vector3, right: Vector3, down: Vector3, print_rect: Rect2) -> void:
	var normal: Vector3 = down.cross(right).normalized()
	var from: Vector2 = print_rect.position / PRINT_SIZE
	var to: Vector2 = print_rect.end / PRINT_SIZE
	var points: Array[Vector3] = [corner, corner + right, corner + right + down, corner + down]
	var uvs: Array[Vector2] = [from, Vector2(to.x, from.y), to, Vector2(from.x, to.y)]
	for index: int in [0, 1, 2, 0, 2, 3]:
		tool.set_normal(normal)
		tool.set_uv(uvs[index])
		tool.add_vertex(points[index])


## The match along +x: a square stick in `STICK_STEPS` rings (so it can bend as it burns) and a drop of a head.
static func match_mesh() -> ArrayMesh:
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half: float = STICK_THICK * 0.5
	var corners: Array[Vector2] = [Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)]
	tool.set_color(WOOD)
	for step: int in range(STICK_STEPS):
		var x0: float = STICK_LENGTH * float(step) / float(STICK_STEPS)
		var x1: float = STICK_LENGTH * float(step + 1) / float(STICK_STEPS)
		for face: int in range(4):
			var a: Vector2 = corners[face]
			var b: Vector2 = corners[(face + 1) % 4]
			var outward: Vector2 = (a + b).normalized()
			_quad(tool, Vector3(x0, a.x, a.y), Vector3(x1, a.x, a.y), Vector3(x1, b.x, b.y), Vector3(x0, b.x, b.y),
					Vector3(0.0, outward.x, outward.y))
	_quad(tool, Vector3(0.0, corners[0].x, corners[0].y), Vector3(0.0, corners[1].x, corners[1].y),
			Vector3(0.0, corners[2].x, corners[2].y), Vector3(0.0, corners[3].x, corners[3].y), Vector3.LEFT)
	# The head: rings round the x axis, pinched at both ends.
	tool.set_color(HEAD)
	var rings: int = 7
	var sides: int = 8
	for ring: int in range(rings):
		var a0: float = PI * float(ring) / float(rings)
		var a1: float = PI * float(ring + 1) / float(rings)
		for side: int in range(sides):
			var t0: float = TAU * float(side) / float(sides)
			var t1: float = TAU * float(side + 1) / float(sides)
			_quad(tool, _head_point(a0, t0), _head_point(a1, t0), _head_point(a1, t1), _head_point(a0, t1),
					Vector3(-cos((a0 + a1) * 0.5), sin((a0 + a1) * 0.5) * cos((t0 + t1) * 0.5), sin((a0 + a1) * 0.5) * sin((t0 + t1) * 0.5)))
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.resource_name = "M_Match"
	mat.shader = MATCH_SHADER
	mat.set_shader_parameter(&"tip", MATCH_TIP)
	tool.set_material(mat)
	return tool.commit()


## A point of the head: `along` 0 = its end towards the stick, PI = its far end; `round_x` the turn round the x axis.
static func _head_point(along: float, round_x: float) -> Vector3:
	var radius: float = HEAD_RADIUS * sin(along)
	return Vector3(MATCH_HEAD - HEAD_LONG * cos(along), radius * cos(round_x), radius * sin(round_x))


## Two triangles a-b-c-d seen from the side `normal` points to, whichever way the corners run.
static func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	var order: Array[Vector3] = [a, b, c, a, c, d]
	if (b - a).cross(c - a).dot(normal) > 0.0:          # counter-clockwise from outside: turn it (Godot's front is clockwise)
		order = [a, c, b, a, d, c]
	for point: Vector3 in order:
		tool.set_normal(normal)
		tool.add_vertex(point)
