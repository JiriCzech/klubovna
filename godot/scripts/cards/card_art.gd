class_name CardArt
extends RefCounted
## The look of the clubhouse cards: one texture atlas with all faces, drawn by code when the table
## is set up, and the card meshes that use it. Our own art: flat shapes in the clubhouse colours.
##
## Atlas cells: 0..53 = card faces (card id), BACK = the back, BLANK = a face nobody may see yet.

const COLUMNS: int = 8
const ROWS: int = 7
const CELL: Vector2i = Vector2i(160, 224)
const BACK: int = 54
const BLANK: int = 55
## Card size in metres (width, height) and half its thickness.
const CARD_SIZE: Vector2 = Vector2(0.063, 0.088)
const HALF_THICKNESS: float = 0.0003

const PAPER: Color = Color(0.96, 0.93, 0.85)
const EDGE: Color = Color(0.55, 0.50, 0.42)
const RED: Color = Color(0.76, 0.15, 0.13)
const DARK: Color = Color(0.10, 0.20, 0.24)
const MUSTARD: Color = Color(0.85, 0.62, 0.16)
const BACK_RED: Color = Color(0.66, 0.12, 0.11)

const POWER_TEXT: Dictionary[int, String] = {
	CardDeck.Power.PEEK_OWN: "MRK K SOBĚ",
	CardDeck.Power.PEEK_OTHER: "MRK VEDLE",
	CardDeck.Power.SWAP: "VÝMĚNA",
}

static var _meshes: Dictionary[int, ArrayMesh] = {}


## UV rectangle of an atlas cell.
static func cell_rect(index: int) -> Rect2:
	@warning_ignore("integer_division")
	var cell: Vector2 = Vector2(index % COLUMNS, index / COLUMNS)
	return Rect2(cell / Vector2(COLUMNS, ROWS), Vector2.ONE / Vector2(COLUMNS, ROWS))


## Draws the atlas once in an off-screen viewport under `host` and returns it as a texture with mipmaps.
static func build_atlas(host: Node) -> Texture2D:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(CELL.x * COLUMNS, CELL.y * ROWS)
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var painter: Painter = Painter.new()
	painter.size = Vector2(viewport.size)
	viewport.add_child(painter)
	host.add_child(viewport)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = viewport.get_texture().get_image()
	viewport.queue_free()
	image.convert(Image.FORMAT_RGB8)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## A card lying flat: face towards +Y, top edge towards -Z, back towards -Y.
