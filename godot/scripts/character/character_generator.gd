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
	return look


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
