class_name CardDeck
extends RefCounted
## The cards of the clubhouse card game Šlus as plain numbers. The deck has 52 cards: four of every
## number 1..12, two 13s and two 0s.
##
## Card id 0..51: suit = id / 13 (0..3), rank = id % 13 + 1 (the number on the card, 1..13).
## Ids 52 and 53 are the two 0s (the jokers). -1 means "no card" or "a card whose face is not known".
## Two of the four 13s (`LEFT_OUT`) have an id and a picture but are not in the deck.
## How the cards look belongs to the edition (`CardEdition`).

## Name of the game, shown on the box, the rules sheet and the score pad.
const GAME_NAME: String = "Šlus"

## Cards in the deck.
const CARD_COUNT: int = 52
## Card ids (one picture in the atlas each); ids in `LEFT_OUT` are not in the deck.
const ID_COUNT: int = 54
const LEFT_OUT: PackedInt32Array = [25, 51]
const NO_CARD: int = -1
const JOKER_A: int = 52
const JOKER_B: int = 53

const SUIT_COUNT: int = 4
const NO_SUIT: int = -1
enum Power { NONE, PEEK_OWN, PEEK_OTHER, SWAP }

## Average value of a card nobody has seen (338 points in 52 cards).
const AVERAGE_VALUE: float = 6.5


static func is_joker(card: int) -> bool:
	return card >= JOKER_A


## 1..13, or 0 for a joker.
static func rank(card: int) -> int:
	return 0 if is_joker(card) else card % 13 + 1


## 0..3, or NO_SUIT for a joker.
static func suit(card: int) -> int:
	@warning_ignore("integer_division")
	return NO_SUIT if is_joker(card) else card / 13


## Points a card counts at the end of a round: the number on it.
static func value(card: int) -> int:
	return rank(card)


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


## The 52 cards of the deck in order.
static func full_deck() -> PackedInt32Array:
	var cards: PackedInt32Array = PackedInt32Array()
	for card: int in range(ID_COUNT):
		if not LEFT_OUT.has(card):
			cards.append(card)
	return cards
