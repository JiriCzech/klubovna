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
	_test_deck_runs_out()
	_test_swap_many()
	_test_failed_set_penalty()
	_test_storm_hand()
	_test_starter_and_totals()
	_test_all_face_up_at_reveal()
	_test_ai_sets()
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
	_check(deck.size() == 52 and CardDeck.CARD_COUNT == 52, "the deck has 52 cards")
	var total: int = 0
	var powers: Dictionary[int, int] = {}
	var of_rank: Dictionary[int, int] = {}
	for card: int in deck:
		total += CardDeck.value(card)
		powers[CardDeck.power(card)] = int(powers.get(CardDeck.power(card), 0)) + 1
		of_rank[CardDeck.rank(card)] = int(of_rank.get(CardDeck.rank(card), 0)) + 1
	_check(total == 338, "card values add up to 338 (%d)" % total)
	var four_each: bool = true
	for number: int in range(1, 13):
		four_each = four_each and int(of_rank.get(number, 0)) == 4
	_check(four_each, "four cards of every number 1 to 12")
	_check(int(of_rank.get(13, 0)) == 2 and int(of_rank.get(0, 0)) == 2, "two 13s and two 0s")
	_check(is_equal_approx(CardDeck.AVERAGE_VALUE, 338.0 / 52.0), "the average of an unseen card fits the deck")
	_check(powers[CardDeck.Power.PEEK_OWN] == 8 and powers[CardDeck.Power.PEEK_OTHER] == 8 and powers[CardDeck.Power.SWAP] == 8,
			"8 cards of each power")
	_check(CardDeck.value(12) == 13 and CardDeck.value(38) == 13 and CardDeck.value(52) == 0, "a card counts the number on it")
	_check(CardDeck.rank(0) == 1 and CardDeck.rank(51) == 13 and CardDeck.rank(52) == 0 and CardDeck.is_joker(53), "ranks")


func _test_setup_and_peek() -> void:
	var rules: CardGameRules = _new_game(4)
	_check(rules.phase == CardGameRules.Phase.BOXED and rules.deck_count() == 52, "a new game starts boxed")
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
	_check(rules.phase == CardGameRules.Phase.PEEK and rules.deck_count() == 35, "after the deal 35 cards stay in the deck")
	var first: Array[Dictionary] = _events_of("first_discard")
	_check(rules.discard_count() == 1 and first.size() == 1 and int(first[0]["card"]) == rules.discard_top(),
			"the top card of the deck starts the discard pile, face up")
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
	_check(rules.discard_count() == 1, "one card lies on the discard pile when the turns start")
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
	# A card that lies face up cannot be looked at.
	rules._revealed[0][2] = 1
	_draw_and_discard(rules, 0, 19)                                         # a 7
	_check(not rules.request(0, {"cmd": "power_peek", "target": 0, "slot": 2}), "a 7 cannot look at a card that lies face up")
	_check(rules.request(0, {"cmd": "power_peek", "target": 0, "slot": 0}), "it looks at a face-down card instead")
	rules._revealed[0][2] = 0
	_draw_and_discard_plain(rules, 1)
	_draw_and_discard_plain(rules, 2)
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
	_reveal_all(rules)


## Turns over every card that still lies face down.
func _reveal_all(rules: CardGameRules) -> void:
	for seat: int in range(rules.seat_count):
		for slot: int in range(rules.row_size(seat)):
			if not rules.is_revealed(seat, slot):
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
	_check(rules.round_sums == PackedInt32Array([46, 2, 26]) and rules.round_scores == PackedInt32Array([46, 0, 26]),
			"the caller with the lowest sum scores nothing (%s)" % str(rules.round_scores))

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
	_check(rules.round_scores == PackedInt32Array([0, 10]), "a caller tied for the lowest sum scores nothing (%s)" % str(rules.round_scores))


