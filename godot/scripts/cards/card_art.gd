class_name CardArt
extends RefCounted
## The look of the cards on the table: the card meshes, the pile of cards, and the materials that
## show an edition's atlas.
##
## Atlas cells (8 x 7): 0..53 = card faces (card id), BACK = the back, BLANK = a face nobody may see yet.
## The pictures come from the edition in play (`CardEdition`); nothing is drawn at run time.
##
## A card is a real little object: round corners, an edge of paper, a slight bow, foil that shines.
## Its materials sit on the mesh, so a `MeshInstance3D` only needs `mesh = CardArt.card_mesh(face)`.

const COLUMNS: int = 8
const ROWS: int = 7
const BACK: int = 54
const BLANK: int = 55
## Card size in metres (width, height) and half its thickness. One and a half times a real playing
## card, so the faces read from the seat; the deck still fits the box (0.15 x 0.21 m).
const CARD_SIZE: Vector2 = Vector2(0.0945, 0.132)
const HALF_THICKNESS: float = 0.0003
const CORNER: float = 0.0052            # corner radius
const BOW: float = 0.0004               # how far the middle of a card stands above its long edges
const CORNER_STEPS: int = 5
const INNER_COLUMNS: int = 6
## The paper core that shows on the edge of a card and on the side of a pile.
const EDGE_COLOR: Color = Color(0.80, 0.78, 0.72)
const EDGE_SHADE: Color = Color(0.36, 0.34, 0.33)

const FACE_SHADER: Shader = preload("res://shaders/card_face.gdshader")
const PILE_SHADER: Shader = preload("res://shaders/card_pile.gdshader")

static var _meshes: Dictionary[int, ArrayMesh] = {}
static var _pile_mesh: ArrayMesh = null
static var _face_material: ShaderMaterial = null
static var _edge_material: StandardMaterial3D = null
static var _pile_material: ShaderMaterial = null


## Chooses the edition whose cards are shown. Call before the first `card_mesh()`.
static func use(edition: CardEdition) -> void:
	_meshes.clear()
	_pile_mesh = null
	_face_material = ShaderMaterial.new()
	_face_material.shader = FACE_SHADER
	_face_material.set_shader_parameter(&"atlas", edition.atlas)
	_face_material.set_shader_parameter(&"foil", edition.foil)
	_face_material.set_shader_parameter(&"linen", edition.linen)
	_edge_material = StandardMaterial3D.new()
	_edge_material.albedo_color = EDGE_COLOR
	_edge_material.roughness = 0.85
	_edge_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pile_material = ShaderMaterial.new()
	_pile_material.shader = PILE_SHADER
	_pile_material.set_shader_parameter(&"paper", EDGE_COLOR)
	_pile_material.set_shader_parameter(&"shade", EDGE_SHADE)


## The material of the printed sides, for tuning and tests.
static func face_material() -> ShaderMaterial:
	return _face_material


## UV rectangle of an atlas cell.
static func cell_rect(index: int) -> Rect2:
	@warning_ignore("integer_division")
	var cell: Vector2 = Vector2(index % COLUMNS, index / COLUMNS)
	return Rect2(cell / Vector2(COLUMNS, ROWS), Vector2.ONE / Vector2(COLUMNS, ROWS))


