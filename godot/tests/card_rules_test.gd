extends SceneTree
## Unit tests of the card game rules and the NPC card brain. No scene, no rendering:
##
##   godot --headless --path godot --script res://tests/card_rules_test.gd
##
## Prints CARD_TESTS_OK <checks> or CARD_TESTS_FAIL with the failed checks; exit code 0 or 1.

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()
var _public: Array[Dictionary] = []
var _secrets: Array[Dictionary] = []      # {to, event}


func _init() -> void:
	_test_deck()
	_test_setup_and_peek()
	_test_turns()
	_test_powers()
	_test_take_discard()
	_test_call_and_scoring()
	_test_score_and_game_end()
	_test_views_hide_cards()
	_test_reshuffle()
	var stats: Dictionary = _test_ai_games()
	print("CARD_STATS %s" % JSON.stringify(stats))
	if _failures.is_empty():
		print("CARD_TESTS_OK %d checks" % _checks)
	else:
		print("CARD_TESTS_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


func _new_game(seats: int, rng_seed: int = 7, overrides: Dictionary = {}) -> CardGameRules:
	var rules: CardGameRules = CardGameRules.new(seats, rng_seed, overrides)
	_public.clear()
	_secrets.clear()
	rules.happened.connect(func(event: Dictionary) -> void: _public.append(event))
	rules.secret.connect(func(to: int, event: Dictionary) -> void: _secrets.append({"to": to, "event": event}))
	return rules


## Shuffle, deal everything, and let every seat look at its first two cards.
func _play_to_turns(rules: CardGameRules) -> void:
	rules.request(0, {"cmd": "shuffle"})
	while rules.phase == CardGameRules.Phase.DEAL:
		rules.request(0, {"cmd": "deal"})
	for seat: int in range(rules.seat_count):
		rules.request(seat, {"cmd": "peek", "slot": 0})
		rules.request(seat, {"cmd": "peek", "slot": 1})


## Every card exists exactly once, wherever it is.
func _all_cards_once(rules: CardGameRules) -> bool:
	var seen: Dictionary[int, bool] = {}
	var count: int = 0
	var piles: Array = [rules._deck, rules._discard]
	piles.append_array(rules._slots)
	for pile: PackedInt32Array in piles:
		for card: int in pile:
			if card == CardDeck.NO_CARD:
				continue
			seen[card] = true
			count += 1
	if rules._held != CardDeck.NO_CARD:
		seen[rules._held] = true
		count += 1
	return count == CardDeck.CARD_COUNT and seen.size() == CardDeck.CARD_COUNT


func _test_deck() -> void:
	var deck: PackedInt32Array = CardDeck.full_deck()
	_check(deck.size() == 54, "the deck has 54 cards")
	var total: int = 0
	var powers: Dictionary[int, int] = {}
	for card: int in deck:
		total += CardDeck.value(card)
		powers[CardDeck.power(card)] = int(powers.get(CardDeck.power(card), 0)) + 1
	_check(total == 4 * 91, "card values add up to 364 (jokers 0)")
	_check(powers[CardDeck.Power.PEEK_OWN] == 8 and powers[CardDeck.Power.PEEK_OTHER] == 8 and powers[CardDeck.Power.SWAP] == 8,
			"8 cards of each power")
	_check(CardDeck.value(12) == 13 and CardDeck.value(12, 0) == 0 and CardDeck.value(38, 0) == 13,
			"red king house rule changes only red kings")
	_check(CardDeck.rank(0) == 1 and CardDeck.rank(51) == 13 and CardDeck.rank(52) == 0 and CardDeck.is_joker(53), "ranks")
	_check(CardDeck.is_red(0) and CardDeck.is_red(13) and not CardDeck.is_red(26) and not CardDeck.is_red(39), "suit colours")


func _test_setup_and_peek() -> void:
	var rules: CardGameRules = _new_game(4)
	_check(rules.phase == CardGameRules.Phase.BOXED and rules.deck_count() == 54, "a new game starts boxed")
	_check(not rules.request(0, {"cmd": "deal"}), "no dealing before shuffling")
	_check(not rules.request(0, {"cmd": "draw"}), "no drawing before the round starts")
	_check(not rules.request(7, {"cmd": "shuffle"}), "a seat that does not exist is refused")
	_check(not rules.request(0, {"cmd": "dance"}), "an unknown command is refused")
	_check(rules.request(2, {"cmd": "shuffle"}), "any seat may shuffle")
	_check(not rules.request(0, {"cmd": "shuffle"}), "no second shuffle while dealing")
	var order: PackedInt32Array = PackedInt32Array()
	while rules.phase == CardGameRules.Phase.DEAL:
		order.append(int(rules.next_deal_target()["seat"]))
		rules.request(0, {"cmd": "deal"})
	_check(order.size() == 16 and order[0] == 0 and order[1] == 1 and order[4] == 0 and order[15] == 3, "cards are dealt round the table")
	_check(rules.phase == CardGameRules.Phase.PEEK and rules.deck_count() == 38, "after the deal 38 cards stay in the deck")
	_check(_all_cards_once(rules), "all cards exist once after the deal")
	_check(not rules.request(0, {"cmd": "draw"}), "no drawing while cards are being looked at")

	_secrets.clear()
	_check(rules.request(1, {"cmd": "peek", "slot": 2}), "a seat looks at one of its cards")
	_check(_secrets.size() == 1 and int(_secrets[0]["to"]) == 1 and int(_secrets[0]["event"]["card"]) == rules._slots[1][2],
			"only the looking seat is told the card")
	_check(not rules.request(1, {"cmd": "peek", "slot": 2}), "the same card cannot be looked at twice")
	_check(not rules.request(1, {"cmd": "peek", "slot": 9}), "a card that does not exist is refused")
	_check(rules.request(1, {"cmd": "peek", "slot": 0}), "second look")
	_check(not rules.request(1, {"cmd": "peek", "slot": 1}), "no third look")
	for seat: int in [0, 2, 3]:
		rules.request(seat, {"cmd": "peek", "slot": 0})
		rules.request(seat, {"cmd": "peek", "slot": 3})
	_check(rules.phase == CardGameRules.Phase.PLAY and rules.current_seat == 0, "turns start with the first seat once everybody looked")


func _test_turns() -> void:
	var rules: CardGameRules = _new_game(3)
	_play_to_turns(rules)
	_check(not rules.request(1, {"cmd": "draw"}), "a seat that is not on turn cannot draw")
	_check(not rules.request(0, {"cmd": "swap", "slot": 0}), "nothing to swap before drawing")
	_check(not rules.request(0, {"cmd": "take_discard"}), "the discard pile starts empty")
	var top: int = rules._deck[rules._deck.size() - 1]
	_secrets.clear()
	_check(rules.request(0, {"cmd": "draw"}), "draw from the deck")
	_check(_secrets.size() == 1 and int(_secrets[0]["to"]) == 0 and int(_secrets[0]["event"]["card"]) == top, "only the drawer sees the drawn card")
	_check(not rules.request(0, {"cmd": "draw"}), "no second draw")
	_check(not rules.request(0, {"cmd": "call"}), "no call with a card in hand")
	var old: int = rules._slots[0][2]
	_check(rules.request(0, {"cmd": "swap", "slot": 2}), "swap the drawn card in")
	_check(rules._slots[0][2] == top and rules.discard_top() == old, "the replaced card lies on the discard pile")
	_check(rules.current_seat == 1 and rules.step == CardGameRules.Step.CHOOSE, "the turn passes on")
	_check(_all_cards_once(rules), "all cards exist once after a swap")
	# A card without a power: discarding ends the turn.
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 2)       # the 3 of hearts
	rules.request(1, {"cmd": "draw"})
	_check(rules.request(1, {"cmd": "discard"}) and rules.current_seat == 2, "discarding a plain card ends the turn")


