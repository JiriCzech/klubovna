class_name MessagesApp
extends PhoneApp
## Zprávy: the list of threads and one thread with its bubbles and the replies to pick. The threads
## themselves are `os.messages` (`MessageThreads`).

const BUBBLE_WIDTH: float = 292.0
const PHOTO_WIDTH: float = 168.0        # a sent photo in its bubble
const PICKER_COLUMNS: int = 3
const PICKER_GAP: float = 4.0

var _list_page: Control = null
var _rows: VBoxContainer = null
var _thread_page: Control = null
var _thread_title: Label = null
var _attach_btn: Button = null
var _photo_picker: Control = null
var _picker_grid: GridContainer = null
var _picker_empty: VBoxContainer = null
var _picker_tiles: Array[Button] = []
var _scroll: ScrollContainer = null
var _bubbles: VBoxContainer = null
var _typing: Label = null
var _choices: VBoxContainer = null
var _thread_id: String = ""
var _row_of: Dictionary[String, Control] = {}
var _choice_buttons: Array[Button] = []
var _want_bottom: int = 0
var _photo_thumbs: Dictionary[String, Texture2D] = {}


func build() -> void:
	_list_page = _page()
	_list_page.add_child(PhoneUi.header("Zprávy", os.go_home))
	var list_scroll: ScrollContainer = ScrollContainer.new()
	list_scroll.position = Vector2(0.0, PhoneUi.HEADER_H)
	list_scroll.size = Vector2(size.x, size.y - PhoneUi.HEADER_H)
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_page.add_child(list_scroll)
	_rows = VBoxContainer.new()
	_rows.custom_minimum_size.x = size.x
	_rows.add_theme_constant_override("separation", 0)
	list_scroll.add_child(_rows)

	_thread_page = _page()
	_thread_page.visible = false
	var bar: Control = PhoneUi.header("", _show_list)
	_thread_title = bar.get_node("Title")
	_thread_title.size = Vector2(PhoneUi.SCREEN.x - 178.0, PhoneUi.HEADER_H)
	_attach_btn = PhoneUi.button("Fotka", 16, PhoneUi.COL_ACCENT, Color(1.0, 1.0, 1.0), 14.0, open_photo_picker)
	_attach_btn.name = "AttachPhoto"
	_attach_btn.add_theme_stylebox_override("normal", PhoneUi.box(Color(1.0, 1.0, 1.0), 14.0, 10.0, 5.0, PhoneUi.COL_ACCENT))
	_attach_btn.position = Vector2(size.x - 104.0, 12.0)
	_attach_btn.size = Vector2(92.0, 36.0)
	bar.add_child(_attach_btn)
	_thread_page.add_child(bar)
	_scroll = ScrollContainer.new()
	_scroll.position = Vector2(0.0, PhoneUi.HEADER_H)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_thread_page.add_child(_scroll)
	_bubbles = VBoxContainer.new()
	_bubbles.custom_minimum_size.x = size.x
	_bubbles.add_theme_constant_override("separation", 8)
	_scroll.add_child(_bubbles)
	_typing = PhoneUi.label("", 16, PhoneUi.COL_TEXT_DIM)
	_typing.size = Vector2(size.x - 32.0, 24.0)
	_typing.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER     # the fingers at the left edge cover the corner
	_thread_page.add_child(_typing)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 8)
	_choices.size = Vector2(size.x - 28.0, 0.0)
	_thread_page.add_child(_choices)
	_build_photo_picker()
	os.messages.message_added.connect(_on_message)
	os.messages.typing_changed.connect(_on_typing)
	_fill_list()


func opened() -> void:
	if _thread_page.visible:
		os.messages.viewing = _thread_id
		os.messages.mark_read(_thread_id)
		_fill_thread()
	else:
		_fill_list()


func closed() -> void:
	os.messages.viewing = ""


func back() -> bool:
	if _photo_picker != null and _photo_picker.visible:
		_photo_picker.visible = false
		return true
	if _thread_page.visible:
		_show_list()
		return true
	return false


func tick(_delta: float) -> void:
	if _want_bottom > 0:
		_want_bottom -= 1
		_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


