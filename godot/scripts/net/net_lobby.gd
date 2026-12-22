class_name NetLobby
extends PanelContainer
## "Hra po síti" in the title menu: create a game or join one by its address, see who is in, start the evening.

signal closed

const WIDTH: float = 560.0
const SAVE_FILE: String = "user://net.json"
const TEXT_ALONE: String = "Počkej, až se někdo připojí."
const TEXT_WAIT_HOST: String = "Hru spustí ten, kdo ji založil."

## Why the last game ended, said when the menu opens again ("" = nothing to say).
static var last_words: String = ""

var _pages: Dictionary[String, VBoxContainer] = {}
var _address: LineEdit = null
var _status: Label = null
var _join_button: Button = null
var _host_button: Button = null
var _address_lines: Label = null
var _players: VBoxContainer = null
var _start_row: VBoxContainer = null
var _start_button: Button = null
var _late_button: Button = null
var _wait_line: Label = null


func _ready() -> void:
	add_theme_stylebox_override("panel", UiKit.panel_style())
	var column: VBoxContainer = VBoxContainer.new()
	column.custom_minimum_size.x = WIDTH
	column.add_theme_constant_override("separation", 14)
	add_child(column)
	var title: Label = Label.new()
	title.text = "Hra po síti"
	title.add_theme_font_size_override("font_size", 32)
	column.add_child(title)
	_build_door(column)
	_build_room(column)
	_status = _line(column, "", UiKit.COL_ACCENT)
	_status.visible = false
	column.add_child(UiKit.button("Zpět", back))
	Net.joined.connect(func() -> void: _show("room"))
	Net.failed.connect(_on_failed)
	Net.lobby_changed.connect(_refresh)
	_show("door")


func _line(parent: Control, text: String, color: Color = UiKit.COL_TEXT_DIM) -> Label:
	var line: Label = Label.new()
	line.text = text
	line.add_theme_color_override("font_color", color)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.custom_minimum_size.x = WIDTH
	parent.add_child(line)
	return line


func _page(parent: Control, page_name: String) -> VBoxContainer:
	var page: VBoxContainer = VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	parent.add_child(page)
	_pages[page_name] = page
	return page


## The first page: create or join.
func _build_door(parent: Control) -> void:
	var page: VBoxContainer = _page(parent, "door")
	_host_button = UiKit.button("Založit hru", host_game, true)
	page.add_child(_host_button)
	var gap: Control = Control.new()
	gap.custom_minimum_size.y = 8.0
	page.add_child(gap)
	_line(page, "Adresa toho, kdo hru založil")
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	page.add_child(row)
	_address = LineEdit.new()
	_address.placeholder_text = "192.168.0.10"
	_address.max_length = 40
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address.custom_minimum_size.y = 52.0
	_address.text = _saved_address()
	_address.text_submitted.connect(func(_text: String) -> void: _join())
	_address.add_theme_stylebox_override("normal", UiKit.box(UiKit.COL_BUTTON, 8))
	_address.add_theme_stylebox_override("focus", UiKit.box(UiKit.COL_BUTTON, 8, UiKit.COL_ACCENT))
	row.add_child(_address)
	_join_button = UiKit.button("Připojit se", _join)
	row.add_child(_join_button)


## The second page: who is in the game.
func _build_room(parent: Control) -> void:
	var page: VBoxContainer = _page(parent, "room")
	_address_lines = _line(page, "", UiKit.COL_TEXT)
	_address_lines.add_theme_font_size_override("font_size", 24)
	_players = VBoxContainer.new()
	_players.add_theme_constant_override("separation", 6)
	page.add_child(_players)
	_start_row = VBoxContainer.new()
	_start_row.add_theme_constant_override("separation", 10)
	page.add_child(_start_row)
	_start_button = UiKit.button("Nový večer", func() -> void: Net.start_game(EveningStart.Mode.ARRIVED), true)
	_start_row.add_child(_start_button)
	_late_button = UiKit.button("Začít až koncem večera", func() -> void: Net.start_game(EveningStart.Mode.TURN))
	_start_row.add_child(_late_button)
	_wait_line = _line(page, TEXT_WAIT_HOST)


func focus_first() -> void:
	_say("")
	if Net.is_on():
		_show("room")
	else:
		_show("door")
		_say(last_words)
		last_words = ""
		_host_button.grab_focus()


func _show(page_name: String) -> void:
	for page: String in _pages:
		_pages[page].visible = page == page_name
	_join_button.disabled = false
	_host_button.disabled = false
	if page_name == "room":
		_say("")
		_refresh()
		if Net.is_host():
			_start_button.grab_focus()


func _refresh() -> void:
	if not Net.is_on():
		_show_page_only("door")
		return
	for child: Node in _players.get_children():
		child.queue_free()
	for participant: int in Net.ids():
		var line: Label = Label.new()
		line.text = "%d.  %s%s" % [participant, Net.name_of(participant), "  (ty)" if participant == Net.my_id() else ""]
		line.add_theme_font_size_override("font_size", 22)
		_players.add_child(line)
	var alone: bool = Net.players.size() < 2
	_start_row.visible = Net.is_host()
	_start_button.disabled = alone
	_late_button.disabled = alone
	_wait_line.text = TEXT_ALONE if Net.is_host() else TEXT_WAIT_HOST
	_wait_line.visible = alone or not Net.is_host()
	_address_lines.visible = Net.is_host()
	if Net.is_host():
		var addresses: PackedStringArray = Net.local_addresses()
		_address_lines.text = "Adresa: %s" % (" nebo ".join(addresses) if not addresses.is_empty() else "nejsi připojený k síti")


func _show_page_only(page_name: String) -> void:
	for page: String in _pages:
		_pages[page].visible = page == page_name
	_join_button.disabled = false
	_host_button.disabled = false


func host_game() -> void:
	_say("")
	if Net.host(_my_name(), _my_look()):
		_show("room")


func _join() -> void:
	_say("")
	_save_address(_address.text.strip_edges())
	if Net.join(_address.text, _my_name(), _my_look()):
		_join_button.disabled = true
		_host_button.disabled = true
		_say("Připojuju se…")


func _on_failed(reason: String) -> void:
	_show_page_only("door")
	_say(reason)


func _say(text: String) -> void:
	_status.text = text
	_status.visible = not text.is_empty()


func back() -> void:
	var was_in: bool = Net.is_on()
	Net.leave()
	_say("")
	_show("door")
	if not was_in:
		closed.emit()


static func _my_character() -> CharacterAppearance:
	var saved: CharacterAppearance = CharacterStore.load_character()
	return saved if saved != null else CharacterAppearance.new()


static func _my_name() -> String:
	return _my_character().display_name


static func _my_look() -> Dictionary:
	return _my_character().to_dict()


static func _saved_address() -> String:
	if not FileAccess.file_exists(SAVE_FILE):
		return ""
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_FILE))
	return String((parsed as Dictionary).get("address", "")) if parsed is Dictionary else ""


static func _save_address(address: String) -> void:
	var file: FileAccess = FileAccess.open(SAVE_FILE, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"address": address}))
