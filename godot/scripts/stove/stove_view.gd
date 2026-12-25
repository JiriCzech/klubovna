class_name StoveView
extends Node3D
## The stove's door and the fire in its firebox, as the room shows them (plan_kamna.md, part D).
##
## The parts are prop meshes of the room build, held by `RoomDevices` (ids below): the door on its hinge, ash, a
## bed of coals, crumpled paper, kindling and three pieces of wood, all built in the firebox's frame (room.json
## anchor "stove_firebox": x across, y up, +z towards the room). This node gives them their own materials (the
## wood chars and glows, the coals breathe), stands sheets of flames among them, makes the firebox's walls glow,
## and shows a `StoveFire` (`show_fire`) or, where nobody plays the stove (the menu, the finale, the look-dev
## scene), a plain fire level (`show_level`).
##
## The light the fire throws into the room is the room's own (`ClubhouseRoom.set_fire_level` / `set_fire_tone`);
## `room_light()` says what it should be for a fire.

const DOOR: String = "stove_door"
const ANCHOR: String = "stove_firebox"
const ASH: String = "stove_ash"
const EMBERS: String = "stove_embers"
const PAPER: String = "stove_paper"
const KINDLING: String = "stove_kindling"
const PIECES: PackedStringArray = ["stove_piecea", "stove_pieceb", "stove_piecec"]
## Pieces D and E (slots 3 and 4) lie above A and B: which piece each is a copy of, how far it is turned on the
## pile (degrees) and how far it is moved towards the middle of the firebox (metres).
const EXTRA_OVER: PackedInt32Array = [0, 1]
const EXTRA_TURN_DEG: PackedFloat32Array = [9.0, -12.0]
const EXTRA_INWARD: float = 0.02
const EXTRA_SINK: float = 0.006           # how far a piece on top sinks into the pile, so no gap shows under it
const EXTRA_SETTLE: float = 0.12          # share of the way a piece sinks each frame when wood under it burns away
const MATCHBOX: String = "matchbox"
const MATCH: String = "match"

const WOOD_SHADER: Shader = preload("res://shaders/stove_wood.gdshader")
const EMBERS_SHADER: Shader = preload("res://shaders/stove_embers.gdshader")
const FLAMES_SHADER: Shader = preload("res://shaders/stove_flames.gdshader")
const WOOD_TEXTURE: Texture2D = preload("res://assets/room/textures/wood_albedo.png")

## The door swings at this pace (whole ways per second).
const DOOR_RATE: float = 2.2
## Sheets of flames in the firebox's frame: position of the foot's middle, turn about the upright axis (degrees),
## width and height. The fire of the paper stands in front (`YOUNG_Z`) and moves back onto the wood as it catches.
const SHEETS: Array[Dictionary] = [
	{"at": Vector3(0.0, 0.02, -0.03), "turn": 0.0, "size": Vector2(0.50, 0.33)},
	{"at": Vector3(-0.03, 0.02, 0.03), "turn": 0.0, "size": Vector2(0.44, 0.30)},
	{"at": Vector3(-0.09, 0.02, 0.0), "turn": 62.0, "size": Vector2(0.36, 0.31)},
	{"at": Vector3(0.10, 0.02, 0.0), "turn": -58.0, "size": Vector2(0.36, 0.29)},
]
const YOUNG_Z: float = 0.09
## Light of the fire in the room, by stage: the colour against the baked full fire, how much it wanders, how fast.
const TONE_YOUNG: Color = Color(1.0, 0.95, 0.80)
const TONE_FULL: Color = Color(1.0, 1.0, 1.0)
const TONE_EMBERS: Color = Color(1.0, 0.42, 0.26)
const FLICKER_YOUNG: float = 0.34
const FLICKER_FULL: float = 0.22
const FLICKER_EMBERS: float = 0.05
const PACE_YOUNG: float = 1.5
const PACE_EMBERS: float = 0.35
## Glowing coals light the room with this share of a full fire; an open door lets this much more light out.
const EMBERS_ROOM_LIGHT: float = 0.14
const OPEN_DOOR_LIGHT: float = 1.3
## The firebox's walls glow with the fire and, dimmer and redder, with the coals.
const WALL_GLOW_FIRE: Color = Color(1.0, 0.36, 0.08)
const WALL_GLOW_EMBERS: Color = Color(0.55, 0.06, 0.01)

