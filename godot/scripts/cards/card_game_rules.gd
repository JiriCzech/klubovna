class_name CardGameRules
extends RefCounted
## Rules of the clubhouse card game Šlus: the authority for one table.
##
## Pure logic: no nodes, no input, no timing. A seat (0..seat_count-1) sends a command through
## `request()`; the rules check it, change the state and tell the table what happened:
## - `happened(event)` is what everybody at the table can see,
## - `secret(seat, event)` is what only that seat learns (the face of a card it looked at).
## Shuffling happens here and nowhere else. Presentation and NPC brains work from the events and
## from `view_for(seat)`, never from the hidden cards, so the same rules can later run on a host.
##
## The game is played by hand: nothing advances by itself. Shuffling, dealing card by card, turning
## the cards over at the end, writing the score and collecting the cards are all commands.
##
## Commands (`{"cmd": ...}`):
##   shuffle, deal, peek {slot}, draw, take_discard, swap {slot}, swap_many {slots}, discard,
##   power_peek {target, slot}, power_swap {slot, target, target_slot}, skip_power,
##   call, reveal {slot}, write_score, collect
##
## Rows: every seat is dealt `cards_per_seat` cards, but a row changes length during play
## (`swap_many`), so everything after the deal uses `row_size(seat)`. A card that came from the
## discard pile, and a card that was named in a set that failed, lies face up (`is_revealed`) until
## it leaves the row, and every view shows it.
##
## A round ends one turn after a call for every other seat, or at once after the turn in which the
## deck ran out.

signal happened(event: Dictionary)
signal secret(seat: int, event: Dictionary)
## An accepted request is done. Some of its changes come after its last event (the step after a
## discarded power card, the phase after the score was written), so the state is complete only now.
signal settled

enum Phase {
	BOXED,        ## all cards in one pile, not shuffled yet
	DEAL,         ## shuffled; cards are dealt one by one
	PEEK,         ## everybody looks at two of their own cards
	PLAY,         ## turns
	REVEAL,       ## the round was called and played out; everybody turns their cards over
	SCORE,        ## all cards are face up; the round's score waits to be written down
	ROUND_DONE,   ## score written; the cards wait to be collected for the next round
	GAME_OVER,    ## somebody passed the end score; collecting the cards starts a new game
}

enum Step {
	CHOOSE,        ## the seat on turn decides: draw, take the discard, or call
	HOLD_DECK,     ## holds a card drawn from the deck: swap it in or discard it
	HOLD_DISCARD,  ## holds the card taken from the discard pile: must swap it in
	POWER,         ## discarded a power card: may use its power
}

const MIN_SEATS: int = 2
const MAX_SEATS: int = 4

const DEFAULT_CONFIG: Dictionary = {
	"cards_per_seat": 4,
	"peeks": 2,
	"caller_penalty": 10,     # added to the caller's score when somebody else has a lower sum
	"end_score": 100,         # the game ends when a total passes this
	"storm_others": 50,       # what everybody else scores when a seat ends a round with the storm hand
	"drop_at": 100,           # a total of exactly this drops to `drop_to`, once per seat in a game
	"drop_to": 50,
	"penalty_from": 3,        # a failed set of this many cards or more costs a penalty card
}

## The storm hand: exactly these cards (by number) and no others.
const STORM_HAND: PackedInt32Array = [12, 12, 13, 13]