func _test_score_and_game_end() -> void:
	var rules: CardGameRules = _new_game(2, 7, {"end_score": 60})
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53]])      # 46 and 2
	_play_round_with_call(rules, 1)
	_check(not rules.request(0, {"cmd": "collect"}), "no collecting before the score is written")
	_check(rules.request(1, {"cmd": "write_score"}), "write the score")
	_check(rules.totals == PackedInt32Array([46, 0]) and rules.history.size() == 1 and rules.phase == CardGameRules.Phase.ROUND_DONE, "totals after round 1")
	_check(not rules.request(1, {"cmd": "write_score"}), "the score is written once")
	_check(rules.request(0, {"cmd": "collect"}), "collect the cards")
	_check(rules.phase == CardGameRules.Phase.BOXED and rules.deck_count() == 52 and rules.round_number == 2 and rules.first_seat == 1,
			"the next round is started by the seat with the lowest score")
	_play_to_turns(rules)
	_check(rules.current_seat == 1, "the new first seat is on turn")
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53]])
	_play_round_with_call(rules, 1)
	rules.request(0, {"cmd": "write_score"})
	_check(rules.totals == PackedInt32Array([92, 0]) and rules.phase == CardGameRules.Phase.GAME_OVER, "the game ends when a total passes the end score")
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


## The round ends at once after the turn in which the deck ran out: no new deck, no extra turns.
func _test_deck_runs_out() -> void:
	var rules: CardGameRules = _new_game(2)
	_play_to_turns(rules)
	var guard: int = 0
	while rules.deck_count() > 1 and guard < 200:
		_draw_and_discard_plain(rules, rules.current_seat)
		guard += 1
	_check(rules.deck_count() == 1 and rules.phase == CardGameRules.Phase.PLAY, "the deck can be played down to its last card")
	var last_seat: int = rules.current_seat
	_public.clear()
	_check(rules.request(last_seat, {"cmd": "draw"}) and rules.deck_count() == 0 and rules.phase == CardGameRules.Phase.PLAY,
			"the last card can be drawn and the turn goes on")
	rules.request(last_seat, {"cmd": "discard"})
	if rules.step == CardGameRules.Step.POWER:
		rules.request(last_seat, {"cmd": "skip_power"})
	var ended: Array[Dictionary] = _events_of("reveal_start")
	_check(rules.phase == CardGameRules.Phase.REVEAL and rules.current_seat == -1 and rules.deck_ran_out
			and ended.size() == 1 and bool(ended[0]["deck_out"]), "the round ends at once after the turn that emptied the deck")
	_check(rules.discard_count() == 44 and rules.deck_count() == 0 and _all_cards_once(rules), "the discard pile is not made into a new deck")
	_check(not rules.request(1 - last_seat, {"cmd": "draw"}), "nobody plays after the deck ran out")
	_reveal_all(rules)
	_check(rules.phase == CardGameRules.Phase.SCORE and rules.caller == -1 and rules.round_scores == rules.round_sums,
			"without a call every seat scores its sum")
	# A call that the empty deck overtakes: the round ends before everybody had the extra turn.
	rules = _new_game(3)
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53], [4, 5, 6, 7]])     # 46, 2, 26
	rules._deck.resize(1)
	rules.request(0, {"cmd": "call"})
	_draw_and_discard_plain(rules, 1)
	_check(rules.phase == CardGameRules.Phase.REVEAL, "the empty deck ends a called round before the last seat plays")
	_reveal_all(rules)
	_check(rules.round_scores == PackedInt32Array([56, 2, 26]), "the caller is still scored as the caller (%s)" % str(rules.round_scores))


