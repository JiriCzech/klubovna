class_name RetroPc
extends Node3D
## The old PC on the desk: the tower on the floor with its power button and lights, the monitor with
## "Wokna XP" (`WoknaOs` in a `SubViewport`) on the room's live screen mesh, the fan's hum and the
## speaker. The player switches it on at the tower and works at the monitor (station focus): the mouse
## moves the pointer on the screen, the keys type.

const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"pc_power": preload("res://assets/sounds/pc_power.wav"),
	&"pc_off": preload("res://assets/sounds/pc_off.wav"),
	&"pc_hdd": preload("res://assets/sounds/pc_hdd.wav"),
	&"pc_chime": preload("res://assets/sounds/pc_chime.wav"),
	&"pc_click": preload("res://assets/sounds/pc_click.wav"),
	&"pc_error": preload("res://assets/sounds/pc_error.wav"),
	&"pc_bsod": preload("res://assets/sounds/pc_bsod.wav"),
}
const FAN_SOUND: AudioStream = preload("res://assets/sounds/pc_fan.wav")
const VOLUMES: Dictionary[StringName, float] = {&"pc_click": -8.0, &"pc_hdd": -10.0, &"pc_chime": -3.0}
## The screen's white in the tone mapper: under the room's glow threshold, a monitor does not bloom.
const SCREEN_LEVEL: float = 1.25
const FOCUS_FOV: float = 50.0
const FOCUS_FILL: float = 0.84
## Pointer pixels per pixel of mouse motion.
const POINTER_SPEED: float = 0.9
const FILL_LIGHT_ID: String = "pc"
const LED_ON: Dictionary[String, Color] = {"power": Color(0.25, 1.0, 0.35), "hdd": Color(1.0, 0.62, 0.12), "monitor": Color(0.30, 1.0, 0.40)}
const LED_OFF: Color = Color(0.05, 0.06, 0.05)
const POWER_ON_SEC: float = 0.35

signal power_changed(on: bool)

var os: WoknaOs = null
var viewport: SubViewport = null
var powered: bool = false
## How often each sound has played (tests).
var sounds_played: Dictionary[StringName, int] = {}

var _room: ClubhouseRoom = null
var _material: ShaderMaterial = null
var _corners: PackedVector3Array = PackedVector3Array()
var _leds: Dictionary[String, MeshInstance3D] = {}
var _button: Vector3 = Vector3.ZERO
var _fan: AudioStreamPlayer3D = null
var _speaker: AudioStreamPlayer3D = null
var _disk: AudioStreamPlayer3D = null
var _focused: bool = false
var _disk_left: float = 0.0
var _screen_power: float = 0.0
var _clock: float = 0.0


## `info` is room.json's "pc" entry, `corners` the screen's corners (bottom-left, bottom-right, top-right, top-left).
func setup(room: ClubhouseRoom, screen_mesh: MeshInstance3D, corners: PackedVector3Array, info: Dictionary) -> void:
	_room = room
	_corners = corners
	viewport = SubViewport.new()
	viewport.name = "Screen"
	viewport.size = WoknaOs.SIZE
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	os = WoknaOs.new()
	os.name = "WoknaOs"
	viewport.add_child(os)
	os.sound_requested.connect(play)
	os.disk_busy.connect(_on_disk_busy)
	os.shut_down.connect(_on_shut_down)
	if screen_mesh != null:
		_material = ShaderMaterial.new()
		_material.shader = preload("res://shaders/screen_crt.gdshader")
		_material.set_shader_parameter(&"screen_tex_smooth", viewport.get_texture())
		_material.set_shader_parameter(&"use_smooth", true)
		_material.set_shader_parameter(&"energy", SCREEN_LEVEL / RoomLook.EXPOSURE)
		_material.set_shader_parameter(&"lines", float(WoknaOs.SIZE.y) * 0.5)
		_material.set_shader_parameter(&"line_depth", 0.10)
		_material.set_shader_parameter(&"power", 0.0)
		screen_mesh.material_override = _material
	_button = ClubhouseRoom._vec(info.get("button", [0.0, 0.0, 0.0]))
	for led: String in ["power", "hdd", "monitor"]:
		var entry: String = "%s_led" % led
		if info.has(entry):
			_leds[led] = _make_led(led, ClubhouseRoom._vec(info[entry]))
	var tower: Transform3D = ClubhouseRoom.transform_from(info["tower"]["transform"]) if info.has("tower") else Transform3D.IDENTITY
	_fan = _make_speaker("Fan", tower.origin, 1.0)
	var hum: AudioStreamWAV = FAN_SOUND.duplicate() as AudioStreamWAV
	if hum != null:
		# The hum is two seconds of whole cycles: looped, its end meets its start.
		hum.loop_mode = AudioStreamWAV.LOOP_FORWARD
		hum.loop_begin = 0
		hum.loop_end = roundi(hum.get_length() * hum.mix_rate)
	_fan.stream = hum if hum != null else FAN_SOUND
	_fan.volume_db = -20.0
	_disk = _make_speaker("Disk", tower.origin, 0.8)
	_speaker = _make_speaker("Speaker", screen_center() + Vector3.DOWN * 0.2, 1.4)
	_room.set_fill_light_on(FILL_LIGHT_ID, false)


