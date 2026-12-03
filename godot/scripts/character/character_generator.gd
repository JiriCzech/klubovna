class_name CharacterGenerator
extends RefCounted
## Makes a CharacterAppearance from a seed: the same seed always gives the same character.
## Used by the creator's "Náhodně" button and for NPCs. Works on plain data only, so an authority
## (the local game now, a host later) can generate a character and send it as a dictionary.

const NAMES: Array[String] = [
	"Kuba", "Bára", "Vojta", "Majda", "Ondra", "Eliška", "Štěpán", "Týna", "Matěj", "Anežka", "Honza", "Klárka",
	"Šimon", "Verča", "Dan", "Zuzka",
]

const HAT_CHANCE: float = 0.40
const GLASSES_CHANCE: float = 0.30


## Garment slot -> the appearance property that holds its part id.
const OUTFIT_SLOTS: Dictionary[String, StringName] = {
	"top": &"hoodie_id", "bottoms": &"bottoms_id", "shoes": &"shoes_id",
}


static func random_appearance(seed_value: int, catalog: CharacterCatalog) -> CharacterAppearance:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var look: CharacterAppearance = CharacterAppearance.new()
	look.display_name = NAMES[rng.randi_range(0, NAMES.size() - 1)]

	look.body_type = _pick_id(rng, catalog.axis_options("body"))
	look.head_shape = _pick_id(rng, catalog.axis_options("head"))
	look.face_id = _pick_id(rng, catalog.axis_options("face"))

	look.hair_id = _pick_id(rng, catalog.part_options("hair"))
	look.hat_id = _pick_optional(rng, catalog, "hat", HAT_CHANCE)
	look.glasses_id = _pick_optional(rng, catalog, "glasses", GLASSES_CHANCE)

	look.skin_color = _pick_color(rng, CharacterPalettes.SKIN)
	look.hair_color = _pick_color(rng, CharacterPalettes.HAIR)
	look.hoodie_color = _pick_color(rng, CharacterPalettes.CLOTH)
	look.hoodie_accent_color = _pick_color(rng, CharacterPalettes.CLOTH)
	look.pants_color = _pick_color(rng, CharacterPalettes.CLOTH)
	look.shoe_primary_color = _pick_color(rng, CharacterPalettes.CLOTH)
	look.shoe_sole_color = _pick_color(rng, CharacterPalettes.SOLE)
	look.hat_color_primary = _pick_color(rng, CharacterPalettes.CLOTH)
	look.hat_color_secondary = _pick_color(rng, CharacterPalettes.CLOTH)
	look.glasses_color = _pick_color(rng, CharacterPalettes.FRAME)
	# Garments are drawn last, so the choices above stay what they were before the wardrobe grew.
	look.hoodie_id = _pick_id(rng, catalog.part_options("top"))
	look.bottoms_id = _pick_id(rng, catalog.part_options("bottoms"))
	look.shoes_id = _pick_id(rng, catalog.part_options("shoes"))
	return look


## Dresses a group so that it does not look like a uniform: within one slot nobody repeats a piece until
## every piece is worn, and the piece `avoid` wears (the player) is handed out last.
static func spread_outfits(
	looks: Array[CharacterAppearance], avoid: CharacterAppearance, catalog: CharacterCatalog, seed_value: int
) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for slot_id: String in OUTFIT_SLOTS:
		var ids: Array[String] = []
		for option: Dictionary in catalog.part_options(slot_id):
			ids.append(String(option["id"]))
		if ids.is_empty():
			continue
		# Shuffled with our own generator: Array.shuffle() uses the global one and would not repeat.
		for last: int in range(ids.size() - 1, 0, -1):
			var other: int = rng.randi_range(0, last)
			var kept: String = ids[last]
			ids[last] = ids[other]
			ids[other] = kept
		var property: StringName = OUTFIT_SLOTS[slot_id]
		var avoided: String = String(avoid.get(property)) if avoid != null else ""
		if ids.has(avoided):
			ids.erase(avoided)
			ids.append(avoided)
		for index: int in looks.size():
			looks[index].set(property, ids[index % ids.size()])


static func _pick_id(rng: RandomNumberGenerator, options: Array[Dictionary]) -> String:
	if options.is_empty():
		return CharacterCatalog.HERO_ID
	return String(options[rng.randi_range(0, options.size() - 1)]["id"])


## An optional slot (hat, glasses): its "none" part unless the dice say otherwise.
static func _pick_optional(rng: RandomNumberGenerator, catalog: CharacterCatalog, slot_id: String, chance: float) -> String:
	var options: Array[Dictionary] = catalog.part_options(slot_id)
	var none_id: String = catalog.slot_none_id(slot_id)
	var real: Array[Dictionary] = options.filter(func(option: Dictionary) -> bool: return String(option["id"]) != none_id)
	# The dice are rolled even when nothing is picked, so adding a part does not reshuffle every later choice.
	var wears: bool = rng.randf() < chance
	var pick: String = _pick_id(rng, real) if not real.is_empty() else none_id
	return pick if wears else none_id


static func _pick_color(rng: RandomNumberGenerator, palette: Array[Color]) -> Color:
	return palette[rng.randi_range(0, palette.size() - 1)]
