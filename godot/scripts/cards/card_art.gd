class_name CardArt
extends RefCounted
## The look of the cards on the table: the card meshes and the material that shows an edition's atlas.
##
## Atlas cells (8 x 7): 0..53 = card faces (card id), BACK = the back, BLANK = a face nobody may see yet.
## The pictures come from the edition in play (`CardEdition`); nothing is drawn at run time.

const COLUMNS: int = 8
const ROWS: int = 7
const BACK: int = 54
const BLANK: int = 55
## Card size in metres (width, height) and half its thickness.
const CARD_SIZE: Vector2 = Vector2(0.063, 0.088)
const HALF_THICKNESS: float = 0.0003

static var _meshes: Dictionary[int, ArrayMesh] = {}


## UV rectangle of an atlas cell.
static func cell_rect(index: int) -> Rect2:
	@warning_ignore("integer_division")
	var cell: Vector2 = Vector2(index % COLUMNS, index / COLUMNS)
	return Rect2(cell / Vector2(COLUMNS, ROWS), Vector2.ONE / Vector2(COLUMNS, ROWS))


## A card lying flat: face towards +Y, top edge towards -Z, back towards -Y.
static func card_mesh(face: int) -> ArrayMesh:
	if _meshes.has(face):
		return _meshes[face]
	var w: float = CARD_SIZE.x * 0.5
	var h: float = CARD_SIZE.y * 0.5
	var t: float = HALF_THICKNESS
	var front: Rect2 = cell_rect(face)
	var back: Rect2 = cell_rect(BACK)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-w, t, -h), Vector3(w, t, -h), Vector3(w, t, h), Vector3(-w, t, h),
		Vector3(w, -t, -h), Vector3(-w, -t, -h), Vector3(-w, -t, h), Vector3(w, -t, h)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([
		Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		front.position, Vector2(front.end.x, front.position.y), front.end, Vector2(front.position.x, front.end.y),
		back.position, Vector2(back.end.x, back.position.y), back.end, Vector2(back.position.x, back.end.y)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_meshes[face] = mesh
	return mesh


static func card_material(edition: CardEdition) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_texture = edition.atlas
	material.roughness = 0.62
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return material