func tick(delta: float) -> void:
	_clock += delta
	var target: float = 1.0 if powered else 0.0
	_screen_power = move_toward(_screen_power, target, delta / POWER_ON_SEC)
	if _material != null:
		# The tube warms up from a bright line in the middle (the shader gets the plain level).
		_material.set_shader_parameter(&"power", _screen_power)
	if not powered:
		return
	os.tick(delta, _focused)
	_disk_left = maxf(_disk_left - delta, 0.0)
	if _leds.has("hdd"):
		var flicker: bool = _disk_left > 0.0 and fmod(_clock * 13.0 + sin(_clock * 31.0) * 2.0, 2.0) < 1.1
		_set_led("hdd", flicker)


func toggle_power() -> void:
	set_power(not powered)


func set_power(on: bool) -> void:
	if on == powered:
		return
	powered = on
	_set_led("power", on)
	_set_led("monitor", on)
	_set_led("hdd", false)
	_room.set_fill_light_on(FILL_LIGHT_ID, on)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_ONCE
	if on:
		os.power_on()
		play(&"pc_power")
		_fan.play()
	else:
		os.power_off()
		play(&"pc_off")
		_fan.stop()
		_disk_left = 0.0
	power_changed.emit(on)


func button_position() -> Vector3:
	return _button


func screen_center() -> Vector3:
	if _corners.size() < 4:
		return global_position
	return (_corners[0] + _corners[2]) * 0.5


func screen_normal() -> Vector3:
	if _corners.size() < 4:
		return Vector3.BACK
	return (_corners[1] - _corners[0]).cross(_corners[3] - _corners[0]).normalized()


func focus_view() -> Transform3D:
	var height: float = (_corners[3] - _corners[0]).length()
	var distance: float = height / FOCUS_FILL / (2.0 * tan(deg_to_rad(FOCUS_FOV) * 0.5))
	var eye: Vector3 = screen_center() + screen_normal() * distance
	return Transform3D(Basis.looking_at(screen_center() - eye, (_corners[3] - _corners[0]).normalized()), eye)


func enter() -> void:
	_focused = true


func leave() -> void:
	_focused = false
	if os != null:
		os.mouse_button(false)


func is_focused() -> bool:
	return _focused


## Mouse motion while the player sits at the PC.
func mouse_motion(relative: Vector2) -> void:
	if powered:
		os.move_cursor(relative * POINTER_SPEED)


func mouse_button(event: InputEventMouseButton) -> void:
	if powered and event.button_index == MOUSE_BUTTON_LEFT:
		os.mouse_button(event.pressed)


## A key while the player sits at the PC (not Esc, which leaves). Returns whether the PC used it.
func key(event: InputEventKey) -> bool:
	if not powered or not event.pressed:
		return powered
	os.key_input(event.physical_keycode if event.keycode == KEY_NONE else event.keycode, event.unicode)
	return true


func prompt() -> String:
	var own: String = os.hint() if powered and os != null else ""
	return (own + "    " if not own.is_empty() else "") + "[Esc] Odejít"


func play(sound: StringName, volume_db: float = 0.0) -> void:
	if not SOUNDS.has(sound):
		return
	if sound in [&"pc_power", &"pc_off"]:
		# The switch and the spin-up come from the tower and must not cut off the fan's hum.
		var one_shot: AudioStreamPlayer3D = _make_speaker("PowerSound", _fan.global_position, 1.0)
		one_shot.stream = SOUNDS[sound]
		one_shot.volume_db = volume_db
		one_shot.finished.connect(one_shot.queue_free)
		one_shot.play()
	else:
		var player: AudioStreamPlayer3D = _disk if sound == &"pc_hdd" else _speaker
		player.stream = SOUNDS[sound]
		player.volume_db = volume_db + float(VOLUMES.get(sound, 0.0))
		player.play()
	sounds_played[sound] = int(sounds_played.get(sound, 0)) + 1


func _on_disk_busy(seconds: float) -> void:
	_disk_left = maxf(_disk_left, seconds)
	play(&"pc_hdd")


func _on_shut_down() -> void:
	set_power(false)


func _make_speaker(speaker_name: String, at: Vector3, unit: float) -> AudioStreamPlayer3D:
	var speaker: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	speaker.name = speaker_name
	speaker.unit_size = unit
	add_child(speaker)
	speaker.global_position = at
	return speaker


func _make_led(led: String, at: Vector3) -> MeshInstance3D:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = 0.0045
	mesh.height = 0.006
	mesh.radial_segments = 8
	mesh.rings = 4
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = LED_OFF
	mesh.material = material
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = "Led_%s" % led
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	instance.global_position = at
	return instance


func _set_led(led: String, on: bool) -> void:
	if not _leds.has(led):
		return
	var material: StandardMaterial3D = (_leds[led].mesh as SphereMesh).material as StandardMaterial3D
	# Unshaded: a lit LED's brightest channel times the exposure ends above the glow threshold, so it shines a little.
	material.albedo_color = LED_ON[led] if on else LED_OFF