## Somebody shows a `StoveFire` here: the room's plain fire level no longer drives the look.
var driven: bool = false
## Light of a burning match held near the firebox, 0..1 (`StoveStation`): the fire's parts draw their own light.
var match_glow: float = 0.0
## Where on the paper a match is held (firebox frame): the paper chars and its first small flame stands there.
var paper_spot: Vector3 = Vector3(0.0, 0.06, 0.07)

var _room: ClubhouseRoom = null
var _frame: Transform3D = Transform3D.IDENTITY
var _wood: Dictionary[String, ShaderMaterial] = {}       # part id -> its material (pieces, kindling, paper)
var _embers: ShaderMaterial = null
var _sheets: Array[MeshInstance3D] = []
var _flames: Array[ShaderMaterial] = []
var _walls: StandardMaterial3D = null
var _sparks: CPUParticles3D = null
var _door_amount: float = 0.0
var _door_goal: float = 0.0
var _door_open: bool = false                              # the fire's door_open as last shown
var _paper_flame: MeshInstance3D = null                   # the small flame a match makes on the paper
var _paper_flame_mat: ShaderMaterial = null
var _smoke: CPUParticles3D = null
var _piece_c_pose: String = "top"
var _laid: bool = true                                    # pieces A and B lie on the stack of kindling
var _extra: Array[MeshInstance3D] = []                    # pieces D and E (slots 3 and 4)
var _extra_wood: Array[ShaderMaterial] = []
var _extra_placed: Array[bool] = [false, false]           # D and E were put in their place since they came


func setup(room: ClubhouseRoom) -> void:
	_room = room
	_frame = ClubhouseRoom.transform_from(room.data["anchors"][ANCHOR])
	for id: String in [ASH, PAPER, KINDLING, PIECES[0], PIECES[1], PIECES[2]]:
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = WOOD_SHADER
		mat.set_shader_parameter(&"door_dir", _frame.basis.z.normalized())
		if id == PAPER:
			mat.set_shader_parameter(&"grain", 55.0)
			mat.set_shader_parameter(&"newsprint", 1.0)
		elif id == ASH:
			mat.set_shader_parameter(&"mottle", 1.0)
		else:
			mat.set_shader_parameter(&"wood_tex", WOOD_TEXTURE)
			mat.set_shader_parameter(&"textured", 1.0)
			if id == KINDLING:
				mat.set_shader_parameter(&"grain", 60.0)
		_wood[id] = mat
		_dress(id, mat)
	# The fourth and the fifth piece (D above A, E above B) are copies of A and B with wood of their own.
	for index: int in range(EXTRA_OVER.size()):
		var source: MeshInstance3D = _room.devices.part(PIECES[EXTRA_OVER[index]])
		if source == null:
			continue
		var copy: MeshInstance3D = source.duplicate() as MeshInstance3D
		copy.name = "StovePieceExtra%d" % index
		copy.visible = false
		var mat: ShaderMaterial = _wood[PIECES[EXTRA_OVER[index]]].duplicate() as ShaderMaterial
		for surface: int in range(copy.mesh.get_surface_count()):
			copy.set_surface_override_material(surface, mat)
		source.get_parent().add_child(copy)
		_extra.append(copy)
		_extra_wood.append(mat)
		_wood["stove_piece_extra%d" % index] = mat        # so it gets the fire's time and the room's light with the rest
	_embers = ShaderMaterial.new()
	_embers.shader = EMBERS_SHADER
	_dress(EMBERS, _embers)
	_build_flames()
	_build_paper_flame()
	_build_wall_glow()
	_build_sparks()
	_build_smoke()
	StoveMatches.dress(room.devices)
	_dress_glass()
	for id: String in [MATCH]:
		if room.devices.has_part(id):
			room.devices.part(id).visible = false
	show_level(0.0)


func _dress(id: String, mat: Material) -> void:
	var part: MeshInstance3D = _room.devices.part(id)
	if part == null:
		return
	for surface: int in range(part.mesh.get_surface_count()):
		part.set_surface_override_material(surface, mat)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The door's window: clear, a little sooty glass (the room's prop glass is the turntable's smoked lid).
