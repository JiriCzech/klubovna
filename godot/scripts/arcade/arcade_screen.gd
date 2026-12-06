class_name ArcadeScreen
extends Control
## What the arcade shows (200 × 240 px, drawn in code, pixel look): the attract loop (title, best scores,
## a demo game played by the autopilot), the game "Jiskra" (`SparkGame`), game over, three letters for a
## new best score (`ArcadeScores`) and the table with the new entry lit.
##
## Input comes as actions from `ArcadeMachine`: `hold(action, down)` for left, right, fire; `press(action)`
## for start, up, down, left, right, fire, back; `type_letter(letter)` for the name.

signal sound_requested(sound: StringName)
## A score went into the table at `place` (0 = best) and was saved.
signal score_saved(place: int, score: int)

enum State {ATTRACT, PLAYING, PAUSED, OVER, NAME, TABLE}

const SIZE: Vector2i = Vector2i(200, 240)
const PAGE_SEC: Array[float] = [7.0, 6.0, 16.0]      # attract pages: title, table, demo
const OVER_SEC: float = 2.6
const TABLE_SEC: float = 9.0
const COL_BG_TOP: Color = Color(0.03, 0.04, 0.12)
const COL_BG_LOW: Color = Color(0.08, 0.09, 0.22)
const COL_TEXT: Color = Color(0.96, 0.94, 0.86)
const COL_DIM: Color = Color(0.55, 0.60, 0.78)
const COL_GOLD: Color = Color(1.0, 0.78, 0.27)
const COL_ORANGE: Color = Color(0.98, 0.52, 0.16)
const COL_RED: Color = Color(0.88, 0.25, 0.16)
const COL_ICE: Color = Color(0.70, 0.88, 1.0)
const COL_SNOW: Color = Color(0.92, 0.96, 1.0)
const COL_SHADOW: Color = Color(0.0, 0.0, 0.0, 0.7)

var state: State = State.ATTRACT
var game: SparkGame = null
var scores: ArcadeScores = null
## The autopilot plays the game the player started (tests only).
var autoplay: bool = false
## Attract page (0 title, 1 table, 2 demo) and how long it has been shown.
var page: int = 0
var page_time: float = 0.0
## The name being entered and which of its three letters is selected.
var name_letters: PackedInt32Array = PackedInt32Array([0, 0, 0])
var name_slot: int = 0
## The place of the last entry put into the table (lit in the table), -1 = none.
var last_place: int = -1

var _held: Dictionary[StringName, bool] = {&"left": false, &"right": false, &"fire": false}
var _state_time: float = 0.0
var _demo: SparkGame = null
var _clock: float = 0.0
var _snow: Array[Vector3] = []          # background snow: x, y, speed
var _bits: Array[Dictionary] = []       # particles: pos, vel, life, color
var _shake: float = 0.0
var _seed_counter: int = 0


