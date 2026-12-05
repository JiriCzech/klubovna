class_name BrainrotFeed
extends RefCounted
## The BrainRot TV feed: the list of clips and where the viewer is in it. No drawing: the app shows it.
##
## `assets/brainrot/feed.json`:
##   {"clips": [{"file": "br_001_name.ogv", "title": "...", "channel": "...", "likes": 1234}]}
## `file` is relative to the feed's folder and must be an Ogg Theora video (.ogv), the only video
## format Godot plays. Entries with a missing or wrong file are left out (and reported).

const DEFAULT_FILE: String = "res://assets/brainrot/feed.json"

## The clips, in order: {"path", "title", "channel", "likes", "liked"}.
var clips: Array[Dictionary] = []
var index: int = 0


## Reads the feed; returns the problems found (empty when all is fine).
func load_feed(path: String = DEFAULT_FILE) -> PackedStringArray:
	clips.clear()
	index = 0
	var problems: PackedStringArray = PackedStringArray()
	if not FileAccess.file_exists(path):
		problems.append("no feed file %s" % path)
		return problems
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or not (parsed as Dictionary).get("clips", null) is Array:
		problems.append("the feed is not {\"clips\": [...]}")
		return problems
	var folder: String = path.get_base_dir()
	for entry: Variant in (parsed as Dictionary)["clips"]:
		if not entry is Dictionary:
			problems.append("a clip is not an object")
			continue
		var raw: Dictionary = entry
		var file: String = String(raw.get("file", ""))
		var clip_path: String = folder.path_join(file)
		if file.get_extension().to_lower() != "ogv":
			problems.append("%s is not an .ogv file" % file)
			continue
		if not FileAccess.file_exists(clip_path):
			problems.append("%s is missing" % file)
			continue
		clips.append({"path": clip_path, "title": String(raw.get("title", "")), "channel": String(raw.get("channel", "")),
				"likes": maxi(int(raw.get("likes", 0)), 0), "liked": false})
	return problems


func is_empty() -> bool:
	return clips.is_empty()


## The clip on the screen, or {} when the feed is empty.
func current() -> Dictionary:
	return {} if clips.is_empty() else clips[index]


## Moves by `step` clips; the feed has no end (after the last comes the first). False when empty.
func move(step: int) -> bool:
	if clips.is_empty():
		return false
	index = posmod(index + step, clips.size())
	return true


## Likes or unlikes the clip on the screen; returns whether it is liked now.
func toggle_like() -> bool:
	if clips.is_empty():
		return false
	var clip: Dictionary = clips[index]
	clip["liked"] = not bool(clip["liked"])
	clip["likes"] = int(clip["likes"]) + (1 if bool(clip["liked"]) else -1)
	return bool(clip["liked"])


## A like count as the phone shows it: 999, 1,2 tis., 12 tis., 1,2 mil. (rounded down).
static func short_count(count: int) -> String:
	if count < 1000:
		return str(count)
	var amount: float = count / 1000.0
	var unit: String = "tis."
	if count >= 1000000:
		amount = count / 1000000.0
		unit = "mil."
	if amount >= 10.0:
		return "%d %s" % [floori(amount), unit]
	var tenths: int = floori(amount * 10.0)
	if tenths % 10 == 0:
		return "%d %s" % [floori(tenths / 10.0), unit]
	return "%d,%d %s" % [floori(tenths / 10.0), tenths % 10, unit]
