class_name TurntableState
extends RefCounted
## The gramophone's rules: which record lies in the tray, in the hand or on the platter and which side is up,
## the lid, the motor and its speed, the tonearm and the needle, and where in its groove the needle plays.
## No nodes: `RecordPlayer` shows the state and plays its sound.
##
## The arm's position is the needle's distance from the spindle (`arm_radius`, metres). A needle lowered onto a
## turning record follows the groove inwards: through the lead-in, through the music (time is linear in the
## radius), then down the run-out spiral into the locked groove, where it clicks once a turn. After
## RETURN_TURNS turns there the arm lifts, swings back to its rest and the motor stops (an automatic return).

## Something happened that has a sound: needle_down, needle_up, scratch, motor_on, motor_off, speed, volume, lid_open,
## lid_close, record_out, record_in, record_placed, record_lifted, flipped, runout_click, arm_return, arm_rest.
signal sounded(kind: StringName)

const SPEED_33: float = 1.0
const SPEED_45: float = 1.35                 # 45 rpm against 33 1/3
const SPIN_UP_SEC: float = 0.8               # the platter reaches its speed
const SPIN_DOWN_SEC: float = 2.5             # ... and runs down when the motor stops
const REVOLUTION_SEC: float = 1.8            # one turn at 33 1/3 rpm
const LEAD_IN_SEC: float = 2.6               # from the record's edge to the music
const RUNOUT_SEC: float = 2.4                # from the music's end down the run-out spiral to the locked groove
const RETURN_TURNS: int = 2
const ARM_RETURN_SEC: float = 1.7
const CUE_DOWN_SEC: float = 0.9              # the cue lever lowers the needle slowly ...
const CUE_UP_SEC: float = 0.3                # ... and lifts it quickly
const ARM_MIN_RADIUS: float = 0.030          # the arm stops this close to the spindle
const DEFAULT_LENGTH_SEC: float = 180.0
const PLAYING_SPEED: float = 0.05            # below this the music is silent (the platter has nearly stopped)
const VOLUME_STEPS: int = 5                  # the volume knob's steps ...
const VOLUME_START: int = 2                  # ... and where it stands at first

## Groove radii (m) and the record's radius; `rest_radius` is the needle's distance from the spindle with the
## arm on its rest. RecordPlayer sets them from room.json; the defaults are the room build's.
var music_in: float = 0.146
var music_out: float = 0.064
var lock_radius: float = 0.054
var record_radius: float = 0.1515
var rest_radius: float = 0.266

## Records in the tray, each in its sleeve (ids of `VinylRecords`), in the order they lie.
var tray: Array[int] = []
## The record the player holds (out of its sleeve), or -1.
var in_hand: int = -1
## The record on the platter, or -1.
var on_platter: int = -1
## The side facing up of the record in the hand, or of the one on the platter while the hand is empty: 0 = A,
## 1 = B. The platter's record keeps its own side while another record is in the hand (`platter_side`).
var side: int = 0
var lid_open: bool = true
## The gramophone's plug is in.
var powered: bool = true
## The start button: the motor turns while it is on and the plug is in.
var motor_on: bool = false
var speed_45: bool = false
## The volume knob: 0 = quiet .. VOLUME_STEPS - 1 = very loud (`is_loud`). The gramophone starts in the middle.
var volume_step: int = VOLUME_START
## The cue lever: true lowers the needle, false lifts it.
var cue_down: bool = false
## 1 = the needle raised, 0 = down on the record (or on the rest); the cue lever moves it.
var needle_height: float = 1.0
var arm_radius: float = 0.266
## Fraction of the 33 1/3 turn rate the platter turns at (1.35 at 45 rpm).
var platter_speed: float = 0.0
## The platter's angle (radians; it turns clockwise seen from above, so the angle falls).
var platter_angle: float = 0.0
## The arm swings back to its rest on its own.
var returning: bool = false

