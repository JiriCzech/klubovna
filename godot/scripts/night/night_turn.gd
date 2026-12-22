class_name NightTurn
extends RefCounted
## The moment the evening turns (plan_konec_vecera, step K1): Mum's message, the blackout, the look out of the
## window, the figures coming to the door, the banging. Only the order and the timing live here; the game shows it
## (the phone, the lights, the yard) and tells this class what the player did.
##
##   IDLE -> MESSAGE (the message is on its way and waits to be read)
##        -> DARK    (the mains are gone; "Podívej se z okna")
##        -> SEEN    (the player looked out: the figures walk to the door)
##        -> BANGING (they are at the door; "Zamkni dveře")
##        -> BOARD_FRONT (the door is locked; "Zabedni okno": the front window)
##        -> BREAK   (the front window holds; a short quiet)
##        -> BOARD_EAST (the east window breaks in, arms reach through; "Zabedni i to druhé")
##        -> SEALED  (both windows hold; a breath)
##        -> CRATE   ("Otevři dědovu bednu": unlocked with the key from the vase, the lid pulled up)
##        -> GUNS    (the lid is up; "Vezmi si pistoli")
##        -> ARMED   (the pistol is in the hand; a short quiet)
##        -> POLICE  (the patrol car comes, the shooting, the silence)
##        -> CALL    ("Pomozte mi…"; "Odemkni a jdi ven")
##        -> OPEN    (the door is unlocked)
## A player who never looks out is nudged by a friend, then the figures come anyway and DARK goes straight to BANGING.
##
## In a network game the host's turn runs and the others' are mirrors: they get the stage and the hints from it, and
## what their players do (read, look out, lock, unlock, take the pistol) goes to it as wishes.

enum Stage { IDLE, MESSAGE, DARK, SEEN, BANGING, BOARD_FRONT, BREAK, BOARD_EAST, SEALED, CRATE, GUNS, ARMED, POLICE, CALL, OPEN }

signal stage_changed(stage: Stage)
## A friend says something: `friend` is the index among the friends (0..), `text` the line.
signal line(friend: int, text: String)
## A short hint for the prompt line.
signal hint(text: String)
## The figures set off from the lane to the door.
signal figures_sent
## The east window breaks in.
signal window_broke
## Something hits the east window's glass from outside before it breaks (`count`: 1, 2).
signal window_blow(count: int)
## Something the other computers must know; on a mirror: a wish for the host (multiplayer contract).
signal net_out(what: StringName, args: Array, except: int)
## Somebody on another computer turned the key in the front door (`locked`) or opened it: the lock is heard.
signal door_turned(locked: bool)

const MESSAGE_TEXT: String = "Jste v pořádku? Nejezděte domů. Lidi venku se napadají. Zamkněte se."
## The light dies this long after the message is read, or this long after it came when nobody reads it.
const AFTER_READ_SEC: float = 3.0
const UNREAD_SEC: float = 20.0
## In the dark: the friends' lines, the nudge to the window, and the figures that come without a look.
const SHRUG_AT: float = 1.8
const TORCH_AT: float = 4.2
const NUDGE_AT: float = 8.5
const UNSEEN_FIGURES_AT: float = 3.5
## After the look: a friend's gasp; the banging starts when a figure is at the door, at the latest after this long.
const GASP_AT: float = 1.0
const WALK_MOST_SEC: float = 13.0
## The quiet between the front window's last nail and the east window breaking in.
const BREAK_AFTER_SEC: float = 3.5
## In that quiet something hits the east window's glass twice (the pane cracks), and a friend hears the first blow.
const BLOW_AT: PackedFloat32Array = [1.0, 2.2]
const LINE_BLOW: String = "Ticho. Slyšíte to?"
## The breath after the last board, the quiet with the pistol in the hand before the siren, and when a friend
## hears it (the police now start rolling right when the crate opens).
const SEALED_QUIET_SEC: float = 2.4
const ARMED_QUIET_SEC: float = 0.0
const SIREN_HEARD_AT: float = 1.0

