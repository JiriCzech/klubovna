class_name CreatorLayout
extends RefCounted
## What the character creator offers and in which order (pure data, no nodes).
##
## A tab holds rows. Row kinds:
##   axis  : one archetype axis of the part catalog ("body", "head", "face") -> appearance property
##   slot  : the parts of one catalog slot ("hair", "hat", "top", ...)        -> appearance property
##   color : swatches of one CharacterPalettes palette                         -> appearance property
## `focus` is the camera framing of the tab: "body" or "face".
## `needs` hides a row unless the named slot property holds a real part (no hat -> no hat colours).

const TABS: Array[Dictionary] = [
	{
		"id": "body", "label": "Postava", "focus": "body",
		"rows": [
			{"kind": "axis", "axis": "body", "prop": "body_type", "label": "Typ postavy"},
			{"kind": "color", "palette": "skin", "prop": "skin_color", "label": "Pleť"},
		],
	},
	{
		"id": "head", "label": "Hlava", "focus": "face",
		"rows": [
			{"kind": "axis", "axis": "head", "prop": "head_shape", "label": "Tvar hlavy"},
			{"kind": "axis", "axis": "face", "prop": "face_id", "label": "Obličej"},
		],
	},
	{
		"id": "hair", "label": "Vlasy", "focus": "face",
		"rows": [
			{"kind": "slot", "slot": "hair", "prop": "hair_id", "label": "Účes"},
			{"kind": "color", "palette": "hair", "prop": "hair_color", "label": "Barva vlasů"},
		],
	},
	{
		"id": "extras", "label": "Doplňky", "focus": "face",
		"rows": [
			{"kind": "slot", "slot": "hat", "prop": "hat_id", "label": "Čepice"},
			{"kind": "color", "palette": "cloth", "prop": "hat_color_primary", "label": "Barva čepice", "needs": "hat"},
			{"kind": "color", "palette": "cloth", "prop": "hat_color_secondary", "label": "Druhá barva", "needs": "hat"},
			{"kind": "slot", "slot": "glasses", "prop": "glasses_id", "label": "Brýle"},
			{"kind": "color", "palette": "frame", "prop": "glasses_color", "label": "Obroučky", "needs": "glasses"},
		],
	},
	{
		"id": "clothes", "label": "Oblečení", "focus": "body",
		"rows": [
			{"kind": "slot", "slot": "top", "prop": "hoodie_id", "label": "Vršek"},
			{"kind": "color", "palette": "cloth", "prop": "hoodie_color", "label": "Barva vršku"},
			{"kind": "color", "palette": "cloth", "prop": "hoodie_accent_color", "label": "Doplňková barva"},
			{"kind": "slot", "slot": "bottoms", "prop": "bottoms_id", "label": "Kalhoty"},
			{"kind": "color", "palette": "cloth", "prop": "pants_color", "label": "Barva kalhot"},
			{"kind": "slot", "slot": "shoes", "prop": "shoes_id", "label": "Boty"},
			{"kind": "color", "palette": "cloth", "prop": "shoe_primary_color", "label": "Barva bot"},
			{"kind": "color", "palette": "sole", "prop": "shoe_sole_color", "label": "Podrážka"},
		],
	},
]

## Appearance property that holds the part of a slot (for `needs`).
const SLOT_PROPS: Dictionary[String, String] = {
	"hat": "hat_id", "glasses": "glasses_id", "hair": "hair_id",
	"top": "hoodie_id", "bottoms": "bottoms_id", "shoes": "shoes_id",
}

## The look a new player starts from: bare head with short hair, so every choice is visible at once.
const START_HAIR: String = "hair_short"
const START_HAT: String = "none"
const START_NAME: String = ""
