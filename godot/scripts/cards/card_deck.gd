class_name CardDeck
extends RefCounted
## The cards of the clubhouse card game: a standard deck of 52 cards plus 2 jokers, as plain numbers.
##
## Card id 0..51: suit = id / 13, rank = id % 13 + 1 (1 = ace, 11 = jack, 12 = queen, 13 = king).
## Ids 52 and 53 are the jokers. -1 means "no card" or "a card whose face is not known".

## Working name of the game, shown on the box, the rules sheet and the score pad.
const GAME_NAME: String = "Mrk"

const CARD_COUNT: int = 54
const NO_CARD: int = -1
const JOKER_A: int = 52
const JOKER_B: int = 53

enum Suit { HEARTS = 0, DIAMONDS = 1, SPADES = 2, CLUBS = 3, NONE = -1 }
enum Power { NONE, PEEK_OWN, PEEK_OTHER, SWAP }

const RANK_LABELS: PackedStringArray = ["", "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
const RANK_NAMES: PackedStringArray = ["", "eso", "2", "3", "4", "5", "6", "7", "8", "9", "10", "kluk", "dáma", "král"]
const SUIT_NAMES: PackedStringArray = ["srdce", "káry", "piky", "kříže"]

## Average value of a card nobody has seen (all 54 cards, base values).
const AVERAGE_VALUE: float = 6.74


static func is_joker(card: int) -> bool:
	return card >= JOKER_A


## 1..13, or 0 for a joker.
static func rank(card: int) -> int:
	return 0 if is_joker(card) else card % 13 + 1


static func suit(card: int) -> Suit:
	@warning_ignore("integer_division")
	return Suit.NONE if is_joker(card) else (card / 13) as Suit


static func is_red(card: int) -> bool:
	@warning_ignore("integer_division")
	return card == JOKER_A or (not is_joker(card) and card / 13 <= Suit.DIAMONDS)


## Points a card counts at the end of a round. `red_king_value` is the house rule for red kings
## (13 = no special rule).
static func value(card: int, red_king_value: int = 13) -> int:
	var card_rank: int = rank(card)
	if card_rank == 13 and is_red(card):
		return red_king_value
	return card_rank


## What a card lets its player do when it is drawn from the deck and discarded straight away.
static func power(card: int) -> Power:
	match rank(card):
		7, 8:
			return Power.PEEK_OWN
		9, 10:
			return Power.PEEK_OTHER
		11, 12:
			return Power.SWAP
	return Power.NONE


## Short label for the card face: "A", "7", "K", "★" for a joker.
static func rank_label(card: int) -> String:
	return "★" if is_joker(card) else RANK_LABELS[rank(card)]


## Czech name for prompts: "7 (srdce)", "král (piky)", "žolík".
static func card_name(card: int) -> String:
	if card < 0:
		return "karta"
	if is_joker(card):
		return "žolík"
	@warning_ignore("integer_division")
	return "%s (%s)" % [RANK_NAMES[rank(card)], SUIT_NAMES[card / 13]]


## All 54 card ids in order.
static func full_deck() -> PackedInt32Array:
	var cards: PackedInt32Array = PackedInt32Array()
	for card: int in range(CARD_COUNT):
		cards.append(card)
	return cards