func _events_of(kind: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event: Dictionary in _public:
		if String(event["type"]) == kind:
			out.append(event)
	return out


func _row(rules: CardGameRules, seat: int) -> Array:
	return Array(rules._slots[seat])


## Several cards for one, face-up cards from the discard pile, and scoring with rows of different length.
func _test_swap_many() -> void:
	var rules: CardGameRules = _new_game(3)
	_play_to_turns(rules)
	# Seat 0: two kings. Seat 1: 5 6 7 8. Seat 2: four 4s.
	_set_hands(rules, [[12, 38, 1, 2], [4, 5, 6, 7], [3, 16, 29, 42]])

	# 1. Equal set (drawn card): both kings go, the ace takes the first named place, the row is shorter.
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 0)       # ace of hearts
	rules.request(0, {"cmd": "draw"})
	_public.clear()
	_secrets.clear()
	_check(rules.request(0, {"cmd": "swap_many", "slots": [1, 0]}), "two equal cards for the held one")
	var shown: Array[Dictionary] = _events_of("set_shown")
	_check(shown.size() == 1 and shown[0]["cards"] == [38, 12] and shown[0]["slots"] == [1, 0], "the named cards are shown to everybody")
	_check(_events_of("set_matched").size() == 1 and _events_of("set_failed").is_empty(), "equal cards are a match")
	_check(rules.row_size(0) == 3 and _row(rules, 0) == [0, 1, 2], "the row is one card shorter and the held card lies in the first named place")
	_check(rules.discard_count() == 2 and rules._discard[0] == 38 and rules.discard_top() == 12, "the named cards lie on the discard pile")
	_check(not rules.is_revealed(0, 0) and rules.view_for(1)["table"][0] == [-1, -1, -1], "a card from the deck lies face down")
	_check(_secrets.size() == 1 and int(_secrets[0]["to"]) == 0 and int(_secrets[0]["event"]["slot"]) == 0 and int(_secrets[0]["event"]["card"]) == 0,
			"only the swapping seat is told where its new card lies")
	_check(rules.current_seat == 1 and rules.step == CardGameRules.Step.CHOOSE, "a set ends the turn")
	_check(_all_cards_once(rules), "all cards exist once after a set")

	# 2. Unequal set (card from the discard pile): the cards stay, the taken king joins the row face up.
	_check(rules.request(1, {"cmd": "take_discard"}), "take the king from the discard pile")
	_public.clear()
	_check(rules.request(1, {"cmd": "swap_many", "slots": [0, 1]}), "two unequal cards may be named")
	_check(_events_of("set_failed").size() == 1 and _events_of("set_matched").is_empty() and _events_of("set_shown").size() == 1,
			"unequal cards are no match, but they were shown")
	_check(_row(rules, 1) == [4, 5, 6, 7, 12], "the named cards stay and the held card is added at the end")
	_check(rules.is_revealed(1, 0) and rules.is_revealed(1, 1) and not rules.is_revealed(1, 2), "the named cards stay face up, the others face down")
	_check(not bool(_events_of("set_failed")[0]["penalty"]), "two wrong cards cost no penalty card")
	_check(rules.current_seat == 2 and rules.step == CardGameRules.Step.CHOOSE and rules.pending_power == CardDeck.Power.NONE,
			"a failed set ends the turn, no power")
	var everybody_sees: bool = true
	for seat: int in range(3):
		var row: Array = rules.view_for(seat)["table"][1]
		everybody_sees = everybody_sees and row.size() == 5 and int(row[4]) == 12 and int(row[0]) == 4 and int(row[2]) == CardDeck.NO_CARD
	_check(rules.is_revealed(1, 4) and everybody_sees, "a card from the discard pile lies face up in every seat's view")

	# 3. A whole row of equal cards: the row ends with one card, never fewer.
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 13)      # ace of diamonds
	rules.request(2, {"cmd": "draw"})
	_check(rules.request(2, {"cmd": "swap_many", "slots": [0, 1, 2, 3]}), "four equal cards for one")
	_check(_row(rules, 2) == [13] and rules.discard_top() == 42, "the row holds just the held card")

	# 4. A jack moves the face-up king to seat 0: it stays face up there.
	_draw_and_discard(rules, 0, 10)                                          # jack of hearts
	_check(rules.request(0, {"cmd": "power_swap", "slot": 0, "target": 1, "target_slot": 4}), "a jack swaps with the face-up card")
	_check(rules._slots[0][0] == 12 and rules.is_revealed(0, 0) and not rules.is_revealed(1, 4) and rules._slots[1][4] == 0,
			"the face-up card stays face up where it went, the other card lies face down")
	_check(int(rules.view_for(2)["table"][0][0]) == 12 and int(rules.view_for(2)["table"][1][4]) == CardDeck.NO_CARD,
			"views follow the face-up card")
	_draw_and_discard_plain(rules, 1)

	# 5. A row of one card cannot name two; nothing that is not in the row can be named.
	rules.request(2, {"cmd": "draw"})
	_check(not rules.request(2, {"cmd": "swap_many", "slots": [0]}), "a set needs at least two cards")
	_check(not rules.request(2, {"cmd": "swap_many", "slots": [0, 0]}), "a card cannot be named twice")
	_check(not rules.request(2, {"cmd": "swap_many", "slots": [0, 1]}), "a card that is not in the row cannot be named")
	_check(not rules.request(2, {"cmd": "swap_many", "slots": "0,1"}), "a set must be a list of cards")
	_check(not rules.request(0, {"cmd": "swap_many", "slots": [0, 1]}), "only the seat on turn may swap")
	rules.request(2, {"cmd": "discard"})
	if rules.step == CardGameRules.Step.POWER:
		rules.request(2, {"cmd": "skip_power"})
	_check(not rules.request(0, {"cmd": "swap_many", "slots": [1, 2]}), "no set without a card in hand")
	_check(_all_cards_once(rules), "all cards exist once after sets and powers")

	# 6. Scoring with rows of 3, 5 and 1 cards. Seat 0 (king, 2, 3 = 18) calls; seat 1 has 5 6 7 8 A = 27, seat 2 an ace = 1.
	_check(rules.row_size(0) == 3 and rules.row_size(1) == 5 and rules.row_size(2) == 1, "rows of different length")
	_check(rules.request(0, {"cmd": "call"}), "call with a shortened row")
	_draw_and_discard_plain(rules, 1)
	_draw_and_discard_plain(rules, 2)
	_check(rules.phase == CardGameRules.Phase.REVEAL, "the round ends with rows of different length")
	_check(not rules.request(0, {"cmd": "reveal", "slot": 0}), "a face-up card needs no turning over")
	_check(not rules.request(1, {"cmd": "reveal", "slot": 5}), "a slot past the end of a row cannot be turned over")
	_reveal_all(rules)
	_check(rules.phase == CardGameRules.Phase.SCORE and rules.round_sums == PackedInt32Array([18, 27, 1]),
			"every card of every row counts, whatever the row's length (%s)" % str(rules.round_sums))
	_check(rules.round_scores == PackedInt32Array([28, 27, 1]), "the caller's penalty works with rows of different length")
	rules.request(0, {"cmd": "write_score"})
	rules.request(0, {"cmd": "collect"})
	_play_to_turns(rules)
	_check(rules.row_size(0) == 4 and rules.row_size(1) == 4 and rules.row_size(2) == 4 and not rules.is_revealed(0, 0),
			"the next round starts with full face-down rows")