var seat_count: int = 0
var config: Dictionary = {}
var phase: Phase = Phase.BOXED
var step: Step = Step.CHOOSE
## Seat on turn (PLAY), or -1.
var current_seat: int = -1
## Seat that called the end of the round, or -1.
var caller: int = -1
## Seat that plays first in this round.
var first_seat: int = 0
var round_number: int = 1
var pending_power: CardDeck.Power = CardDeck.Power.NONE
## Why the last request was refused ("" after a successful one). For tests and debugging.
var last_error: String = ""
## Sum of the cards of every seat in the round that was just revealed (SCORE onwards).
var round_sums: PackedInt32Array = PackedInt32Array()
## What every seat scores for that round (the caller's 0 or penalty, the storm hand).
var round_scores: PackedInt32Array = PackedInt32Array()
## Seat that ended the round with the storm hand, or -1.
var storm_seat: int = -1
## True when the round ended because the deck ran out.
var deck_ran_out: bool = false
var totals: PackedInt32Array = PackedInt32Array()
## One entry per written round: the round_scores of that round.
var history: Array[PackedInt32Array] = []
var winners: PackedInt32Array = PackedInt32Array()

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _deck: PackedInt32Array = PackedInt32Array()       # top card is the last element
var _discard: PackedInt32Array = PackedInt32Array()    # top card is the last element
var _slots: Array[PackedInt32Array] = []               # [seat][slot] -> card; rows change length in play
var _revealed: Array[PackedByteArray] = []             # [seat][slot] -> 1 when face up (taken from the discard pile, or turned over at the end)
var _peeked: Array[PackedByteArray] = []               # [seat][slot] -> 1 when looked at in PEEK
var _dropped: PackedByteArray = PackedByteArray()      # [seat] -> 1 when its total already dropped once in this game
var _held: int = CardDeck.NO_CARD
var _dealt: int = 0
var _turns_taken: int = 0


func _init(seats: int, rng_seed: int, overrides: Dictionary = {}) -> void:
	seat_count = clampi(seats, MIN_SEATS, MAX_SEATS)
	config = DEFAULT_CONFIG.duplicate()
	config.merge(overrides, true)
	_rng.seed = rng_seed
	totals.resize(seat_count)
	_dropped.resize(seat_count)
	_gather()


# --------------------------------------------------------------------------------------------
# Commands
# --------------------------------------------------------------------------------------------

## The only way to change the game. Returns false (and sets `last_error`) when the rules refuse.
func request(seat: int, command: Dictionary) -> bool:
	last_error = ""
	if seat < 0 or seat >= seat_count:
		return _refuse("no such seat")
	if not _carry_out(seat, command):
		return false
	settled.emit()
	return true


func _carry_out(seat: int, command: Dictionary) -> bool:
	match String(command.get("cmd", "")):
		"shuffle":
			return _shuffle(seat)
		"deal":
			return _deal(seat)
		"peek":
			return _peek(seat, int(command.get("slot", -1)))
		"draw":
			return _draw(seat)
		"take_discard":
			return _take_discard(seat)
		"swap":
			return _swap(seat, int(command.get("slot", -1)))
		"swap_many":
			return _swap_many(seat, command.get("slots", []))
		"discard":
			return _discard_held(seat)
		"power_peek":
			return _power_peek(seat, int(command.get("target", -1)), int(command.get("slot", -1)))
		"power_swap":
			return _power_swap(seat, int(command.get("slot", -1)), int(command.get("target", -1)), int(command.get("target_slot", -1)))
		"skip_power":
			return _skip_power(seat)
		"call":
			return _call(seat)
		"reveal":
			return _reveal(seat, int(command.get("slot", -1)))
		"write_score":
			return _write_score(seat)
		"collect":
			return _collect(seat)
	return _refuse("unknown command")


func _shuffle(seat: int) -> bool:
	if phase != Phase.BOXED:
		return _refuse("the cards are not in one pile")
	for index: int in range(_deck.size() - 1, 0, -1):
		var other: int = _rng.randi_range(0, index)
		var card: int = _deck[index]
		_deck[index] = _deck[other]
		_deck[other] = card
	phase = Phase.DEAL
	_dealt = 0
	happened.emit({"type": "shuffle", "seat": seat})
	return true


