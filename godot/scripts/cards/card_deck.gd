class_name CardDeck
extends RefCounted
## The cards of the clubhouse card game Šlus: four suits of thirteen cards plus 2 jokers, as plain numbers.
##
## Card id 0..51: suit = id / 13 (0..3), rank = id % 13 + 1 (the number on the card, 1..13).
## Ids 52 and 53 are the jokers (0). -1 means "no card" or "a card whose face is not known".
## How the cards look and what the suits are called belongs to the edition (`CardEdition`).

## Name of the game, shown on the box, the rules sheet and the score pad.
const GAME_NAME: String = "Šlus"

const CARD_COUNT: int = 54
const NO_CARD: int = -1
const JOKER_A: int = 52
const JOKER_B: int = 53

const SUIT_COUNT: int = 4
const NO_SUIT: int = -1
enum Power { NONE, PEEK_OWN, PEEK_OTHER, SWAP }

## Average value of a card nobody has seen (all 54 cards, base values).
const AVERAGE_VALUE: float = 6.74


static func is_joker(card: int) -> bool:
	return card >= JOKER_A


## 1..13, or 0 for a joker.
static func rank(card: int) -> int:
	return 0 if is_joker(card) else card % 13 + 1


## 0..3, or NO_SUIT for a joker.
static func suit(card: int) -> int:
	@warning_ignore("integer_division")
	return NO_SUIT if is_joker(card) else card / 13


## The "red" half of the deck for the house rule below: the first two suits and the first joker.
static func is_red(card: int) -> bool:
	return card == JOKER_A or (not is_joker(card) and suit(card) <= 1)


## Points a card counts at the end of a round. `red_king_value` is the house rule for the 13s of the
## first two suits (13 = no special rule).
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


## All 54 card ids in order.
static func full_deck() -> PackedInt32Array:
	var cards: PackedInt32Array = PackedInt32Array()
	for card: int in range(CARD_COUNT):
		cards.append(card)
	return cards
