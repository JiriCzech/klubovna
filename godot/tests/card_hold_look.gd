extends SceneTree
## Look-check of the card hold: every body type sits at the table and holds a card, the friends at 25 as in the game,
## the local player at every age in turn (15 to 80, the creator offers them all). Saves screenshots
## (from the table view, from the holder's eyes, from the front and from the side) and checks the grip
## by numbers. Needs a window, so not headless:
##
##   godot --path godot --resolution 1280x720 --script res://tests/card_hold_look.gd -- --out=<dir>
##
## Prints CARD_HOLD_OK <checks> or CARD_HOLD_FAIL with the failed checks; exit code 0 or 1.

const FRIEND_SEATS: PackedStringArray = ["north", "east", "west"]
const LOCAL_SEAT: String = "south"
const SEAT_FORWARD: float = 0.04        # as in the game: the sitting pose keeps the hips in front of the seat centre
const SETTLE_FRAMES: int = 30
## The fingers and the thumb lie at least this far from the middle of the card's thickness.
const CLEAR_OF_CARD: float = 0.004
## The card may sit this far from where it was asked to be (the arm reaches the hold).
const REACH_SLACK: float = 0.005

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()
var _out: String = ""
var _room: ClubhouseRoom = null
var _camera: Camera3D = null
var _center: Vector3 = Vector3.ZERO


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
	_check(catalog != null and edition != null and not _room.data.is_empty(), "catalog, edition and room load")
	if not _failures.is_empty():
		_finish()
		return
	CardArt.use(edition)
	_center = _room.table_center()
	_camera = Camera3D.new()
	_camera.near = 0.03
	_camera.far = 40.0
	root.add_child(_camera)
	_camera.make_current()

	var bodies: PackedStringArray = PackedStringArray()
	for option: Dictionary in catalog.axis_options("body"):
		bodies.append(String(option["id"]))
	_check(bodies.size() >= FRIEND_SEATS.size(), "at least three body types")

	# Friends: one body type on each of the three far seats, each with a card in the hand.
	var friends: Array[Dictionary] = []
	for index: int in range(FRIEND_SEATS.size()):
		friends.append(await _seat(catalog, bodies[index % bodies.size()], CharacterAge.DEFAULT_AGE, FRIEND_SEATS[index], 30 + index,
				CardArt.BLANK, false))
	await _frames(SETTLE_FRAMES)
	_table_view(_seat_dir(LOCAL_SEAT))
	await _shot("friends_table_view")
	for friend: Dictionary in friends:
		_grip_checks(friend)
		await _close_ups(friend)
		(friend["rig"] as Node).queue_free()
		(friend["card"] as Node).queue_free()

	# The local player: every body type in turn on the near seat, each at the next age, seen from the table view.
	for index: int in range(bodies.size()):
		var age: int = CharacterAge.STEPS[index % CharacterAge.STEPS.size()]
		var me: Dictionary = await _seat(catalog, bodies[index], age, LOCAL_SEAT, 50 + index, 13 + 7, true)
		await _frames(SETTLE_FRAMES)
		_grip_checks(me)
		_table_view(_seat_dir(LOCAL_SEAT))
		await _shot("local_%s_table_view" % me["body"])
		var card: Node3D = me["card"]
		var corners_in: bool = true
		for corner: Vector3 in _card_corners(card):
			corners_in = corners_in and not _camera.is_position_behind(corner) \
					and Rect2(Vector2.ZERO, Vector2(root.size)).has_point(_camera.unproject_position(corner))
		_check(corners_in, "%s local: the whole held card is in the table view" % me["body"])
		await _close_ups(me)
		(me["rig"] as Node).queue_free()
		card.queue_free()
	_finish()


## Seats a character of `body` and `age` and puts a card in its hand. Returns {body, age, seat, rig, hold, card, goal}.
func _seat(catalog: CharacterCatalog, body: String, age: int, seat_id: String, seed_value: int, face: int, local: bool) -> Dictionary:
	var look: CharacterAppearance = CharacterGenerator.random_appearance(seed_value, catalog, [age])
	look.body_type = body
	var rig: CharacterRig = CharacterRig.new()
	rig.appearance = look
	rig.initial_animation = CharacterRig.ANIM_SIT_TABLE
	rig.transform = _room.seat_transform(seat_id).translated_local(Vector3(0.0, 0.0, SEAT_FORWARD))
	root.add_child(rig)
	ClubhouseRoom.mark_dynamic(rig)
	rig.set_hand_rest_height(_center.y)
	rig.set_head_hidden(local)
	await _frames(4)
	var hold: CharacterCardHold = rig.card_hold()
	# The skeleton hands out its poses without the modifiers; bone attachments get them with the hold.
	var skel: Skeleton3D = rig.get_skeleton()
	var probes: Dictionary[String, BoneAttachment3D] = {}
	for bone: int in range(skel.get_bone_count()):
		var bone_name: String = skel.get_bone_name(bone)
		if bone_name.begins_with("Right") and (bone_name.contains("Proximal") or bone_name.contains("Intermediate") or bone_name.contains("Distal")):
			var probe: BoneAttachment3D = BoneAttachment3D.new()
			skel.add_child(probe)
			probe.bone_idx = bone
			probes[bone_name] = probe
	var card: MeshInstance3D = MeshInstance3D.new()
	card.mesh = CardArt.card_mesh(face)
	card.layers = ClubhouseRoom.LAYER_STATIC | ClubhouseRoom.LAYER_DYNAMIC
	root.add_child(card)
	var goal: Transform3D = CardTable.hold_place(hold, _center, _seat_dir(seat_id), local)
	hold.goal = goal
	hold.card = card
	hold.weight = 1.0
	hold.attach = 1.0
	return {"body": body, "age": age, "seat": seat_id, "rig": rig, "hold": hold, "card": card, "goal": goal, "local": local,
		"probes": probes}