## Opens one thread.
func show_thread(thread_id: String) -> void:
	_thread_id = thread_id
	if _photo_picker != null:
		_photo_picker.visible = false
	_list_page.visible = false
	_thread_page.visible = true
	_thread_title.text = os.messages.title(thread_id)
	os.messages.viewing = thread_id
	os.messages.mark_read(thread_id)
	_fill_thread()


func attach_button_center() -> Vector2:
	return PhoneUi.center_of(_attach_btn) if _attach_btn != null else Vector2(-1.0, -1.0)


func is_photo_picker_open() -> bool:
	return _photo_picker != null and _photo_picker.visible


func open_photo_picker() -> void:
	if _photo_picker == null or _thread_id.is_empty():
		return
	for tile: Button in _picker_tiles:
		tile.queue_free()
	_picker_tiles.clear()
	var files: PackedStringArray = PackedStringArray()
	var folder: String = os.photos_dir()
	if DirAccess.dir_exists_absolute(folder):
		for file: String in DirAccess.get_files_at(folder):
			if file.get_extension().to_lower() == "png":
				files.append(folder.path_join(file))
	files.sort()
	files.reverse()
	var side: float = floorf((size.x - PICKER_GAP * (PICKER_COLUMNS - 1)) / PICKER_COLUMNS)
	for path: String in files:
		var tile: Button = Button.new()
		tile.flat = true
		tile.focus_mode = Control.FOCUS_NONE
		tile.custom_minimum_size = Vector2(side, side)
		tile.pressed.connect(_attach_and_send.bind(path))
		var picture: TextureRect = TextureRect.new()
		picture.texture = _photo_thumb(path)
		picture.size = Vector2(side, side)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		picture.clip_contents = true
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(picture)
		_picker_grid.add_child(tile)
		_picker_tiles.append(tile)
	_picker_empty.visible = files.is_empty()
	_photo_picker.visible = true
	os.play(&"phone_tap")


