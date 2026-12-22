class_name TeaBoxLook
extends RefCounted
## The print of the box of tea (`tools/teabox_art.py`): paper on the outside of the box's walls and on both sides of its
## lid. The box itself stays the room's, with the bags standing in it.

const PRINT: Texture2D = preload("res://assets/tea/teabox.png")
const PRINT_SIZE: Vector2 = Vector2(1328.0, 808.0)
const PRINT_TOP: Rect2 = Rect2(0.0, 0.0, 658.0, 355.0)
const PRINT_FRONT: Rect2 = Rect2(0.0, 359.0, 648.0, 374.0)
const PRINT_LIP: Rect2 = Rect2(0.0, 737.0, 658.0, 67.0)
const PRINT_SIDE: Rect2 = Rect2(662.0, 0.0, 346.0, 374.0)
const PRINT_INNER: Rect2 = Rect2(662.0, 378.0, 658.0, 355.0)

## The box as the room builds it (`props.py` TEA_BOX), its bottom in the middle at the origin, the front towards +z.
const HALF_WIDTH: float = 0.0675
const HALF_DEPTH: float = 0.036
const HEIGHT: float = 0.078
## The lid: its hinge edge at the origin, its top `LID_TOP` above, the lip over the front's top at `LID_FRONT`.
const LID_HALF: float = 0.0685
const LID_FRONT: float = 0.074
const LID_TOP: float = 0.002
const LIP_DOWN: float = 0.0150
## The paper lies this far off the wall. In front it also covers the plain label the room's box has there.
const PAPER: float = 0.0006
const PAPER_FRONT: float = 0.0014


static func dress(devices: RoomDevices) -> void:
	if not devices.has_part(TeaView.BOX) or devices.part(TeaView.BOX).has_node(^"Print"):
		return
	var w: float = HALF_WIDTH + PAPER
	var box: SurfaceTool = _begin()
	_side(box, Vector3(-HALF_WIDTH, HEIGHT, HALF_DEPTH + PAPER_FRONT), Vector3(2.0 * HALF_WIDTH, 0.0, 0.0), Vector3(0.0, -HEIGHT, 0.0), PRINT_FRONT)
	_side(box, Vector3(HALF_WIDTH, HEIGHT, -HALF_DEPTH - PAPER), Vector3(-2.0 * HALF_WIDTH, 0.0, 0.0), Vector3(0.0, -HEIGHT, 0.0), PRINT_FRONT)
	_side(box, Vector3(w, HEIGHT, HALF_DEPTH), Vector3(0.0, 0.0, -2.0 * HALF_DEPTH), Vector3(0.0, -HEIGHT, 0.0), PRINT_SIDE)
	_side(box, Vector3(-w, HEIGHT, -HALF_DEPTH), Vector3(0.0, 0.0, 2.0 * HALF_DEPTH), Vector3(0.0, -HEIGHT, 0.0), PRINT_SIDE)
	_stick(devices.part(TeaView.BOX), box)
	var lid: SurfaceTool = _begin()
	_side(lid, Vector3(-LID_HALF, LID_TOP + PAPER, 0.0), Vector3(2.0 * LID_HALF, 0.0, 0.0), Vector3(0.0, 0.0, LID_FRONT), PRINT_TOP)
	_side(lid, Vector3(-LID_HALF, LID_TOP + PAPER, LID_FRONT + PAPER), Vector3(2.0 * LID_HALF, 0.0, 0.0), Vector3(0.0, -LIP_DOWN - PAPER, 0.0), PRINT_LIP)
	# Seen from the front with the lid open, its lip is on top.
	_side(lid, Vector3(-HALF_WIDTH, -PAPER, LID_FRONT - 0.002), Vector3(2.0 * HALF_WIDTH, 0.0, 0.0), Vector3(0.0, 0.0, -LID_FRONT + 0.002), PRINT_INNER)
	_stick(devices.part(TeaView.BOX_LID), lid)


static func _begin() -> SurfaceTool:
	var tool: SurfaceTool = SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	return tool


## One side of the box: its top left corner as seen from outside, the way to the right, the way down, its print.
static func _side(tool: SurfaceTool, corner: Vector3, right: Vector3, down: Vector3, print_rect: Rect2) -> void:
	var from: Vector2 = print_rect.position / PRINT_SIZE
	var to: Vector2 = print_rect.end / PRINT_SIZE
	var points: Array[Vector3] = [corner, corner + right, corner + right + down, corner + down]
	var uvs: Array[Vector2] = [from, Vector2(to.x, from.y), to, Vector2(from.x, to.y)]
	for index: int in [0, 1, 2, 0, 2, 3]:
		tool.set_normal(down.cross(right).normalized())
		tool.set_uv(uvs[index])
		tool.add_vertex(points[index])


static func _stick(part: MeshInstance3D, tool: SurfaceTool) -> void:
	var paper: StandardMaterial3D = StandardMaterial3D.new()
	paper.resource_name = "M_TeaBoxPrint"
	paper.albedo_texture = PRINT
	paper.roughness = 0.8
	paper.metallic_specular = 0.25
	paper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	tool.set_material(paper)
	var sheet: MeshInstance3D = MeshInstance3D.new()
	sheet.name = "Print"
	sheet.mesh = tool.commit()
	sheet.layers = part.layers
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.add_child(sheet)
