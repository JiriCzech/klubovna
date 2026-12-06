extends Node3D
## Wardrobe check: every top, pair of bottoms and pair of shoes of the part catalog on assembled
## characters, standing, walking and sitting, from several sides. One screenshot per view.
##
##   godot --path godot res://scenes/harness/wardrobe_lineup.tscn -- --out=<dir>
##
## Fails when a garment, a hairstyle or a body type of the catalog is not worn in any outfit below, a
## character was not assembled, a head mesh is shown or hidden against the look (lashes, ears under a bob,
## the wrinkle set of the age), or an age does not change the body as `CharacterAge` says (`_age_problems`), or
## a material does not take light as `CharacterMaterials` says (`_material_problems`).

const SHOT_SIZE: Vector2i = Vector2i(1600, 900)
const SPACING: float = 0.86
const SETTLE_FRAMES: int = 24
## Hairstyle of an outfit that names none.
const DEFAULT_HAIR: String = "hair_short"
## Hairstyles that cover the ears (the ear meshes must be hidden under them).
const HAIR_OVER_EARS: Array[String] = ["hair_bob"]

## Outfits of the first row: each top once, with bottoms and shoes that suit it.
const OUTFITS_A: Array[Dictionary] = [
	{"top": "hoodie_basic", "bottoms": "sweatpants_relaxed", "shoes": "sneakers_chunky", "body": "hero",
		"main": Color(0.34, 0.37, 0.42), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.37, 0.38, 0.39), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "sweater_crew", "bottoms": "jeans_straight", "shoes": "plimsolls", "body": "stocky",
		"main": Color(0.16, 0.38, 0.27), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.20, 0.36, 0.62),
		"shoe": Color(0.70, 0.20, 0.18), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "tshirt_basic", "bottoms": "shorts_relaxed", "shoes": "slippers", "body": "slim",
		"main": Color(0.85, 0.48, 0.15), "accent": Color(0.21, 0.21, 0.22), "pants": Color(0.13, 0.45, 0.48),
		"shoe": Color(0.42, 0.28, 0.55), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "tee_long", "bottoms": "jeans_straight", "shoes": "sneakers_chunky", "body": "hero",
		"main": Color(0.85, 0.84, 0.80), "accent": Color(0.70, 0.20, 0.18), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.85, 0.84, 0.80), "sole": Color(0.12, 0.12, 0.13)},
]
## Second row: the same garments in other pairs, to see every top against every kind of bottoms.
const OUTFITS_B: Array[Dictionary] = [
	{"top": "tshirt_basic", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "stocky",
		"main": Color(0.80, 0.65, 0.20), "accent": Color(0.20, 0.36, 0.62), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.70, 0.20, 0.18), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "sweater_crew", "bottoms": "shorts_relaxed", "shoes": "plimsolls", "body": "hero",
		"main": Color(0.42, 0.28, 0.55), "accent": Color(0.80, 0.65, 0.20), "pants": Color(0.64, 0.65, 0.66),
		"shoe": Color(0.13, 0.45, 0.48), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "hoodie_basic", "bottoms": "shorts_relaxed", "shoes": "sneakers_chunky", "body": "slim",
		"main": Color(0.70, 0.20, 0.18), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.64, 0.65, 0.66), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "tee_long", "bottoms": "sweatpants_relaxed", "shoes": "plimsolls", "body": "stocky",
		"main": Color(0.20, 0.36, 0.62), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.64, 0.65, 0.66),
		"shoe": Color(0.21, 0.21, 0.22), "sole": Color(0.93, 0.93, 0.91)},
]
## Third row: the female bodies, every top once (fitted tops show the body shape best).
const OUTFITS_C: Array[Dictionary] = [
	{"top": "tshirt_basic", "bottoms": "jeans_straight", "shoes": "plimsolls", "body": "female",
		"main": Color(0.62, 0.22, 0.30), "accent": Color(0.93, 0.92, 0.88), "pants": Color(0.20, 0.36, 0.62),
		"shoe": Color(0.93, 0.93, 0.91), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "tee_long", "bottoms": "shorts_relaxed", "shoes": "sneakers_chunky", "body": "female_slim",
		"main": Color(0.85, 0.84, 0.80), "accent": Color(0.13, 0.45, 0.48), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.64, 0.65, 0.66), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "sweater_crew", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "female_stocky",
		"main": Color(0.80, 0.65, 0.20), "accent": Color(0.42, 0.28, 0.55), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.70, 0.20, 0.18), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "hoodie_basic", "bottoms": "jeans_straight", "shoes": "sneakers_chunky", "body": "female",
		"main": Color(0.16, 0.38, 0.27), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.85, 0.84, 0.80), "sole": Color(0.12, 0.12, 0.13)},
]
## Fourth row: hairstyles on the female bodies with eyelashes and calm, thinner brows, on other head shapes and
## faces. The bob and the ponytail go with a hoodie: its hood lies right under the hair that hangs below the head.
const OUTFITS_D: Array[Dictionary] = [
	{"top": "hoodie_basic", "bottoms": "jeans_straight", "shoes": "sneakers_chunky", "body": "female",
		"head": "egg", "face": "big_eyes", "hair": "hair_bob", "hair_color": Color(0.09, 0.07, 0.06), "lashes": true,
		"brow_relax": 1.0, "brow_thickness": 0.72,
		"main": Color(0.82, 0.50, 0.60), "accent": Color(0.93, 0.92, 0.88), "pants": Color(0.20, 0.36, 0.62),
		"shoe": Color(0.93, 0.93, 0.91), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "hoodie_basic", "bottoms": "shorts_relaxed", "shoes": "plimsolls", "body": "female_slim",
		"head": "long", "face": "hero", "hair": "hair_ponytail", "hair_color": Color(0.72, 0.53, 0.28), "lashes": true,
		"brow_relax": 1.0, "brow_thickness": 0.72,
		"main": Color(0.13, 0.45, 0.48), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.70, 0.20, 0.18), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "sweater_crew", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "female_stocky",
		"head": "round", "face": "small_close", "hair": "hair_bun", "hair_color": Color(0.86, 0.72, 0.45), "lashes": true,
		"brow_relax": 1.0, "brow_thickness": 0.72,
		"main": Color(0.42, 0.28, 0.55), "accent": Color(0.80, 0.65, 0.20), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.64, 0.65, 0.66), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "tee_long", "bottoms": "jeans_straight", "shoes": "sneakers_chunky", "body": "female",
		"head": "pear", "face": "wide_mouth", "hair": "hair_curly", "hair_color": Color(0.60, 0.22, 0.12), "lashes": true,
		"brow_relax": 1.0, "brow_thickness": 0.72,
		"main": Color(0.85, 0.84, 0.80), "accent": Color(0.16, 0.38, 0.27), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.21, 0.21, 0.22), "sole": Color(0.93, 0.93, 0.91)},
]
## Fifth row: the other hairstyles (the receding and the horseshoe in grey) on the male bodies.
const OUTFITS_E: Array[Dictionary] = [
	{"top": "sweater_crew", "bottoms": "jeans_straight", "shoes": "plimsolls", "body": "hero",
		"head": "wide", "face": "hero", "hair": "hair_receding", "hair_color": Color(0.62, 0.62, 0.62),
		"brow_relax": 0.5,
		"main": Color(0.20, 0.36, 0.62), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.36, 0.22, 0.12), "sole": Color(0.12, 0.12, 0.13)},
	{"top": "hoodie_basic", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "stocky",
		"head": "round", "face": "wide_mouth", "hair": "hair_horseshoe", "hair_color": Color(0.86, 0.85, 0.82),
		"main": Color(0.21, 0.21, 0.22), "accent": Color(0.85, 0.48, 0.15), "pants": Color(0.64, 0.65, 0.66),
		"shoe": Color(0.70, 0.20, 0.18), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "tshirt_basic", "bottoms": "shorts_relaxed", "shoes": "sneakers_chunky", "body": "slim",
		"head": "long", "face": "small_close", "hair": "hair_fringe", "hair_color": Color(0.09, 0.07, 0.06),
		"main": Color(0.80, 0.65, 0.20), "accent": Color(0.21, 0.21, 0.22), "pants": Color(0.20, 0.36, 0.62),
		"shoe": Color(0.93, 0.93, 0.91), "sole": Color(0.12, 0.12, 0.13)},
	{"top": "tee_long", "bottoms": "sweatpants_relaxed", "shoes": "plimsolls", "body": "hero",
		"head": "pear", "face": "big_eyes", "hair": "hair_bun", "hair_color": Color(0.22, 0.14, 0.09),
		"main": Color(0.70, 0.20, 0.18), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.13, 0.45, 0.48), "sole": Color(0.93, 0.93, 0.91)},
]

