class_name CharacterCatalog
extends RefCounted
## Read-only part catalog for modular characters (data layer, no nodes).
##
## Reads `catalog.json` written by `tools/build_parts.py` and answers four questions for a
## CharacterAppearance: which part files make up the character, which body skin regions are covered,
## which head meshes are hidden, and which colour every material gets. The parts are generated assets:
## when they are missing, `load_default()` returns null and the caller reports it.

const DEFAULT_DIR: String = "res://assets/characters/parts"
const CATALOG_FILE: String = "catalog.json"
const SUPPORTED_VERSION: int = 1
const HERO_ID: String = "hero"
const AXES: Array[String] = ["body", "head", "face"]

const KEY_BODY: String = "body"
const KEY_HEAD: String = "head"
## Head-file meshes of the eyelashes: shown only when the appearance has `lashes` on.
const LASH_NODES: Array[String] = ["Char_Lashes_L", "Char_Lashes_R"]

var parts_dir: String = DEFAULT_DIR

var _data: Dictionary = {}
var _slots: Dictionary[String, Dictionary] = {}
var _regions: Array[String] = []

static var _shared: CharacterCatalog = null


## The catalog next to the generated parts, loaded once. Null when the parts were not built.
static func load_default() -> CharacterCatalog:
	if _shared == null:
		_shared = load_from(DEFAULT_DIR)
	return _shared


static func load_from(dir_path: String) -> CharacterCatalog:
	var path: String = dir_path.path_join(CATALOG_FILE)
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		push_error("CharacterCatalog: '%s' is not a JSON object." % path)
		return null
	var data: Dictionary = parsed
	if int(data.get("version", 0)) != SUPPORTED_VERSION:
		push_error("CharacterCatalog: '%s' has version %s, expected %d." % [path, data.get("version"), SUPPORTED_VERSION])
		return null
	var catalog: CharacterCatalog = CharacterCatalog.new()
	catalog.parts_dir = dir_path
	catalog._data = data
	for region: Variant in data.get("regions", []):
		catalog._regions.append(String(region))
	for slot: Variant in data.get("slots", []):
		var slot_dict: Dictionary = slot
		catalog._slots[String(slot_dict["id"])] = slot_dict
	return catalog


# ----------------------------------------------------------------------------------------------------------------
# Choices for the creator and the generator
# ----------------------------------------------------------------------------------------------------------------

