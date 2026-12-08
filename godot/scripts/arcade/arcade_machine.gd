class_name ArcadeMachine
extends Node3D
## The arcade in the corner as a working machine: its screen (`ArcadeScreen` in a `SubViewport`) on the
## room's live screen mesh, its speaker, and the keys while the player stands at it (station focus).
##
## The attract loop runs while the arcade is plugged in, so the arcade lives in the room; the player's game
## waits while the player is away. Pulling the plug (`set_powered`) puts the screen out and loses a running
## game. Scores go to `user://arcade.json` (`ArcadeScores`) and stay.

const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"arcade_start": preload("res://assets/sounds/arcade_start.wav"),
	&"arcade_shot": preload("res://assets/sounds/arcade_shot.wav"),
	&"arcade_split": preload("res://assets/sounds/arcade_split.wav"),
	&"arcade_melt": preload("res://assets/sounds/arcade_melt.wav"),
	&"arcade_log": preload("res://assets/sounds/arcade_log.wav"),
	&"arcade_lost": preload("res://assets/sounds/arcade_lost.wav"),
	&"arcade_over": preload("res://assets/sounds/arcade_over.wav"),
	&"arcade_record": preload("res://assets/sounds/arcade_record.wav"),
	&"arcade_blip": preload("res://assets/sounds/arcade_blip.wav"),
	&"arcade_saved": preload("res://assets/sounds/arcade_saved.wav"),
}
const VOLUMES: Dictionary[StringName, float] = {&"arcade_shot": -9.0, &"arcade_blip": -6.0, &"arcade_melt": -4.0}
## How bright the screen's white enters the tone mapper (above the room's glow threshold: the arcade glows a little).
const SCREEN_LEVEL: float = 1.7
const FOCUS_FOV: float = 50.0
## The screen fills this share of the view height in focus.
const FOCUS_FILL: float = 0.80
const SPEAKERS: int = 3
## The neon extras of the screen shader (`screen_crt.gdshader`): halo, the tube's bulge, phosphor stripes, flicker.
## A dim reflection and a dark glass, so black reads as black on and off.
const NEON: Dictionary[StringName, float] = {&"bloom": 1.1, &"curve": 0.16, &"mask": 0.12, &"flicker": 0.012, &"sheen_level": 0.0015}
const GLASS: Color = Color(0.0025, 0.0025, 0.0035)
## The picture shrinks to a line, then the line fades (seconds), when the plug comes out.
const OFF_SQUEEZE_SEC: float = 0.14
const OFF_FADE_SEC: float = 0.22
const ON_SEC: float = 0.35
## Keys held down for the game (steering, firing).
const HOLDS: Dictionary[int, StringName] = {KEY_LEFT: &"left", KEY_A: &"left", KEY_RIGHT: &"right", KEY_D: &"right", KEY_SPACE: &"fire"}
## Keys pressed once (menus, the name).
const PRESSES: Dictionary[int, StringName] = {
	KEY_ENTER: &"start", KEY_KP_ENTER: &"start", KEY_SPACE: &"fire", KEY_UP: &"up", KEY_W: &"up",
	KEY_DOWN: &"down", KEY_S: &"down", KEY_LEFT: &"left", KEY_A: &"left", KEY_RIGHT: &"right", KEY_D: &"right",
	KEY_BACKSPACE: &"back",
}

var screen: ArcadeScreen = null
var viewport: SubViewport = null
## How often each sound has played (for the tests).
var sounds_played: Dictionary[StringName, int] = {}

var _corners: PackedVector3Array = PackedVector3Array()
var _speakers: Array[AudioStreamPlayer3D] = []
var _next_speaker: int = 0
var _focused: bool = false
var _material: ShaderMaterial = null
var _power_tween: Tween = null


## Builds the screen on the room's mesh `screen_mesh` with the corners from `room.json` (bottom-left,
## bottom-right, top-right, top-left). Call it once the node is in the tree.
func setup(screen_mesh: MeshInstance3D, corners: PackedVector3Array, scores: ArcadeScores) -> void:
	_corners = corners
	viewport = SubViewport.new()
	viewport.name = "Screen"
	viewport.size = ArcadeScreen.SIZE
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	screen = ArcadeScreen.new()
	screen.name = "ArcadeScreen"
	screen.scores = scores
	viewport.add_child(screen)
	screen.sound_requested.connect(play)
	if screen_mesh != null:
		var material: ShaderMaterial = ShaderMaterial.new()
		material.shader = preload("res://shaders/screen_crt.gdshader")
		material.set_shader_parameter(&"screen_tex", viewport.get_texture())
		material.set_shader_parameter(&"energy", SCREEN_LEVEL / RoomLook.EXPOSURE)
		material.set_shader_parameter(&"screen_tex_smooth", viewport.get_texture())
		material.set_shader_parameter(&"lines", float(ArcadeScreen.SIZE.y))
		material.set_shader_parameter(&"line_depth", 0.30)
		material.set_shader_parameter(&"texel", Vector2.ONE / Vector2(ArcadeScreen.SIZE))
		for parameter: StringName in NEON:
			material.set_shader_parameter(parameter, NEON[parameter])
		material.set_shader_parameter(&"glass", Vector3(GLASS.r, GLASS.g, GLASS.b))
		screen_mesh.material_override = material
		_material = material
	for index: int in range(SPEAKERS):
		var speaker: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		speaker.name = "Speaker%d" % index
		speaker.unit_size = 1.6
		speaker.max_db = 0.0
		add_child(speaker)
		speaker.global_position = screen_center() + Vector3.DOWN * 0.35
		_speakers.append(speaker)