func _deal(seat: int) -> bool:
	if phase != Phase.DEAL:
		return _refuse("nothing to deal")
	var target: Dictionary = next_deal_target()
	var to_seat: int = target["seat"]
	var to_slot: int = target["slot"]
	_slots[to_seat][to_slot] = _pop(_deck)
	_dealt += 1
	happened.emit({"type": "deal", "seat": to_seat, "slot": to_slot, "dealer": seat})
	if _dealt >= seat_count * cards_per_seat():
		# The top card of the deck starts the discard pile, face up. Its power does nothing.
		var first: int = _pop(_deck)
		_discard.append(first)
		happened.emit({"type": "first_discard", "card": first, "dealer": seat})
		phase = Phase.PEEK
		happened.emit({"type": "peek_start"})
	return true


func _peek(seat: int, slot: int) -> bool:
	if phase != Phase.PEEK:
		return _refuse("not the time to look at cards")
	if not _slot_ok(seat, slot):
		return _refuse("no such card")
	if _peeked[seat][slot] == 1:
		return _refuse("already looked at this card")
	if peeks_left(seat) <= 0:
		return _refuse("no looks left")
	_peeked[seat][slot] = 1
	happened.emit({"type": "peek", "seat": seat, "slot": slot})
	secret.emit(seat, {"type": "peek", "seat": seat, "owner": seat, "slot": slot, "card": _slots[seat][slot]})
	for other: int in range(seat_count):
		if peeks_left(other) > 0:
			return true
	phase = Phase.PLAY
	step = Step.CHOOSE
	current_seat = first_seat
	_turns_taken = 0
	happened.emit({"type": "turn", "seat": current_seat})
	return true


func _draw(seat: int) -> bool:
	if not _on_turn(seat, Step.CHOOSE):
		return false
	if _deck.is_empty():
		return _refuse("no cards left to draw")
	_held = _pop(_deck)
	step = Step.HOLD_DECK
	happened.emit({"type": "draw", "seat": seat})
	secret.emit(seat, {"type": "draw", "seat": seat, "card": _held})
	return true


func _take_discard(seat: int) -> bool:
	if not _on_turn(seat, Step.CHOOSE):
		return false
	if _discard.is_empty():
		return _refuse("the discard pile is empty")
	_held = _pop(_discard)
	step = Step.HOLD_DISCARD
	happened.emit({"type": "take", "seat": seat, "card": _held})
	return true


func _swap(seat: int, slot: int) -> bool:
	if phase != Phase.PLAY or seat != current_seat or (step != Step.HOLD_DECK and step != Step.HOLD_DISCARD):
		return _refuse("no card in hand to swap in")
	if not _slot_ok(seat, slot):
		return _refuse("no such card")
	var from_discard: bool = step == Step.HOLD_DISCARD
	var old: int = _slots[seat][slot]
	var placed: int = _held
	_slots[seat][slot] = placed
	# A card from the discard pile lies face up; a card from the deck face down.
	_revealed[seat][slot] = 1 if from_discard else 0
	_held = CardDeck.NO_CARD
	_discard.append(old)
	# Everybody sees the card that was thrown out; the new card is known only if it came from the discard pile.
	happened.emit({"type": "swap", "seat": seat, "slot": slot, "discarded": old, "from_discard": from_discard,
			"card": placed if from_discard else CardDeck.NO_CARD})
	secret.emit(seat, {"type": "placed", "seat": seat, "slot": slot, "card": placed})
	_end_turn()
	return true


