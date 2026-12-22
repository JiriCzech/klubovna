class_name RemotePhone
extends Node3D
## What the others see of a player who has the phone out: a small phone with a glowing screen in the hand.

const HOLD_OFFSET: Vector3 = Vector3(0.10, -0.22, 0.34)      # from the eyes: right, up, ahead
const RAISE_SEC: float = 0.35
const SCREEN_COLOR: Color = Color(0.62, 0.78, 1.0)

var _holder: PlayerController = null
var _amount: float = 0.0
var _wanted: float = 0.0


func setup(holder: PlayerController) -> void:
	_holder = holder
	var body: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = PhoneDevice.SIZE
	var dark: StandardMaterial3D = StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.05, 0.06)
	box.material = dark
	body.mesh = box
	add_child(body)
	var glass: MeshInstance3D = MeshInstance3D.new()
	var quad: QuadMesh = QuadMesh.new()
	quad.size = PhoneDevice.SCREEN_SIZE
	var glow: StandardMaterial3D = StandardMaterial3D.new()
	glow.albedo_color = SCREEN_COLOR
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = glow
	glass.mesh = quad
	glass.position.z = PhoneDevice.SIZE.z * 0.5 + 0.001
	add_child(glass)
	ClubhouseRoom.mark_dynamic(self)
	visible = false


func set_up(on: bool) -> void:
	_wanted = 1.0 if on else 0.0


func _process(delta: float) -> void:
	if _holder == null or not is_instance_valid(_holder) or (_amount <= 0.0 and _wanted <= 0.0):
		return
	_amount = move_toward(_amount, _wanted, delta / RAISE_SEC)
	var hold: CharacterPhoneHold = _holder.rig.phone_hold()
	if hold == null:
		return
	visible = _amount > 0.0
	if _amount <= 0.0:
		hold.drop()
		return
	var eye: Vector3 = _holder.eye_position()
	var ahead: Vector3 = _holder.view_direction()
	ahead = Vector3(ahead.x, 0.0, ahead.z).normalized()
	var point: Vector3 = eye + ahead.cross(Vector3.UP) * HOLD_OFFSET.x + Vector3.UP * HOLD_OFFSET.y + ahead * HOLD_OFFSET.z
	var facing: Vector3 = (eye - point).normalized()
	var side: Vector3 = Vector3.UP.cross(facing).normalized()
	hold.card = self
	hold.goal = Transform3D(Basis(side, facing.cross(side), facing), point)
	hold.weight = _amount
	hold.attach = 1.0 - smoothstep(0.8, 1.0, _amount)
