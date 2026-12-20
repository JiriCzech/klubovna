class_name CharacterAssembler
extends RefCounted
## Builds one modular character model from part files and keeps it in step with a CharacterAppearance.
##
## The model has the same node layout as a baked character GLB (`Model/Char_Armature/Skeleton3D/<meshes>`
## plus `Model/AnimationPlayer`), so CharacterRig drives both the same way.
##   - body file : skeleton, animations and the whole body skin
##   - head file : head meshes and the rest pose of the bones under `Head` (eyes, lids, brows)
##   - part files: one or more skinned meshes each, attached to the body's skeleton by bone name
## `sync()` swaps only what changed, in place: the skeleton node, the animation player and everything
## attached to them (spring bones, face modifier) stay alive while the player edits the character.

const SKELETON_PATH: NodePath = ^"Char_Armature/Skeleton3D"
const ANIM_PLAYER_PATH: NodePath = ^"AnimationPlayer"
const BODY_NODE: StringName = &"Char_Body"
const HEAD_BONE: String = "Head"

var catalog: CharacterCatalog = null
var model: Node3D = null
var skeleton: Skeleton3D = null
var anim_player: AnimationPlayer = null

var _paths: Dictionary[String, String] = {}                 # file key -> part file attached now
var _nodes: Dictionary[String, Array] = {}                  # file key -> its MeshInstance3D nodes
var _body_full_mesh: ArrayMesh = null
var _region_mask: int = -1
var _base_region_mask: int = 0
var _neck_hidden: bool = false

## Filtered body meshes are the same for every character with that body and outfit: share them.
static var _body_mesh_cache: Dictionary[String, ArrayMesh] = {}


func _init(part_catalog: CharacterCatalog) -> void:
	catalog = part_catalog


## Create the model for `appearance`. Returns null (and reports why) when a part file cannot be loaded.
func build(appearance: CharacterAppearance) -> Node3D:
	var body_path: String = ""
	for file: Dictionary in catalog.resolve_files(appearance):
		if String(file["key"]) == CharacterCatalog.KEY_BODY:
			body_path = String(file["path"])
	var instance: Node3D = _instantiate(body_path)
	if instance == null:
		return null
	model = instance
	model.name = "Model"
	skeleton = model.get_node_or_null(SKELETON_PATH) as Skeleton3D
	anim_player = model.get_node_or_null(ANIM_PLAYER_PATH) as AnimationPlayer
	var body_node: MeshInstance3D = skeleton.get_node_or_null(NodePath(BODY_NODE)) as MeshInstance3D if skeleton != null else null
	if skeleton == null or anim_player == null or body_node == null:
		push_error("CharacterAssembler: '%s' is not a body part file." % body_path)
		model.free()
		model = null
		return null
	_paths[CharacterCatalog.KEY_BODY] = body_path
	_nodes[CharacterCatalog.KEY_BODY] = [body_node]
	_body_full_mesh = body_node.mesh as ArrayMesh
	sync(appearance)
	return model


## Bring the model in line with `appearance`. Returns what changed, so the caller can refresh what
## depends on it: `meshes` (new MeshInstance3D nodes), `rests` (bone rest poses), `body` (animations too).
func sync(appearance: CharacterAppearance) -> Dictionary[String, bool]:
	var changed: Dictionary[String, bool] = {"meshes": false, "rests": false, "body": false}
	if model == null:
		return changed
	var wanted: Dictionary[String, Dictionary] = {}
	for file: Dictionary in catalog.resolve_files(appearance):
		wanted[String(file["key"])] = file

	for key: String in _paths.keys():
		if key == CharacterCatalog.KEY_BODY:
			continue
		if not wanted.has(key) or String(wanted[key]["path"]) != _paths[key]:
			_detach(key)
			changed["meshes"] = true

	var body_path: String = String(wanted[CharacterCatalog.KEY_BODY]["path"])
	if body_path != _paths[CharacterCatalog.KEY_BODY] and _swap_body(body_path):
		changed["meshes"] = true
		changed["rests"] = true
		changed["body"] = true

	for key: String in wanted:
		if _paths.has(key):
			continue
		if _attach(key, wanted[key]):
			changed["meshes"] = true
			if key == CharacterCatalog.KEY_HEAD:
				changed["rests"] = true

	_base_region_mask = catalog.hidden_region_mask(appearance)
	var mask: int = _effective_region_mask()
	if mask != _region_mask or changed["body"]:
		_apply_region_mask(mask)
		changed["meshes"] = true
	_apply_head_visibility(catalog.hidden_head_nodes(appearance))

	if changed["rests"]:
		skeleton.reset_bone_poses()
	return changed