## Sixth and seventh rows: ages (`CharacterAge`) on men and on women: 15, 40, 60 and 80 (25 is every other row),
## in grey, silver and white hair for the older ones, the oldest with glasses.
const OUTFITS_F: Array[Dictionary] = [
	{"top": "hoodie_basic", "bottoms": "shorts_relaxed", "shoes": "sneakers_chunky", "body": "slim", "age": 15,
		"head": "hero", "face": "big_eyes", "hair": "hair_fringe", "hair_color": Color(0.35, 0.22, 0.14),
		"main": Color(0.13, 0.45, 0.48), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.93, 0.93, 0.91), "sole": Color(0.12, 0.12, 0.13)},
	{"top": "sweater_crew", "bottoms": "jeans_straight", "shoes": "sneakers_chunky", "body": "hero", "age": 40,
		"head": "wide", "face": "hero", "hair": "hair_short", "hair_color": Color(0.22, 0.14, 0.09),
		"main": Color(0.16, 0.38, 0.27), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.20, 0.36, 0.62),
		"shoe": Color(0.36, 0.22, 0.12), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "tee_long", "bottoms": "jeans_straight", "shoes": "plimsolls", "body": "stocky", "age": 60,
		"head": "round", "face": "small_close", "hair": "hair_receding", "hair_color": Color(0.62, 0.62, 0.62),
		"brow_relax": 0.5,
		"main": Color(0.20, 0.36, 0.62), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.21, 0.21, 0.22), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "sweater_crew", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "hero", "age": 80,
		"head": "pear", "face": "wide_mouth", "hair": "hair_horseshoe", "hair_color": Color(0.93, 0.92, 0.89),
		"glasses": "glasses_round", "brow_relax": 0.6,
		"main": Color(0.42, 0.28, 0.55), "accent": Color(0.80, 0.65, 0.20), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.36, 0.22, 0.12), "sole": Color(0.84, 0.82, 0.76)},
]
const OUTFITS_G: Array[Dictionary] = [
	{"top": "hoodie_basic", "bottoms": "jeans_straight", "shoes": "sneakers_chunky", "body": "female_slim", "age": 15,
		"head": "egg", "face": "big_eyes", "hair": "hair_ponytail", "hair_color": Color(0.52, 0.33, 0.18),
		"lashes": true, "brow_relax": 1.0, "brow_thickness": 0.72,
		"main": Color(0.82, 0.50, 0.60), "accent": Color(0.93, 0.92, 0.88), "pants": Color(0.20, 0.36, 0.62),
		"shoe": Color(0.93, 0.93, 0.91), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "tee_long", "bottoms": "jeans_straight", "shoes": "plimsolls", "body": "female", "age": 40,
		"head": "long", "face": "hero", "hair": "hair_bob", "hair_color": Color(0.09, 0.07, 0.06),
		"lashes": true, "brow_relax": 1.0, "brow_thickness": 0.72,
		"main": Color(0.70, 0.20, 0.18), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.21, 0.21, 0.22), "sole": Color(0.93, 0.93, 0.91)},
	{"top": "sweater_crew", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "female_stocky", "age": 60,
		"head": "round", "face": "small_close", "hair": "hair_bun", "hair_color": Color(0.80, 0.80, 0.78),
		"lashes": true, "brow_relax": 1.0, "brow_thickness": 0.72,
		"main": Color(0.13, 0.45, 0.48), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.34, 0.37, 0.42),
		"shoe": Color(0.64, 0.65, 0.66), "sole": Color(0.84, 0.82, 0.76)},
	{"top": "sweater_crew", "bottoms": "sweatpants_relaxed", "shoes": "slippers", "body": "female", "age": 80,
		"head": "pear", "face": "wide_mouth", "hair": "hair_curly", "hair_color": Color(0.93, 0.92, 0.89),
		"glasses": "glasses_round", "lashes": true, "brow_relax": 1.0, "brow_thickness": 0.72,
		"main": Color(0.85, 0.48, 0.15), "accent": Color(0.85, 0.84, 0.80), "pants": Color(0.21, 0.21, 0.22),
		"shoe": Color(0.42, 0.28, 0.55), "sole": Color(0.84, 0.82, 0.76)},
]
## Least forward lean of the head (metres, the Head bone against the hips, over the same character at 25) at
## the ages that stoop; other ages stay within AGE_STILL. The gaze may tilt down by at most AGE_GAZE_DEG.
const AGE_STOOP_MIN: Dictionary[int, float] = {60: 0.020, 80: 0.060}
const AGE_STILL: float = 0.005
const AGE_GAZE_DEG: float = 4.0
## The card table's top (`assets/room/room.json`): seated characters of every age rest their hands on it, the lowest
## hand bone between HANDS_ABOVE_TABLE (the game's `seated_hands_above_table` limits).
const AGE_TABLE_TOP: float = 0.70
const HANDS_ABOVE_TABLE: Vector2 = Vector2(0.006, 0.04)
## Part UVs are metric: one UV unit spans about a metre of a garment (the canonical surface; a part on another body
## or after the subdivision differs a little).
const UV_METRE_RANGE: Vector2 = Vector2(0.75, 1.35)

