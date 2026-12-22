class_name CardRulesMirror
extends CardGameRules
## The rules of Šlus as a joined player's `CardTable` sees them. It decides nothing: `request()` sends
## the wish to the host, and what the host's rules did comes back through `net_in()`.
##
## The host (`CardRulesHost`) sends every event together with the state its rules had at that very
## moment, cut down to what this seat may know. The state is taken over first and the event emitted
## after it, so whoever listens to `happened` and `secret` reads the same values here as on the host.
##
## A card whose face this seat may not see is `CardDeck.NO_CARD` everywhere: in the rows, in the piles,
## in somebody else's hand (`is_holding()` is still true then).

## A wish for the host: `&"cmd", [command]`.
signal net_out(what: StringName, args: Array, except: int)
## The host's rules refused a command of this seat (it came too late, or twice). Nothing changed.
signal refused(command: Dictionary, reason: String)

## The seat of the local player, the only one that may send commands from here.
var own_seat: int = -1

var _holding: bool = false


## `overrides`: the host's `rules.config` (what differs from `DEFAULT_CONFIG` is enough).
func _init(seats: int, seat: int, overrides: Dictionary = {}) -> void:
	super(seats, 0, overrides)
	own_seat = seat
	_deck.fill(CardDeck.NO_CARD)


## Sends the command to the host. True = it is on its way, not that it was accepted: an accepted
## command comes back as events, a refused one through `refused`.
func request(seat: int, command: Dictionary) -> bool:
	last_error = ""
	if seat != own_seat:
		return _refuse("not the seat of this player")
	net_out.emit(&"cmd", [command.duplicate(true)], 0)
	return true


## What the host's `CardRulesHost` sent to this seat.
func net_in(what: StringName, args: Array, _from: int) -> void:
	match what:
		&"event":
			_take_over(args[1])
			happened.emit(args[0])
		&"secret":
			_take_over(args[1])
			secret.emit(own_seat, args[0])
		&"state":
			_take_over(args[0])
		&"refused":
			last_error = String(args[1])
			refused.emit(args[0], last_error)


func is_holding() -> bool:
	return _holding


## Complete for the own seat. For another seat it shows no more than this seat may know.
func view_for(seat: int) -> Dictionary:
	var view: Dictionary = super(seat)
	view["holding"] = _holding
	return view


## The state of the host's rules (`CardRulesHost.state_for`).
func _take_over(given: Dictionary) -> void:
	var state: Dictionary = given.duplicate(true)
	var view: Dictionary = state["view"]
	phase = int(view["phase"]) as Phase
	step = int(view["step"]) as Step
	current_seat = view["current_seat"]
	caller = view["caller"]
	first_seat = view["first_seat"]
	round_number = view["round"]
	pending_power = int(view["pending_power"]) as CardDeck.Power
	totals = view["totals"]
	round_scores = view["round_scores"]
	winners = view["winners"]
	round_sums = state["round_sums"]
	storm_seat = state["storm_seat"]
	deck_ran_out = state["deck_ran_out"]
	history.clear()
	for written: PackedInt32Array in state["history"]:
		history.append(written)
	_deck.resize(int(view["deck_count"]))
	_deck.fill(CardDeck.NO_CARD)
	_discard.resize(int(view["discard_count"]))
	_discard.fill(CardDeck.NO_CARD)
	if not _discard.is_empty():
		_discard[_discard.size() - 1] = int(view["discard_top"])
	_holding = view["holding"]
	_held = view["held"]
	_dealt = state["dealt"]
	_turns_taken = view["turns_taken"]
	var table: Array = view["table"]
	var face_up: Array = state["revealed"]
	var looked_at: Array = state["peeked"]
	for seat: int in range(seat_count):
		_slots[seat] = PackedInt32Array(table[seat] as Array)
		_revealed[seat] = face_up[seat]
		_peeked[seat] = looked_at[seat]
