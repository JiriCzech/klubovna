class_name WoknaOs
extends Control
## The clubhouse PC's screen (800 × 600 px, drawn in code): "Wokna XP", a parody of an old desktop
## system with names of its own. It boots (BIOS text, logo, welcome), shows a desktop with icons, windows,
## a taskbar and a start menu, runs a few toy programs (notepad, paint, documents, a browser without a
## connection), and after a while of work it crashes to a blue screen as a joke; any key boots it again.
##
## Input comes from `RetroPc` as calls: `move_cursor(relative)`, `mouse_button(pressed)`,
## `key_input(keycode, unicode)`. The tests drive it the same way (`click_at`, `double_click_at`).
## Texts live in `WoknaContent`.

signal sound_requested(sound: StringName)
## The disk works for `seconds` (the tower's HDD light flickers).
signal disk_busy(seconds: float)
## "Vypnout počítač" finished: the machine switches itself off.
signal shut_down

enum Phase {OFF, BIOS, LOGO, WELCOME, DESKTOP, SHUTDOWN, BSOD}

const SIZE: Vector2i = Vector2i(800, 600)
const BIOS_LINE_SEC: float = 0.30
const BIOS_SEC: float = 4.6
const LOGO_SEC: float = 4.4
const WELCOME_SEC: float = 2.4
const SHUTDOWN_SEC: float = 2.6
## How long the blue screen stays before a key restarts it.
const BSOD_MIN_SEC: float = 1.2
const BSOD_DUMP_SEC: float = 3.5
## Seconds of work on the desktop before the crash (picked at every boot); clicks and keys count extra.
const CRASH_AFTER: Vector2 = Vector2(45.0, 75.0)
const CLICK_WORK: float = 1.0
const KEY_WORK: float = 0.35
const DOUBLE_CLICK_SEC: float = 0.45
const INTERNET_DIAL_SEC: float = 2.2
const BUSY_SEC: float = 0.6
const NOTE_LIMIT: int = 1500
const STROKE_LIMIT: int = 4000

const TASKBAR_H: float = 30.0
const TITLE_H: float = 26.0
const FRAME: float = 4.0
const ICON_ORIGIN: Vector2 = Vector2(10.0, 12.0)
const ICON_CELL: Vector2 = Vector2(84.0, 78.0)
const START_MENU_SIZE: Vector2 = Vector2(260.0, 330.0)

const COL_FACE: Color = Color(0.925, 0.914, 0.847)
const COL_FACE_DARK: Color = Color(0.67, 0.66, 0.60)
const COL_TEXT: Color = Color(0.0, 0.0, 0.0)
const COL_SELECT: Color = Color(0.19, 0.42, 0.77)
const COL_FRAME: Color = Color(0.0, 0.33, 0.89)
const COL_FRAME_IDLE: Color = Color(0.48, 0.59, 0.87)
const COL_TITLE_TOP: Color = Color(0.24, 0.58, 1.0)
const COL_TITLE_MID: Color = Color(0.04, 0.39, 0.93)
const COL_TITLE_LOW: Color = Color(0.0, 0.29, 0.80)
const COL_IDLE_TOP: Color = Color(0.62, 0.72, 0.95)
const COL_IDLE_LOW: Color = Color(0.48, 0.60, 0.89)
const COL_TASKBAR: Color = Color(0.14, 0.37, 0.86)
const COL_TASKBAR_TOP: Color = Color(0.35, 0.61, 0.97)
const COL_TRAY: Color = Color(0.06, 0.55, 0.93)
const COL_START: Color = Color(0.24, 0.60, 0.24)
const COL_BSOD: Color = Color(0.0, 0.0, 0.66)
const PAINT_COLORS: Array[Color] = [
	Color(0.0, 0.0, 0.0), Color(0.5, 0.5, 0.5), Color(1.0, 1.0, 1.0), Color(0.86, 0.10, 0.10),
	Color(1.0, 0.55, 0.0), Color(1.0, 0.86, 0.0), Color(0.12, 0.62, 0.15), Color(0.0, 0.70, 0.75),
	Color(0.10, 0.25, 0.85), Color(0.50, 0.15, 0.70), Color(0.95, 0.45, 0.70), Color(0.50, 0.30, 0.12),
]

var phase: Phase = Phase.OFF
## The virtual mouse pointer (pixels on the screen).
var cursor: Vector2 = Vector2(SIZE) * 0.5
## Open windows, back to front: {id, app, rect, min, selected, opened, dialed}.
var windows: Array[Dictionary] = []
var start_open: bool = false
var selected_icon: int = -1
## Work done on the desktop since the boot, and how much makes it crash.
var work_time: float = 0.0
var crash_after: float = 60.0
## Tests: a fixed crash time instead of a random one (-1 = random).
var crash_override: float = -1.0
var note_text: String = ""
var note_title: String = ""
## Paint strokes in canvas pixels: {a, b, color}.
var strokes: Array[Dictionary] = []
var paint_color: int = 0
## Finished boots and crashes since the scene started (tests).
var boots: int = 0
var crashes: int = 0

var _phase_time: float = 0.0
var _clock: float = 0.0
var _button_down: bool = false
var _drag: Dictionary = {}
var _drag_offset: Vector2 = Vector2.ZERO
var _painting: bool = false
var _paint_last: Vector2 = Vector2.ZERO
var _last_click_target: String = ""
var _last_click_time: float = -10.0
var _busy_left: float = 0.0
var _next_id: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _font: Font = null
var _bold: Font = null
var _italic: Font = null
var _mono: Font = null
var _window_box: StyleBoxFlat = null
var _button_box: StyleBoxFlat = null


func _init() -> void:
	_rng.randomize()