## Finds `card` wherever it is and exchanges it with the top card of the deck. Returns `card`.
func _move_card_to_top(rules: CardGameRules, card: int) -> int:
	var top_index: int = rules._deck.size() - 1
	var top: int = rules._deck[top_index]
	if top == card:
		return card
	var piles: Array = [rules._deck, rules._discard]
	piles.append_array(rules._slots)
	for pile: PackedInt32Array in piles:
		var index: int = pile.find(card)
		if index != -1:
			pile[index] = top
			return card
	return card


func _draw_and_discard(rules: CardGameRules, seat: int, card: int) -> void:
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, card)
	rules.request(seat, {"cmd": "draw"})
	rules.request(seat, {"cmd": "discard"})


func _test_powers() -> void:
	var rules: CardGameRules = _new_game(3)
	_play_to_turns(rules)
	# 7: look at an own card.
	_draw_and_discard(rules, 0, 6)
	_check(rules.step == CardGameRules.Step.POWER and rules.pending_power == CardDeck.Power.PEEK_OWN and rules.current_seat == 0,
			"a discarded 7 waits for its power")
	_check(not rules.request(0, {"cmd": "power_peek", "target": 1, "slot": 0}), "a 7 cannot look at somebody else's card")
	_check(not rules.request(0, {"cmd": "power_swap", "slot": 0, "target": 1, "target_slot": 0}), "a 7 cannot swap")
	_secrets.clear()
	_check(rules.request(0, {"cmd": "power_peek", "target": 0, "slot": 3}), "a 7 looks at an own card")
	_check(_secrets.size() == 1 and int(_secrets[0]["to"]) == 0 and int(_secrets[0]["event"]["card"]) == rules._slots[0][3], "the look is secret")
	_check(rules.current_seat == 1, "using a power ends the turn")
	# 9: look at another seat's card.
	_draw_and_discard(rules, 1, 8)
	_check(not rules.request(1, {"cmd": "power_peek", "target": 1, "slot": 0}), "a 9 cannot look at an own card")
	_secrets.clear()
	_check(rules.request(1, {"cmd": "power_peek", "target": 2, "slot": 1}), "a 9 looks at another seat's card")
	_check(_secrets.size() == 1 and int(_secrets[0]["to"]) == 1 and int(_secrets[0]["event"]["card"]) == rules._slots[2][1], "the looker alone learns it")
	# Jack: blind swap.
	_draw_and_discard(rules, 2, 10)
	var mine: int = rules._slots[2][0]
	var theirs: int = rules._slots[0][1]
	_check(not rules.request(2, {"cmd": "power_swap", "slot": 0, "target": 2, "target_slot": 1}), "no swap with oneself")
	_secrets.clear()
	_check(rules.request(2, {"cmd": "power_swap", "slot": 0, "target": 0, "target_slot": 1}), "a jack swaps two cards")
	_check(rules._slots[2][0] == theirs and rules._slots[0][1] == mine and _secrets.is_empty(), "the swap is blind")
	# Queen, power not used.
	_draw_and_discard(rules, 0, 11)
	_check(rules.request(0, {"cmd": "skip_power"}) and rules.current_seat == 1, "a power may be left unused")
	# A power card that is swapped in has no power.
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 7)
	rules.request(1, {"cmd": "draw"})
	rules.request(1, {"cmd": "swap", "slot": 0})
	_check(rules.step == CardGameRules.Step.CHOOSE and rules.current_seat == 2, "a swapped-in power card has no power")
	_check(_all_cards_once(rules), "all cards exist once after the powers")


