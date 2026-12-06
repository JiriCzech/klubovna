class_name CameraApp
extends PhoneApp
## Foťák: a camera at the back of the phone (`os.lens`) shows the room live; the shutter saves the
## picture as a PNG into the phone's photo folder, with the names of what it shows in a JSON file of the
## same name (`subjects_of`). It renders only while it is on the screen. The game's camera mode walks and
## aims with it (`PhoneCarry`); the wheel zooms there.

const FOV: float = 64.0
const ZOOM_MOST: float = 4.0            # the lens zooms in up to this many times ...
const ZOOM_STEP: float = 1.25           # ... by this factor a step
const SUBJECT_FAR: float = 9.0          # a subject farther than this is not in a photo
const SUBJECT_SLACK: float = 0.45       # a hit this close before a subject's point still counts as seeing it

## The file of the last photo ("" before the first one) and the names of what it shows.
var last_photo: String = ""
var last_subjects: PackedStringArray = PackedStringArray()
## How many times the lens zooms in now (1 = not at all).
var zoom: float = 1.0

var _view: SubViewport = null
var _camera: Camera3D = null
var _finder: TextureRect = null
var _flash: ColorRect = null
var _shutter: Button = null
var _thumb: Button = null
var _thumb_picture: TextureRect = null
var _zoom_label: Label = null


func build() -> void:
	var page: ColorRect = ColorRect.new()
	page.color = Color(0.0, 0.0, 0.0)
	page.size = size
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(page)
	_view = SubViewport.new()
	_view.name = "Lens"
	_view.size = Vector2i(size)
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.audio_listener_enable_3d = false
	add_child(_view)
	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.near = 0.03
	_camera.far = 40.0
	_view.add_child(_camera)
	_finder = TextureRect.new()
	_finder.name = "Finder"
	_finder.texture = _view.get_texture()
	_finder.size = size
	_finder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_finder)
	var strip: ColorRect = ColorRect.new()
	strip.color = Color(0.0, 0.0, 0.0, 0.55)
	strip.position = Vector2(0.0, size.y - 132.0)
	strip.size = Vector2(size.x, 132.0)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(strip)
	_shutter = Button.new()
	_shutter.name = "Shutter"
	_shutter.flat = true
	_shutter.focus_mode = Control.FOCUS_NONE
	_shutter.size = Vector2(84.0, 84.0)
	_shutter.position = Vector2((size.x - 84.0) * 0.5, size.y - 108.0)
	_shutter.pressed.connect(take_photo)
	_shutter.draw.connect(func() -> void:
		var middle: Vector2 = _shutter.size * 0.5
		_shutter.draw_arc(middle, 38.0, 0.0, TAU, 48, Color.WHITE, 4.0, true)
		_shutter.draw_circle(middle, 31.0, Color(1.0, 1.0, 1.0, 0.92 if not _shutter.is_pressed() else 0.6), true, -1.0, true))
	add_child(_shutter)
	_zoom_label = PhoneUi.label("1×", 19, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_zoom_label.name = "Zoom"
	_zoom_label.position = Vector2(size.x - 104.0, size.y - 81.0)
	_zoom_label.size = Vector2(70.0, 30.0)
	_zoom_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_zoom_label)
	_thumb = Button.new()
	_thumb.name = "Thumb"
	_thumb.flat = true
	_thumb.focus_mode = Control.FOCUS_NONE
	_thumb.size = Vector2(58.0, 58.0)
	_thumb.position = Vector2(34.0, size.y - 95.0)
	_thumb.pressed.connect(func() -> void: os.open_app(&"gallery"))
	add_child(_thumb)
	_thumb_picture = TextureRect.new()
	_thumb_picture.size = _thumb.size
	_thumb_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumb_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_thumb_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thumb.add_child(_thumb_picture)
	_flash = ColorRect.new()
	_flash.color = Color(1.0, 1.0, 1.0, 0.0)
	_flash.size = size
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)
	var back_bar: Control = PhoneUi.header("Foťák", os.go_home, true)
	back_bar.modulate.a = 0.85
	add_child(back_bar)