func _ready() -> void:
	size = Vector2(SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77
	for index: int in range(46):
		_snow.append(Vector3(rng.randf_range(0.0, SIZE.x), rng.randf_range(0.0, SIZE.y), rng.randf_range(6.0, 22.0)))
	if scores == null:
		scores = ArcadeScores.new()
		scores.load_file()


## Every frame (also while nobody plays: the attract loop runs in the room).
func tick(delta: float) -> void:
	_clock += delta
	_state_time += delta
	_shake = maxf(_shake - delta * 3.0, 0.0)
	for flake: int in range(_snow.size()):
		var s: Vector3 = _snow[flake]
		s.y += s.z * delta
		s.x += sin(_clock * 0.7 + float(flake)) * 4.0 * delta
		if s.y > SIZE.y:
			s.y = -2.0
		_snow[flake] = s
	_tick_bits(delta)
	match state:
		State.ATTRACT:
			_tick_attract(delta)
		State.PLAYING:
			if autoplay:
				var pick: Dictionary = game.autopilot()
				game.set_input(bool(pick["left"]), bool(pick["right"]), bool(pick["fire"]))
			else:
				game.set_input(_held[&"left"], _held[&"right"], _held[&"fire"])
			_react(game.update(delta), true)
			if game.over:
				_set_state(State.OVER)
		State.OVER:
			if _state_time >= OVER_SEC:
				_after_game()
		State.TABLE:
			if _state_time >= TABLE_SEC:
				_to_attract()
	queue_redraw()


func is_playing() -> bool:
	return state == State.PLAYING


## A new game with a seed (-1: a new one each time).
func start_game(seed_value: int = -1) -> void:
	_seed_counter += 1
	game = SparkGame.new(int(Time.get_ticks_usec()) + _seed_counter if seed_value < 0 else seed_value)
	_bits.clear()
	_set_state(State.PLAYING)
	sound_requested.emit(&"arcade_start")


## The player left the arcade: a running game waits.
func pause() -> void:
	if state == State.PLAYING:
		_set_state(State.PAUSED)
	for action: StringName in _held:
		_held[action] = false


func hold(action: StringName, down: bool) -> void:
	if _held.has(action):
		_held[action] = down


func press(action: StringName) -> void:
	match state:
		State.ATTRACT, State.TABLE:
			if action == &"start" or action == &"fire":
				start_game()
		State.PAUSED:
			if action == &"start" or action == &"fire":
				_set_state(State.PLAYING)
		State.OVER:
			if action == &"start" and _state_time > 0.6:
				_after_game()
		State.NAME:
			_name_action(action)


## A letter typed on the keyboard while the name is entered: it goes into the selected slot.
func type_letter(letter: String) -> void:
	if state != State.NAME:
		return
	var at: int = ArcadeScores.LETTERS.find(letter.to_upper())
	if at < 0:
		return
	name_letters[name_slot] = at
	_name_action(&"fire")


## The name as entered so far (three letters).
func entered_name() -> String:
	var out: String = ""
	for at: int in name_letters:
		out += ArcadeScores.LETTERS[at]
	return out


## What the player can do now, for the prompt under the screen.
func hint() -> String:
	match state:
		State.PLAYING:
			return "[←→] Pohyb    [Mezerník] Střelba"
		State.PAUSED:
			return "[Enter] Pokračovat"
		State.NAME:
			return "[↑↓] Písmeno    [←→] Posun    [Enter] Potvrdit"
		State.OVER:
			return ""
		_:
			return "[Enter] Hrát"


# --------------------------------------------------------------------------------------------

func _set_state(next: State) -> void:
	state = next
	_state_time = 0.0


func _to_attract() -> void:
	_set_state(State.ATTRACT)
	page = 0
	page_time = 0.0
	_demo = null


func _tick_attract(delta: float) -> void:
	page_time += delta
	if page == 2:
		if _demo == null:
			_seed_counter += 1
			_demo = SparkGame.new(9000 + _seed_counter)
		var pick: Dictionary = _demo.autopilot()
		_demo.set_input(bool(pick["left"]), bool(pick["right"]), bool(pick["fire"]))
		_react(_demo.update(delta), false)
	if page_time >= PAGE_SEC[page] or (page == 2 and _demo != null and _demo.over):
		page = (page + 1) % PAGE_SEC.size()
		page_time = 0.0
		_demo = null
		_bits.clear()


func _after_game() -> void:
	if scores.qualifies(game.score):
		name_letters = PackedInt32Array([0, 0, 0])
		name_slot = 0
		_set_state(State.NAME)
		sound_requested.emit(&"arcade_record")
	else:
		last_place = -1
		_set_state(State.TABLE)


func _name_action(action: StringName) -> void:
	var count: int = ArcadeScores.LETTERS.length()
	match action:
		&"up":
			name_letters[name_slot] = (name_letters[name_slot] + 1) % count
			sound_requested.emit(&"arcade_blip")
		&"down":
			name_letters[name_slot] = (name_letters[name_slot] - 1 + count) % count
			sound_requested.emit(&"arcade_blip")
		&"left", &"back":
			name_slot = maxi(name_slot - 1, 0)
			sound_requested.emit(&"arcade_blip")
		&"right":
			name_slot = mini(name_slot + 1, ArcadeScores.NAME_LENGTH - 1)
			sound_requested.emit(&"arcade_blip")
		&"fire", &"start":
			if name_slot < ArcadeScores.NAME_LENGTH - 1:
				name_slot += 1
				sound_requested.emit(&"arcade_blip")
			else:
				last_place = scores.insert(entered_name(), game.score, game.wave)
				scores.save_file()
				score_saved.emit(last_place, game.score)
				sound_requested.emit(&"arcade_saved")
				_set_state(State.TABLE)


## Sounds and particles for what the game reported (`loud`: the player's game; the demo is quieter).
func _react(happened: Array[Dictionary], loud: bool) -> void:
	for event: Dictionary in happened:
		var at: Vector2 = event.get("pos", Vector2.ZERO)
		match String(event["type"]):
			"shot":
				if loud:
					sound_requested.emit(&"arcade_shot")
			"split":
				_burst(at, COL_SNOW, 8 + 3 * int(event["size"]))
				if loud:
					sound_requested.emit(&"arcade_split")
			"melt":
				_burst(at, COL_ICE, 7)
				if loud:
					sound_requested.emit(&"arcade_melt")
			"icicle":
				_burst(at, COL_ICE, 9)
				if loud:
					sound_requested.emit(&"arcade_melt")
			"hit":
				_burst(at, COL_GOLD, 3)
			"log":
				_burst(at, COL_ORANGE, 14)
				if loud:
					sound_requested.emit(&"arcade_log")
			"frost":
				_burst(Vector2(at.x, SparkGame.GROUND_Y), COL_SNOW, 4)
			"flame_lost":
				_burst(at, COL_RED, 20)
				_shake = 1.0
				if loud:
					sound_requested.emit(&"arcade_lost")
			"over":
				if loud:
					sound_requested.emit(&"arcade_over")


func _burst(at: Vector2, color: Color, count: int) -> void:
	for index: int in range(count):
		var angle: float = TAU * float(index) / float(count) + randf() * 0.6
		_bits.append({"pos": at, "vel": Vector2(cos(angle), sin(angle)) * randf_range(20.0, 60.0), "life": randf_range(0.25, 0.6), "color": color})


func _tick_bits(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for bit: Dictionary in _bits:
		bit["life"] = float(bit["life"]) - delta
		if float(bit["life"]) <= 0.0:
			continue
		bit["vel"] = (bit["vel"] as Vector2) + Vector2(0.0, 70.0 * delta)
		bit["pos"] = (bit["pos"] as Vector2) + (bit["vel"] as Vector2) * delta
		kept.append(bit)
	_bits = kept


# --------------------------------------------------------------------------------------------
# Drawing
# --------------------------------------------------------------------------------------------

func _draw() -> void:
	var shake: Vector2 = Vector2(sin(_clock * 71.0), cos(_clock * 53.0)) * 2.0 * _shake
	draw_set_transform(shake.round())
	_draw_background()
	match state:
		State.ATTRACT:
			match page:
				0:
					_draw_title()
				1:
					_draw_table("NEJLEPŠÍ JISKRY", -1)
				2:
					if _demo != null:
						_draw_game(_demo)
					PixelFont.draw_centered(self, "DEMO", SIZE.x * 0.5, 92.0, 2.0, COL_GOLD, COL_SHADOW)
					if fmod(_clock, 1.0) < 0.6:
						PixelFont.draw_centered(self, "STISKNI ENTER", SIZE.x * 0.5, 116.0, 1.0, COL_TEXT, COL_SHADOW)
		State.PLAYING, State.PAUSED, State.OVER:
			_draw_game(game)
			if state == State.PAUSED:
				_draw_panel(Rect2(40.0, 96.0, 120.0, 40.0))
				PixelFont.draw_centered(self, "PAUZA", SIZE.x * 0.5, 102.0, 2.0, COL_GOLD, COL_SHADOW)
				PixelFont.draw_centered(self, "ENTER = DÁL", SIZE.x * 0.5, 124.0, 1.0, COL_TEXT)
			elif state == State.OVER:
				_draw_panel(Rect2(30.0, 90.0, 140.0, 48.0))
				PixelFont.draw_centered(self, "KONEC HRY", SIZE.x * 0.5, 98.0, 2.0, COL_RED, COL_SHADOW)
				PixelFont.draw_centered(self, "SKÓRE %d" % game.score, SIZE.x * 0.5, 122.0, 1.0, COL_TEXT)
		State.NAME:
			_draw_name()
		State.TABLE:
			_draw_table("NEJLEPŠÍ JISKRY", last_place)
	draw_set_transform(Vector2.ZERO)


func _draw_background() -> void:
	var bands: int = 12
	for band: int in range(bands):
		var t: float = float(band) / float(bands - 1)
		draw_rect(Rect2(0.0, SIZE.y * band / float(bands), SIZE.x, SIZE.y / float(bands) + 1.0), COL_BG_TOP.lerp(COL_BG_LOW, t))
	for s: Vector3 in _snow:
		var shade: float = clampf(s.z / 22.0, 0.3, 1.0)
		draw_rect(Rect2(Vector2(s.x, s.y).floor(), Vector2.ONE), Color(0.6, 0.66, 0.9, shade * 0.8))


func _draw_panel(rect: Rect2) -> void:
	draw_rect(rect, Color(0.02, 0.02, 0.08, 0.86))
	draw_rect(rect, COL_ICE, false, 1.0)


func _draw_title() -> void:
	PixelFont.draw_centered(self, "JISKRA", SIZE.x * 0.5, 34.0, 4.0, COL_GOLD, Color(0.55, 0.14, 0.08))
	_draw_spark(Vector2(SIZE.x * 0.5, 120.0), 2.2, false)
	for side: float in [-1.0, 1.0]:
		_draw_flake(Vector2(SIZE.x * 0.5 + side * 58.0, 108.0 + sin(_clock * 1.3 + side) * 6.0), 3, _clock * side)
	PixelFont.draw_centered(self, "ZASTAV ZIMU!", SIZE.x * 0.5, 156.0, 1.0, COL_ICE, COL_SHADOW)
	if fmod(_clock, 1.0) < 0.6:
		PixelFont.draw_centered(self, "STISKNI ENTER", SIZE.x * 0.5, 184.0, 1.0, COL_TEXT, COL_SHADOW)
	if scores != null and scores.best() > 0:
		PixelFont.draw_centered(self, "REKORD %d" % scores.best(), SIZE.x * 0.5, 212.0, 1.0, COL_DIM)


func _draw_table(title: String, lit: int) -> void:
	PixelFont.draw_centered(self, title, SIZE.x * 0.5, 14.0, 1.0, COL_GOLD, COL_SHADOW)
	draw_rect(Rect2(24.0, 28.0, SIZE.x - 48.0, 1.0), COL_DIM)
	for row: int in range(ArcadeScores.MAX_ENTRIES):
		var y: float = 38.0 + row * 17.0
		var color: Color = COL_TEXT if row % 2 == 0 else COL_ICE
		var entry_name: String = "---"
		var points: String = "-"
		if row < scores.entries.size():
			entry_name = String(scores.entries[row]["name"])
			points = str(int(scores.entries[row]["score"]))
		if row == lit:
			color = COL_GOLD if fmod(_clock, 0.5) < 0.3 else COL_ORANGE
			draw_rect(Rect2(20.0, y - 3.0, SIZE.x - 40.0, 14.0), Color(0.35, 0.18, 0.05, 0.55))
		PixelFont.draw(self, "%2d." % (row + 1), Vector2(26.0, y), 1.0, color)
		PixelFont.draw(self, entry_name, Vector2(62.0, y), 1.0, color)
		PixelFont.draw(self, points, Vector2(SIZE.x - 26.0 - PixelFont.text_width(points, 1.0), y), 1.0, color)
	if state == State.TABLE and fmod(_clock, 1.0) < 0.6:
		PixelFont.draw_centered(self, "ENTER = NOVÁ HRA", SIZE.x * 0.5, 216.0, 1.0, COL_DIM)


func _draw_name() -> void:
	PixelFont.draw_centered(self, "NOVÝ REKORD!", SIZE.x * 0.5, 30.0, 2.0, COL_GOLD, Color(0.55, 0.14, 0.08))
	PixelFont.draw_centered(self, "SKÓRE %d" % game.score, SIZE.x * 0.5, 62.0, 1.0, COL_TEXT)
	PixelFont.draw_centered(self, "TVOJE ZNAČKA", SIZE.x * 0.5, 88.0, 1.0, COL_ICE)
	var cell: float = 4.0
	var gap: float = 34.0
	var left: float = SIZE.x * 0.5 - gap
	for slot: int in range(ArcadeScores.NAME_LENGTH):
		var center: float = left + gap * slot
		var letter: String = ArcadeScores.LETTERS[name_letters[slot]]
		var selected: bool = slot == name_slot
		var color: Color = COL_GOLD if selected else COL_TEXT
		PixelFont.draw(self, letter, Vector2(center - PixelFont.text_width(letter, cell) * 0.5, 110.0), cell, color, COL_SHADOW)
		if selected and fmod(_clock, 0.6) < 0.4:
			draw_rect(Rect2(center - 11.0, 152.0, 22.0, 2.0), COL_GOLD)
			# The arrow's lit rows (2..8) land at 103..109: under the label (ends at 96), over the letter (starts at 118).
			PixelFont.draw_centered(self, "↑", center, 101.0, 1.0, COL_DIM)
			PixelFont.draw_centered(self, "↓", center, 158.0, 1.0, COL_DIM)
	PixelFont.draw_centered(self, "↑↓ PÍSMENO  ENTER DÁL", SIZE.x * 0.5, 196.0, 1.0, COL_DIM)


func _draw_game(of: SparkGame) -> void:
	# Ground and the frost piling up on it.
	var ground: float = SparkGame.GROUND_Y
	var drift: float = 2.0 + 7.0 * float(of.frost) / float(SparkGame.FROST_FULL)
	draw_rect(Rect2(0.0, ground, SIZE.x, SIZE.y - ground), Color(0.78, 0.84, 0.96))
	for x: int in range(0, SIZE.x, 4):
		var bump: float = drift * (0.6 + 0.4 * sin(float(x) * 0.21 + 1.3))
		draw_rect(Rect2(float(x), ground - bump, 4.0, bump + 1.0), COL_SNOW)
	for faller: SparkGame.Faller in of.fallers:
		match faller.kind:
			&"flake":
				_draw_flake(faller.pos, faller.size, faller.phase)
			&"icicle":
				var p: Vector2 = faller.pos.round()
				draw_colored_polygon(PackedVector2Array([p + Vector2(-3.0, -7.0), p + Vector2(3.0, -7.0), p + Vector2(0.0, 8.0)]), COL_ICE)
				draw_rect(Rect2(p + Vector2(-1.0, -6.0), Vector2(1.0, 8.0)), COL_SNOW)
			&"log":
				var q: Vector2 = faller.pos.round()
				draw_rect(Rect2(q + Vector2(-8.0, -4.0), Vector2(16.0, 8.0)), Color(0.48, 0.28, 0.14))
				draw_rect(Rect2(q + Vector2(-8.0, -4.0), Vector2(16.0, 2.0)), Color(0.62, 0.38, 0.20))
				draw_rect(Rect2(q + Vector2(6.0, -4.0), Vector2(3.0, 8.0)), Color(0.86, 0.66, 0.42))
				draw_rect(Rect2(q + Vector2(7.0, -2.0), Vector2(1.0, 4.0)), Color(0.60, 0.40, 0.22))
	for shot: Vector2 in of.shots:
		draw_rect(Rect2(shot.round() + Vector2(-1.0, -3.0), Vector2(3.0, 6.0)), COL_ORANGE)
		draw_rect(Rect2(shot.round() + Vector2(0.0, -3.0), Vector2(1.0, 4.0)), Color(1.0, 0.95, 0.70))
	if not of.over and (of.safe_left <= 0.0 or fmod(of.safe_left, 0.2) < 0.12):
		_draw_spark(Vector2(of.player_x, SparkGame.PLAYER_Y), 1.0, of.is_triple())
	for bit: Dictionary in _bits:
		var color: Color = bit["color"]
		color.a = clampf(float(bit["life"]) * 3.0, 0.0, 1.0)
		draw_rect(Rect2((bit["pos"] as Vector2).floor(), Vector2.ONE * 2.0), color)
	# HUD.
	draw_rect(Rect2(0.0, 0.0, SIZE.x, 13.0), Color(0.0, 0.0, 0.05, 0.6))
	PixelFont.draw(self, "%06d" % of.score, Vector2(4.0, 2.0), 1.0, COL_GOLD)
	PixelFont.draw_centered(self, "VLNA %d" % of.wave, SIZE.x * 0.5, 2.0, 1.0, COL_ICE)
	for life: int in range(SparkGame.START_FLAMES):
		var lit: bool = life < of.flames
		var at: Vector2 = Vector2(SIZE.x - 10.0 - 10.0 * life, 7.0)
		if lit:
			_draw_spark(at, 0.45, false)
		else:
			draw_rect(Rect2(at + Vector2(-1.0, -1.0), Vector2(2.0, 3.0)), Color(0.3, 0.3, 0.4))
	# Frost bar under the ground line.
	var full: float = float(of.frost) / float(SparkGame.FROST_FULL)
	draw_rect(Rect2(4.0, SIZE.y - 6.0, SIZE.x - 8.0, 3.0), Color(0.3, 0.36, 0.5))
	draw_rect(Rect2(4.0, SIZE.y - 6.0, (SIZE.x - 8.0) * full, 3.0), Color(0.36, 0.62, 1.0) if full < 0.75 else Color(0.85, 0.95, 1.0))
	if of.is_triple():
		PixelFont.draw(self, "3×", Vector2(4.0, 16.0), 1.0, COL_ORANGE)
	if of.banner_left > 0.0 and not of.over:
		PixelFont.draw_centered(self, "VLNA %d" % of.wave, SIZE.x * 0.5, 100.0, 3.0, COL_ICE, COL_SHADOW)


## The spark: a flickering flame, `scale` 1 = the player's size (about 11 × 15 px).
func _draw_spark(center: Vector2, scale_by: float, hot: bool) -> void:
	var flicker: float = sin(_clock * 23.0) * 0.8 + sin(_clock * 37.0 + 1.0) * 0.5
	var layers: Array[Array] = [[COL_RED, 1.0], [COL_ORANGE, 0.74], [COL_GOLD, 0.5], [Color(1.0, 0.97, 0.85), 0.26]]
	if hot:
		layers[0][0] = Color(1.0, 0.35, 0.65)
	for layer: Array in layers:
		var k: float = float(layer[1]) * scale_by
		var top: Vector2 = center + Vector2(flicker * 0.6 * k, -9.0 * k - flicker * k)
		var points: PackedVector2Array = PackedVector2Array([top, center + Vector2(3.5 * k, -2.5 * k), center + Vector2(5.5 * k, 2.5 * k),
				center + Vector2(3.0 * k, 6.5 * k), center + Vector2(0.0, 7.5 * k), center + Vector2(-3.0 * k, 6.5 * k),
				center + Vector2(-5.5 * k, 2.5 * k), center + Vector2(-3.5 * k, -2.5 * k)])
		draw_colored_polygon(points, layer[0] as Color)


func _draw_flake(center: Vector2, flake_size: int, spin: float) -> void:
	var radius: float = SparkGame.FLAKE_RADIUS.get(flake_size, 4.0)
	var c: Vector2 = center.round()
	var color: Color = COL_SNOW if flake_size > 1 else COL_ICE
	for arm: int in range(6):
		var angle: float = spin * 0.6 + TAU * arm / 6.0
		var tip: Vector2 = c + Vector2(cos(angle), sin(angle)) * radius
		draw_line(c, tip, color, 1.0 if flake_size < 3 else 2.0)
		if flake_size >= 2:
			var mid: Vector2 = c + Vector2(cos(angle), sin(angle)) * radius * 0.6
			for side: float in [-0.6, 0.6]:
				draw_line(mid, mid + Vector2(cos(angle + side), sin(angle + side)) * radius * 0.35, color, 1.0)
	draw_rect(Rect2(c - Vector2.ONE, Vector2.ONE * 2.0), Color(1.0, 1.0, 1.0))