func _ready() -> void:
	size = Vector2(SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = _system_font(["Tahoma", "Segoe UI", "Arial"], 400, false)
	_bold = _system_font(["Tahoma", "Segoe UI", "Arial"], 700, false)
	_italic = _system_font(["Trebuchet MS", "Tahoma", "Arial"], 700, true)
	_mono = _system_font(["Lucida Console", "Consolas", "Courier New"], 400, false)
	_window_box = StyleBoxFlat.new()
	_window_box.set_corner_radius(CORNER_TOP_LEFT, 8)
	_window_box.set_corner_radius(CORNER_TOP_RIGHT, 8)
	_button_box = StyleBoxFlat.new()
	_button_box.set_corner_radius_all(3)
	_button_box.set_border_width_all(1)
	_button_box.border_color = Color(1.0, 1.0, 1.0)


# --------------------------------------------------------------------------------------------
# Power and time
# --------------------------------------------------------------------------------------------

func power_on() -> void:
	_reset_session()
	_set_phase(Phase.BIOS)
	disk_busy.emit(BIOS_SEC * 0.7)


func power_off() -> void:
	_reset_session()
	_set_phase(Phase.OFF)
	queue_redraw()


func is_on() -> bool:
	return phase != Phase.OFF


func is_desktop() -> bool:
	return phase == Phase.DESKTOP


## Every frame while the machine is on; `working` = the player sits at it (only that time leads to the crash).
func tick(delta: float, working: bool) -> void:
	if phase == Phase.OFF:
		return
	_clock += delta
	_phase_time += delta
	_busy_left = maxf(_busy_left - delta, 0.0)
	match phase:
		Phase.BIOS:
			if _phase_time >= BIOS_SEC:
				_set_phase(Phase.LOGO)
				disk_busy.emit(LOGO_SEC * 0.8)
		Phase.LOGO:
			if _phase_time >= LOGO_SEC:
				_set_phase(Phase.WELCOME)
				sound_requested.emit(&"pc_chime")
		Phase.WELCOME:
			if _phase_time >= WELCOME_SEC:
				_set_phase(Phase.DESKTOP)
				boots += 1
		Phase.DESKTOP:
			for window: Dictionary in windows:
				if String(window["app"]) == "internet" and not bool(window["dialed"]) and _clock - float(window["opened"]) >= INTERNET_DIAL_SEC:
					window["dialed"] = true
					sound_requested.emit(&"pc_error")
			if working:
				_add_work(delta)
		Phase.SHUTDOWN:
			if _phase_time >= SHUTDOWN_SEC:
				power_off()
				shut_down.emit()
				return
	queue_redraw()


## What the player can do now, for the prompt line.
func hint() -> String:
	match phase:
		Phase.DESKTOP:
			return "[Myš] Ukazatel    [Levé tlačítko] Klik"
		Phase.BSOD:
			return "[Libovolná klávesa] Restart" if _phase_time >= BSOD_MIN_SEC else ""
		_:
			return ""


# --------------------------------------------------------------------------------------------
# Input
# --------------------------------------------------------------------------------------------

func move_cursor(relative: Vector2) -> void:
	cursor = (cursor + relative).clamp(Vector2.ZERO, Vector2(SIZE) - Vector2.ONE)
	if not _drag.is_empty():
		var rect: Rect2 = _drag["rect"]
		rect.position = _clamp_window_position(cursor - _drag_offset, rect.size)
		_drag["rect"] = rect
	elif _painting:
		_paint_to(cursor)


func mouse_button(pressed: bool) -> void:
	if pressed == _button_down:
		return
	_button_down = pressed
	if not pressed:
		_drag = {}
		_painting = false
		return
	if phase == Phase.BSOD:
		if _phase_time >= BSOD_MIN_SEC:
			_reboot()
		return
	if phase != Phase.DESKTOP:
		return
	sound_requested.emit(&"pc_click")
	_add_work(CLICK_WORK)
	if phase == Phase.DESKTOP:
		_click(cursor)


## A key pressed while the player sits at the PC (Esc never comes here: it leaves the PC).
func key_input(keycode: int, unicode: int) -> void:
	if phase == Phase.BSOD:
		if _phase_time >= BSOD_MIN_SEC:
			_reboot()
		return
	if phase != Phase.DESKTOP:
		return
	_add_work(KEY_WORK)
	if phase != Phase.DESKTOP:
		return
	var top: Dictionary = focused_window()
	if not top.is_empty() and String(top["app"]) == "notepad":
		match keycode:
			KEY_BACKSPACE:
				note_text = note_text.left(-1)
			KEY_ENTER, KEY_KP_ENTER:
				_type("\n")
			KEY_TAB:
				_type("    ")
			_:
				if unicode >= 32:
					_type(String.chr(unicode))
		return
	if keycode in [KEY_ENTER, KEY_KP_ENTER] and selected_icon >= 0:
		open_app(String(WoknaContent.ICONS[selected_icon]["app"]))


## Tests and the autotest: a click (press and release) at a pixel.
func click_at(pixel: Vector2) -> void:
	move_cursor(pixel - cursor)
	mouse_button(true)
	mouse_button(false)


func double_click_at(pixel: Vector2) -> void:
	click_at(pixel)
	click_at(pixel)


## Tests: a drag with the left button from `from` to `to` in `steps` moves.
func drag(from: Vector2, to: Vector2, steps: int = 8) -> void:
	move_cursor(from - cursor)
	mouse_button(true)
	for step: int in range(1, steps + 1):
		move_cursor(from.lerp(to, float(step) / float(steps)) - cursor)
	mouse_button(false)


# --------------------------------------------------------------------------------------------
# Windows and programs
# --------------------------------------------------------------------------------------------

func open_app(app: String, document: int = -1) -> void:
	if not WoknaContent.APPS.has(app):
		return
	selected_icon = -1
	start_open = false
	var existing: Dictionary = window_of(app)
	if app == "notepad":
		if document >= 0 and document < WoknaContent.DOCUMENTS.size():
			note_text = String(WoknaContent.DOCUMENTS[document]["text"])
			note_title = String(WoknaContent.DOCUMENTS[document]["name"])
		elif existing.is_empty():
			note_text = ""
			note_title = ""
	if not existing.is_empty():
		existing["min"] = false
		_raise(existing)
		return
	var info: Dictionary = WoknaContent.APPS[app]
	var window_size: Vector2 = Vector2(float(info["size"][0]), float(info["size"][1]))
	var cascade: float = float((_next_id - 1) % 6)
	var at: Vector2 = Vector2(120.0 + 30.0 * cascade, 36.0 + 24.0 * cascade)
	windows.append({"id": _next_id, "app": app, "rect": Rect2(_clamp_window_position(at, window_size), window_size), "min": false,
			"selected": -1, "opened": _clock, "dialed": false})
	_next_id += 1
	_busy_left = BUSY_SEC
	disk_busy.emit(BUSY_SEC)


func window_of(app: String) -> Dictionary:
	for window: Dictionary in windows:
		if String(window["app"]) == app:
			return window
	return {}


## The window in front (not minimised), or {}.
func focused_window() -> Dictionary:
	for index: int in range(windows.size() - 1, -1, -1):
		if not bool(windows[index]["min"]):
			return windows[index]
	return {}


func window_title(window: Dictionary) -> String:
	var app: String = window["app"]
	var title: String = String(WoknaContent.APPS[app]["title"])
	if app == "notepad":
		return "%s – %s" % [note_title if not note_title.is_empty() else WoknaContent.UNTITLED, title]
	if app == "paint":
		return "%s – %s" % [WoknaContent.UNTITLED, title]
	return title


func icon_center(app: String) -> Vector2:
	for index: int in range(WoknaContent.ICONS.size()):
		if String(WoknaContent.ICONS[index]["app"]) == app:
			return _icon_rect(index).get_center() + Vector2(0.0, -12.0)
	return Vector2(-1.0, -1.0)


func start_button_center() -> Vector2:
	return _start_button_rect().get_center()


func start_item_center(app: String) -> Vector2:
	for index: int in range(WoknaContent.START_ITEMS.size()):
		if String(WoknaContent.START_ITEMS[index]["app"]) == app:
			return _start_item_rect(index).get_center()
	return Vector2(-1.0, -1.0)


func shutdown_button_center() -> Vector2:
	return _shutdown_rect().get_center()


func title_center(window: Dictionary) -> Vector2:
	var rect: Rect2 = window["rect"]
	return rect.position + Vector2(rect.size.x * 0.4, TITLE_H * 0.5)


func close_button_center(window: Dictionary) -> Vector2:
	return _close_rect(window["rect"]).get_center()


func minimize_button_center(window: Dictionary) -> Vector2:
	return _min_rect(window["rect"]).get_center()


func item_center(window: Dictionary, index: int) -> Vector2:
	return _item_rect(_client_rect(window["rect"]), index).get_center()


func paint_canvas(window: Dictionary) -> Rect2:
	var client: Rect2 = _content_rect(window)
	return Rect2(client.position + Vector2(4.0, 4.0), client.size - Vector2(8.0, 40.0))


func paint_swatch_center(window: Dictionary, index: int) -> Vector2:
	return _swatch_rect(window, index).get_center()


func task_button_center(window: Dictionary) -> Vector2:
	var ordered: Array[Dictionary] = _taskbar_windows()
	for index: int in range(ordered.size()):
		if is_same(ordered[index], window):
			return _task_rect(index).get_center()
	return Vector2(-1.0, -1.0)


# --------------------------------------------------------------------------------------------

func _set_phase(next: Phase) -> void:
	phase = next
	_phase_time = 0.0


func _reset_session() -> void:
	windows.clear()
	start_open = false
	selected_icon = -1
	work_time = 0.0
	crash_after = crash_override if crash_override >= 0.0 else _rng.randf_range(CRASH_AFTER.x, CRASH_AFTER.y)
	note_text = ""
	note_title = ""
	strokes.clear()
	paint_color = 0
	_drag = {}
	_painting = false
	_button_down = false
	_busy_left = 0.0
	_last_click_target = ""
	cursor = Vector2(SIZE) * 0.5


func _reboot() -> void:
	sound_requested.emit(&"pc_click")
	_reset_session()
	_set_phase(Phase.BIOS)
	disk_busy.emit(BIOS_SEC * 0.7)


func _add_work(seconds: float) -> void:
	if phase != Phase.DESKTOP:
		return
	work_time += seconds
	if work_time >= crash_after:
		_set_phase(Phase.BSOD)
		crashes += 1
		start_open = false
		_drag = {}
		_painting = false
		sound_requested.emit(&"pc_bsod")


func _type(letters: String) -> void:
	if note_text.length() + letters.length() <= NOTE_LIMIT:
		note_text += letters


func _is_double(target: String) -> bool:
	var double: bool = target == _last_click_target and _clock - _last_click_time <= DOUBLE_CLICK_SEC
	_last_click_target = "" if double else target
	_last_click_time = _clock
	return double


func _click(at: Vector2) -> void:
	if start_open:
		start_open = false
		if _shutdown_rect().has_point(at):
			_set_phase(Phase.SHUTDOWN)
			windows.clear()
			disk_busy.emit(1.6)
			return
		for index: int in range(WoknaContent.START_ITEMS.size()):
			if _start_item_rect(index).has_point(at):
				open_app(String(WoknaContent.START_ITEMS[index]["app"]))
				return
		if _start_menu_rect().has_point(at) or _start_button_rect().has_point(at):
			return
	if _start_button_rect().has_point(at):
		start_open = true
		return
	if at.y >= SIZE.y - TASKBAR_H:
		_click_taskbar(at)
		return
	for index: int in range(windows.size() - 1, -1, -1):
		var window: Dictionary = windows[index]
		if bool(window["min"]) or not (window["rect"] as Rect2).has_point(at):
			continue
		_raise(window)
		_click_window(window, at)
		return
	for index: int in range(WoknaContent.ICONS.size()):
		if _icon_rect(index).has_point(at):
			if _is_double("icon%d" % index):
				open_app(String(WoknaContent.ICONS[index]["app"]))
			else:
				selected_icon = index
			return
	selected_icon = -1
	_last_click_target = ""


func _click_taskbar(at: Vector2) -> void:
	var ordered: Array[Dictionary] = _taskbar_windows()
	for index: int in range(ordered.size()):
		if not _task_rect(index).has_point(at):
			continue
		var window: Dictionary = ordered[index]
		if is_same(window, focused_window()):
			window["min"] = true
		else:
			window["min"] = false
			_raise(window)
		return


func _click_window(window: Dictionary, at: Vector2) -> void:
	var rect: Rect2 = window["rect"]
	if _close_rect(rect).has_point(at):
		windows.erase(window)
		if String(window["app"]) == "notepad":
			note_text = ""
			note_title = ""
		return
	if _min_rect(rect).has_point(at):
		window["min"] = true
		return
	if Rect2(rect.position, Vector2(rect.size.x, TITLE_H)).has_point(at):
		_drag = window
		_drag_offset = at - rect.position
		return
	var client: Rect2 = _client_rect(rect)
	match String(window["app"]):
		"documents", "computer":
			var count: int = WoknaContent.DOCUMENTS.size() if String(window["app"]) == "documents" else WoknaContent.DRIVES.size()
			for index: int in range(count):
				if _item_rect(client, index).has_point(at):
					var double: bool = _is_double("%s%d" % [window["app"], index])
					window["selected"] = index
					if double and String(window["app"]) == "documents":
						open_app("notepad", index)
					return
			window["selected"] = -1
		"paint":
			for index: int in range(PAINT_COLORS.size()):
				if _swatch_rect(window, index).has_point(at):
					paint_color = index
					return
			var canvas: Rect2 = paint_canvas(window)
			if canvas.has_point(at):
				_painting = true
				_paint_last = at - canvas.position
				_add_stroke(_paint_last, _paint_last)


func _paint_to(at: Vector2) -> void:
	var window: Dictionary = window_of("paint")
	if window.is_empty():
		_painting = false
		return
	var canvas: Rect2 = paint_canvas(window)
	var point: Vector2 = at.clamp(canvas.position, canvas.end - Vector2.ONE) - canvas.position
	if point.distance_to(_paint_last) < 1.0:
		return
	_add_stroke(_paint_last, point)
	_paint_last = point


func _add_stroke(from: Vector2, to: Vector2) -> void:
	if strokes.size() < STROKE_LIMIT:
		strokes.append({"a": from, "b": to, "color": PAINT_COLORS[paint_color]})


func _raise(window: Dictionary) -> void:
	windows.erase(window)
	windows.append(window)


func _taskbar_windows() -> Array[Dictionary]:
	var ordered: Array[Dictionary] = windows.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	return ordered


func _clamp_window_position(at: Vector2, window_size: Vector2) -> Vector2:
	return Vector2(clampf(at.x, 40.0 - window_size.x, SIZE.x - 40.0), clampf(at.y, 0.0, SIZE.y - TASKBAR_H - TITLE_H))


# --------------------------------------------------------------------------------------------
# Layout
# --------------------------------------------------------------------------------------------

func _icon_rect(index: int) -> Rect2:
	return Rect2(ICON_ORIGIN + Vector2(0.0, ICON_CELL.y * index), ICON_CELL)


func _close_rect(rect: Rect2) -> Rect2:
	return Rect2(Vector2(rect.end.x - 27.0, rect.position.y + 3.0), Vector2(21.0, 21.0))


func _min_rect(rect: Rect2) -> Rect2:
	return Rect2(Vector2(rect.end.x - 51.0, rect.position.y + 3.0), Vector2(21.0, 21.0))


func _client_rect(rect: Rect2) -> Rect2:
	return Rect2(rect.position + Vector2(FRAME, TITLE_H), rect.size - Vector2(FRAME * 2.0, TITLE_H + FRAME))


## The client area below a program's menu strip (notepad, paint, browser).
func _content_rect(window: Dictionary) -> Rect2:
	var client: Rect2 = _client_rect(window["rect"])
	var strip: float = 22.0 if String(window["app"]) != "internet" else 50.0
	return Rect2(client.position + Vector2(0.0, strip), client.size - Vector2(0.0, strip))


func _item_rect(client: Rect2, index: int) -> Rect2:
	var column: int = index % 3
	var row: int = floori(index / 3.0)
	return Rect2(client.position + Vector2(14.0 + 136.0 * column, 14.0 + 80.0 * row), Vector2(128.0, 72.0))


func _swatch_rect(window: Dictionary, index: int) -> Rect2:
	var client: Rect2 = _content_rect(window)
	return Rect2(Vector2(client.position.x + 44.0 + 24.0 * index, client.end.y - 29.0), Vector2(20.0, 20.0))


func _start_button_rect() -> Rect2:
	return Rect2(Vector2(0.0, SIZE.y - TASKBAR_H), Vector2(100.0, TASKBAR_H))


func _task_rect(index: int) -> Rect2:
	var width: float = minf(150.0, (SIZE.x - 210.0) / maxf(float(windows.size()), 1.0) - 4.0)
	return Rect2(Vector2(108.0 + (width + 4.0) * index, SIZE.y - TASKBAR_H + 3.0), Vector2(width, TASKBAR_H - 6.0))


func _start_menu_rect() -> Rect2:
	return Rect2(Vector2(0.0, SIZE.y - TASKBAR_H - START_MENU_SIZE.y), START_MENU_SIZE)


func _start_item_rect(index: int) -> Rect2:
	var menu: Rect2 = _start_menu_rect()
	return Rect2(menu.position + Vector2(6.0, 66.0 + 40.0 * index), Vector2(menu.size.x - 12.0, 38.0))


func _shutdown_rect() -> Rect2:
	var menu: Rect2 = _start_menu_rect()
	return Rect2(Vector2(menu.end.x - 160.0, menu.end.y - 38.0), Vector2(152.0, 32.0))


# --------------------------------------------------------------------------------------------
# Drawing
# --------------------------------------------------------------------------------------------

func _draw() -> void:
	if _font == null:
		return
	match phase:
		Phase.OFF:
			draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE)), Color(0.0, 0.0, 0.0))
		Phase.BIOS:
			_draw_bios()
		Phase.LOGO:
			_draw_logo()
		Phase.WELCOME:
			_draw_bands(WoknaContent.WELCOME_TEXT, WoknaContent.WELCOME_WAIT)
		Phase.SHUTDOWN:
			_draw_bands(WoknaContent.SHUTDOWN_TEXT, "")
		Phase.DESKTOP:
			_draw_desktop()
		Phase.BSOD:
			_draw_bsod()


