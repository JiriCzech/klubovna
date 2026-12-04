class_name CardGameAI
extends RefCounted
## An NPC's head at the card table: what it remembers and what it does next.
##
## It plays through the same door as a human: it is told the public events (`observe`) and the
## secrets of its own seat (`learn`), keeps its own memory of the cards, and answers with a command
## for `CardGameRules.request()`. It never reads the hidden cards of the rules.
##
## `profile` makes friends play differently:
##   call_at      call the round when the own cards are worth this or less (estimate)
##   max_unknown  call only with at most this many own cards never seen
##   take_below   take the discard pile's top card when it is worth this or less
##   min_gain     swap a drawn card in only when it saves at least this many points
##   forget       chance per own turn to forget what was seen of one other player's card
##   patience     times round the table before the NPC gets restless; every further time round it
##                accepts one more point (and, every third time, one more unseen card) to call

const DEFAULT_PROFILE: Dictionary = {"call_at": 6, "max_unknown": 0, "take_below": 4, "min_gain": 2.0, "forget": 0.1, "patience": 4}

var seat: int = 0
var seat_count: int = 0
var profile: Dictionary = {}

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## [seat][slot] -> card this NPC believes lies there, or -1. Rows follow the table's rows in length:
## they shrink and grow with the `set_matched` / `set_failed` events.
var _known: Array[PackedInt32Array] = []
var _held: int = CardDeck.NO_CARD
var _cards_per_seat: int = 4


func _init(own_seat: int, seats: int, rng_seed: int, overrides: Dictionary = {}, rules_config: Dictionary = {}) -> void:
	seat = own_seat
	seat_count = seats
	profile = DEFAULT_PROFILE.duplicate()
	profile.merge(overrides, true)
	_rng.seed = rng_seed
	_cards_per_seat = int(rules_config.get("cards_per_seat", 4))
	_forget_everything()


# --------------------------------------------------------------------------------------------
# Memory
# --------------------------------------------------------------------------------------------

## A public event from the table.
func observe(event: Dictionary) -> void:
	match String(event["type"]):
		"shuffle", "collected":
			_forget_everything()
		"swap":
			var who: int = event["seat"]
			var slot: int = event["slot"]
			if bool(event["from_discard"]):
				_known[who][slot] = int(event["card"])      # everybody saw which card went there
			elif who != seat:
				_known[who][slot] = CardDeck.NO_CARD
		"power_swap":
			var a_seat: int = event["seat"]
			var a_slot: int = event["slot"]
			var b_seat: int = event["target"]
			var b_slot: int = event["target_slot"]
			var moved: int = _known[a_seat][a_slot]
			_known[a_seat][a_slot] = _known[b_seat][b_slot]
			_known[b_seat][b_slot] = moved
		"set_shown":
			# Everybody saw the named cards.
			var shown_seat: int = event["seat"]
			var shown_slots: Array = event["slots"]
			var shown_cards: Array = event["cards"]
			for index: int in range(shown_slots.size()):
				_known[shown_seat][int(shown_slots[index])] = int(shown_cards[index])
		"set_matched":
			var row_seat: int = event["seat"]
			var named: Array = event["slots"]
			_known[row_seat][int(named[0])] = int(event["card"]) if bool(event["from_discard"]) else CardDeck.NO_CARD
			var removed: Array = named.slice(1)
			removed.sort()
			removed.reverse()
			for slot: int in removed:
				_known[row_seat].remove_at(slot)
			if row_seat == seat:
				_held = CardDeck.NO_CARD
		"set_failed":
			# The named cards were shown (`set_shown`) and stay face up; the new card joins the row,
			# and after it a penalty card nobody has seen.
			var grown: int = event["seat"]
			_known[grown].append(int(event["card"]) if bool(event["from_discard"]) else CardDeck.NO_CARD)
			if bool(event.get("penalty", false)):
				_known[grown].append(CardDeck.NO_CARD)
		"turn":
			if int(event["seat"]) == seat:
				_forget_a_little()


## Something only this seat was shown.
func learn(event: Dictionary) -> void:
	match String(event["type"]):
		"peek":
			_known[int(event["owner"])][int(event["slot"])] = int(event["card"])
		"placed":
			_known[seat][int(event["slot"])] = int(event["card"])
			_held = CardDeck.NO_CARD
		"draw":
			_held = int(event["card"])


## What this NPC believes about a card on the table (-1 = no idea). For tests.
func believed(of_seat: int, slot: int) -> int:
	return _known[of_seat][slot]


## How many cards this NPC thinks lie in a seat's row. For tests.
func known_row_size(of_seat: int) -> int:
	return _known[of_seat].size()


func _forget_everything() -> void:
	_known.clear()
	for _seat: int in range(seat_count):
		var row: PackedInt32Array = PackedInt32Array()
		row.resize(_cards_per_seat)
		row.fill(CardDeck.NO_CARD)
		_known.append(row)
	_held = CardDeck.NO_CARD


