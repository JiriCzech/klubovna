class_name MugShards
extends RefCounted
## The pieces a tea mug breaks into: meshes of their own small model (`tools/build_mug_shards.py`), cut from each
## mug's shape and in its colour. They fit together into the mug, with the mug's own origin.

const MODEL: String = "res://assets/props/mug_shards.glb"
const PIECE_PREFIX: String = "MugShard"


## Mug number (the digits that end its mesh name, `Room_Prop_TeaMug2`) -> the meshes of its pieces. Empty when the
## model is missing; a mug then breaks without pieces.
static func load_all() -> Dictionary[int, Array]:
	var out: Dictionary[int, Array] = {}
	if not ResourceLoader.exists(MODEL):
		push_warning("MugShards: %s is missing (python tools/build_mug_shards.py)." % MODEL)
		return out
	var model: Node = (load(MODEL) as PackedScene).instantiate()
	for piece: Node in model.find_children(PIECE_PREFIX + "*", "MeshInstance3D", true, false):
		var mug: int = String(piece.name).trim_prefix(PIECE_PREFIX).get_slice("_", 0).to_int()
		if not out.has(mug):
			out[mug] = []
		out[mug].append((piece as MeshInstance3D).mesh)
	model.free()
	return out


## The number of the mug with this mesh name.
static func mug_number(mesh_name: String) -> int:
	var digits: String = ""
	for index: int in range(mesh_name.length() - 1, -1, -1):
		if not mesh_name[index].is_valid_int():
			break
		digits = mesh_name[index] + digits
	return digits.to_int() if not digits.is_empty() else -1