## `[{id, label}]` of one archetype axis: "body", "head" or "face".
func axis_options(axis: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var axes: Dictionary = _data.get("axes", {})
	for option: Variant in axes.get(axis, []):
		out.append(option as Dictionary)
	return out


func slot_ids() -> Array[String]:
	return _slots.keys()


func slot_label(slot_id: String) -> String:
	return String(_slots[slot_id].get("label", slot_id)) if _slots.has(slot_id) else slot_id


## Id of the part that means "nothing in this slot" ("" for a slot that is always filled).
func slot_none_id(slot_id: String) -> String:
	return String(_slots[slot_id].get("none_id", "")) if _slots.has(slot_id) else ""


## `[{id, label, ...}]` of one slot. Parts that only exist as a helper (hair band under a hat) are left out.
func part_options(slot_id: String, selectable_only: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _slots.has(slot_id):
		return out
	for entry: Variant in _slots[slot_id].get("parts", []):
		var part_dict: Dictionary = entry
		if selectable_only and not bool(part_dict.get("selectable", true)):
			continue
		out.append(part_dict)
	return out


func part(slot_id: String, part_id: String) -> Dictionary:
	for part_dict: Dictionary in part_options(slot_id, false):
		if String(part_dict["id"]) == part_id:
			return part_dict
	return {}


# ----------------------------------------------------------------------------------------------------------------
# Resolving an appearance
# ----------------------------------------------------------------------------------------------------------------

## Archetype ids of the appearance; an id the catalog does not know falls back to the hero.
func archetype_ids(appearance: CharacterAppearance) -> Dictionary[String, String]:
	var wanted: Dictionary[String, String] = {
		"body": appearance.body_type, "head": appearance.head_shape, "face": appearance.face_id,
	}
	for axis: String in AXES:
		var known: bool = false
		for option: Dictionary in axis_options(axis):
			if String(option["id"]) == wanted[axis]:
				known = true
				break
		if not known:
			push_warning("CharacterCatalog: unknown %s '%s', using '%s'." % [axis, wanted[axis], HERO_ID])
			wanted[axis] = HERO_ID
	return wanted


## Slot -> part id the character really wears. A hat replaces the chosen hairstyle with its `under_hair`
## band; without such a hat a helper-only hair part becomes the slot default (the same rules as
## `wardrobe.resolve_hair` in the Blender build). An id the catalog does not know falls back to the default.
func worn_parts(appearance: CharacterAppearance) -> Dictionary[String, String]:
	var chosen: Dictionary[String, String] = {
		"hair": appearance.hair_id, "hat": appearance.hat_id, "glasses": appearance.glasses_id,
		"top": appearance.hoodie_id, "bottoms": appearance.bottoms_id, "shoes": appearance.shoes_id,
	}
	var worn: Dictionary[String, String] = {}
	for slot_id: String in _slots:
		var part_id: String = chosen.get(slot_id, "")
		if part(slot_id, part_id).is_empty():
			var fallback: String = String(_slots[slot_id]["default"])
			push_warning("CharacterCatalog: unknown %s '%s', using '%s'." % [slot_id, part_id, fallback])
			part_id = fallback
		worn[slot_id] = part_id
	if worn.has("hair") and worn.has("hat"):
		var hair_none: String = String(_slots["hair"]["none_id"])
		var hat: Dictionary = part("hat", worn["hat"])
		if worn["hair"] != hair_none and hat.has("under_hair"):
			worn["hair"] = String(hat["under_hair"])
		elif not bool(part("hair", worn["hair"]).get("selectable", true)):
			worn["hair"] = String(_slots["hair"]["default"])
	return worn


## Every file of the character: `[{key, path, nodes}]`. `key` names the place the file fills
## ("body", "head", "<slot>/<piece>"), so a caller can tell a swap from an unchanged file.
func resolve_files(appearance: CharacterAppearance) -> Array[Dictionary]:
	var ids: Dictionary[String, String] = archetype_ids(appearance)
	var out: Array[Dictionary] = [
		_file_entry(KEY_BODY, _data["body"], ids),
		_file_entry(KEY_HEAD, _data["head"], ids),
	]
	var worn: Dictionary[String, String] = worn_parts(appearance)
	for slot_id: String in worn:
		for file: Variant in part(slot_id, worn[slot_id]).get("files", []):
			var file_dict: Dictionary = file
			out.append(_file_entry("%s/%s" % [slot_id, file_dict.get("piece", "")], file_dict, ids))
	return out


## Bit mask of the body skin regions covered by the worn parts (bit = region id in the body's UV2).
func hidden_region_mask(appearance: CharacterAppearance) -> int:
	var mask: int = 0
	var worn: Dictionary[String, String] = worn_parts(appearance)
	for slot_id: String in worn:
		for region: Variant in part(slot_id, worn[slot_id]).get("hides", []):
			var idx: int = _regions.find(String(region))
			if idx >= 0:
				mask |= 1 << idx
	return mask


## Names of the head-file meshes to hide: those a worn part covers (its `hides_head`, the ears under a bob),
## the eyelashes when the appearance has none, and the wrinkles beyond its age (`CharacterAge`).
func hidden_head_nodes(appearance: CharacterAppearance) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var worn: Dictionary[String, String] = worn_parts(appearance)
	for slot_id: String in worn:
		for node_name: Variant in part(slot_id, worn[slot_id]).get("hides_head", []):
			if not out.has(String(node_name)):
				out.append(String(node_name))
	if not appearance.lashes:
		for node_name: String in LASH_NODES:
			out.append(node_name)
	out.append_array(CharacterAge.hidden_wrinkle_nodes(appearance.age))
	return out


func region_u_steps() -> int:
	return int(_data.get("region_u_steps", 16))


## Bit for one named skin region (`1 << index`), or 0 when the catalog has no such region.
func region_bit(region_name: String) -> int:
	var idx: int = _regions.find(region_name)
	return (1 << idx) if idx >= 0 else 0


## Material name -> colour for the body, the head and every worn part. Materials that keep the colour
## authored in Blender (eyes, socks) are not listed.
func material_colors(appearance: CharacterAppearance) -> Dictionary[StringName, Color]:
	var out: Dictionary[StringName, Color] = {}
	_add_colors(out, _data.get("base_colors", {}), appearance)
	var worn: Dictionary[String, String] = worn_parts(appearance)
	for slot_id: String in worn:
		_add_colors(out, part(slot_id, worn[slot_id]).get("colors", {}), appearance)
	return out


func _file_entry(key: String, file: Dictionary, ids: Dictionary[String, String]) -> Dictionary:
	var nodes: PackedStringArray = PackedStringArray()
	for node_name: Variant in file.get("nodes", []):
		nodes.append(String(node_name))
	return {"key": key, "path": parts_dir.path_join(String(file["file"]).format(ids)), "nodes": nodes}


func _add_colors(out: Dictionary[StringName, Color], channels: Dictionary, appearance: CharacterAppearance) -> void:
	for mat_name: Variant in channels:
		var channel: Variant = channels[mat_name]
		if channel == null:
			continue
		var key: String = ""
		var darken: float = 0.0
		if channel is Array:
			var pair: Array = channel
			key = String(pair[0])
			darken = float(pair[1])
		else:
			key = String(channel)
		var value: Variant = appearance.get(key)
		if not value is Color:
			push_warning("CharacterCatalog: material %s wants unknown colour '%s'." % [mat_name, key])
			continue
		var color: Color = value
		# `darken` below zero asks for a lighter shade (a turned-up hem shows the pale reverse of the cloth).
		if darken > 0.0:
			color = color.darkened(darken)
		elif darken < 0.0:
			color = color.lightened(-darken)
		out[StringName(String(mat_name))] = color