## Views: file name, outfits, animation, turn of the characters (degrees), camera position and target.
var _views: Array[Dictionary] = [
	{"name": "a1_stand_front", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "a2_stand_back", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 180.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "a3_stand_side", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 78.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "a4_walk", "set": OUTFITS_A, "anim": CharacterRig.ANIM_WALK_LOOP, "yaw": 62.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "a5_sit_front", "set": OUTFITS_A, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 28.0,
		"eye": Vector3(0.0, 1.25, 5.0), "at": Vector3(0.0, 0.70, 0.0)},
	{"name": "a6_sit_side", "set": OUTFITS_A, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 95.0,
		"eye": Vector3(0.0, 1.05, 5.0), "at": Vector3(0.0, 0.66, 0.0)},
	{"name": "a7_upper_close", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 22.0,
		"eye": Vector3(0.0, 1.22, 3.3), "at": Vector3(0.0, 1.06, 0.0)},
	{"name": "a8_feet_close", "set": OUTFITS_A, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 35.0,
		"eye": Vector3(0.0, 0.70, 3.6), "at": Vector3(0.0, 0.26, 0.0)},
	{"name": "a9_sit_back", "set": OUTFITS_A, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 150.0,
		"eye": Vector3(0.0, 1.25, 4.2), "at": Vector3(0.0, 0.86, 0.0)},
	{"name": "b1_stand_front", "set": OUTFITS_B, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "b2_stand_back", "set": OUTFITS_B, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 180.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "b3_walk", "set": OUTFITS_B, "anim": CharacterRig.ANIM_WALK_LOOP, "yaw": -62.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "b4_sit_front", "set": OUTFITS_B, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": -28.0,
		"eye": Vector3(0.0, 1.25, 5.0), "at": Vector3(0.0, 0.70, 0.0)},
	{"name": "b5_feet_close", "set": OUTFITS_B, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": -35.0,
		"eye": Vector3(0.0, 0.70, 3.6), "at": Vector3(0.0, 0.26, 0.0)},
	{"name": "c1_stand_front", "set": OUTFITS_C, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "c2_stand_side", "set": OUTFITS_C, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 78.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "c3_stand_back", "set": OUTFITS_C, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 180.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "c4_walk", "set": OUTFITS_C, "anim": CharacterRig.ANIM_WALK_LOOP, "yaw": 62.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "c5_sit_front", "set": OUTFITS_C, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 28.0,
		"eye": Vector3(0.0, 1.25, 5.0), "at": Vector3(0.0, 0.70, 0.0)},
	{"name": "c6_upper_close", "set": OUTFITS_C, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 22.0,
		"eye": Vector3(0.0, 1.22, 3.3), "at": Vector3(0.0, 1.06, 0.0)},
	{"name": "c7_sit_side", "set": OUTFITS_C, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 95.0,
		"eye": Vector3(0.0, 1.05, 5.0), "at": Vector3(0.0, 0.66, 0.0)},
	{"name": "d1_stand_front", "set": OUTFITS_D, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "d2_heads_left", "set": OUTFITS_D, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(-0.86, 1.40, 1.8), "at": Vector3(-0.86, 1.34, 0.0)},
	{"name": "d3_heads_right", "set": OUTFITS_D, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.86, 1.40, 1.8), "at": Vector3(0.86, 1.34, 0.0)},
	{"name": "d4_heads_three_q", "set": OUTFITS_D, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 35.0,
		"eye": Vector3(0.0, 1.42, 3.3), "at": Vector3(0.0, 1.30, 0.0)},
	{"name": "d5_heads_side", "set": OUTFITS_D, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 85.0,
		"eye": Vector3(0.0, 1.42, 3.3), "at": Vector3(0.0, 1.30, 0.0)},
	{"name": "d6_heads_back", "set": OUTFITS_D, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 180.0,
		"eye": Vector3(0.0, 1.42, 3.3), "at": Vector3(0.0, 1.30, 0.0)},
	{"name": "d7_sit_side", "set": OUTFITS_D, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 95.0,
		"eye": Vector3(0.0, 1.05, 5.0), "at": Vector3(0.0, 0.66, 0.0)},
	{"name": "e1_stand_front", "set": OUTFITS_E, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "e2_heads_left", "set": OUTFITS_E, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(-0.86, 1.40, 1.8), "at": Vector3(-0.86, 1.34, 0.0)},
	{"name": "e3_heads_right", "set": OUTFITS_E, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.86, 1.40, 1.8), "at": Vector3(0.86, 1.34, 0.0)},
	{"name": "e4_heads_three_q", "set": OUTFITS_E, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 35.0,
		"eye": Vector3(0.0, 1.42, 3.3), "at": Vector3(0.0, 1.30, 0.0)},
	{"name": "e5_heads_side", "set": OUTFITS_E, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 85.0,
		"eye": Vector3(0.0, 1.42, 3.3), "at": Vector3(0.0, 1.30, 0.0)},
	{"name": "e6_heads_back", "set": OUTFITS_E, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 180.0,
		"eye": Vector3(0.0, 1.42, 3.3), "at": Vector3(0.0, 1.30, 0.0)},
	{"name": "f1_stand_front", "set": OUTFITS_F, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "f2_stand_side", "set": OUTFITS_F, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 85.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "f3_heads_left", "set": OUTFITS_F, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(-0.86, 1.36, 1.8), "at": Vector3(-0.86, 1.30, 0.0)},
	{"name": "f4_heads_right", "set": OUTFITS_F, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.86, 1.36, 1.8), "at": Vector3(0.86, 1.30, 0.0)},
	{"name": "f5_sit_side", "set": OUTFITS_F, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 95.0,
		"eye": Vector3(0.0, 1.05, 5.0), "at": Vector3(0.0, 0.66, 0.0)},
	{"name": "f6_walk", "set": OUTFITS_F, "anim": CharacterRig.ANIM_WALK_LOOP, "yaw": 62.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "f7_face_80", "set": OUTFITS_F, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(1.29, 1.29, 1.0), "at": Vector3(1.29, 1.27, 0.0)},
	{"name": "f8_face_40", "set": OUTFITS_F, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(-0.43, 1.37, 1.0), "at": Vector3(-0.43, 1.35, 0.0)},
	{"name": "g1_stand_front", "set": OUTFITS_G, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "g2_stand_side", "set": OUTFITS_G, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 85.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "g3_heads_left", "set": OUTFITS_G, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(-0.86, 1.36, 1.8), "at": Vector3(-0.86, 1.30, 0.0)},
	{"name": "g4_heads_right", "set": OUTFITS_G, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.86, 1.36, 1.8), "at": Vector3(0.86, 1.30, 0.0)},
	{"name": "g5_sit_side", "set": OUTFITS_G, "anim": CharacterRig.ANIM_SIT_TABLE, "yaw": 95.0,
		"eye": Vector3(0.0, 1.05, 5.0), "at": Vector3(0.0, 0.66, 0.0)},
	{"name": "g6_walk", "set": OUTFITS_G, "anim": CharacterRig.ANIM_WALK_LOOP, "yaw": 62.0,
		"eye": Vector3(0.0, 0.95, 5.6), "at": Vector3(0.0, 0.74, 0.0)},
	{"name": "g7_face_80", "set": OUTFITS_G, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(1.29, 1.27, 1.0), "at": Vector3(1.29, 1.25, 0.0)},
	{"name": "g8_face_60", "set": OUTFITS_G, "anim": CharacterRig.ANIM_IDLE_STAND, "yaw": 0.0,
		"eye": Vector3(0.43, 1.31, 1.0), "at": Vector3(0.43, 1.29, 0.0)},
]