## A failed set of three or more cards: the cards stay face up, the new card and a penalty card join the row.
func _test_failed_set_penalty() -> void:
	var rules: CardGameRules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[0, 1, 2, 3], [4, 5, 6, 7]])
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 8)       # a 9
	rules.request(0, {"cmd": "draw"})
	var deck_before: int = rules.deck_count()
	var next_card: int = rules._deck[rules._deck.size() - 1]
	_public.clear()
	_secrets.clear()
	_check(rules.request(0, {"cmd": "swap_many", "slots": [0, 1, 2]}), "three unequal cards may be named")
	var failed: Array[Dictionary] = _events_of("set_failed")
	_check(failed.size() == 1 and bool(failed[0]["penalty"]) and int(failed[0]["slot"]) == 4, "a failed set of three brings a penalty card")
	_check(_row(rules, 0) == [0, 1, 2, 3, 8, next_card] and rules.deck_count() == deck_before - 1,
			"the new card and then the penalty card lie at the end of the row")
	_check(rules.is_revealed(0, 0) and rules.is_revealed(0, 1) and rules.is_revealed(0, 2) and not rules.is_revealed(0, 3)
			and not rules.is_revealed(0, 4) and not rules.is_revealed(0, 5), "the three named cards lie face up, the new cards face down")
	var told_penalty: bool = false
	for told: Dictionary in _secrets:
		told_penalty = told_penalty or int(told["event"].get("card", -1)) == next_card
	_check(not told_penalty and JSON.stringify(_public).find("\"card\":%d" % next_card) == -1, "nobody is told the penalty card")
	_check(rules.current_seat == 1 and _all_cards_once(rules), "the turn passes on and no card is lost")
	# An NPC that watched knows the row is two cards longer and knows nothing about the last one.
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[0, 1, 2, 3], [4, 5, 6, 7]])
	var watcher: CardGameAI = CardGameAI.new(1, 2, 3, {}, rules.config)
	rules.happened.connect(watcher.observe)
	rules.request(0, {"cmd": "draw"})
	rules.request(0, {"cmd": "swap_many", "slots": [0, 1, 2]})
	_check(watcher.known_row_size(0) == 6 and watcher.believed(0, 0) == 0 and watcher.believed(0, 5) == CardDeck.NO_CARD,
			"a watching NPC follows the longer row")
	# The last card of the deck in hand: a failed set of three brings no penalty card, as there is none
	# left, and the round ends after this turn (A1 F6).
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[0, 1, 2, 3], [4, 5, 6, 7]])
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 8)       # a 9, the only card left
	rules._discard = rules._deck.slice(0, rules._deck.size() - 1)
	rules._deck = rules._deck.slice(rules._deck.size() - 1)
	rules.request(0, {"cmd": "draw"})
	_public.clear()
	_check(rules.deck_count() == 0 and rules.request(0, {"cmd": "swap_many", "slots": [0, 1, 2]}),
			"three unequal cards may be named with the last card of the deck")
	failed = _events_of("set_failed")
	_check(failed.size() == 1 and not bool(failed[0]["penalty"]) and _row(rules, 0) == [0, 1, 2, 3, 8],
			"with the deck empty a failed set of three brings no penalty card (row %s)" % str(_row(rules, 0)))
	_check(rules.phase == CardGameRules.Phase.REVEAL and rules.deck_ran_out and _all_cards_once(rules),
			"the round ends after the failed set that came with the last card of the deck")


