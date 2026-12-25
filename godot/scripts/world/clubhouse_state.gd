class_name ClubhouseState
extends RefCounted
## World state of the clubhouse and the rules for changing it: the authority.
##
## A participant (the player now, NPC friends and other players later) asks for a change through a
## `request_*` method. The method checks the rules, changes the state and emits a signal; the scene
## only shows the result. Nothing here knows about nodes, cameras or input, so the same rules can
## run on a host when the game becomes co-op.
##
## Physics stays outside: whoever simulates a thing tells the state what happened to it
## (`report_broken`).

# --- a network game (`multiplayer_contract.md`) ---
## On the host: a change the others repeat. On a mirror: a wish for the host. Every `request_*` goes this way by
## itself, so whatever new thing asks through a `request_*` method works for all players without another line.
signal net_out(what: StringName, args: Array, except: int)

signal stove_changed
## What happened in the stove (`StoveFire.event`): &"lit", &"caught", &"piece_added", &"piece_caught", &"embers", ...
signal stove_event(id: StringName)
signal curtains_changed
signal front_curtains_changed
signal seat_taken(seat_id: String, participant: int)
signal seat_left(seat_id: String, participant: int)
signal prop_picked(prop_id: String, participant: int)
## `how` is RELEASE_THROW, RELEASE_PUT, RELEASE_SET (at `set_down_at`) or RELEASE_BURN.
signal prop_released(prop_id: String, participant: int, how: StringName)
signal prop_broke(prop_id: String)
signal prop_knocked(prop_id: String, speed: float)
## The game in this box was laid out on the table / went back into its box.
signal table_game_opened(prop_id: String, participant: int)
signal table_game_packed(prop_id: String, participant: int)

const RELEASE_THROW: StringName = &"throw"
const RELEASE_PUT: StringName = &"put"
const RELEASE_BURN: StringName = &"burn"
const RELEASE_SET: StringName = &"set"

const KIND_LOG: String = "log"
const KIND_CARD_BOX: String = "card_box"
const KIND_KETTLE: String = "kettle"
const KIND_MUG: String = "mug"

## The fire in the stove and its rules (`StoveFire`): laid ready at the start of an evening. `stove_changed` passes
## on its changes, `stove_event` what happened (for the view and the sound).
var stove: StoveFire = StoveFire.new()
## The fire burns (flames, not only coals).
var stove_lit: bool:
	get:
		return stove.is_lit()
var curtains_closed: bool = false
## The front window's curtains: a state of their own, independent of the east window's.
var front_curtains_closed: bool = false
## Prop id of the game box whose game lies on the table, or "". The box cannot be carried meanwhile.
var table_game_prop: String = ""
## (prop id) -> bool: somebody at the table has their hands on it (the card box while its lid comes off).
var prop_busy: Callable = Callable()

var _props: Dictionary[String, Dictionary] = {}     # prop id -> {kind, holder, gone}
var _seats: Dictionary[String, int] = {}            # seat id -> participant (0 = free)


func register_prop(prop_id: String, kind: String) -> void:
	_props[prop_id] = {"kind": kind, "holder": 0, "gone": false}
	if kind == KIND_MUG:
		tea.add_mug(prop_id)


func register_seat(seat_id: String) -> void:
	_seats[seat_id] = 0


## Advances time: the fire eats its wood, sinks to coals and goes cold.
func tick(delta: float) -> void:
	turntable.mirror = networked and not _turntable_is_mine()
	turntable.tick(delta)
	stove.tick(delta)
	tea.tick(delta, stove_heat())
	if networked:
		_send_what_runs(delta)


## 0 = no flames, 1 = full fire.
func fire_level() -> float:
	return stove.fire_level()


## Warmth of the stove for the room and the friends: a full fire 1, glowing coals less, a cold stove 0.
func stove_heat() -> float:
	return stove.heat()


## Pieces of wood in the stove.
func stove_logs() -> int:
	return stove.piece_count()


