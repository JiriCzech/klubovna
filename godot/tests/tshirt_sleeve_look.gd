extends SceneTree
## Look-check of the short sleeve: every body type sits at the card table in the T-shirt, once with
## the hands resting on the table and once holding a card. The skin is drawn red and the shirt pale,
## so skin that comes through the cloth shows at once. Saves the table view and close-ups of both
## shoulders from four sides. Needs a window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/tshirt_sleeve_look.gd -- --out=<dir>
##
## Prints TSHIRT_LOOK_OK <pictures>; the pictures are judged by eye.

const SEAT: String = "west"
const VIEW_SEAT: String = "south"
const SEAT_FORWARD: float = 0.04        # as in the game: the sitting pose keeps the hips in front of the seat centre
const SETTLE_FRAMES: int = 30
const SKIN: Color = Color(1.0, 0.0, 0.0)
const SHIRT: Color = Color(0.72, 0.80, 0.88)

var _out: String = ""
var _room: ClubhouseRoom = null
var _camera: Camera3D = null
var _center: Vector3 = Vector3.ZERO
var _shots: int = 0


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	var edition: CardEdition = CardEdition.load_edition()
	_room = ClubhouseRoom.new()
	root.add_child(_room)
	if catalog == null or edition == null or _room.data.is_empty():
		print("TSHIRT_LOOK_FAIL catalog, edition or room did not load")
		quit(1)
		return
	CardArt.use(edition)
	_center = _room.table_center()
	_camera = Camera3D.new()
	_camera.near = 0.03
	_camera.far = 40.0
	root.add_child(_camera)
	_camera.make_current()

	for option: Dictionary in catalog.axis_options("body"):
		var body: String = String(option["id"])
		for holding: bool in [false, true]:
			var who: Dictionary = await _seat(catalog, body, holding)
			await _frames(SETTLE_FRAMES)
			var tag: String = "%s_%s" % [body, "hold" if holding else "rest"]
			_camera.fov = CardTable.FOCUS_FOV
			_camera.global_transform = CardTable.focus_view(_center, _seat_dir(VIEW_SEAT))
			await _shot(tag + "_0_table_view")
			var rig: CharacterRig = who["rig"]
			var left: Vector3 = (who["Left"] as Node3D).global_position
			var right: Vector3 = (who["Right"] as Node3D).global_position
			var chest: Vector3 = (left + right) * 0.5 - Vector3.UP * 0.06
			var to_table: Vector3 = _center - rig.global_position
			to_table = Vector3(to_table.x, 0.0, to_table.z).normalized()
			_camera.fov = 40.0
			_look_from(chest + to_table * 0.95 + Vector3.UP * 0.22, chest)
			await _shot(tag + "_1_from_table")
			_look_from(chest + _seat_dir(VIEW_SEAT) * 0.80 + to_table * 0.45 + Vector3.UP * 0.20, chest)
			await _shot(tag + "_2_from_south")
			_look_from(chest - _seat_dir(VIEW_SEAT) * 0.80 + to_table * 0.45 + Vector3.UP * 0.20, chest)
			await _shot(tag + "_3_from_north")
			_look_from(chest + to_table * 0.40 + Vector3.UP * 0.95, chest)
			await _shot(tag + "_4_from_above")
			for side: String in ["Left", "Right"]:
				var shoulder: Vector3 = left if side == "Left" else right
				var out: Vector3 = (shoulder - (right if side == "Left" else left)).normalized()
				var at: Vector3 = shoulder + to_table * 0.06 - Vector3.UP * 0.05
				var side_tag: String = "%s_%s" % [tag, side.to_lower()]
				_look_from(at + to_table * 0.42 + out * 0.30 + Vector3.UP * 0.12, at)
				await _shot(side_tag + "_5_front_out")
				_look_from(at + to_table * 0.50 - out * 0.12 + Vector3.UP * 0.05, at)
				await _shot(side_tag + "_6_front_in")
				_look_from(at - to_table * 0.34 + out * 0.40 + Vector3.UP * 0.16, at)
				await _shot(side_tag + "_7_back_out")
			rig.queue_free()
			if who["card"] != null:
				(who["card"] as Node).queue_free()
			await _frames(2)
	print("TSHIRT_LOOK_OK %d pictures" % _shots)
	quit(0)


## Seats a character of `body` in the T-shirt. Returns {rig, card, Left, Right}: the last two follow the upper arms.
func _seat(catalog: CharacterCatalog, body: String, holding: bool) -> Dictionary:
	var look: CharacterAppearance = CharacterGenerator.random_appearance(41, catalog, [CharacterAge.DEFAULT_AGE])
	look.body_type = body
	look.hoodie_id = "tshirt_basic"
	look.hoodie_color = SHIRT
	look.hoodie_accent_color = SHIRT.darkened(0.25)
	look.skin_color = SKIN
	look.hat_id = "none"
	var rig: CharacterRig = CharacterRig.new()
	rig.appearance = look
	rig.initial_animation = CharacterRig.ANIM_SIT_TABLE
	rig.transform = _room.seat_transform(SEAT).translated_local(Vector3(0.0, 0.0, SEAT_FORWARD))
	root.add_child(rig)
	ClubhouseRoom.mark_dynamic(rig)
	rig.set_hand_rest_height(_center.y)
	await _frames(4)
	var skel: Skeleton3D = rig.get_skeleton()
	var out: Dictionary = {"rig": rig, "card": null}
	for side: String in ["Left", "Right"]:
		var probe: BoneAttachment3D = BoneAttachment3D.new()
		skel.add_child(probe)
		probe.bone_idx = skel.find_bone(side + "UpperArm")
		out[side] = probe
	if holding:
		var hold: CharacterCardHold = rig.card_hold()
		var card: MeshInstance3D = MeshInstance3D.new()
		card.mesh = CardArt.card_mesh(CardArt.BLANK)
		card.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
		root.add_child(card)
		hold.goal = CardTable.hold_place(hold, _center, _seat_dir(SEAT), false)
		hold.card = card
		hold.weight = 1.0
		hold.attach = 1.0
		out["card"] = card
	return out


func _seat_dir(seat_id: String) -> Vector3:
	var offset: Vector3 = _room.seat_transform(seat_id).origin - _center
	return Vector3(offset.x, 0.0, offset.z).normalized()


func _look_from(eye: Vector3, at: Vector3) -> void:
	_camera.global_transform = Transform3D(Basis.IDENTITY, eye).looking_at(at, Vector3.UP)


func _frames(count: int) -> void:
	for index: int in range(count):
		await process_frame


func _shot(shot_name: String) -> void:
	await _frames(2)
	await RenderingServer.frame_post_draw
	_shots += 1
	if not _out.is_empty():
		root.get_texture().get_image().save_png(_out.path_join("%s.png" % shot_name))