func _test_take_discard() -> void:
	var rules: CardGameRules = _new_game(2)
	_play_to_turns(rules)
	_draw_and_discard(rules, 0, 1)        # the 2 of hearts lies on the discard pile
	_public.clear()
	_check(rules.request(1, {"cmd": "take_discard"}), "take the top of the discard pile")
	_check(String(_public[0]["type"]) == "take" and int(_public[0]["card"]) == 1, "everybody sees the taken card")
	_check(not rules.request(1, {"cmd": "discard"}), "a taken card cannot be put straight back")
	var old: int = rules._slots[1][3]
	_check(rules.request(1, {"cmd": "swap", "slot": 3}), "swap the taken card in")
	_check(rules._slots[1][3] == 1 and rules.discard_top() == old and rules.step == CardGameRules.Step.CHOOSE, "taken card lies in the row, no power")


## Deals fixed hands: one list of four cards per seat.
func _set_hands(rules: CardGameRules, hands: Array) -> void:
	var used: Dictionary[int, bool] = {}
	for hand: Array in hands:
		for card: int in hand:
			used[card] = true
	var rest: PackedInt32Array = PackedInt32Array()
	for card: int in CardDeck.full_deck():
		if not used.has(card):
			rest.append(card)
	for seat: int in range(hands.size()):
		for slot: int in range(4):
			rules._slots[seat][slot] = int(hands[seat][slot])
	rules._deck = rest
	rules._discard = PackedInt32Array()