func prop_kind(prop_id: String) -> String:
	return String(_props.get(prop_id, {}).get("kind", ""))


func prop_exists(prop_id: String) -> bool:
	return _props.has(prop_id) and not bool(_props[prop_id]["gone"])


## Id of the prop the participant carries, or "".
func held_prop(participant: int) -> String:
	for prop_id: String in _props:
		if int(_props[prop_id]["holder"]) == participant:
			return prop_id
	return ""


## Who has the prop in their hands, or 0.
func holder_of(prop_id: String) -> int:
	return int(_props[prop_id]["holder"]) if _props.has(prop_id) else 0


## Id of the seat the participant sits on, or "".
func seat_of(participant: int) -> String:
	for seat_id: String in _seats:
		if _seats[seat_id] == participant:
			return seat_id
	return ""


func seat_is_free(seat_id: String) -> bool:
	return _seats.get(seat_id, -1) == 0


func can_pick_up(participant: int, prop_id: String) -> bool:
	return (prop_exists(prop_id) and int(_props[prop_id]["holder"]) == 0 and prop_id != table_game_prop
			and held_prop(participant).is_empty() and seat_of(participant).is_empty()
			and not (prop_busy.is_valid() and bool(prop_busy.call(prop_id))))


func request_pick_up(participant: int, prop_id: String) -> bool:
	if _asks_host(&"request_pick_up", [participant, prop_id]):
		return can_pick_up(participant, prop_id)
	if not can_pick_up(participant, prop_id):
		return false
	_tell(&"request_pick_up", [participant, prop_id])
	_props[prop_id]["holder"] = participant
	if prop_kind(prop_id) == KIND_KETTLE:
		tea.kettle_spot = TeaState.LOOSE
		_tea_left = 0.0
	prop_picked.emit(prop_id, participant)
	return true


## Let go of the carried prop: thrown or put down.
func request_release(participant: int, how: StringName) -> bool:
	if _asks_host(&"request_release", [participant, how]):
		return true
	var prop_id: String = held_prop(participant)
	if prop_id.is_empty() or how == RELEASE_BURN or how == RELEASE_SET:
		return false
	_tell(&"request_release", [participant, how])
	_props[prop_id]["holder"] = 0
	prop_released.emit(prop_id, participant, how)
	return true


func can_add_log(participant: int) -> bool:
	var prop_id: String = held_prop(participant)
	return not prop_id.is_empty() and prop_kind(prop_id) == KIND_LOG and stove.can_add_piece()


## Lay the carried piece of wood into the stove. The piece is gone for good. On a fire or on glowing coals it
## catches by itself; in a cold stove it waits for a new fire.
func request_add_log(participant: int) -> bool:
	if _asks_host(&"request_add_log", [participant]):
		return can_add_log(participant)
	if not can_add_log(participant):
		return false
	_tell(&"request_add_log", [participant])
	var prop_id: String = held_prop(participant)
	_props[prop_id]["holder"] = 0
	_props[prop_id]["gone"] = true
	stove.add_piece()
	prop_released.emit(prop_id, participant, RELEASE_BURN)
	return true


func can_light_stove() -> bool:
	return stove.can_light()


## The paper of the laid fire burns (lit at once: a friend, a test; the player's match goes through
## `request_hold_match`).
func request_light_stove(participant: int) -> bool:
	if _asks_host(&"request_light_stove", [participant]):
		return true
	_tell(&"request_light_stove", [participant])
	return stove.light()


## A burning match is held at the paper of the laid fire for `delta` seconds. True at the moment the fire is lit.
func request_hold_match(participant: int, delta: float) -> bool:
	if _asks_host(&"request_hold_match", [participant, delta]):
		return false
	return stove.hold_match(delta)


func can_prepare_stove() -> bool:
	return stove.can_prepare()


