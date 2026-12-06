class_name CharacterPalettes
extends RefCounted
## Colour choices for the character creator and the NPC generator (pure data).
## The first entry of each palette is the default of CharacterAppearance.

const SKIN: Array[Color] = [
	Color(0.89, 0.69, 0.56), Color(0.96, 0.80, 0.69), Color(0.82, 0.62, 0.48), Color(0.74, 0.54, 0.40),
	Color(0.62, 0.43, 0.31), Color(0.50, 0.34, 0.24), Color(0.38, 0.25, 0.18), Color(0.27, 0.18, 0.13),
]

const HAIR: Array[Color] = [
	Color(0.35, 0.22, 0.14), Color(0.09, 0.07, 0.06), Color(0.22, 0.14, 0.09), Color(0.52, 0.33, 0.18),
	Color(0.72, 0.53, 0.28), Color(0.86, 0.72, 0.45), Color(0.60, 0.22, 0.12), Color(0.62, 0.62, 0.62),
	Color(0.25, 0.42, 0.70), Color(0.78, 0.35, 0.55), Color(0.80, 0.80, 0.78), Color(0.93, 0.92, 0.89),
]

const CLOTH: Array[Color] = [
	Color(0.34, 0.37, 0.42), Color(0.21, 0.21, 0.22), Color(0.64, 0.65, 0.66), Color(0.85, 0.84, 0.80),
	Color(0.70, 0.20, 0.18), Color(0.85, 0.48, 0.15), Color(0.80, 0.65, 0.20), Color(0.16, 0.38, 0.27),
	Color(0.13, 0.45, 0.48), Color(0.20, 0.36, 0.62), Color(0.42, 0.28, 0.55), Color(0.82, 0.50, 0.60),
]

const SOLE: Array[Color] = [
	Color(0.84, 0.82, 0.76), Color(0.93, 0.93, 0.91), Color(0.12, 0.12, 0.13), Color(0.70, 0.52, 0.32),
]

const FRAME: Array[Color] = [
	Color(0.10, 0.10, 0.11), Color(0.36, 0.22, 0.12), Color(0.72, 0.58, 0.30), Color(0.65, 0.15, 0.15),
	Color(0.15, 0.28, 0.55), Color(0.90, 0.90, 0.88),
]

const BY_NAME: Dictionary[String, Array] = {
	"skin": SKIN, "hair": HAIR, "cloth": CLOTH, "sole": SOLE, "frame": FRAME,
}


static func colors(palette: String) -> Array[Color]:
	var out: Array[Color] = []
	out.assign(BY_NAME.get(palette, CLOTH))
	return out


## Index of the palette colour closest to `color`.
static func nearest(palette: String, color: Color) -> int:
	var best: int = 0
	var best_dist: float = INF
	var options: Array[Color] = colors(palette)
	for i: int in range(options.size()):
		var c: Color = options[i]
		var dist: float = (c.r - color.r) ** 2 + (c.g - color.g) ** 2 + (c.b - color.b) ** 2
		if dist < best_dist:
			best_dist = dist
			best = i
	return best