## Exactly two 12s and two 13s: nothing for that seat, 50 for everybody else, whoever called.
func _test_storm_hand() -> void:
	var storm: Array = [11, 24, 12, 38]          # 12, 12, 13, 13
	var rules: CardGameRules = _new_game(3)
	_play_to_turns(rules)
	_set_hands(rules, [storm, [0, 13, 52, 53], [4, 5, 6, 7]])
	_play_round_with_call(rules, 0)
	_check(rules.round_sums == PackedInt32Array([50, 2, 26]) and rules.round_scores == PackedInt32Array([0, 50, 50]) and rules.storm_seat == 0,
			"the storm hand called by its own seat: 0 and 50 for the others (%s)" % str(rules.round_scores))
	var result: Array[Dictionary] = _events_of("round_result")
	_check(result.size() == 1 and int(result[0]["storm"]) == 0 and int(result[0]["penalised"]) == -1, "the round result names the storm seat")
	rules = _new_game(3)
	_play_to_turns(rules)
	_set_hands(rules, [storm, [0, 13, 52, 53], [4, 5, 6, 7]])
	_play_round_with_call(rules, 1)
	_check(rules.round_scores == PackedInt32Array([0, 50, 50]), "the storm hand beats a caller with the lowest sum (%s)" % str(rules.round_scores))
	# One card more or one card fewer is no storm hand.
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [storm, [0, 13, 52, 53]])
	rules._slots[0].append(1)
	rules._revealed[0].append(0)
	rules._peeked[0].append(0)
	rules._deck.remove_at(rules._deck.find(1))
	_play_round_with_call(rules, 1)
	_check(rules.storm_seat == -1 and rules.round_scores == PackedInt32Array([52, 0]), "five cards are no storm hand (%s)" % str(rules.round_scores))
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[11, 24, 12, 37], [0, 13, 52, 53]])      # 12, 12, 13, 12
	_play_round_with_call(rules, 1)
	_check(rules.storm_seat == -1 and rules.round_scores == PackedInt32Array([49, 0]), "three 12s and a 13 are no storm hand (%s)" % str(rules.round_scores))