func _system_font(names: Array[String], weight: int, italic: bool) -> SystemFont:
	var font: SystemFont = SystemFont.new()
	font.font_names = PackedStringArray(names)
	font.font_weight = weight
	font.font_italic = italic
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	font.hinting = TextServer.HINTING_LIGHT
	return font


func _text(font: Font, words: String, at: Vector2, font_size: int, color: Color) -> void:
	draw_string(font, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _text_centered(font: Font, words: String, center_x: float, baseline: float, font_size: int, color: Color) -> void:
	var width: float = font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, Vector2(center_x - width * 0.5, baseline), words, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


## Breaks text into lines that fit `width` (words longer than a line are cut).
func _wrap(font: Font, words: String, width: float, font_size: int) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	for paragraph: String in words.split("\n"):
		var line: String = ""
		for word: String in paragraph.split(" "):
			var candidate: String = word if line.is_empty() else line + " " + word
			if font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width or line.is_empty():
				line = candidate
			else:
				lines.append(line)
				line = word
			while font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width and line.length() > 1:
				var cut: int = line.length() - 1
				while cut > 1 and font.get_string_size(line.left(cut), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
					cut -= 1
				lines.append(line.left(cut))
				line = line.substr(cut)
		lines.append(line)
	return lines


func _gradient(rect: Rect2, top: Color, bottom: Color, bands: int = 12) -> void:
	for band: int in range(bands):
		var t: float = float(band) / float(maxi(bands - 1, 1))
		draw_rect(Rect2(rect.position.x, rect.position.y + rect.size.y * band / float(bands), rect.size.x, rect.size.y / float(bands) + 1.0),
				top.lerp(bottom, t))


func _draw_bios() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE)), Color(0.0, 0.0, 0.0))
	var shown: int = mini(floori(_phase_time / BIOS_LINE_SEC) + 1, WoknaContent.BIOS_LINES.size())
	var memory: int = mini(int(_phase_time * 52000.0), WoknaContent.BIOS_MEMORY_KB)
	for index: int in range(shown):
		var line: String = WoknaContent.BIOS_LINES[index].replace("{mem}", str(memory))
		_text(_mono, line, Vector2(28.0, 44.0 + 22.0 * index), 16, Color(0.78, 0.78, 0.78) if index > 0 else Color(1.0, 1.0, 1.0))
	if fmod(_clock, 0.5) < 0.25:
		draw_rect(Rect2(Vector2(28.0, 50.0 + 22.0 * shown), Vector2(10.0, 3.0)), Color(0.78, 0.78, 0.78))


