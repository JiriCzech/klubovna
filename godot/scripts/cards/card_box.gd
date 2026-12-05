class_name CardBox
extends Node3D
## The box of a card edition, made like a real game: a lid with the printed cover and the name on its
## sides, over a cardboard base with an insert. The insert has a well for the deck, one for the bell
## and a groove for the pencil; the score pad and the folded rules lie on top of it.
##
## Presentation only: no input, no state of the game. `base` never moves; the table moves `lid`.
## The node's origin is the middle of the closed box, the same as the prop body's. The cover lies
## on the local +Z face, the top edge of the print towards local +Y.

const WALL: float = 0.003
const CARDBOARD: Color = Color(0.62, 0.55, 0.46)
## The insert a shade darker than the base, so its wells read.
const INSERT: Color = Color(0.50, 0.44, 0.37)
## Gap between the base and the lid, so their faces never meet.
const GAP: float = 0.0005
## The print is a little smaller than the lid and floats just above it.
const PRINT_INSET: float = 0.004
const PRINT_LIFT: float = 0.0003
## The lamp over the table is strong: at full albedo the rainbow of the cover washed out to pastel.
const PRINT_TINT: Color = Color(0.8, 0.8, 0.8)

## The insert, from the inside of the floor up: its top is just over the bell (4.9 cm tall).
const INSERT_TOP: float = 0.050
## The deck well: a card (9.45 x 13.2 cm) and 3 mm, deep enough for a full deck and a little air.
const DECK_WELL: Vector2 = Vector2(0.1005, 0.138)
const DECK_DEPTH: float = 0.018
## The bell well: the bell's foot is 8 cm across.
const BELL_WELL: float = 0.082
## The pencil groove (length, width, depth): the pencil is 14.4 cm long and 9 mm thick.
const PENCIL_GROOVE: Vector3 = Vector3(0.152, 0.012, 0.011)
## No two faces of the insert and the base meet exactly.
const INSERT_GAP: float = 0.0002

var base: Node3D = null
var lid: Node3D = null

var _size: Vector3 = Vector3.ZERO
var _spots: Dictionary[StringName, Transform3D] = {}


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
	box._build_insert()
	return box


## Pose of the lid on the closed box, in the box's own space.
func lid_closed() -> Transform3D:
	return Transform3D.IDENTITY


func depth() -> float:
	return _size.z


## Half the width and half the height of the cover.
func cover_half() -> Vector2:
	return Vector2(_size.x * 0.5, _size.y * 0.5)


## Where a piece lies in the open box, in the box's own space: the piece's local Y out of the box
## (along the box's +Z), its -Z along the print (the pencil: its tip across the box, along +X).
## `&"deck"` is the bottom middle of the deck, `&"bell"` the middle of the bell's foot, `&"pencil"`
## the middle of the groove's floor, `&"top"` the middle of the insert's top, where the pad lies.
func spot(piece: StringName) -> Transform3D:
	return _spots.get(piece, Transform3D.IDENTITY)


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
	else:
		var cover: MeshInstance3D = _print(edition.box_cover, Vector2(w, h) - Vector2.ONE * PRINT_INSET)
		cover.name = "Cover"
		cover.position = Vector3(0.0, 0.0, d * 0.5 + PRINT_LIFT)
	if edition.box_side == null:
		return
	# The name on all four sides, upright when the box lies cover up (in the shelf it shows its -Y side).
	var aspect: float = float(edition.box_side.get_width()) / float(edition.box_side.get_height())
	var sides: Array[Array] = [
		[Vector3(0.0, -h * 0.5, 0.0), Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN), w],
		[Vector3(0.0, h * 0.5, 0.0), Basis(Vector3.LEFT, Vector3.BACK, Vector3.UP), w],
		[Vector3(w * 0.5, 0.0, 0.0), Basis(Vector3.UP, Vector3.BACK, Vector3.RIGHT), h],
		[Vector3(-w * 0.5, 0.0, 0.0), Basis(Vector3.DOWN, Vector3.BACK, Vector3.LEFT), h],
	]
	for side: Array in sides:
		var size: Vector2 = Vector2(float(side[2]), d) - Vector2.ONE * PRINT_INSET
		var printed: MeshInstance3D = _print(edition.box_side, size)
		printed.name = "Side"
		var turn: Basis = side[1]
		printed.transform = Transform3D(turn, (side[0] as Vector3) + turn.z * PRINT_LIFT)
		# The picture is cut to the side's shape: the middle of it, never stretched.
		var material: StandardMaterial3D = printed.material_override
		var want: float = size.x / size.y
		if want < aspect:
			material.uv1_scale = Vector3(want / aspect, 1.0, 1.0)
			material.uv1_offset = Vector3((1.0 - want / aspect) * 0.5, 0.0, 0.0)
		else:
			material.uv1_scale = Vector3(1.0, aspect / want, 1.0)
			material.uv1_offset = Vector3(0.0, (1.0 - aspect / want) * 0.5, 0.0)


