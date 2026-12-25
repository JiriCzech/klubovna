class_name PhoneOS
extends Control
## The phone's system on its screen: the status bar, the home screen with the app icons, the home bar
## and the banner of a new message. It owns the message threads (they run while the phone is away).
##
## Input comes from `PhoneDevice`: mouse events are pushed into the screen's viewport (so buttons work
## as usual), keys come through `key()`. Sounds go out through `sound_requested`; the device plays them.

## A sound of the phone: one of `PhoneDevice.SOUNDS`.
signal sound_requested(sound: StringName, volume_db: float)
## A message came while the phone was away: the game shows it and rings.
signal notified(sender: String, words: String)
## Another app came on the screen (&"" = the home screen).
signal app_changed(app_id: StringName)
## The test app asks the game for something (&"turn": start the evening's turn now).
signal test_requested(what: StringName)

## The apps on the home screen, in order.
const APPS: Array[Dictionary] = [
	{"id": &"messages", "label": "Zprávy"},
	{"id": &"snake", "label": "Had"},
	{"id": &"camera", "label": "Foťák"},
	{"id": &"gallery", "label": "Galerie"},
	{"id": &"brainrot", "label": "BrainRot TV"},
	{"id": &"test", "label": "Test"},
]
const START_MINUTES: float = 19.0 * 60.0 + 12.0     # the evening's clock starts at 19:12
const BANNER_SEC: float = 3.5
## The folder inside `photos/` that keeps the photos of earlier evenings.
const PHOTO_ARCHIVE: String = "archiv"
const ICON: float = 76.0
const ICON_TOP: float = 300.0
const WEEKDAYS: PackedStringArray = ["neděle", "pondělí", "úterý", "středa", "čtvrtek", "pátek", "sobota"]
const MONTHS: PackedStringArray = ["ledna", "února", "března", "dubna", "května", "června", "července", "srpna",
		"září", "října", "listopadu", "prosince"]

var messages: MessageThreads = MessageThreads.new()
## The world the camera app looks at, and the node it looks from (the lens at the back of the phone).
var camera_world: World3D = null
var lens: Node3D = null
## What a photo can show, by name (the friends' roles, "stove"): the point of each that has to be in
## view and not hidden. The game fills it in.
var photo_subjects: Dictionary[String, Node3D] = {}
## Bodies the camera sees through when it checks what is hidden (the player's own).
var photo_exclude: Array[RID] = []
## The phone is up in the hand. Away, a new message only sends `notified`.
var awake: bool = false
## Minutes since midnight on the phone's clock.
var minutes: float = START_MINUTES
## Where the phone keeps its files: `phone.json` (scores) and `photos/`. Tests use a folder of their own.
var data_dir: String = "user://"

var _apps: Dictionary[StringName, PhoneApp] = {}
var _icons: Dictionary[StringName, Control] = {}
var _current: PhoneApp = null
var _home: Control = null
var _layer: Control = null
var _status: Control = null
var _nav: Button = null
var _clock: Label = null
var _date: Label = null
var _status_clock: Label = null
var _badge: Label = null
var _banner: Button = null
var _banner_title: Label = null
var _banner_text: Label = null
var _banner_left: float = 0.0
var _banner_thread: String = ""
var _shown_minute: int = -1


## Builds the screen. `names`: the roles of the messages ({"a": …, "b": …, "c": …, "me": …}).
func setup(names: Dictionary[String, String], world: World3D, lens_node: Node3D, content: Dictionary = {}) -> void:
	camera_world = world
	lens = lens_node
	size = PhoneUi.SCREEN
	clip_contents = true
	var problems: PackedStringArray = messages.setup(content if not content.is_empty() else MessageThreads.read_file(), names)
	for problem: String in problems:
		push_warning("phone messages: %s" % problem)
	messages.message_added.connect(_on_message)
	_build_home()
	_layer = Control.new()
	_layer.name = "Apps"
	_layer.position = Vector2(0.0, PhoneUi.STATUS_H)
	_layer.size = Vector2(PhoneUi.SCREEN.x, PhoneUi.SCREEN.y - PhoneUi.STATUS_H - PhoneUi.NAV_H)
	_layer.clip_contents = true
	_layer.visible = false
	add_child(_layer)
	for entry: Dictionary in APPS:
		var made: PhoneApp = _make_app(entry["id"])
		made.name = String(entry["id"]).capitalize().replace(" ", "")
		made.os = self
		made.size = _layer.size
		made.visible = false
		_layer.add_child(made)
		made.build()
		_apps[entry["id"]] = made
	_build_status()
	_build_nav()
	_build_banner()
	_update_clock()
	_update_badge()