var _out_dir: String = ""


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
	if _out_dir.is_empty():
		push_error("wardrobe_lineup: --out=<dir> is required.")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var window: Window = get_window()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	window.size = SHOT_SIZE
	var catalog: CharacterCatalog = CharacterCatalog.load_default()
	if catalog == null:
		print("WARDROBE_FAIL no part catalog")
		get_tree().quit(1)
		return
	var camera: Camera3D = _build_stage()
	var problems: PackedStringArray = PackedStringArray()

	# Every garment of the catalog must be worn in one of the outfits.
	for slot_id: String in ["top", "bottoms", "shoes"]:
		for option: Dictionary in catalog.part_options(slot_id):
			var worn: bool = false
			for outfit: Dictionary in _all_outfits():
				if outfit[slot_id] == option["id"]:
					worn = true
			if not worn:
				problems.append("%s '%s' is not in any outfit" % [slot_id, option["id"]])
	for option: Dictionary in catalog.axis_options("body"):
		var shown: bool = false
		for outfit: Dictionary in _all_outfits():
			if outfit["body"] == option["id"]:
				shown = true
		if not shown:
			problems.append("body '%s' is not in any outfit" % option["id"])
	var hair_none: String = catalog.slot_none_id("hair")
	for option: Dictionary in catalog.part_options("hair"):
		var styled: bool = String(option["id"]) == hair_none
		for outfit: Dictionary in _all_outfits():
			if String(outfit.get("hair", DEFAULT_HAIR)) == String(option["id"]):
				styled = true
		if not styled:
			problems.append("hair '%s' is not in any outfit" % option["id"])

	var rigs: Array[CharacterRig] = []
	for i: int in range(OUTFITS_A.size()):
		var rig: CharacterRig = CharacterRig.new()
		rig.appearance = _look(OUTFITS_A[i], i)
		rig.initial_animation = CharacterRig.ANIM_IDLE_STAND
		rig.auto_blink_enabled = false          # face close-ups comparable between runs
		rig.position.x = (float(i) - float(OUTFITS_A.size() - 1) * 0.5) * SPACING
		add_child(rig)
		rig.set_eye_tracking_enabled(false)
		rigs.append(rig)
		if not rig.is_modular() or rig.get_skeleton() == null:
			problems.append("character %d was not assembled" % i)

	DirAccess.make_dir_recursive_absolute(_out_dir)
	problems.append_array(await _age_problems(rigs))
	var current_set: Array = []
	for view: Dictionary in _views:
		var outfits: Array = view["set"]
		for i: int in range(rigs.size()):
			if outfits != current_set:
				rigs[i].apply_appearance(_look(outfits[i], i))
				problems.append_array(_head_problems(rigs[i], outfits[i]))
				problems.append_array(_material_problems(rigs[i], outfits[i]))
			rigs[i].rotation.y = deg_to_rad(float(view["yaw"]))
			rigs[i].play_anim(view["anim"], 0.0)
		current_set = outfits
		camera.position = view["eye"]
		camera.look_at(view["at"], Vector3.UP)
		for _i: int in range(SETTLE_FRAMES):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_out_dir.path_join("%s.png" % view["name"]))

	print("WARDROBE_OK %d views" % _views.size() if problems.is_empty() else "WARDROBE_FAIL %s" % ", ".join(problems))
	get_tree().quit(0 if problems.is_empty() else 1)