## Meshes of the head and of what is worn on it (hair, hat, glasses, and the folded hood on top).
func head_part_nodes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for key: String in _nodes:
		if key == CharacterCatalog.KEY_HEAD or key.begins_with("hair/") or key.begins_with("hat/") \
				or key.begins_with("glasses/") or key == "top/hood":
			for node: Variant in _nodes[key]:
				out.append(node as MeshInstance3D)
	return out


## Meshes removed when a head bursts (head, hair, hat, glasses), leaving the folded hood on the shoulders.
func severable_head_nodes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for key: String in _nodes:
		if key == CharacterCatalog.KEY_HEAD or key.begins_with("hair/") or key.begins_with("hat/") \
				or key.begins_with("glasses/"):
			for node: Variant in _nodes[key]:
				var mi: MeshInstance3D = node as MeshInstance3D
				if mi != null:
					out.append(mi)
	return out


## Restores visibility on head, hair, hat, and glasses nodes after a corpse is recycled.
func restore_head_nodes(appearance: CharacterAppearance) -> void:
	for key: String in _nodes:
		if key.begins_with("hair/") or key.begins_with("hat/") or key.begins_with("glasses/"):
			for node: Variant in _nodes[key]:
				var mi: MeshInstance3D = node as MeshInstance3D
				if mi != null:
					mi.visible = true
	_apply_head_visibility(catalog.hidden_head_nodes(appearance))


## Meshes of the upper-body garment (torso and sleeves), excluding the collar hood.
func top_part_nodes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for key: String in _nodes:
		if key.begins_with("top/") and key != "top/hood":
			for node: Variant in _nodes[key]:
				out.append(node as MeshInstance3D)
	return out


## Hides the body's neck skin region in first person (so no neck stump floats below the hidden head).
## Returns true when the body mesh changed.
func set_neck_hidden(hidden: bool) -> bool:
	_neck_hidden = hidden
	var mask: int = _effective_region_mask()
	if mask == _region_mask:
		return false
	_apply_region_mask(mask)
	return true


func _effective_region_mask() -> int:
	return _base_region_mask | (catalog.region_bit("neck") if _neck_hidden else 0)


## Names of the bones below `Head`. Their rest pose belongs to the head file, so body animations must
## not carry tracks for them.
func head_child_bones() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if skeleton != null:
		for idx: int in _head_children(skeleton):
			out.append(skeleton.get_bone_name(idx))
	return out


func _instantiate(path: String) -> Node3D:
	var scene: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else null
	if scene == null:
		push_error("CharacterAssembler: part file '%s' is missing (run tools/build_parts.py)." % path)
		return null
	return scene.instantiate() as Node3D


func _detach(key: String) -> void:
	for node: Variant in _nodes.get(key, []):
		var mesh_node: MeshInstance3D = node
		skeleton.remove_child(mesh_node)
		mesh_node.queue_free()
	_nodes.erase(key)
	_paths.erase(key)


func _attach(key: String, file: Dictionary) -> bool:
	var instance: Node3D = _instantiate(String(file["path"]))
	if instance == null:
		return false
	var source: Skeleton3D = instance.get_node_or_null(SKELETON_PATH) as Skeleton3D
	var attached: Array = []
	if source != null:
		var names: PackedStringArray = file["nodes"]
		for node_name: String in names:
			var mesh_node: MeshInstance3D = source.get_node_or_null(node_name) as MeshInstance3D
			if mesh_node == null:
				push_error("CharacterAssembler: '%s' has no mesh '%s'." % [file["path"], node_name])
				continue
			_move_mesh(mesh_node, source)
			attached.append(mesh_node)
		if key == CharacterCatalog.KEY_HEAD:
			_copy_rests(source, _head_children(source))
	instance.free()
	_nodes[key] = attached
	_paths[key] = String(file["path"])
	return true


