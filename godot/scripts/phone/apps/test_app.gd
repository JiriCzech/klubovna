class_name TestApp
extends PhoneApp
## A tester's app: buttons that jump to moments of the evening. It only asks (`PhoneOS.test_requested`); the game
## decides. Not part of the story: it leaves the phone once the evening is tuned.

const ACTIONS: Array[Dictionary] = [
	{"id": &"turn", "label": "Spustit zvrat"},
	{"id": &"range", "label": "Střelnice"},
]


func build() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.11, 0.12, 0.14)
	backdrop.size = size
	add_child(backdrop)
	var title: Label = PhoneUi.label("Test", 30, PhoneUi.COL_TEXT_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	title.position = Vector2(0.0, 28.0)
	title.size = Vector2(size.x, 40.0)
	add_child(title)
	for index: int in range(ACTIONS.size()):
		var action: Dictionary = ACTIONS[index]
		var button: Button = Button.new()
		button.name = "Action_%s" % action["id"]
		button.text = String(action["label"])
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 24)
		button.add_theme_color_override("font_color", PhoneUi.COL_TEXT_LIGHT)
		button.add_theme_stylebox_override("normal", PhoneUi.box(Color(0.62, 0.20, 0.18), 16.0))
		button.add_theme_stylebox_override("hover", PhoneUi.box(Color(0.72, 0.25, 0.22), 16.0))
		button.add_theme_stylebox_override("pressed", PhoneUi.box(Color(0.48, 0.15, 0.14), 16.0))
		button.size = Vector2(size.x - 64.0, 64.0)
		button.position = Vector2(32.0, 110.0 + index * 84.0)
		button.pressed.connect(_ask.bind(action["id"]))
		add_child(button)


func _ask(what: StringName) -> void:
	os.play(&"phone_tap")
	os.ask_test(what)
	os.go_home()