func _dress_glass() -> void:
	var door: MeshInstance3D = _room.devices.part(DOOR)
	var glass: StandardMaterial3D = StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.05, 0.04, 0.035, 0.16)
	glass.roughness = 0.25
	glass.metallic_specular = 0.25
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	for surface: int in range(door.mesh.get_surface_count()):
		var source: Material = door.mesh.surface_get_material(surface)
		if source != null and source.resource_name == "M_Glass":
			door.set_surface_override_material(surface, glass)


func _build_flames() -> void:
	for index: int in range(SHEETS.size()):
		var sheet: Dictionary = SHEETS[index]
		var quad: QuadMesh = QuadMesh.new()
		quad.size = sheet["size"]
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = FLAMES_SHADER
		mat.set_shader_parameter(&"seed", 0.37 + 1.71 * float(index))
		mat.set_shader_parameter(&"energy", 0.50 if index < 2 else 0.32)
		var node: MeshInstance3D = MeshInstance3D.new()
		node.name = "Flames%d" % index
		node.mesh = quad
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
		add_child(node)
		_sheets.append(node)
		_flames.append(mat)


## A box just inside the firebox's walls, seen from the inside only, that adds the fire's glow to them (the walls
## themselves are lit by the baked light, which knows nothing of the fire inside).
func _build_wall_glow() -> void:
	var inside: Array = _room.data["stove"].get("inside", [0.27, 0.2, 0.35])
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(float(inside[0]) * 2.0 - 0.012, float(inside[2]) - 0.006, float(inside[1]) * 2.0 - 0.012)
	box.flip_faces = true
	_walls = StandardMaterial3D.new()
	_walls.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_walls.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_walls.albedo_color = Color.BLACK
	var node: MeshInstance3D = MeshInstance3D.new()
	node.name = "WallGlow"
	node.mesh = box
	node.material_override = _walls
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transform = _frame * Transform3D(Basis.IDENTITY, Vector3(0.0, box.size.y * 0.5 - 0.004, 0.0))
	add_child(node)


## The paper's own first flame, where the match was held: small while the paper only catches, then it spreads and
## the sheets of the young fire take over.
func _build_paper_flame() -> void:
	_paper_flame_mat = ShaderMaterial.new()
	_paper_flame_mat.shader = FLAMES_SHADER
	_paper_flame_mat.set_shader_parameter(&"seed", 4.21)
	_paper_flame_mat.set_shader_parameter(&"tongues", 1.7)
	_paper_flame_mat.set_shader_parameter(&"climb", 2.0)
	_paper_flame = MeshInstance3D.new()
	_paper_flame.name = "PaperFlame"
	_paper_flame.mesh = QuadMesh.new()
	_paper_flame.material_override = _paper_flame_mat
	_paper_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_paper_flame.visible = false
	add_child(_paper_flame)


## A thin wisp of smoke from paper that smoulders under a match.
func _build_smoke() -> void:
	var puff: QuadMesh = QuadMesh.new()
	puff.size = Vector2(0.034, 0.034)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.62, 0.60, 0.58)
	# A soft round puff: opaque in the middle, nothing at the quad's edge.
	var round_fade: Gradient = Gradient.new()
	round_fade.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	round_fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var soft: GradientTexture2D = GradientTexture2D.new()
	soft.gradient = round_fade
	soft.fill = GradientTexture2D.FILL_RADIAL
	soft.fill_from = Vector2(0.5, 0.5)
	soft.fill_to = Vector2(1.0, 0.5)
	soft.width = 32
	soft.height = 32
	mat.albedo_texture = soft
	puff.material = mat
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	fade.add_point(0.25, Color(1.0, 1.0, 1.0, 0.34))
	_smoke = CPUParticles3D.new()
	_smoke.name = "PaperSmoke"
	_smoke.mesh = puff
	_smoke.amount = 12
	_smoke.lifetime = 1.3
	_smoke.randomness = 0.5
	_smoke.local_coords = false
	_smoke.direction = Vector3.UP
	_smoke.spread = 14.0
	_smoke.initial_velocity_min = 0.07
	_smoke.initial_velocity_max = 0.13
	_smoke.gravity = Vector3(0.0, 0.04, 0.0)
	_smoke.scale_amount_min = 0.6
	_smoke.scale_amount_max = 1.8
	_smoke.color_ramp = fade
	_smoke.emitting = false
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_smoke)