## The system's own logo: a small wooden window with sky in its panes and a curtain.
func _draw_window_logo(center: Vector2, scale_by: float) -> void:
	var half: float = 26.0 * scale_by
	var frame: Rect2 = Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0)
	draw_rect(frame, Color(0.55, 0.33, 0.16))
	var pane: float = (half * 2.0 - 9.0 * scale_by) * 0.5
	for column: int in range(2):
		for row: int in range(2):
			var at: Vector2 = frame.position + Vector2(3.0 * scale_by + column * (pane + 3.0 * scale_by), 3.0 * scale_by + row * (pane + 3.0 * scale_by))
			_gradient(Rect2(at, Vector2(pane, pane)), Color(0.42, 0.72, 1.0), Color(0.80, 0.92, 1.0), 4)
			draw_line(at + Vector2(pane * 0.2, pane * 0.7), at + Vector2(pane * 0.6, pane * 0.25), Color(1.0, 1.0, 1.0, 0.7), maxf(1.0, scale_by))
	draw_colored_polygon(PackedVector2Array([frame.position + Vector2(2.0, 2.0) * scale_by, frame.position + Vector2(half * 0.9, 2.0 * scale_by),
			frame.position + Vector2(3.0 * scale_by, half * 1.6)]), Color(0.84, 0.22, 0.18))
	draw_rect(Rect2(frame.position + Vector2(-3.0, half * 2.0 - 2.0) * Vector2(scale_by, 1.0), Vector2(half * 2.0 + 6.0 * scale_by, 4.0 * scale_by)),
			Color(0.45, 0.26, 0.12))


func _draw_logo() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE)), Color(0.0, 0.0, 0.0))
	_draw_window_logo(Vector2(318.0, 250.0), 1.6)
	_text(_bold, WoknaContent.SYSTEM_NAME, Vector2(372.0, 268.0), 52, Color(1.0, 1.0, 1.0))
	var name_width: float = _bold.get_string_size(WoknaContent.SYSTEM_NAME, HORIZONTAL_ALIGNMENT_LEFT, -1, 52).x
	_text(_italic, WoknaContent.SYSTEM_EDITION, Vector2(378.0 + name_width, 240.0), 30, Color(1.0, 0.80, 0.25))
	_text(_font, WoknaContent.SYSTEM_TAGLINE, Vector2(376.0, 294.0), 15, Color(0.70, 0.70, 0.72))
	var bar: Rect2 = Rect2(Vector2(320.0, 400.0), Vector2(160.0, 18.0))
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(0.0, 0.0, 0.0)
	box.set_border_width_all(2)
	box.border_color = Color(0.70, 0.70, 0.72)
	box.set_corner_radius_all(4)
	draw_style_box(box, bar)
	var run: float = fmod(_phase_time * 110.0, bar.size.x + 40.0) - 30.0
	for block: int in range(3):
		var x: float = bar.position.x + run + block * 11.0
		if x > bar.position.x + 2.0 and x < bar.end.x - 11.0:
			_gradient(Rect2(Vector2(x, bar.position.y + 4.0), Vector2(8.0, 10.0)), Color(0.45, 0.65, 1.0), Color(0.10, 0.30, 0.90), 3)


func _draw_bands(big: String, small: String) -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE)), Color(0.35, 0.49, 0.86))
	draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE.x, 76.0)), Color(0.0, 0.19, 0.61))
	draw_rect(Rect2(Vector2(0.0, SIZE.y - 76.0), Vector2(SIZE.x, 76.0)), Color(0.0, 0.19, 0.61))
	_gradient(Rect2(Vector2(0.0, 76.0), Vector2(SIZE.x, 3.0)), Color(0.95, 0.65, 0.35), Color(0.75, 0.80, 0.95), 2)
	_gradient(Rect2(Vector2(0.0, SIZE.y - 79.0), Vector2(SIZE.x, 3.0)), Color(0.55, 0.70, 1.0), Color(0.95, 0.65, 0.35), 2)
	draw_rect(Rect2(Vector2(SIZE.x * 0.5 - 1.0, 130.0), Vector2(2.0, 330.0)), Color(0.60, 0.72, 0.98))
	_draw_window_logo(Vector2(SIZE.x * 0.5 - 120.0, 290.0), 1.1)
	_text(_italic, big, Vector2(SIZE.x * 0.5 + 30.0, 310.0), 44 if big.length() < 12 else 26, Color(1.0, 1.0, 1.0))
	if not small.is_empty():
		_text(_font, small, Vector2(SIZE.x * 0.5 + 34.0, 340.0), 14, Color(0.85, 0.90, 1.0))