static func card_mesh(face: int) -> ArrayMesh:
	if _meshes.has(face):
		return _meshes[face]
	var w: float = CARD_SIZE.x * 0.5
	var h: float = CARD_SIZE.y * 0.5
	var t: float = HALF_THICKNESS
	var front: Rect2 = cell_rect(face)
	var back: Rect2 = cell_rect(BACK)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-w, t, -h), Vector3(w, t, -h), Vector3(w, t, h), Vector3(-w, t, h),
		Vector3(w, -t, -h), Vector3(-w, -t, -h), Vector3(-w, -t, h), Vector3(w, -t, h)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([
		Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		front.position, Vector2(front.end.x, front.position.y), front.end, Vector2(front.position.x, front.end.y),
		back.position, Vector2(back.end.x, back.position.y), back.end, Vector2(back.position.x, back.end.y)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_meshes[face] = mesh
	return mesh


static func card_material(atlas: Texture2D) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_texture = atlas
	material.roughness = 0.62
	# A little light of their own: a card held up against the lamp must still be readable.
	material.emission_enabled = true
	material.emission_texture = atlas
	material.emission = Color.WHITE
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	material.emission_energy_multiplier = 0.22
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return material


## Draws every atlas cell.
class Painter:
	extends Control

	func _draw() -> void:
		var font: Font = ThemeDB.fallback_font
		for card: int in range(CardDeck.CARD_COUNT):
			_face(font, card)
		_paper(_origin(CardArt.BLANK))
		_back(_origin(CardArt.BACK))

	func _origin(index: int) -> Vector2:
		@warning_ignore("integer_division")
		return Vector2(float((index % CardArt.COLUMNS) * CardArt.CELL.x), float((index / CardArt.COLUMNS) * CardArt.CELL.y))

	func _paper(o: Vector2) -> void:
		draw_rect(Rect2(o, Vector2(CardArt.CELL)), CardArt.EDGE)
		draw_rect(Rect2(o + Vector2(3.0, 3.0), Vector2(CardArt.CELL) - Vector2(6.0, 6.0)), CardArt.PAPER)

	func _back(o: Vector2) -> void:
		var cell: Vector2 = Vector2(CardArt.CELL)
		draw_rect(Rect2(o, cell), CardArt.PAPER)
		draw_rect(Rect2(o + Vector2(7.0, 7.0), cell - Vector2(14.0, 14.0)), CardArt.BACK_RED)
		draw_rect(Rect2(o + Vector2(16.0, 16.0), cell - Vector2(32.0, 32.0)), CardArt.PAPER, false, 3.0)
		_suit(o + cell * 0.5, 44.0, CardDeck.Suit.DIAMONDS, CardArt.PAPER)
		_suit(o + cell * 0.5, 17.0, CardDeck.Suit.DIAMONDS, CardArt.BACK_RED)

	func _face(font: Font, card: int) -> void:
		var o: Vector2 = _origin(card)
		var width: float = float(CardArt.CELL.x)
		_paper(o)
		var ink: Color = CardArt.RED if CardDeck.is_red(card) else CardArt.DARK
		var value_text: String = ""
		if CardDeck.is_joker(card):
			_star(o + Vector2(width * 0.5, 96.0), 52.0, CardArt.MUSTARD if card == CardDeck.JOKER_A else CardArt.DARK)
			draw_string(font, o + Vector2(0.0, 186.0), "ŽOLÍK", HORIZONTAL_ALIGNMENT_CENTER, width, 26, ink)
			value_text = "0"
		else:
			var label: String = CardDeck.rank_label(card)
			draw_string(font, o + Vector2(0.0, 122.0), label, HORIZONTAL_ALIGNMENT_CENTER, width, 92, ink)
			_suit(o + Vector2(width * 0.5, 158.0), 24.0, CardDeck.suit(card), ink)
			draw_string(font, o + Vector2(11.0, 36.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 28, ink)
			_suit(o + Vector2(22.0, 52.0), 8.0, CardDeck.suit(card), ink)
			if CardDeck.rank(card) == 1 or CardDeck.rank(card) > 10:
				value_text = str(CardDeck.rank(card))
		if not value_text.is_empty():
			draw_string(font, o + Vector2(0.0, 34.0), value_text, HORIZONTAL_ALIGNMENT_RIGHT, width - 12.0, 22, CardArt.EDGE)
		var power: int = CardDeck.power(card)
		if CardArt.POWER_TEXT.has(power):
			draw_rect(Rect2(o + Vector2(14.0, 190.0), Vector2(width - 28.0, 24.0)), ink)
			draw_string(font, o + Vector2(0.0, 208.0), CardArt.POWER_TEXT[power], HORIZONTAL_ALIGNMENT_CENTER, width, 16, CardArt.PAPER)

	func _suit(c: Vector2, s: float, suit: int, color: Color) -> void:
		match suit:
			CardDeck.Suit.DIAMONDS:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, -s), c + Vector2(0.72 * s, 0.0), c + Vector2(0.0, s), c + Vector2(-0.72 * s, 0.0)]), color)
			CardDeck.Suit.HEARTS:
				draw_circle(c + Vector2(-0.46 * s, -0.36 * s), 0.5 * s, color)
				draw_circle(c + Vector2(0.46 * s, -0.36 * s), 0.5 * s, color)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-0.93 * s, -0.16 * s), c + Vector2(0.93 * s, -0.16 * s), c + Vector2(0.0, s)]), color)
			CardDeck.Suit.SPADES:
				draw_circle(c + Vector2(-0.46 * s, 0.22 * s), 0.5 * s, color)
				draw_circle(c + Vector2(0.46 * s, 0.22 * s), 0.5 * s, color)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-0.93 * s, 0.02 * s), c + Vector2(0.0, -s), c + Vector2(0.93 * s, 0.02 * s)]), color)
				draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, 0.2 * s), c + Vector2(0.34 * s, s), c + Vector2(-0.34 * s, s)]), color)
			CardDeck.Suit.CLUBS:
				draw_circle(c + Vector2(0.0, -0.48 * s), 0.44 * s, color)
				draw_circle(c + Vector2(-0.5 * s, 0.18 * s), 0.44 * s, color)
				draw_circle(c + Vector2(0.5 * s, 0.18 * s), 0.44 * s, color)
				draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, 0.0), c + Vector2(0.34 * s, s), c + Vector2(-0.34 * s, s)]), color)

	func _star(c: Vector2, s: float, color: Color) -> void:
		var points: PackedVector2Array = PackedVector2Array()
		for index: int in range(10):
			var radius: float = s if index % 2 == 0 else s * 0.45
			points.append(c + Vector2(0.0, -radius).rotated(float(index) * TAU / 10.0))
		draw_colored_polygon(points, color)
