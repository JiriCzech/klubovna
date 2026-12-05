extends SceneTree
## Compiles every GDScript of the game and fails on any GDScript warning or error. The windowed
## autotest does not show warnings (only a run with the debugger does), so this test closes the gap:
##
##   printf 'q\n' | godot --headless -d --path godot --script res://tests/script_warnings_test.gd
##
## Needs -d: without the debugger GDScript reports no warnings. The piped "q" answers the debugger's
## prompt after a compile error, which otherwise waits for input forever; the test then reports the
## error with the rest. res://addons (third-party editor plugins the game never loads) is left out.
## Prints SCRIPT_WARNINGS_OK <scripts> or SCRIPT_WARNINGS_FAIL with every message; exit code 0 or 1.

const SKIPPED_DIRS: PackedStringArray = ["res://addons"]

var _checked: bool = false


class MessageCatcher extends Logger:
	var messages: PackedStringArray = PackedStringArray()
	var _lock: Mutex = Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var kind: String = "warning" if error_type == Logger.ERROR_TYPE_WARNING else "error"
		_lock.lock()
		messages.append("%s %s:%d %s %s" % [kind, file, line, code, rationale])
		_lock.unlock()


## On the first frame, not in _init: only then is the autoload App in the tree, so scripts that use
## it compile.
func _process(_delta: float) -> bool:
	if not _checked:
		_checked = true
		_check()
	return false


func _check() -> void:
	if not EngineDebugger.is_active():
		print("SCRIPT_WARNINGS_FAIL run it with -d: without the debugger GDScript reports no warnings")
		quit(1)
		return
	var paths: PackedStringArray = PackedStringArray()
	_collect("res://", paths)
	# Loading the running test again crashes the engine, so it checks every script but itself.
	paths.erase((get_script() as Script).resource_path)
	var catcher: MessageCatcher = MessageCatcher.new()
	OS.add_logger(catcher)
	for path: String in paths:
		# A fresh copy outside the cache, so scripts compiled before this test (the autoload App)
		# are checked too.
		ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	OS.remove_logger(catcher)
	if catcher.messages.is_empty():
		print("SCRIPT_WARNINGS_OK ", paths.size())
		quit(0)
		return
	print("SCRIPT_WARNINGS_FAIL %d messages in %d scripts" % [catcher.messages.size(), paths.size()])
	for message: String in catcher.messages:
		print("  ", message)
	quit(1)


func _collect(dir_path: String, paths: PackedStringArray) -> void:
	if dir_path in SKIPPED_DIRS:
		return
	for file: String in DirAccess.get_files_at(dir_path):
		if file.get_extension() == "gd":
			paths.append(dir_path.path_join(file))
	for sub: String in DirAccess.get_directories_at(dir_path):
		if not sub.begins_with("."):
			_collect(dir_path.path_join(sub), paths)
