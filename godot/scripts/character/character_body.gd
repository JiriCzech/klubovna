class_name CharacterBody
extends RefCounted
## Sex and build of the body files (`parts/body/body__<id>.glb`). The creator shows them as two choices (Pohlaví,
## Stavba těla) that together pick one body id; the generator draws the build within the sex of the name. Saved
## body ids stay valid: every id of the catalog's body axis is here.
##
## A woman's face gets eyelashes and calmer, thinner brows: every head's modelled brows frown, and without them
## the women read as angry men (E4, `plan_engine_postav.md`).

const FEMALE: String = "f"
const MALE: String = "m"
const SEXES: Array[String] = [FEMALE, MALE]
const BUILDS: Array[String] = ["average", "slim", "stocky"]
## Sex -> build -> body id of the part catalog.
const BODY_IDS: Dictionary[String, Dictionary] = {
	MALE: {"average": "hero", "slim": "slim", "stocky": "stocky"},
	FEMALE: {"average": "female", "slim": "female_slim", "stocky": "female_stocky"},
}
const FEMALE_BROW_RELAX: float = 1.0
const FEMALE_BROW_THICKNESS: float = 0.72


static func sex_of(id: String) -> String:
	return FEMALE if (BODY_IDS[FEMALE] as Dictionary).values().has(id) else MALE


static func build_of(id: String) -> String:
	for sex: String in SEXES:
		var builds: Dictionary = BODY_IDS[sex]
		for build: String in BUILDS:
			if String(builds[build]) == id:
				return build
	return BUILDS[0]


static func body_id(sex: String, build: String) -> String:
	var builds: Dictionary = BODY_IDS[sex] if BODY_IDS.has(sex) else BODY_IDS[MALE]
	return String(builds[build]) if builds.has(build) else String(builds[BUILDS[0]])


## The face that goes with a sex: eyelashes with calm, thinner brows for women, the modelled brows for men.
static func apply_face(look: CharacterAppearance, sex: String) -> void:
	var female: bool = sex == FEMALE
	look.lashes = female
	look.brow_relax = FEMALE_BROW_RELAX if female else 0.0
	look.brow_thickness = FEMALE_BROW_THICKNESS if female else CharacterAppearance.DEFAULT_BROW_THICKNESS