func _swap_body(path: String) -> bool:
	var instance: Node3D = _instantiate(path)
	if instance == null:
		return false
	var source: Skeleton3D = instance.get_node_or_null(SKELETON_PATH) as Skeleton3D
	var source_player: AnimationPlayer = instance.get_node_or_null(ANIM_PLAYER_PATH) as AnimationPlayer
	var body_node: MeshInstance3D = source.get_node_or_null(NodePath(BODY_NODE)) as MeshInstance3D if source != null else null
	if source == null or source_player == null or body_node == null:
		push_error("CharacterAssembler: '%s' is not a body part file." % path)
		instance.free()
		return false

	# Body bones take the new body's rest pose; the bones under Head keep the head file's.
	var head_children: PackedInt32Array = _head_children(source)
	var body_bones: PackedInt32Array = PackedInt32Array()
	for idx: int in range(source.get_bone_count()):
		if not head_children.has(idx):
			body_bones.append(idx)
	_copy_rests(source, body_bones)

	for node: Variant in _nodes[CharacterCatalog.KEY_BODY]:
		var old_node: MeshInstance3D = node
		skeleton.remove_child(old_node)
		old_node.queue_free()
	_move_mesh(body_node, source)
	skeleton.move_child(body_node, 0)
	_nodes[CharacterCatalog.KEY_BODY] = [body_node]
	_paths[CharacterCatalog.KEY_BODY] = path
	_body_full_mesh = body_node.mesh as ArrayMesh

	# Animations are exported per body (hips height, limb lengths).
	var library: AnimationLibrary = source_player.get_animation_library(&"")
	if library != null:
		if anim_player.has_animation_library(&""):
			anim_player.remove_animation_library(&"")
		anim_player.add_animation_library(&"", library)
	instance.free()
	return true


func _move_mesh(mesh_node: MeshInstance3D, from: Skeleton3D) -> void:
	from.remove_child(mesh_node)
	mesh_node.owner = null
	skeleton.add_child(mesh_node)


func _copy_rests(source: Skeleton3D, source_bones: PackedInt32Array) -> void:
	for src_idx: int in source_bones:
		var dst_idx: int = skeleton.find_bone(source.get_bone_name(src_idx))
		if dst_idx >= 0:
			skeleton.set_bone_rest(dst_idx, source.get_bone_rest(src_idx))


func _head_children(skel: Skeleton3D) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	var head: int = skel.find_bone(HEAD_BONE)
	if head < 0:
		return out
	var stack: PackedInt32Array = skel.get_bone_children(head)
	while not stack.is_empty():
		var idx: int = stack[stack.size() - 1]
		stack.remove_at(stack.size() - 1)
		out.append(idx)
		stack.append_array(skel.get_bone_children(idx))
	return out


## Hide the head file's meshes that a worn part covers or the appearance leaves out; show the rest.
func _apply_head_visibility(hidden: PackedStringArray) -> void:
	for node: Variant in _nodes.get(CharacterCatalog.KEY_HEAD, []):
		var mesh_node: MeshInstance3D = node
		mesh_node.visible = not hidden.has(String(mesh_node.name))


func _apply_region_mask(mask: int) -> void:
	_region_mask = mask
	var body_nodes: Array = _nodes.get(CharacterCatalog.KEY_BODY, [])
	if body_nodes.is_empty() or _body_full_mesh == null:
		return
	var body_node: MeshInstance3D = body_nodes[0]
	var cache_key: String = "%s:%d" % [_paths[CharacterCatalog.KEY_BODY], mask]
	if not _body_mesh_cache.has(cache_key):
		_body_mesh_cache[cache_key] = _filter_regions(_body_full_mesh, mask, catalog.region_u_steps())
	body_node.mesh = _body_mesh_cache[cache_key]


## Copy of `full` without the triangles of the hidden skin regions. Every body face stores its region id
## in UV2 (`u = (id + 0.5) / steps`, constant over the face), so one vertex of a triangle tells its region.
static func _filter_regions(full: ArrayMesh, mask: int, steps: int) -> ArrayMesh:
	if mask == 0:
		return full
	var out: ArrayMesh = ArrayMesh.new()
	for surface: int in range(full.get_surface_count()):
		var arrays: Array = full.surface_get_arrays(surface)
		var uv2: Variant = arrays[Mesh.ARRAY_TEX_UV2]
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]
		if uv2 is PackedVector2Array and indices is PackedInt32Array:
			var region_uv: PackedVector2Array = uv2
			var src: PackedInt32Array = indices
			var kept: PackedInt32Array = PackedInt32Array()
			for tri: int in range(0, src.size(), 3):
				var region: int = int(floorf(region_uv[src[tri]].x * float(steps)))
				if (mask >> region) & 1 == 0:
					kept.append(src[tri])
					kept.append(src[tri + 1])
					kept.append(src[tri + 2])
			if kept.is_empty():
				continue
			arrays[Mesh.ARRAY_INDEX] = kept
		else:
			push_warning("CharacterAssembler: body surface %d has no skin regions (UV2)." % surface)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_name(out.get_surface_count() - 1, full.surface_get_name(surface))
		out.surface_set_material(out.get_surface_count() - 1, full.surface_get_material(surface))
	return out