## This copy follows another player's turntable (a network game): it runs on by itself, but what sounds comes from there.
var mirror: bool = false

var _lengths: Dictionary[int, PackedFloat64Array] = {}      # record id -> [side A, side B] seconds
var _locked_turns: float = 0.0
var _was_down: bool = false
var _platter_side: int = 0                                  # the platter record's side while the hand holds another


func _init() -> void:
	arm_radius = rest_radius


## Groove radii and the arm's rest from room.json ("grooves", "record") and the turntable's geometry.
func configure(grooves: Dictionary, record: Dictionary, rest: float) -> void:
	music_in = float(grooves.get("music_in", music_in))
	music_out = float(grooves.get("music_out", music_out))
	lock_radius = float(grooves.get("lock", lock_radius))
	record_radius = float(record.get("radius", record_radius))
	var was_at_rest: bool = at_rest()
	rest_radius = rest
	if was_at_rest:
		arm_radius = rest_radius


func _sound(kind: StringName) -> void:
	if not mirror:
		sounded.emit(kind)


## Everything the players' hands and the time have done to it (not the power: that follows the plug and the mains).
func snapshot() -> Dictionary:
	return {"tray": tray.duplicate(), "in_hand": in_hand, "on_platter": on_platter, "side": side, "platter_side": _platter_side,
			"lid_open": lid_open, "motor_on": motor_on, "speed_45": speed_45, "cue_down": cue_down, "needle_height": needle_height,
			"arm_radius": arm_radius, "platter_speed": platter_speed, "platter_angle": platter_angle, "returning": returning,
			"locked_turns": _locked_turns, "was_down": _was_down, "volume_step": volume_step}


func restore(saved: Dictionary) -> void:
	tray.assign(saved["tray"])
	in_hand = saved["in_hand"]
	on_platter = saved["on_platter"]
	side = saved["side"]
	_platter_side = saved["platter_side"]
	lid_open = saved["lid_open"]
	motor_on = saved["motor_on"]
	speed_45 = saved["speed_45"]
	cue_down = saved["cue_down"]
	needle_height = saved["needle_height"]
	arm_radius = saved["arm_radius"]
	platter_speed = saved["platter_speed"]
	platter_angle = saved["platter_angle"]
	returning = saved["returning"]
	_locked_turns = saved["locked_turns"]
	_was_down = saved["was_down"]
	volume_step = int(saved.get("volume_step", volume_step))


func set_lengths(record_id: int, side_a_sec: float, side_b_sec: float) -> void:
	_lengths[record_id] = PackedFloat64Array([side_a_sec, side_b_sec])


func side_length(record_id: int, record_side: int) -> float:
	if _lengths.has(record_id):
		return _lengths[record_id][record_side]
	return DEFAULT_LENGTH_SEC


func add_record(record_id: int) -> void:
	if not tray.has(record_id) and in_hand != record_id and on_platter != record_id:
		tray.append(record_id)


# --------------------------------------------------------------------------------------------
# What the state says
# --------------------------------------------------------------------------------------------

func at_rest() -> bool:
	return arm_radius >= rest_radius - 0.001


## The needle is down in the groove of the record on the platter.
func needle_on_record() -> bool:
	return on_platter >= 0 and needle_height <= 0.0 and arm_radius <= record_radius and not returning


## Where the needle is: &"lead_in", &"music", &"runout", &"locked", or &"" when it is not in a groove.
func zone() -> StringName:
	if not needle_on_record():
		return &""
	if arm_radius > music_in:
		return &"lead_in"
	if arm_radius > music_out:
		return &"music"
	if arm_radius > lock_radius + 0.0001:
		return &"runout"
	return &"locked"


## Seconds into the side's music at the needle (0 before the music, the side's length after it).
func track_time() -> float:
	var length: float = side_length(on_platter, platter_side()) if on_platter >= 0 else DEFAULT_LENGTH_SEC
	return clampf((music_in - arm_radius) / (music_in - music_out), 0.0, 1.0) * length


