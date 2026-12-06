class_name InteractZone
extends Area3D
## A place in the room a participant can aim at and use: the stove, the curtains, a seat, the arcade,
## the PC's tower (its power button) and its monitor.
## It only says what it is; the game decides what using it means.

const KIND_STOVE: StringName = &"stove"
const KIND_CURTAINS: StringName = &"curtains"
const KIND_SEAT: StringName = &"seat"
const KIND_ARCADE: StringName = &"arcade"
const KIND_PC_TOWER: StringName = &"pc_tower"
const KIND_PC_MONITOR: StringName = &"pc_monitor"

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