func _play_round_with_call(rules: CardGameRules, caller: int) -> void:
	while rules.current_seat != caller:
		_draw_and_discard_plain(rules, rules.current_seat)
	rules.request(caller, {"cmd": "call"})
	while rules.phase == CardGameRules.Phase.PLAY:
		_draw_and_discard_plain(rules, rules.current_seat)
	for seat: int in range(rules.seat_count):
		for slot: int in range(4):
			rules.request(seat, {"cmd": "reveal", "slot": slot})


## A turn that changes nothing on the table: draw, discard, leave any power unused.
func _draw_and_discard_plain(rules: CardGameRules, seat: int) -> void:
	rules.request(seat, {"cmd": "draw"})
	rules.request(seat, {"cmd": "discard"})
	if rules.step == CardGameRules.Step.POWER:
		rules.request(seat, {"cmd": "skip_power"})


func _test_call_and_scoring() -> void:
	# Seat 1 calls with the lowest cards: no penalty.
	var rules: CardGameRules = _new_game(3)
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53], [4, 5, 6, 7]])     # 46, 2, 26
	rules.request(0, {"cmd": "draw"})
	rules.request(0, {"cmd": "discard"})
	if rules.step == CardGameRules.Step.POWER:
		rules.request(0, {"cmd": "skip_power"})
	_check(rules.request(1, {"cmd": "call"}), "call the round")
	_check(rules.caller == 1 and rules.current_seat == 2, "after the call the next seat plays")
	_check(not rules.request(2, {"cmd": "call"}), "a called round cannot be called again")
	_draw_and_discard_plain(rules, 2)
	_check(rules.phase == CardGameRules.Phase.PLAY and rules.current_seat == 0, "everybody else gets one more turn")
	_check(not rules.request(0, {"cmd": "reveal", "slot": 0}), "no turning cards over during play")
	_draw_and_discard_plain(rules, 0)
	_check(rules.phase == CardGameRules.Phase.REVEAL and rules.current_seat == -1, "the round ends before the caller plays again")
	_check(not rules.request(1, {"cmd": "draw"}), "no drawing after the round ended")
	_check(not rules.request(0, {"cmd": "write_score"}), "no score before the cards are turned over")
	_check(rules.revealed_card(1, 0) == CardDeck.NO_CARD, "cards stay hidden until turned over")
	for seat: int in range(3):
		for slot: int in range(4):
			rules.request(seat, {"cmd": "reveal", "slot": slot})
	_check(not rules.request(0, {"cmd": "reveal", "slot": 0}), "a card is turned over once")
	_check(rules.phase == CardGameRules.Phase.SCORE and rules.revealed_card(1, 2) == 52, "all cards face up")
	_check(rules.round_sums == PackedInt32Array([46, 2, 26]) and rules.round_scores == PackedInt32Array([46, 2, 26]),
			"the caller with the lowest sum gets no penalty")

	# The caller does not have the lowest sum: +10.
	rules = _new_game(3)
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53], [4, 5, 6, 7]])
	_play_round_with_call(rules, 2)
	_check(rules.round_scores == PackedInt32Array([46, 2, 36]), "a caller who is not the lowest gets 10 more")

	# A tie for the lowest sum does not punish the caller.
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[0, 1, 2, 3], [13, 14, 15, 16]])       # 10 and 10
	_play_round_with_call(rules, 0)
	_check(rules.round_scores == PackedInt32Array([10, 10]), "a tie costs the caller nothing")

	# House rule: red kings count 0.
	rules = _new_game(2, 7, {"red_king_value": 0})
	_play_to_turns(rules)
	_set_hands(rules, [[12, 25, 38, 51], [0, 1, 2, 3]])       # kings: hearts, diamonds, spades, clubs
	_play_round_with_call(rules, 1)
	_check(rules.round_sums[0] == 26, "red kings count 0 with the house rule")


