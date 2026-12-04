extends SceneTree
## Invariant test of the card game rules: many games of 2 to 4 seats, played by random legal commands
## and by NPC brains, with checks after every event. No scene, no rendering:
##
##   godot --headless --path godot --script res://tests/card_rules_invariants_test.gd
##
## Prints CARD_INVARIANTS_STATS and CARD_INVARIANTS_OK <checks> checks, or CARD_INVARIANTS_FAIL with
## the first failures, each with the seed of its game; exit code 0 or 1. A failing invariant is
## reported here, not worked around: the seed replays the game (`... -- --seed=<n>`), because every
## random choice comes from generators seeded with it.
##
## Checked after every public event: all 52 cards exist exactly once (deck, discard pile, rows, the
## card in hand); no seat's view shows a face-down card or somebody else's drawn card; the event names
## no card that is not public. After every secret: what a seat is told is true. After every request:
## a legal command is accepted, an NPC's memory is never wrong. At the end of a round: the scores
## follow the rule sheet (caller, Bouřka), everybody else had exactly one more turn after a call, the
## totals equal the written rounds minus the drops from 100 to 50; at the end of a game: the winners.
## Every round ends within ROUND_STEP_LIMIT requests and every game within GAME_ROUND_LIMIT rounds.
## Now and then a random, possibly illegal command is sent: when the rules refuse it, nothing changed.

const GAMES: int = 300
const FIRST_SEED: int = 9000
const ROUND_STEP_LIMIT: int = 4000
const GAME_ROUND_LIMIT: int = 60
const PROBE_CHANCE: float = 0.04
const SECOND_GAME_CHANCE: float = 0.15
const MAX_FAILURES: int = 40

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()
var _failed_seeds: Dictionary[int, bool] = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _rules: CardGameRules = null
var _brains: Array[CardGameAI] = []
var _seed: int = 0
var _style: Dictionary = {}
var _stats: Dictionary[String, int] = {}
var _longest_row: int = 0

# Per round, for the turn and round-end checks.
var _round_first_seat: int = 0
var _last_turn: int = -1
var _turns_after_call: int = 0