## Lay a new fire in the cold stove (paper and kindling); it is lit with a match again.
func request_prepare_stove(participant: int) -> bool:
	if _asks_host(&"request_prepare_stove", [participant]):
		return true
	_tell(&"request_prepare_stove", [participant])
	return stove.prepare()


## Open or shut the stove's door.
func request_stove_door(participant: int, open: bool) -> bool:
	if _asks_host(&"request_stove_door", [participant, open]):
		return true
	_tell(&"request_stove_door", [participant, open])
	stove.set_door(open)
	return true


func request_toggle_curtains(participant: int) -> bool:
	if _asks_host(&"request_toggle_curtains", [participant]):
		return true
	_tell(&"request_toggle_curtains", [participant])
	curtains_closed = not curtains_closed
	curtains_changed.emit()
	return true


func request_toggle_front_curtains(participant: int) -> bool:
	if _asks_host(&"request_toggle_front_curtains", [participant]):
		return true
	_tell(&"request_toggle_front_curtains", [participant])
	front_curtains_closed = not front_curtains_closed
	front_curtains_changed.emit()
	return true


func can_sit(participant: int, seat_id: String) -> bool:
	return seat_is_free(seat_id) and seat_of(participant).is_empty() and held_prop(participant).is_empty()


func request_sit(participant: int, seat_id: String) -> bool:
	if _asks_host(&"request_sit", [participant, seat_id]):
		return can_sit(participant, seat_id)
	if not can_sit(participant, seat_id):
		return false
	_tell(&"request_sit", [participant, seat_id])
	_seats[seat_id] = participant
	seat_taken.emit(seat_id, participant)
	return true


func request_stand(participant: int) -> bool:
	if _asks_host(&"request_stand", [participant]):
		return true
	var seat_id: String = seat_of(participant)
	if seat_id.is_empty():
		return false
	_tell(&"request_stand", [participant])
	_seats[seat_id] = 0
	seat_left.emit(seat_id, participant)
	return true


## A seated participant may open a game box that lies on the table. Whether the box really lies
## there is a fact of the physical world: whoever simulates the box checks it before asking.
func can_open_table_game(participant: int, prop_id: String) -> bool:
	return (table_game_prop.is_empty() and prop_exists(prop_id) and prop_kind(prop_id) == KIND_CARD_BOX
			and int(_props[prop_id]["holder"]) == 0 and not seat_of(participant).is_empty())


func request_open_table_game(participant: int, prop_id: String) -> bool:
	if _asks_host(&"request_open_table_game", [participant, prop_id]):
		return can_open_table_game(participant, prop_id)
	if not can_open_table_game(participant, prop_id):
		return false
	_tell(&"request_open_table_game", [participant, prop_id])
	table_game_prop = prop_id
	table_game_opened.emit(prop_id, participant)
	return true


func request_pack_table_game(participant: int) -> bool:
	if _asks_host(&"request_pack_table_game", [participant]):
		return true
	if table_game_prop.is_empty() or seat_of(participant).is_empty():
		return false
	_tell(&"request_pack_table_game", [participant])
	var prop_id: String = table_game_prop
	table_game_prop = ""
	table_game_packed.emit(prop_id, participant)
	return true


## Seats that are taken, with who sits there: seat id -> participant.
func seated() -> Dictionary[String, int]:
	var out: Dictionary[String, int] = {}
	for seat_id: String in _seats:
		if _seats[seat_id] != 0:
			out[seat_id] = _seats[seat_id]
	return out


## Physics event from whoever simulates the prop: it broke. A carried prop does not break.
func report_broken(prop_id: String) -> bool:
	if mirror and not _repeating:
		return false
	if not prop_exists(prop_id) or int(_props[prop_id]["holder"]) != 0:
		return false
	_tell(&"report_broken", [prop_id])
	# A mug's tea goes with it (the spill is heard while the mug is still there), and so does its bag.
	if tea.mugs.has(prop_id):
		if tea.spill(prop_id):
			tea_spilled.emit(prop_id)
		tea.lose_mug(prop_id)
	_props[prop_id]["gone"] = true
	prop_broke.emit(prop_id)
	return true


