class_name ArcadeScores
extends RefCounted
## The arcade's table of the best scores: at most ten entries of three letters, a score and the wave
## reached, best first, kept in a JSON file (`user://arcade.json`; the tests use a file of their own).
## A broken or foreign file gives an empty table and is overwritten by the next save.

const MAX_ENTRIES: int = 10
const NAME_LENGTH: int = 3
## The letters a name may have (what the arcade's letter wheel offers).
const LETTERS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"
const FILE_VERSION: int = 1

var path: String = "user://arcade.json"
## [{name, score, wave}], best first.
var entries: Array[Dictionary] = []
## Why the last load gave an empty table ("" when it read fine or there was no file yet).
var load_problem: String = ""


func _init(file_path: String = "user://arcade.json") -> void:
	path = file_path


func load_file() -> void:
	entries.clear()
	load_problem = ""
	if not FileAccess.file_exists(path):
		return
	# JSON.parse (not parse_string) reports a broken file by its result, without printing an engine error.
	var json: JSON = JSON.new()
	var parsed: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if not (parsed is Dictionary) or not ((parsed as Dictionary).get("scores") is Array):
		load_problem = "not a score file"
		return
	for item: Variant in (parsed as Dictionary)["scores"]:
		if not (item is Dictionary):
			continue
		var entry: Dictionary = item
		var name_value: String = clean_name(String(entry.get("name", "")))
		var score_value: int = int(entry.get("score", -1)) if (entry.get("score") is float or entry.get("score") is int) else -1
		if name_value.is_empty() or score_value < 0:
			continue
		entries.append({"name": name_value, "score": score_value, "wave": maxi(int(entry.get("wave", 1)), 1)})
	_sort_and_trim()


func save_file() -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("ArcadeScores: cannot write %s" % path)
		return false
	file.store_string(JSON.stringify({"version": FILE_VERSION, "scores": entries}, "\t"))
	file.close()
	return true


## Whether a score earns a place in the table.
func qualifies(score: int) -> bool:
	if score <= 0:
		return false
	return entries.size() < MAX_ENTRIES or score > int(entries[entries.size() - 1]["score"])


## Puts a score into the table (below equal scores already there). Returns its place (0 = best) or -1.
func insert(entry_name: String, score: int, wave: int) -> int:
	if not qualifies(score):
		return -1
	var place: int = entries.size()
	for index: int in range(entries.size()):
		if score > int(entries[index]["score"]):
			place = index
			break
	entries.insert(place, {"name": clean_name(entry_name), "score": score, "wave": maxi(wave, 1)})
	_sort_and_trim()
	return place if place < MAX_ENTRIES else -1


func best() -> int:
	return int(entries[0]["score"]) if not entries.is_empty() else 0


## A name as the table keeps it: upper case, only the arcade's letters, at most three; empty stays empty.
static func clean_name(raw: String) -> String:
	var out: String = ""
	for letter: String in raw.to_upper():
		if LETTERS.contains(letter) and out.length() < NAME_LENGTH:
			out += letter
	return out


func _sort_and_trim() -> void:
	# A stable order: higher score first; equal scores keep the order they came in.
	var indexed: Array[Array] = []
	for index: int in range(entries.size()):
		indexed.append([entries[index], index])
	indexed.sort_custom(func(a: Array, b: Array) -> bool:
		var sa: int = int((a[0] as Dictionary)["score"])
		var sb: int = int((b[0] as Dictionary)["score"])
		return sa > sb or (sa == sb and int(a[1]) < int(b[1])))
	entries.clear()
	for pair: Array in indexed.slice(0, MAX_ENTRIES):
		entries.append(pair[0])