func _build_photo_picker() -> void:
	_photo_picker = Panel.new()
	_photo_picker.size = size
	_photo_picker.add_theme_stylebox_override("panel", PhoneUi.box(PhoneUi.COL_PAGE, 0.0))
	_photo_picker.visible = false
	_thread_page.add_child(_photo_picker)
	_photo_picker.add_child(PhoneUi.header("Přiložit fotku", func() -> void:
		_photo_picker.visible = false))
	var picker_scroll: ScrollContainer = ScrollContainer.new()
	picker_scroll.position = Vector2(0.0, PhoneUi.HEADER_H + PICKER_GAP)
	picker_scroll.size = Vector2(size.x, size.y - PhoneUi.HEADER_H - PICKER_GAP)
	picker_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_photo_picker.add_child(picker_scroll)
	_picker_grid = GridContainer.new()
	_picker_grid.columns = PICKER_COLUMNS
	_picker_grid.add_theme_constant_override("h_separation", int(PICKER_GAP))
	_picker_grid.add_theme_constant_override("v_separation", int(PICKER_GAP))
	picker_scroll.add_child(_picker_grid)
	_picker_empty = VBoxContainer.new()
	_picker_empty.position = Vector2(36.0, size.y * 0.36)
	_picker_empty.size = Vector2(size.x - 72.0, 140.0)
	_picker_empty.add_theme_constant_override("separation", 16)
	_photo_picker.add_child(_picker_empty)
	var note: Label = PhoneUi.label("Zatím nemáš žádné fotky.", 19, PhoneUi.COL_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_picker_empty.add_child(note)
	var open_cam: Button = PhoneUi.button("Otevřít Foťák", 18, PhoneUi.COL_TEXT_LIGHT, PhoneUi.COL_ACCENT, 18.0, func() -> void:
		_photo_picker.visible = false
		os.open_app(&"camera"))
	open_cam.custom_minimum_size = Vector2(220.0, 46.0)
	_picker_empty.add_child(open_cam)


func _attach_and_send(path: String) -> void:
	_photo_picker.visible = false
	if not _thread_id.is_empty():
		os.send_photo(_thread_id, path)


## The thread on the screen ("" = the list).
func shown_thread() -> String:
	return _thread_id if _thread_page.visible else ""


## The middle of a thread's row in the list, in screen pixels (for the tests).
func row_center(thread_id: String) -> Vector2:
	return PhoneUi.center_of(_row_of[thread_id]) if _row_of.has(thread_id) else Vector2(-1.0, -1.0)


## The middles of the reply buttons, in screen pixels (for the tests).
func choice_centers() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for choice: Button in _choice_buttons:
		out.append(PhoneUi.center_of(choice))
	return out


func _page() -> Control:
	var page: Panel = Panel.new()
	page.size = size
	page.add_theme_stylebox_override("panel", PhoneUi.box(PhoneUi.COL_PAGE, 0.0))
	add_child(page)
	return page


func _show_list() -> void:
	_thread_page.visible = false
	_list_page.visible = true
	os.messages.viewing = ""
	_fill_list()


func _fill_list() -> void:
	for child: Node in _rows.get_children():
		child.queue_free()
	_row_of.clear()
	for thread_id: String in os.messages.thread_ids():
		var row: Button = Button.new()
		row.flat = true
		row.focus_mode = Control.FOCUS_NONE
		row.custom_minimum_size = Vector2(size.x, 84.0)
		row.pressed.connect(show_thread.bind(thread_id))
		_rows.add_child(row)
		_row_of[thread_id] = row
		var members: Array[String] = os.messages.members(thread_id)
		var role: String = members[0] if members.size() == 1 else thread_id
		var face: Control = PhoneUi.avatar(os.messages.title(thread_id), role, 54.0)
		face.position = Vector2(16.0, 15.0)
		row.add_child(face)
		var title: Label = PhoneUi.label(os.messages.title(thread_id), 20, PhoneUi.COL_TEXT)
		title.position = Vector2(84.0, 14.0)
		title.size = Vector2(size.x - 150.0, 28.0)
		title.clip_text = true
		row.add_child(title)
		var all: Array = os.messages.messages(thread_id)
		var last: Dictionary = all[all.size() - 1] if not all.is_empty() else {}
		var preview_text: String = String(last.get("text", ""))
		if preview_text.is_empty() and not String(last.get("photo", "")).is_empty():
			preview_text = "Fotka"
		if bool(last.get("mine", false)):
			preview_text = "Ty: " + preview_text
		var preview: Label = PhoneUi.label(preview_text, 16, PhoneUi.COL_TEXT_DIM)
		preview.position = Vector2(84.0, 44.0)
		preview.size = Vector2(size.x - 150.0, 24.0)
		preview.clip_text = true
		preview.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(preview)
		var count: int = os.messages.unread(thread_id)
		if count > 0:
			var dot: Label = PhoneUi.label(str(count), 15, PhoneUi.COL_TEXT_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
			dot.add_theme_stylebox_override("normal", PhoneUi.box(PhoneUi.COL_ACCENT, 12.0, 7.0, 1.0))
			dot.position = Vector2(size.x - 52.0, 30.0)
			dot.custom_minimum_size = Vector2(26.0, 24.0)
			row.add_child(dot)
		var line: ColorRect = ColorRect.new()
		line.color = PhoneUi.COL_LINE
		line.position = Vector2(84.0, 83.0)
		line.size = Vector2(size.x - 84.0, 1.0)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(line)


func _fill_thread() -> void:
	for child: Node in _bubbles.get_children():
		child.queue_free()
	var top_gap: Control = Control.new()
	top_gap.custom_minimum_size.y = 4.0
	_bubbles.add_child(top_gap)
	for message: Variant in os.messages.messages(_thread_id):
		_add_bubble(message)
	_update_bottom()


func _add_bubble(message: Dictionary) -> void:
	var mine: bool = bool(message["mine"])
	var group: bool = os.messages.members(_thread_id).size() > 1
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 0)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var edge: Control = Control.new()
	edge.custom_minimum_size.x = 14.0
	var bubble: PanelContainer = PanelContainer.new()
	bubble.add_theme_stylebox_override("panel", PhoneUi.box(PhoneUi.COL_BUBBLE_MINE if mine else PhoneUi.COL_BUBBLE_THEIRS, 18.0, 14.0, 9.0))
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	bubble.add_child(column)
	if group and not mine:
		var sender: Label = PhoneUi.label(String(message["name"]), 14, PhoneUi.role_color(String(message["from"])))
		column.add_child(sender)
	var photo: String = String(message.get("photo", ""))
	if not photo.is_empty():
		var thumb: Texture2D = _photo_thumb(photo)
		var picture: TextureRect = TextureRect.new()
		picture.texture = thumb
		var tall: float = float(thumb.get_height()) / float(thumb.get_width()) if thumb != null else 1.4
		picture.custom_minimum_size = Vector2(PHOTO_WIDTH, PHOTO_WIDTH * tall)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(picture)
	if photo.is_empty() or not String(message["text"]).is_empty():
		var words: Label = PhoneUi.label(String(message["text"]), 19, PhoneUi.COL_TEXT_LIGHT if mine else PhoneUi.COL_TEXT)
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var font: Font = words.get_theme_default_font()
		var natural: float = font.get_string_size(words.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x + 2.0
		words.custom_minimum_size.x = minf(natural, BUBBLE_WIDTH)
		column.add_child(words)
	if mine:
		line.add_child(spacer)
		line.add_child(bubble)
		line.add_child(edge)
	else:
		line.add_child(edge)
		line.add_child(bubble)
		line.add_child(spacer)
	_bubbles.add_child(line)
	_want_bottom = 2


## The typing line and the replies under the bubbles; the bubbles take the rest of the page.
func _update_bottom() -> void:
	for choice: Button in _choice_buttons:
		choice.queue_free()
	_choice_buttons.clear()
	var options: PackedStringArray = os.messages.choices(_thread_id)
	for index: int in range(options.size()):
		var reply: Button = PhoneUi.button(options[index], 18, PhoneUi.COL_ACCENT, Color(1.0, 1.0, 1.0), 16.0, _choose.bind(index))
		reply.add_theme_stylebox_override("normal", PhoneUi.box(Color(1.0, 1.0, 1.0), 16.0, 14.0, 10.0, PhoneUi.COL_ACCENT))
		reply.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		reply.custom_minimum_size.x = size.x - 28.0
		_choices.add_child(reply)
		_choice_buttons.append(reply)
	var replies_height: float = 0.0
	for reply: Button in _choice_buttons:
		replies_height += reply.get_combined_minimum_size().y + 8.0
	var typing_height: float = 26.0
	_choices.position = Vector2(14.0, size.y - replies_height - 6.0)
	_typing.position = Vector2(18.0, _choices.position.y - typing_height)
	_scroll.size = Vector2(size.x, _typing.position.y - PhoneUi.HEADER_H)
	_on_typing(_thread_id, os.messages.typing(_thread_id))
	_want_bottom = 2


## A small picture of a sent photo (kept), or none when the file is gone.
func _photo_thumb(path: String) -> Texture2D:
	if _photo_thumbs.has(path):
		return _photo_thumbs[path]
	if not FileAccess.file_exists(path):
		return null
	var picture: Image = Image.load_from_file(path)
	if picture == null or picture.is_empty():
		return null
	picture.resize(int(PHOTO_WIDTH), int(PHOTO_WIDTH * picture.get_height() / picture.get_width()), Image.INTERPOLATE_BILINEAR)
	var texture: ImageTexture = ImageTexture.create_from_image(picture)
	_photo_thumbs[path] = texture
	return texture


func _choose(index: int) -> void:
	if os.messages.choose(_thread_id, index):
		os.play(&"phone_tap")


func _on_message(thread_id: String, message: Dictionary) -> void:
	if not visible or not _thread_page.visible or thread_id != _thread_id:
		if visible and _list_page.visible:
			_fill_list()
		return
	_add_bubble(message)
	_update_bottom()


func _on_typing(thread_id: String, who: String) -> void:
	if thread_id != _thread_id:
		return
	_typing.text = "" if who.is_empty() else "%s píše…" % os.messages.name_of(who)