func _forget_a_little() -> void:
	if _rng.randf() >= float(profile["forget"]):
		return
	var remembered: Array[Vector2i] = []
	for other: int in range(seat_count):
		if other == seat:
			continue
		for slot: int in range(_known[other].size()):
			if _known[other][slot] != CardDeck.NO_CARD:
				remembered.append(Vector2i(other, slot))
	if not remembered.is_empty():
		var lost: Vector2i = remembered[_rng.randi_range(0, remembered.size() - 1)]
		_known[lost.x][lost.y] = CardDeck.NO_CARD


# --------------------------------------------------------------------------------------------
# Decisions
# --------------------------------------------------------------------------------------------

## The next command for this seat, or {} when it has nothing to do right now.
## `view` is `CardGameRules.view_for(seat)`.
func next_command(view: Dictionary) -> Dictionary:
	_see_table(view)
	match int(view["phase"]):
		CardGameRules.Phase.PEEK:
			if int(view["peeks_left"]) > 0:
				var unseen: PackedInt32Array = _own_unknown_slots()
				if not unseen.is_empty():
					return {"cmd": "peek", "slot": unseen[_rng.randi_range(0, unseen.size() - 1)]}
		CardGameRules.Phase.PLAY:
			if int(view["current_seat"]) == seat:
				return _play(view)
		CardGameRules.Phase.REVEAL:
			var table: Array = view["table"]
			var own: Array = table[seat]
			for slot: int in range(own.size()):
				if int(own[slot]) == CardDeck.NO_CARD:
					return {"cmd": "reveal", "slot": slot}
	return {}


## Face-up cards lie in front of everybody: they are known, whatever was forgotten.
func _see_table(view: Dictionary) -> void:
	var table: Array = view["table"]
	for other: int in range(mini(table.size(), _known.size())):
		var row: Array = table[other]
		if row.size() != _known[other].size():
			# Should not happen (rows follow the events); start the row afresh rather than act on a wrong picture.
			_known[other].resize(row.size())
			_known[other].fill(CardDeck.NO_CARD)
		for slot: int in range(row.size()):
			if int(row[slot]) != CardDeck.NO_CARD:
				_known[other][slot] = int(row[slot])


func _play(view: Dictionary) -> Dictionary:
	match int(view["step"]):
		CardGameRules.Step.CHOOSE:
			return _choose(view)
		CardGameRules.Step.HOLD_DECK:
			var best: Dictionary = _best_swap(_value(_held))
			var many: Dictionary = _best_set(_value(_held))
			# The round ends with the deck: on the last lap every point saved counts.
			var need: float = 0.5 if int(view["deck_count"]) < seat_count else float(profile["min_gain"])
			if not many.is_empty() and float(many["gain"]) > float(best["gain"]) and float(many["gain"]) >= need:
				return {"cmd": "swap_many", "slots": many["slots"]}
			if float(best["gain"]) >= need:
				return {"cmd": "swap", "slot": best["slot"]}
			return {"cmd": "discard"}
		CardGameRules.Step.HOLD_DISCARD:
			var held_value: int = _value(int(view["held"]))
			var single: Dictionary = _best_swap(held_value)
			var set_swap: Dictionary = _best_set(held_value)
			if not set_swap.is_empty() and float(set_swap["gain"]) > float(single["gain"]):
				return {"cmd": "swap_many", "slots": set_swap["slots"]}
			return {"cmd": "swap", "slot": single["slot"]}
		CardGameRules.Step.POWER:
			return _use_power(int(view["pending_power"]))
	return {}


func _choose(view: Dictionary) -> Dictionary:
	var unknown: int = _own_unknown_slots().size()
	@warning_ignore("integer_division")
	var restless: int = maxi(int(view["turns_taken"]) / seat_count - int(profile["patience"]), 0)
	@warning_ignore("integer_division")
	var unknown_allowed: int = int(profile["max_unknown"]) + restless / 3
	if int(view["caller"]) == -1 and int(view["turns_taken"]) >= seat_count \
			and unknown <= unknown_allowed and _own_estimate() <= float(profile["call_at"]) + float(restless) \
			and not _someone_surely_lower():
		return {"cmd": "call"}
	var top: int = view["discard_top"]
	if top != CardDeck.NO_CARD and _value(top) <= int(profile["take_below"]):
		var gain: float = float(_best_swap(_value(top))["gain"])
		var set_swap: Dictionary = _best_set(_value(top))
		if not set_swap.is_empty():
			gain = maxf(gain, float(set_swap["gain"]))
		if gain >= float(profile["min_gain"]) + 1.0:
			return {"cmd": "take_discard"}
	if int(view["deck_count"]) == 0 and int(view["discard_count"]) < 2:
		return {"cmd": "take_discard"} if top != CardDeck.NO_CARD else {"cmd": "call"}
	return {"cmd": "draw"}


