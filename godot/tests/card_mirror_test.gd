extends SceneTree
## Test of the card game between real players: the host's rules (`CardGameRules` + `CardRulesHost`), the
## joined players' `CardRulesMirror`, and the `CardTable` of everybody. One process, no network, no window:
##
##   godot --headless --path godot --script res://tests/card_mirror_test.gd [-- --seed=<n>] [-- --only=rules|tables]
##
## Prints CARD_MIRROR_STATS and CARD_MIRROR_OK <checks> checks, or CARD_MIRROR_FAIL with the first
## failures; exit code 0 or 1. Every message goes through `var_to_bytes` and back, as over a network, and
## waits in a queue in the order it was sent.
##
## Rules: whole games of 2 to 4 seats played by random commands through the mirrors. After every event
## each mirror's public fields equal what the real rules had at that moment; the messages of a seat hold
## no face that seat may not see, and they stay the same when all cards hidden from it are exchanged.
## In every other game the messages are late, so commands come too late and are refused.
##
## Tables: a host's `CardTable` and two mirrors with bodies at the table. The lid (one player at a time,
## refused, pulled off), taking the game out, more than a round played by what the tables offer, a
## player who leaves, packing up and a second game. At rest every table shows the same cards, and only
## faces its player may see.

const GAMES: int = 45
const FIRST_SEED: int = 7000
const GAME_STEP_LIMIT: int = 40000
const MAX_FAILURES: int = 30
const HIDDEN: int = 99                  # stands in for every hidden card in the exchange check

## Keys an event may have. A new key has to be looked at here before it goes to other computers.
const EVENT_KEYS: PackedStringArray = ["type", "seat", "slot", "dealer", "card", "target", "target_slot", "discarded", "from_discard",
		"slots", "cards", "penalty", "power", "deck_out", "sums", "scores", "caller", "penalised", "storm", "totals", "dropped",
		"winners", "new_game", "owner"]
const STATE_KEYS: PackedStringArray = ["view", "revealed", "peeked", "dealt", "round_sums", "storm_seat", "deck_ran_out", "history"]

const TABLE_CENTER: Vector3 = Vector3(0.0, 0.7, 0.0)
const TABLE_SEATS: int = 3
const TABLE_PACE: float = 12.0
const TABLE_ROUNDS: int = 3

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _stats: Dictionary[String, int] = {}
var _seed: int = 0

# The rules part, per game.
var _rules: CardGameRules = null
var _host: CardRulesHost = null
var _mirrors: Dictionary[int, CardRulesMirror] = {}     # seat -> mirror
var _to_host: Array[Dictionary] = []                    # {seat, bytes}
var _to_mirror: Array[Dictionary] = []                  # {seat, bytes, expected}
var _expected: Dictionary = {}                          # what the mirror in work must show
var _heard: int = 0
var _last_public: Dictionary = {}
var _last_secret: Dictionary = {}
var _last_secret_seat: int = -1
var _refusals: int = 0
var _style: Dictionary = {}