func opened() -> void:
	if os.camera_world == null or os.lens == null:
		return
	_view.world_3d = os.camera_world
	zoom_by(-100)
	_follow()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func closed() -> void:
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED


func key(keycode: Key) -> bool:
	if keycode == KEY_ENTER or keycode == KEY_KP_ENTER or keycode == KEY_SPACE:
		take_photo()
		return true
	return false


func tick(_delta: float) -> void:
	if visible and os.awake:
		_follow()


## Saves what the camera sees now; returns the file ("" when it could not be saved).
func take_photo() -> String:
	if _view.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
		return ""
	var picture: Image = _view.get_texture().get_image()
	if picture == null or picture.is_empty():
		return ""
	picture.convert(Image.FORMAT_RGB8)
	var folder: String = os.photos_dir()
	DirAccess.make_dir_recursive_absolute(folder)
	var stamp: String = Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	var path: String = folder.path_join("foto_%s_%03d.png" % [stamp, Time.get_ticks_msec() % 1000])
	if picture.save_png(path) != OK:
		return ""
	last_photo = path
	last_subjects = _subjects_in_view()
	var notes: FileAccess = FileAccess.open(path.get_basename() + ".json", FileAccess.WRITE)
	if notes != null:
		notes.store_string(JSON.stringify({"subjects": last_subjects}))
		notes.close()
	var small: Image = picture.duplicate()
	small.resize(116, int(116.0 * picture.get_height() / picture.get_width()), Image.INTERPOLATE_BILINEAR)
	_thumb_picture.texture = ImageTexture.create_from_image(small)
	_flash.color.a = 0.85
	create_tween().tween_property(_flash, "color:a", 0.0, 0.25)
	os.play(&"phone_shutter")
	return path


## Zooms the lens in (positive steps) or out, between 1× and `ZOOM_MOST`.
func zoom_by(steps: int) -> void:
	zoom = clampf(zoom * pow(ZOOM_STEP, steps), 1.0, ZOOM_MOST)
	_camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(FOV) * 0.5) / zoom))
	_zoom_label.text = ("%.1f×" % zoom).replace(".", ",").replace(",0×", "×")


## The names of what a photo shows (from the JSON file next to it); none for an unknown photo.
static func subjects_of(path: String) -> PackedStringArray:
	var notes: String = path.get_basename() + ".json"
	if not FileAccess.file_exists(notes):
		return PackedStringArray()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(notes))
	if not parsed is Dictionary or not (parsed as Dictionary).get("subjects", null) is Array:
		return PackedStringArray()
	return PackedStringArray((parsed as Dictionary)["subjects"])


## The middle of the shutter, in screen pixels (for the tests).
func shutter_center() -> Vector2:
	return PhoneUi.center_of(_shutter)


## The live picture (for the tests).
func finder_image() -> Image:
	return _view.get_texture().get_image()


func _follow() -> void:
	if os.lens != null and is_instance_valid(os.lens):
		_camera.global_transform = os.lens.global_transform


## The subjects (`PhoneOS.photo_subjects`) the lens sees now: in its view, near enough, and not hidden
## behind something (a ray from the lens reaches the subject, or hits the subject itself).
func _subjects_in_view() -> PackedStringArray:
	var seen: PackedStringArray = PackedStringArray()
	if os.camera_world == null:
		return seen
	var space: PhysicsDirectSpaceState3D = os.camera_world.direct_space_state
	var eye: Vector3 = _camera.global_position
	for subject: String in os.photo_subjects:
		var spot: Node3D = os.photo_subjects[subject]
		if spot == null or not is_instance_valid(spot) or not spot.is_visible_in_tree():
			continue
		var point: Vector3 = spot.global_position
		var distance: float = eye.distance_to(point)
		if distance > SUBJECT_FAR or not _camera.is_position_in_frustum(point):
			continue
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, point)
		query.exclude = os.photo_exclude
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty() or eye.distance_to(hit["position"]) >= distance - SUBJECT_SLACK \
				or (hit["collider"] is Node and (hit["collider"] as Node).is_ancestor_of(spot)):
			seen.append(subject)
	return seen
