extends SceneTree
## Character generator test (headless): over SEEDS seeds both sexes and all five ages appear, the body's sex is
## the name's, seniors carry names of their generation and nobody younger does, women have lashes and calm
## brows, no man's style on a woman, neither the horseshoe nor grey hair before 40, and the same seed gives the
## same character; the three builds come about equally often. The friends' seeds give Verča (slim), Týna (stocky)
## and Štěpán at 25, the women in women's bodies; a save from before the ages loads as a 25-year-old without lashes
## in its own body. Prints CHARACTER_GEN_OK <checks> or CHARACTER_GEN_FAIL <findings>.
##
##   godot --headless --path godot --script res://tests/character_generator_test.gd

const SEEDS: int = 800
const MIN_SEX_SHARE: float = 0.40
const MIN_AGE_SHARE: float = 0.05
const MIN_BUILD_SHARE: float = 0.25
## Friend seed -> [name, body]: the names and builds they had before E7, a woman's body for the women.
const FRIENDS: Dictionary[int, Array] = {11: ["Verča", "female_slim"], 23: ["Týna", "female_stocky"], 37: ["Štěpán", "hero"]}
const MEN_ONLY_HAIR: Array[String] = ["hair_receding", "hair_horseshoe", "bald"]
const GREY_HAIR: Array[int] = [7, 10, 11]          # indices of CharacterPalettes.HAIR

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	if catalog == null:
		print("CHARACTER_GEN_FAIL no part catalog (build the parts first)")
		quit(1)
		return
	var body_ids: Array[String] = []
	for option: Dictionary in catalog.axis_options("body"):
		body_ids.append(String(option["id"]))
	_check(not body_ids.is_empty(), "the catalog has no body types")
	for sex: String in CharacterBody.SEXES:
		for build: String in CharacterBody.BUILDS:
			var body: String = CharacterBody.body_id(sex, build)
			_check(body_ids.has(body), "body '%s' (%s, %s) is not in the catalog" % [body, sex, build])
			_check(CharacterBody.sex_of(body) == sex and CharacterBody.build_of(body) == build, "body '%s' reads back wrong" % body)

	var sexes: Dictionary[String, int] = {}
	var ages: Dictionary[int, int] = {}
	var builds: Dictionary[String, int] = {}
	for seed_value: int in range(1, SEEDS + 1):
		var look: CharacterAppearance = CharacterGenerator.random_appearance(seed_value, catalog)
		_check(look.to_dict() == CharacterGenerator.random_appearance(seed_value, catalog).to_dict(), "seed %d is not deterministic" % seed_value)
		var sex: String = CharacterGenerator.sex_of_name(look.display_name)
		sexes[sex] = sexes.get(sex, 0) + 1
		ages[look.age] = ages.get(look.age, 0) + 1
		var build: String = CharacterBody.build_of(look.body_type)
		builds[build] = builds.get(build, 0) + 1
		var tag: String = "seed %d (%s, %d)" % [seed_value, look.display_name, look.age]
		_check(CharacterBody.sex_of(look.body_type) == sex, "%s: body '%s' of the other sex" % [tag, look.body_type])
		_check(body_ids.has(look.body_type), "%s: body '%s' not in the catalog" % [tag, look.body_type])
		_check(CharacterAge.STEPS.has(look.age), "%s: age not a step" % tag)
		var senior: bool = (CharacterGenerator.SENIOR_NAMES[sex] as Array).has(look.display_name)
		_check(senior == (look.age >= CharacterGenerator.SENIOR_AGE), "%s: a name of the wrong generation" % tag)
		_check(senior or CharacterGenerator.NAMES.has(look.display_name), "%s: a name from no list" % tag)
		var female: bool = sex == CharacterBody.FEMALE
		_check(look.lashes == female and (look.brow_relax > 0.0) == female, "%s: lashes %s, brow relax %.2f" % [tag, look.lashes, look.brow_relax])
		_check(not (female and MEN_ONLY_HAIR.has(look.hair_id)), "%s: a woman with '%s'" % [tag, look.hair_id])
		_check(not (look.hair_id == "hair_horseshoe" and look.age < 40), "%s: the horseshoe before 40" % tag)
		_check(not (look.hair_id == "hair_receding" and look.age < 25), "%s: a receding line at 15" % tag)
		var grey: bool = GREY_HAIR.has(CharacterPalettes.nearest("hair", look.hair_color))
		_check(not (grey and look.age < 40), "%s: grey hair" % tag)
	for sex: String in CharacterBody.SEXES:
		_check(sexes.get(sex, 0) >= int(SEEDS * MIN_SEX_SHARE), "only %d of %d characters are '%s'" % [sexes.get(sex, 0), SEEDS, sex])
	for age: int in CharacterAge.STEPS:
		_check(ages.get(age, 0) >= int(SEEDS * MIN_AGE_SHARE), "only %d of %d characters are %d" % [ages.get(age, 0), SEEDS, age])
	for build: String in CharacterBody.BUILDS:
		_check(builds.get(build, 0) >= int(SEEDS * MIN_BUILD_SHARE), "only %d of %d characters are %s" % [builds.get(build, 0), SEEDS, build])

	# The friends at the table: their seeds with the game's age list keep their names and builds; the women get
	# women's bodies.
	for seed_value: int in FRIENDS:
		var friend: CharacterAppearance = CharacterGenerator.random_appearance(seed_value, catalog, [CharacterAge.DEFAULT_AGE])
		var expected: Array = FRIENDS[seed_value]
		_check(friend.display_name == String(expected[0]) and friend.body_type == String(expected[1]), "friend seed %d is '%s' in '%s', not '%s' in '%s'" % [
			seed_value, friend.display_name, friend.body_type, expected[0], expected[1]])
		_check(friend.age == CharacterAge.DEFAULT_AGE, "friend %s is %d" % [friend.display_name, friend.age])

	# A save written before the ages (no "age", "lashes", "brow_relax") loads as a 25-year-old in its own body.
	var old: CharacterAppearance = CharacterAppearance.from_dict({"display_name": "Pepa", "body_type": "stocky", "hair_id": "hair_short"})
	_check(old.age == CharacterAge.DEFAULT_AGE and not old.lashes and old.brow_relax == 0.0 and old.body_type == "stocky",
		"an old save loads as age %d, lashes %s, brow relax %.2f, body '%s'" % [old.age, old.lashes, old.brow_relax, old.body_type])
	var empty: CharacterAppearance = CharacterAppearance.from_dict({})
	_check(empty.body_type == CharacterCatalog.HERO_ID and empty.age == CharacterAge.DEFAULT_AGE, "an empty save loads as '%s', %d" % [empty.body_type, empty.age])

	if _failures.is_empty():
		print("CHARACTER_GEN_OK %d checks" % _checks)
	else:
		print("CHARACTER_GEN_FAIL %s" % ", ".join(_failures.slice(0, 12)))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, finding: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(finding)
