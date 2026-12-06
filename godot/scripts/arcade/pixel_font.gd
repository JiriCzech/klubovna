class_name PixelFont
extends RefCounted
## The clubhouse's own pixel font (as on the posters, `tools/room_posters.py`): capitals, digits, a few
## signs and the Czech accents. A letter is 5 × 9 cells (two rows for the accent, seven for the letter);
## letters stand 6 cells apart. Lower case is drawn as upper case.

const CELLS_WIDE: int = 5
const CELLS_HIGH: int = 9
const ADVANCE: int = 6

const ROWS: Dictionary[String, String] = {
	"A": "01110 10001 10001 11111 10001 10001 10001", "B": "11110 10001 10001 11110 10001 10001 11110",
	"C": "01110 10001 10000 10000 10000 10001 01110", "D": "11110 10001 10001 10001 10001 10001 11110",
	"E": "11111 10000 10000 11110 10000 10000 11111", "F": "11111 10000 10000 11110 10000 10000 10000",
	"G": "01110 10001 10000 10111 10001 10001 01110", "H": "10001 10001 10001 11111 10001 10001 10001",
	"I": "11111 00100 00100 00100 00100 00100 11111", "J": "00111 00010 00010 00010 00010 10010 01100",
	"K": "10001 10010 10100 11000 10100 10010 10001", "L": "10000 10000 10000 10000 10000 10000 11111",
	"M": "10001 11011 10101 10101 10001 10001 10001", "N": "10001 11001 10101 10011 10001 10001 10001",
	"O": "01110 10001 10001 10001 10001 10001 01110", "P": "11110 10001 10001 11110 10000 10000 10000",
	"Q": "01110 10001 10001 10001 10101 10010 01101", "R": "11110 10001 10001 11110 10100 10010 10001",
	"S": "01111 10000 10000 01110 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100",
	"U": "10001 10001 10001 10001 10001 10001 01110", "V": "10001 10001 10001 10001 10001 01010 00100",
	"W": "10001 10001 10001 10101 10101 11011 10001", "X": "10001 10001 01010 00100 01010 10001 10001",
	"Y": "10001 10001 01010 00100 00100 00100 00100", "Z": "11111 00001 00010 00100 01000 10000 11111",
	"0": "01110 10001 10011 10101 11001 10001 01110", "1": "00100 01100 00100 00100 00100 00100 01110",
	"2": "01110 10001 00001 00010 00100 01000 11111", "3": "11110 00001 00001 01110 00001 00001 11110",
	"4": "00010 00110 01010 10010 11111 00010 00010", "5": "11111 10000 11110 00001 00001 10001 01110",
	"6": "00110 01000 10000 11110 10001 10001 01110", "7": "11111 00001 00010 00100 01000 01000 01000",
	"8": "01110 10001 10001 01110 10001 10001 01110", "9": "01110 10001 10001 01111 00001 00010 01100",
	":": "00000 00100 00100 00000 00100 00100 00000", "-": "00000 00000 00000 11111 00000 00000 00000",
	"!": "00100 00100 00100 00100 00100 00000 00100", ".": "00000 00000 00000 00000 00000 00000 00100",
	">": "10000 01000 00100 00010 00100 01000 10000", "<": "00001 00010 00100 01000 00100 00010 00001",
	" ": "00000 00000 00000 00000 00000 00000 00000", "?": "01110 10001 00001 00010 00100 00000 00100",
	"/": "00001 00010 00010 00100 01000 01000 10000", "+": "00000 00100 00100 11111 00100 00100 00000",
	"↑": "00100 01110 10101 00100 00100 00100 00100", "↓": "00100 00100 00100 00100 10101 01110 00100",
	"←": "00000 00100 01000 11111 01000 00100 00000", "→": "00000 00100 00010 11111 00010 00100 00000",
	"_": "00000 00000 00000 00000 00000 00000 11111",
	"=": "00000 00000 11111 00000 11111 00000 00000",
	"×": "00000 10001 01010 00100 01010 10001 00000",
}
## The two rows above a capital letter: its accent.
const ACCENTS: Dictionary[String, String] = {"acute": "00010 00100", "caron": "01010 00100", "ring": "00100 01010"}
const ACCENTED: Dictionary[String, Array] = {
	"Á": ["A", "acute"], "É": ["E", "acute"], "Í": ["I", "acute"], "Ó": ["O", "acute"], "Ú": ["U", "acute"], "Ý": ["Y", "acute"],
	"Č": ["C", "caron"], "Ě": ["E", "caron"], "Ř": ["R", "caron"], "Š": ["S", "caron"], "Ž": ["Z", "caron"], "Ň": ["N", "caron"],
	"Ď": ["D", "caron"], "Ť": ["T", "caron"], "Ů": ["U", "ring"],
}

static var _cache: Dictionary[String, PackedVector2Array] = {}


## The lit cells of a letter (x 0..4, y 0..8). Unknown letters are blank.
static func cells(letter: String) -> PackedVector2Array:
	if _cache.has(letter):
		return _cache[letter]
	# Built from strings: nothing of the constant tables is copied or changed (a duplicated constant packed
	# array once crashed the engine on append, faillog 2026-12-06).
	var top: String = "00000 00000"
	var base: String = letter
	if ACCENTED.has(letter):
		base = String(ACCENTED[letter][0])
		top = ACCENTS[String(ACCENTED[letter][1])]
	var rows: PackedStringArray = (top + " " + String(ROWS.get(base, ROWS[" "]))).split(" ")
	var out: PackedVector2Array = PackedVector2Array()
	for y: int in range(rows.size()):
		for x: int in range(rows[y].length()):
			if rows[y][x] == "1":
				out.append(Vector2(x, y))
	_cache[letter] = out
	return out


## Whether the font has this letter (after turning it to upper case).
static func has_letter(letter: String) -> bool:
	var upper: String = letter.to_upper()
	return ROWS.has(upper) or ACCENTED.has(upper)


static func text_width(text: String, cell: float) -> float:
	return maxf(text.length() * ADVANCE * cell - cell, 0.0)


static func text_height(cell: float) -> float:
	return CELLS_HIGH * cell


## Draws `text` with its top-left corner at `at`; a shadow one cell down and right when its alpha is above 0.
static func draw(canvas: CanvasItem, text: String, at: Vector2, cell: float, color: Color, shadow: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
	var upper: String = text.to_upper()
	for pass_index: int in range(2):
		var ink: Color = shadow if pass_index == 0 else color
		if ink.a <= 0.0:
			continue
		var offset: Vector2 = Vector2(cell, cell) if pass_index == 0 else Vector2.ZERO
		var x: float = at.x
		for index: int in range(upper.length()):
			for spot: Vector2 in cells(upper[index]):
				canvas.draw_rect(Rect2(Vector2(x, at.y) + spot * cell + offset, Vector2(cell, cell)), ink)
			x += ADVANCE * cell


## Draws `text` centred on `center_x`, its top at `top`.
static func draw_centered(canvas: CanvasItem, text: String, center_x: float, top: float, cell: float, color: Color,
		shadow: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
	draw(canvas, text, Vector2(roundf(center_x - text_width(text, cell) * 0.5), top), cell, color, shadow)
