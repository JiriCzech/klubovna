class_name CardRulesHost
extends RefCounted
## The host's side of a card game between real players: it listens to the real `CardGameRules` and
## tells every remote seat what that seat may know (`out`); the wishes of the remote players come in
## through `net_in`. The other end is a `CardRulesMirror`.
##
## Messages to a seat, in the order things happened:
##   event   [event, state]     what everybody at the table sees
##   secret  [event, state]     only for the seat it belongs to (the face of a card it looked at)
##   state   [state]            after a request, when it changed something after its last event
##   refused [command, reason]  the rules did not take a command of this seat
## `state` is `state_for(seat)` at the moment of the event. Another player's face-down cards, their
## drawn card and the order of the deck are in none of them.
##
## Make it right after the rules and before anybody else listens to them, and keep it in a variable:
## the rules do not hold it.

## A message for the player on `participant_seat` (a seat of the rules), for nobody else.
signal out(participant_seat: int, what: StringName, args: Array)
## Never sent: a message of the card game always belongs to one seat (`out`). It is here so that this
## object can be connected like every other part of a network game.
@warning_ignore("unused_signal")
signal net_out(what: StringName, args: Array, except: int)

var _rules: CardGameRules = null
var _players: PackedInt32Array = PackedInt32Array()      # seat -> participant
var _remote: PackedInt32Array = PackedInt32Array()       # seats of the players on other computers
var _told: Dictionary[int, Dictionary] = {}              # seat -> the state it was sent last


## `players`: who sits on each seat of the rules (participant ids); `own_id`: the host's own player.
func _init(rules: CardGameRules, players: PackedInt32Array, own_id: int) -> void:
	_rules = rules
	_players = players.duplicate()
	for seat: int in range(_players.size()):
		if _players[seat] != own_id:
			_remote.append(seat)
	_rules.happened.connect(_on_happened)
	_rules.secret.connect(_on_secret)
	_rules.settled.connect(_on_settled)


## A message from participant `from`. The seat comes from who sent it, never from the message.
func net_in(what: StringName, args: Array, from: int) -> void:
	var seat: int = _players.find(from)
	if what != &"cmd" or not _remote.has(seat) or args.is_empty() or not args[0] is Dictionary:
		return
	var command: Dictionary = args[0]
	if not _rules.request(seat, command):
		out.emit(seat, &"refused", [command, _rules.last_error])


## Participant `who` left the game: nothing more is sent to them or taken from them.
func participant_left(who: int) -> void:
	var index: int = _remote.find(_players.find(who))
	if index != -1:
		_remote.remove_at(index)


## Everything `seat` may know right now, as plain data: `view_for(seat)` and the rest of what is public.
func state_for(seat: int) -> Dictionary:
	var face_up: Array = []
	var looked_at: Array = []
	for other: int in range(_rules.seat_count):
		face_up.append(_rules._revealed[other].duplicate())
		looked_at.append(_rules._peeked[other].duplicate())
	var history: Array = []
	for written: PackedInt32Array in _rules.history:
		history.append(written.duplicate())
	return {
		"view": _rules.view_for(seat), "revealed": face_up, "peeked": looked_at, "dealt": _rules._dealt,
		"round_sums": _rules.round_sums.duplicate(), "storm_seat": _rules.storm_seat,
		"deck_ran_out": _rules.deck_ran_out, "history": history,
	}


func _on_happened(event: Dictionary) -> void:
	for seat: int in _remote:
		_told[seat] = state_for(seat)
		out.emit(seat, &"event", [event.duplicate(true), _told[seat]])


func _on_secret(seat: int, event: Dictionary) -> void:
	if _remote.has(seat):
		_told[seat] = state_for(seat)
		out.emit(seat, &"secret", [event.duplicate(true), _told[seat]])


func _on_settled() -> void:
	for seat: int in _remote:
		var state: Dictionary = state_for(seat)
		if state != _told.get(seat, {}):
			_told[seat] = state
			out.emit(seat, &"state", [state])