## The held card for two or more own cards. All named cards are shown to everybody. When they all
## have the same rank they go to the discard pile, the held card takes the first named slot and the
## other named slots disappear. Otherwise they stay, face up from now on, and the held card is added
## at the end of the row; a failed set of `penalty_from` cards or more also brings a penalty card
## from the deck, face down and unseen, to the end of the row.
func _swap_many(seat: int, named: Variant) -> bool:
	if phase != Phase.PLAY or seat != current_seat or (step != Step.HOLD_DECK and step != Step.HOLD_DISCARD):
		return _refuse("no card in hand to swap in")
	if not (named is Array or named is PackedInt32Array):
		return _refuse("no cards named")
	var slots: Array = []
	for value: Variant in named:
		var slot: int = int(value)
		if not _slot_ok(seat, slot):
			return _refuse("no such card")
		if slots.has(slot):
			return _refuse("a card is named twice")
		slots.append(slot)
	if slots.size() < 2:
		return _refuse("name at least two cards")
	var from_discard: bool = step == Step.HOLD_DISCARD
	var placed: int = _held
	var cards: Array = []
	for slot: int in slots:
		cards.append(_slots[seat][slot])
	happened.emit({"type": "set_shown", "seat": seat, "slots": slots.duplicate(), "cards": cards.duplicate()})
	var matched: bool = true
	for card: int in cards:
		matched = matched and CardDeck.rank(card) == CardDeck.rank(cards[0])
	_held = CardDeck.NO_CARD
	var final_slot: int
	if matched:
		for card: int in cards:
			_discard.append(card)
		_slots[seat][slots[0]] = placed
		_revealed[seat][slots[0]] = 1 if from_discard else 0
		var removed: Array = slots.slice(1)
		removed.sort()
		removed.reverse()
		for slot: int in removed:
			_slots[seat].remove_at(slot)
			_revealed[seat].remove_at(slot)
			_peeked[seat].remove_at(slot)
		final_slot = int(slots[0]) - removed.filter(func(slot: int) -> bool: return slot < int(slots[0])).size()
		happened.emit({"type": "set_matched", "seat": seat, "slots": slots.duplicate(), "slot": final_slot, "discarded": cards.duplicate(),
				"from_discard": from_discard, "card": placed if from_discard else CardDeck.NO_CARD})
	else:
		for slot: int in slots:
			_revealed[seat][slot] = 1
		_slots[seat].append(placed)
		_revealed[seat].append(1 if from_discard else 0)
		_peeked[seat].append(0)
		final_slot = _slots[seat].size() - 1
		var penalty: bool = slots.size() >= int(config["penalty_from"]) and not _deck.is_empty()
		if penalty:
			_slots[seat].append(_pop(_deck))
			_revealed[seat].append(0)
			_peeked[seat].append(0)
		happened.emit({"type": "set_failed", "seat": seat, "slots": slots.duplicate(), "slot": final_slot,
				"from_discard": from_discard, "card": placed if from_discard else CardDeck.NO_CARD, "penalty": penalty})
	secret.emit(seat, {"type": "placed", "seat": seat, "slot": final_slot, "card": placed})
	_end_turn()
	return true


func _discard_held(seat: int) -> bool:
	if not _on_turn(seat, Step.HOLD_DECK):
		return false
	var card: int = _held
	_held = CardDeck.NO_CARD
	_discard.append(card)
	var card_power: CardDeck.Power = CardDeck.power(card)
	happened.emit({"type": "discard", "seat": seat, "card": card, "power": card_power})
	if card_power == CardDeck.Power.NONE:
		_end_turn()
	else:
		pending_power = card_power
		step = Step.POWER
	return true


func _power_peek(seat: int, target: int, slot: int) -> bool:
	if not _on_turn(seat, Step.POWER):
		return false
	if target < 0 or target >= seat_count or not _slot_ok(target, slot):
		return _refuse("no such card")
	if pending_power == CardDeck.Power.PEEK_OWN and target != seat:
		return _refuse("this power looks at an own card")
	if pending_power == CardDeck.Power.PEEK_OTHER and target == seat:
		return _refuse("this power looks at somebody else's card")
	if pending_power != CardDeck.Power.PEEK_OWN and pending_power != CardDeck.Power.PEEK_OTHER:
		return _refuse("this power does not look at a card")
	if _revealed[target][slot] == 1:
		return _refuse("this card already lies face up")
	happened.emit({"type": "power_peek", "seat": seat, "target": target, "slot": slot})
	secret.emit(seat, {"type": "peek", "seat": seat, "owner": target, "slot": slot, "card": _slots[target][slot]})
	_end_turn()
	return true


