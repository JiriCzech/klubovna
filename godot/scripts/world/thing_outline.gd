class_name ThingOutline
extends RefCounted
## A thin outline around things in the 3D view (the hover mark at the table, the marked cards).
##
## It follows the shape and every move of the thing, because it is drawn from the thing's own meshes:
## each `MeshInstance3D` under a shown node gets one child that rides along with it, with a chain of
## passes (`next_pass`):
## - a mask: the same mesh, invisible, that writes its silhouette into the stencil buffer;
## - the line: the mesh drawn again shifted by the line width in eight directions on the screen, only
##   where the stencil is still empty, each pass marking what it drew (a dilation of the silhouette:
##   the same width on every side, whatever the normals of the mesh);
## - a soft rim: the same, twice as wide and faint, outside the line.
## Because every drawn pixel is marked, overlapping passes blend only once. The width is in pixels of
## a 1080 px high picture, so it looks the same at every distance and window size. All outlines
## share one stencil value: where outlined things overlap, the outline goes around all of them.

const STENCIL_REF: int = 128
const MASK_PRIORITY: int = 100          # masks are drawn before every line (orders down to -4) ...
const LINE_PRIORITY: int = 110          # ... the line before the rim
const RIM_PRIORITY: int = 111
const DIRECTIONS: int = 8
const RIM_WIDTH: float = 2.2            # the rim reaches this many line widths out ...
const RIM_ALPHA: float = 0.30           # ... at this share of the line's opacity
const META: StringName = &"thing_outline"

const MASK_SHADER: String = """shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, blend_mix;
stencil_mode write, compare_always, %d;

void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
"""

const LINE_SHADER: String = """shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, blend_mix;
stencil_mode read, write, compare_not_equal, %d;

uniform vec4 color : source_color = vec4(1.0);
uniform vec2 offset_px = vec2(0.0);

void vertex() {
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	POSITION.xy += offset_px * (VIEWPORT_SIZE.y / 1080.0) * 2.0 / VIEWPORT_SIZE * POSITION.w;
}

void fragment() {
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
"""

static var _mask_shader: Shader = null
static var _line_shader: Shader = null

var _chain: ShaderMaterial = null        # mask -> 8 line passes -> 8 rim passes
var _nodes: Array[Node3D] = []
var _added: Array[Node] = []


## `color` is the line as it enters the tone mapper; `exposure` is the camera exposure the picture is
## made with (the colour is divided by it, so the tone mapper gives it back). An outline with a lower
## `order` is drawn first and wins where two outlines meet (the hover over a marked card).
func _init(color: Color, width_px: float = 2.0, exposure: float = 1.0, order: int = 0) -> void:
	var shown: Color = Color(color.r / exposure, color.g / exposure, color.b / exposure, color.a)
	_chain = ShaderMaterial.new()
	_chain.shader = _mask_shader_get()
	_chain.render_priority = MASK_PRIORITY
	var last: Material = _chain
	for ring: int in range(2):
		var width: float = width_px * (1.0 if ring == 0 else RIM_WIDTH)
		var ring_color: Color = shown if ring == 0 else Color(shown, shown.a * RIM_ALPHA)
		for index: int in range(DIRECTIONS):
			var angle: float = TAU * float(index) / float(DIRECTIONS)
			var pass_material: ShaderMaterial = ShaderMaterial.new()
			pass_material.shader = _line_shader_get()
			pass_material.render_priority = (LINE_PRIORITY if ring == 0 else RIM_PRIORITY) + 2 * order
			pass_material.set_shader_parameter("color", ring_color)
			pass_material.set_shader_parameter("offset_px", Vector2(cos(angle), sin(angle)) * width)
			last.next_pass = pass_material
			last = pass_material


## Outline exactly these nodes (and every mesh under them); the ones outlined before lose it.
## Calling it again with the same nodes changes nothing.
func show_on(nodes: Array[Node3D]) -> void:
	var valid: Array[Node3D] = []
	for node: Node3D in nodes:
		if node != null and is_instance_valid(node):
			valid.append(node)
	if valid == _nodes:
		return
	clear()
	_nodes = valid
	for node: Node3D in valid:
		_attach(node)


func clear() -> void:
	for child: Node in _added:
		if is_instance_valid(child):
			child.get_parent().remove_child(child)
			child.queue_free()
	_added.clear()
	_nodes.clear()


func is_shown() -> bool:
	return not _nodes.is_empty()


func shown_nodes() -> Array[Node3D]:
	return _nodes


func _attach(node: Node) -> void:
	if node is MeshInstance3D and not node.has_meta(META):
		var source: MeshInstance3D = node
		if source.mesh != null:
			var piece: MeshInstance3D = MeshInstance3D.new()
			piece.set_meta(META, true)
			piece.mesh = source.mesh
			piece.material_override = _chain
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			piece.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			piece.layers = source.layers
			source.add_child(piece)
			_added.append(piece)
	for child: Node in node.get_children():
		if not child.has_meta(META):
			_attach(child)


static func _mask_shader_get() -> Shader:
	if _mask_shader == null:
		_mask_shader = Shader.new()
		_mask_shader.code = MASK_SHADER % STENCIL_REF
	return _mask_shader


static func _line_shader_get() -> Shader:
	if _line_shader == null:
		_line_shader = Shader.new()
		_line_shader.code = LINE_SHADER % STENCIL_REF
	return _line_shader