## Physics event from whoever simulates the prop: it hit something hard and stays whole (the kettle).
func report_knocked(prop_id: String, speed: float) -> bool:
	if mirror and not _repeating:
		return false
	if not prop_exists(prop_id):
		return false
	_tell(&"report_knocked", [prop_id, speed])
	prop_knocked.emit(prop_id, speed)
	return true


# --------------------------------------------------------------------------------------------
# Tea
# --------------------------------------------------------------------------------------------

## Somebody drinks from the mug in their hand; the level is already the one after the sip.
signal tea_sipped(participant: int, prop_id: String)
signal tea_spilled(prop_id: String)

## The kettle, the mugs and the tea bags (`TeaState`).
var tea: TeaState = TeaState.new()
## Where a thing was set down exactly (`request_set_down`): prop id -> its place in the room.
var set_down_at: Dictionary[String, Transform3D] = {}

var _tea_left: float = 0.0
var _tea_poured: float = 0.0


## Set the carried thing down exactly at `at`. `spot`: the kettle's place there (`TeaState.SPOT_*`), or &"".
func request_set_down(participant: int, at: Transform3D, spot: StringName = &"") -> bool:
	if _asks_host(&"request_set_down", [participant, at, spot]):
		return true
	var prop_id: String = held_prop(participant)
	if prop_id.is_empty():
		return false
	_tell(&"request_set_down", [participant, at, spot])
	_props[prop_id]["holder"] = 0
	set_down_at[prop_id] = at
	if prop_kind(prop_id) == KIND_KETTLE:
		tea.kettle_spot = spot
		_tea_left = 0.0
	prop_released.emit(prop_id, participant, RELEASE_SET)
	return true


func request_tea_tap(participant: int, on: bool) -> bool:
	if _asks_host(&"request_tea_tap", [participant, on]):
		return true
	tea.tap_on = on
	_tea_left = 0.0
	return true


func request_tea_door(participant: int, open: bool) -> bool:
	if _asks_host(&"request_tea_door", [participant, open]):
		return true
	tea.door_open = open
	_tea_left = 0.0
	return true


## The box of tea out of the open cabinet onto the worktop, or back (it goes in shut).
func request_tea_box(participant: int, out: bool) -> bool:
	if _asks_host(&"request_tea_box", [participant, out]):
		return true
	if not tea.door_open or out == tea.box_out:
		return false
	tea.box_out = out
	tea.box_open = false
	_tea_left = 0.0
	return true


func request_tea_lid(participant: int, open: bool) -> bool:
	if _asks_host(&"request_tea_lid", [participant, open]):
		return true
	if not tea.box_out:
		return false
	tea.box_open = open
	_tea_left = 0.0
	return true


## A tea bag from the open box into the mug, or out of it.
func request_tea_bag(participant: int, mug: String, into: bool) -> bool:
	if _asks_host(&"request_tea_bag", [participant, mug, into]):
		return tea.can_add_bag(mug) if into else tea.has_bag(mug)
	_tea_left = 0.0
	return tea.add_bag(mug) if into else tea.take_bag(mug)


## Water from the kettle in the hand into the mug, for `delta` seconds.
func request_tea_pour(participant: int, mug: String, delta: float) -> bool:
	if _asks_host(&"request_tea_pour", [participant, mug, delta]):
		return tea.can_pour(mug)
	if prop_kind(held_prop(participant)) != KIND_KETTLE:
		return false
	_tea_poured = TEA_BUSY_SEC
	return tea.pour(mug, minf(delta, 0.5))


func can_sip_tea(participant: int) -> bool:
	return tea.can_sip(held_prop(participant))


func request_tea_sip(participant: int) -> bool:
	if _asks_host(&"request_tea_sip", [participant]):
		return can_sip_tea(participant)
	if not can_sip_tea(participant) and not mirror:
		return false
	_tell(&"request_tea_sip", [participant])
	var mug: String = held_prop(participant)
	tea.sip(mug)
	tea_sipped.emit(participant, mug)
	return true