const LINE_SHRUG: String = "To je jen výpadek, ne?"
const LINE_TORCH: String = "Kdo má baterku?"
const LINE_NUDGE: String = "Běž se podívat z okna."
const LINE_GASP: String = "Co to…"
const HINT_TORCH: String = "[L] Baterka"
const OBJECTIVE_WINDOW: String = "Podívej se z okna"
const OBJECTIVE_DOOR: String = "Zamkni dveře"
const OBJECTIVE_BOARD: String = "Zabedni okno"
const OBJECTIVE_BOARD_EAST: String = "Zabedni i to druhé"
const LINE_BOARD: String = "Zabedni to!"
const OBJECTIVE_CRATE: String = "Otevři dědovu bednu"
const OBJECTIVE_GUN: String = "Vezmi si pistoli"
const OBJECTIVE_OUT: String = "Odemkni a jdi ven"
const LINE_CRATE: String = "Dědova bedna! Je zamčená… klíč bývá ve staré váze!"
const LINE_GUNS: String = "Děda měl pistole?!"
const LINE_SIREN: String = "Slyšíte? Policajti!"
const LINE_SIREN_FAR: String = "Počkat… slyšíte z dálky sirénu?"
const HINT_GUN: String = "[LTM] Střílet   [PTM] Mířit   [R] Nabít   [F/Q] Odstrčit"
## With nobody to say it: where the crate's key is, told when the crate's turn comes and again when it stays hidden.
const HINT_KEY_HIDDEN: String = "Klíč od bedny bývá ve staré váze"
const HINT_KEY_LIES: String = "Klíč od bedny leží ve střepech z vázy"
const KEY_AGAIN_SEC: float = 40.0
enum Key { HIDDEN, LIES, TAKEN }

var stage: Stage = Stage.IDLE
## Seconds in the current stage.
var time: float = 0.0
## The figures are on their way (or there).
var figures_out: bool = false
## True on a joined player's computer: the stages come from the host.
var mirror: bool = false
## Real players only: nobody speaks the friends' lines, what is needed comes as a `hint`.
var no_friends: bool = false
## How many players there are besides the host's own (the light dies soon after everybody has read their message).
var others: int = 0
## Where the crate's key is now: a function that gives a `Key`. Without one it counts as hidden.
var key_state: Callable = Callable()
var _blows: int = 0                  # blows on the east window's glass in the BREAK stage

var _read_for: float = -1.0          # seconds since the message was read (-1 = not yet)
var _said: Dictionary[String, bool] = {}
var _walk_time: float = 0.0
var _police_finished: bool = false
var _siren_said: bool = false
var _readers: Dictionary[int, bool] = {}          # host: who of the others has read their message
var _lookers: Dictionary[int, bool] = {}          # host: who of the others looks out of the front window
var _told_read: bool = false                      # mirror: what the host already knows
var _told_look: bool = false
var _asked: bool = false
var _gun_elsewhere: bool = false
var _key_left: float = 0.0


## Starts the turn (Mum's message goes out). False when it already runs.
func start() -> bool:
	if mirror or stage != Stage.IDLE:
		return false
	_police_finished = false
	_siren_said = false
	_set_stage(Stage.MESSAGE)
	return true


func is_running() -> bool:
	return stage != Stage.IDLE


## The mains are gone (from DARK on).
func is_dark() -> bool:
	return stage >= Stage.DARK


## The line top left, "" when there is nothing to do.
func objective() -> String:
	match stage:
		Stage.DARK:
			return OBJECTIVE_WINDOW
		Stage.BANGING:
			return OBJECTIVE_DOOR
		Stage.BOARD_FRONT:
			return OBJECTIVE_BOARD
		Stage.BOARD_EAST:
			return OBJECTIVE_BOARD_EAST
		Stage.CRATE:
			return OBJECTIVE_CRATE
		Stage.GUNS:
			return OBJECTIVE_GUN
		Stage.CALL:
			return OBJECTIVE_OUT
	return ""


