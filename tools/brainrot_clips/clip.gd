extends Node2D
## One placeholder clip for BrainRot TV, drawn and voiced by code: `-- --clip=1|2|3`.
## Recorded at 360 × 640, 30 fps, 5 s by `tools/make_brainrot_clips.py` (Movie Maker, .ogv).
##   1 a toaster that has a disco, 2 a stove doing squats, 3 a cactus with sunglasses and drums.

const W: float = 360.0
const H: float = 640.0
const RATE: int = 22050
const SECONDS: float = 5.0
const BEAT: float = 0.5           # 120 BPM

var clip: int = 1
var time: float = 0.0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--clip="):
			clip = int(arg.trim_prefix("--clip="))
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = _music()
	add_child(player)
	player.play()


func _process(delta: float) -> void:
	time += delta
	queue_redraw()


func _draw() -> void:
	var beat_phase: float = fmod(time, BEAT) / BEAT
	var pulse: float = exp(-beat_phase * 6.0)
	match clip:
		1:
			_draw_toaster(pulse)
		2:
			_draw_stove(pulse)
		_:
			_draw_cactus(pulse)


func _draw_toaster(pulse: float) -> void:
	var hue: float = fmod(time * 0.35, 1.0)
	draw_rect(Rect2(0.0, 0.0, W, H), Color.from_hsv(hue, 0.65, 0.35))
	for index: int in range(7):
		var spot: Vector2 = Vector2(fmod(index * 97.0 + time * 60.0, W), fmod(index * 151.0 + time * 40.0, H))
		draw_circle(spot, 30.0 + 20.0 * pulse, Color.from_hsv(fmod(hue + index * 0.13, 1.0), 0.8, 1.0, 0.35))
	var hop: float = -40.0 * pulse
	var body: Rect2 = Rect2(Vector2(80.0, 330.0 + hop), Vector2(200.0, 140.0))
	draw_rect(body, Color(0.82, 0.84, 0.86))
	draw_rect(Rect2(body.position + Vector2(0.0, body.size.y - 18.0), Vector2(body.size.x, 18.0)), Color(0.55, 0.57, 0.6))
	for slot_x: float in [115.0, 195.0]:
		draw_rect(Rect2(Vector2(slot_x, body.position.y - 6.0), Vector2(50.0, 12.0)), Color(0.2, 0.2, 0.22))
		var rise: float = 120.0 * absf(sin(time * PI))
		var toast: Rect2 = Rect2(Vector2(slot_x + 3.0, body.position.y - 70.0 - rise), Vector2(44.0, 64.0))
		draw_set_transform(toast.get_center(), time * 4.0 * (1.0 if slot_x < 150.0 else -1.0), Vector2.ONE)
		draw_rect(Rect2(-toast.size * 0.5, toast.size), Color(0.86, 0.62, 0.30))
		draw_rect(Rect2(-toast.size * 0.5 + Vector2(5.0, 5.0), toast.size - Vector2(10.0, 10.0)), Color(0.96, 0.84, 0.58))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_face(body.get_center() + Vector2(0.0, 10.0), 1.0 + 0.2 * pulse)


func _draw_stove(pulse: float) -> void:
	draw_rect(Rect2(0.0, 0.0, W, H), Color(0.16, 0.12, 0.10))
	draw_rect(Rect2(0.0, 470.0, W, H - 470.0), Color(0.35, 0.22, 0.14))
	var squat: float = 0.5 + 0.5 * cos(time * PI)          # one squat per two beats
	var height: float = 230.0 - 70.0 * squat
	var body: Rect2 = Rect2(Vector2(105.0, 470.0 - height), Vector2(150.0, height))
	draw_rect(body, Color(0.22, 0.23, 0.25))
	var door: Rect2 = Rect2(body.position + Vector2(30.0, body.size.y * 0.45), Vector2(90.0, body.size.y * 0.4))
	draw_rect(door, Color(0.10, 0.10, 0.11))
	for flame: int in range(5):
		var flick: float = sin(time * 13.0 + flame * 1.7)
		var base: Vector2 = door.position + Vector2(12.0 + flame * 16.0, door.size.y - 6.0)
		draw_colored_polygon(PackedVector2Array([base + Vector2(-8.0, 0.0), base + Vector2(0.0, -30.0 - 10.0 * flick), base + Vector2(8.0, 0.0)]),
				Color(1.0, 0.55 + 0.2 * flick, 0.1))
	draw_rect(Rect2(Vector2(160.0, body.position.y - 60.0), Vector2(26.0, 60.0)), Color(0.18, 0.18, 0.2))
	# Little legs and arms.
	for side: float in [-1.0, 1.0]:
		var hip: Vector2 = Vector2(180.0 + side * 50.0, 470.0)
		draw_line(hip, hip + Vector2(side * 20.0 * squat, 0.0), Color(0.62, 0.63, 0.68), 10.0)
		var shoulder: Vector2 = Vector2(180.0 + side * 75.0, body.position.y + 40.0)
		draw_line(shoulder, shoulder + Vector2(side * 60.0, -20.0 + 30.0 * squat), Color(0.62, 0.63, 0.68), 9.0)
	_draw_face(body.position + Vector2(75.0, 40.0), 0.8 + 0.1 * pulse)
	for drop: int in range(3):
		var fall: float = fmod(time * 1.4 + drop * 0.33, 1.0)
		draw_circle(Vector2(95.0 + drop * 85.0, body.position.y - 20.0 + fall * 80.0), 6.0, Color(0.5, 0.75, 1.0, 1.0 - fall))


