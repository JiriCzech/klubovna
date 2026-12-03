class_name CharacterStore
extends RefCounted
## Saves and loads character appearances as JSON under `user://characters/`.
## A character is per-player data: it is kept apart from any world state, so a save of the clubhouse
## never has to know who created which character.

const DIR: String = "user://characters"
const PLAYER_FILE: String = "player.json"
const FORMAT_VERSION: int = 1


static func player_path() -> String:
	return DIR.path_join(PLAYER_FILE)


static func save(appearance: CharacterAppearance, path: String = "") -> Error:
	var target: String = path if not path.is_empty() else player_path()
	var err: Error = DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if err != OK:
		return err
	var file: FileAccess = FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"version": FORMAT_VERSION, "appearance": appearance.to_dict()}, "  "))
	file.close()
	return OK


## The saved character, or null when there is none or the file cannot be read.
static func load_character(path: String = "") -> CharacterAppearance:
	var source: String = path if not path.is_empty() else player_path()
	if not FileAccess.file_exists(source):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(source))
	if not parsed is Dictionary:
		return null
	var data: Variant = (parsed as Dictionary).get("appearance")
	if not data is Dictionary:
		return null
	return CharacterAppearance.from_dict(data as Dictionary)
