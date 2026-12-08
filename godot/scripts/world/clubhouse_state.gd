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
signal curtains_changed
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
## One log burns this long.
const LOG_BURN_SEC: float = 240.0
## Logs that fit into the stove at once.
const STOVE_CAPACITY: int = 3
## A fresh fire needs this long to catch; the last embers fade over FIRE_FADE_SEC.
const FIRE_KINDLE_SEC: float = 4.0
const FIRE_FADE_SEC: float = 45.0

var stove_fuel_sec: float = 0.0
var stove_lit: bool = false
var curtains_closed: bool = false
## Prop id of the game box whose game lies on the table, or "". The box cannot be carried meanwhile.
var table_game_prop: String = ""

var _stove_burning_sec: float = 0.0
var _props: Dictionary[String, Dictionary] = {}     # prop id -> {kind, holder, gone}
var _seats: Dictionary[String, int] = {}            # seat id -> participant (0 = free)


func register_prop(prop_id: String, kind: String) -> void:
	_props[prop_id] = {"kind": kind, "holder": 0, "gone": false}


func register_seat(seat_id: String) -> void:
	_seats[seat_id] = 0


## Advances time: the fire eats its fuel and goes out when nothing is left.
func tick(delta: float) -> void:
	turntable.tick(delta)
	if not stove_lit:
		return
	_stove_burning_sec += delta
	stove_fuel_sec = maxf(stove_fuel_sec - delta, 0.0)
	if stove_fuel_sec <= 0.0:
		stove_lit = false
		stove_changed.emit()


## 0 = cold stove, 1 = full fire.
func fire_level() -> float:
	if not stove_lit:
		return 0.0
	return smoothstep(0.0, 1.0, _stove_burning_sec / FIRE_KINDLE_SEC) * smoothstep(0.0, 1.0, stove_fuel_sec / FIRE_FADE_SEC)


## Logs in the stove, counting the one that is burning down.
func stove_logs() -> int:
	return ceili(stove_fuel_sec / LOG_BURN_SEC - 0.0001)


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
	return (not prop_id.is_empty() and prop_kind(prop_id) == KIND_LOG
			and stove_fuel_sec + LOG_BURN_SEC <= STOVE_CAPACITY * LOG_BURN_SEC + 0.001)


## Put the carried log into the stove. The log is gone for good.
func request_add_log(participant: int) -> bool:
	if not can_add_log(participant):
		return false
	var prop_id: String = held_prop(participant)
	_props[prop_id]["holder"] = 0
	_props[prop_id]["gone"] = true
	stove_fuel_sec += LOG_BURN_SEC
	prop_released.emit(prop_id, participant, RELEASE_BURN)
	stove_changed.emit()
	return true


func can_light_stove() -> bool:
	return not stove_lit and stove_fuel_sec > 0.0


func request_light_stove(_participant: int) -> bool:
	if not can_light_stove():
		return false
	stove_lit = true
	_stove_burning_sec = 0.0
	stove_changed.emit()
	return true


func request_toggle_curtains(_participant: int) -> bool:
	curtains_closed = not curtains_closed
	curtains_changed.emit()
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
## A plug was pulled out of its socket or put back.
signal plug_changed(socket_id: String, plugged: bool)
signal drawer_changed(index: int, open: bool)
## Somebody took the dusty record out of the bottom drawer.
signal dusty_record_taken(participant: int)

const SWITCHES: PackedStringArray = ["pendant", "fairy", "floor_lamp"]
const SOCKETS: PackedStringArray = ["gramophone", "floor_lamp", "neon", "arcade"]
const DRAWERS: int = 3
## The drawer that holds the dusty record.
const DUSTY_DRAWER: int = 2

var switches: Dictionary[String, bool] = {"pendant": true, "fairy": true, "floor_lamp": true}
var plugs: Dictionary[String, bool] = {"gramophone": true, "floor_lamp": true, "neon": true, "arcade": true}
var drawers: Array[bool] = [false, false, false]
var dusty_record_found: bool = false
## The gramophone's state (its own rules: `TurntableState`); two records lie in its tray from the start.
var turntable: TurntableState = TurntableState.new()


func _init() -> void:
	turntable.add_record(VinylRecords.EVENING)
	turntable.add_record(VinylRecords.ROCK)


## Whether a light gives light: "pendant", "fairy", "floor_lamp" (switched on and plugged in), "neon" and
## "arcade" (the arcade's screen and neon edge: plugged in).
func light_on(light_id: String) -> bool:
	match light_id:
		"pendant", "fairy":
			return switches[light_id]
		"floor_lamp":
			return switches["floor_lamp"] and plugs["floor_lamp"]
		"neon", "arcade":
			return plugs[light_id]
	return false


func request_toggle_switch(_participant: int, switch_id: String) -> bool:
	if not switches.has(switch_id):
		return false
	switches[switch_id] = not switches[switch_id]
	switch_changed.emit(switch_id, switches[switch_id])
	return true


func request_toggle_plug(_participant: int, socket_id: String) -> bool:
	if not plugs.has(socket_id):
		return false
	plugs[socket_id] = not plugs[socket_id]
	if socket_id == "gramophone":
		turntable.set_powered(plugs[socket_id])
	plug_changed.emit(socket_id, plugs[socket_id])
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