## A seated participant drinks from a mug that stands on the table (nobody holds it): whether there is tea in it.
func can_table_sip(participant: int, mug: String) -> bool:
	return not seat_of(participant).is_empty() and prop_exists(mug) and int(_props[mug]["holder"]) == 0 and tea.can_sip(mug)


func request_table_sip(participant: int, mug: String) -> bool:
	if _asks_host(&"request_table_sip", [participant, mug]):
		return can_table_sip(participant, mug)
	if not can_table_sip(participant, mug) and not mirror:
		return false
	_tell(&"request_table_sip", [participant, mug])
	tea.sip(mug)
	tea_sipped.emit(participant, mug)
	return true


## Physics event from whoever simulates the thing: it lies on its side.
func report_spilled(prop_id: String) -> bool:
	if mirror and not _repeating:
		return false
	if not tea.spill(prop_id) and not mirror:
		return false
	_tell(&"report_spilled", [prop_id])
	tea_spilled.emit(prop_id)
	return true


# --------------------------------------------------------------------------------------------
# Lights, plugs, drawers and the gramophone
# --------------------------------------------------------------------------------------------

## A switch flipped: the pendant lamp and the fairy lights (the wall switch), the floor lamp (its pull cord).
signal switch_changed(switch_id: String, on: bool)
## The mains went off or came back (`power`): every light and everything on a socket follows.
signal power_changed(on: bool)
## A plug was pulled out of its socket or put back.
signal plug_changed(socket_id: String, plugged: bool)
signal drawer_changed(index: int, open: bool)
## Somebody took the dusty record out of the bottom drawer.
signal dusty_record_taken(participant: int)

const SWITCHES: PackedStringArray = ["pendant", "fairy", "floor_lamp"]
## The two rockers of the wall switch by the door (the floor lamp has its own pull cord).
const WALL_SWITCHES: PackedStringArray = ["pendant", "fairy"]
## The neon's socket hangs on this rocker of the wall switch: with it off the neon is dark even when plugged in.
const NEON_SWITCH: String = "fairy"
const SOCKETS: PackedStringArray = ["gramophone", "floor_lamp", "neon", "arcade"]
const DRAWERS: int = 3
## The drawer that holds the dusty record.
const DUSTY_DRAWER: int = 2

var switches: Dictionary[String, bool] = {"pendant": true, "fairy": true, "floor_lamp": true}
var plugs: Dictionary[String, bool] = {"gramophone": true, "floor_lamp": true, "neon": true, "arcade": true}
## The house has mains power. Without it no light gives light and nothing on a socket runs, whatever the switches
## and the plugs say (they can still be pressed and pulled).
var power: bool = true
var drawers: Array[bool] = [false, false, false]
var dusty_record_found: bool = false
## The gramophone's state (its own rules: `TurntableState`); two records lie in its tray from the start.
var turntable: TurntableState = TurntableState.new()


## `dark_start`: the evening starts with every switch off (the arrival, `EveningStart.Mode.ARRIVAL`); the plugs stay in.
func _init(dark_start: bool = false) -> void:
	turntable.add_record(VinylRecords.EVENING)
	turntable.add_record(VinylRecords.ROCK)
	# Method callables, not lambdas: a lambda holds this state, and the stove would then keep its owner alive
	# for ever (Godot: "resources still in use at exit").
	stove.changed.connect(_on_stove_changed)
	stove.event.connect(_on_stove_event)
	turntable.sounded.connect(_on_turntable_sounded)
	if dark_start:
		for switch_id: String in switches:
			switches[switch_id] = false


func _on_stove_changed() -> void:
	stove_changed.emit()


func _on_stove_event(id: StringName) -> void:
	if mirror:
		return          # the host says what happened (`net_in`); here the fire only runs on between its words
	_tell(&"stove_event", [id])
	stove_event.emit(id)


