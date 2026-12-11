extends Node3D
## A small scene to pick the snow steps by ear: keys 1, 2, 3 choose set A, B or C, and the steps play at a calm walking
## pace under a quiet wind, with the same player settings as `MenuAudio` (it plays them). Esc quits.
##
##   godot --path godot res://scenes/tests/step_pick.tscn

## Steps a second (a calm walk is under 2).
const STEPS_PER_SEC: float = 1.7
## The wind under the steps (the title scene's calm level is -4 dB; this is only a bed).
const WIND_DB: float = -18.0
## Where the steps sound: ahead of the listener, left and right of the line, as the character walks away.
const STEP_AT: Vector3 = Vector3(0.0, 0.0, -3.5)
const STEP_SIDE: float = 0.18

const SET_KEYS: Dictionary[Key, String] = {KEY_1: "a", KEY_2: "b", KEY_3: "c"}

var _audio: MenuAudio = null
var _label_set: Label = null
var _timer: float = 0.0
var _left: bool = false


func _ready() -> void:
	var camera: Camera3D = Camera3D.new()      # the listener of the 3D steps
	add_child(camera)
	camera.make_current()
	_audio = MenuAudio.new()
	add_child(_audio)
	var wind: AudioStreamPlayer = AudioStreamPlayer.new()
	wind.stream = MenuAudio.WIND
	wind.volume_db = WIND_DB
	add_child(wind)
	wind.play()

	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var background: ColorRect = ColorRect.new()
	background.color = Color(0.05, 0.07, 0.09)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(background)
	var hint: Label = Label.new()
	hint.text = "Klávesy 1, 2, 3 vybírají sadu kroků. Esc ukončí."
	hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.position.y = 48.0
	hint.modulate = Color(0.75, 0.8, 0.82)
	layer.add_child(hint)
	_label_set = Label.new()
	_label_set.set_anchors_preset(Control.PRESET_CENTER)
	_label_set.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label_set.grow_vertical = Control.GROW_DIRECTION_BOTH
	_label_set.add_theme_font_size_override("font_size", 48)
	layer.add_child(_label_set)
	_show_set()


func _process(delta: float) -> void:
	_timer += delta
	var interval: float = 1.0 / STEPS_PER_SEC
	if _timer >= interval:
		_timer -= interval
		_left = not _left
		_audio.play_step(STEP_AT + Vector3(-STEP_SIDE if _left else STEP_SIDE, 0.0, 0.0))


func _unhandled_key_input(event: InputEvent) -> void:
	var key_event: InputEventKey = event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	if key_event.keycode == KEY_ESCAPE:
		get_tree().quit()
	elif SET_KEYS.has(key_event.keycode):
		_audio.step_set = SET_KEYS[key_event.keycode]
		_show_set()


func _show_set() -> void:
	_label_set.text = "Sada %s" % _audio.step_set.to_upper()