## Sparks: a few bright specks that fly up from the fire and die inside the firebox.
func _build_sparks() -> void:
	var speck: QuadMesh = QuadMesh.new()
	speck.size = Vector2(0.004, 0.004)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(1.0, 0.55, 0.16)
	speck.material = mat
	_sparks = CPUParticles3D.new()
	_sparks.name = "Sparks"
	_sparks.mesh = speck
	_sparks.amount = 14
	_sparks.lifetime = 0.9
	_sparks.randomness = 0.6
	_sparks.local_coords = true
	_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_sparks.emission_box_extents = Vector3(0.13, 0.015, 0.07)
	_sparks.direction = Vector3.UP
	_sparks.spread = 28.0
	_sparks.initial_velocity_min = 0.18
	_sparks.initial_velocity_max = 0.42
	_sparks.gravity = Vector3(0.0, -0.12, 0.0)
	_sparks.scale_amount_min = 0.5
	_sparks.scale_amount_max = 1.4
	_sparks.emitting = false
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sparks.transform = _frame * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.06, 0.0))
	add_child(_sparks)


func _process(delta: float) -> void:
	if not is_equal_approx(_door_amount, _door_goal):
		_door_amount = move_toward(_door_amount, _door_goal, delta * DOOR_RATE)
		_place_door()


## The firebox's frame in the room: x across, y up, +z out of the door.
func firebox() -> Transform3D:
	return _frame


## 0 = shut, 1 = wide open.
func door_amount() -> float:
	return _door_amount


## The door follows the fire's `door_open`: it swings when that changes (`now` = without the swing). A door a hand
## holds part of the way (`hold_door`) stays there meanwhile.
func set_door(open: bool, now: bool = false) -> void:
	if open == _door_open and not now:
		return
	_door_open = open
	_door_goal = 1.0 if open else 0.0
	if now:
		_door_amount = _door_goal
		_place_door()


## A hand holds the door at `amount` (0 = shut, 1 = wide open); `open` is what the fire's `door_open` says now.
func hold_door(amount: float, open: bool) -> void:
	_door_open = open
	_door_amount = clampf(amount, 0.0, 1.0)
	_door_goal = _door_amount
	_place_door()


## The hand lets the door go: it swings on to `goal` by itself.
func release_door(goal: float) -> void:
	_door_goal = clampf(goal, 0.0, 1.0)


func _place_door() -> void:
	var devices: RoomDevices = _room.devices
	var eased: float = smoothstep(0.0, 1.0, _door_amount)
	devices.set_part_transform(DOOR, devices.pose(DOOR, "closed").interpolate_with(devices.pose(DOOR, "open"), eased))


## The fire's clock (seconds), from the room: flames, glowing cracks and coals are functions of it.
func set_clock(seconds: float) -> void:
	for mat: ShaderMaterial in _flames:
		mat.set_shader_parameter(&"fire_time", seconds)
	for mat: ShaderMaterial in _wood.values():
		mat.set_shader_parameter(&"fire_time", seconds)
	_embers.set_shader_parameter(&"fire_time", seconds)
	_paper_flame_mat.set_shader_parameter(&"fire_time", seconds)


## A plain fire for places where nobody plays the stove: `level` 0 = the laid, cold fire; above it the two laid
## pieces burn on a bed of coals with flames that high.
func show_level(level: float) -> void:
	var burning: bool = level > 0.001
	_show_kindling(not burning, 0.0, 0.0)
	_lay_pieces(not burning, 0.0)
	_show_piece(0, true, 0.35 if burning else 0.0, 1.0 if burning else 0.0, 0.0, level)
	_show_piece(1, true, 0.35 if burning else 0.0, 1.0 if burning else 0.0, 0.0, level)
	_show_piece(2, false, 0.0, 0.0, 0.0, level)
	_show_coals(burning, 0.8 if burning else 0.0, level)
	_show_paper_fire(0.0, 0.0, 0.0)
	_show_flames(level, 0.0)
	_show_walls(level, 0.8 if burning else 0.0)
	_show_room_light()