func _power_swap(seat: int, slot: int, target: int, target_slot: int) -> bool:
	if not _on_turn(seat, Step.POWER):
		return false
	if pending_power != CardDeck.Power.SWAP:
		return _refuse("this power does not swap cards")
	if target < 0 or target >= seat_count or target == seat or not _slot_ok(seat, slot) or not _slot_ok(target, target_slot):
		return _refuse("no such card")
	var own: int = _slots[seat][slot]
	_slots[seat][slot] = _slots[target][target_slot]
	_slots[target][target_slot] = own
	# A face-up card stays face up wherever it goes.
	var own_face_up: int = _revealed[seat][slot]
	_revealed[seat][slot] = _revealed[target][target_slot]
	_revealed[target][target_slot] = own_face_up
	happened.emit({"type": "power_swap", "seat": seat, "slot": slot, "target": target, "target_slot": target_slot})
	_end_turn()
	return true


func _skip_power(seat: int) -> bool:
	if not _on_turn(seat, Step.POWER):
		return false
	happened.emit({"type": "power_skip", "seat": seat})
	_end_turn()
	return true


func _call(seat: int) -> bool:
	if not _on_turn(seat, Step.CHOOSE):
		return false
	if caller != -1:
		return _refuse("the round was already called")
	caller = seat
	happened.emit({"type": "call", "seat": seat})
	_end_turn()
	return true


func _reveal(seat: int, slot: int) -> bool:
	if phase != Phase.REVEAL:
		return _refuse("not the time to turn cards over")
	if not _slot_ok(seat, slot):
		return _refuse("no such card")
	if _revealed[seat][slot] == 1:
		return _refuse("already face up")
	_revealed[seat][slot] = 1
	happened.emit({"type": "reveal", "seat": seat, "slot": slot, "card": _slots[seat][slot]})
	if _all_face_up():
		_score_round()
	return true


func _write_score(seat: int) -> bool:
	if phase != Phase.SCORE:
		return _refuse("no score to write down")
	history.append(round_scores.duplicate())
	var dropped: PackedInt32Array = PackedInt32Array()
	for index: int in range(seat_count):
		totals[index] += round_scores[index]
		if totals[index] == int(config["drop_at"]) and _dropped[index] == 0:
			totals[index] = int(config["drop_to"])
			_dropped[index] = 1
			dropped.append(index)
	var lowest: int = totals[0]
	var highest: int = totals[0]
	for total: int in totals:
		lowest = mini(lowest, total)
		highest = maxi(highest, total)
	happened.emit({"type": "score_written", "seat": seat, "scores": round_scores.duplicate(), "totals": totals.duplicate(),
			"dropped": dropped})
	if highest > int(config["end_score"]):
		# The lowest total wins; among equal totals the lower score of the last round.
		var best_last: int = -1
		for index: int in range(seat_count):
			if totals[index] == lowest and (best_last == -1 or round_scores[index] < best_last):
				best_last = round_scores[index]
		winners = PackedInt32Array()
		for index: int in range(seat_count):
			if totals[index] == lowest and round_scores[index] == best_last:
				winners.append(index)
		phase = Phase.GAME_OVER
		happened.emit({"type": "game_over", "winners": winners.duplicate()})
	else:
		phase = Phase.ROUND_DONE
	return true


func _collect(seat: int) -> bool:
	if phase != Phase.ROUND_DONE and phase != Phase.GAME_OVER:
		return _refuse("the round is not finished")
	var new_game: bool = phase == Phase.GAME_OVER
	if new_game:
		totals.fill(0)
		history.clear()
		winners = PackedInt32Array()
		round_number = 1
		_dropped.fill(0)
		first_seat = (first_seat + 1) % seat_count
	else:
		round_number += 1
		first_seat = _next_starter()
	_gather()
	happened.emit({"type": "collected", "seat": seat, "new_game": new_game})
	return true