## True when this NPC knows every card of another row and that row is worth less than its own:
## calling would then cost ten points instead of scoring 0.
func _someone_surely_lower() -> bool:
	var own: float = _own_estimate()
	for other: int in range(seat_count):
		if other == seat:
			continue
		var sum: int = 0
		var sure: bool = true
		for card: int in _known[other]:
			if card == CardDeck.NO_CARD:
				sure = false
				break
			sum += _value(card)
		if sure and float(sum) < own:
			return true
	return false


## Which own card is best replaced by a card worth `new_value`: {slot, gain}.
func _best_swap(new_value: int) -> Dictionary:
	var best_slot: int = 0
	var best_gain: float = -INF
	for slot: int in range(_known[seat].size()):
		var gain: float = _estimate(_known[seat][slot]) - float(new_value)
		if gain > best_gain:
			best_gain = gain
			best_slot = slot
	return {"slot": best_slot, "gain": best_gain}


## The best trade of a card worth `new_value` for two or more own cards of one rank: {slots, gain},
## or {} when there is none that lowers the total. Only cards this NPC knows count: it never guesses.
func _best_set(new_value: int) -> Dictionary:
	var by_rank: Dictionary[int, Array] = {}
	for slot: int in range(_known[seat].size()):
		var card: int = _known[seat][slot]
		if card == CardDeck.NO_CARD:
			continue
		if not by_rank.has(CardDeck.rank(card)):
			by_rank[CardDeck.rank(card)] = []
		by_rank[CardDeck.rank(card)].append(slot)
	var best: Dictionary = {}
	for group: Array in by_rank.values():
		if group.size() < 2:
			continue
		var sum: int = 0
		for count: int in range(group.size()):
			sum += _value(_known[seat][int(group[count])])
			if count < 1:
				continue
			var gain: float = float(sum - new_value)
			if gain > 0.0 and (best.is_empty() or gain > float(best["gain"])):
				best = {"slots": group.slice(0, count + 1), "gain": gain}
	return best


func _use_power(kind: int) -> Dictionary:
	match kind:
		CardDeck.Power.PEEK_OWN:
			var unseen: PackedInt32Array = _own_unknown_slots()
			if not unseen.is_empty():
				return {"cmd": "power_peek", "target": seat, "slot": unseen[0]}
		CardDeck.Power.PEEK_OTHER:
			var hidden: Array[Vector2i] = _others_cards(false)
			if not hidden.is_empty():
				var pick: Vector2i = hidden[_rng.randi_range(0, hidden.size() - 1)]
				return {"cmd": "power_peek", "target": pick.x, "slot": pick.y}
		CardDeck.Power.SWAP:
			# Give away the worst card that is known to be bad.
			var worst_slot: int = -1
			var worst_value: int = 7
			for slot: int in range(_known[seat].size()):
				var card: int = _known[seat][slot]
				if card != CardDeck.NO_CARD and _value(card) > worst_value:
					worst_value = _value(card)
					worst_slot = slot
			if worst_slot != -1:
				var target: Vector2i = Vector2i(-1, -1)
				var target_value: float = 5.0
				for seen: Vector2i in _others_cards(true):
					var seen_value: float = float(_value(_known[seen.x][seen.y]))
					if seen_value < target_value:
						target_value = seen_value
						target = seen
				if target.x == -1 and worst_value >= 10:
					var hidden_cards: Array[Vector2i] = _others_cards(false)
					if not hidden_cards.is_empty():
						target = hidden_cards[_rng.randi_range(0, hidden_cards.size() - 1)]
				if target.x != -1:
					return {"cmd": "power_swap", "slot": worst_slot, "target": target.x, "target_slot": target.y}
	return {"cmd": "skip_power"}


func _value(card: int) -> int:
	return CardDeck.value(card)


## Points a card is expected to cost: its value when known, the deck average otherwise.
func _estimate(card: int) -> float:
	return float(_value(card)) if card != CardDeck.NO_CARD else CardDeck.AVERAGE_VALUE


func _own_estimate() -> float:
	var total: float = 0.0
	for slot: int in range(_known[seat].size()):
		total += _estimate(_known[seat][slot])
	return total


func _own_unknown_slots() -> PackedInt32Array:
	var slots: PackedInt32Array = PackedInt32Array()
	for slot: int in range(_known[seat].size()):
		if _known[seat][slot] == CardDeck.NO_CARD:
			slots.append(slot)
	return slots


## Cards of the other seats this NPC knows (`known` = true) or does not know (false), as (seat, slot).
func _others_cards(known: bool) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for other: int in range(seat_count):
		if other == seat:
			continue
		for slot: int in range(_known[other].size()):
			if (_known[other][slot] != CardDeck.NO_CARD) == known:
				out.append(Vector2i(other, slot))
	return out