func _test_score_and_game_end() -> void:
	var rules: CardGameRules = _new_game(2, 7, {"end_score": 60})
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53]])      # 46 and 2
	_play_round_with_call(rules, 1)
	_check(not rules.request(0, {"cmd": "collect"}), "no collecting before the score is written")
	_check(rules.request(1, {"cmd": "write_score"}), "write the score")
	_check(rules.totals == PackedInt32Array([46, 2]) and rules.history.size() == 1 and rules.phase == CardGameRules.Phase.ROUND_DONE, "totals after round 1")
	_check(not rules.request(1, {"cmd": "write_score"}), "the score is written once")
	_check(rules.request(0, {"cmd": "collect"}), "collect the cards")
	_check(rules.phase == CardGameRules.Phase.BOXED and rules.deck_count() == 54 and rules.round_number == 2 and rules.first_seat == 1,
			"the next round starts with the next seat")
	_play_to_turns(rules)
	_check(rules.current_seat == 1, "the new first seat is on turn")
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53]])
	_play_round_with_call(rules, 1)
	rules.request(0, {"cmd": "write_score"})
	_check(rules.totals == PackedInt32Array([92, 4]) and rules.phase == CardGameRules.Phase.GAME_OVER, "the game ends when a total passes the end score")
	_check(rules.winners == PackedInt32Array([1]), "the lowest total wins")
	_check(rules.request(0, {"cmd": "collect"}) and rules.totals == PackedInt32Array([0, 0]) and rules.round_number == 1, "collecting after the end starts a new game")
	# Exactly the end score does not end the game.
	rules = _new_game(2, 7, {"end_score": 46})
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53]])
	_play_round_with_call(rules, 1)
	rules.request(0, {"cmd": "write_score"})
	_check(rules.phase == CardGameRules.Phase.ROUND_DONE, "reaching the end score exactly is not passing it")


func _test_views_hide_cards() -> void:
	var rules: CardGameRules = _new_game(3)
	_play_to_turns(rules)
	rules.request(0, {"cmd": "draw"})
	var mine: Dictionary = rules.view_for(0)
	var theirs: Dictionary = rules.view_for(1)
	_check(int(mine["held"]) == rules._held and int(theirs["held"]) == CardDeck.NO_CARD and bool(theirs["holding"]),
			"only the drawer's view shows the drawn card")
	var leaked: bool = false
	for view: Dictionary in [mine, theirs]:
		for row: Array in view["table"]:
			for card: int in row:
				leaked = leaked or card != CardDeck.NO_CARD
	_check(not leaked, "no view shows a face-down card")
	_check(not JSON.stringify(theirs).contains("_slots"), "a view is plain data")
	rules.request(0, {"cmd": "discard"})
	if rules.step == CardGameRules.Step.POWER:
		rules.request(0, {"cmd": "skip_power"})
	rules.request(1, {"cmd": "take_discard"})
	_check(int(rules.view_for(2)["held"]) == rules._held, "a card taken from the discard pile is public")


func _test_reshuffle() -> void:
	var rules: CardGameRules = _new_game(2)
	_play_to_turns(rules)
	var guard: int = 0
	while rules.deck_count() > 0 and guard < 200:
		_draw_and_discard_plain(rules, rules.current_seat)
		guard += 1
	_check(rules.deck_count() == 0 and rules.discard_count() == 46, "the whole deck can be played through")
	var top: int = rules.discard_top()
	_public.clear()
	_check(rules.request(rules.current_seat, {"cmd": "draw"}), "drawing from an empty deck reshuffles the discard pile")
	_check(String(_public[0]["type"]) == "reshuffle" and rules.discard_top() == top and rules.discard_count() == 1 and rules.deck_count() == 44,
			"the top discard stays, the rest becomes the deck")
	_check(_all_cards_once(rules), "all cards exist once after the reshuffle")