## The app on the screen (&"" = the home screen).
func current_app() -> StringName:
	return _current_id()


func app(app_id: StringName) -> PhoneApp:
	return _apps.get(app_id, null)


## The middle of an app's icon on the home screen, in screen pixels (for the tests).
func icon_center(app_id: StringName) -> Vector2:
	return PhoneUi.center_of(_icons[app_id]) if _icons.has(app_id) else Vector2(-1.0, -1.0)


## The middle of the home bar, in screen pixels.
func home_bar_center() -> Vector2:
	return PhoneUi.center_of(_nav)


func open_app(app_id: StringName) -> void:
	if not _apps.has(app_id):
		return
	_close_current()
	_current = _apps[app_id]
	_current.visible = true
	_layer.visible = true
	_home.visible = false
	_status.queue_redraw()
	_nav.queue_redraw()
	_current.opened()
	app_changed.emit(app_id)


func go_home() -> void:
	_close_current()
	_layer.visible = false
	_home.visible = true
	_status.queue_redraw()
	_nav.queue_redraw()
	app_changed.emit(&"")


## Back: inside the app first, then out to the home screen.
func back() -> void:
	if _current == null:
		return
	if not _current.back():
		go_home()


## A key while the phone is up; true when the phone used it. Backspace is back.
func key(keycode: Key) -> bool:
	if keycode == KEY_BACKSPACE:
		back()
		return true
	return _current != null and _current.key(keycode)


## A keyboard event for the app on the screen; true when it was used as typing. Before `key()`.
func type_key(event: InputEventKey) -> bool:
	return _current != null and _current.type_key(event)


## The phone wakes up (in the hand) or goes to sleep (away). Asleep, the app on the screen is closed
## (video stops, the camera stops rendering) and opens again on waking.
func set_awake(value: bool) -> void:
	if awake == value:
		return
	awake = value
	if _current != null:
		if awake:
			_current.opened()
		else:
			_current.closed()


func tick(delta: float) -> void:
	minutes += delta / 60.0
	_update_clock()
	messages.tick(delta)
	for app_id: StringName in _apps:
		_apps[app_id].tick(delta)
	if _banner.visible:
		_banner_left -= delta
		_banner.modulate.a = clampf(_banner_left * 3.0, 0.0, 1.0)
		if _banner_left <= 0.0:
			_banner.visible = false


## The test app's button: passes the wish on to the game.
func ask_test(what: StringName) -> void:
	test_requested.emit(what)


func play(sound: StringName, volume_db: float = 0.0) -> void:
	sound_requested.emit(sound, volume_db)


## Sends a photo into a message thread and shows that thread. False when it could not be sent.
func send_photo(thread_id: String, path: String) -> bool:
	if not messages.send_photo(thread_id, path, CameraApp.subjects_of(path)):
		return false
	play(&"phone_tap")
	open_app(&"messages")
	(app(&"messages") as MessagesApp).show_thread(thread_id)
	return true


## The folder of the photos (ends with a slash).
func photos_dir() -> String:
	return data_dir.path_join("photos") + "/"


## A new evening starts with an empty gallery: the photos of earlier evenings move to `photos/archiv/` (nothing is
## deleted; the gallery lists only the files right in `photos/`). Returns how many were moved.
func archive_photos() -> int:
	var folder: String = photos_dir()
	if not DirAccess.dir_exists_absolute(folder):
		return 0
	var moved: int = 0
	var archive: String = folder.path_join(PHOTO_ARCHIVE)
	for file: String in DirAccess.get_files_at(folder):
		if file.get_extension().to_lower() != "png":
			continue
		DirAccess.make_dir_recursive_absolute(archive)
		if DirAccess.rename_absolute(folder.path_join(file), archive.path_join(file)) == OK:
			moved += 1
	return moved


## A value from the phone's data file (`phone.json` in `data_dir`).
func load_value(key_name: String, fallback: Variant) -> Variant:
	return _read_data().get(key_name, fallback)