## Shows `fire` as it is now. Call every frame while the fire lives.
func show_fire(fire: StoveFire) -> void:
	driven = true
	var level: float = fire.fire_level()
	var ember: float = fire.ember_level()
	_show_kindling(fire.has_kindling(), fire.paper_burnt(), fire.kindling_burnt())
	# The wood lies on the stack until the kindling under it has mostly burnt, then sinks onto the coals.
	var stacked: bool = fire.has_kindling() and fire.kindling_burnt() < 0.8
	_lay_pieces(stacked, 1.2 if fire.stage != StoveFire.Stage.LAID else 0.0)
	for slot: int in range(StoveFire.SLOTS):
		var info: Dictionary = fire.piece(slot)
		var burnt: float = float(info["burnt"])
		var lit: bool = info["lit"]
		# A lit piece chars from the start; a waiting one darkens and starts to glow as it is about to catch.
		var waiting: float = 1.0 - float(info["catching"]) if info["present"] and not lit and fire.stage != StoveFire.Stage.COLD \
				and fire.stage != StoveFire.Stage.LAID else 0.0
		_show_piece(slot, info["present"], (0.18 + 0.82 * burnt) if lit else 0.12 * waiting, 1.0 if lit else 0.6 * waiting,
				smoothstep(0.80, 1.0, burnt) if lit else 0.0, maxf(level, 0.45 * ember))
	# Piece C lies on the other two (above the kindling while that is there), or sinks into the place of one
	# that has burnt away.
	var back: bool = fire.piece(0)["present"]
	var front: bool = fire.piece(1)["present"]
	var pose: String = "low"
	if back and front:
		pose = "high" if stacked else "top"
	elif back:
		pose = "front"
	elif front:
		pose = "back"
	if fire.piece(2)["present"] and pose != _piece_c_pose:
		_piece_c_pose = pose
		_room.devices.set_state(PIECES[2], pose, 1.2 if pose == "top" else 0.5)
	for index: int in range(_extra.size()):
		var lies: bool = fire.piece(PIECES.size() + index)["present"]
		if lies:
			var place: Transform3D = extra_place(fire, index)
			_extra[index].global_transform = _extra[index].global_transform.interpolate_with(place, EXTRA_SETTLE) \
					if _extra_placed[index] else place
		_extra_placed[index] = lies
	_show_coals(fire.coals, ember, level)
	# The paper under a match: it chars round the match and its own small flame grows there; once it burns by
	# itself that flame spreads and gives way to the young fire's sheets.
	if fire.stage == StoveFire.Stage.LAID:
		_show_paper_fire(fire.paper_catch, fire.paper_catch, 0.0)
	elif fire.stage == StoveFire.Stage.CATCHING:
		_show_paper_fire(1.0 - smoothstep(0.06, 0.30, fire.catch_progress), 1.0, fire.catch_progress)
	else:
		_show_paper_fire(0.0, 0.0, 0.0)
	_show_flames(level, 1.0 - fire.catch_progress if fire.stage == StoveFire.Stage.CATCHING else 0.0)
	_show_walls(level, ember)
	_show_room_light()
	set_door(fire.door_open)


func _show_kindling(present: bool, paper_burnt: float, kindling_burnt: float) -> void:
	var devices: RoomDevices = _room.devices
	devices.part(PAPER).visible = present and paper_burnt < 0.999
	devices.part(KINDLING).visible = present and kindling_burnt < 0.999
	var paper: ShaderMaterial = _wood[PAPER]
	paper.set_shader_parameter(&"burnt", clampf(paper_burnt * 1.6, 0.0, 1.0))
	paper.set_shader_parameter(&"heat", 1.0 if paper_burnt > 0.0 else 0.0)
	paper.set_shader_parameter(&"vanish", smoothstep(0.25, 1.0, paper_burnt))
	paper.set_shader_parameter(&"flame", 0.5 if paper_burnt > 0.0 else 0.0)
	var sticks: ShaderMaterial = _wood[KINDLING]
	sticks.set_shader_parameter(&"burnt", clampf(kindling_burnt * 1.3, 0.0, 1.0))
	sticks.set_shader_parameter(&"heat", 1.0 if kindling_burnt > 0.0 else 0.0)
	sticks.set_shader_parameter(&"vanish", smoothstep(0.55, 1.0, kindling_burnt))
	sticks.set_shader_parameter(&"flame", 0.6 if kindling_burnt > 0.0 else 0.0)