## Who starts the next round, the drop from 100 to 50, and a tie at the end of the game.
func _test_starter_and_totals() -> void:
	# Lowest score starts. Seats 1 and 2 tie for the lowest: the first of them after the old starter.
	var rules: CardGameRules = _new_game(3)
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 1, 14], [26, 39, 27, 40]])     # 46, 6, 6
	_play_round_with_call(rules, 0)
	rules.request(0, {"cmd": "write_score"})
	rules.request(0, {"cmd": "collect"})
	_check(rules.history[0] == PackedInt32Array([56, 6, 6]) and rules.first_seat == 1, "a tie for the lowest score: the nearer seat after the old starter starts")
	# Round 2 was started by seat 1. Seats 1 and 0 tie for the lowest: seat 0 comes first after seat 1 (1 → 2 → 0).
	_play_to_turns(rules)
	_set_hands(rules, [[0, 13, 1, 14], [26, 39, 27, 40], [9, 10, 11, 12]])     # 6, 6, 46
	_play_round_with_call(rules, 2)
	rules.request(0, {"cmd": "write_score"})
	rules.request(0, {"cmd": "collect"})
	_check(rules.first_seat == 0, "the old starter comes last among equal scores (first seat %d)" % rules.first_seat)

	# Exactly 100 drops to 50, once per seat in a game.
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53]])      # 46 and 2
	rules.totals = PackedInt32Array([54, 30])
	_play_round_with_call(rules, 1)
	_public.clear()
	rules.request(0, {"cmd": "write_score"})
	var written: Array[Dictionary] = _events_of("score_written")
	_check(rules.totals == PackedInt32Array([50, 30]) and rules.phase == CardGameRules.Phase.ROUND_DONE
			and written.size() == 1 and written[0]["dropped"] == PackedInt32Array([0]), "a total of exactly 100 drops to 50 (%s)" % str(rules.totals))
	rules.request(0, {"cmd": "collect"})
	_play_to_turns(rules)
	_set_hands(rules, [[9, 10, 11, 12], [0, 13, 52, 53]])
	rules.totals = PackedInt32Array([54, 30])
	_play_round_with_call(rules, 1)
	rules.request(0, {"cmd": "write_score"})
	_check(rules.totals == PackedInt32Array([100, 30]) and rules.phase == CardGameRules.Phase.ROUND_DONE,
			"the second time the total stays at 100, and 100 does not end the game (%s)" % str(rules.totals))

	# Equal totals at the end: the lower score of the last round wins.
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[4, 5, 6, 7], [9, 10, 11, 12]])         # 26 and 46; seat 1 calls and pays 10
	rules.totals = PackedInt32Array([90, 60])
	_play_round_with_call(rules, 1)
	rules.request(0, {"cmd": "write_score"})
	_check(rules.totals == PackedInt32Array([116, 116]) and rules.phase == CardGameRules.Phase.GAME_OVER and rules.winners == PackedInt32Array([0]),
			"equal totals: the lower score of the last round wins (%s)" % str(rules.winners))
	rules.request(0, {"cmd": "collect"})
	rules._dropped.fill(1)
	rules.request(0, {"cmd": "shuffle"})
	_check(rules.totals == PackedInt32Array([0, 0]), "a new game starts from nothing")

	# Equal totals and equal scores in the last round: both win (A1 F7, the user: "Ano, oba").
	rules = _new_game(3)
	_play_to_turns(rules)
	_set_hands(rules, [[4, 5, 6, 7], [17, 18, 19, 20], [9, 10, 11, 12]])     # 26, 26, 46; seat 2 calls and pays 10
	rules.totals = PackedInt32Array([10, 10, 90])
	_play_round_with_call(rules, 2)
	_public.clear()
	rules.request(0, {"cmd": "write_score"})
	var over: Array[Dictionary] = _events_of("game_over")
	_check(rules.totals == PackedInt32Array([36, 36, 146]) and rules.phase == CardGameRules.Phase.GAME_OVER
			and rules.winners == PackedInt32Array([0, 1]) and over.size() == 1 and over[0]["winners"] == PackedInt32Array([0, 1]),
			"equal totals and equal last rounds: both win (totals %s, winners %s)" % [str(rules.totals), str(rules.winners)])