## The head meshes that must hide or show for the outfit: the lashes follow `lashes`, the ears hide under
## the hairstyles of HAIR_OVER_EARS.
func _head_problems(rig: CharacterRig, outfit: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var hair: String = String(outfit.get("hair", DEFAULT_HAIR))
	var lashes: bool = bool(outfit.get("lashes", false))
	var ears: bool = not HAIR_OVER_EARS.has(hair)
	var wanted: Dictionary[String, bool] = {
		"Char_Lashes_L": lashes, "Char_Lashes_R": lashes, "Char_Ear_L": ears, "Char_Ear_R": ears,
	}
	var level: int = CharacterAge.wrinkle_level(int(outfit.get("age", CharacterAge.DEFAULT_AGE)))
	for index: int in range(CharacterAge.WRINKLE_NODES.size()):
		wanted[CharacterAge.WRINKLE_NODES[index]] = index == level - 1
	var skeleton: Skeleton3D = rig.get_skeleton()
	for node_name: String in wanted:
		var mesh_node: MeshInstance3D = skeleton.get_node_or_null(node_name) as MeshInstance3D if skeleton != null else null
		if mesh_node == null:
			out.append("%s on %s has no %s" % [hair, outfit["body"], node_name])
		elif mesh_node.visible != wanted[node_name]:
			out.append("%s on %s: %s %s" % [hair, outfit["body"], node_name, "shown" if mesh_node.visible else "hidden"])
	return out


## Materials (`CharacterMaterials`): cloth carries its kind's maps at the real size (`uv1_scale` = 1 / tile) on
## metric UVs (UV_METRE_RANGE) and no rim light, the skin is matte with a soft terminator and the head carries the
## warm tint.
func _material_problems(rig: CharacterRig, outfit: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var skeleton: Skeleton3D = rig.get_skeleton()
	if skeleton == null:
		return out
	for child: Node in skeleton.get_children():
		var mesh_node: MeshInstance3D = child as MeshInstance3D
		if mesh_node == null or mesh_node.mesh == null or not mesh_node.visible:
			continue
		for surface: int in range(mesh_node.mesh.get_surface_count()):
			var mat: StandardMaterial3D = mesh_node.get_active_material(surface) as StandardMaterial3D
			if mat == null:
				continue
			var mat_name: StringName = StringName(mat.resource_name)
			var tag: String = "%s %s on %s" % [mesh_node.name, mat_name, outfit["body"]]
			if CharacterMaterials.CLOTH.has(mat_name):
				var tile: float = CharacterMaterials.tile_size(CharacterMaterials.CLOTH[mat_name])
				if mat.albedo_texture == null or mat.normal_texture == null or mat.roughness_texture == null or tile <= 0.0:
					out.append("%s: no cloth maps" % tag)
				elif absf(mat.uv1_scale.x * tile - 1.0) > 0.01:
					out.append("%s: weave scale %.1f, not 1 / %.3f m" % [tag, mat.uv1_scale.x, tile])
				var metres: float = _uv_metres(mesh_node.mesh, surface)
				if metres < UV_METRE_RANGE.x or metres > UV_METRE_RANGE.y:
					out.append("%s: one UV unit spans %.2f m" % [tag, metres])
				if mat.rim_enabled:
					out.append("%s: rim light on cloth" % tag)
			elif mat_name == &"Mat_Skin":
				if mat.roughness < CharacterMaterials.SKIN_ROUGHNESS or mat.diffuse_mode != BaseMaterial3D.DIFFUSE_LAMBERT_WRAP:
					out.append("%s: skin roughness %.2f, diffuse mode %d" % [tag, mat.roughness, mat.diffuse_mode])
				var tinted: bool = (mesh_node.mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0
				if mesh_node.name == "Char_Head" and not (tinted and mat.vertex_color_use_as_albedo):
					out.append("%s: no skin tint (vertex colours %s, used %s)" % [tag, tinted, mat.vertex_color_use_as_albedo])
	return out


## Metres of the surface per UV unit, from the areas of (up to about 4000 sampled) triangles of one surface.
func _uv_metres(mesh: Mesh, surface: int) -> float:
	var arrays: Array = mesh.surface_get_arrays(surface)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if uvs.size() != verts.size() or verts.is_empty():
		return 0.0
	var count: int = floori((indices.size() if not indices.is_empty() else verts.size()) / 3.0)
	var step: int = maxi(1, ceili(count / 4000.0))
	var area_3d: float = 0.0
	var area_uv: float = 0.0
	for t: int in range(0, count, step):
		var a: int = indices[t * 3] if not indices.is_empty() else t * 3
		var b: int = indices[t * 3 + 1] if not indices.is_empty() else t * 3 + 1
		var c: int = indices[t * 3 + 2] if not indices.is_empty() else t * 3 + 2
		area_3d += (verts[b] - verts[a]).cross(verts[c] - verts[a]).length()
		area_uv += absf((uvs[b] - uvs[a]).cross(uvs[c] - uvs[a]))
	return sqrt(area_3d / area_uv) if area_uv > 0.0 else 0.0


## Age (`CharacterAge`): every outfit of the age rows is measured at 25 and at its age, standing and seated with
## its hands on a table (bone poses as drawn, after the modifiers). Its eyes stand at the age's height share, its
## head has the age's size, at 60 and 80 the head leans forward of the hips (AGE_STOOP_MIN) with the gaze nearly
## level, the seated hips rest where they rest at 25, the hands lie on the table, and no bone is NaN.
func _age_problems(rigs: Array[CharacterRig]) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for outfits: Array[Dictionary] in [OUTFITS_F, OUTFITS_G]:
		var measured: Array[Array] = []        # [at 25, at the age] of per-rig dictionaries
		for aged: bool in [false, true]:
			var looks: Array[Dictionary] = []
			for i: int in range(rigs.size()):
				var look: CharacterAppearance = _look(outfits[i], i)
				if not aged:
					look.age = CharacterAge.DEFAULT_AGE
				rigs[i].apply_appearance(look)
				rigs[i].rotation.y = 0.0
				rigs[i].play_anim(CharacterRig.ANIM_IDLE_STAND, 0.0)
				looks.append({"eye": (rigs[i].rest_height("LeftEye", NAN) + rigs[i].rest_height("RightEye", NAN)) * 0.5})
			var stand: Array[Dictionary] = await _drawn_poses(rigs)
			for i: int in range(rigs.size()):
				rigs[i].play_anim(CharacterRig.ANIM_SIT_TABLE, 0.0)
				rigs[i].set_hand_rest_height(AGE_TABLE_TOP)
			var sit: Array[Dictionary] = await _drawn_poses(rigs)
			for i: int in range(rigs.size()):
				rigs[i].clear_hand_rest()
				looks[i]["stand"] = stand[i]
				looks[i]["sit"] = sit[i]
			measured.append(looks)
		for i: int in range(rigs.size()):
			var age: int = int(outfits[i]["age"])
			var tag: String = "age %d on %s" % [age, outfits[i]["body"]]
			var young: Dictionary = measured[0][i]
			var old: Dictionary = measured[1][i]
			var height: float = float(old["eye"]) / float(young["eye"])
			if absf(height - CharacterAge.height_scale(age)) > 0.005:
				out.append("%s: eyes at %.3f of the height at 25, not %.3f" % [tag, height, CharacterAge.height_scale(age)])
			var old_stand: Dictionary = old["stand"]
			var young_stand: Dictionary = young["stand"]
			var head: float = (old_stand["Head"] as Transform3D).basis.get_scale().x / height
			if absf(head - CharacterAge.head_scale(age)) > 0.01:
				out.append("%s: head %.3f of its size at 25, not %.3f" % [tag, head, CharacterAge.head_scale(age)])
			var lean: float = _lean(old_stand) - _lean(young_stand)
			var wanted_lean: float = AGE_STOOP_MIN.get(age, 0.0)
			if wanted_lean > 0.0 and lean < wanted_lean:
				out.append("%s: head %.3f m further forward than at 25, not at least %.3f" % [tag, lean, wanted_lean])
			elif wanted_lean == 0.0 and absf(lean) > AGE_STILL:
				out.append("%s: head moved %.3f m forward of the hips" % [tag, lean])
			var gaze: float = _gaze_pitch(old_stand) - _gaze_pitch(young_stand)
			if absf(gaze) > AGE_GAZE_DEG:
				out.append("%s: gaze tilted %.1f deg against the gaze at 25" % [tag, gaze])
			var hips: float = (old["sit"]["Hips"] as Transform3D).origin.y - (young["sit"]["Hips"] as Transform3D).origin.y
			if absf(hips) > 0.005:
				out.append("%s: seated hips %.3f m off the seat height at 25" % [tag, hips])
			var hands: float = _lowest_hand(old["sit"]) - AGE_TABLE_TOP
			if hands < HANDS_ABOVE_TABLE.x or hands > HANDS_ABOVE_TABLE.y:
				out.append("%s: seated hands %.3f m above the table" % [tag, hands])
			for pose_set: Dictionary in [old_stand, old["sit"]]:
				for bone_name: String in pose_set:
					var pose: Transform3D = pose_set[bone_name]
					if not (pose.origin.is_finite() and pose.basis.x.is_finite() and pose.basis.y.is_finite()
							and pose.basis.z.is_finite()):
						out.append("%s: bone %s is not finite" % [tag, bone_name])
	return out


## Height of the lowest bone of either hand and its fingers (rig space; the rigs stand on the floor).
func _lowest_hand(poses: Dictionary) -> float:
	var lowest: float = INF
	for bone_name: String in poses:
		for part: String in ["Hand", "Thumb", "Index", "Middle", "Ring", "Little"]:
			if bone_name.contains(part):
				lowest = minf(lowest, (poses[bone_name] as Transform3D).origin.y)
	return lowest


## Forward lean of the head: the Head bone's origin ahead of the hips (rig space, the face towards +Z).
func _lean(poses: Dictionary) -> float:
	return (poses["Head"] as Transform3D).origin.z - (poses["Hips"] as Transform3D).origin.z


## Pitch of the left eye's gaze in degrees (the eye bone's +Y looks forward; up is positive).
func _gaze_pitch(poses: Dictionary) -> float:
	var forward: Vector3 = (poses["LeftEye"] as Transform3D).basis.y.normalized()
	return rad_to_deg(asin(clampf(forward.y, -1.0, 1.0)))


## The bone poses of every rig as drawn (in rig space), read in `skeleton_updated` after SETTLE_FRAMES: the
## skeleton restores the poses the modifiers changed once it has drawn them.
func _drawn_poses(rigs: Array[CharacterRig]) -> Array[Dictionary]:
	for _i: int in range(SETTLE_FRAMES):
		await get_tree().process_frame
	var out: Array[Dictionary] = []
	var pending: Array[int] = [rigs.size()]
	for rig: CharacterRig in rigs:
		var poses: Dictionary[String, Transform3D] = {}
		out.append(poses)
		var skeleton: Skeleton3D = rig.get_skeleton()
		var grab: Callable = func() -> void:
			var to_rig: Transform3D = rig.global_transform.affine_inverse() * skeleton.global_transform
			for bone: int in range(skeleton.get_bone_count()):
				poses[skeleton.get_bone_name(bone)] = to_rig * skeleton.get_bone_global_pose(bone)
			pending[0] -= 1
		skeleton.skeleton_updated.connect(grab, CONNECT_ONE_SHOT)
	for _frame: int in range(30):
		if pending[0] <= 0:
			break
		await get_tree().process_frame
	return out


func _all_outfits() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append_array(OUTFITS_A)
	out.append_array(OUTFITS_B)
	out.append_array(OUTFITS_C)
	out.append_array(OUTFITS_D)
	out.append_array(OUTFITS_E)
	out.append_array(OUTFITS_F)
	out.append_array(OUTFITS_G)
	return out


func _look(outfit: Dictionary, index: int) -> CharacterAppearance:
	var look: CharacterAppearance = CharacterAppearance.new()
	look.body_type = outfit["body"]
	look.head_shape = String(outfit.get("head", CharacterCatalog.HERO_ID))
	look.face_id = String(outfit.get("face", CharacterCatalog.HERO_ID))
	look.lashes = bool(outfit.get("lashes", false))
	look.age = int(outfit.get("age", CharacterAge.DEFAULT_AGE))
	look.glasses_id = String(outfit.get("glasses", "none"))
	look.brow_relax = float(outfit.get("brow_relax", 0.0))
	look.brow_thickness = float(outfit.get("brow_thickness", CharacterAppearance.DEFAULT_BROW_THICKNESS))
	look.hoodie_id = outfit["top"]
	look.bottoms_id = outfit["bottoms"]
	look.shoes_id = outfit["shoes"]
	look.hoodie_color = outfit["main"]
	look.hoodie_accent_color = outfit["accent"]
	look.pants_color = outfit["pants"]
	look.shoe_primary_color = outfit["shoe"]
	look.shoe_sole_color = outfit["sole"]
	look.hat_id = "none"
	look.hair_id = String(outfit.get("hair", DEFAULT_HAIR))
	look.hair_color = outfit.get("hair_color", CharacterAppearance.DEFAULT_HAIR_COLOR)
	look.skin_color = CharacterPalettes.SKIN[(index * 3) % CharacterPalettes.SKIN.size()]
	return look


func _build_stage() -> Camera3D:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.20, 0.19, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.60, 0.58)
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var key: DirectionalLight3D = DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-34.0, 24.0, 0.0)
	key.light_energy = 1.25
	key.shadow_enabled = true
	add_child(key)
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-12.0, -140.0, 0.0)
	fill.light_energy = 0.45
	add_child(fill)
	var floor_mat: StandardMaterial3D = StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.30, 0.29, 0.28)
	floor_mat.roughness = 0.9
	var floor_mesh: PlaneMesh = PlaneMesh.new()
	floor_mesh.size = Vector2(30.0, 30.0)
	floor_mesh.material = floor_mat
	var floor_node: MeshInstance3D = MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	add_child(floor_node)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 30.0
	add_child(camera)
	camera.make_current()
	return camera
