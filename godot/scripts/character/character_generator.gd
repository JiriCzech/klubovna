class_name CharacterGenerator
extends RefCounted
## Makes a CharacterAppearance from a seed: the same seed always gives the same character.
## Used by the creator's "Náhodně" button and for NPCs. Works on plain data only, so an authority
## (the local game now, a host later) can generate a character and send it as a dictionary.
##
## The name comes first and brings the sex: the body is drawn among that sex's builds, and a woman gets eyelashes
## with calm brows (`CharacterBody.apply_face`). The age (AGE_WEIGHTS, or one of `ages`) comes from a second
## generator of its own, so every draw of the main one keeps its place: a seed keeps its head, face, colours and
## garments from before the ages. Seniors (60 and 80) take the name of their generation at the same place in
## SENIOR_NAMES. Hairstyle, hair colour and glasses are weighted by sex and age.

const NAMES: Array[String] = [
	"Kuba", "Bára", "Vojta", "Majda", "Ondra", "Eliška", "Štěpán", "Týna", "Matěj", "Anežka", "Honza", "Klárka",
	"Šimon", "Verča", "Dan", "Zuzka",
]
const FEMALE_NAMES: Array[String] = ["Bára", "Majda", "Eliška", "Týna", "Anežka", "Klárka", "Verča", "Zuzka"]
## Names for 60 and 80, by sex; a senior takes the one at the place of their name among NAMES of that sex.
const SENIOR_NAMES: Dictionary[String, Array] = {
	CharacterBody.FEMALE: ["Jiřina", "Věra", "Jarmila", "Hana", "Libuše", "Marie", "Zdena", "Božena"],
	CharacterBody.MALE: ["Jaroslav", "Miroslav", "Zdeněk", "Karel", "Josef", "Václav", "Jiří", "Ladislav"],
}
const SENIOR_AGE: int = 60

## One weight per age of CharacterAge.STEPS (15, 25, 40, 60, 80).
const AGE_WEIGHTS: Array[float] = [0.20, 0.35, 0.20, 0.15, 0.10]
const HAT_CHANCE: float = 0.40
## Chance of glasses per age of CharacterAge.STEPS.
const GLASSES_CHANCE: Array[float] = [0.20, 0.25, 0.35, 0.55, 0.65]
## Hairstyle weights by sex, one per age of CharacterAge.STEPS. A style missing here weighs 1 at every age.
const HAIR_WEIGHTS: Dictionary[String, Dictionary] = {
	CharacterBody.MALE: {
		"bald": [0.2, 0.3, 1.0, 1.6, 2.0],
		"hair_short": [3.0, 3.0, 3.0, 2.0, 1.5],
		"hair_fringe": [3.0, 2.5, 1.2, 0.4, 0.2],
		"hair_curly": [2.0, 2.0, 1.5, 0.6, 0.3],
		"hair_bob": [0.3, 0.3, 0.2, 0.0, 0.0],
		"hair_ponytail": [0.3, 0.4, 0.3, 0.1, 0.0],
		"hair_bun": [0.2, 0.3, 0.2, 0.0, 0.0],
		"hair_receding": [0.0, 0.2, 2.0, 2.5, 2.0],
		"hair_horseshoe": [0.0, 0.0, 0.4, 2.0, 3.0],
	},
	CharacterBody.FEMALE: {
		"bald": [0.0, 0.0, 0.0, 0.0, 0.0],
		"hair_short": [0.8, 1.0, 1.5, 2.5, 3.0],
		"hair_fringe": [1.5, 1.2, 1.0, 0.5, 0.3],
		"hair_curly": [2.0, 2.0, 2.0, 2.5, 3.0],
		"hair_bob": [3.0, 3.0, 3.0, 3.0, 2.0],
		"hair_ponytail": [3.0, 3.0, 2.0, 0.8, 0.3],
		"hair_bun": [2.0, 2.0, 2.5, 3.0, 3.0],
		"hair_receding": [0.0, 0.0, 0.0, 0.0, 0.0],
		"hair_horseshoe": [0.0, 0.0, 0.0, 0.0, 0.0],
	},
}
## Hair colour weights per age, one per colour of CharacterPalettes.HAIR (natural shades, grey, blue, pink, light
## grey, white): no grey before 40, mostly grey at 60 and white at 80. Another palette size draws evenly.
const HAIR_COLOR_WEIGHTS: Dictionary[int, Array] = {
	15: [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.4, 0.4, 0.0, 0.0],
	25: [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.25, 0.25, 0.0, 0.0],
	40: [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.1, 0.1, 0.3, 0.0],
	60: [0.3, 0.3, 0.3, 0.3, 0.3, 0.3, 0.3, 2.0, 0.0, 0.0, 2.5, 1.0],
	80: [0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 1.0, 0.0, 0.0, 2.0, 4.0],
}
## Seeds the age's own generator from the character's seed.
const AGE_SALT: int = 0x2545F4914F6CDD1D
## The catalog's body order before E7, when one draw over it picked the body. The build is read through it, so
## every seed keeps its build (Verča stays slim, Týna stocky); each build has two of the six places.
const LEGACY_BODIES: Array[String] = ["hero", "female", "female_slim", "female_stocky", "slim", "stocky"]


