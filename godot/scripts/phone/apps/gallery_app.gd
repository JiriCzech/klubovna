class_name GalleryApp
extends PhoneApp
## Galerie: the photos of the phone's camera, newest first; a tap shows one big, and from there it can
## be sent into a message thread.

const COLUMNS: int = 3
const GAP: float = 4.0
const BAR_H: float = 92.0               # the bar with the send button under a photo shown big

var _grid: GridContainer = null
var _scroll: ScrollContainer = null
var _empty: Label = null
var _full: TextureRect = null
var _full_page: Control = null
var _thumbs: Dictionary[String, Texture2D] = {}       # file -> small picture
var _tiles: Array[Button] = []
var _files: PackedStringArray = PackedStringArray()
var _shown: String = ""                 # the photo shown big
var _send: Button = null
var _picker: Control = null             # the threads to send the photo to
var _picker_rows: VBoxContainer = null
var _picker_buttons: Dictionary[String, Button] = {}


func build() -> void:
	var page: Panel = Panel.new()
	page.size = size
	page.add_theme_stylebox_override("panel", PhoneUi.box(PhoneUi.COL_PAGE, 0.0))
	add_child(page)
	add_child(PhoneUi.header("Galerie", os.go_home))
	_scroll = ScrollContainer.new()
	_scroll.position = Vector2(0.0, PhoneUi.HEADER_H + GAP)
	_scroll.size = Vector2(size.x, size.y - PhoneUi.HEADER_H - GAP)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override("h_separation", int(GAP))
	_grid.add_theme_constant_override("v_separation", int(GAP))
	_scroll.add_child(_grid)
	_empty = PhoneUi.label("Zatím tu nejsou žádné fotky.", 19, PhoneUi.COL_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_empty.position = Vector2(0.0, size.y * 0.4)
	_empty.size = Vector2(size.x, 30.0)
	add_child(_empty)
	_full_page = ColorRect.new()
	(_full_page as ColorRect).color = Color(0.0, 0.0, 0.0)
	_full_page.size = size
	_full_page.visible = false
	add_child(_full_page)
	_full = TextureRect.new()
	_full.position = Vector2(0.0, PhoneUi.HEADER_H)
	_full.size = Vector2(size.x, size.y - PhoneUi.HEADER_H - BAR_H)
	_full.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_full.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_full_page.add_child(_full)
	_full_page.add_child(PhoneUi.header("Fotka", func() -> void: back(), true))
	_send = PhoneUi.button("Poslat do zpráv", 19, PhoneUi.COL_TEXT_LIGHT, PhoneUi.COL_ACCENT, 22.0, _show_picker)
	_send.name = "Send"
	_send.position = Vector2(60.0, size.y - BAR_H + 20.0)
	_send.size = Vector2(size.x - 120.0, 50.0)
	_full_page.add_child(_send)
	_picker = Panel.new()
	_picker.size = size
	_picker.add_theme_stylebox_override("panel", PhoneUi.box(PhoneUi.COL_PAGE, 0.0))
	_picker.visible = false
	_full_page.add_child(_picker)
	_picker.add_child(PhoneUi.header("Poslat do", func() -> void: back()))
	_picker_rows = VBoxContainer.new()
	_picker_rows.position = Vector2(16.0, PhoneUi.HEADER_H + 12.0)
	_picker_rows.size = Vector2(size.x - 32.0, 0.0)
	_picker_rows.add_theme_constant_override("separation", 8)
	_picker.add_child(_picker_rows)


func opened() -> void:
	refresh()


func back() -> bool:
	if _picker.visible:
		_picker.visible = false
		return true
	if _full_page.visible:
		_full_page.visible = false
		return true
	return false


## Reads the photo folder again.
func refresh() -> void:
	_files = PackedStringArray()
	var folder: String = os.photos_dir()
	if DirAccess.dir_exists_absolute(folder):
		for file: String in DirAccess.get_files_at(folder):
			if file.get_extension().to_lower() == "png":
				_files.append(folder.path_join(file))
	_files.sort()
	_files.reverse()
	for tile: Button in _tiles:
		tile.queue_free()
	_tiles.clear()
	var side: float = floorf((size.x - GAP * (COLUMNS - 1)) / COLUMNS)
	for path: String in _files:
		var tile: Button = Button.new()
		tile.flat = true
		tile.focus_mode = Control.FOCUS_NONE
		tile.custom_minimum_size = Vector2(side, side)
		tile.pressed.connect(show_photo.bind(path))
		var picture: TextureRect = TextureRect.new()
		picture.texture = _thumb(path)
		picture.size = Vector2(side, side)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		picture.clip_contents = true
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(picture)
		_grid.add_child(tile)
		_tiles.append(tile)
	_empty.visible = _files.is_empty()


func photo_count() -> int:
	return _files.size()


func show_photo(path: String) -> void:
	var picture: Image = Image.load_from_file(path)
	if picture == null or picture.is_empty():
		return
	_full.texture = ImageTexture.create_from_image(picture)
	_shown = path
	_picker.visible = false
	_full_page.visible = true


func showing_photo() -> bool:
	return _full_page.visible


## The middle of the first (newest) tile, in screen pixels (for the tests).
func first_tile_center() -> Vector2:
	return PhoneUi.center_of(_tiles[0]) if not _tiles.is_empty() else Vector2(-1.0, -1.0)


## The middle of the send button under a photo shown big, in screen pixels (for the tests).
func send_center() -> Vector2:
	return PhoneUi.center_of(_send)


## The middle of a thread's row in the list to send to, in screen pixels (for the tests).
func send_row_center(thread_id: String) -> Vector2:
	return PhoneUi.center_of(_picker_buttons[thread_id]) if _picker_buttons.has(thread_id) else Vector2(-1.0, -1.0)


## The threads to send the photo to, one row each.
func _show_picker() -> void:
	for child: Node in _picker_rows.get_children():
		child.queue_free()
	_picker_buttons.clear()
	for thread_id: String in os.messages.thread_ids():
		if os.messages.can_type(thread_id):
			continue        # photos do not go to other players
		var row: Button = PhoneUi.button(os.messages.title(thread_id), 20, PhoneUi.COL_TEXT, Color(1.0, 1.0, 1.0), 14.0, _send_to.bind(thread_id))
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.custom_minimum_size = Vector2(size.x - 32.0, 62.0)
		_picker_rows.add_child(row)
		_picker_buttons[thread_id] = row
	_picker.visible = true
	os.play(&"phone_tap")


func _send_to(thread_id: String) -> void:
	_picker.visible = false
	_full_page.visible = false
	os.send_photo(thread_id, _shown)


func _thumb(path: String) -> Texture2D:
	if _thumbs.has(path):
		return _thumbs[path]
	var picture: Image = Image.load_from_file(path)
	if picture == null or picture.is_empty():
		return null
	picture.resize(160, int(160.0 * picture.get_height() / picture.get_width()), Image.INTERPOLATE_BILINEAR)
	var texture: ImageTexture = ImageTexture.create_from_image(picture)
	_thumbs[path] = texture
	return texture
