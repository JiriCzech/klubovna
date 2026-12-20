class_name EveningStart
extends RefCounted
## How the evening starts, passed to the clubhouse scene before it loads (the scene is changed by path, so the choice
## travels in a static field, the way `ZombieFinale.start_outside` does).
##
## - `DEFAULT`: the old start. Lights on, the player at the room's spawn. Tests, the lookdev scenes and the test jump
##   all get this.
## - `ARRIVAL`: every light off (pendant, fairy lights, floor lamp and, as it hangs on the wall switch, the neon), the
##   door shut, the stove cold, the player just inside the doorway facing into the room. Something outside the scene
##   switches the light on with the game's `press_wall_switch()`.
## - `ARRIVED`: the new evening from the menu's "Nový večer", after the arrival that the title screen plays
##   (`ArrivalScene`): the same cold room, but the wall switch is already pressed (the pendant, the fairy lights and
##   the neon are on, the floor lamp is not), and the player stands at `stand_at` looking at `look_at`, exactly where
##   the arrival's camera ended.
##
## - `TURN`: the evening at the moment it turns (the menu's "Konec večera"): the lights on, the friends at the table,
##   the stove burning, and Mum's message a few seconds away. The same game as any evening, only later.
##
## - `RANGE`: the standalone arcade shooting range ("Střelnice"): straight outside the gate with endless magazines,
##   waves, kill/streak counter, best score saved locally, and optional `range_no_grab` tuning switch.
##
## - `FIGHT`: instant rematch straight outside into the evening fight ("Znovu ven").
##
## Use: `EveningStart.mode = EveningStart.Mode.ARRIVED` (with `stand_at` and `look_at`), then change to the clubhouse
## scene. The scene reads the mode once with `take()`, which also puts it back to `DEFAULT`, so a later start never
## inherits it.

enum Mode { DEFAULT, ARRIVAL, ARRIVED, TURN, RANGE, FIGHT }

## Metres inside the door where the player stands at the start of `ARRIVAL`.
const DOORWAY_DEPTH: float = 0.7

static var mode: Mode = Mode.DEFAULT
## When `mode == Mode.RANGE`, disables grabs for gun tuning.
static var range_no_grab: bool = false
## Set to true when the evening fight ends in death so the title screen renders the ruined clubhouse state.
static var ruined: bool = false
## For `ARRIVED`: the floor point the player stands on and the point the eyes look at.
static var stand_at: Vector3 = Vector3.ZERO
static var look_at: Vector3 = Vector3.FORWARD


## The mode the next clubhouse scene starts in; resets it to `DEFAULT`.
static func take() -> Mode:
	var taken: Mode = mode
	mode = Mode.DEFAULT
	return taken


## Whether the evening starts from the dark room (every switch off before anybody presses one).
static func is_dark(start_mode: Mode) -> bool:
	return start_mode == Mode.ARRIVAL or start_mode == Mode.ARRIVED


## Whether the wall switch by the door is already pressed when the evening starts.
static func wall_switch_pressed(start_mode: Mode) -> bool:
	return start_mode == Mode.ARRIVED
