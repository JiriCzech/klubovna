class_name GalleryApp
extends PhoneApp
## Galerie: the photos of the phone's camera, newest first; a tap shows one big.

const COLUMNS: int = 3
const GAP: float = 4.0

var _grid: GridContainer = null
var _scroll: ScrollContainer = null
var _empty: Label = null
var _full: TextureRect = null
var _full_page: Control = null
var _thumbs: Dictionary[String, Texture2D] = {}       # file -> small picture
var _tiles: Array[Button] = []
var _files: PackedStringArray = PackedStringArray()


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
	_full.size = Vector2(size.x, size.y - PhoneUi.HEADER_H)
	_full.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_full.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_full_page.add_child(_full)
	_full_page.add_child(PhoneUi.header("Fotka", func() -> void: back(), true))


func opened() -> void:
	refresh()


func back() -> bool:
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
	_full_page.visible = true


func showing_photo() -> bool:
	return _full_page.visible


## The middle of the first (newest) tile, in screen pixels (for the tests).
func first_tile_center() -> Vector2:
	return PhoneUi.center_of(_tiles[0]) if not _tiles.is_empty() else Vector2(-1.0, -1.0)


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
