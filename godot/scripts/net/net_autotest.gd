class_name NetAutotest
extends Node
## Plays a network game from code in 2 to 4 copies of the game on one computer. `tools/run_net_check.py` starts them:
##
##   ... -- --net-test=<dir> --net-role=host --net-count=2 --net-mode=new
##   ... -- --net-test=<dir> --net-role=join --net-slot=2 --net-count=2 --net-mode=new
##
## Every copy runs the same story and waits for what it should see. Prints NET_OK / NET_FAIL and leaves with the
## exit code. With a picture (not headless) it saves screenshots into <dir>.

const STEP_SEC: float = 10.0

var port: int = 24891
var dir: String = ""
var role: String = "host"
var slot: int = 1
var count: int = 2
var mode: String = "new"
var part: String = ""
var game: Node = null
var checks: int = 0
var failed: PackedStringArray = PackedStringArray()


static func begin(tree: SceneTree) -> void:
	var test: NetAutotest = NetAutotest.new()
	test.name = "NetAutotest"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--net-test="):
			test.dir = arg.trim_prefix("--net-test=")
		elif arg.begins_with("--net-role="):
			test.role = arg.trim_prefix("--net-role=")
		elif arg.begins_with("--net-slot="):
			test.slot = int(arg.trim_prefix("--net-slot="))
		elif arg.begins_with("--net-count="):
			test.count = int(arg.trim_prefix("--net-count="))
		elif arg.begins_with("--net-mode="):
			test.mode = arg.trim_prefix("--net-mode=")
		elif arg.begins_with("--net-part="):
			test.part = arg.trim_prefix("--net-part=")
		elif arg.begins_with("--net-port="):
			test.port = int(arg.trim_prefix("--net-port="))
	tree.root.add_child(test)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	Net.game_starting.connect(_on_starting)
	Net.received.connect(_on_beat)
	Net.failed.connect(func(reason: String) -> void: _finish("connection: " + reason))
	_run.call_deferred()


func say(text: String) -> void:
	print("NET[%d] %.1f %s" % [slot, Time.get_ticks_msec() / 1000.0, text])


func check(ok: bool, what: String) -> bool:
	checks += 1
	if not ok:
		failed.append(what)
		say("FAIL " + what)
	return ok


## Waits until `what` is true; a check of its own.
func until(what: String, condition: Callable, seconds: float = STEP_SEC) -> bool:
	var end: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if bool(condition.call()):
			say("ok " + what)
			checks += 1
			return true
		await get_tree().process_frame
	check(false, what)
	_finish()               # the others would only wait for what cannot come any more
	await get_tree().create_timer(60.0).timeout
	return false


var _heard: Dictionary[String, Dictionary] = {}


## Every copy waits here for all the others.
func together(what: String) -> void:
	_hear(what, Net.my_id())
	if Net.is_host():
		Net.to_all(&"beat", [what, Net.my_id()])
	else:
		Net.to_host(&"beat", [what, Net.my_id()])
	await until("together: " + what, func() -> bool: return (_heard[what] as Dictionary).size() >= count, 25.0)


func _hear(what: String, who: int) -> void:
	if not _heard.has(what):
		_heard[what] = {}
	_heard[what][who] = true


func _on_beat(kind: StringName, from: int, data: Array) -> void:
	if kind != &"beat":
		return
	_hear(data[0], data[1])
	if Net.is_host():
		Net.to_all(&"beat", data, from)


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw      # as a key press comes: right before the physics


func shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join("p%d_%s.png" % [slot, shot_name]))


func _finish(reason: String = "") -> void:
	if not reason.is_empty():
		failed.append(reason)
	if failed.is_empty():
		print("NET_OK %d checks (player %d)" % [checks, slot])
	else:
		print("NET_FAIL (player %d) %s" % [slot, "; ".join(failed)])
	if failed.is_empty():
		await wait(0.8)         # the last words still go out
	Net.leave()
	get_tree().quit(0 if failed.is_empty() else 1)


func _on_starting(start_mode: int) -> void:
	if get_tree().current_scene != null and get_tree().current_scene.has_method("net_in"):
		return          # another round: the game scene does it
	if mode == "menu":
		_arrive()
		return
	EveningStart.mode = start_mode as EveningStart.Mode
	EveningStart.stand_at = Vector3(-1.6, 0.0, 2.86)
	EveningStart.look_at = Vector3(0.0, 1.6, -3.6)
	get_tree().change_scene_to_file(App.CLUBHOUSE_SCENE)


## The menu starts the arrival by itself; the second player skips it, so the players come in at different times.
func _arrive() -> void:
	await wait(3.0)
	await shot("arrival")
	if slot == 2:
		(get_tree().current_scene.get("arrival") as ArrivalScene).skip()


func _run() -> void:
	var look: CharacterAppearance = CharacterAppearance.new()
	look.display_name = ["Host", "Druhý", "Třetí", "Čtvrtý"][slot - 1]
	if role == "host":
		if not Net.host(look.display_name, look.to_dict(), port):
			return
		if not await until("all have joined", func() -> bool: return Net.players.size() == count, 60.0):
			_finish()
			return
		await wait(0.5)
		Net.start_game(EveningStart.Mode.TURN if mode == "turn" else EveningStart.Mode.ARRIVED)
	else:
		var tries: int = 0
		while not Net.is_on() and tries < 10:
			tries += 1
			Net.join("127.0.0.1", look.display_name, look.to_dict(), port)
			await wait(1.0 + 0.3 * slot)
			if Net.players.size() > 0:
				break
	if not await until("the game scene stands", func() -> bool:
			return get_tree().current_scene != null and get_tree().current_scene.has_method("net_in"), 90.0):
		_finish()
		return
	game = get_tree().current_scene
	await wait(0.5)
	await NetStoryTest.new(self).run(part)
	_finish()