func save_value(key_name: String, value: Variant) -> void:
	var data: Dictionary = _read_data()
	data[key_name] = value
	DirAccess.make_dir_recursive_absolute(data_dir)
	var file: FileAccess = FileAccess.open(data_dir.path_join("phone.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "  "))


func _read_data() -> Dictionary:
	var path: String = data_dir.path_join("phone.json")
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## "19:12" on the phone's clock.
func clock_text() -> String:
	var whole: int = floori(minutes)
	return "%d:%02d" % [floori(whole / 60.0) % 24, whole % 60]


func _current_id() -> StringName:
	for app_id: StringName in _apps:
		if _apps[app_id] == _current:
			return app_id
	return &""


func _close_current() -> void:
	if _current != null:
		_current.closed()
		_current.visible = false
		_current = null


func _make_app(app_id: StringName) -> PhoneApp:
	match app_id:
		&"messages":
			return MessagesApp.new()
		&"snake":
			return SnakeApp.new()
		&"camera":
			return CameraApp.new()
		&"gallery":
			return GalleryApp.new()
		&"test":
			return TestApp.new()
		_:
			return BrainrotApp.new()


# --------------------------------------------------------------------------------------------
# Messages: banner, badge
# --------------------------------------------------------------------------------------------

func _on_message(thread_id: String, message: Dictionary) -> void:
	_update_badge()
	if bool(message["mine"]):
		return
	var looking: bool = awake and _current == _apps[&"messages"] and messages.viewing == thread_id
	if looking:
		play(&"phone_tap", -6.0)
		return
	if not awake:
		notified.emit(String(message["name"]), String(message["text"]))
		return
	play(&"phone_ding")
	_banner_thread = thread_id
	_banner_title.text = String(message["name"]) if messages.members(thread_id).size() <= 1 and thread_id != MessageThreads.SHARED_THREAD \
			else "%s · %s" % [messages.title(thread_id), message["name"]]
	_banner_text.text = String(message["text"])
	_banner_left = BANNER_SEC
	_banner.modulate.a = 1.0
	_banner.visible = true


func _update_badge() -> void:
	if _badge == null:
		return
	var count: int = messages.unread_total()
	_badge.text = str(count)
	_badge.visible = count > 0


func _open_banner() -> void:
	_banner.visible = false
	open_app(&"messages")
	(_apps[&"messages"] as MessagesApp).show_thread(_banner_thread)


# --------------------------------------------------------------------------------------------
# Building the screen
# --------------------------------------------------------------------------------------------

func _draw() -> void:
	# Wallpaper: a dusk gradient with soft lamp lights.
	var top: Color = Color(0.10, 0.20, 0.27)
	var low: Color = Color(0.78, 0.45, 0.22)
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y)]),
			PackedColorArray([top, top, low, low]))
	for spot: Array in [[Vector2(70.0, 640.0), 120.0, 0.10], [Vector2(360.0, 520.0), 90.0, 0.08], [Vector2(250.0, 790.0), 150.0, 0.07],
			[Vector2(330.0, 150.0), 70.0, 0.06]]:
		draw_circle(spot[0], spot[1], Color(1.0, 0.85, 0.6, spot[2]), true, -1.0, true)