## Whole games played by NPC brains only. The test does the hands-on parts (shuffle, deal, score, collect).
func _test_ai_games() -> Dictionary:
	var profiles: Array[Dictionary] = [
		{"call_at": 5, "max_unknown": 0, "take_below": 3, "min_gain": 2.0, "forget": 0.05, "patience": 6},
		{"call_at": 8, "max_unknown": 1, "take_below": 4, "min_gain": 1.0, "forget": 0.15},
		{"call_at": 10, "max_unknown": 1, "take_below": 5, "min_gain": 3.0, "forget": 0.3},
		{},
	]
	var games: int = 0
	var rounds: int = 0
	var turns: int = 0
	var refused: int = 0
	var stuck: int = 0
	var wrong_beliefs: int = 0
	var lost_cards: int = 0
	var counted: Dictionary[String, int] = {"penalties": 0}       # lambdas copy plain locals
	var wins: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
	for game: int in range(120):
		var seats: int = 2 + game % 3
		var rules: CardGameRules = CardGameRules.new(seats, 1000 + game)
		var brains: Array[CardGameAI] = []
		for seat: int in range(seats):
			brains.append(CardGameAI.new(seat, seats, 50 + game * 7 + seat, profiles[(seat + game) % profiles.size()], rules.config))
		rules.happened.connect(func(event: Dictionary) -> void:
			for brain: CardGameAI in brains:
				brain.observe(event)
			if String(event["type"]) == "round_result" and int(event["penalised"]) != -1:
				counted["penalties"] += 1)
		rules.secret.connect(func(to: int, event: Dictionary) -> void: brains[to].learn(event))
		var commands: int = 0
		var finished: bool = false
		while commands < 20000 and not finished:
			commands += 1
			match rules.phase:
				CardGameRules.Phase.BOXED:
					rules.request(0, {"cmd": "shuffle"})
				CardGameRules.Phase.DEAL:
					rules.request(0, {"cmd": "deal"})
				CardGameRules.Phase.SCORE:
					rules.request(0, {"cmd": "write_score"})
					rounds += 1
					turns += rules.turns_taken()
				CardGameRules.Phase.ROUND_DONE:
					rules.request(0, {"cmd": "collect"})
				CardGameRules.Phase.GAME_OVER:
					finished = true
					for winner: int in rules.winners:
						wins[winner] += 1
				_:
					var acted: bool = false
					for seat: int in range(seats):
						var command: Dictionary = brains[seat].next_command(rules.view_for(seat))
						if command.is_empty():
							continue
						acted = true
						if not rules.request(seat, command):
							refused += 1
							if refused < 4:
								_failures.append("NPC command refused: %s (%s)" % [JSON.stringify(command), rules.last_error])
						break
					if not acted:
						stuck += 1
						finished = true
			if not _all_cards_once(rules):
				lost_cards += 1
			for brain: CardGameAI in brains:
				for seat: int in range(seats):
					for slot: int in range(4):
						var belief: int = brain.believed(seat, slot)
						if belief != CardDeck.NO_CARD and belief != rules._slots[seat][slot]:
							wrong_beliefs += 1
		if rules.phase == CardGameRules.Phase.GAME_OVER:
			games += 1
	_check(games == 120, "all 120 NPC games reach the end (%d did)" % games)
	_check(refused == 0, "NPCs never send a command the rules refuse (%d refused)" % refused)
	_check(stuck == 0, "NPCs always know what to do (%d times stuck)" % stuck)
	_check(lost_cards == 0, "no card is lost or doubled during NPC games")
	_check(wrong_beliefs == 0, "what an NPC remembers is never wrong (%d wrong)" % wrong_beliefs)
	var per_round: float = float(turns) / float(maxi(rounds, 1))
	_check(per_round > 4.0 and per_round < 40.0, "a round takes a sensible number of turns (%.1f)" % per_round)
	return {"games": games, "rounds_per_game": snappedf(float(rounds) / 120.0, 0.1), "turns_per_round": snappedf(per_round, 0.1),
			"caller_penalty_share": snappedf(float(counted["penalties"]) / float(maxi(rounds, 1)), 0.01), "wins_by_seat": wins}