## Whether a light gives light: "pendant", "fairy", "floor_lamp" (switched on and plugged in), "neon" (plugged in
## and the wall switch's `NEON_SWITCH` rocker on) and "arcade" (the arcade's screen and neon edge: plugged in).
func light_on(light_id: String) -> bool:
	if not power:
		return false
	match light_id:
		"pendant", "fairy":
			return switches[light_id]
		"floor_lamp":
			return switches["floor_lamp"] and plugs["floor_lamp"]
		"neon":
			return switches[NEON_SWITCH] and plugs["neon"]
		"arcade":
			return plugs[light_id]
	return false


func request_toggle_switch(participant: int, switch_id: String) -> bool:
	if _asks_host(&"request_toggle_switch", [participant, switch_id]):
		return true
	if not switches.has(switch_id):
		return false
	_tell(&"request_toggle_switch", [participant, switch_id])
	switches[switch_id] = not switches[switch_id]
	switch_changed.emit(switch_id, switches[switch_id])
	return true


## Both rockers of the wall switch by the door (the pendant lamp and the fairy lights, which also feed the neon) to
## `on`. Returns whether anything changed; pressing it again to the same state does nothing.
func request_wall_switch(participant: int, on: bool) -> bool:
	if _asks_host(&"request_wall_switch", [participant, on]):
		return true
	var changed: bool = false
	for switch_id: String in WALL_SWITCHES:
		if switches[switch_id] != on:
			changed = request_toggle_switch(participant, switch_id) or changed
	return changed


func request_toggle_plug(participant: int, socket_id: String) -> bool:
	if _asks_host(&"request_toggle_plug", [participant, socket_id]):
		return true
	if not plugs.has(socket_id):
		return false
	_tell(&"request_toggle_plug", [participant, socket_id])
	plugs[socket_id] = not plugs[socket_id]
	if socket_id == "gramophone":
		turntable.set_powered(plugs[socket_id] and power)
	plug_changed.emit(socket_id, plugs[socket_id])
	return true


## Whether what hangs on a socket has current: plugged in and the mains on.
func socket_live(socket_id: String) -> bool:
	return power and bool(plugs.get(socket_id, false))


## The mains go off or come back. Not a participant's act: the world does it (the fuse box by the gate).
func set_power(on: bool) -> bool:
	if on == power or (mirror and not _repeating):
		return false
	_tell(&"set_power", [on])
	power = on
	turntable.set_powered(plugs["gramophone"] and power)
	power_changed.emit(power)
	return true


func request_toggle_drawer(participant: int, index: int) -> bool:
	if _asks_host(&"request_toggle_drawer", [participant, index]):
		return true
	if index < 0 or index >= DRAWERS:
		return false
	_tell(&"request_toggle_drawer", [participant, index])
	drawers[index] = not drawers[index]
	drawer_changed.emit(index, drawers[index])
	return true


## The dusty record can be taken while its drawer is open, once.
func can_take_dusty_record() -> bool:
	return drawers[DUSTY_DRAWER] and not dusty_record_found


func request_take_dusty_record(participant: int) -> bool:
	if _asks_host(&"request_take_dusty_record", [participant]):
		return can_take_dusty_record()
	if not can_take_dusty_record():
		return false
	_tell(&"request_take_dusty_record", [participant])
	dusty_record_found = true
	turntable.add_record(VinylRecords.DUSTY)
	dusty_record_taken.emit(participant)
	return true


# --------------------------------------------------------------------------------------------
# A network game: one state on every computer
# --------------------------------------------------------------------------------------------
# The host runs a request and tells the others, who run the same request on their own copy; its signals then show it
# there as they do in a solo game. What runs by itself (the fire, the record) is put right by a snapshot now and then.

