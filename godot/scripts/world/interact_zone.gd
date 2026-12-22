class_name InteractZone
extends Area3D
## A place in the room a participant can aim at and use: the stove, the curtains, a seat, the arcade,
## the PC's tower (its power button) and its monitor, a rocker of the light switch, the floor lamp, a socket,
## a drawer of the chest, the dusty record in the open bottom drawer, the gramophone.
## It only says what it is; the game decides what using it means.

const KIND_STOVE: StringName = &"stove"
const KIND_CURTAINS: StringName = &"curtains"
const KIND_SEAT: StringName = &"seat"
const KIND_ARCADE: StringName = &"arcade"
const KIND_PC_TOWER: StringName = &"pc_tower"
const KIND_PC_MONITOR: StringName = &"pc_monitor"
const KIND_LIGHT_SWITCH: StringName = &"light_switch"   # id: "pendant" or "fairy"
const KIND_FLOOR_LAMP: StringName = &"floor_lamp"
const KIND_SOCKET: StringName = &"socket"               # id: the socket's device ("gramophone", "floor_lamp", "neon")
const KIND_DRAWER: StringName = &"drawer"               # id: "0" (top) .. "2" (bottom)
const KIND_DUSTY_RECORD: StringName = &"dusty_record"
const KIND_GRAMOPHONE: StringName = &"gramophone"
const KIND_CRATE: StringName = &"crate"                 # grandpa's crate by the north wall
const KIND_KEY: StringName = &"crate_key"               # grandpa's brass key dropped from the shattered vase
const KIND_DOOR: StringName = &"door"                   # the front door from inside: locked when the night turns
const KIND_GATE: StringName = &"gate"                   # the yard fence gate during the evening
const KIND_BOARDING: StringName = &"boarding"           # id: "front_window" or "window"; live while that window is boarded up
const KIND_AMMO: StringName = &"ammo"                   # id: "policeman" or "car" spare magazines during the evening fight
const KIND_POLICE_CAR: StringName = &"police_car"       # the patrol car driver door during the evening fight
const KIND_CAR_HOOD: StringName = &"car_hood"           # the patrol car front hood for emergency jump-start repair

var kind: StringName = &""
## Which one of its kind (a seat id); empty when there is only one.
var id: String = ""


static func create(zone_kind: StringName, zone_id: String, size: Vector3, xform: Transform3D) -> InteractZone:
	var zone: InteractZone = InteractZone.new()
	zone.kind = zone_kind
	zone.id = zone_id
	zone.name = "%s_%s" % [zone_kind, zone_id] if not zone_id.is_empty() else String(zone_kind)
	zone.collision_layer = ClubhouseRoom.PHYSICS_INTERACT
	zone.collision_mask = 0
	zone.monitoring = false
	zone.monitorable = true
	zone.input_ray_pickable = false
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = box
	zone.add_child(shape)
	zone.transform = xform
	return zone