## The music sounds: the needle is in the music and the platter turns.
func playing() -> bool:
	return zone() == &"music" and platter_speed >= PLAYING_SPEED


## The needle is down on a turning record (crackle, clicks; the music too while `playing()`).
func sounding() -> bool:
	return zone() != &"" and platter_speed >= PLAYING_SPEED


## How fast the music plays against its own speed (follows the platter: it spins up and runs down).
func pitch() -> float:
	return platter_speed


func drive_speed() -> float:
	if not (motor_on and powered):
		return 0.0
	return SPEED_45 if speed_45 else SPEED_33


# --------------------------------------------------------------------------------------------
# What the player does (each returns whether it happened)
# --------------------------------------------------------------------------------------------

## Takes the record out of its sleeve in the tray (side A up).
func take_out(record_id: int) -> bool:
	if in_hand >= 0 or not tray.has(record_id):
		return false
	tray.erase(record_id)
	in_hand = record_id
	_platter_side = side
	side = 0
	_sound(&"record_out")
	return true


## Puts the record in the hand back into its sleeve in the tray.
func put_back() -> bool:
	if in_hand < 0:
		return false
	tray.append(in_hand)
	in_hand = -1
	if on_platter >= 0:
		side = _platter_side
	_sound(&"record_in")
	return true


## The side facing up of the record on the platter.
func platter_side() -> int:
	return _platter_side if in_hand >= 0 and on_platter >= 0 else side


## The arm is clear of the record: up and off it (at its rest or beyond the record's edge).
func arm_clear() -> bool:
	return needle_height >= 1.0 and not cue_down and not returning and arm_radius > record_radius + 0.004


func can_place() -> bool:
	return in_hand >= 0 and on_platter < 0 and lid_open and arm_clear()


func place_on_platter() -> bool:
	if not can_place():
		return false
	on_platter = in_hand
	in_hand = -1
	_sound(&"record_placed")
	return true


func can_lift() -> bool:
	return on_platter >= 0 and in_hand < 0 and lid_open and arm_clear()


## Lifts the record off the platter into the hand.
func lift_from_platter() -> bool:
	if not can_lift():
		return false
	in_hand = on_platter
	on_platter = -1
	_sound(&"record_lifted")
	return true


func can_flip() -> bool:
	return in_hand >= 0 or (on_platter >= 0 and lid_open and arm_clear())


## Turns the record over (in the hand, or on the platter with the arm clear of it).
func flip() -> bool:
	if not can_flip():
		return false
	side = 1 - side
	_sound(&"flipped")
	return true


func toggle_lid() -> bool:
	lid_open = not lid_open
	_sound(&"lid_open" if lid_open else &"lid_close")
	return true


## The start button. Without power it clicks and nothing turns.
func toggle_motor() -> bool:
	motor_on = not motor_on
	_sound(&"motor_on" if motor_on else &"motor_off")
	return true


func toggle_speed() -> bool:
	speed_45 = not speed_45
	_sound(&"speed")
	return true


## Turns the volume knob to `step` (kept within its range). Returns whether it moved.
func set_volume(step: int) -> bool:
	var to: int = clampi(step, 0, VOLUME_STEPS - 1)
	if to == volume_step:
		return false
	volume_step = to
	_sound(&"volume")
	return true


## The knob is at its top: music this loud bothers the others in the room.
func is_loud() -> bool:
	return volume_step >= VOLUME_STEPS - 1


func toggle_cue() -> bool:
	if returning:
		return false
	cue_down = not cue_down
	return true


func can_move_arm() -> bool:
	return lid_open and not returning


