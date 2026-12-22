class_name TestApp
extends PhoneApp
## A quiet numeric keypad behind the "Test" icon: gives no hint about what it does and only asks
## (`PhoneOS.test_requested` with `&"turn"`) when the secret code is entered.

const SECRET_TURN_CODE: String = "666"
const MAX_DIGITS: int = 8
const KEYS: PackedStringArray = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "C", "0", "←"]

var _code: String = ""
var _display: Label = null


func build() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.11, 0.12, 0.14)
	backdrop.size = size
	add_child(backdrop)

	add_child(PhoneUi.header("Test", os.go_home, true))

	var panel: Panel = Panel.new()
	panel.name = "Display"
	panel.position = Vector2(36.0, 112.0)
	panel.size = Vector2(size.x - 72.0, 88.0)
	panel.add_theme_stylebox_override("panel", PhoneUi.box(Color(0.07, 0.08, 0.10), 16.0, 0.0, 0.0, Color(1.0, 1.0, 1.0, 0.10)))
	add_child(panel)

	_display = PhoneUi.label("", 46, PhoneUi.COL_TEXT_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	_display.size = panel.size
	_display.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_display)

	var button_size: float = 96.0
	var gap: float = 24.0
	var step: float = button_size + gap
	var start_x: float = (size.x - (3.0 * button_size + 2.0 * gap)) * 0.5
	var start_y: float = 250.0
	for index: int in range(KEYS.size()):
		var token: String = KEYS[index]
		var col: int = index % 3
		var row: int = floori(float(index) / 3.0)
		var is_action: bool = token == "C" or token == "←"
		var button: Button = PhoneUi.button(
				token,
				28 if is_action else 34,
				Color(0.75, 0.78, 0.84) if is_action else PhoneUi.COL_TEXT_LIGHT,
				Color(0.15, 0.17, 0.20) if is_action else Color(0.20, 0.22, 0.26),
				48.0,
				_press.bind(token))
		button.name = "Key_clear" if token == "C" else ("Key_back" if token == "←" else "Key_%s" % token)
		button.position = Vector2(start_x + col * step, start_y + row * step)
		button.size = Vector2(button_size, button_size)
		add_child(button)


func opened() -> void:
	_code = ""
	_refresh()


func back() -> bool:
	if _code.is_empty():
		return false
	_code = _code.substr(0, _code.length() - 1)
	_refresh()
	return true


func key(keycode: Key) -> bool:
	if keycode >= KEY_0 and keycode <= KEY_9:
		_press(str(keycode - KEY_0))
		return true
	if keycode >= KEY_KP_0 and keycode <= KEY_KP_9:
		_press(str(keycode - KEY_KP_0))
		return true
	if keycode == KEY_DELETE:
		_press("C")
		return true
	return false


func _press(token: String) -> void:
	if token == "C":
		_code = ""
		_refresh()
		os.play(&"phone_tap")
		return
	if token == "←":
		if not _code.is_empty():
			_code = _code.substr(0, _code.length() - 1)
			_refresh()
		os.play(&"phone_tap")
		return
	if _code.length() >= MAX_DIGITS:
		return
	_code += token
	_refresh()
	os.play(&"phone_tap")
	if _code == SECRET_TURN_CODE:
		_code = ""
		_refresh()
		os.ask_test(&"turn")
		os.go_home()


func _refresh() -> void:
	if _display != null:
		_display.text = _code