func tick(delta: float) -> void:
	if screen != null:
		screen.tick(delta)


func is_powered() -> bool:
	return screen != null and screen.is_powered()


## The plug (`ClubhouseState.plugs["arcade"]`): off, the picture collapses to a line and goes, a running game is
## lost and the speakers stop; on, the tube warms up and the machine runs its boot test. `instant` skips the
## animation (setting up the room).
func set_powered(on: bool, instant: bool = false) -> void:
	if screen == null or on == screen.is_powered():
		return
	if _power_tween != null and _power_tween.is_valid():
		_power_tween.kill()
	if on:
		screen.power_on()
	else:
		screen.power_off()
		for speaker: AudioStreamPlayer3D in _speakers:
			speaker.stop()
	if _material == null:
		return
	if instant or not is_inside_tree():
		_material.set_shader_parameter(&"squeeze", 1.0)
		_material.set_shader_parameter(&"power", 1.0 if on else 0.0)
		return
	_power_tween = create_tween()
	if on:
		_material.set_shader_parameter(&"squeeze", 1.0)
		_power_tween.tween_method(_set_power, 0.0, 1.0, ON_SEC)
	else:
		_power_tween.tween_method(_set_squeeze, 1.0, 0.0, OFF_SQUEEZE_SEC)
		_power_tween.tween_method(_set_power, 1.0, 0.0, OFF_FADE_SEC)
		_power_tween.tween_callback(_set_squeeze.bind(1.0))


func _set_power(level: float) -> void:
	_material.set_shader_parameter(&"power", level)


func _set_squeeze(level: float) -> void:
	_material.set_shader_parameter(&"squeeze", level)


func screen_center() -> Vector3:
	if _corners.size() < 4:
		return global_position
	return (_corners[0] + _corners[2]) * 0.5


## Out of the screen, towards the player.
func screen_normal() -> Vector3:
	if _corners.size() < 4:
		return Vector3.BACK
	return (_corners[1] - _corners[0]).cross(_corners[3] - _corners[0]).normalized()


## The focus camera: in front of the screen on its normal, far enough that the screen fills `FOCUS_FILL`
## of the view height.
func focus_view() -> Transform3D:
	var height: float = (_corners[3] - _corners[0]).length()
	var distance: float = height / FOCUS_FILL / (2.0 * tan(deg_to_rad(FOCUS_FOV) * 0.5))
	var eye: Vector3 = screen_center() + screen_normal() * distance
	return Transform3D(Basis.looking_at(screen_center() - eye, (_corners[3] - _corners[0]).normalized()), eye)


func enter() -> void:
	_focused = true


func leave() -> void:
	_focused = false
	if screen != null:
		screen.pause()


func is_focused() -> bool:
	return _focused


## A key while the player stands at the arcade. Returns whether the arcade used it. While a name is
## entered, letters and digits type into it (the arrows move); otherwise A/D steer like the arrows.
func key(event: InputEventKey) -> bool:
	if screen == null:
		return false
	var code: int = event.physical_keycode
	var hold_action: StringName = HOLDS.get(code, &"")
	if hold_action != &"":
		screen.hold(hold_action, event.pressed)
	if not event.pressed or event.echo:
		return hold_action != &""
	if screen.state == ArcadeScreen.State.NAME and event.unicode > 32:
		var letter: String = String.chr(event.unicode).to_upper()
		if ArcadeScores.LETTERS.contains(letter):
			screen.type_letter(letter)
			return true
	var action: StringName = PRESSES.get(code, &"")
	if action == &"":
		return hold_action != &""
	screen.press(action)
	return true


## The left mouse button fires like the space bar (and starts a game).
func mouse_button(event: InputEventMouseButton) -> void:
	if screen == null or event.button_index != MOUSE_BUTTON_LEFT:
		return
	screen.hold(&"fire", event.pressed)
	if event.pressed:
		screen.press(&"fire")


## The keys line under the view while the player stands at the arcade.
func prompt() -> String:
	var parts: PackedStringArray = PackedStringArray()
	var own: String = screen.hint() if screen != null else ""
	if not own.is_empty():
		parts.append(own)
	parts.append("[Esc] Odejít")
	return "    ".join(parts)


func play(sound: StringName, volume_db: float = 0.0) -> void:
	if not SOUNDS.has(sound) or _speakers.is_empty():
		return
	var speaker: AudioStreamPlayer3D = _speakers[_next_speaker]
	_next_speaker = (_next_speaker + 1) % _speakers.size()
	speaker.stream = SOUNDS[sound]
	speaker.volume_db = volume_db + float(VOLUMES.get(sound, 0.0))
	speaker.play()
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1