func _draw_desktop() -> void:
	_draw_wallpaper()
	for index: int in range(WoknaContent.ICONS.size()):
		var icon: Dictionary = WoknaContent.ICONS[index]
		var cell: Rect2 = _icon_rect(index)
		var selected: bool = index == selected_icon
		_draw_icon(String(icon["icon"]), Vector2(cell.get_center().x - 16.0, cell.position.y + 4.0), 1.0)
		if selected:
			draw_rect(Rect2(Vector2(cell.get_center().x - 16.0, cell.position.y + 4.0), Vector2(32.0, 32.0)), Color(COL_SELECT, 0.45))
		var lines: PackedStringArray = _wrap(_font, String(icon["label"]), ICON_CELL.x - 6.0, 12)
		for line_index: int in range(mini(lines.size(), 2)):
			var baseline: float = cell.position.y + 52.0 + 14.0 * line_index
			var width: float = _font.get_string_size(lines[line_index], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			if selected:
				draw_rect(Rect2(Vector2(cell.get_center().x - width * 0.5 - 2.0, baseline - 11.0), Vector2(width + 4.0, 14.0)), COL_SELECT)
			else:
				_text_centered(_font, lines[line_index], cell.get_center().x + 1.0, baseline + 1.0, 12, Color(0.0, 0.0, 0.0, 0.8))
			_text_centered(_font, lines[line_index], cell.get_center().x, baseline, 12, Color(1.0, 1.0, 1.0))
	for window: Dictionary in windows:
		if not bool(window["min"]):
			_draw_window(window, is_same(window, focused_window()))
	_draw_taskbar()
	if start_open:
		_draw_start_menu()
	_draw_cursor()


## A sky with clouds over a green hill, the clubhouse on top of it.
func _draw_wallpaper() -> void:
	_gradient(Rect2(Vector2.ZERO, Vector2(SIZE.x, 400.0)), Color(0.16, 0.42, 0.85), Color(0.66, 0.84, 0.97), 24)
	var clouds: Array[Vector3] = [Vector3(150.0, 90.0, 1.0), Vector3(520.0, 60.0, 1.3), Vector3(690.0, 170.0, 0.8), Vector3(330.0, 200.0, 0.7)]
	for cloud: Vector3 in clouds:
		var drift: float = fmod(_clock * 2.0 * cloud.z, 900.0)
		var at: Vector2 = Vector2(fposmod(cloud.x + drift, 900.0) - 50.0, cloud.y)
		for puff: int in range(5):
			draw_circle(at + Vector2((puff - 2) * 22.0 * cloud.z, -absf(puff - 2.0) * -6.0 * cloud.z - 8.0 * cloud.z * float(puff % 2)),
					(26.0 - absf(puff - 2.0) * 5.0) * cloud.z, Color(1.0, 1.0, 1.0, 0.85))
	var back: PackedVector2Array = PackedVector2Array([Vector2(0.0, SIZE.y)])
	var front: PackedVector2Array = PackedVector2Array([Vector2(0.0, SIZE.y)])
	for step: int in range(41):
		var x: float = SIZE.x * step / 40.0
		back.append(Vector2(x, 380.0 - 50.0 * sin(x / SIZE.x * PI * 1.2 + 0.4)))
		front.append(Vector2(x, 420.0 - 95.0 * exp(-pow((x - 470.0) / 260.0, 2.0))))
	back.append(Vector2(SIZE.x, SIZE.y))
	front.append(Vector2(SIZE.x, SIZE.y))
	draw_colored_polygon(back, Color(0.22, 0.52, 0.20))
	draw_colored_polygon(front, Color(0.33, 0.66, 0.22))
	for step: int in range(40):
		var a: Vector2 = front[step + 1]
		var b: Vector2 = front[step + 2]
		draw_line(a + Vector2(0.0, 3.0), b + Vector2(0.0, 3.0), Color(0.52, 0.80, 0.32), 4.0)
	# The clubhouse on the hill.
	var house: Vector2 = Vector2(470.0, 318.0)
	draw_rect(Rect2(house + Vector2(-26.0, -30.0), Vector2(52.0, 32.0)), Color(0.50, 0.30, 0.16))
	draw_colored_polygon(PackedVector2Array([house + Vector2(-34.0, -28.0), house + Vector2(0.0, -54.0), house + Vector2(34.0, -28.0)]), Color(0.62, 0.20, 0.14))
	draw_rect(Rect2(house + Vector2(-16.0, -22.0), Vector2(12.0, 10.0)), Color(1.0, 0.82, 0.40))
	draw_rect(Rect2(house + Vector2(6.0, -20.0), Vector2(11.0, 22.0)), Color(0.32, 0.18, 0.09))
	draw_rect(Rect2(house + Vector2(14.0, -60.0), Vector2(6.0, 14.0)), Color(0.40, 0.24, 0.14))


func _draw_window(window: Dictionary, active: bool) -> void:
	var rect: Rect2 = window["rect"]
	_window_box.bg_color = COL_FRAME if active else COL_FRAME_IDLE
	draw_style_box(_window_box, rect)
	for row: int in range(int(TITLE_H)):
		var t: float = float(row) / (TITLE_H - 1.0)
		var color: Color = (COL_TITLE_TOP.lerp(COL_TITLE_MID, minf(t * 3.0, 1.0)).lerp(COL_TITLE_LOW, maxf(t * 1.5 - 0.5, 0.0)) if active
				else COL_IDLE_TOP.lerp(COL_IDLE_LOW, t))
		var inset: float = 0.0
		if row < 8:
			inset = 8.0 - sqrt(maxf(64.0 - pow(8.0 - row, 2.0), 0.0))
		draw_rect(Rect2(Vector2(rect.position.x + inset + 1.0, rect.position.y + row), Vector2(rect.size.x - 2.0 * inset - 2.0, 1.0)), color)
	var app: String = window["app"]
	_draw_icon(String(WoknaContent.APPS[app]["icon"]), rect.position + Vector2(6.0, 5.0), 0.5)
	_text(_bold, window_title(window), rect.position + Vector2(29.0, 19.0), 13, Color(0.0, 0.1, 0.4, 0.6))
	_text(_bold, window_title(window), rect.position + Vector2(28.0, 18.0), 13, Color(1.0, 1.0, 1.0))
	_draw_title_button(_min_rect(rect), false, active)
	_draw_title_button(_close_rect(rect), true, active)
	var client: Rect2 = _client_rect(rect)
	draw_rect(client, COL_FACE)
	match app:
		"notepad":
			_draw_notepad(window, active)
		"paint":
			_draw_paint(window)
		"internet":
			_draw_internet(window)
		"documents":
			_draw_items(window, WoknaContent.DOCUMENTS, "file", WoknaContent.DOCUMENTS_STATUS)
		"computer":
			var status: String = WoknaContent.COMPUTER_STATUS
			var picked: int = int(window["selected"])
			if picked >= 0:
				status = String(WoknaContent.DRIVES[picked]["info"])
			_draw_items(window, WoknaContent.DRIVES, "", status)
		"trash":
			draw_rect(client.grow(-6.0), Color(1.0, 1.0, 1.0))
			_draw_icon("trash", client.position + Vector2(24.0, 24.0), 1.5)
			var lines: PackedStringArray = WoknaContent.TRASH_TEXT.split("\n")
			for index: int in range(lines.size()):
				_text(_font, lines[index], client.position + Vector2(90.0, 44.0 + 18.0 * index), 13, COL_TEXT)


func _draw_title_button(rect: Rect2, close: bool, active: bool) -> void:
	_button_box.bg_color = (Color(0.88, 0.33, 0.20) if close else Color(0.18, 0.43, 0.94)) if active else Color(0.62, 0.70, 0.92)
	draw_style_box(_button_box, rect)
	var c: Vector2 = rect.get_center()
	if close:
		draw_line(c + Vector2(-5.0, -5.0), c + Vector2(5.0, 5.0), Color(1.0, 1.0, 1.0), 2.0)
		draw_line(c + Vector2(5.0, -5.0), c + Vector2(-5.0, 5.0), Color(1.0, 1.0, 1.0), 2.0)
	else:
		draw_rect(Rect2(c + Vector2(-5.0, 3.0), Vector2(7.0, 3.0)), Color(1.0, 1.0, 1.0))


func _draw_menu_strip(client: Rect2, words: String) -> void:
	draw_rect(Rect2(client.position, Vector2(client.size.x, 21.0)), COL_FACE)
	draw_line(client.position + Vector2(0.0, 21.0), client.position + Vector2(client.size.x, 21.0), COL_FACE_DARK)
	_text(_font, words, client.position + Vector2(8.0, 15.0), 12, COL_TEXT)


func _draw_notepad(window: Dictionary, active: bool) -> void:
	var client: Rect2 = _client_rect(window["rect"])
	_draw_menu_strip(client, WoknaContent.NOTEPAD_MENU)
	var area: Rect2 = _content_rect(window)
	draw_rect(area, Color(1.0, 1.0, 1.0))
	draw_rect(area, COL_FACE_DARK, false, 1.0)
	var lines: PackedStringArray = _wrap(_mono, note_text, area.size.x - 14.0, 14)
	var fits: int = maxi(floori((area.size.y - 8.0) / 17.0), 1)
	var first: int = maxi(lines.size() - fits, 0)
	for index: int in range(first, lines.size()):
		_text(_mono, lines[index], area.position + Vector2(5.0, 17.0 + 17.0 * (index - first)), 14, COL_TEXT)
	if active and fmod(_clock, 1.0) < 0.55:
		var last: String = lines[lines.size() - 1] if lines.size() > 0 else ""
		var x: float = _mono.get_string_size(last, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var row: int = maxi(lines.size() - 1 - first, 0)
		draw_rect(Rect2(area.position + Vector2(6.0 + x, 5.0 + 17.0 * row), Vector2(1.0, 15.0)), COL_TEXT)


func _draw_paint(window: Dictionary) -> void:
	var client: Rect2 = _client_rect(window["rect"])
	_draw_menu_strip(client, WoknaContent.PAINT_MENU)
	var area: Rect2 = _content_rect(window)
	draw_rect(Rect2(area.position, area.size - Vector2(0.0, 36.0)), Color(0.50, 0.50, 0.50))
	var canvas: Rect2 = paint_canvas(window)
	draw_rect(canvas, Color(1.0, 1.0, 1.0))
	for stroke: Dictionary in strokes:
		var a: Vector2 = canvas.position + (stroke["a"] as Vector2)
		var b: Vector2 = canvas.position + (stroke["b"] as Vector2)
		draw_line(a, b, stroke["color"] as Color, 3.0)
		draw_circle(b, 1.5, stroke["color"] as Color)
	var current: Rect2 = Rect2(Vector2(area.position.x + 8.0, area.end.y - 31.0), Vector2(26.0, 26.0))
	draw_rect(current, PAINT_COLORS[paint_color])
	draw_rect(current, COL_TEXT, false, 1.0)
	for index: int in range(PAINT_COLORS.size()):
		var swatch: Rect2 = _swatch_rect(window, index)
		draw_rect(swatch, PAINT_COLORS[index])
		draw_rect(swatch, COL_FACE_DARK if index != paint_color else COL_TEXT, false, 1.0 if index != paint_color else 2.0)


func _draw_internet(window: Dictionary) -> void:
	var client: Rect2 = _client_rect(window["rect"])
	draw_rect(Rect2(client.position, Vector2(client.size.x, 50.0)), COL_FACE)
	_text(_font, "◀ Zpět    ▶ Vpřed    ✕ Zastavit    ⌂ Domů", client.position + Vector2(8.0, 16.0), 12, COL_TEXT)
	var bar: Rect2 = Rect2(client.position + Vector2(60.0, 25.0), Vector2(client.size.x - 70.0, 20.0))
	_text(_font, "Adresa", client.position + Vector2(8.0, 40.0), 12, Color(0.3, 0.3, 0.3))
	draw_rect(bar, Color(1.0, 1.0, 1.0))
	draw_rect(bar, COL_FACE_DARK, false, 1.0)
	_text(_font, WoknaContent.INTERNET_ADDRESS, bar.position + Vector2(5.0, 15.0), 12, COL_TEXT)
	var page: Rect2 = _content_rect(window)
	draw_rect(page, Color(1.0, 1.0, 1.0))
	if not bool(window["dialed"]):
		var dots: String = ".".repeat(1 + floori(_clock * 3.0) % 3)
		_text(_font, WoknaContent.INTERNET_DIALING + dots, page.position + Vector2(20.0, 40.0), 14, COL_TEXT)
		return
	_draw_icon("error", page.position + Vector2(18.0, 18.0), 1.0)
	_text(_bold, WoknaContent.INTERNET_TITLE, page.position + Vector2(62.0, 40.0), 18, COL_TEXT)
	draw_line(page.position + Vector2(18.0, 58.0), page.position + Vector2(page.size.x - 18.0, 58.0), Color(0.75, 0.75, 0.75))
	var y: float = 82.0
	for line: String in WoknaContent.INTERNET_LINES:
		for part: String in _wrap(_font, line, page.size.x - 40.0, 13):
			_text(_font, part, page.position + Vector2(20.0, y), 13, COL_TEXT)
			y += 18.0


func _draw_items(window: Dictionary, items: Array[Dictionary], kind: String, status: String) -> void:
	var client: Rect2 = _client_rect(window["rect"])
	var area: Rect2 = Rect2(client.position, client.size - Vector2(0.0, 22.0))
	draw_rect(area, Color(1.0, 1.0, 1.0))
	for index: int in range(items.size()):
		var item: Rect2 = _item_rect(client, index)
		var selected: bool = index == int(window["selected"])
		var icon: String = kind if not kind.is_empty() else String(items[index]["icon"])
		_draw_icon(icon, Vector2(item.get_center().x - 16.0, item.position.y + 2.0), 1.0)
		var label: String = String(items[index].get("name", items[index].get("label", "")))
		var width: float = _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		if selected:
			draw_rect(Rect2(Vector2(item.get_center().x - width * 0.5 - 2.0, item.position.y + 41.0), Vector2(width + 4.0, 15.0)), COL_SELECT)
		_text_centered(_font, label, item.get_center().x, item.position.y + 52.0, 12, Color(1.0, 1.0, 1.0) if selected else COL_TEXT)
	draw_rect(Rect2(Vector2(client.position.x, client.end.y - 22.0), Vector2(client.size.x, 22.0)), COL_FACE)
	draw_line(Vector2(client.position.x, client.end.y - 22.0), Vector2(client.end.x, client.end.y - 22.0), COL_FACE_DARK)
	_text(_font, status, Vector2(client.position.x + 8.0, client.end.y - 7.0), 12, COL_TEXT)


func _draw_taskbar() -> void:
	var bar: Rect2 = Rect2(Vector2(0.0, SIZE.y - TASKBAR_H), Vector2(SIZE.x, TASKBAR_H))
	_gradient(bar, COL_TASKBAR.lightened(0.12), COL_TASKBAR.darkened(0.12), 6)
	draw_rect(Rect2(bar.position, Vector2(SIZE.x, 2.0)), COL_TASKBAR_TOP)
	var start: Rect2 = _start_button_rect()
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = COL_START.darkened(0.15) if start_open else COL_START
	box.set_corner_radius(CORNER_TOP_RIGHT, 12)
	box.set_corner_radius(CORNER_BOTTOM_RIGHT, 12)
	draw_style_box(box, start)
	draw_rect(Rect2(start.position + Vector2(0.0, 2.0), Vector2(start.size.x - 10.0, 6.0)), Color(1.0, 1.0, 1.0, 0.18))
	_draw_window_logo(start.position + Vector2(20.0, 15.0), 0.36)
	_text(_italic, "Start", start.position + Vector2(37.0, 22.0), 19, Color(0.0, 0.2, 0.0, 0.6))
	_text(_italic, "Start", start.position + Vector2(36.0, 21.0), 19, Color(1.0, 1.0, 1.0))
	var focused: Dictionary = focused_window()
	var ordered: Array[Dictionary] = _taskbar_windows()
	for index: int in range(ordered.size()):
		var window: Dictionary = ordered[index]
		var rect: Rect2 = _task_rect(index)
		var task_box: StyleBoxFlat = StyleBoxFlat.new()
		task_box.set_corner_radius_all(3)
		task_box.bg_color = Color(0.12, 0.31, 0.72) if is_same(window, focused) else Color(0.24, 0.51, 0.95)
		draw_style_box(task_box, rect)
		_draw_icon(String(WoknaContent.APPS[String(window["app"])]["icon"]), rect.position + Vector2(5.0, 4.0), 0.5)
		var title: String = window_title(window)
		while title.length() > 3 and _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > rect.size.x - 30.0:
			title = title.left(-2)
		_text(_font, title, rect.position + Vector2(25.0, 16.0), 12, Color(1.0, 1.0, 1.0))
	var tray: Rect2 = Rect2(Vector2(SIZE.x - 92.0, SIZE.y - TASKBAR_H), Vector2(92.0, TASKBAR_H))
	_gradient(tray, COL_TRAY.lightened(0.1), COL_TRAY.darkened(0.1), 4)
	draw_line(tray.position, tray.position + Vector2(0.0, TASKBAR_H), Color(0.05, 0.30, 0.70), 2.0)
	var now: Dictionary = Time.get_time_dict_from_system()
	_text_centered(_font, "%d:%02d" % [int(now["hour"]), int(now["minute"])], tray.get_center().x + 6.0, tray.position.y + 20.0, 12, Color(1.0, 1.0, 1.0))
	draw_circle(tray.position + Vector2(14.0, 15.0), 5.0, Color(0.95, 0.80, 0.25))


func _draw_start_menu() -> void:
	var menu: Rect2 = _start_menu_rect()
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(1.0, 1.0, 1.0)
	box.set_border_width_all(2)
	box.border_color = COL_FRAME
	box.set_corner_radius(CORNER_TOP_LEFT, 7)
	box.set_corner_radius(CORNER_TOP_RIGHT, 7)
	draw_style_box(box, menu)
	_gradient(Rect2(menu.position + Vector2(2.0, 2.0), Vector2(menu.size.x - 4.0, 56.0)), Color(0.15, 0.40, 0.88), Color(0.10, 0.33, 0.80), 6)
	var avatar: Rect2 = Rect2(menu.position + Vector2(10.0, 9.0), Vector2(40.0, 40.0))
	draw_rect(avatar, Color(0.98, 0.94, 0.80))
	draw_rect(avatar, Color(1.0, 1.0, 1.0), false, 2.0)
	_draw_flame(avatar.get_center() + Vector2(0.0, 4.0), 1.4)
	_text(_bold, WoknaContent.USER_NAME, menu.position + Vector2(60.0, 36.0), 16, Color(1.0, 1.0, 1.0))
	for index: int in range(WoknaContent.START_ITEMS.size()):
		var item: Dictionary = WoknaContent.START_ITEMS[index]
		var rect: Rect2 = _start_item_rect(index)
		var hover: bool = rect.has_point(cursor)
		if hover:
			draw_rect(rect, COL_SELECT)
		_draw_icon(String(WoknaContent.APPS[String(item["app"])]["icon"]), rect.position + Vector2(6.0, 3.0), 1.0)
		_text(_bold if index < 2 else _font, String(item["label"]), rect.position + Vector2(48.0, 24.0), 13,
				Color(1.0, 1.0, 1.0) if hover else COL_TEXT)
	var bottom: Rect2 = Rect2(Vector2(menu.position.x + 2.0, menu.end.y - 44.0), Vector2(menu.size.x - 4.0, 42.0))
	_gradient(bottom, Color(0.15, 0.40, 0.88), Color(0.10, 0.30, 0.78), 4)
	var off: Rect2 = _shutdown_rect()
	if off.has_point(cursor):
		draw_rect(off, Color(1.0, 1.0, 1.0, 0.18))
	_draw_icon("power", off.position + Vector2(4.0, 4.0), 0.75)
	_text(_font, WoknaContent.SHUTDOWN_LABEL, off.position + Vector2(34.0, 21.0), 13, Color(1.0, 1.0, 1.0))


func _draw_bsod() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE)), COL_BSOD)
	var dump: int = mini(floori(_phase_time / BSOD_DUMP_SEC * 100.0), 100)
	for index: int in range(WoknaContent.BSOD_LINES.size()):
		var line: String = WoknaContent.BSOD_LINES[index].replace("{dump}", str(dump))
		var at: Vector2 = Vector2(30.0, 40.0 + 25.0 * index)
		if index == 0:
			var width: float = _mono.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_rect(Rect2(Vector2(SIZE.x * 0.5 - width * 0.5, at.y - 15.0), Vector2(width, 20.0)), Color(0.75, 0.75, 0.75))
			_text_centered(_mono, line, SIZE.x * 0.5, at.y, 15, COL_BSOD)
			continue
		if index == WoknaContent.BSOD_LINES.size() - 1 and (_phase_time < BSOD_MIN_SEC or fmod(_clock, 1.0) > 0.7):
			continue
		_text(_mono, line, at, 15, Color(1.0, 1.0, 1.0))