## The player locked the door. False when it is not the moment for it.
func lock_door() -> bool:
	if stage != Stage.BANGING:
		return false
	if mirror:
		return _ask(&"lock_door")
	_set_stage(Stage.BOARD_FRONT)
	net_out.emit(&"door", [true], 0)
	return true


## The door is locked (from BOARD_FRONT until it is unlocked again).
func door_locked() -> bool:
	return stage >= Stage.BOARD_FRONT and stage < Stage.OPEN


## Called when the distant police siren begins while the player approaches grandpa's crate.
func notify_distant_siren() -> void:
	if _siren_said:
		return
	_siren_said = true
	_say(1, LINE_SIREN_FAR)


## The crate's lid gave.
func crate_opened() -> void:
	if stage == Stage.CRATE and not mirror:
		_set_stage(Stage.GUNS)
		_say(2, LINE_GUNS)


## The player took a pistol out of the crate.
func gun_taken() -> void:
	if mirror:
		hint.emit(HINT_GUN)
		net_out.emit(&"gun", [], 0)
		return
	if stage == Stage.GUNS or _gun_elsewhere:
		hint.emit(HINT_GUN)
	_first_gun()


func _first_gun() -> void:
	if stage == Stage.GUNS:
		if _police_finished:
			_set_stage(Stage.CALL)
		else:
			_set_stage(Stage.POLICE)


## It has gone quiet outside after the shooting.
func police_done() -> void:
	if mirror:
		return
	_police_finished = true
	if stage == Stage.POLICE or stage == Stage.ARMED:
		_set_stage(Stage.CALL)


## The player unlocked the door again. False when it is not the moment for it.
func unlock_door() -> bool:
	if stage != Stage.CALL:
		return false
	if mirror:
		return _ask(&"unlock_door")
	_set_stage(Stage.OPEN)
	net_out.emit(&"door", [false], 0)
	return true


## Every board of a window holds: the front one (`front`) or the east one.
func window_boarded(front: bool) -> void:
	if mirror:
		return
	if front and stage == Stage.BOARD_FRONT:
		_set_stage(Stage.BREAK)
	elif not front and stage == Stage.BOARD_EAST:
		_set_stage(Stage.SEALED)


## Advances time. `message_read`: Mum's message came and was read; `looking_out`: the player stands at the front
## window and looks out; `at_door`: a figure has reached the door.
func tick(delta: float, message_read: bool, looking_out: bool, at_door: bool) -> void:
	if stage == Stage.IDLE:
		return
	time += delta
	if mirror:
		_tell_host(message_read, looking_out)
		return
	message_read = message_read and _readers.size() >= others
	looking_out = looking_out or _lookers.values().has(true)
	if figures_out:
		_walk_time += delta
	match stage:
		Stage.MESSAGE:
			if message_read and _read_for < 0.0:
				_read_for = 0.0
			elif _read_for >= 0.0:
				_read_for += delta
			if _read_for >= AFTER_READ_SEC or time >= UNREAD_SEC:
				_set_stage(Stage.DARK)
		Stage.DARK:
			_say_once("shrug", SHRUG_AT, 0, LINE_SHRUG)
			if _say_once("torch", TORCH_AT, 1, LINE_TORCH):
				_hint_all(HINT_TORCH)
			if looking_out and time > 0.4:
				_send_figures()
				_set_stage(Stage.SEEN)
				return
			_say_once("nudge", NUDGE_AT, 2, LINE_NUDGE)
			if time >= UNSEEN_FIGURES_AT:
				_send_figures()
			if figures_out and (at_door or _walk_time >= WALK_MOST_SEC):
				_set_stage(Stage.BANGING)
		Stage.SEEN:
			_say_once("gasp", GASP_AT, 0, LINE_GASP)
			if at_door or _walk_time >= WALK_MOST_SEC:
				_set_stage(Stage.BANGING)
		Stage.BREAK:
			if _blows < BLOW_AT.size() and time >= BLOW_AT[_blows]:
				_blows += 1
				window_blow.emit(_blows)
			_say_once("blow", BLOW_AT[0] + 0.6, 0, LINE_BLOW)
			if time >= BREAK_AFTER_SEC:
				_set_stage(Stage.BOARD_EAST)
				window_broke.emit()
				_say(1, LINE_BOARD)
		Stage.SEALED:
			if time >= SEALED_QUIET_SEC:
				_set_stage(Stage.CRATE)
				_say(0, LINE_CRATE)
				_key_left = 0.0
		Stage.CRATE:
			if no_friends:
				_tell_about_key(delta)
		Stage.GUNS:
			if not _siren_said and time >= SIREN_HEARD_AT:
				_siren_said = true
				_say(1, LINE_SIREN)
		Stage.ARMED:
			if time >= ARMED_QUIET_SEC:
				_set_stage(Stage.POLICE)
		Stage.POLICE:
			if not _siren_said and time >= SIREN_HEARD_AT:
				_siren_said = true
				_say(1, LINE_SIREN)


