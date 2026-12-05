class_name BrainrotApp
extends PhoneApp
## BrainRot TV: a vertical feed of short looping videos (`BrainrotFeed`). The wheel, the arrow keys or
## a drag go to the next or the previous clip; the heart likes it. The video covers the whole screen
## (a 9:16 clip is cut a little at the sides).

const VIDEO_ASPECT: float = 9.0 / 16.0
const DRAG_STEP: float = 70.0            # px of a drag that move to the next clip
const VOLUME_DB: float = -6.0

var feed: BrainrotFeed = BrainrotFeed.new()
## Clips started since the game began (for the test).
var clips_started: int = 0

var _frame: Control = null
var _video: VideoStreamPlayer = null
var _channel: Label = null
var _title: Label = null
var _likes: Label = null
var _heart: Button = null
var _empty: Label = null
var _drag_from: float = NAN


func build() -> void:
	var page: ColorRect = ColorRect.new()
	page.color = Color(0.0, 0.0, 0.0)
	page.size = size
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(page)
	var problems: PackedStringArray = feed.load_feed()
	for problem: String in problems:
		push_warning("BrainRot TV feed: %s" % problem)
	_frame = Control.new()
	_frame.name = "Frame"
	_frame.size = size
	_frame.clip_contents = true
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	_video = VideoStreamPlayer.new()
	_video.name = "Video"
	_video.expand = true
	_video.loop = true
	_video.volume_db = VOLUME_DB
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var width: float = size.y * VIDEO_ASPECT
	_video.size = Vector2(width, size.y)
	_video.position = Vector2((size.x - width) * 0.5, 0.0)
	_frame.add_child(_video)
	var shade: Control = Control.new()
	shade.size = size
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.draw.connect(func() -> void:
		var clear: Color = Color(0.0, 0.0, 0.0, 0.0)
		var dark: Color = Color(0.0, 0.0, 0.0, 0.6)
		var from_y: float = size.y - 220.0
		shade.draw_polygon(PackedVector2Array([Vector2(0.0, from_y), Vector2(size.x, from_y), Vector2(size.x, size.y), Vector2(0.0, size.y)]),
				PackedColorArray([clear, clear, dark, dark])))
	add_child(shade)
	_channel = PhoneUi.label("", 19, PhoneUi.COL_TEXT_LIGHT)
	_channel.position = Vector2(18.0, size.y - 108.0)
	_channel.size = Vector2(size.x - 110.0, 28.0)
	add_child(_channel)
	_title = PhoneUi.label("", 17, Color(1.0, 1.0, 1.0, 0.9))
	_title.position = Vector2(18.0, size.y - 76.0)
	_title.size = Vector2(size.x - 110.0, 60.0)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_title)
	_heart = Button.new()
	_heart.name = "Heart"
	_heart.flat = true
	_heart.focus_mode = Control.FOCUS_NONE
	_heart.size = Vector2(64.0, 60.0)
	_heart.position = Vector2(size.x - 80.0, size.y - 170.0)
	_heart.pressed.connect(like)
	_heart.draw.connect(_draw_heart)
	add_child(_heart)
	_likes = PhoneUi.label("", 16, PhoneUi.COL_TEXT_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	_likes.position = Vector2(size.x - 92.0, size.y - 110.0)
	_likes.size = Vector2(88.0, 24.0)
	add_child(_likes)
	_empty = PhoneUi.label("Zatím tu nic není.", 20, Color(1.0, 1.0, 1.0, 0.8), HORIZONTAL_ALIGNMENT_CENTER)
	_empty.position = Vector2(0.0, size.y * 0.45)
	_empty.size = Vector2(size.x, 30.0)
	add_child(_empty)
	# The title bar lies over the video: no background, no line.
	var bar: Panel = PhoneUi.header("BrainRot TV", os.go_home, true)
	bar.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	for child: Node in bar.get_children():
		if child is ColorRect:
			(child as ColorRect).visible = false
		elif child is Label:
			(child as Label).add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
			(child as Label).add_theme_constant_override("shadow_offset_y", 1)
	add_child(bar)
	_show_current(false)
	mouse_filter = Control.MOUSE_FILTER_STOP


func opened() -> void:
	_show_current(true)


func closed() -> void:
	_video.stop()


func key(keycode: Key) -> bool:
	match keycode:
		KEY_DOWN, KEY_S, KEY_PAGEDOWN:
			next(1)
		KEY_UP, KEY_W, KEY_PAGEUP:
			next(-1)
		KEY_SPACE:
			_video.paused = not _video.paused
		KEY_L, KEY_ENTER, KEY_KP_ENTER:
			like()
		_:
			return false
	return true


## The next (1) or previous (-1) clip.
func next(step: int) -> void:
	if not feed.move(step):
		return
	_show_current(true)
	_frame.position.y = 60.0 * signf(step)
	create_tween().tween_property(_frame, "position:y", 0.0, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func like() -> void:
	if feed.is_empty():
		return
	feed.toggle_like()
	os.play(&"phone_tap")
	_update_labels()


func is_playing() -> bool:
	return _video.is_playing() and not _video.paused


func stream_position() -> float:
	return _video.stream_position


func video_texture() -> Texture2D:
	return _video.get_video_texture()


## The middle of the heart, in screen pixels (for the tests).
func heart_center() -> Vector2:
	return PhoneUi.center_of(_heart)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			next(1)
			accept_event()
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			next(-1)
			accept_event()
		elif button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				_drag_from = button.position.y
			elif not is_nan(_drag_from):
				var moved: float = button.position.y - _drag_from
				_drag_from = NAN
				if absf(moved) >= DRAG_STEP:
					next(-1 if moved > 0.0 else 1)
			accept_event()


func _show_current(play_it: bool) -> void:
	var clip: Dictionary = feed.current()
	_empty.visible = clip.is_empty()
	_heart.visible = not clip.is_empty()
	_likes.visible = not clip.is_empty()
	if clip.is_empty():
		_video.stop()
		_video.stream = null
		_update_labels()
		return
	var stream: VideoStream = load(String(clip["path"])) as VideoStream
	if stream == null:
		push_warning("BrainRot TV: cannot load %s" % clip["path"])
		return
	_video.stream = stream
	if play_it:
		_video.paused = false
		_video.play()
		clips_started += 1
	_update_labels()


func _update_labels() -> void:
	var clip: Dictionary = feed.current()
	_channel.text = "@" + String(clip.get("channel", "")) if not clip.is_empty() else ""
	_title.text = String(clip.get("title", ""))
	_likes.text = BrainrotFeed.short_count(int(clip.get("likes", 0)))
	_heart.queue_redraw()


func _draw_heart() -> void:
	var liked: bool = bool(feed.current().get("liked", false))
	var middle: Vector2 = _heart.size * 0.5 + Vector2(0.0, 2.0)
	var points: PackedVector2Array = PackedVector2Array()
	for step: int in range(48):
		var turn: float = TAU * step / 48.0
		# The heart curve, scaled to about 40 px.
		var x: float = 16.0 * pow(sin(turn), 3.0)
		var y: float = -(13.0 * cos(turn) - 5.0 * cos(2.0 * turn) - 2.0 * cos(3.0 * turn) - cos(4.0 * turn))
		points.append(middle + Vector2(x, y) * 1.25)
	if liked:
		_heart.draw_colored_polygon(points, Color(0.96, 0.25, 0.36))
	else:
		points.append(points[0])
		_heart.draw_polyline(points, Color.WHITE, 3.0, true)
