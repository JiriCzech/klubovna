class_name PhoneDevice
extends Node3D
## The smartphone as a thing in the world: a body made in code, a screen that shows the phone system
## (`PhoneOS` in a `SubViewport`), the camera lens at the back and a small speaker.
##
## Axes: X along the width, Y up along the phone, +Z out of the screen (as `CharacterPhoneHold` holds it).
## The game turns mouse rays into screen pixels (`pixel_of`) and pushes the mouse events in (`push`).

const SIZE: Vector3 = Vector3(0.074, 0.152, 0.009)       # the grip preset's phone
const CORNER: float = 0.0095
const SCREEN_SIZE: Vector2 = Vector2(0.0676, 0.1408)       # the 432 × 900 px screen, 0.156 mm a pixel
const SCREEN_LIFT: float = 0.0003                           # the glass lies this far in front of the body
## How bright the screen's white enters the tone mapper, the room's exposure included: below the room's
## glow threshold (`RoomLook.GLOW_THRESHOLD`), so the phone does not bloom, and low enough on the tone
## mapper's curve that the screen's mid grey comes out as drawn (v10 play test: "telefon přesvícený";
## measured by the phone autotest).
const SCREEN_LEVEL: float = 1.1
const SOUNDS: Dictionary = {
	&"phone_tap": preload("res://assets/sounds/phone_tap.wav"),
	&"phone_ding": preload("res://assets/sounds/phone_ding.wav"),
	&"phone_shutter": preload("res://assets/sounds/phone_shutter.wav"),
	&"snake_eat": preload("res://assets/sounds/snake_eat.wav"),
	&"snake_crash": preload("res://assets/sounds/snake_crash.wav"),
}
const SPEAKERS: int = 3

var os: PhoneOS = null
var screen_viewport: SubViewport = null
## Where the camera at the back looks from (it looks along its -Z, away from the screen).
var lens: Node3D = null
## How often each sound has played (for the test).
var sounds_played: Dictionary = {}

var _screen: MeshInstance3D = null
var _speakers: Array[AudioStreamPlayer3D] = []
var _next_speaker: int = 0


## Builds the phone; call it once it is in the tree. `names`: the roles of the messages.
func setup(names: Dictionary[String, String], data_dir: String = "user://", content: Dictionary = {}) -> void:
	var body: MeshInstance3D = MeshInstance3D.new()
	body.name = "Body"
	body.mesh = _body_mesh()
	var shell: StandardMaterial3D = StandardMaterial3D.new()
	shell.albedo_color = Color(0.11, 0.12, 0.14)
	shell.roughness = 0.38
	shell.metallic = 0.25
	shell.cull_mode = BaseMaterial3D.CULL_DISABLED
	body.material_override = shell
	add_child(body)
	_add_camera_bump()
	lens = Node3D.new()
	lens.name = "Lens"
	# Clear of the phone back, camera bump and cradling fingers so walking never clips them into the viewfinder.
	lens.position = Vector3(-0.0215, 0.061, -SIZE.z * 0.5 - 0.034)
	add_child(lens)

	screen_viewport = SubViewport.new()
	screen_viewport.name = "Screen"
	screen_viewport.size = Vector2i(PhoneUi.SCREEN)
	screen_viewport.disable_3d = true
	screen_viewport.transparent_bg = false
	screen_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	screen_viewport.gui_embed_subwindows = true
	add_child(screen_viewport)
	os = PhoneOS.new()
	os.name = "PhoneOS"
	os.data_dir = data_dir
	screen_viewport.add_child(os)
	os.setup(names, get_world_3d(), lens, content)
	os.sound_requested.connect(play)

	_screen = MeshInstance3D.new()
	_screen.name = "Glass"
	var quad: QuadMesh = QuadMesh.new()
	quad.size = SCREEN_SIZE
	_screen.mesh = quad
	_screen.position = Vector3(0.0, 0.0, SIZE.z * 0.5 + SCREEN_LIFT)
	var glass: StandardMaterial3D = StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_texture = screen_viewport.get_texture()
	var level: float = SCREEN_LEVEL / RoomLook.EXPOSURE
	glass.albedo_color = Color(level, level, level).linear_to_srgb()      # the material takes sRGB
	glass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_screen.material_override = glass
	add_child(_screen)

	for index: int in range(SPEAKERS):
		var speaker: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		speaker.name = "Speaker%d" % index
		speaker.unit_size = 0.3             # held 30 cm from the ears it plays at its own level
		speaker.attenuation_filter_db = 0.0
		add_child(speaker)
		_speakers.append(speaker)


## The phone wakes up in the hand or goes to sleep in the pocket.
func set_awake(value: bool) -> void:
	os.set_awake(value)
	screen_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if value else SubViewport.UPDATE_DISABLED


## Every frame: the phone's clock, messages and apps.
func tick(delta: float) -> void:
	os.tick(delta)


## The screen pixel a ray goes through, or (-1, -1) when it misses the screen.
func pixel_of(origin: Vector3, direction: Vector3) -> Vector2:
	var normal: Vector3 = global_basis.z.normalized()
	var facing: float = direction.dot(normal)
	if absf(facing) < 0.000001:
		return Vector2(-1.0, -1.0)
	var middle: Vector3 = _screen.global_position
	var along: float = (middle - origin).dot(normal) / facing
	if along < 0.0:
		return Vector2(-1.0, -1.0)
	var local: Vector3 = _screen.global_transform.affine_inverse() * (origin + direction * along)
	var u: float = local.x / SCREEN_SIZE.x + 0.5
	var v: float = 0.5 - local.y / SCREEN_SIZE.y
	if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0:
		return Vector2(-1.0, -1.0)
	return Vector2(u, v) * PhoneUi.SCREEN