# --------------------------------------------------------------------------------------------
# What everybody may know
# --------------------------------------------------------------------------------------------

## Cards dealt to every seat. After the deal a row may be shorter or longer: see `row_size`.
func cards_per_seat() -> int:
	return int(config["cards_per_seat"])


## Cards lying in a seat's row right now.
func row_size(seat: int) -> int:
	return _slots[seat].size()


func deck_count() -> int:
	return _deck.size()


func discard_count() -> int:
	return _discard.size()


## The face-up card on top of the discard pile, or -1.
func discard_top() -> int:
	return _discard[_discard.size() - 1] if not _discard.is_empty() else CardDeck.NO_CARD


## Looks a seat still has in the PEEK phase.
func peeks_left(seat: int) -> int:
	return int(config["peeks"]) - _peeked[seat].count(1)


func has_peeked(seat: int, slot: int) -> bool:
	return _peeked[seat][slot] == 1


func is_revealed(seat: int, slot: int) -> bool:
	return _revealed[seat][slot] == 1


## The face of a card that lies face up, or -1 while it is face down.
func revealed_card(seat: int, slot: int) -> int:
	return _slots[seat][slot] if _revealed[seat][slot] == 1 else CardDeck.NO_CARD


## Who gets the next dealt card: {seat, slot}. Cards go round the table starting with the first seat.
func next_deal_target() -> Dictionary:
	@warning_ignore("integer_division")
	return {"seat": (first_seat + _dealt) % seat_count, "slot": _dealt / seat_count}


func cards_left_to_deal() -> int:
	return seat_count * cards_per_seat() - _dealt if phase == Phase.DEAL else 0


## True when the seat on turn holds a card (drawn or taken).
func is_holding() -> bool:
	return _held != CardDeck.NO_CARD


func turns_taken() -> int:
	return _turns_taken


## Everything `seat` is allowed to know right now, as plain data.
func view_for(seat: int) -> Dictionary:
	var table: Array = []
	for other: int in range(seat_count):
		var row: Array = []
		for slot: int in range(row_size(other)):
			row.append(revealed_card(other, slot))
		table.append(row)
	var held: int = CardDeck.NO_CARD
	if _held != CardDeck.NO_CARD and (step == Step.HOLD_DISCARD or seat == current_seat):
		held = _held
	return {
		"seat": seat, "seat_count": seat_count, "phase": phase, "step": step, "current_seat": current_seat,
		"caller": caller, "first_seat": first_seat, "round": round_number, "pending_power": pending_power,
		"deck_count": _deck.size(), "discard_count": _discard.size(), "discard_top": discard_top(),
		"holding": _held != CardDeck.NO_CARD, "held": held, "table": table,
		"peeks_left": peeks_left(seat), "turns_taken": _turns_taken,
		"totals": totals.duplicate(), "round_scores": round_scores.duplicate(), "winners": winners.duplicate(),
	}


# --------------------------------------------------------------------------------------------
# Internals
# --------------------------------------------------------------------------------------------

func _refuse(reason: String) -> bool:
	last_error = reason
	return false


func _on_turn(seat: int, wanted: Step) -> bool:
	if phase != Phase.PLAY:
		return _refuse("no round is being played")
	if seat != current_seat:
		return _refuse("not this seat's turn")
	if step != wanted:
		return _refuse("not possible at this point of the turn")
	return true


func _slot_ok(seat: int, slot: int) -> bool:
	return slot >= 0 and slot < _slots[seat].size()