## A card lying flat: face towards +Y, top edge towards -Z, back towards -Y.
## Surface 0 = the two printed sides, surface 1 = the edge.
static func card_mesh(face: int) -> ArrayMesh:
	if _meshes.has(face):
		return _meshes[face]
	var w: float = CARD_SIZE.x * 0.5
	var h: float = CARD_SIZE.y * 0.5
	var t: float = HALF_THICKNESS
	var front: Rect2 = cell_rect(face)
	var back: Rect2 = cell_rect(BACK)
	var columns: Array[Vector2] = _columns()
	var count: int = columns.size()

	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var tangents: PackedFloat32Array = PackedFloat32Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var uvs2: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()
	for side: int in range(2):                      # 0 = face (up), 1 = back (down)
		var up: float = 1.0 if side == 0 else -1.0
		var cell: Rect2 = front if side == 0 else back
		for column: Vector2 in columns:
			var x: float = column.x
			var normal: Vector3 = Vector3(2.0 * BOW * x / (w * w), 1.0, 0.0).normalized() * up
			for far: int in range(2):
				var z: float = -column.y if far == 0 else column.y
				var u: float = (x + w) / (2.0 * w)
				var v: float = (z + h) / (2.0 * h)
				vertices.append(Vector3(x, _bow(x) + t * up, z))
				normals.append(normal)
				tangents.append_array([up, 0.0, 0.0, 1.0])
				uvs.append(cell.position + Vector2(u if side == 0 else 1.0 - u, v) * cell.size)
				uvs2.append(Vector2(u, v))
		var base: int = side * count * 2
		for index: int in range(count - 1):
			var a: int = base + index * 2           # far edge, this column
			var b: int = a + 2                      # far edge, next column
			var c: int = a + 3                      # near edge, next column
			var d: int = a + 1                      # near edge, this column
			indices.append_array([a, b, c, a, c, d] if side == 0 else [a, c, b, a, d, c])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uvs2
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _face_material)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _rim_arrays(columns, -t, t, true))
	mesh.surface_set_material(1, _edge_material)
	_meshes[face] = mesh
	return mesh


## The side of a pile of cards, one unit high (y from -0.5 to 0.5): scale it to the pile's height.
## Set the instance shader parameter `cards` to the number of cards in it.
static func pile_mesh() -> ArrayMesh:
	if _pile_mesh == null:
		_pile_mesh = ArrayMesh.new()
		_pile_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _rim_arrays(_columns(), -0.5, 0.5, false))
		_pile_mesh.surface_set_material(0, _pile_material)
	return _pile_mesh


## The outline of a card as columns from left to right: (x, half the card's depth at that x).
static func _columns() -> Array[Vector2]:
	var w: float = CARD_SIZE.x * 0.5
	var h: float = CARD_SIZE.y * 0.5
	var out: Array[Vector2] = []
	for step: int in range(CORNER_STEPS + 1):
		var angle: float = float(step) / float(CORNER_STEPS) * PI * 0.5
		out.append(Vector2(-w + CORNER * (1.0 - cos(angle)), h - CORNER + CORNER * sin(angle)))
	for step: int in range(1, INNER_COLUMNS):
		out.append(Vector2(lerpf(-w + CORNER, w - CORNER, float(step) / float(INNER_COLUMNS)), h))
	for step: int in range(CORNER_STEPS, -1, -1):
		var angle: float = float(step) / float(CORNER_STEPS) * PI * 0.5
		out.append(Vector2(w - CORNER * (1.0 - cos(angle)), h - CORNER + CORNER * sin(angle)))
	return out


static func _bow(x: float) -> float:
	var w: float = CARD_SIZE.x * 0.5
	return BOW * (1.0 - (x / w) * (x / w))


## A band around the card's outline from height `low` to `high`; with `bowed` it follows the card's bow.
static func _rim_arrays(columns: Array[Vector2], low: float, high: float, bowed: bool) -> Array:
	var w: float = CARD_SIZE.x * 0.5
	var h: float = CARD_SIZE.y * 0.5
	var outline: PackedVector2Array = PackedVector2Array()
	for column: Vector2 in columns:
		outline.append(Vector2(column.x, -column.y))
	for index: int in range(columns.size() - 1, -1, -1):
		outline.append(Vector2(columns[index].x, columns[index].y))
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	for point: Vector2 in outline:
		var inner: Vector2 = Vector2(clampf(point.x, -(w - CORNER), w - CORNER), clampf(point.y, -(h - CORNER), h - CORNER))
		var out: Vector2 = (point - inner).normalized()
		var lift: float = _bow(point.x) if bowed else 0.0
		vertices.append(Vector3(point.x, lift + high, point.y))
		vertices.append(Vector3(point.x, lift + low, point.y))
		normals.append(Vector3(out.x, 0.0, out.y))
		normals.append(Vector3(out.x, 0.0, out.y))
	var count: int = outline.size()
	for index: int in range(count):
		var a: int = index * 2
		var b: int = ((index + 1) % count) * 2
		indices.append_array([b, a, a + 1, b, a + 1, b + 1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
