class_name HoldSkip
extends Control
## "Hold Space to skip": nothing is on screen until Space goes down; while it is held a small ring fills, and when it is
## full `skipped` fires once. Let go early and the ring empties and disappears. There is no text.
##
## Put it anywhere in a UI layer (it anchors itself to the bottom centre); it only listens to the key. The fill logic is
## `set_held()` and `step()`, so a test can drive it without a keyboard.

signal skipped

## How long Space is held to skip, in seconds.
@export var hold_seconds: float = 1.0
## The ring empties this many times faster than it filled.
@export var release_speed: float = 4.0
@export var ring_size: float = 64.0
@export var ring_width: float = 5.0
## The ring's key; a test or another screen can change it.
@export var key: Key = KEY_SPACE

var _held: bool = false
var _progress: float = 0.0
var _fired: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _ready() -> void:
	custom_minimum_size = Vector2(ring_size, ring_size)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = -ring_size * 0.5
	offset_right = ring_size * 0.5
	offset_top = -ring_size - 56.0
	offset_bottom = -56.0
	process_mode = Node.PROCESS_MODE_ALWAYS


func _input(event: InputEvent) -> void:
	var pressed_key: InputEventKey = event as InputEventKey
	if pressed_key == null or pressed_key.echo or pressed_key.physical_keycode != key:
		return
	set_held(pressed_key.pressed)


func _process(delta: float) -> void:
	step(delta)


## Space (or whatever stands in for it) goes down or up.
func set_held(held: bool) -> void:
	_held = held
	if not held:
		_fired = false


## How full the ring is, 0 to 1.
func progress() -> float:
	return _progress


## Advances the ring by `delta` seconds. Fires `skipped` once per hold, when the ring is full.
func step(delta: float) -> void:
	if _held and not _fired:
		_progress = minf(_progress + delta / maxf(hold_seconds, 0.001), 1.0)
		if _progress >= 1.0:
			_fired = true
			skipped.emit()
	else:
		_progress = maxf(_progress - delta * release_speed / maxf(hold_seconds, 0.001), 0.0)
	var shown: bool = _progress > 0.0
	if shown != visible:
		visible = shown
	if shown:
		queue_redraw()


func _draw() -> void:
	var centre: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.5 - ring_width
	draw_arc(centre, radius, 0.0, TAU, 48, Color(UiKit.COL_TEXT_DIM, 0.30), ring_width, true)
	if _progress > 0.0:
		draw_arc(centre, radius, -PI * 0.5, -PI * 0.5 + TAU * _progress, 48, UiKit.COL_ACCENT, ring_width, true)