## Garment slot -> the appearance property that holds its part id.
const OUTFIT_SLOTS: Dictionary[String, StringName] = {
	"top": &"hoodie_id", "bottoms": &"bottoms_id", "shoes": &"shoes_id",
}


## The character of `seed_value`; `ages` limits the age to those steps (the friends at the table stay 25).
static func random_appearance(seed_value: int, catalog: CharacterCatalog, ages: Array[int] = []) -> CharacterAppearance:
	var age_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	age_rng.seed = seed_value ^ AGE_SALT
	var age: int = _pick_age(age_rng, ages)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var look: CharacterAppearance = CharacterAppearance.new()
	look.age = age
	var name_index: int = rng.randi_range(0, NAMES.size() - 1)
	var sex: String = sex_of_name(NAMES[name_index])
	look.display_name = _name_for(name_index, sex, age)

	var build: String = CharacterBody.build_of(LEGACY_BODIES[rng.randi_range(0, LEGACY_BODIES.size() - 1)])
	look.body_type = CharacterBody.body_id(sex, build)
	CharacterBody.apply_face(look, sex)
	look.head_shape = _pick_id(rng, catalog.axis_options("head"))
	look.face_id = _pick_id(rng, catalog.axis_options("face"))

	look.hair_id = _pick_hair(rng, catalog, sex, age)
	look.hat_id = _pick_optional(rng, catalog, "hat", HAT_CHANCE)
	look.glasses_id = _pick_optional(rng, catalog, "glasses", GLASSES_CHANCE[_age_index(age)])

	look.skin_color = _pick_color(rng, CharacterPalettes.SKIN)
	look.hair_color = _pick_hair_color(rng, age)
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


## The sex a name belongs to (CharacterBody.FEMALE or MALE), for NAMES and SENIOR_NAMES.
static func sex_of_name(display_name: String) -> String:
	if FEMALE_NAMES.has(display_name) or (SENIOR_NAMES[CharacterBody.FEMALE] as Array).has(display_name):
		return CharacterBody.FEMALE
	return CharacterBody.MALE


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


static func _pick_age(rng: RandomNumberGenerator, ages: Array[int]) -> int:
	if not ages.is_empty():
		return CharacterAge.snap(ages[rng.randi_range(0, ages.size() - 1)])
	var weights: Array[float] = []
	weights.assign(AGE_WEIGHTS)
	return CharacterAge.STEPS[_pick_weighted(rng, weights)]


static func _age_index(age: int) -> int:
	return maxi(0, CharacterAge.STEPS.find(CharacterAge.snap(age)))


## The name at `name_index` of NAMES, or for a senior the name at the same place among their sex in SENIOR_NAMES.
static func _name_for(name_index: int, sex: String, age: int) -> String:
	if age < SENIOR_AGE:
		return NAMES[name_index]
	var place: int = 0
	for i: int in range(name_index):
		if sex_of_name(NAMES[i]) == sex:
			place += 1
	var seniors: Array = SENIOR_NAMES[sex]
	return String(seniors[place % seniors.size()])


## One draw of the main generator, like the even pick it replaced, so the later draws keep their places.
static func _pick_hair(rng: RandomNumberGenerator, catalog: CharacterCatalog, sex: String, age: int) -> String:
	var options: Array[Dictionary] = catalog.part_options("hair")
	if options.is_empty():
		rng.randi()
		return CharacterCatalog.HERO_ID
	var table: Dictionary = HAIR_WEIGHTS[sex]
	var weights: Array[float] = []
	for option: Dictionary in options:
		var row: Array = table.get(String(option["id"]), [])
		weights.append(float(row[_age_index(age)]) if row.size() == CharacterAge.STEPS.size() else 1.0)
	return String(options[_pick_weighted(rng, weights)]["id"])


static func _pick_hair_color(rng: RandomNumberGenerator, age: int) -> Color:
	var palette: Array[Color] = CharacterPalettes.HAIR
	var row: Array = HAIR_COLOR_WEIGHTS.get(CharacterAge.snap(age), [])
	var weights: Array[float] = []
	for i: int in range(palette.size()):
		weights.append(float(row[i]) if row.size() == palette.size() else 1.0)
	return palette[_pick_weighted(rng, weights)]


## Index drawn in proportion to `weights` with a single draw (randi; randf would take two).
static func _pick_weighted(rng: RandomNumberGenerator, weights: Array[float]) -> int:
	var total: float = 0.0
	for weight: float in weights:
		total += maxf(weight, 0.0)
	var roll: float = float(rng.randi()) / 4294967296.0 * total
	if total <= 0.0:
		return 0
	for i: int in range(weights.size()):
		roll -= maxf(weights[i], 0.0)
		if roll < 0.0:
			return i
	for i: int in range(weights.size() - 1, -1, -1):
		if weights[i] > 0.0:
			return i
	return 0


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
