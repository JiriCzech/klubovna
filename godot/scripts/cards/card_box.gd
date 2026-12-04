class_name CardBox
extends Node3D
## The box of a card edition: a lid with the printed cover over a plain cardboard base.
##
## Presentation only: no input, no state of the game. `base` never moves; the table moves `lid`.
## The node's origin is the middle of the closed box, the same as the prop body's. The cover lies
## on the local +Z face, the top edge of the print towards local +Y.

const WALL: float = 0.003
const CARDBOARD: Color = Color(0.62, 0.55, 0.46)
## Gap between the base and the lid, so their faces never meet.
const GAP: float = 0.0005
## The print is a little smaller than the lid and floats just above it.
const PRINT_INSET: float = 0.004
const PRINT_LIFT: float = 0.0003
## The lamp over the table is strong: at full albedo the rainbow of the cover washed out to pastel.
const PRINT_TINT: Color = Color(0.8, 0.8, 0.8)

var base: Node3D = null
var lid: Node3D = null

var _size: Vector3 = Vector3.ZERO


## `size` is the size of the box (x width, y height of the print, z depth), read from the body's shape.
static func create(edition: CardEdition, size: Vector3) -> CardBox:
	var box: CardBox = CardBox.new()
	box.name = "BoxLook"
	box._size = size
	box.base = Node3D.new()
	box.base.name = "Base"
	box.add_child(box.base)
	box.lid = Node3D.new()
	box.lid.name = "Lid"
	box.add_child(box.lid)
	box._build_lid(edition)
	box._build_base()
	return box


## Pose of the lid on the closed box, in the box's own space.
func lid_closed() -> Transform3D:
	return Transform3D.IDENTITY


## Global position of the middle of the inside of the base floor.
func floor_point() -> Vector3:
	return base.to_global(Vector3(0.0, 0.0, -_size.z * 0.5 + WALL))


func depth() -> float:
	return _size.z


## Half the width and half the height of the cover.
func cover_half() -> Vector2:
	return Vector2(_size.x * 0.5, _size.y * 0.5)


func _build_lid(edition: CardEdition) -> void:
	var w: float = _size.x
	var h: float = _size.y
	var d: float = _size.z
	var shell: StandardMaterial3D = _material(edition.card_color, 0.7)
	_piece(lid, Vector3(w, h, WALL), Vector3(0.0, 0.0, d * 0.5 - WALL * 0.5), shell)
	for side: float in [-1.0, 1.0]:
		_piece(lid, Vector3(WALL, h, d - WALL), Vector3(side * (w * 0.5 - WALL * 0.5), 0.0, -WALL * 0.5), shell)
		_piece(lid, Vector3(w - 2.0 * WALL, WALL, d - WALL), Vector3(0.0, side * (h * 0.5 - WALL * 0.5), -WALL * 0.5), shell)
	if edition.box_cover == null:
		push_warning("CardBox: edition '%s' has no box cover; the lid stays plain." % edition.id)
		return
	var cover: QuadMesh = QuadMesh.new()
	cover.size = Vector2(w - PRINT_INSET, h - PRINT_INSET)
	var printed: StandardMaterial3D = _material(PRINT_TINT, 0.75)
	printed.albedo_texture = edition.box_cover
	var quad: MeshInstance3D = MeshInstance3D.new()
	quad.name = "Cover"
	quad.mesh = cover
	quad.material_override = printed
	quad.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lid.add_child(quad)
	quad.position = Vector3(0.0, 0.0, d * 0.5 + PRINT_LIFT)


func _build_base() -> void:
	var d: float = _size.z
	var wb: float = _size.x - 2.0 * (WALL + GAP)
	var hb: float = _size.y - 2.0 * (WALL + GAP)
	var db: float = d - 2.0 * WALL - GAP
	var card: StandardMaterial3D = _material(CARDBOARD, 0.9)
	var wall_z: float = -d * 0.5 + WALL + db * 0.5
	_piece(base, Vector3(wb, hb, WALL), Vector3(0.0, 0.0, -d * 0.5 + WALL * 0.5), card)
	for side: float in [-1.0, 1.0]:
		_piece(base, Vector3(WALL, hb, db), Vector3(side * (wb * 0.5 - WALL * 0.5), 0.0, wall_z), card)
		_piece(base, Vector3(wb - 2.0 * WALL, WALL, db), Vector3(0.0, side * (hb * 0.5 - WALL * 0.5), wall_z), card)


static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material


static func _piece(parent: Node3D, size: Vector3, at: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var piece: MeshInstance3D = MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = material
	piece.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	parent.add_child(piece)
	piece.position = at
	return piece