func _init() -> void:
	var profiles: Array[Dictionary] = [{}]
	profiles.append_array(CardTable.NPC_PROFILES)
	var games: int = 0
	var tables: int = 0
	var only: int = -1
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			only = int(arg.trim_prefix("--seed="))
	if only != -1:
		# Replays the games of one seed (... --script res://tests/card_rules_invariants_test.gd -- --seed=9005).
		_seed = only
		tables = 1
		games = _play_table(profiles)
	while only == -1 and games < GAMES:
		_seed = FIRST_SEED + tables
		tables += 1
		games += _play_table(profiles)
	_stats["games"] = games
	_stats["tables"] = tables
	_stats["longest_row"] = _longest_row
	print("CARD_INVARIANTS_STATS %s" % JSON.stringify(_stats))
	if _failures.is_empty():
		print("CARD_INVARIANTS_OK %d checks" % _checks)
	else:
		print("CARD_INVARIANTS_FAIL %d failures in %d games (seeds %s), %d checks:\n  %s" % [
				_failures.size(), _failed_seeds.size(), str(_failed_seeds.keys()), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		return
	_failed_seeds[_seed] = true
	if _failures.size() < MAX_FAILURES:
		_failures.append("seed %d, round %d: %s" % [_seed, _rules.round_number if _rules != null else 0, what])


func _count(key: String, amount: int = 1) -> void:
	_stats[key] = int(_stats.get(key, 0)) + amount


# --------------------------------------------------------------------------------------------
# One table: one game, sometimes a second one after collecting
# --------------------------------------------------------------------------------------------

## Plays the games of one rules object. Returns how many games reached their end.
func _play_table(profiles: Array[Dictionary]) -> int:
	_rng.seed = _seed
	var seats: int = 2 + _seed % 3
	_rules = CardGameRules.new(seats, _seed)
	# Who plays: random players only, NPC brains only, or a mix.
	var mix: int = _seed % 4
	_brains = []
	for seat: int in range(seats):
		var npc: bool = mix == 1 or (mix >= 2 and _rng.randf() < 0.5)
		_brains.append(CardGameAI.new(seat, seats, _seed * 7 + seat, profiles[(seat + _seed) % profiles.size()], _rules.config) if npc else null)
	# How the random players play in this table.
	_style = {"call": _rng.randf_range(0.01, 0.25), "set": _rng.randf_range(0.05, 0.5), "equal": _rng.randf_range(0.2, 0.8),
			"skip": _rng.randf_range(0.0, 0.4), "take": _rng.randf_range(0.1, 0.6)}
	var brains: Array[CardGameAI] = _brains
	_rules.happened.connect(func(event: Dictionary) -> void:
		for brain: CardGameAI in brains:
			if brain != null:
				brain.observe(event))
	_rules.secret.connect(func(to: int, event: Dictionary) -> void:
		if brains[to] != null:
			brains[to].learn(event))
	_rules.happened.connect(_on_event)
	_rules.secret.connect(_on_secret)
	_round_first_seat = _rules.first_seat
	_last_turn = -1
	_turns_after_call = 0

	var games: int = 0
	var rounds_in_game: int = 0
	var steps_in_round: int = 0
	while true:
		if _rules.phase == CardGameRules.Phase.GAME_OVER:
			games += 1
			if games >= 2 or _rng.randf() >= SECOND_GAME_CHANCE:
				break
			_count("second_games")
			rounds_in_game = 0
		if _rules.phase == CardGameRules.Phase.BOXED and steps_in_round > 0:
			rounds_in_game += 1
			steps_in_round = 0
			if rounds_in_game > GAME_ROUND_LIMIT:
				_check(false, "the game did not end within %d rounds" % GAME_ROUND_LIMIT)
				break
		steps_in_round += 1
		if steps_in_round > ROUND_STEP_LIMIT:
			_check(false, "the round did not end within %d requests" % ROUND_STEP_LIMIT)
			break
		if _rng.randf() < PROBE_CHANCE and _probe():
			continue
		if not _step():
			break
		_check_brains()
	_rules = null
	return games


## One command from whoever may act now. False when nobody could act (a failure).
func _step() -> bool:
	var phase: CardGameRules.Phase = _rules.phase
	var seat: int = _actor()
	if seat < 0:
		_check(false, "nobody can act in phase %d" % phase)
		return false
	var hands_on: bool = phase in [CardGameRules.Phase.BOXED, CardGameRules.Phase.DEAL, CardGameRules.Phase.SCORE,
			CardGameRules.Phase.ROUND_DONE, CardGameRules.Phase.GAME_OVER]
	var brain: CardGameAI = _brains[seat]
	var command: Dictionary
	if brain != null and not hands_on:
		command = brain.next_command(_rules.view_for(seat))
		_check(not command.is_empty(), "NPC seat %d had nothing to do in phase %d" % [seat, phase])
	else:
		command = _random_command(seat)
		_check(not command.is_empty(), "random seat %d had nothing to do in phase %d" % [seat, phase])
	if command.is_empty():
		return false
	_count("requests")
	var accepted: bool = _rules.request(seat, command)
	_check(accepted, "%s seat %d: legal command refused: %s (%s)" % [
			"NPC" if brain != null and not hands_on else "random", seat, JSON.stringify(command), _rules.last_error])
	return accepted


## A seat that may act now: the seat on turn, a seat with looks or face-down cards left, or anybody.
func _actor() -> int:
	var seats: int = _rules.seat_count
	var can: PackedInt32Array = PackedInt32Array()
	match _rules.phase:
		CardGameRules.Phase.PEEK:
			for seat: int in range(seats):
				if _rules.peeks_left(seat) > 0:
					can.append(seat)
		CardGameRules.Phase.PLAY:
			can.append(_rules.current_seat)
		CardGameRules.Phase.REVEAL:
			for seat: int in range(seats):
				for slot: int in range(_rules.row_size(seat)):
					if not _rules.is_revealed(seat, slot):
						can.append(seat)
						break
		_:
			can.append(_rng.randi_range(0, seats - 1))
	if can.is_empty():
		return -1
	return can[_rng.randi_range(0, can.size() - 1)]


# --------------------------------------------------------------------------------------------
# Random legal commands
# --------------------------------------------------------------------------------------------

func _random_command(seat: int) -> Dictionary:
	match _rules.phase:
		CardGameRules.Phase.BOXED:
			return {"cmd": "shuffle"}
		CardGameRules.Phase.DEAL:
			return {"cmd": "deal"}
		CardGameRules.Phase.PEEK:
			var unseen: Array[int] = []
			for slot: int in range(_rules.row_size(seat)):
				if not _rules.has_peeked(seat, slot):
					unseen.append(slot)
			if _rules.peeks_left(seat) > 0 and not unseen.is_empty():
				return {"cmd": "peek", "slot": _pick(unseen)}
		CardGameRules.Phase.PLAY:
			if seat == _rules.current_seat:
				return _random_turn(seat)
		CardGameRules.Phase.REVEAL:
			var down: Array[int] = _face_down(seat)
			if not down.is_empty():
				return {"cmd": "reveal", "slot": _pick(down)}
		CardGameRules.Phase.SCORE:
			return {"cmd": "write_score"}
		CardGameRules.Phase.ROUND_DONE, CardGameRules.Phase.GAME_OVER:
			return {"cmd": "collect"}
	return {}


func _random_turn(seat: int) -> Dictionary:
	var row: int = _rules.row_size(seat)
	match _rules.step:
		CardGameRules.Step.CHOOSE:
			if _rules.caller == -1 and _rng.randf() < float(_style["call"]):
				return {"cmd": "call"}
			if _rules.discard_count() > 0 and (_rules.deck_count() == 0 or _rng.randf() < float(_style["take"])):
				return {"cmd": "take_discard"}
			if _rules.deck_count() > 0:
				return {"cmd": "draw"}
			if _rules.caller == -1:
				return {"cmd": "call"}
		CardGameRules.Step.HOLD_DECK, CardGameRules.Step.HOLD_DISCARD:
			if row >= 2 and _rng.randf() < float(_style["set"]):
				return {"cmd": "swap_many", "slots": _random_set(seat)}
			if _rules.step == CardGameRules.Step.HOLD_DECK and _rng.randf() < 0.45:
				return {"cmd": "discard"}
			return {"cmd": "swap", "slot": _rng.randi_range(0, row - 1)}
		CardGameRules.Step.POWER:
			if _rng.randf() < float(_style["skip"]):
				return {"cmd": "skip_power"}
			match _rules.pending_power:
				CardDeck.Power.PEEK_OWN:
					var own: Array[int] = _face_down(seat)
					if not own.is_empty():
						return {"cmd": "power_peek", "target": seat, "slot": _pick(own)}
				CardDeck.Power.PEEK_OTHER:
					var others: Array[Vector2i] = []
					for other: int in range(_rules.seat_count):
						if other != seat:
							for slot: int in _face_down(other):
								others.append(Vector2i(other, slot))
					if not others.is_empty():
						var pick: Vector2i = _pick(others)
						return {"cmd": "power_peek", "target": pick.x, "slot": pick.y}
				CardDeck.Power.SWAP:
					var target: int = (seat + _rng.randi_range(1, _rules.seat_count - 1)) % _rules.seat_count
					return {"cmd": "power_swap", "slot": _rng.randi_range(0, row - 1), "target": target,
							"target_slot": _rng.randi_range(0, _rules.row_size(target) - 1)}
			return {"cmd": "skip_power"}
	return {}


## Two or more own slots: equal cards when the row has them and the style says so (the rules' own
## cards are read for that: a legal command does not depend on what the player knows), else any.
func _random_set(seat: int) -> Array:
	var row: int = _rules.row_size(seat)
	if _rng.randf() < float(_style["equal"]):
		var by_rank: Dictionary[int, Array] = {}
		for slot: int in range(row):
			var rank: int = CardDeck.rank(_rules._slots[seat][slot])
			if not by_rank.has(rank):
				by_rank[rank] = []
			by_rank[rank].append(slot)
		var groups: Array = by_rank.values().filter(func(slots: Array) -> bool: return slots.size() >= 2)
		if not groups.is_empty():
			var group: Array = _shuffled(_pick(groups))
			return group.slice(0, _rng.randi_range(2, group.size()))
	var all: Array = _shuffled(range(row))
	return all.slice(0, _rng.randi_range(2, mini(row, 4)))


## One element, chosen by the table's own generator (not the global one), so a seed replays its game.
func _pick(items: Array) -> Variant:
	return items[_rng.randi_range(0, items.size() - 1)]


func _shuffled(items: Array) -> Array:
	var out: Array = items.duplicate()
	for index: int in range(out.size() - 1, 0, -1):
		var other: int = _rng.randi_range(0, index)
		var item: Variant = out[index]
		out[index] = out[other]
		out[other] = item
	return out


func _face_down(seat: int) -> Array[int]:
	var out: Array[int] = []
	for slot: int in range(_rules.row_size(seat)):
		if not _rules.is_revealed(seat, slot):
			out.append(slot)
	return out


# --------------------------------------------------------------------------------------------
# Probes: random commands that may be illegal
# --------------------------------------------------------------------------------------------

const PROBE_COMMANDS: PackedStringArray = ["shuffle", "deal", "peek", "draw", "take_discard", "swap", "swap_many", "discard",
		"power_peek", "power_swap", "skip_power", "call", "reveal", "write_score", "collect", "dance"]


## True when the rules accepted the probe (it was legal and changed the game).
func _probe() -> bool:
	var command: Dictionary = {"cmd": PROBE_COMMANDS[_rng.randi_range(0, PROBE_COMMANDS.size() - 1)],
			"slot": _rng.randi_range(-1, 8), "target": _rng.randi_range(-1, 4), "target_slot": _rng.randi_range(-1, 8)}
	var slots: Array = []
	for index: int in range(_rng.randi_range(0, 4)):
		slots.append(_rng.randi_range(-1, 7))
	command["slots"] = slots
	var seat: int = _rng.randi_range(-1, _rules.seat_count)
	var before: String = _snapshot()
	if _rules.request(seat, command):
		_count("probes_accepted")
		_check_brains()
		return true
	_count("probes_refused")
	_check(_snapshot() == before, "a refused command changed the game: seat %d %s (%s)" % [seat, JSON.stringify(command), _rules.last_error])
	return false


func _snapshot() -> String:
	var rules: CardGameRules = _rules
	return var_to_str([rules.phase, rules.step, rules.current_seat, rules.caller, rules.first_seat, rules.round_number,
			rules.pending_power, rules._deck, rules._discard, rules._slots, rules._revealed, rules._peeked, rules._held,
			rules.totals, rules.history, rules._dropped, rules._dealt, rules._turns_taken, rules.round_scores])


# --------------------------------------------------------------------------------------------
# Invariants
# --------------------------------------------------------------------------------------------

func _on_event(event: Dictionary) -> void:
	_count("events")
	_check_cards_once()
	_check_views()
	_check_public(event)
	var kind: String = String(event["type"])
	match kind:
		"shuffle":
			_round_first_seat = _rules.first_seat
			_last_turn = -1
			_turns_after_call = 0
		"peek_start":
			_check(_rules.discard_count() == 1 and _rules.deck_count() == 52 - 1 - _rules.seat_count * _rules.cards_per_seat(),
					"after the deal one card lies on the discard pile and the rest in the deck")
		"turn":
			var seat: int = int(event["seat"])
			if _last_turn == -1:
				var looked: bool = true
				for other: int in range(_rules.seat_count):
					looked = looked and _rules.peeks_left(other) == 0
				_check(looked and seat == _round_first_seat, "the first turn of a round goes to its first seat after all looks")
			else:
				_check(seat == (_last_turn + 1) % _rules.seat_count, "turns go round in seat order (%d after %d)" % [seat, _last_turn])
			_last_turn = seat
			if _rules.caller != -1:
				_turns_after_call += 1
			for other: int in range(_rules.seat_count):
				_check(_rules.row_size(other) >= 1, "no row is empty")
		"call":
			_count("calls")
			_turns_after_call = 0
		"swap":
			_check(_rules.is_revealed(int(event["seat"]), int(event["slot"])) == bool(event["from_discard"]),
					"a swapped-in card lies face up exactly when it came from the discard pile")
			if bool(event["from_discard"]):
				_count("takes")
		"set_matched":
			_count("sets_matched")
			_check(_rules.is_revealed(int(event["seat"]), int(event["slot"])) == bool(event["from_discard"]),
					"after an equal set the new card lies face up exactly when it came from the discard pile")
		"set_failed":
			_count("sets_failed")
			var seat: int = int(event["seat"])
			var named: Array = event["slots"]
			var all_up: bool = true
			for slot: Variant in named:
				all_up = all_up and _rules.is_revealed(seat, int(slot))
			_check(all_up, "the cards of a failed set lie face up")
			_check(_rules.is_revealed(seat, int(event["slot"])) == bool(event["from_discard"]),
					"after a failed set the new card lies face up exactly when it came from the discard pile")
			if bool(event["penalty"]):
				_count("penalties")
				_check(named.size() >= int(_rules.config["penalty_from"]) and not _rules.is_revealed(seat, _rules.row_size(seat) - 1),
						"a penalty card comes only after a failed set of three or more, face down")
			elif named.size() >= int(_rules.config["penalty_from"]):
				_count("penalties_with_empty_deck")
				_check(_rules.deck_count() == 0, "a failed set of three or more brings a penalty card unless the deck is empty")
			_longest_row = maxi(_longest_row, _rules.row_size(seat))
		"power_peek", "power_swap":
			_count(kind)
		"reveal_start":
			if bool(event["deck_out"]):
				_count("deck_outs")
				_check(_rules.deck_count() == 0, "a round ended by the deck has an empty deck")
			else:
				_check(_rules.caller != -1 and _turns_after_call == _rules.seat_count - 1,
						"after a call everybody else had exactly one more turn (%d of %d)" % [_turns_after_call, _rules.seat_count - 1])
		"round_result":
			_check_round_result(event)
		"score_written":
			_count("drops", (event["dropped"] as PackedInt32Array).size())
			_check_totals()
		"game_over":
			_check_winners()
		"collected":
			_check_collected(bool(event["new_game"]))


## All 52 cards exist exactly once, wherever they are.
func _check_cards_once() -> void:
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(CardDeck.ID_COUNT)
	var count: int = 0
	var twice: bool = false
	var piles: Array = [_rules._deck, _rules._discard]
	piles.append_array(_rules._slots)
	for pile: PackedInt32Array in piles:
		for card: int in pile:
			if card == CardDeck.NO_CARD:
				continue
			twice = twice or seen[card] == 1
			seen[card] = 1
			count += 1
	if _rules._held != CardDeck.NO_CARD:
		twice = twice or seen[_rules._held] == 1
		seen[_rules._held] = 1
		count += 1
	var left_out: bool = false
	for card: int in CardDeck.LEFT_OUT:
		left_out = left_out or seen[card] == 1
	_check(count == CardDeck.CARD_COUNT and not twice and not left_out, "all 52 cards exist exactly once (%d, twice %s)" % [count, twice])


## Every view shows a card only where it lies face up, and the card in hand only to its holder
## (or to everybody when it was taken from the discard pile).
func _check_views() -> void:
	for seat: int in range(_rules.seat_count):
		var view: Dictionary = _rules.view_for(seat)
		var table: Array = view["table"]
		var right: bool = table.size() == _rules.seat_count
		for other: int in range(mini(table.size(), _rules.seat_count)):
			var row: Array = table[other]
			right = right and row.size() == _rules.row_size(other)
			for slot: int in range(mini(row.size(), _rules.row_size(other))):
				var expected: int = _rules._slots[other][slot] if _rules.is_revealed(other, slot) else CardDeck.NO_CARD
				right = right and int(row[slot]) == expected
		var held: int = int(view["held"])
		if held != CardDeck.NO_CARD:
			right = right and held == _rules._held and (seat == _rules.current_seat or _rules.step == CardGameRules.Step.HOLD_DISCARD)
		elif _rules._held != CardDeck.NO_CARD and seat == _rules.current_seat:
			right = false
		_check(right, "seat %d sees only face-up cards and only a card in hand it may see" % seat)


## A public event names no card that is not public: on the discard pile, face up in a row, or the card
## just taken from the discard pile. The cards of a set are shown on purpose (`set_shown`).
func _check_public(event: Dictionary) -> void:
	if String(event["type"]) == "set_shown":
		return
	for key: String in ["card", "discarded"]:
		if not event.has(key):
			continue
		var cards: Array = event[key] if event[key] is Array else [event[key]]
		for value: Variant in cards:
			var card: int = int(value)
			if card != CardDeck.NO_CARD:
				_check(_is_public(card), "event %s names card %d, which is not public" % [event["type"], card])


func _is_public(card: int) -> bool:
	if _rules._discard.has(card):
		return true
	if card == _rules._held and _rules.step == CardGameRules.Step.HOLD_DISCARD:
		return true
	for seat: int in range(_rules.seat_count):
		var slot: int = _rules._slots[seat].find(card)
		if slot != -1 and _rules.is_revealed(seat, slot):
			return true
	return false


## What a seat is told in secret is true.
func _on_secret(seat: int, event: Dictionary) -> void:
	match String(event["type"]):
		"peek":
			var owner: int = int(event["owner"])
			var slot: int = int(event["slot"])
			_check(int(event["seat"]) == seat and _rules._slots[owner][slot] == int(event["card"]), "a look tells the true card")
			if _rules.phase == CardGameRules.Phase.PEEK:
				_check(owner == seat, "in the looking phase a seat looks only at its own cards")
		"draw":
			_check(int(event["card"]) == _rules._held and seat == _rules.current_seat, "the drawn card is told to its drawer only")
		"placed":
			_check(_rules._slots[seat][int(event["slot"])] == int(event["card"]), "a seat is told truly where its new card lies")


## No NPC remembers a card wrongly or a row at the wrong length.
func _check_brains() -> void:
	for brain: CardGameAI in _brains:
		if brain == null:
			continue
		var right: bool = true
		for seat: int in range(_rules.seat_count):
			if brain.known_row_size(seat) != _rules.row_size(seat):
				right = false
				continue
			for slot: int in range(_rules.row_size(seat)):
				var belief: int = brain.believed(seat, slot)
				right = right and (belief == CardDeck.NO_CARD or belief == _rules._slots[seat][slot])
		_check(right, "NPC seat %d remembers every row's length and no card wrongly" % brain.seat)


## The scores of a round follow the sheet, computed here on their own from the cards.
func _check_round_result(event: Dictionary) -> void:
	_count("rounds")
	var seats: int = _rules.seat_count
	var sums: PackedInt32Array = PackedInt32Array()
	var storm: int = -1
	var all_up: bool = true
	for seat: int in range(seats):
		var sum: int = 0
		var ranks: PackedInt32Array = PackedInt32Array()
		for slot: int in range(_rules.row_size(seat)):
			var card: int = _rules._slots[seat][slot]
			sum += CardDeck.value(card)
			ranks.append(CardDeck.rank(card))
			all_up = all_up and _rules.is_revealed(seat, slot)
		ranks.sort()
		if ranks == PackedInt32Array([12, 12, 13, 13]):
			storm = seat
		sums.append(sum)
	var scores: PackedInt32Array = sums.duplicate()
	var caller: int = _rules.caller
	if storm != -1:
		_count("storms")
		for seat: int in range(seats):
			scores[seat] = 0 if seat == storm else int(_rules.config["storm_others"])
	elif caller != -1:
		var lower: bool = false
		for seat: int in range(seats):
			lower = lower or (seat != caller and sums[seat] < sums[caller])
		if lower:
			_count("callers_penalised")
		scores[caller] = sums[caller] + int(_rules.config["caller_penalty"]) if lower else 0
	_check(all_up, "every card lies face up when the round is scored")
	_check(_rules.round_sums == sums and _rules.round_scores == scores and int(event["storm"]) == storm,
			"round scores follow the sheet (sums %s, scores %s, expected %s)" % [str(_rules.round_sums), str(_rules.round_scores), str(scores)])


## Totals are the written rounds, minus 50 for a seat whose total once hit exactly 100.
func _check_totals() -> void:
	var right: bool = true
	for seat: int in range(_rules.seat_count):
		var sum: int = 0
		for written: PackedInt32Array in _rules.history:
			sum += written[seat]
		var dropped: int = _rules._dropped[seat]
		right = right and _rules.totals[seat] == sum - dropped * (int(_rules.config["drop_at"]) - int(_rules.config["drop_to"]))
		right = right and (_rules.totals[seat] != int(_rules.config["drop_at"]) or dropped == 1)
	_check(right, "totals equal the written rounds minus the drops (%s)" % str(_rules.totals))


## The lowest total wins; among equal totals the lowest score of the last round; all of those win.
func _check_winners() -> void:
	var lowest: int = _rules.totals[0]
	for total: int in _rules.totals:
		lowest = mini(lowest, total)
	var best_last: int = 1 << 30
	for seat: int in range(_rules.seat_count):
		if _rules.totals[seat] == lowest:
			best_last = mini(best_last, _rules.round_scores[seat])
	var expected: PackedInt32Array = PackedInt32Array()
	for seat: int in range(_rules.seat_count):
		if _rules.totals[seat] == lowest and _rules.round_scores[seat] == best_last:
			expected.append(seat)
	if expected.size() > 1:
		_count("shared_wins")
	_check(_highest() > int(_rules.config["end_score"]), "the game ends only when a total passes the end score (%s)" % str(_rules.totals))
	_check(_rules.winners == expected, "the winners follow the sheet (%s, expected %s)" % [str(_rules.winners), str(expected)])


func _highest() -> int:
	var highest: int = 0
	for total: int in _rules.totals:
		highest = maxi(highest, total)
	return highest


## After collecting: the next round is started by the lowest score of the round (ties: the first seat
## after the old starter, the old starter last); a new game starts from nothing with the next seat.
func _check_collected(new_game: bool) -> void:
	var seats: int = _rules.seat_count
	var expected: int
	if new_game:
		expected = (_round_first_seat + 1) % seats
		var clean: bool = _rules.round_number == 1 and _rules.history.is_empty() and _rules.winners.is_empty()
		for seat: int in range(seats):
			clean = clean and _rules.totals[seat] == 0 and _rules._dropped[seat] == 0
		_check(clean, "a new game starts from nothing")
	else:
		_check(_highest() <= int(_rules.config["end_score"]), "the game goes on while no total passes the end score (%s)" % str(_rules.totals))
		var last: PackedInt32Array = _rules.history[_rules.history.size() - 1]
		var lowest: int = last[0]
		for score: int in last:
			lowest = mini(lowest, score)
		expected = -1
		for step_on: int in range(1, seats + 1):
			var seat: int = (_round_first_seat + step_on) % seats
			if expected == -1 and last[seat] == lowest:
				expected = seat
	_check(_rules.first_seat == expected, "the next first seat follows the sheet (%d, expected %d)" % [_rules.first_seat, expected])
	_check(_rules.phase == CardGameRules.Phase.BOXED and _rules.deck_count() == CardDeck.CARD_COUNT, "collecting puts all cards back in one pile")