func _draw_cursor() -> void:
	var c: Vector2 = cursor.round()
	if _busy_left > 0.0:
		var glass: PackedVector2Array = PackedVector2Array([c, c + Vector2(12.0, 0.0), c + Vector2(6.0, 9.0), c + Vector2(12.0, 18.0), c + Vector2(0.0, 18.0), c + Vector2(6.0, 9.0)])
		draw_colored_polygon(PackedVector2Array([c, c + Vector2(12.0, 0.0), c + Vector2(6.0, 9.0)]), Color(1.0, 1.0, 1.0))
		draw_colored_polygon(PackedVector2Array([c + Vector2(6.0, 9.0), c + Vector2(12.0, 18.0), c + Vector2(0.0, 18.0)]), Color(0.95, 0.85, 0.55))
		glass.append(c)
		draw_polyline(glass, Color(0.0, 0.0, 0.0), 1.0)
		return
	var arrow: PackedVector2Array = PackedVector2Array([c, c + Vector2(0.0, 17.0), c + Vector2(4.0, 13.0), c + Vector2(7.0, 20.0),
			c + Vector2(10.0, 19.0), c + Vector2(7.0, 12.0), c + Vector2(12.0, 12.0)])
	draw_colored_polygon(arrow, Color(1.0, 1.0, 1.0))
	arrow.append(c)
	draw_polyline(arrow, Color(0.0, 0.0, 0.0), 1.0)


