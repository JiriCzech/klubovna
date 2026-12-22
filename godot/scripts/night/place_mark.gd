class_name PlaceMark
extends Node3D
## Shows where to stand and what to do there: a ring on the ground at the place and the key with a few words over the
## thing itself. The words are seen through everything from afar; up close the prompt under the crosshair takes over.

const COLOR: Color = Color(1.0, 0.80, 0.36)
const RING_RADIUS: float = 0.46
const RING_WIDTH: float = 0.07
const PULSE_HZ: float = 0.9
const FADE_PER_SEC: float = 3.0
const NEAR: float = 1.6                    # closer than this the words are gone
const FAR: float = 3.0                     # from here on they show whole

var _ring: MeshInstance3D = null
var _ring_look: StandardMaterial3D = null
var _words: Label3D = null
var _shown: float = 0.0
var _time: float = 0.0


func _init() -> void:
	top_level = true
	_ring_look = StandardMaterial3D.new()
	_ring_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_look.disable_fog = true
	_ring_look.albedo_color = Color(COLOR, 0.0)
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = RING_RADIUS - RING_WIDTH
	torus.outer_radius = RING_RADIUS
	torus.rings = 40
	torus.ring_segments = 6
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.scale = Vector3(1.0, 0.35, 1.0)
	_ring.material_override = _ring_look
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	_words = Label3D.new()
	_words.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_words.fixed_size = true
	_words.no_depth_test = true
	_words.shaded = false
	_words.pixel_size = 0.0014
	_words.font_size = 36
	_words.outline_size = 12
	_words.render_priority = 20
	_words.outline_render_priority = 19
	add_child(_words)
	visible = false


## `at`: where to stand (on the ground). `thing`: where the words hang. `eye`: the local player's eyes.
func show_at(at: Vector3, thing: Vector3, text: String, eye: Vector3, delta: float) -> void:
	_ring.global_position = at + Vector3.UP * 0.05
	_words.global_position = thing
	_words.text = "[E]\n" + text
	_fade(1.0, delta, smoothstep(NEAR, FAR, eye.distance_to(at + Vector3.UP * 1.5)))


func put_away(delta: float) -> void:
	if visible:
		_fade(0.0, delta, 1.0)


func is_shown() -> bool:
	return visible and _shown > 0.5


func _fade(to: float, delta: float, words: float) -> void:
	_time += delta
	_shown = move_toward(_shown, to, delta * FADE_PER_SEC)
	visible = _shown > 0.0
	var pulse: float = 0.5 + 0.5 * sin(_time * TAU * PULSE_HZ)
	_ring_look.albedo_color.a = _shown * lerpf(0.45, 0.95, pulse)
	_words.modulate = Color(COLOR, _shown * words * lerpf(0.8, 1.0, pulse))
	_words.outline_modulate = Color(0.0, 0.0, 0.0, _shown * words * 0.85)