## `flame`: how much of the paper's own first flame stands at `paper_spot` (0..1); `charred`: how far the paper
## round the spot has caught (0..1); `spread`: how far the fire has gone on from there (0..1).
func _show_paper_fire(flame: float, charred: float, spread: float) -> void:
	var devices: RoomDevices = _room.devices
	var at: Vector3 = _frame * paper_spot
	for id: String in [PAPER, KINDLING]:
		var part: MeshInstance3D = devices.part(id)
		_wood[id].set_shader_parameter(&"spot_at", part.global_transform.affine_inverse() * at)
		_wood[id].set_shader_parameter(&"spot", pow(charred, 0.6) * (0.95 if id == PAPER else 0.35))
	_paper_flame.visible = flame > 0.02
	_smoke.emitting = charred > 0.03 and charred < 0.999
	_smoke.global_position = _frame * (paper_spot + Vector3(0.0, 0.03, 0.05))
	if not _paper_flame.visible:
		return
	var grown: float = smoothstep(0.0, 1.0, charred) * (1.0 + 1.6 * spread)
	var size: Vector2 = Vector2(lerpf(0.04, 0.11, grown), lerpf(0.06, 0.17, grown))
	_paper_flame.transform = _frame * Transform3D(Basis.from_scale(Vector3(size.x, size.y, 1.0)),
			paper_spot + Vector3(0.0, size.y * 0.5 - 0.008, 0.035))
	_paper_flame_mat.set_shader_parameter(&"level", lerpf(0.5, 1.0, grown))
	_paper_flame_mat.set_shader_parameter(&"energy", 0.5 * minf(flame * 5.0, 1.0))


## Pieces A and B on the stack of kindling (`stacked`) or on the coals, moving there in `seconds`.
func _lay_pieces(stacked: bool, seconds: float) -> void:
	if stacked == _laid:
		return
	_laid = stacked
	for slot: int in range(2):
		_room.devices.set_state(PIECES[slot], "laid" if stacked else "rest", seconds)


## The mesh of the piece in `slot` (0 to 2 are the room's parts, 3 and 4 the copies above them), or null.
func piece_node(slot: int) -> MeshInstance3D:
	if slot < PIECES.size():
		return _room.devices.part(PIECES[slot])
	return _extra[slot - PIECES.size()] if slot - PIECES.size() < _extra.size() else null


## Where piece D (`index` 0) or E (1) lies now: above the place of the piece it copies, on top of that piece and of
## the piece across (C) when they lie there, a little turned and moved towards the middle.
func extra_place(fire: StoveFire, index: int) -> Transform3D:
	var under: MeshInstance3D = _room.devices.part(PIECES[EXTRA_OVER[index]])
	var base: Transform3D = under.global_transform
	var span: Vector2 = _height_span(under)
	# It lies on the highest thing under it: the piece it copies, or the piece across (C) on top of that.
	var top: float = span.x
	if fire.piece(EXTRA_OVER[index])["present"]:
		top = span.y
	if fire.piece(2)["present"]:
		top = maxf(top, _height_span(_room.devices.part(PIECES[2])).y)
	var middle: Vector3 = _frame.origin - base.origin
	middle.y = 0.0
	var inward: Vector3 = middle.normalized() * EXTRA_INWARD if middle.length() > 0.001 else Vector3.ZERO
	return Transform3D(Basis(Vector3.UP, deg_to_rad(EXTRA_TURN_DEG[index])) * base.basis,
			base.origin + Vector3.UP * (top - span.x - EXTRA_SINK) + inward)


## The lowest and the highest point of a piece of wood as it lies now (world height, metres).
func _height_span(piece: MeshInstance3D) -> Vector2:
	var box: AABB = piece.mesh.get_aabb()
	var low: float = INF
	var high: float = -INF
	for corner: int in range(8):
		var height: float = (piece.global_transform * box.get_endpoint(corner)).y
		low = minf(low, height)
		high = maxf(high, height)
	return Vector2(low, high)