func _test_all_face_up_at_reveal() -> void:
	var rules: CardGameRules = _new_game(2)
	_play_to_turns(rules)
	for seat: int in range(2):
		rules._revealed[seat].fill(1)
	rules.request(0, {"cmd": "call"})
	_draw_and_discard_plain(rules, 1)
	_check(rules.phase == CardGameRules.Phase.SCORE, "with every card already face up the round is scored at once")


## The NPC brain uses a set only when it knows two or more equal own cards and the trade pays.
func _test_ai_sets() -> void:
	var rules: CardGameRules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[12, 38, 1, 2], [4, 5, 6, 7]])
	var brain: CardGameAI = CardGameAI.new(0, 2, 3, {}, rules.config)
	rules.happened.connect(brain.observe)
	rules.secret.connect(func(to: int, event: Dictionary) -> void:
		if to == 0:
			brain.learn(event))
	brain.learn({"type": "peek", "owner": 0, "slot": 0, "card": 12})
	brain.learn({"type": "peek", "owner": 0, "slot": 1, "card": 38})
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 0)
	rules.request(0, {"cmd": "draw"})
	var command: Dictionary = brain.next_command(rules.view_for(0))
	_check(String(command.get("cmd", "")) == "swap_many" and (command["slots"] as Array).size() == 2 and (command["slots"] as Array).has(0)
			and (command["slots"] as Array).has(1), "an NPC that knows two kings trades them for an ace (%s)" % JSON.stringify(command))
	rules.request(0, command)
	_check(rules._slots[0] == PackedInt32Array([0, 1, 2]) and brain.known_row_size(0) == 3 and brain.believed(0, 0) == 0
			and brain.believed(0, 1) == CardDeck.NO_CARD and brain.believed(0, 2) == CardDeck.NO_CARD,
			"the NPC's memory follows its shorter row")

	# Only one king known: no guessing.
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[12, 38, 1, 2], [4, 5, 6, 7]])
	brain = CardGameAI.new(0, 2, 3, {}, rules.config)
	brain.learn({"type": "peek", "owner": 0, "slot": 0, "card": 12})
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 0)
	rules.request(0, {"cmd": "draw"})
	brain.learn({"type": "draw", "seat": 0, "card": 0})
	command = brain.next_command(rules.view_for(0))
	_check(String(command.get("cmd", "")) == "swap", "an NPC that knows only one king does not guess a set (%s)" % JSON.stringify(command))

	# Two jokers are equal but worth nothing: trading them for an ace would not lower the total.
	rules = _new_game(2)
	_play_to_turns(rules)
	_set_hands(rules, [[52, 53, 1, 2], [4, 5, 6, 7]])
	brain = CardGameAI.new(0, 2, 3, {}, rules.config)
	brain.learn({"type": "peek", "owner": 0, "slot": 0, "card": 52})
	brain.learn({"type": "peek", "owner": 0, "slot": 1, "card": 53})
	rules._deck[rules._deck.size() - 1] = _move_card_to_top(rules, 0)
	rules.request(0, {"cmd": "draw"})
	brain.learn({"type": "draw", "seat": 0, "card": 0})
	command = brain.next_command(rules.view_for(0))
	_check(String(command.get("cmd", "")) != "swap_many", "an NPC does not make a set that raises its total (%s)" % JSON.stringify(command))

	# A face-up card counts as known: an NPC sees another seat's face-up card without being told.
	rules = _new_game(2)
	_play_to_turns(rules)
	_draw_and_discard(rules, 0, 1)                  # the 2 of hearts lies on the discard pile
	rules.request(1, {"cmd": "take_discard"})
	rules.request(1, {"cmd": "swap", "slot": 2})
	_draw_and_discard(rules, 0, 6)                   # a 7: seat 0 looks at an own card
	rules.request(0, {"cmd": "power_peek", "target": 0, "slot": 3})
	var npc0: CardGameAI = CardGameAI.new(0, 2, 4, {}, rules.config)      # joins late, saw nothing
	npc0.next_command(rules.view_for(0))
	_check(npc0.believed(1, 2) == 1, "an NPC knows a face-up card it never saw being placed")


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
	var counted: Dictionary[String, int] = {"penalties": 0, "sets": 0, "failed_sets": 0, "takes": 0}       # lambdas copy plain locals
	var short_rows: int = 0
	var row_mismatch: int = 0
	var longest_row: int = 0
	var shortest_row: int = 99
	var wins: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
	# Seats 2 and 3 sit only at the bigger tables, so wins by seat alone are no measure of strength.
	var played: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
	var wins_by_size: Dictionary = {2: [0, 0], 3: [0, 0, 0], 4: [0, 0, 0, 0]}
	for game: int in range(120):
		var seats: int = 2 + game % 3
		var rules: CardGameRules = CardGameRules.new(seats, 1000 + game)
		var brains: Array[CardGameAI] = []
		for seat: int in range(seats):
			brains.append(CardGameAI.new(seat, seats, 50 + game * 7 + seat, profiles[(seat + game) % profiles.size()], rules.config))
			played[seat] += 1
		rules.happened.connect(func(event: Dictionary) -> void:
			for brain: CardGameAI in brains:
				brain.observe(event)
			var kind: String = String(event["type"])
			if kind == "round_result" and int(event["penalised"]) != -1:
				counted["penalties"] += 1
			if kind == "set_matched":
				counted["sets"] += 1
			if kind == "set_failed":
				counted["failed_sets"] += 1
			if kind == "swap" and bool(event["from_discard"]):
				counted["takes"] += 1)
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
						wins_by_size[seats][winner] += 1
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
			for seat: int in range(seats):
				if rules.phase != CardGameRules.Phase.BOXED and rules.phase != CardGameRules.Phase.DEAL:
					short_rows += int(rules.row_size(seat) < 1)
					longest_row = maxi(longest_row, rules.row_size(seat))
					shortest_row = mini(shortest_row, rules.row_size(seat))
			for brain: CardGameAI in brains:
				for seat: int in range(seats):
					if brain.known_row_size(seat) != rules.row_size(seat):
						row_mismatch += 1
						continue
					for slot: int in range(rules.row_size(seat)):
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
	_check(short_rows == 0, "no row ever has fewer than one card (%d times)" % short_rows)
	_check(row_mismatch == 0, "every NPC knows how long every row is (%d wrong)" % row_mismatch)
	_check(counted["sets"] > 0, "NPCs do trade several equal cards (%d sets)" % counted["sets"])
	_check(counted["failed_sets"] == 0, "an NPC never names cards it is not sure are equal (%d failed sets)" % counted["failed_sets"])
	return {"games": games, "rounds_per_game": snappedf(float(rounds) / 120.0, 0.1), "turns_per_round": snappedf(per_round, 0.1),
			"caller_penalty_share": snappedf(float(counted["penalties"]) / float(maxi(rounds, 1)), 0.01), "wins_by_seat": wins,
			"games_by_seat": played, "wins_by_size": wins_by_size,
			"sets": counted["sets"], "takes_from_discard": counted["takes"], "shortest_row": shortest_row, "longest_row": longest_row}
