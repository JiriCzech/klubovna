extends SceneTree
## Checks the card art files of the edition in play. No scene, no rendering:
##
##   godot --headless --path godot --script res://tests/card_art_test.gd
##
## Prints CARD_ART_OK <checks> or CARD_ART_FAIL with the failed checks; exit code 0 or 1.

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _init() -> void:
	var edition: CardEdition = CardEdition.load_edition()
	_check(edition != null, "the default edition loads")
	if edition != null:
		_check(edition.rank_names.size() == 14, "fourteen rank names")
		_check(edition.card_name(13 + 6) == "7" and edition.card_name(CardDeck.JOKER_B) == edition.rank_names[0],
				"card names come from the edition")
		_test_atlas(edition)
	if _failures.is_empty():
		print("CARD_ART_OK %d checks" % _checks)
	else:
		print("CARD_ART_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


## Every rank has its own picture: no face is the blank face, the back, or a copy of a face of another
## rank. The four cards of a rank look the same (the cards carry no suit marks), the two jokers differ.
## A face has the foil band of a power exactly when the rules give its card a power.
func _test_atlas(edition: CardEdition) -> void:
	var folder: String = "%s/%s" % [CardEdition.ROOT, edition.id]
	var atlas: Image = Image.load_from_file(ProjectSettings.globalize_path(folder.path_join("atlas.png")))
	var foil: Image = Image.load_from_file(ProjectSettings.globalize_path(folder.path_join("atlas_foil.png")))
	_check(atlas != null and foil != null and atlas.get_size() == foil.get_size(), "atlas and foil atlas have the same size")
	if atlas == null:
		return
	_check(atlas.get_width() % CardArt.COLUMNS == 0 and atlas.get_height() % CardArt.ROWS == 0, "the atlas divides into 8 x 7 cells")
	@warning_ignore("integer_division")
	var cell: Vector2i = Vector2i(atlas.get_width() / CardArt.COLUMNS, atlas.get_height() / CardArt.ROWS)
	var printed: Array[PackedByteArray] = []
	for index: int in range(CardArt.COLUMNS * CardArt.ROWS):
		@warning_ignore("integer_division")
		var region: Rect2i = Rect2i(Vector2i(index % CardArt.COLUMNS, index / CardArt.COLUMNS) * cell, cell)
		var piece: Image = atlas.get_region(region)
		piece.resize(40, 56, Image.INTERPOLATE_BILINEAR)
		piece.convert(Image.FORMAT_RGB8)
		printed.append(piece.get_data())
	for card: int in range(CardDeck.ID_COUNT):
		_check(_difference(printed[card], printed[CardArt.BLANK]) > 2.0, "face %d is not the blank face" % card)
		_check(_difference(printed[card], printed[CardArt.BACK]) > 2.0, "face %d is not the back" % card)
		for other: int in range(card):
			if CardDeck.is_joker(card) or CardDeck.rank(card) != CardDeck.rank(other):
				_check(_difference(printed[card], printed[other]) > 0.15, "faces %d and %d differ" % [card, other])
			else:
				_check(_difference(printed[card], printed[other]) < 0.05, "faces %d and %d (same rank) look the same" % [card, other])
	if foil == null:
		return
	# Inside the round left end of the band, before its word starts (cell of 320 x 448: x 32..42, y 394..410).
	@warning_ignore("integer_division")
	var spot: Rect2i = Rect2i(cell.x * 32 / 320, cell.y * 394 / 448, cell.x * 10 / 320, cell.y * 16 / 448)
	for card: int in range(CardDeck.ID_COUNT):
		@warning_ignore("integer_division")
		var corner: Vector2i = Vector2i(card % CardArt.COLUMNS, card / CardArt.COLUMNS) * cell
		var band: Image = foil.get_region(Rect2i(corner + spot.position, spot.size))
		band.convert(Image.FORMAT_RGB8)
		var data: PackedByteArray = band.get_data()
		var gold: int = 0
		for index: int in range(0, data.size(), 3):
			gold += int(data[index])
		@warning_ignore("integer_division")
		var cover: float = float(gold) / (255.0 * float(maxi(data.size() / 3, 1)))
		if CardDeck.power(card) == CardDeck.Power.NONE:
			_check(cover < 0.05, "face %d has no power, so no power band" % card)
		else:
			_check(cover > 0.9, "face %d has a power, so it carries the power band" % card)


## Mean difference per byte of two pictures of the same size (0..255).
func _difference(a: PackedByteArray, b: PackedByteArray) -> float:
	var total: int = 0
	for index: int in range(a.size()):
		total += absi(int(a[index]) - int(b[index]))
	return float(total) / float(maxi(a.size(), 1))