## A printed picture on the lid: a quad facing its local +Z.
func _print(texture: Texture2D, size: Vector2) -> MeshInstance3D:
	var quad: QuadMesh = QuadMesh.new()
	quad.size = size
	var printed: StandardMaterial3D = _material(PRINT_TINT, 0.75)
	printed.albedo_texture = texture
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = quad
	instance.material_override = printed
	instance.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lid.add_child(instance)
	return instance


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


## The insert as blocks of cardboard around its wells, and the spots of the pieces. Laid out for the
## inside of the base: the deck well in the far left corner (seen cover up, print upright), the bell
## well in the far right corner, the pencil groove across the near part.
func _build_insert() -> void:
	var ix: float = _size.x * 0.5 - 2.0 * WALL - GAP     # half the inside of the base
	var iy: float = _size.y * 0.5 - 2.0 * WALL - GAP
	var floor_z: float = -_size.z * 0.5 + WALL
	var top_z: float = floor_z + INSERT_TOP
	var deck_x1: float = -ix + DECK_WELL.x                # right edge of the deck well
	var deck_y0: float = iy - DECK_WELL.y                 # near edge of the deck well
	var bell_x0: float = ix - BELL_WELL
	var bell_y0: float = iy - BELL_WELL
	var groove_y: float = (deck_y0 - iy) * 0.5
	var gy0: float = groove_y - PENCIL_GROOVE.y * 0.5
	var gy1: float = groove_y + PENCIL_GROOVE.y * 0.5
	var gx: float = PENCIL_GROOVE.x * 0.5
	if deck_x1 > bell_x0 or bell_y0 < deck_y0 or gy0 < -iy or gx > ix or top_z > _size.z * 0.5 - WALL:
		push_warning("CardBox: the box (%s) is too small for the insert; it stays empty." % _size)
		return
	var card: StandardMaterial3D = _material(INSERT, 0.95)
	var groove_z: float = top_z - PENCIL_GROOVE.z
	# x0, x1, y0, y1, z0, z1
	var blocks: Array[PackedFloat32Array] = [
		PackedFloat32Array([-ix, ix, -iy, gy0, floor_z, top_z]),                 # near of the groove
		PackedFloat32Array([-ix, ix, gy1, deck_y0, floor_z, top_z]),             # between the groove and the wells
		PackedFloat32Array([-ix, ix, gy0, gy1, floor_z, groove_z]),              # under the groove
		PackedFloat32Array([-ix, -gx, gy0, gy1, groove_z, top_z]),               # left of the groove
		PackedFloat32Array([gx, ix, gy0, gy1, groove_z, top_z]),                 # right of the groove
		PackedFloat32Array([deck_x1, bell_x0, deck_y0, iy, floor_z, top_z]),     # between the deck and the bell
		PackedFloat32Array([bell_x0, ix, deck_y0, bell_y0, floor_z, top_z]),     # near of the bell
		PackedFloat32Array([-ix, deck_x1, deck_y0, iy, floor_z, top_z - DECK_DEPTH]),   # under the deck
	]
	for block: PackedFloat32Array in blocks:
		var size: Vector3 = Vector3(block[1] - block[0], block[3] - block[2], block[5] - block[4]) - Vector3.ONE * INSERT_GAP
		var middle: Vector3 = Vector3(block[0] + block[1], block[2] + block[3], block[4] + block[5]) * 0.5
		_piece(base, size, middle, card)
	_spots[&"deck"] = _lying(Vector3((-ix + deck_x1) * 0.5, (deck_y0 + iy) * 0.5, top_z - DECK_DEPTH), Vector3.UP)
	_spots[&"bell"] = _lying(Vector3((bell_x0 + ix) * 0.5, (bell_y0 + iy) * 0.5, floor_z), Vector3.UP)
	_spots[&"pencil"] = _lying(Vector3(0.0, groove_y, groove_z), Vector3.RIGHT)
	_spots[&"top"] = _lying(Vector3(0.0, 0.0, top_z), Vector3.UP)


## A piece lying at `at` in the box: its local Y along the box's +Z, its -Z along `toward`.
static func _lying(at: Vector3, toward: Vector3) -> Transform3D:
	var z: Vector3 = -toward
	return Transform3D(Basis(Vector3.BACK.cross(z), Vector3.BACK, z), at)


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