## The player moves the arm (by its finger lift) to put the needle `radius` from the spindle. A needle that was
## down is lifted first (a short scratch if it was playing).
func move_arm(radius: float) -> bool:
	if not can_move_arm():
		return false
	if cue_down or needle_height < 1.0:
		if needle_on_record() and platter_speed >= PLAYING_SPEED:
			_sound(&"scratch")
		cue_down = false
		needle_height = 1.0
		_set_down(false)
	arm_radius = clampf(radius, ARM_MIN_RADIUS, rest_radius)
	_locked_turns = 0.0
	return true


func set_powered(on: bool) -> void:
	powered = on


# --------------------------------------------------------------------------------------------
# Time
# --------------------------------------------------------------------------------------------

func tick(delta: float) -> void:
	_tick_platter(delta)
	_tick_needle(delta)
	if returning:
		arm_radius = move_toward(arm_radius, rest_radius, (rest_radius - lock_radius) / ARM_RETURN_SEC * delta)
		if at_rest():
			returning = false
			motor_on = false
			_sound(&"arm_rest")
		return
	if needle_on_record() and platter_speed > 0.0:
		_follow_groove(delta * platter_speed)


func _tick_platter(delta: float) -> void:
	var goal: float = drive_speed()
	if platter_speed < goal:
		platter_speed = minf(platter_speed + delta * SPEED_45 / SPIN_UP_SEC, goal)
	else:
		platter_speed = maxf(platter_speed - delta * SPEED_33 / SPIN_DOWN_SEC, goal)
	platter_angle = wrapf(platter_angle - platter_speed * TAU / REVOLUTION_SEC * delta, -TAU, TAU)


func _tick_needle(delta: float) -> void:
	if cue_down and not returning:
		needle_height = maxf(needle_height - delta / CUE_DOWN_SEC, 0.0)
	else:
		needle_height = minf(needle_height + delta / CUE_UP_SEC, 1.0)
	_set_down(needle_height <= 0.0)


## Tracks the needle touching down and lifting off (the sounds).
func _set_down(down: bool) -> void:
	if down == _was_down:
		return
	_was_down = down
	if at_rest():
		_sound(&"arm_rest" if down else &"needle_up")
	elif down:
		_sound(&"needle_down")
	else:
		_sound(&"needle_up")


## Moves the needle along the groove for `turns_time` seconds of nominal-speed turning (time times speed).
func _follow_groove(turns_time: float) -> void:
	var left: float = turns_time
	var guard: int = 0
	while left > 0.0 and guard < 8:
		guard += 1
		match zone():
			&"lead_in":
				var rate: float = (record_radius - music_in) / LEAD_IN_SEC
				var need: float = (arm_radius - music_in) / rate
				if need > left:
					arm_radius -= rate * left
					return
				arm_radius = music_in
				left -= need
				# Exactly on the boundary the zone would still read lead-in: step into the music.
				arm_radius -= 0.000001
			&"music":
				var rate: float = (music_in - music_out) / side_length(on_platter, platter_side())
				var need: float = (arm_radius - music_out) / rate
				if need > left:
					arm_radius -= rate * left
					return
				arm_radius = music_out - 0.000001
				left -= need
			&"runout":
				var rate: float = (music_out - lock_radius) / RUNOUT_SEC
				var need: float = (arm_radius - lock_radius) / rate
				if need > left:
					arm_radius -= rate * left
					return
				arm_radius = lock_radius
				left -= need
				_locked_turns = 0.0
			&"locked":
				var before: float = _locked_turns
				_locked_turns += left / REVOLUTION_SEC
				if floorf(_locked_turns) > floorf(before):
					_sound(&"runout_click")
				if _locked_turns >= float(RETURN_TURNS):
					_auto_return()
				return
			_:
				return


## The end of the side: the arm lifts and swings back to its rest; the motor stops when it gets there.
func _auto_return() -> void:
	cue_down = false
	needle_height = 1.0
	_set_down(false)
	returning = true
	_locked_turns = 0.0
	_sound(&"arm_return")