func _build_home() -> void:
	_home = Control.new()
	_home.name = "Home"
	_home.size = PhoneUi.SCREEN
	add_child(_home)
	_clock = PhoneUi.label("", 78, PhoneUi.COL_TEXT_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	_clock.position = Vector2(0.0, 92.0)
	_clock.size = Vector2(PhoneUi.SCREEN.x, 96.0)
	_home.add_child(_clock)
	_date = PhoneUi.label("", 22, Color(1.0, 1.0, 1.0, 0.85), HORIZONTAL_ALIGNMENT_CENTER)
	_date.position = Vector2(0.0, 188.0)
	_date.size = Vector2(PhoneUi.SCREEN.x, 30.0)
	_home.add_child(_date)
	var columns: int = 4
	var cell: float = PhoneUi.SCREEN.x / columns
	for index: int in range(APPS.size()):
		var entry: Dictionary = APPS[index]
		var app_id: StringName = entry["id"]
		var column: int = index % columns
		var row: int = floori(float(index) / columns)
		var tile: Button = Button.new()
		tile.name = "Icon_%s" % app_id
		tile.flat = true
		tile.focus_mode = Control.FOCUS_NONE
		tile.size = Vector2(cell, ICON + 40.0)
		tile.position = Vector2(column * cell, ICON_TOP + row * (ICON + 52.0))
		tile.pressed.connect(open_app.bind(app_id))
		_home.add_child(tile)
		var icon: Control = Control.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.size = Vector2(ICON, ICON)
		icon.position = Vector2((cell - ICON) * 0.5, 0.0)
		icon.draw.connect(_draw_icon.bind(icon, app_id))
		tile.add_child(icon)
		var caption: Label = PhoneUi.label(String(entry["label"]), 16, PhoneUi.COL_TEXT_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
		caption.position = Vector2(0.0, ICON + 6.0)
		caption.size = Vector2(cell, 24.0)
		caption.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.5))
		caption.add_theme_constant_override("shadow_offset_y", 1)
		tile.add_child(caption)
		_icons[app_id] = icon
		if app_id == &"messages":
			_badge = PhoneUi.label("", 15, PhoneUi.COL_TEXT_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
			_badge.add_theme_stylebox_override("normal", PhoneUi.box(Color(0.86, 0.22, 0.20), 12.0, 7.0, 1.0))
			_badge.position = icon.position + Vector2(ICON - 18.0, -8.0)
			_badge.custom_minimum_size = Vector2(26.0, 24.0)
			tile.add_child(_badge)


func _build_status() -> void:
	_status = Control.new()
	_status.name = "Status"
	_status.size = Vector2(PhoneUi.SCREEN.x, PhoneUi.STATUS_H)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_status)
	_status.draw.connect(func() -> void:
		if _current != null:
			_status.draw_rect(Rect2(Vector2.ZERO, _status.size), Color(0.0, 0.0, 0.0))
		# Signal bars and the battery, drawn.
		var right: float = _status.size.x - 18.0
		var battery: Rect2 = Rect2(Vector2(right - 30.0, 11.0), Vector2(26.0, 13.0))
		_status.draw_rect(battery, PhoneUi.COL_TEXT_LIGHT, false, 1.6)
		_status.draw_rect(Rect2(battery.position + Vector2(2.5, 2.5), Vector2(battery.size.x * 0.72 - 5.0, battery.size.y - 5.0)), PhoneUi.COL_TEXT_LIGHT)
		_status.draw_rect(Rect2(Vector2(battery.end.x + 1.0, 15.0), Vector2(2.5, 5.0)), PhoneUi.COL_TEXT_LIGHT)
		for bar: int in range(4):
			var height: float = 4.0 + bar * 3.0
			_status.draw_rect(Rect2(Vector2(right - 66.0 + bar * 6.0, 24.0 - height), Vector2(4.0, height)), PhoneUi.COL_TEXT_LIGHT))
	_status_clock = PhoneUi.label("", 17, PhoneUi.COL_TEXT_LIGHT)
	_status_clock.position = Vector2(22.0, 0.0)
	_status_clock.size = Vector2(80.0, PhoneUi.STATUS_H)
	_status_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.add_child(_status_clock)


func _build_nav() -> void:
	_nav = Button.new()
	_nav.name = "HomeBar"
	_nav.flat = true
	_nav.focus_mode = Control.FOCUS_NONE
	_nav.position = Vector2(0.0, PhoneUi.SCREEN.y - PhoneUi.NAV_H)
	_nav.size = Vector2(PhoneUi.SCREEN.x, PhoneUi.NAV_H)
	_nav.pressed.connect(go_home)
	add_child(_nav)
	_nav.draw.connect(func() -> void:
		if _current != null:
			_nav.draw_rect(Rect2(Vector2.ZERO, _nav.size), Color(0.0, 0.0, 0.0))
		var pill: Rect2 = Rect2(Vector2(_nav.size.x * 0.5 - 60.0, _nav.size.y * 0.5 - 2.5), Vector2(120.0, 5.0))
		_nav.draw_style_box(PhoneUi.box(Color(1.0, 1.0, 1.0, 0.85), 3.0), pill))


func _build_banner() -> void:
	_banner = Button.new()
	_banner.name = "Banner"
	_banner.focus_mode = Control.FOCUS_NONE
	_banner.position = Vector2(10.0, PhoneUi.STATUS_H + 6.0)
	_banner.size = Vector2(PhoneUi.SCREEN.x - 20.0, 76.0)
	for state: String in ["normal", "hover", "pressed"]:
		_banner.add_theme_stylebox_override(state, PhoneUi.box(Color(0.98, 0.98, 0.97, 0.97), 16.0))
	_banner.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_banner.pressed.connect(_open_banner)
	_banner.visible = false
	add_child(_banner)
	_banner_title = PhoneUi.label("", 18, PhoneUi.COL_TEXT)
	_banner_title.position = Vector2(16.0, 9.0)
	_banner_title.size = Vector2(_banner.size.x - 32.0, 26.0)
	_banner_title.clip_text = true
	_banner.add_child(_banner_title)
	_banner_text = PhoneUi.label("", 17, PhoneUi.COL_TEXT_DIM)
	_banner_text.position = Vector2(16.0, 38.0)
	_banner_text.size = Vector2(_banner.size.x - 32.0, 26.0)
	_banner_text.clip_text = true
	_banner_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_banner.add_child(_banner_text)