## The point in the world of a screen pixel (for the tests and for aiming the view).
func world_of(pixel: Vector2) -> Vector3:
	var uv: Vector2 = pixel / PhoneUi.SCREEN
	return _screen.global_transform * Vector3((uv.x - 0.5) * SCREEN_SIZE.x, (0.5 - uv.y) * SCREEN_SIZE.y, 0.0)


## The middle of the glass in the world.
func screen_center() -> Vector3:
	return _screen.global_position


## Pushes a mouse event into the screen at a screen pixel: buttons and scrolling work as usual.
func push(event: InputEventMouse, pixel: Vector2) -> void:
	var local: InputEventMouse = event.duplicate()
	local.position = pixel
	local.global_position = pixel
	screen_viewport.push_input(local, true)
	if local is InputEventMouseButton and (local as InputEventMouseButton).pressed \
			and (local as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		play(&"phone_tap", -4.0)


## A tap at a screen pixel: the button goes down and up.
func tap(pixel: Vector2) -> void:
	push(InputEventMouseMotion.new(), pixel)
	for pressed: bool in [true, false]:
		var click: InputEventMouseButton = InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		push(click, pixel)


## A wheel step at a screen pixel (`up`: towards the top).
func wheel(pixel: Vector2, up: bool) -> void:
	for pressed: bool in [true, false]:
		var turn: InputEventMouseButton = InputEventMouseButton.new()
		turn.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		turn.pressed = pressed
		turn.factor = 1.0
		push(turn, pixel)


func play(sound: StringName, volume_db: float = 0.0) -> void:
	if not SOUNDS.has(sound) or _speakers.is_empty():
		return
	var speaker: AudioStreamPlayer3D = _speakers[_next_speaker]
	_next_speaker = (_next_speaker + 1) % _speakers.size()
	speaker.stream = SOUNDS[sound]
	speaker.volume_db = volume_db
	speaker.play()
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1


## The body: a rounded slab, flat-shaded, normals made here (front +Z, back -Z, sides outward).
func _body_mesh() -> ArrayMesh:
	var outline: PackedVector2Array = PackedVector2Array()
	var half: Vector2 = Vector2(SIZE.x, SIZE.y) * 0.5 - Vector2(CORNER, CORNER)
	var steps: int = 6
	for corner: int in range(4):
		var center: Vector2 = Vector2(half.x if corner in [0, 3] else -half.x, half.y if corner < 2 else -half.y)
		var start: float = corner * PI * 0.5
		for step: int in range(steps + 1):
			var turn: float = start + PI * 0.5 * step / steps
			outline.append(center + Vector2(cos(turn), sin(turn)) * CORNER)
	var front: float = SIZE.z * 0.5
	var builder: SurfaceTool = SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count: int = outline.size()
	for index: int in range(count):
		var a: Vector2 = outline[index]
		var b: Vector2 = outline[(index + 1) % count]
		# Front and back: a fan from the middle.
		builder.set_normal(Vector3.BACK)
		builder.add_vertex(Vector3(0.0, 0.0, front))
		builder.add_vertex(Vector3(b.x, b.y, front))
		builder.add_vertex(Vector3(a.x, a.y, front))
		builder.set_normal(Vector3.FORWARD)
		builder.add_vertex(Vector3(0.0, 0.0, -front))
		builder.add_vertex(Vector3(a.x, a.y, -front))
		builder.add_vertex(Vector3(b.x, b.y, -front))
		# The side between a and b.
		var out: Vector2 = Vector2(b.y - a.y, a.x - b.x).normalized()
		builder.set_normal(Vector3(out.x, out.y, 0.0))
		for corner_point: Vector3 in [Vector3(a.x, a.y, front), Vector3(a.x, a.y, -front), Vector3(b.x, b.y, front),
				Vector3(b.x, b.y, front), Vector3(a.x, a.y, -front), Vector3(b.x, b.y, -front)]:
			builder.add_vertex(corner_point)
	return builder.commit()


func _add_camera_bump() -> void:
	var dark: StandardMaterial3D = StandardMaterial3D.new()
	dark.albedo_color = Color(0.06, 0.06, 0.07)
	dark.roughness = 0.25
	var bump: MeshInstance3D = MeshInstance3D.new()
	bump.name = "CameraBump"
	var block: BoxMesh = BoxMesh.new()
	block.size = Vector3(0.024, 0.036, 0.002)
	bump.mesh = block
	bump.position = Vector3(-0.0215, 0.053, -SIZE.z * 0.5 - 0.001)
	bump.material_override = dark
	add_child(bump)
	var glass: StandardMaterial3D = StandardMaterial3D.new()
	glass.albedo_color = Color(0.10, 0.14, 0.20)
	glass.roughness = 0.08
	glass.metallic = 0.3
	for y: float in [0.061, 0.045]:
		var eye: MeshInstance3D = MeshInstance3D.new()
		var disc: CylinderMesh = CylinderMesh.new()
		disc.top_radius = 0.0052
		disc.bottom_radius = 0.0052
		disc.height = 0.0016
		disc.radial_segments = 20
		eye.mesh = disc
		eye.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		eye.position = Vector3(-0.0215, y, -SIZE.z * 0.5 - 0.0024)
		eye.material_override = glass
		add_child(eye)