func _seat_dir(seat_id: String) -> Vector3:
	var offset: Vector3 = _room.seat_transform(seat_id).origin - _center
	return Vector3(offset.x, 0.0, offset.z).normalized()


func _table_view(dir: Vector3) -> void:
	_camera.fov = CardTable.FOCUS_FOV
	_camera.global_transform = CardTable.focus_view(_center, dir)


## Three pictures of one hand: what the holder sees, the hand from the far side, and from its right.
func _close_ups(who: Dictionary) -> void:
	var card: Node3D = who["card"]
	var at: Vector3 = card.global_position - card.global_basis.z * -0.03     # a little below the card's middle
	var face: Vector3 = card.global_basis.y
	var side: Vector3 = card.global_basis.x
	var tag: String = "%s_%s" % ["local" if bool(who["local"]) else "friend", who["body"]]
	_camera.fov = 40.0
	# A friend's head is close behind this place; the nearer camera stays in front of the face.
	_look_from(at + face * (0.42 if bool(who["local"]) else 0.2) + Vector3.UP * 0.05, at)
	await _shot(tag + "_1_eye")
	_look_from(at - face * 0.42 + Vector3.UP * 0.10, at)
	await _shot(tag + "_2_far")
	_look_from(at + side * 0.42 + Vector3.UP * 0.06, at)
	await _shot(tag + "_3_right")
	_look_from(at - side * 0.42 + Vector3.UP * 0.06, at)
	await _shot(tag + "_4_left")


func _look_from(eye: Vector3, at: Vector3) -> void:
	_camera.global_transform = Transform3D(Basis.IDENTITY, eye).looking_at(at, Vector3.UP)


## The grip by numbers, in the space of the card (X width, +Y out of the face, -Z to the top edge).
func _grip_checks(who: Dictionary) -> void:
	var tag: String = "%s %d on %s" % [who["body"], who["age"], who["seat"]]
	var card: Node3D = who["card"]
	var goal: Transform3D = who["goal"]
	var probes: Dictionary[String, BoneAttachment3D] = who["probes"]
	var gap: float = card.global_position.distance_to(goal.origin)
	_check(gap <= REACH_SLACK, "%s: the arm reaches the hold (card %.1f mm from its place)" % [tag, gap * 1000.0])
	var tilt: float = rad_to_deg(card.global_basis.y.angle_to(goal.basis.y))
	_check(tilt <= 2.0, "%s: the card faces the holder (%.1f degrees off)" % [tag, tilt])
	var half: Vector2 = CardArt.CARD_SIZE * 0.5
	var report: PackedStringArray = PackedStringArray()
	for bone_name: String in probes:
		# The joint and two points along the bone towards its tip.
		var pose: Transform3D = probes[bone_name].global_transform
		for along: float in [0.0, 0.015, 0.03]:
			var point: Vector3 = card.global_transform.affine_inverse() * (pose.origin + pose.basis.y.normalized() * along)
			if absf(point.x) > half.x or absf(point.z) > half.y:
				continue
			report.append("%s+%d %.1f" % [bone_name.trim_prefix("Right"), int(along * 1000.0), point.y * 1000.0])
			var thumb: bool = bone_name.contains("Thumb")
			if thumb:
				_check(point.y >= CLEAR_OF_CARD, "%s: %s (+%d mm) lies on the face of the card (%.1f mm)" % [tag, bone_name, int(along * 1000.0), point.y * 1000.0])
			else:
				_check(point.y <= -CLEAR_OF_CARD, "%s: %s (+%d mm) lies behind the card (%.1f mm)" % [tag, bone_name, int(along * 1000.0), point.y * 1000.0])
	print("GRIP %s: card gap %.1f mm, tilt %.1f deg; bones over the card (mm from its middle plane): %s" % [tag, gap * 1000.0, tilt, ", ".join(report)])


func _card_corners(card: Node3D) -> PackedVector3Array:
	var half: Vector2 = CardArt.CARD_SIZE * 0.5
	var out: PackedVector3Array = PackedVector3Array()
	for corner: Vector2 in [Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(-1.0, 1.0)]:
		out.append(card.global_transform * Vector3(corner.x * half.x, 0.0, corner.y * half.y))
	return out


func _frames(count: int) -> void:
	for index: int in range(count):
		await process_frame


func _shot(shot_name: String) -> void:
	await _frames(2)
	await RenderingServer.frame_post_draw
	if not _out.is_empty():
		root.get_texture().get_image().save_png(_out.path_join("%s.png" % shot_name))


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _finish() -> void:
	if _failures.is_empty():
		print("CARD_HOLD_OK %d checks" % _checks)
	else:
		print("CARD_HOLD_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)
