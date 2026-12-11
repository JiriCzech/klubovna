class_name CreditsPanel
extends PanelContainer
## The credits sheet of the title screen: the music on the gramophone's records and the piano pieces of the menu and
## of the end card (their licences ask for the credit) and the fonts on the record sleeves.

signal closed

## The fonts drawn into the record sleeves' art (tools/record_art.py), from their OFL.txt files.
const FONT_LINES: PackedStringArray = [
	"Lobster: The Lobster Project Authors",
	"Oswald: The Oswald Project Authors",
	"SIL Open Font License 1.1",
]

## The two piano pieces of the menu and of the end card (title, author as on their Freesound pages, `freesound/manifest.json`).
const TUNE_LINES: PackedStringArray = [
	"„Simple Piano Improvisation_ waw.“ ValentinSosnitskiy (Freesound)",
	"„Atmospheric Piano Soundtrack 06“ Akkaittou (Freesound)",
	"Licensed under Creative Commons: By Attribution 4.0 https://creativecommons.org/licenses/by/4.0/",
]

var _back: Button = null


func _init() -> void:
	theme = UiKit.theme()
	add_theme_stylebox_override("panel", UiKit.panel_style())
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)

	var title: Label = Label.new()
	title.text = "Autoři"
	title.add_theme_font_size_override("font_size", 32)
	column.add_child(title)
	column.add_child(_section("Hudba na gramofonových deskách", VinylRecords.credits()))
	column.add_child(_section("Hudba v menu a na konci večera", TUNE_LINES))
	column.add_child(_section("Písmo na obalech desek", FONT_LINES))

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(footer)
	_back = UiKit.button("Zpět", func() -> void: closed.emit(), true)
	_back.custom_minimum_size.x = 190.0
	footer.add_child(_back)


func focus_back() -> void:
	_back.grab_focus()


## All the lines the sheet shows (tests).
func text() -> String:
	var lines: PackedStringArray = PackedStringArray()
	for label: Label in find_children("*", "Label", true, false):
		lines.append(label.text)
	return "\n".join(lines)


static func _section(heading: String, lines: PackedStringArray) -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var head: Label = Label.new()
	head.text = heading
	head.add_theme_font_size_override("font_size", 20)
	head.add_theme_color_override("font_color", UiKit.COL_ACCENT)
	box.add_child(head)
	var body: Label = Label.new()
	body.text = "\n".join(lines)
	body.add_theme_font_size_override("font_size", 17)
	body.add_theme_color_override("font_color", UiKit.COL_TEXT_DIM)
	box.add_child(body)
	var gap: Control = Control.new()
	gap.custom_minimum_size.y = 8.0
	box.add_child(gap)
	return box
