extends RefCounted
## Side test of the phone's camera mode: the phone stays in the hand and the arm keeps its shape wherever the player
## looks and while they walk (`--side-test`, see `clubhouse_game.gd`).

const PITCHES: Array[float] = [-1.1, -0.5, 0.0, 0.5, 1.0]
const BONES: PackedStringArray = ["RightUpperArm", "RightLowerArm", "RightHand"]

var worst_gap: float = 0.0
var worst_turn: float = 0.0
var _first: Array[Basis] = []


func _measure(player: PlayerController, phone: PhoneCarry, skel: Skeleton3D) -> void:
	var view: Basis = Basis.looking_at(player.view_direction(), Vector3.UP).inverse()
	for at: int in range(BONES.size()):
		var bone: Transform3D = skel.global_transform * skel.get_bone_global_pose(skel.find_bone(BONES[at]))
		var now: Basis = (view * bone.basis).orthonormalized()
		if _first.size() <= at:
			_first.append(now)
		else:
			worst_turn = maxf(worst_turn, now.get_rotation_quaternion().angle_to(_first[at].get_rotation_quaternion()))
		if at == 2:
			worst_gap = maxf(worst_gap, (bone * player.rig.phone_hold().socket()).origin.distance_to(phone.device.global_position))


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var player: PlayerController = game._player
	var phone: PhoneCarry = game._phone
	player.place_at(Vector3(1.2, 0.0, 1.4), Vector3(1.0, 0.0, 1.0))
	await game._physics_frames(3)
	game._phone_up()
	await game._seconds(0.8)
	phone.device.os.open_app(&"camera")
	await game._seconds(0.8)
	var skel: Skeleton3D = player.rig.get_skeleton()
	for index: int in range(PITCHES.size() + 1):
		if index < PITCHES.size():
			player.add_look(0.35, PITCHES[index] - asin(player.view_direction().y))
			await game._frames(3)
		else:
			player.set_move(Vector2(0.0, -1.0))
			await game._seconds(0.5)
		# The modifiers' poses are there only while the skeleton updates.
		skel.skeleton_updated.connect(_measure.bind(player, phone, skel), CONNECT_ONE_SHOT)
		await game._frames(3)
		await game._shot("camera_%d" % index, true)
	player.set_move(Vector2.ZERO)
	print("CAMERA_MODE gap %.3f m, arm turns against the view by %.1f deg" % [worst_gap, rad_to_deg(worst_turn)])
	if worst_gap > 0.03:
		problems.append("the phone is %.3f m out of the hand" % worst_gap)
	if worst_turn > deg_to_rad(25.0):
		problems.append("the arm is wrung by %.0f deg" % rad_to_deg(worst_turn))
	return problems
