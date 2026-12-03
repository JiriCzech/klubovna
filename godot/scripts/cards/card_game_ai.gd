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
var _known: Array[PackedInt32Array] = []      # [seat][slot] -> card this NPC believes lies there, or -1
var _held: int = CardDeck.NO_CARD
var _red_king_value: int = 13
var _cards_per_seat: int = 4


func _init(own_seat: int, seats: int, rng_seed: int, overrides: Dictionary = {}, rules_config: Dictionary = {}) -> void:
	seat = own_seat
	seat_count = seats
	profile = DEFAULT_PROFILE.duplicate()
	profile.merge(overrides, true)
	_rng.seed = rng_seed
	_red_king_value = int(rules_config.get("red_king_value", 13))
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
		for slot: int in range(_cards_per_seat):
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


func _play(view: Dictionary) -> Dictionary:
	match int(view["step"]):
		CardGameRules.Step.CHOOSE:
			return _choose(view)
		CardGameRules.Step.HOLD_DECK:
			var best: Dictionary = _best_swap(_value(_held))
			if float(best["gain"]) >= float(profile["min_gain"]):
				return {"cmd": "swap", "slot": best["slot"]}
			return {"cmd": "discard"}
		CardGameRules.Step.HOLD_DISCARD:
			return {"cmd": "swap", "slot": _best_swap(_value(int(view["held"])))["slot"]}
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
			and unknown <= unknown_allowed and _own_estimate() <= float(profile["call_at"]) + float(restless):
		return {"cmd": "call"}
	var top: int = view["discard_top"]
	if top != CardDeck.NO_CARD and _value(top) <= int(profile["take_below"]):
		if float(_best_swap(_value(top))["gain"]) >= float(profile["min_gain"]) + 1.0:
			return {"cmd": "take_discard"}
	if int(view["deck_count"]) == 0 and int(view["discard_count"]) < 2:
		return {"cmd": "take_discard"} if top != CardDeck.NO_CARD else {"cmd": "call"}
	return {"cmd": "draw"}


## Which own card is best replaced by a card worth `new_value`: {slot, gain}.
func _best_swap(new_value: int) -> Dictionary:
	var best_slot: int = 0
	var best_gain: float = -INF
	for slot: int in range(_cards_per_seat):
		var gain: float = _estimate(_known[seat][slot]) - float(new_value)
		if gain > best_gain:
			best_gain = gain
			best_slot = slot
	return {"slot": best_slot, "gain": best_gain}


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
			for slot: int in range(_cards_per_seat):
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
	return CardDeck.value(card, _red_king_value)


## Points a card is expected to cost: its value when known, the deck average otherwise.
func _estimate(card: int) -> float:
	return float(_value(card)) if card != CardDeck.NO_CARD else CardDeck.AVERAGE_VALUE


func _own_estimate() -> float:
	var total: float = 0.0
	for slot: int in range(_cards_per_seat):
		total += _estimate(_known[seat][slot])
	return total


func _own_unknown_slots() -> PackedInt32Array:
	var slots: PackedInt32Array = PackedInt32Array()
	for slot: int in range(_cards_per_seat):
		if _known[seat][slot] == CardDeck.NO_CARD:
			slots.append(slot)
	return slots


## Cards of the other seats this NPC knows (`known` = true) or does not know (false), as (seat, slot).
func _others_cards(known: bool) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for other: int in range(seat_count):
		if other == seat:
			continue
		for slot: int in range(_cards_per_seat):
			if (_known[other][slot] != CardDeck.NO_CARD) == known:
				out.append(Vector2i(other, slot))
	return out