## Who starts the next round: the seat with the lowest score of the round just written. Among equal
## scores the first one in turn order after the seat that started this round.
func _next_starter() -> int:
	if history.is_empty():
		return first_seat
	var last: PackedInt32Array = history[history.size() - 1]
	var lowest: int = last[0]
	for score: int in last:
		lowest = mini(lowest, score)
	for step_on: int in range(1, seat_count + 1):
		var seat: int = (first_seat + step_on) % seat_count
		if last[seat] == lowest:
			return seat
	return first_seat


## True for a row of exactly the storm hand.
func _is_storm(row: PackedInt32Array) -> bool:
	var ranks: PackedInt32Array = PackedInt32Array()
	for card: int in row:
		ranks.append(CardDeck.rank(card))
	ranks.sort()
	return ranks == STORM_HAND


func _all_face_up() -> bool:
	for other: int in range(seat_count):
		if _revealed[other].count(0) > 0:
			return false
	return true


func _pop(pile: PackedInt32Array) -> int:
	var card: int = pile[pile.size() - 1]
	pile.remove_at(pile.size() - 1)
	return card


## All cards back into one pile, nothing known, nothing called.
func _gather() -> void:
	_deck = CardDeck.full_deck()
	_discard = PackedInt32Array()
	_slots.clear()
	_revealed.clear()
	_peeked.clear()
	for _seat: int in range(seat_count):
		var row: PackedInt32Array = PackedInt32Array()
		row.resize(cards_per_seat())
		row.fill(CardDeck.NO_CARD)
		_slots.append(row)
		var flags: PackedByteArray = PackedByteArray()
		flags.resize(cards_per_seat())
		_revealed.append(flags)
		_peeked.append(flags.duplicate())
	_held = CardDeck.NO_CARD
	_dealt = 0
	_turns_taken = 0
	phase = Phase.BOXED
	step = Step.CHOOSE
	current_seat = -1
	caller = -1
	pending_power = CardDeck.Power.NONE
	round_sums = PackedInt32Array()
	round_scores = PackedInt32Array()
	storm_seat = -1
	deck_ran_out = false


func _end_turn() -> void:
	pending_power = CardDeck.Power.NONE
	step = Step.CHOOSE
	_turns_taken += 1
	var next: int = (current_seat + 1) % seat_count
	if _deck.is_empty() or (caller != -1 and next == caller):
		# Everybody else had one more turn after the call, or the deck ran out in this turn.
		deck_ran_out = _deck.is_empty()
		current_seat = -1
		phase = Phase.REVEAL
		happened.emit({"type": "reveal_start", "deck_out": deck_ran_out})
		# Cards taken from the discard pile already lie face up; with nothing left to turn over, score now.
		if _all_face_up():
			_score_round()
		return
	current_seat = next
	happened.emit({"type": "turn", "seat": current_seat})


func _score_round() -> void:
	round_sums = PackedInt32Array()
	for seat: int in range(seat_count):
		var sum: int = 0
		for card: int in _slots[seat]:
			sum += CardDeck.value(card)
		round_sums.append(sum)
		if _is_storm(_slots[seat]):
			storm_seat = seat
	round_scores = round_sums.duplicate()
	var penalised: int = -1
	if storm_seat != -1:
		# The storm hand: nothing for its seat, the same fixed score for everybody else, whoever called.
		for seat: int in range(seat_count):
			round_scores[seat] = 0 if seat == storm_seat else int(config["storm_others"])
	elif caller != -1:
		# The caller scores nothing with the lowest sum (alone or tied), and its sum plus the penalty otherwise.
		for seat: int in range(seat_count):
			if seat != caller and round_sums[seat] < round_sums[caller]:
				penalised = caller
		if penalised != -1:
			round_scores[caller] += int(config["caller_penalty"])
		else:
			round_scores[caller] = 0
	phase = Phase.SCORE
	happened.emit({"type": "round_result", "sums": round_sums.duplicate(), "scores": round_scores.duplicate(),
			"caller": caller, "penalised": penalised, "storm": storm_seat})