func _draw_flame(center: Vector2, scale_by: float) -> void:
	var layers: Array[Array] = [[Color(0.88, 0.25, 0.16), 1.0], [Color(0.98, 0.52, 0.16), 0.7], [Color(1.0, 0.82, 0.30), 0.42]]
	for layer: Array in layers:
		var k: float = float(layer[1]) * scale_by
		draw_colored_polygon(PackedVector2Array([center + Vector2(0.0, -12.0 * k), center + Vector2(6.0 * k, -2.0 * k), center + Vector2(7.0 * k, 4.0 * k),
				center + Vector2(0.0, 8.0 * k), center + Vector2(-7.0 * k, 4.0 * k), center + Vector2(-6.0 * k, -2.0 * k)]), layer[0] as Color)


## The icons (32 × 32 px at `scale_by` 1), drawn from rectangles and polygons.
func _draw_icon(kind: String, at: Vector2, scale_by: float) -> void:
	var s: float = scale_by
	match kind:
		"computer":
			draw_rect(Rect2(at + Vector2(3.0, 2.0) * s, Vector2(26.0, 20.0) * s), Color(0.90, 0.87, 0.76))
			_gradient(Rect2(at + Vector2(6.0, 5.0) * s, Vector2(20.0, 13.0) * s), Color(0.30, 0.60, 0.95), Color(0.15, 0.35, 0.75), 3)
			draw_rect(Rect2(at + Vector2(12.0, 22.0) * s, Vector2(8.0, 3.0) * s), Color(0.70, 0.67, 0.58))
			draw_rect(Rect2(at + Vector2(6.0, 25.0) * s, Vector2(20.0, 5.0) * s), Color(0.85, 0.82, 0.72))
		"folder", "file_folder":
			draw_rect(Rect2(at + Vector2(2.0, 6.0) * s, Vector2(12.0, 5.0) * s), Color(0.90, 0.70, 0.20))
			draw_rect(Rect2(at + Vector2(2.0, 9.0) * s, Vector2(28.0, 19.0) * s), Color(0.94, 0.76, 0.25))
			draw_rect(Rect2(at + Vector2(4.0, 13.0) * s, Vector2(28.0, 15.0) * s), Color(1.0, 0.86, 0.42))
		"globe":
			draw_circle(at + Vector2(16.0, 16.0) * s, 13.0 * s, Color(0.20, 0.50, 0.92))
			draw_circle(at + Vector2(11.0, 12.0) * s, 5.0 * s, Color(0.30, 0.72, 0.30))
			draw_circle(at + Vector2(20.0, 21.0) * s, 4.0 * s, Color(0.30, 0.72, 0.30))
			draw_arc(at + Vector2(16.0, 16.0) * s, 13.0 * s, 0.0, TAU, 20, Color(0.10, 0.30, 0.70), maxf(s, 1.0))
		"notepad", "file":
			draw_rect(Rect2(at + Vector2(6.0, 2.0) * s, Vector2(20.0, 28.0) * s), Color(1.0, 1.0, 1.0))
			draw_rect(Rect2(at + Vector2(6.0, 2.0) * s, Vector2(20.0, 28.0) * s), Color(0.45, 0.45, 0.50), false, maxf(s, 1.0))
			for row: int in range(5):
				draw_rect(Rect2(at + Vector2(9.0, 9.0 + 4.0 * row) * s, Vector2(14.0, 1.0) * s), Color(0.35, 0.50, 0.85))
			if kind == "notepad":
				draw_rect(Rect2(at + Vector2(6.0, 2.0) * s, Vector2(20.0, 4.0) * s), Color(0.25, 0.45, 0.80))
		"paint":
			draw_circle(at + Vector2(15.0, 17.0) * s, 12.0 * s, Color(0.88, 0.76, 0.55))
			var dots: Array[Color] = [Color(0.86, 0.10, 0.10), Color(1.0, 0.86, 0.0), Color(0.12, 0.62, 0.15), Color(0.10, 0.25, 0.85)]
			for dot: int in range(4):
				draw_circle(at + (Vector2(15.0, 17.0) + Vector2.from_angle(-2.4 + dot * 0.9) * 7.0) * s, 2.6 * s, dots[dot])
			draw_line(at + Vector2(20.0, 22.0) * s, at + Vector2(30.0, 4.0) * s, Color(0.55, 0.35, 0.18), 2.5 * s)
		"trash":
			draw_rect(Rect2(at + Vector2(8.0, 8.0) * s, Vector2(16.0, 21.0) * s), Color(0.80, 0.88, 0.92))
			draw_rect(Rect2(at + Vector2(6.0, 5.0) * s, Vector2(20.0, 4.0) * s), Color(0.60, 0.70, 0.76))
			for column: int in range(3):
				draw_rect(Rect2(at + Vector2(11.0 + 4.0 * column, 11.0) * s, Vector2(1.5, 15.0) * s), Color(0.50, 0.60, 0.66))
		"drive":
			draw_rect(Rect2(at + Vector2(2.0, 10.0) * s, Vector2(28.0, 12.0) * s), Color(0.75, 0.75, 0.78))
			draw_rect(Rect2(at + Vector2(2.0, 20.0) * s, Vector2(28.0, 3.0) * s), Color(0.50, 0.50, 0.55))
			draw_rect(Rect2(at + Vector2(24.0, 14.0) * s, Vector2(3.0, 2.0) * s), Color(0.20, 0.85, 0.25))
		"floppy":
			draw_rect(Rect2(at + Vector2(5.0, 4.0) * s, Vector2(22.0, 24.0) * s), Color(0.18, 0.20, 0.25))
			draw_rect(Rect2(at + Vector2(10.0, 4.0) * s, Vector2(12.0, 8.0) * s), Color(0.75, 0.76, 0.80))
			draw_rect(Rect2(at + Vector2(8.0, 16.0) * s, Vector2(16.0, 10.0) * s), Color(0.95, 0.95, 0.92))
		"cd":
			draw_rect(Rect2(at + Vector2(2.0, 14.0) * s, Vector2(28.0, 12.0) * s), Color(0.75, 0.75, 0.78))
			draw_circle(at + Vector2(16.0, 12.0) * s, 9.0 * s, Color(0.82, 0.86, 0.92))
			draw_circle(at + Vector2(16.0, 12.0) * s, 2.5 * s, Color(0.55, 0.58, 0.62))
		"error":
			draw_circle(at + Vector2(16.0, 16.0) * s, 14.0 * s, Color(0.85, 0.15, 0.10))
			draw_line(at + Vector2(10.0, 10.0) * s, at + Vector2(22.0, 22.0) * s, Color(1.0, 1.0, 1.0), 3.0 * s)
			draw_line(at + Vector2(22.0, 10.0) * s, at + Vector2(10.0, 22.0) * s, Color(1.0, 1.0, 1.0), 3.0 * s)
		"power":
			var box: StyleBoxFlat = StyleBoxFlat.new()
			box.bg_color = Color(0.88, 0.33, 0.20)
			box.set_corner_radius_all(int(4.0 * s))
			draw_style_box(box, Rect2(at, Vector2(32.0, 32.0) * s))
			draw_arc(at + Vector2(16.0, 17.0) * s, 8.0 * s, -PI * 0.3, PI * 1.3, 16, Color(1.0, 1.0, 1.0), 2.5 * s)
			draw_line(at + Vector2(16.0, 6.0) * s, at + Vector2(16.0, 16.0) * s, Color(1.0, 1.0, 1.0), 2.5 * s)