func _update_clock() -> void:
	var minute: int = floori(minutes)
	if minute == _shown_minute:
		return
	_shown_minute = minute
	var shown: String = clock_text()
	_clock.text = shown
	_status_clock.text = shown
	var today: Dictionary = Time.get_date_dict_from_system()
	_date.text = "%s %d. %s" % [WEEKDAYS[int(today["weekday"])], int(today["day"]), MONTHS[int(today["month"]) - 1]]


## The app icons, drawn in code: a rounded tile and a simple sign.
func _draw_icon(canvas: Control, app_id: StringName) -> void:
	var tile: Rect2 = Rect2(Vector2.ZERO, Vector2(ICON, ICON))
	var middle: Vector2 = tile.get_center()
	match app_id:
		&"messages":
			canvas.draw_style_box(PhoneUi.box(Color(0.18, 0.64, 0.42), 20.0), tile)
			canvas.draw_style_box(PhoneUi.box(Color.WHITE, 16.0), Rect2(Vector2(15.0, 18.0), Vector2(46.0, 34.0)))
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(24.0, 48.0), Vector2(36.0, 50.0), Vector2(20.0, 60.0)]), Color.WHITE)
		&"snake":
			canvas.draw_style_box(PhoneUi.box(Color(0.12, 0.17, 0.11), 20.0), tile)
			canvas.draw_polyline(PackedVector2Array([Vector2(16.0, 56.0), Vector2(16.0, 40.0), Vector2(38.0, 40.0), Vector2(38.0, 24.0),
					Vector2(58.0, 24.0)]), Color(0.62, 0.92, 0.30), 9.0)
			canvas.draw_circle(Vector2(58.0, 24.0), 6.5, Color(0.74, 1.0, 0.40))
			canvas.draw_circle(Vector2(58.0, 54.0), 5.0, Color(0.95, 0.32, 0.25))
		&"camera":
			canvas.draw_style_box(PhoneUi.box(Color(0.20, 0.21, 0.23), 20.0), tile)
			canvas.draw_style_box(PhoneUi.box(Color(0.88, 0.88, 0.86), 8.0), Rect2(Vector2(12.0, 24.0), Vector2(52.0, 36.0)))
			canvas.draw_rect(Rect2(Vector2(26.0, 18.0), Vector2(16.0, 8.0)), Color(0.88, 0.88, 0.86))
			canvas.draw_circle(middle + Vector2(0.0, 4.0), 12.0, Color(0.14, 0.15, 0.17), true, -1.0, true)
			canvas.draw_circle(middle + Vector2(0.0, 4.0), 6.0, Color(0.35, 0.50, 0.66), true, -1.0, true)
		&"gallery":
			canvas.draw_style_box(PhoneUi.box(Color(0.52, 0.74, 0.92), 20.0), tile)
			canvas.draw_circle(Vector2(52.0, 24.0), 8.0, Color(1.0, 0.86, 0.35), true, -1.0, true)
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(8.0, 62.0), Vector2(30.0, 32.0), Vector2(46.0, 52.0), Vector2(54.0, 42.0),
					Vector2(68.0, 62.0)]), Color(0.24, 0.52, 0.34))
		&"test":
			canvas.draw_style_box(PhoneUi.box(Color(0.30, 0.31, 0.36), 20.0), tile)
			canvas.draw_arc(middle, 17.0, 0.0, TAU, 28, Color(0.92, 0.92, 0.94), 7.0, true)
			canvas.draw_circle(middle, 5.0, Color(0.92, 0.92, 0.94), true, -1.0, true)
		_:
			canvas.draw_style_box(PhoneUi.box(Color(0.86, 0.22, 0.52), 20.0), tile)
			canvas.draw_colored_polygon(PackedVector2Array([Vector2(ICON, 0.0), Vector2(ICON, ICON), Vector2(0.0, ICON)]), Color(0.98, 0.56, 0.18, 0.75))
			canvas.draw_colored_polygon(PackedVector2Array([middle + Vector2(-10.0, -14.0), middle + Vector2(16.0, 0.0), middle + Vector2(-10.0, 14.0)]),
					Color.WHITE)