func _send_figures() -> void:
	if figures_out:
		return
	figures_out = true
	_walk_time = 0.0
	figures_sent.emit()


func _say_once(key: String, at: float, friend: int, text: String) -> bool:
	if time < at or _said.has(key):
		return false
	_said[key] = true
	_say(friend, text)
	return true


func _say(friend: int, text: String) -> void:
	if not no_friends:
		line.emit(friend, text)


## A hint for every player.
func _hint_all(text: String) -> void:
	hint.emit(text)
	net_out.emit(&"hint", [text], 0)


## Where the key is, as the crate's turn comes; again after a while when nobody has found it.
func _tell_about_key(delta: float) -> void:
	_key_left -= delta
	if _key_left > 0.0:
		return
	_key_left = KEY_AGAIN_SEC
	var where: int = int(key_state.call()) if key_state.is_valid() else int(Key.HIDDEN)
	if where == Key.HIDDEN:
		_hint_all(HINT_KEY_HIDDEN)
	elif where == Key.LIES:
		_hint_all(HINT_KEY_LIES)


# --------------------------------------------------------------------------------------------
# The same turn on every computer
# --------------------------------------------------------------------------------------------

## What came from the other side (multiplayer contract).
func net_in(what: StringName, args: Array, from: int) -> void:
	if mirror:
		match what:
			&"stage":
				figures_out = bool(args[1])
				_set_stage(int(args[0]) as Stage)
			&"hint":
				hint.emit(String(args[0]))
			&"door":
				door_turned.emit(bool(args[0]))
		return
	match what:
		&"read":
			_readers[from] = true
		&"looking":
			_lookers[from] = bool(args[0])
		&"lock_door":
			if stage == Stage.BANGING:
				_set_stage(Stage.BOARD_FRONT)
				_door_from(true, from)
		&"unlock_door":
			if stage == Stage.CALL:
				_set_stage(Stage.OPEN)
				_door_from(false, from)
		&"gun":
			_gun_elsewhere = true
			_first_gun()


## A player is gone from the game: nobody waits for them.
func forget_player(participant: int) -> void:
	_readers.erase(participant)
	_lookers.erase(participant)
	others = maxi(others - 1, 0)


func _door_from(locked: bool, from: int) -> void:
	net_out.emit(&"door", [locked], from)
	door_turned.emit(locked)


## A mirror's wish, once until the stage moves on.
func _ask(what: StringName) -> bool:
	if _asked:
		return false
	_asked = true
	net_out.emit(what, [], 0)
	return true


func _tell_host(message_read: bool, looking_out: bool) -> void:
	if message_read and not _told_read and stage >= Stage.MESSAGE:
		_told_read = true
		net_out.emit(&"read", [], 0)
	if looking_out != _told_look and stage == Stage.DARK:
		_told_look = looking_out
		net_out.emit(&"looking", [looking_out], 0)


func _set_stage(new_stage: Stage) -> void:
	stage = new_stage
	time = 0.0
	_blows = 0
	_said.clear()
	_asked = false
	if not mirror:
		net_out.emit(&"stage", [int(stage), figures_out], 0)
	stage_changed.emit(stage)