# The table part.
var _tables: Dictionary[int, CardTable] = {}            # participant -> table
var _table_mirrors: Dictionary[int, CardRulesMirror] = {}
var _wire: Array[Dictionary] = []                       # {to, from, kind, bytes, due}
var _frame: int = 0
var _lag: int = 0                                       # frames a message is on its way, at most
var _accept: bool = true
var _asked: Array[int] = []
var _open_refusals: Array[int] = []
var _gone: Array[int] = []
var _last_got: Dictionary[int, PackedStringArray] = {}  # player -> the last messages it got ("frame:from>what")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: String = ""
	var one_seed: int = -1
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
		elif arg.begins_with("--seed="):
			one_seed = int(arg.trim_prefix("--seed="))
	if only != "tables":
		_test_refusals()
		if one_seed != -1:
			_play_game(one_seed)
		else:
			for index: int in range(GAMES):
				_play_game(FIRST_SEED + index)
	if only != "rules":
		await _test_tables()
	print("CARD_MIRROR_STATS %s" % JSON.stringify(_stats))
	if _failures.is_empty():
		print("CARD_MIRROR_OK %d checks" % _checks)
	else:
		print("CARD_MIRROR_FAIL %d failures, %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < MAX_FAILURES:
		_failures.append("seed %d: %s" % [_seed, what])


func _count(key: String, amount: int = 1) -> void:
	_stats[key] = int(_stats.get(key, 0)) + amount


## A message as it arrives on another computer.
static func _over_the_wire(message: Array) -> PackedByteArray:
	return var_to_bytes(message)


# --------------------------------------------------------------------------------------------
# Rules and mirrors
# --------------------------------------------------------------------------------------------

## Participant ids in this part: seat + 1; `own` is the seat on the host's computer, -1 = none.
func _start(seats: int, own: int, game_seed: int, overrides: Dictionary = {}) -> void:
	_rules = CardGameRules.new(seats, game_seed, overrides)
	_rules.happened.connect(func(event: Dictionary) -> void: _last_public = event)
	_rules.secret.connect(func(seat: int, event: Dictionary) -> void:
		_last_secret = event
		_last_secret_seat = seat)
	var players: PackedInt32Array = PackedInt32Array(range(1, seats + 1))
	_host = CardRulesHost.new(_rules, players, own + 1)
	_host.out.connect(_on_out)
	_mirrors.clear()
	_to_host.clear()
	_to_mirror.clear()
	for seat: int in range(seats):
		if seat == own:
			continue
		var mirror: CardRulesMirror = CardRulesMirror.new(seats, seat, _rules.config)
		_mirrors[seat] = mirror
		mirror.net_out.connect(func(what: StringName, args: Array, _except: int) -> void:
			_to_host.append({"seat": seat, "bytes": _over_the_wire([what, args])}))
		mirror.happened.connect(func(_event: Dictionary) -> void: _compare(mirror, "event"))
		mirror.secret.connect(func(to: int, _event: Dictionary) -> void:
			_check(to == seat, "a secret for seat %d came out at seat %d" % [to, seat])
			_compare(mirror, "secret"))
		mirror.refused.connect(func(_command: Dictionary, reason: String) -> void:
			_refusals += 1
			_check(not reason.is_empty() and mirror.last_error == reason, "a refusal has a reason"))
		_check(_public_fields(mirror, seat) == _public_fields(_rules, seat), "a fresh mirror equals fresh rules")


## A message of the host: checked for secrets right here, at the moment the real rules sent it.
func _on_out(seat: int, what: StringName, args: Array) -> void:
	var bytes: PackedByteArray = _over_the_wire([what, args])
	_count("messages")
	_stats["longest_message"] = maxi(int(_stats.get("longest_message", 0)), bytes.size())
	if what == &"state":
		_check_secrets(seat, what, {"type": "state"}, args[0])
	elif what != &"refused":
		_check_secrets(seat, what, args[0], args[1])
	_to_mirror.append({"seat": seat, "bytes": bytes, "expected": _public_fields(_rules, seat), "what": what})


func _compare(mirror: CardRulesMirror, what: String) -> void:
	_heard += 1
	var shown: Dictionary = _public_fields(mirror, mirror.own_seat)
	if shown == _expected:
		_checks += 1
		return
	for key: String in _expected:
		_check(shown[key] == _expected[key], "seat %d after an %s: %s is %s, the real rules had %s" % [
				mirror.own_seat, what, key, str(shown[key]), str(_expected[key])])


## Everything a `CardTable` can read from the rules, as `seat` sees it.
func _public_fields(rules: CardGameRules, seat: int) -> Dictionary:
	var rows: Array = []
	for other: int in range(rules.seat_count):
		var row: Array = [rules.row_size(other), rules.peeks_left(other)]
		for slot: int in range(rules.row_size(other)):
			row.append([rules.has_peeked(other, slot), rules.is_revealed(other, slot), rules.revealed_card(other, slot)])
		rows.append(row)
	return {
		"seat_count": rules.seat_count, "config": rules.config, "phase": rules.phase, "step": rules.step,
		"current_seat": rules.current_seat, "caller": rules.caller, "first_seat": rules.first_seat, "round_number": rules.round_number,
		"pending_power": rules.pending_power, "round_sums": rules.round_sums.duplicate(), "round_scores": rules.round_scores.duplicate(),
		"storm_seat": rules.storm_seat, "deck_ran_out": rules.deck_ran_out, "totals": rules.totals.duplicate(),
		"history": rules.history.duplicate(true), "winners": rules.winners.duplicate(), "cards_per_seat": rules.cards_per_seat(),
		"rows": rows, "deck_count": rules.deck_count(), "discard_count": rules.discard_count(), "discard_top": rules.discard_top(),
		"next_deal": rules.next_deal_target(), "left_to_deal": rules.cards_left_to_deal(), "holding": rules.is_holding(),
		"turns_taken": rules.turns_taken(), "view": rules.view_for(seat),
	}


## What this message tells `seat`, against the real cards at this moment.
func _check_secrets(seat: int, what: StringName, event: Dictionary, state: Dictionary) -> void:
	for key: Variant in event:
		_check(EVENT_KEYS.has(String(key)), "event '%s' has an unknown key '%s'" % [event["type"], key])
	for key: Variant in state:
		_check(STATE_KEYS.has(String(key)), "the state has an unknown key '%s'" % key)
	# The state does not depend on a card this seat may not see.
	_check(_state_with_hidden_exchanged(seat) == state, "the state for seat %d depends on hidden cards (after %s)" % [seat, event["type"]])
	var view: Dictionary = state["view"]
	for other: int in range(_rules.seat_count):
		for slot: int in range(_rules.row_size(other)):
			var shown: int = int(view["table"][other][slot])
			_check(shown == (_rules._slots[other][slot] if _rules._revealed[other][slot] == 1 else CardDeck.NO_CARD),
					"seat %d is shown card %d of seat %d slot %d" % [seat, shown, other, slot])
	if int(view["held"]) != CardDeck.NO_CARD:
		_check(_rules.current_seat == seat or _rules.step == CardGameRules.Step.HOLD_DISCARD, "seat %d is shown somebody's drawn card" % seat)
	if what == &"secret":
		_check(seat == _last_secret_seat and event == _last_secret, "seat %d got a secret of seat %d" % [seat, _last_secret_seat])
		_count("secrets")
		return
	if what == &"state":
		_count("states")
		return
	_check(event == _last_public, "the event is the public one (%s)" % event["type"])
	# Every face in a public event lies face up or in the discard pile now, is the card just taken from it,
	# or belongs to a named card that is being shown to everybody.
	var faces: Array = []
	if int(event.get("card", CardDeck.NO_CARD)) != CardDeck.NO_CARD:
		faces.append(int(event["card"]))
	var thrown: Variant = event.get("discarded", [])
	faces.append_array(thrown if thrown is Array else [thrown])
	faces.append_array(event.get("cards", []))
	for face: int in faces:
		var open: bool = _rules._discard.has(face) or (_rules.step == CardGameRules.Step.HOLD_DISCARD and _rules._held == face)
		for other: int in range(_rules.seat_count):
			for slot: int in range(_rules.row_size(other)):
				open = open or (_rules._slots[other][slot] == face and (_rules._revealed[other][slot] == 1
						or (String(event["type"]) == "set_shown" and other == int(event["seat"]) and (event["slots"] as Array).has(slot))))
		_check(open, "event %s tells everybody a hidden card (%d)" % [event["type"], face])


## The host's state for `seat` with every card that seat may not see replaced by another one.
func _state_with_hidden_exchanged(seat: int) -> Dictionary:
	var deck: PackedInt32Array = _rules._deck.duplicate()
	var discard: PackedInt32Array = _rules._discard.duplicate()
	var held: int = _rules._held
	var slots: Array[PackedInt32Array] = []
	for row: PackedInt32Array in _rules._slots:
		slots.append(row.duplicate())
	_rules._deck.fill(HIDDEN)
	for index: int in range(_rules._discard.size() - 1):
		_rules._discard[index] = HIDDEN
	if held != CardDeck.NO_CARD and seat != _rules.current_seat and _rules.step != CardGameRules.Step.HOLD_DISCARD:
		_rules._held = HIDDEN
	for other: int in range(_rules.seat_count):
		for slot: int in range(_rules.row_size(other)):
			if _rules._revealed[other][slot] == 0:
				_rules._slots[other][slot] = HIDDEN
	var state: Dictionary = _host.state_for(seat)
	_rules._deck = deck
	_rules._discard = discard
	_rules._held = held
	for other: int in range(_rules.seat_count):
		_rules._slots[other] = slots[other]
	return state


## Delivers the oldest message to a mirror. False when there is none.
func _deliver_to_mirror() -> bool:
	if _to_mirror.is_empty():
		return false
	var message: Dictionary = _to_mirror.pop_front()
	var content: Array = bytes_to_var(message["bytes"])
	var seat: int = message["seat"]
	var mirror: CardRulesMirror = _mirrors[seat]
	_expected = message["expected"]
	var before: int = _heard
	mirror.net_in(content[0], content[1], 1)
	if message["what"] == &"state":
		_compare(mirror, "state")
	elif message["what"] != &"refused":
		_check(_heard == before + 1, "seat %d: one message, one signal" % seat)
	# Nothing the mirror keeps for itself is a face this seat may not see.
	_check(mirror._deck.count(CardDeck.NO_CARD) == mirror._deck.size(), "the mirror does not know the deck")
	for other: int in range(mirror.seat_count):
		for slot: int in range(mirror.row_size(other)):
			if not mirror.is_revealed(other, slot):
				_check(mirror._slots[other][slot] == CardDeck.NO_CARD, "the mirror keeps a hidden card")
	return true


func _deliver_to_host() -> bool:
	if _to_host.is_empty():
		return false
	var message: Dictionary = _to_host.pop_front()
	var content: Array = bytes_to_var(message["bytes"])
	_host.net_in(content[0], content[1], int(message["seat"]) + 1)
	return true


func _deliver_all() -> void:
	while _deliver_to_host() or _deliver_to_mirror():
		pass


## One whole game (now and then a second one after it) of random players.
func _play_game(game_seed: int) -> void:
	_seed = game_seed
	_rng.seed = game_seed
	var seats: int = 2 + game_seed % 3
	var late: bool = _rng.randf() < 0.5
	# The host's own seat plays on the real rules; in a third of the games all seats are remote.
	var own: int = _rng.randi_range(0, seats - 1) if _rng.randf() < 0.67 else -1
	_start(seats, own, game_seed)
	var remote: Array = _mirrors.keys()
	_style = {"call": _rng.randf_range(0.01, 0.2), "set": _rng.randf_range(0.05, 0.4), "equal": _rng.randf_range(0.2, 0.8),
			"skip": _rng.randf_range(0.0, 0.4), "take": _rng.randf_range(0.1, 0.6)}
	var games: int = 0
	for step: int in range(GAME_STEP_LIMIT):
		if _rules.phase == CardGameRules.Phase.GAME_OVER:
			_deliver_all()
			games += 1
			if games >= 2 or _rng.randf() > 0.2:
				break
		var seat: int = _rng.randi_range(0, seats - 1)
		var sees: CardGameRules = _rules if seat == own else _mirrors[seat] as CardGameRules
		var command: Dictionary = _random_command(sees, seat)
		if not command.is_empty():
			_count("commands")
			var sent: bool = sees.request(seat, command)
			_check(sent, "seat %d: a command it may send was refused: %s (%s)" % [seat, JSON.stringify(command), sees.last_error])
		if not late:
			_deliver_all()
			continue
		for turn: int in range(_rng.randi_range(0, 5)):
			if _rng.randf() < 0.4:
				_deliver_to_host()
			else:
				_deliver_to_mirror()
		# Late, but not later and later: a wait of a few messages at most.
		while _to_host.size() > 3:
			_deliver_to_host()
		while _to_mirror.size() > 3 * remote.size():
			_deliver_to_mirror()
	_deliver_all()
	_check(games > 0, "the game did not end within %d steps" % GAME_STEP_LIMIT)
	for seat: int in remote:
		_check(_public_fields(_mirrors[seat], seat) == _public_fields(_rules, seat), "seat %d: at the end the mirror equals the rules" % seat)
	_count("games", games)
	_count("mirrors", remote.size())
	_count("refused", _refusals)
	if not late:
		_check(_refusals == 0, "with no delay nothing is refused (%d)" % _refusals)
	_refusals = 0


## What a player who sees `rules` (the real ones or a mirror) may ask for now; {} = nothing.
func _random_command(rules: CardGameRules, seat: int) -> Dictionary:
	match rules.phase:
		CardGameRules.Phase.BOXED:
			return {"cmd": "shuffle"}
		CardGameRules.Phase.DEAL:
			return {"cmd": "deal"}
		CardGameRules.Phase.PEEK:
			var unseen: Array[int] = []
			for slot: int in range(rules.row_size(seat)):
				if not rules.has_peeked(seat, slot):
					unseen.append(slot)
			if rules.peeks_left(seat) > 0:
				return {"cmd": "peek", "slot": _pick(unseen)}
		CardGameRules.Phase.PLAY:
			if seat == rules.current_seat:
				return _random_turn(rules, seat)
		CardGameRules.Phase.REVEAL:
			var down: Array[int] = _face_down(rules, seat)
			if not down.is_empty():
				return {"cmd": "reveal", "slot": _pick(down)}
		CardGameRules.Phase.SCORE:
			return {"cmd": "write_score"}
		CardGameRules.Phase.ROUND_DONE, CardGameRules.Phase.GAME_OVER:
			return {"cmd": "collect"}
	return {}


func _random_turn(rules: CardGameRules, seat: int) -> Dictionary:
	var row: int = rules.row_size(seat)
	match rules.step:
		CardGameRules.Step.CHOOSE:
			if rules.caller == -1 and _rng.randf() < float(_style["call"]):
				return {"cmd": "call"}
			if rules.discard_count() > 0 and _rng.randf() < float(_style["take"]):
				return {"cmd": "take_discard"}
			return {"cmd": "draw"}
		CardGameRules.Step.HOLD_DECK, CardGameRules.Step.HOLD_DISCARD:
			if row >= 2 and _rng.randf() < float(_style["set"]):
				return {"cmd": "swap_many", "slots": _random_set(seat, row)}
			if rules.step == CardGameRules.Step.HOLD_DECK and _rng.randf() < 0.45:
				return {"cmd": "discard"}
			return {"cmd": "swap", "slot": _rng.randi_range(0, row - 1)}
		CardGameRules.Step.POWER:
			if _rng.randf() < float(_style["skip"]):
				return {"cmd": "skip_power"}
			var target: int = seat if rules.pending_power == CardDeck.Power.PEEK_OWN \
					else (seat + _rng.randi_range(1, rules.seat_count - 1)) % rules.seat_count
			if rules.pending_power == CardDeck.Power.SWAP:
				return {"cmd": "power_swap", "slot": _rng.randi_range(0, row - 1), "target": target,
						"target_slot": _rng.randi_range(0, rules.row_size(target) - 1)}
			var down: Array[int] = _face_down(rules, target)
			if not down.is_empty():
				return {"cmd": "power_peek", "target": target, "slot": _pick(down)}
			return {"cmd": "skip_power"}
	return {}


## Two or more own slots; equal cards when the style says so (read from the real rules, so sets match often enough).
func _random_set(seat: int, row: int) -> Array:
	var slots: Array = range(row)
	for index: int in range(slots.size() - 1, 0, -1):
		var other: int = _rng.randi_range(0, index)
		var slot: int = slots[index]
		slots[index] = slots[other]
		slots[other] = slot
	if _rng.randf() < float(_style["equal"]) and _rules.row_size(seat) == row:
		for first: int in slots:
			var rank: int = CardDeck.rank(_rules._slots[seat][first])
			var same: Array = slots.filter(func(slot: int) -> bool: return CardDeck.rank(_rules._slots[seat][slot]) == rank)
			if same.size() >= 2:
				return same
	return slots.slice(0, _rng.randi_range(2, mini(row, 4)))


func _pick(items: Array) -> Variant:
	return items[_rng.randi_range(0, items.size() - 1)]


func _face_down(rules: CardGameRules, seat: int) -> Array[int]:
	var out: Array[int] = []
	for slot: int in range(rules.row_size(seat)):
		if not rules.is_revealed(seat, slot):
			out.append(slot)
	return out


## Commands sent twice, for another seat, or by somebody who is not in the game.
func _test_refusals() -> void:
	_seed = 1
	_rng.seed = 1
	_start(2, 0, 1, {"end_score": 30})
	var mirror: CardRulesMirror = _mirrors[1]
	_check(int(mirror.config["end_score"]) == 30, "the mirror has the host's config")
	_check(not mirror.request(0, {"cmd": "shuffle"}) and _to_host.is_empty(), "a mirror does not send for another seat")
	_check(mirror.request(1, {"cmd": "shuffle"}) and mirror.request(1, {"cmd": "shuffle"}), "a wish is sent")
	_check(mirror.phase == CardGameRules.Phase.BOXED, "a wish changes nothing by itself")
	_deliver_all()
	_check(_refusals == 1 and _rules.phase == CardGameRules.Phase.DEAL and mirror.phase == CardGameRules.Phase.DEAL,
			"sent twice, taken once (%d refused)" % _refusals)
	_host.net_in(&"cmd", [{"cmd": "deal"}], 1)
	_host.net_in(&"cmd", [{"cmd": "deal"}], 7)
	_host.net_in(&"cmd", [], 2)
	_host.net_in(&"dance", [{"cmd": "deal"}], 2)
	_check(_rules.cards_left_to_deal() == 8, "the host listens only to its remote seats and to commands")
	_host.participant_left(2)
	_host.net_in(&"cmd", [{"cmd": "deal"}], 2)
	_check(_rules.cards_left_to_deal() == 8, "nothing is taken from a player who left")
	_rules.request(0, {"cmd": "deal"})
	_check(_to_mirror.is_empty(), "nothing is sent to a player who left")
	_refusals = 0


# --------------------------------------------------------------------------------------------
# Tables
# --------------------------------------------------------------------------------------------

func _test_tables() -> void:
	_seed = 2
	_rng.seed = 2
	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	var edition: CardEdition = CardEdition.load_edition()
	_check(catalog != null and edition != null, "catalog and edition load")
	for who: int in range(1, TABLE_SEATS + 1):
		_build_table(who, edition)
	await _frames(5)
	await _test_lid()
	await _test_play(catalog)
	await _test_pack()
	for who: int in _tables:
		_check(_tables[who].npc_refusals == 0, "table %d: no refused brain" % who)
	_wire.clear()


static func _dir(who: int) -> Vector3:
	return Vector3.BACK.rotated(Vector3.UP, TAU * 0.25 * float(who - 1))


## The table of participant `who` in a world of its own, with the box lying on it.
func _build_table(who: int, edition: CardEdition) -> void:
	var world: SubViewport = SubViewport.new()
	world.own_world_3d = true
	world.size = Vector2i(320, 180)
	root.add_child(world)
	var top: StaticBody3D = StaticBody3D.new()
	top.collision_layer = ClubhouseRoom.PHYSICS_WORLD
	var top_shape: CollisionShape3D = CollisionShape3D.new()
	var slab: BoxShape3D = BoxShape3D.new()
	slab.size = Vector3(2.0, 0.1, 2.0)
	top_shape.shape = slab
	top.add_child(top_shape)
	world.add_child(top)
	top.position = TABLE_CENTER + Vector3.DOWN * 0.05
	var box: PropBody = PropBody.new()
	var box_shape: CollisionShape3D = CollisionShape3D.new()
	var block: BoxShape3D = BoxShape3D.new()
	block.size = Vector3(0.2, 0.24, 0.065)
	box_shape.shape = block
	box.add_child(box_shape)
	box.physics_material_override = PhysicsMaterial.new()
	box.collision_layer = ClubhouseRoom.PHYSICS_PROPS
	box.collision_mask = ClubhouseRoom.PHYSICS_WORLD
	box.rest_offset = 0.0325
	# A mirror's things have no physics of their own; the host's box is put down turned.
	box.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	box.freeze = who != 1
	world.add_child(box)
	box.global_transform = Transform3D(Basis(Vector3.UP, 0.6) * Basis(Vector3.RIGHT, -PI * 0.5), TABLE_CENTER + Vector3(0.2, 0.033, 0.1))
	var table: CardTable = CardTable.new()
	table.mirror = who != 1
	table.my_id = who
	world.add_child(table)
	table.set_box(box)
	table.prepare(TABLE_CENTER, edition)
	table.pace = TABLE_PACE
	_tables[who] = table
	table.net_out.connect(func(what: StringName, args: Array, except: int) -> void:
		if table.mirror:
			_send(who, 1, "table", [what, args])
			return
		for other: int in _tables:
			if other != 1 and other != except:
				_send(1, other, "table", [what, args]))
	table.open_refused.connect(func() -> void: _open_refusals.append(who))
	table.open_requested.connect(func() -> void:
		_check(not table.mirror, "only the host's table asks to open the game")
		_asked.append(table.asked_by)
		if _accept:
			_open_everywhere())
	table.pack_requested.connect(func() -> void:
		_check(not table.mirror, "only the host's table asks to pack the game")
		_asked.append(table.asked_by)
		# The game's state tells the others first, then the host's own table closes.
		for other: int in _order:
			if other != 1:
				_send(1, other, "pack", [])
		table.close())


## What the integrator does when the host's game opens.
func _open_everywhere() -> void:
	_order.clear()
	for who: int in _tables:
		if not _gone.has(who):
			_order.append(who)
	_rules = CardGameRules.new(_order.size(), _rng.randi(), {"end_score": 1000})
	_host = CardRulesHost.new(_rules, PackedInt32Array(_order), 1)
	_host.out.connect(func(seat: int, what: StringName, args: Array) -> void: _send(1, _order[seat], "rules", [what, args]))
	_tables[1].open(_rules, _table_seats(1), 0)
	for seat: int in range(1, _order.size()):
		_send(1, _order[seat], "open", [_order.size(), seat, _rules.config])


var _order: Array[int] = []                             # seat -> participant
var _rigs: Dictionary[int, Array] = {}                  # table -> [rig of each seat]


func _table_seats(who: int) -> Array[Dictionary]:
	var seats: Array[Dictionary] = []
	for player: int in _order:
		var dir: Vector3 = _dir(player)
		seats.append({"participant": player, "name": "Hráč %d" % player, "dir": dir, "eye": TABLE_CENTER + dir * 0.95 + Vector3.UP * 0.45,
				"rig": _rigs[who][player - 1], "npc": false})
	return seats


func _send(from: int, to: int, kind: String, content: Array) -> void:
	if _gone.has(from) or _gone.has(to):
		return
	# In order on each way, like a reliable channel.
	var due: int = _frame + _rng.randi_range(0, _lag)
	for message: Dictionary in _wire:
		if message["from"] == from and message["to"] == to:
			due = maxi(due, int(message["due"]))
	_wire.append({"from": from, "to": to, "kind": kind, "bytes": var_to_bytes(content), "due": due})


func _frames(count: int) -> void:
	for index: int in range(count):
		await process_frame
		_frame += 1
		# What is not delivered yet stays in `_wire` while a message is received: receiving sends new messages, and
		# `_send` must see the older ones of the same way to keep the order. (It took them out first and so a new
		# message could overtake an older one with a later due frame: a table then took over an old state.)
		var waiting: Array[Dictionary] = _wire.duplicate()
		for message: Dictionary in waiting:
			if int(message["due"]) <= _frame:
				_wire.erase(message)
				_receive(message)
		for who: int in _tables:
			if not _gone.has(who):
				_tables[who].tick(1.0 / 60.0)


func _receive(message: Dictionary) -> void:
	var from: int = message["from"]
	var to: int = message["to"]
	var content: Array = bytes_to_var(message["bytes"])
	if _gone.has(from) or _gone.has(to):
		return
	# The last messages each player got, for the report of a table that plays another game.
	var note: String = "%s %s" % [message["kind"], content[0] if not content.is_empty() and (content[0] is StringName or content[0] is String) else ""]
	if content.size() > 1 and content[1] is Array and not (content[1] as Array).is_empty() and (content[1] as Array)[0] is Dictionary:
		note += " %s" % ((content[1] as Array)[0] as Dictionary).get("type", ((content[1] as Array)[0] as Dictionary).get("cmd", ""))
	if not _last_got.has(to):
		_last_got[to] = PackedStringArray()
	_last_got[to].append("%d:%d>%s" % [_frame, from, note])
	if _last_got[to].size() > 14:
		_last_got[to].remove_at(0)
	match String(message["kind"]):
		"table":
			_tables[to].net_in(content[0], content[1], from)
		"open":
			var mirror: CardRulesMirror = CardRulesMirror.new(content[0], content[1], content[2])
			mirror.net_out.connect(func(what: StringName, args: Array, _except: int) -> void: _send(to, 1, "command", [what, args]))
			mirror.refused.connect(func(_command: Dictionary, _reason: String) -> void: _count("table_refused"))
			_table_mirrors[to] = mirror
			_tables[to].open(mirror, _table_seats(to), int(content[1]))
		"pack":
			_tables[to].close()
		"rules":
			_table_mirrors[to].net_in(content[0], content[1], from)
		"command":
			_host.net_in(content[0], content[1], from)


## Waits until everything sent has arrived and, with `seconds`, until the movements have ended.
func _settle(seconds: float = 0.0) -> void:
	for index: int in range(600):
		await _frames(1)
		if _wire.is_empty():
			break
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until or not _wire.is_empty():
		await _frames(1)


## Pulls the lid on the table of `who` as the mouse does. Returns whether the pull started.
func _grab_lid(who: int) -> bool:
	var table: CardTable = _tables[who]
	var target: Dictionary = table.target_of_kind("box")
	if target.is_empty():
		return false
	var eye: Vector3 = CardTable.focus_view(TABLE_CENTER, _dir(who)).origin
	var ray: Vector3 = ((target["pos"] as Vector3) - eye).normalized()
	if not table.drag_start(eye, ray):
		return false
	table.drag_to(eye, ray)
	return true


func _pull_lid(who: int, grabbed_at: Vector3, height: float) -> void:
	var eye: Vector3 = CardTable.focus_view(TABLE_CENTER, _dir(who)).origin
	_tables[who].drag_to(eye, (grabbed_at + Vector3.UP * height - eye).normalized())


func _lids_closed(when: String) -> void:
	for who: int in _tables:
		var table: CardTable = _tables[who]
		_check(absf(table.lid_lift()) < 0.0005 and table._lid_by == 0 and not table._lid_off and not table.dragging(),
				"%s: table %d has the lid on (%.1f mm up, held by %d)" % [when, who, table.lid_lift() * 1000.0, table._lid_by])


func _test_lid() -> void:
	var host: CardTable = _tables[1]
	_check(not host.owns_box() and host.box_on_table() and _tables[2].box_on_table(), "the boxes lie on the tables, free")
	# The box lies down for the first who looks, on all tables alike.
	_tables[2].focus_started(_dir(2))
	await _settle(0.4)
	var lies: Transform3D = host._box.global_transform
	_check(lies.basis.z.dot(Vector3.UP) > 0.999 and lies.basis.y.dot(-_dir(2)) > 0.999, "the box lies flat for the one who looks")
	for who: int in _tables:
		_check(_tables[who]._box.global_transform.is_equal_approx(lies) and _tables[who].owns_box(), "table %d: the box lies as on the host's" % who)
	host.focus_started(_dir(1))
	_tables[3].focus_started(_dir(3))
	await _settle(0.4)
	_check(host._box.global_transform.is_equal_approx(lies), "it stays as it lies when others look too")

	# One pulls, the others see it and cannot take the lid.
	var at: Vector3 = host.target_of_kind("box")["pos"]
	_check(_grab_lid(2), "a mirror takes hold of the lid")
	await _settle()
	_check(host._lid_by == 2 and _tables[3]._lid_by == 2, "everybody knows who pulls")
	_check(not _grab_lid(3) and not _grab_lid(1), "only one pulls the lid")
	_check(host.status_text() == "Víko už někdo sundává" and _tables[2].status_text() == "Táhni víko nahoru", "the status line says so")
	for step: int in range(8):
		_pull_lid(2, at, 0.01 * float(step))
		await _frames(1)
		await create_timer(0.06).timeout
	await _settle(0.3)
	_check(_tables[2].lid_lift() > 0.015 and host.lid_lift() > 0.012 and _tables[3].lid_lift() > 0.012,
			"the others see the lid rise (%.0f, %.0f, %.0f mm)" % [_tables[2].lid_lift() * 1000.0, host.lid_lift() * 1000.0, _tables[3].lid_lift() * 1000.0])
	_tables[2].drag_end()
	await _settle(0.4)
	_lids_closed("let go")

	# Two at once: one gets it. A grab and a release faster than the answer leave nobody holding it.
	_lag = 4
	_check(_grab_lid(2) and _grab_lid(3), "two take the lid at the same moment")
	await _settle(0.1)
	_check(int(_tables[2].dragging()) + int(_tables[3].dragging()) == 1 and host._lid_by == (2 if _tables[2].dragging() else 3), "one of them has it")
	for who: int in [2, 3]:
		_tables[who].drag_end()
	await _settle(0.4)
	_lids_closed("after two at once")
	for turn: int in range(3):
		_grab_lid(3)
		_tables[3].drag_end()
		await _frames(1)
	await _settle(0.5)
	_lids_closed("after quick clicks")

	# The puller looks away: the lid goes back, the box stays for the others.
	_grab_lid(3)
	await _settle()
	_tables[3].focus_ended()
	await _settle(0.4)
	_lids_closed("after looking away")
	_check(host._box.freeze and host._box_lies, "the box still lies for those who look")
	_tables[3].focus_started(_dir(3))
	await _settle()

	# Not everybody sits: the lid goes back on, and the one who pulled is told.
	_accept = false
	await _pull_off(3, at)
	await _settle(0.5)
	_lids_closed("refused")
	_check(_asked == [3] and _open_refusals == [3], "the host was asked for player 3 and only they are told no (%s, %s)" % [_asked, _open_refusals])
	_check(not host.is_open() and not _tables[3].is_open(), "the game stays closed")
	_accept = true


func _pull_off(who: int, at: Vector3) -> void:
	_asked.clear()
	_check(_grab_lid(who), "player %d takes the lid" % who)
	for step: int in range(1, 15):
		_pull_lid(who, at, 0.012 * float(step))
		await _frames(1)


func _test_play(catalog: CharacterCatalog) -> void:
	for who: int in _tables:
		_rigs[who] = []
		for index: int in range(TABLE_SEATS):
			var rig: CharacterRig = CharacterRig.new()
			rig.appearance = CharacterGenerator.random_appearance(40 + index, catalog, [25])
			rig.initial_animation = CharacterRig.ANIM_SIT_TABLE
			rig.transform = Transform3D(Basis.looking_at(_dir(index + 1)), _dir(index + 1) * 1.0)
			_tables[who].get_parent().add_child(rig)
			rig.set_hand_rest_height(TABLE_CENTER.y)
			_rigs[who].append(rig)
	await _frames(5)
	var at: Vector3 = _tables[1].target_of_kind("box")["pos"]
	await _pull_off(3, at)
	await _settle(0.3)
	for who: int in _tables:
		var table: CardTable = _tables[who]
		_check(table.is_open() and table.local_seat == who - 1 and table._lid_off, "table %d is open" % who)
		_check(String(table.target_of_kind("box").get("act", "")) == "lift", "table %d: the game waits in the box" % who)
	_check(_asked == [3] and _tables[2].rules is CardRulesMirror, "the opener is known, a mirror plays on mirrored rules")
	# Two take it out at the same time.
	for who: int in [2, 3]:
		_check(_tables[who].activate(_tables[who].target_of_kind("box")), "player %d takes the game out" % who)
	await _settle(0.6)
	for who: int in _tables:
		var table: CardTable = _tables[who]
		_check(table._deck_travel >= 1.0 and not table.target_for({"cmd": "shuffle"}).is_empty(), "table %d: the game lies on the table" % who)
		_check(table._box.global_transform.is_equal_approx(table._park_body), "table %d: the box is parked" % who)
	await _play_rounds(TABLE_ROUNDS)
	await _leave_and_play_on()


## Random clicks on what each table offers, until `rounds` more rounds were collected.
func _play_rounds(rounds: int) -> void:
	var goal: int = _rules.round_number + rounds
	var checked_phase: int = -1
	for step: int in range(6000):
		if _rules.round_number >= goal:
			break
		var who: int = _rng.randi_range(1, TABLE_SEATS)
		if _gone.has(who):
			who = 1
		_click_something(who)
		await _frames(_rng.randi_range(1, 3))
		if _rules.phase != checked_phase and _rules.phase in [CardGameRules.Phase.PLAY, CardGameRules.Phase.SCORE, CardGameRules.Phase.BOXED]:
			checked_phase = _rules.phase
			await _settle(0.8)
			_check_tables("phase %d of round %d" % [_rules.phase, _rules.round_number])
		elif step % 60 == 59:
			await _settle(0.8)
			_check_tables("step %d" % step)
	_check(_rules.round_number >= goal, "the tables played %d rounds (round %d, phase %d)" % [rounds, _rules.round_number, _rules.phase])
	await _settle(0.8)
	_check_tables("after the rounds")


func _click_something(who: int) -> void:
	var table: CardTable = _tables[who]
	var usable: Array[Dictionary] = []
	for target: Dictionary in table.targets():
		if String(target.get("act", "")) not in ["sheet", "pack"]:
			usable.append(target)
	if table.can_skip() and _rng.randf() < 0.2:
		table.secondary({"kind": "none"})
		_count("table_clicks")
		return
	if usable.is_empty():
		return
	var chosen: Dictionary = _pick(usable)
	if chosen.has("alt") and _rng.randf() < 0.5:
		table.secondary(chosen)
	elif String(chosen["kind"]) == "bell" and _rng.randf() < 0.8:
		return
	else:
		table._set_hover(chosen)
		_check(table.click(), "table %d: what it offers can be used (%s)" % [who, chosen["text"]])
		if _rng.randf() < 0.3:
			table.click()          # an impatient second click, before the host answered
	_count("table_clicks")


## At rest: the same cards on every table, a face only where everybody sees it, the drawn card in the right hand.
func _check_tables(when: String) -> void:
	for who: int in _tables:
		if _gone.has(who):
			continue
		var table: CardTable = _tables[who]
		var seat: int = who - 1
		var shown: Dictionary = _public_fields(table.rules, seat)
		var real: Dictionary = _public_fields(_rules, seat)
		var differs: PackedStringArray = PackedStringArray()
		for key: String in shown:
			if shown[key] != real[key]:
				differs.append("%s %s / %s" % [key, str(shown[key]).left(90), str(real[key]).left(90)])
		_check(differs.is_empty(), "%s: table %d plays the same game (%s) frame %d, it got last: %s; the host got last: %s" % [
				when, who, "; ".join(differs), _frame, " | ".join(_last_got.get(who, PackedStringArray())), " | ".join(_last_got.get(1, PackedStringArray()))])
		for other: int in range(TABLE_SEATS):
			var row: Array = table._cards[other]
			var dealt: bool = _rules.phase != CardGameRules.Phase.BOXED and _rules.phase != CardGameRules.Phase.DEAL
			_check(row.size() == _rules.row_size(other), "%s: table %d, row %d has %d cards of %d" % [when, who, other, row.size(), _rules.row_size(other)])
			for slot: int in range(row.size()):
				var card: MeshInstance3D = row[slot]
				if not dealt:
					continue
				_check(card != null, "%s: table %d, row %d slot %d is empty" % [when, who, other, slot])
				if card == null:
					continue
				var face: int = _rules.revealed_card(other, slot)
				_check(card.mesh == CardArt.card_mesh(face if face != CardDeck.NO_CARD else CardArt.BLANK),
						"%s: table %d, row %d slot %d shows a wrong face" % [when, who, other, slot])
				var off: Vector3 = card.global_position - table._slot_pos(other, slot)
				_check(off.length() < CardTable.MARK_LIFT + 0.001, "%s: table %d, row %d slot %d lies %.0f mm off" % [when, who, other, slot, off.length() * 1000.0])
		_check((table._held != null) == _rules.is_holding(), "%s: table %d shows a card in the hand" % [when, who])
		if table._held != null:
			var known: bool = _rules.current_seat == seat or _rules.step == CardGameRules.Step.HOLD_DISCARD
			_check(table._held.mesh == CardArt.card_mesh(_rules._held if known else CardArt.BLANK), "%s: table %d, the held card shows %s" % [when, who, "its face" if known else "nothing"])
		_check(table._deck_top.visible == (_rules.deck_count() > 0) and table._discard_top.visible == (_rules.discard_count() > 0), "%s: table %d, the piles" % [when, who])
	_count("table_checks")


## A player leaves in the middle of a turn with a card in the hand; the rest finish the round.
func _leave_and_play_on() -> void:
	for step: int in range(4000):
		if _rules.phase == CardGameRules.Phase.PLAY and _rules.current_seat == 1 and _rules.is_holding():
			break
		_click_something(_rng.randi_range(1, TABLE_SEATS))
		await _frames(1)
	_check(_rules.current_seat == 1 and _rules.is_holding(), "player 2 holds a card")
	await _frames(8)
	_gone.append(2)
	_host.participant_left(2)
	for who: int in [1, 3]:
		_tables[who].participant_left(2)
		(_rigs[who][1] as Node).free()
	await _play_rounds(1)
	for who: int in [1, 3]:
		_check(_tables[who]._seats[1]["rig"] == null, "table %d: the player who left has no body" % who)


func _test_pack() -> void:
	var host: CardTable = _tables[1]
	var mirror: CardTable = _tables[3]
	_check(_rules.phase == CardGameRules.Phase.BOXED, "the cards are in one pile")
	# Too late: somebody shuffled already.
	_asked.clear()
	mirror.activate(mirror.target_of_kind("box"))
	host.activate(host.target_for({"cmd": "shuffle"}))
	await _settle(0.3)
	_check(host.is_open() and mirror.is_open() and _asked.is_empty() and mirror.rules.phase == CardGameRules.Phase.DEAL, "packing after the shuffle is not taken")
	host.close()
	await _settle(1.2)
	_closed_checks("closed by the host")
	# A second game, packed by a mirror.
	var at: Vector3 = mirror.target_of_kind("box").get("pos", Vector3.ZERO)
	await _pull_off(3, at)
	await _settle(0.3)
	_check(host.is_open() and mirror.is_open(), "the second game is open")
	host.activate(host.target_of_kind("box"))
	await _settle(0.6)
	_check(mirror._deck_travel >= 1.0 and String(mirror.target_of_kind("box").get("act", "")) == "pack", "taken out by the host")
	_asked.clear()
	mirror.activate(mirror.target_of_kind("box"))
	await _settle(1.2)
	_check(_asked == [3], "the host was asked to pack for player 3")
	_closed_checks("packed by a mirror")
	# A third game, shuffled by a stray command while it is still in the box: it can be taken out all the same.
	await _pull_off(3, mirror.target_of_kind("box").get("pos", Vector3.ZERO))
	await _settle(0.3)
	_check(_rules.request(1, {"cmd": "shuffle"}), "shuffled in the box")
	await _settle()
	_check(mirror.status_text() == "Vyndej hru z krabičky" and mirror.activate(mirror.target_of_kind("box")), "a shuffled game can be taken out")
	await _settle(0.6)
	_check(not mirror.target_for({"cmd": "deal"}).is_empty() and not host.target_for({"cmd": "deal"}).is_empty(), "then the cards are dealt")
	host.close()
	await _settle(1.2)
	_closed_checks("closed while dealing")
	# Nobody looks any more.
	host.focus_ended()
	mirror.focus_ended()
	host.participant_left(2)
	await _settle(0.2)
	_check(host._watchers.is_empty() and not host.owns_box() and not mirror.owns_box(), "nobody holds the box")
	_check(mirror._box.freeze, "a mirror's box has no physics")


func _closed_checks(when: String) -> void:
	for who: int in [1, 3]:
		var table: CardTable = _tables[who]
		_check(not table.is_open() and not table.packing() and not table._deck_stack.visible and not table._pad.visible, "%s: table %d is packed" % [when, who])
		_check(table._box_look.lid.transform.is_equal_approx(table._box_look.lid_closed()), "%s: table %d has the lid on" % [when, who])
	_check(not _tables[1]._box.freeze, "%s: the host's box is free" % when)
	var apart: float = _tables[1]._box.global_position.distance_to(_tables[3]._box.global_position)
	_check(apart < 0.003, "%s: the box lies in the same place everywhere (%.0f mm apart)" % [when, apart * 1000.0])
