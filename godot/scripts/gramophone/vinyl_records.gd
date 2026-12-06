class_name VinylRecords
extends RefCounted
## The clubhouse's records: two in the tray from the start, the third dusty one in the bottom drawer of the
## chest. The data (titles, pieces, colours) lives in `data/records/records.json`, which `tools/record_art.py`
## also reads to draw the sleeves and labels. Each side holds one piece by Kevin MacLeod (incompetech.com),
## licensed under Creative Commons: By Attribution 4.0; the credit is printed on the sleeve's back and in the
## title screen's credits.

const EVENING: int = 0
const ROCK: int = 1
const DUSTY: int = 2
const DATA_FILE: String = "res://data/records/records.json"
## Cells of the art atlas (2048 x 2048 px): fronts in row 0, backs in row 1 (512 px each), labels in row 2 (256 px,
## one per record side).
const ART_SIZE: float = 2048.0
const SLEEVE_PX: float = 512.0
const LABEL_PX: float = 256.0

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_FILE))
		assert(parsed is Dictionary, "records.json does not parse")
		_data = parsed
	return _data


static func _record(record_id: int) -> Dictionary:
	return data()["records"][record_id]


static func count() -> int:
	return (data()["records"] as Array).size()


static func art_path() -> String:
	return String(data()["art"])


static func title(record_id: int) -> String:
	return String(_record(record_id)["title"])


static func track(record_id: int, side: int) -> String:
	return String(_record(record_id)["sides"][side]["track"])


static func file(record_id: int, side: int) -> String:
	return String(_record(record_id)["sides"][side]["file"])


static func side_name(side: int) -> String:
	return "A" if side == 0 else "B"


static func sleeve_color(record_id: int) -> Color:
	var c: Array = _record(record_id)["sleeve"]
	return Color(float(c[0]), float(c[1]), float(c[2]))


static func label_color(record_id: int) -> Color:
	var c: Array = _record(record_id)["label"]
	return Color(float(c[0]), float(c[1]), float(c[2]))


## How loud the record crackles (the dusty one more).
static func crackle(record_id: int) -> float:
	return float(_record(record_id)["crackle"])


static func is_dusty(record_id: int) -> bool:
	return bool(_record(record_id)["dusty"])


## One credit line per piece: „Title“ Kevin MacLeod (incompetech.com), then the licence once.
static func credits() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var d: Dictionary = data()
	for record: Dictionary in d["records"]:
		for record_side: Dictionary in record["sides"]:
			out.append("„%s“ %s (%s)" % [record_side["track"], d["artist"], d["source"]])
	out.append("%s %s" % [d["license"], d["license_url"]])
	return out


## UV rectangle (x, y, w, h in 0..1) of a picture in the art atlas: `kind` "front", "back" or "label".
static func art_rect(record_id: int, kind: String, side: int = 0) -> Rect2:
	match kind:
		"front":
			return Rect2(record_id * SLEEVE_PX / ART_SIZE, 0.0, SLEEVE_PX / ART_SIZE, SLEEVE_PX / ART_SIZE)
		"back":
			return Rect2(record_id * SLEEVE_PX / ART_SIZE, SLEEVE_PX / ART_SIZE, SLEEVE_PX / ART_SIZE, SLEEVE_PX / ART_SIZE)
	var cell: int = record_id * 2 + side
	return Rect2(cell * LABEL_PX / ART_SIZE, 2.0 * SLEEVE_PX / ART_SIZE, LABEL_PX / ART_SIZE, LABEL_PX / ART_SIZE)
