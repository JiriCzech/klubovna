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

signal stove_changed
## What happened in the stove (`StoveFire.event`): &"lit", &"caught", &"piece_added", &"piece_caught", &"embers", ...
signal stove_event(id: StringName)
signal curtains_changed
signal front_curtains_changed
signal seat_taken(seat_id: String, participant: int)
signal seat_left(seat_id: String, participant: int)
signal prop_picked(prop_id: String, participant: int)
## `how` is RELEASE_THROW, RELEASE_PUT or RELEASE_BURN.
signal prop_released(prop_id: String, participant: int, how: StringName)
signal prop_broke(prop_id: String)
## The game in this box was laid out on the table / went back into its box.
signal table_game_opened(prop_id: String, participant: int)
signal table_game_packed(prop_id: String, participant: int)

const RELEASE_THROW: StringName = &"throw"
const RELEASE_PUT: StringName = &"put"
const RELEASE_BURN: StringName = &"burn"

const KIND_LOG: String = "log"
const KIND_CARD_BOX: String = "card_box"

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

var _props: Dictionary[String, Dictionary] = {}     # prop id -> {kind, holder, gone}
var _seats: Dictionary[String, int] = {}            # seat id -> participant (0 = free)


func register_prop(prop_id: String, kind: String) -> void:
	_props[prop_id] = {"kind": kind, "holder": 0, "gone": false}


func register_seat(seat_id: String) -> void:
	_seats[seat_id] = 0


## Advances time: the fire eats its wood, sinks to coals and goes cold.
func tick(delta: float) -> void:
	turntable.tick(delta)
	stove.tick(delta)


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
			and held_prop(participant).is_empty() and seat_of(participant).is_empty())


func request_pick_up(participant: int, prop_id: String) -> bool:
	if not can_pick_up(participant, prop_id):
		return false
	_props[prop_id]["holder"] = participant
	prop_picked.emit(prop_id, participant)
	return true


## Let go of the carried prop: thrown or put down.
func request_release(participant: int, how: StringName) -> bool:
	var prop_id: String = held_prop(participant)
	if prop_id.is_empty() or how == RELEASE_BURN:
		return false
	_props[prop_id]["holder"] = 0
	prop_released.emit(prop_id, participant, how)
	return true


func can_add_log(participant: int) -> bool:
	var prop_id: String = held_prop(participant)
	return not prop_id.is_empty() and prop_kind(prop_id) == KIND_LOG and stove.can_add_piece()


## Lay the carried piece of wood into the stove. The piece is gone for good. On a fire or on glowing coals it
## catches by itself; in a cold stove it waits for a new fire.
func request_add_log(participant: int) -> bool:
	if not can_add_log(participant):
		return false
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
func request_light_stove(_participant: int) -> bool:
	return stove.light()


## A burning match is held at the paper of the laid fire for `delta` seconds. True at the moment the fire is lit.
func request_hold_match(_participant: int, delta: float) -> bool:
	return stove.hold_match(delta)


func can_prepare_stove() -> bool:
	return stove.can_prepare()


## Lay a new fire in the cold stove (paper and kindling); it is lit with a match again.
func request_prepare_stove(_participant: int) -> bool:
	return stove.prepare()


## Open or shut the stove's door.
func request_stove_door(_participant: int, open: bool) -> bool:
	stove.set_door(open)
	return true


func request_toggle_curtains(_participant: int) -> bool:
	curtains_closed = not curtains_closed
	curtains_changed.emit()
	return true


func request_toggle_front_curtains(_participant: int) -> bool:
	front_curtains_closed = not front_curtains_closed
	front_curtains_changed.emit()
	return true


func can_sit(participant: int, seat_id: String) -> bool:
	return seat_is_free(seat_id) and seat_of(participant).is_empty() and held_prop(participant).is_empty()


func request_sit(participant: int, seat_id: String) -> bool:
	if not can_sit(participant, seat_id):
		return false
	_seats[seat_id] = participant
	seat_taken.emit(seat_id, participant)
	return true


func request_stand(participant: int) -> bool:
	var seat_id: String = seat_of(participant)
	if seat_id.is_empty():
		return false
	_seats[seat_id] = 0
	seat_left.emit(seat_id, participant)
	return true


## A seated participant may open a game box that lies on the table. Whether the box really lies
## there is a fact of the physical world: whoever simulates the box checks it before asking.
func can_open_table_game(participant: int, prop_id: String) -> bool:
	return (table_game_prop.is_empty() and prop_exists(prop_id) and prop_kind(prop_id) == KIND_CARD_BOX
			and int(_props[prop_id]["holder"]) == 0 and not seat_of(participant).is_empty())


func request_open_table_game(participant: int, prop_id: String) -> bool:
	if not can_open_table_game(participant, prop_id):
		return false
	table_game_prop = prop_id
	table_game_opened.emit(prop_id, participant)
	return true


func request_pack_table_game(participant: int) -> bool:
	if table_game_prop.is_empty() or seat_of(participant).is_empty():
		return false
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
	if not prop_exists(prop_id) or int(_props[prop_id]["holder"]) != 0:
		return false
	_props[prop_id]["gone"] = true
	prop_broke.emit(prop_id)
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
	if dark_start:
		for switch_id: String in switches:
			switches[switch_id] = false


func _on_stove_changed() -> void:
	stove_changed.emit()


func _on_stove_event(id: StringName) -> void:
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


func request_toggle_switch(_participant: int, switch_id: String) -> bool:
	if not switches.has(switch_id):
		return false
	switches[switch_id] = not switches[switch_id]
	switch_changed.emit(switch_id, switches[switch_id])
	return true


## Both rockers of the wall switch by the door (the pendant lamp and the fairy lights, which also feed the neon) to
## `on`. Returns whether anything changed; pressing it again to the same state does nothing.
func request_wall_switch(participant: int, on: bool) -> bool:
	var changed: bool = false
	for switch_id: String in WALL_SWITCHES:
		if switches[switch_id] != on:
			changed = request_toggle_switch(participant, switch_id) or changed
	return changed


func request_toggle_plug(_participant: int, socket_id: String) -> bool:
	if not plugs.has(socket_id):
		return false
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
	if on == power:
		return false
	power = on
	turntable.set_powered(plugs["gramophone"] and power)
	power_changed.emit(power)
	return true


func request_toggle_drawer(_participant: int, index: int) -> bool:
	if index < 0 or index >= DRAWERS:
		return false
	drawers[index] = not drawers[index]
	drawer_changed.emit(index, drawers[index])
	return true


## The dusty record can be taken while its drawer is open, once.
func can_take_dusty_record() -> bool:
	return drawers[DUSTY_DRAWER] and not dusty_record_found


func request_take_dusty_record(participant: int) -> bool:
	if not can_take_dusty_record():
		return false
	dusty_record_found = true
	turntable.add_record(VinylRecords.DUSTY)
	dusty_record_taken.emit(participant)
	return true