func _draw_cactus(pulse: float) -> void:
	draw_rect(Rect2(0.0, 0.0, W, H), Color(0.98, 0.80, 0.45))
	draw_circle(Vector2(290.0, 120.0), 50.0 + 10.0 * pulse, Color(1.0, 0.95, 0.6))
	draw_rect(Rect2(0.0, 500.0, W, H - 500.0), Color(0.86, 0.62, 0.36))
	var sway: float = sin(time * PI) * 0.18
	draw_set_transform(Vector2(180.0, 500.0), sway, Vector2(1.0 - 0.06 * pulse, 1.0 + 0.08 * pulse))
	var green: Color = Color(0.25, 0.62, 0.32)
	draw_rect(Rect2(Vector2(-40.0, -260.0), Vector2(80.0, 260.0)), green)
	draw_circle(Vector2(0.0, -260.0), 40.0, green)
	draw_rect(Rect2(Vector2(-100.0, -170.0), Vector2(60.0, 30.0)), green)
	draw_rect(Rect2(Vector2(-100.0, -230.0), Vector2(30.0, 90.0)), green)
	draw_rect(Rect2(Vector2(40.0, -130.0), Vector2(60.0, 30.0)), green)
	draw_rect(Rect2(Vector2(70.0, -200.0), Vector2(30.0, 100.0)), green)
	# Sunglasses.
	for side: float in [-1.0, 1.0]:
		draw_rect(Rect2(Vector2(side * 22.0 - 18.0, -250.0), Vector2(36.0, 22.0)), Color(0.05, 0.05, 0.08))
	draw_line(Vector2(-4.0, -242.0), Vector2(4.0, -242.0), Color(0.05, 0.05, 0.08), 4.0)
	draw_arc(Vector2(0.0, -205.0), 18.0, 0.2, PI - 0.2, 12, Color(0.1, 0.25, 0.12), 4.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for drum: int in range(3):
		var middle: Vector2 = Vector2(70.0 + drum * 110.0, 575.0)
		var hit: float = pulse if drum == int(time / BEAT) % 3 else 0.0
		draw_circle(middle, 36.0 + 8.0 * hit, Color(0.75, 0.2, 0.2))
		draw_circle(middle, 30.0 + 8.0 * hit, Color(0.95, 0.92, 0.85))


func _draw_face(middle: Vector2, grow: float) -> void:
	for side: float in [-1.0, 1.0]:
		draw_circle(middle + Vector2(side * 28.0, -14.0) * grow, 14.0 * grow, Color.WHITE)
		draw_circle(middle + Vector2(side * 28.0 + 4.0 * sin(time * 5.0), -12.0) * grow, 6.0 * grow, Color.BLACK)
	draw_arc(middle + Vector2(0.0, 8.0) * grow, 22.0 * grow, 0.3, PI - 0.3, 16, Color(0.15, 0.1, 0.1), 5.0)


## Five seconds of a silly beat, different for each clip.
func _music() -> AudioStreamWAV:
	var count: int = int(SECONDS * RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 40 + clip
	var melody: Array[float] = [[392.0, 523.3, 659.3, 523.3], [220.0, 261.6, 220.0, 196.0], [587.3, 784.0, 880.0, 698.5]][clampi(clip - 1, 0, 2)]
	for index: int in range(count):
		var t: float = float(index) / RATE
		var in_beat: float = fmod(t, BEAT)
		var kick: float = sin(TAU * (50.0 * in_beat + 70.0 * (1.0 - exp(-in_beat * 30.0)) / 30.0)) * exp(-in_beat * 9.0)
		var off: float = fmod(t + BEAT * 0.5, BEAT)
		var hat: float = rng.randf_range(-1.0, 1.0) * exp(-off * 60.0) * 0.25
		var note: float = melody[int(t / (BEAT * 0.5)) % melody.size()]
		var in_note: float = fmod(t, BEAT * 0.5)
		var bleep: float = signf(sin(TAU * note * t)) * 0.12 * exp(-in_note * 5.0)
		samples[index] = clampf(0.55 * kick + hat + bleep, -1.0, 1.0)
	for edge: int in range(int(0.02 * RATE)):
		samples[count - 1 - edge] *= float(edge) / (0.02 * RATE)
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(count * 2)
	for index: int in range(count):
		bytes.encode_s16(index * 2, int(samples[index] * 30000.0))
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = bytes
	return stream
