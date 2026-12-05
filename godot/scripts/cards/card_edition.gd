class_name CardEdition
extends RefCounted
## One edition of the card game: a look on top of the same 54 cards. Plain data read from
## `res://assets/cards/<id>/edition.json`, with the textures that lie next to it.
##
## The files are made by `tools/build_cards.py --edition <id> --out godot/assets/cards/<id>`.

const ROOT: String = "res://assets/cards"
const DEFAULT_ID: String = "duha"

var id: String = ""
## Name of the edition, for example "Duhová".
var title: String = ""
## What the picture of a rank shows, by rank (0 = joker).
var rank_names: PackedStringArray = PackedStringArray()
var card_color: Color = Color.BLACK
var foil_color: Color = Color.WHITE
## All faces, the back and the blank face (see `CardArt`).
var atlas: Texture2D = null
## Same layout as `atlas`: red = gold foil, green = rainbow foil.
var foil: Texture2D = null
## Tiling normal map of the paper finish.
var linen: Texture2D = null
var box_cover: Texture2D = null
## The name on the sides of the box lid (optional).
var box_side: Texture2D = null
## Tiling picture of the paper of the score pad and the rules (optional).
var paper: Texture2D = null


## Reads an edition, or returns null (with an error) when its files are missing or broken.
static func load_edition(edition_id: String = DEFAULT_ID) -> CardEdition:
	var folder: String = "%s/%s" % [ROOT, edition_id]
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("edition.json")))
	if not parsed is Dictionary:
		push_error("CardEdition: %s/edition.json is missing or not valid JSON" % folder)
		return null
	var data: Dictionary = parsed
	var edition: CardEdition = CardEdition.new()
	edition.id = edition_id
	edition.title = String(data.get("name", edition_id))
	var ranks: Dictionary = data.get("ranks", {})
	edition.rank_names.append(String(data.get("joker", "žolík")))
	for rank: int in range(1, 14):
		edition.rank_names.append(String(ranks.get(str(rank), "")))
	edition.card_color = _color(data.get("card_color", []), Color.BLACK)
	edition.foil_color = _color(data.get("foil_color", []), Color.WHITE)
	edition.atlas = load(folder.path_join("atlas.png")) as Texture2D
	edition.foil = load(folder.path_join("atlas_foil.png")) as Texture2D
	edition.linen = load(folder.path_join("linen.png")) as Texture2D
	edition.box_cover = load(folder.path_join("box.png")) as Texture2D
	if ResourceLoader.exists(folder.path_join("box_side.png")):
		edition.box_side = load(folder.path_join("box_side.png")) as Texture2D
	if ResourceLoader.exists(folder.path_join("paper.png")):
		edition.paper = load(folder.path_join("paper.png")) as Texture2D
	if edition.atlas == null or edition.foil == null or edition.linen == null:
		push_error("CardEdition: edition '%s' is incomplete" % edition_id)
		return null
	return edition


## Czech name of a card for prompts: "7", "duha" for a joker. (The cards carry no suit marks.)
func card_name(card: int) -> String:
	if card < 0:
		return "karta"
	if CardDeck.is_joker(card):
		return rank_names[0]
	return str(CardDeck.rank(card))


static func _color(value: Variant, fallback: Color) -> Color:
	if value is Array and (value as Array).size() >= 3:
		var parts: Array = value
		return Color(float(parts[0]) / 255.0, float(parts[1]) / 255.0, float(parts[2]) / 255.0)
	return fallback