const STOVE_SEND_SEC: float = 1.0
const STOVE_SEND_BUSY_SEC: float = 0.1          # while a match is held at the paper
const TEA_SEND_SEC: float = 1.0
const TEA_SEND_BUSY_SEC: float = 0.1            # while water runs into the kettle or a mug
const TEA_BUSY_SEC: float = 0.3
const TURNTABLE_SEND_SEC: float = 1.0
const TURNTABLE_SEND_BUSY_SEC: float = 0.1      # while somebody stands at it

## True on a joined player's computer: requests are wishes for the host.
var mirror: bool = false
## Other players' computers follow this state (or this one follows the host's).
var networked: bool = false
## This computer's participant.
var me: int = 1
## Who stands at the gramophone (0 = nobody). Their computer runs the turntable meanwhile, so the arm and the
## records answer their hand at once; otherwise the host runs it.
var turntable_user: int = 0

var _repeating: bool = false                    # a mirror is running what the host has told it
var _repeated: StringName = &""                 # ... this request, until it starts
var _stove_left: float = 0.0
var _turntable_left: float = 0.0


## On a mirror: the wish goes to the host and true comes back (the request ends here). A request made by the scene
## while the host's word is being repeated is dropped: the host has sent its own.
func _asks_host(what: StringName, args: Array) -> bool:
	if not mirror:
		return false
	if _repeating:
		if _repeated == what:
			_repeated = &""
			return false
		return true
	net_out.emit(what, args, 0)
	return true


func _tell(what: StringName, args: Array) -> void:
	if networked and not mirror:
		net_out.emit(what, args, 0)
		if String(what).contains("stove") or what == &"request_add_log":
			_stove_left = minf(_stove_left, 0.05)


## What came from the other side; `from` = the participant who sent it.
func net_in(what: StringName, args: Array, from: int) -> void:
	if what == &"turntable" or what == &"turntable_sound":
		if mirror or from == turntable_user:
			if not _turntable_is_mine():
				turntable.restore(args[0])
				if what == &"turntable_sound":
					turntable.sounded.emit(args[1])
			if not mirror:
				net_out.emit(what, args, from)
		return
	if not mirror:
		if String(what).begins_with("request_") and has_method(what) and not args.is_empty():
			args[0] = from          # everybody asks for themselves only
			callv(what, args)
		return
	match what:
		&"stove":
			stove.restore(args[0])
		&"tea":
			tea.restore(args[0])
		&"stove_event":
			stove_event.emit(args[0])
		_:
			_repeating = true
			_repeated = what
			callv(what, args)
			_repeating = false
			_repeated = &""


## A player left the game: the hands and the chair are free again.
func forget(participant: int) -> void:
	if turntable_user == participant:
		turntable_user = 0
	if mirror:
		return
	request_release(participant, RELEASE_PUT)
	request_stand(participant)


func _turntable_is_mine() -> bool:
	return turntable_user == me or (turntable_user == 0 and not mirror)


func _on_turntable_sounded(kind: StringName) -> void:
	if networked and _turntable_is_mine():
		net_out.emit(&"turntable_sound", [turntable.snapshot(), kind], 0)


func _send_what_runs(delta: float) -> void:
	if not mirror:
		_stove_left -= delta
		if _stove_left <= 0.0:
			_stove_left = STOVE_SEND_BUSY_SEC if stove.paper_catch > 0.0 and not stove.is_lit() else STOVE_SEND_SEC
			net_out.emit(&"stove", [stove.snapshot()], 0)
		_tea_left -= delta
		_tea_poured -= delta
		if _tea_left <= 0.0:
			_tea_left = TEA_SEND_BUSY_SEC if tea.tap_on or _tea_poured > 0.0 else TEA_SEND_SEC
			net_out.emit(&"tea", [tea.snapshot()], 0)
	if _turntable_is_mine():
		_turntable_left -= delta
		if _turntable_left <= 0.0:
			_turntable_left = TURNTABLE_SEND_BUSY_SEC if turntable_user == me else TURNTABLE_SEND_SEC
			net_out.emit(&"turntable", [turntable.snapshot()], 0)
