class_name WoknaContent
extends RefCounted
## What the clubhouse PC's "Wokna XP" shows, in Czech: the BIOS lines, the desktop icons, the programs,
## the documents and the blue screen. A parody with names of its own (no real product's names or logos).
##
## The texts live in a data file a person can edit, `res://data/pc/wokna.json` (play test with Eda, F12d); this
## class reads it once, when it is first used, and `WoknaOs` draws what it holds. `problems()` says what is wrong
## with the file (the arcade/PC logic test fails on any); a missing or broken entry is shown empty.

const FILE: String = "res://data/pc/wokna.json"
const BIOS_MEMORY_KB: int = 65536

static var SYSTEM_NAME: String = ""
static var SYSTEM_EDITION: String = ""
static var SYSTEM_TAGLINE: String = ""
static var USER_NAME: String = ""
## The BIOS screen, one line every BIOS_LINE_SEC; "{mem}" counts the memory test up.
static var BIOS_LINES: Array[String] = []
## Desktop icons, top to bottom: {"app", "label", "icon"}, the program each opens.
static var ICONS: Array[Dictionary] = []
## Programs: id -> {"title", "size": [w, h] (px), "icon"}.
static var APPS: Dictionary[String, Dictionary] = {}
static var UNTITLED: String = ""
## The start menu, top to bottom: {"app", "label"}; the shutdown label sits in the menu's bottom bar.
static var START_ITEMS: Array[Dictionary] = []
static var SHUTDOWN_LABEL: String = ""
static var NOTEPAD_MENU: String = ""
static var PAINT_MENU: String = ""
## Files in "Dokumenty": {"name", "text"}; a double click opens one in the notepad.
static var DOCUMENTS: Array[Dictionary] = []
static var DOCUMENTS_STATUS: String = ""
## Drives in "Tento počítač": {"label", "icon", "info"}; a click shows the info in the status bar.
static var DRIVES: Array[Dictionary] = []
static var COMPUTER_STATUS: String = ""
static var TRASH_TEXT: String = ""
static var INTERNET_ADDRESS: String = ""
static var INTERNET_DIALING: String = ""
static var INTERNET_TITLE: String = ""
static var INTERNET_LINES: Array[String] = []
static var WELCOME_TEXT: String = ""
static var WELCOME_WAIT: String = ""
static var SHUTDOWN_TEXT: String = ""
## The blue screen. The first line is printed inverted, "{dump}" counts the memory dump up to 100.
static var BSOD_LINES: Array[String] = []

static var _problems: PackedStringArray = PackedStringArray()


static func _static_init() -> void:
	read_texts()


## What is wrong with the data file (empty when it is fine).
static func problems() -> PackedStringArray:
	return _problems


## Reads the texts anew. Returns the problems found. (Not `reload`: every script has a method of that name.)
static func read_texts(path: String = FILE) -> PackedStringArray:
	_problems = PackedStringArray()
	var data: Dictionary = {}
	if not FileAccess.file_exists(path):
		_problems.append("%s is missing" % path)
	else:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			data = parsed
		else:
			_problems.append("%s is not a JSON object" % path)
	SYSTEM_NAME = _text(data, "system_name")
	SYSTEM_EDITION = _text(data, "system_edition")
	SYSTEM_TAGLINE = _text(data, "system_tagline")
	USER_NAME = _text(data, "user_name")
	BIOS_LINES = _lines(data, "bios_lines")
	ICONS = _rows(data, "icons", ["app", "label", "icon"])
	APPS = _apps(data)
	UNTITLED = _text(data, "untitled")
	START_ITEMS = _rows(data, "start_items", ["app", "label"])
	SHUTDOWN_LABEL = _text(data, "shutdown_label")
	NOTEPAD_MENU = _text(data, "notepad_menu")
	PAINT_MENU = _text(data, "paint_menu")
	DOCUMENTS = _rows(data, "documents", ["name", "text"])
	DOCUMENTS_STATUS = _text(data, "documents_status").replace("{count}", str(DOCUMENTS.size()))
	DRIVES = _rows(data, "drives", ["label", "icon", "info"])
	COMPUTER_STATUS = _text(data, "computer_status")
	TRASH_TEXT = _text(data, "trash_text")
	INTERNET_ADDRESS = _text(data, "internet_address")
	INTERNET_DIALING = _text(data, "internet_dialing")
	INTERNET_TITLE = _text(data, "internet_title")
	INTERNET_LINES = _lines(data, "internet_lines")
	WELCOME_TEXT = _text(data, "welcome_text")
	WELCOME_WAIT = _text(data, "welcome_wait")
	SHUTDOWN_TEXT = _text(data, "shutdown_text")
	BSOD_LINES = _lines(data, "bsod_lines")
	# Every icon and menu item opens a program that exists.
	for row: Dictionary in ICONS + START_ITEMS:
		if not APPS.has(String(row["app"])):
			_problems.append("'%s' opens the program '%s', which 'apps' does not have" % [row["label"], row["app"]])
	return _problems


static func _text(data: Dictionary, key: String) -> String:
	if not data.get(key) is String:
		_problems.append("'%s' is missing or no text" % key)
		return ""
	return data[key]


static func _lines(data: Dictionary, key: String) -> Array[String]:
	var out: Array[String] = []
	if not data.get(key) is Array:
		_problems.append("'%s' is missing or no list" % key)
		return out
	for line: Variant in data[key] as Array:
		if line is String:
			out.append(line)
		else:
			_problems.append("'%s' has a line that is no text" % key)
	return out


## A list of rows, each with the texts `needed`.
static func _rows(data: Dictionary, key: String, needed: PackedStringArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not data.get(key) is Array:
		_problems.append("'%s' is missing or no list" % key)
		return out
	for entry: Variant in data[key] as Array:
		var row: Dictionary = entry if entry is Dictionary else {}
		var whole: bool = true
		for field: String in needed:
			if not row.get(field) is String:
				whole = false
		if whole:
			out.append(row)
		else:
			_problems.append("an entry of '%s' lacks one of %s" % [key, ", ".join(needed)])
	return out


static func _apps(data: Dictionary) -> Dictionary[String, Dictionary]:
	var out: Dictionary[String, Dictionary] = {}
	if not data.get("apps") is Dictionary:
		_problems.append("'apps' is missing or no object")
		return out
	var apps: Dictionary = data["apps"]
	for app: Variant in apps:
		var info: Dictionary = apps[app] if apps[app] is Dictionary else {}
		var window: Array = info["size"] if info.get("size") is Array else []
		if not info.get("title") is String or not info.get("icon") is String or window.size() != 2:
			_problems.append("the program '%s' lacks its title, icon or size [w, h]" % app)
			continue
		out[String(app)] = {"title": info["title"], "size": [int(window[0]), int(window[1])], "icon": info["icon"]}
	return out