func _show_piece(slot: int, present: bool, burnt: float, heat: float, vanish: float, flame: float) -> void:
	var node: MeshInstance3D = piece_node(slot)
	if node == null:
		return
	node.visible = present
	var mat: ShaderMaterial = _wood[PIECES[slot]] if slot < PIECES.size() else _extra_wood[slot - PIECES.size()]
	mat.set_shader_parameter(&"burnt", burnt)
	mat.set_shader_parameter(&"heat", heat)
	mat.set_shader_parameter(&"vanish", vanish)
	mat.set_shader_parameter(&"flame", flame)


func _show_coals(present: bool, glow: float, flame: float) -> void:
	_room.devices.part(EMBERS).visible = present
	_embers.set_shader_parameter(&"glow", glow)
	_embers.set_shader_parameter(&"flame", flame)


## `young`: 1 = the fire is the paper's, in front of the wood; 0 = it stands on the wood.
func _show_flames(level: float, young: float) -> void:
	_sparks.emitting = level > 0.12
	for index: int in range(_sheets.size()):
		var sheet: Dictionary = SHEETS[index]
		var node: MeshInstance3D = _sheets[index]
		node.visible = level > 0.004
		var size: Vector2 = sheet["size"]
		var at: Vector3 = sheet["at"]
		at.z = lerpf(at.z, YOUNG_Z + at.z * 0.3, young)
		var shrink: float = lerpf(1.0, 0.7, young)
		node.transform = _frame * Transform3D(Basis(Vector3.UP, deg_to_rad(float(sheet["turn"]))).scaled(Vector3(shrink, 1.0, 1.0)),
				at + Vector3(0.0, size.y * 0.5, 0.0))
		_flames[index].set_shader_parameter(&"level", clampf(level * lerpf(1.0, 1.5, young), 0.0, 1.0))


func _show_walls(level: float, ember: float) -> void:
	_wood[ASH].set_shader_parameter(&"flame", maxf(level, 0.25 * ember))
	var glow: Color = WALL_GLOW_FIRE * (0.20 * level) + WALL_GLOW_EMBERS * (0.22 * ember * (1.0 - level))
	# A breath of the room's lamps too, so the open firebox is a dark space and not a black hole.
	var lamps: float = 0.06 * _room.lamp_brightness()
	_walls.albedo_color = Color(glow.r + lamps, glow.g + lamps * 0.9, glow.b + lamps * 0.8, 1.0)


## The parts that draw their own light get a little of the room's lamps.
func _show_room_light() -> void:
	var lamps: float = clampf(_room.lamp_brightness() + match_glow, 0.0, 1.0)
	for mat: ShaderMaterial in _wood.values():
		mat.set_shader_parameter(&"room_light", lamps)
	_embers.set_shader_parameter(&"room_light", lamps)


## What the fire's light in the room should be: {level, tint, flicker, pace} for `ClubhouseRoom.set_fire_level`
## and `set_fire_tone`. Young flames are paler and nervous, a full fire is as baked, coals are dim, red and calm;
## an open door lets more light out.
static func room_light(fire: StoveFire) -> Dictionary:
	var level: float = fire.fire_level()
	var ember: float = fire.ember_level()
	var flames: float = clampf(level / 0.5, 0.0, 1.0)                 # how much of the light is flames, not coals
	var young: float = 1.0 if fire.stage == StoveFire.Stage.CATCHING else 0.0
	var tone: Color = TONE_YOUNG if young > 0.5 else TONE_FULL
	var out_level: float = maxf(level, EMBERS_ROOM_LIGHT * ember)
	if fire.door_open:
		out_level = minf(out_level * OPEN_DOOR_LIGHT, 1.0)
	return {
		"level": out_level,
		"tint": TONE_EMBERS.lerp(tone, flames),
		"flicker": lerpf(FLICKER_EMBERS, FLICKER_YOUNG if young > 0.5 else FLICKER_FULL, flames),
		"pace": lerpf(PACE_EMBERS, PACE_YOUNG if young > 0.5 else 1.0, flames),
	}
