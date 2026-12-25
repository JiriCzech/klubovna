class_name ArcadeScreen
extends Control
## What the arcade shows (200 × 240 px, drawn in code, neon arcade look on a black screen): the attract loop
## (title, best scores, a demo game played by the autopilot), the game "Vesmírná hlídka" (the rules are
## `SparkGame`: the ship is the spark, the crystals are the flakes, the plasma bolts are the icicles, the
## capsule is the log and the shield is the frost bar turned round), game over, three letters for a new best
## score (`ArcadeScores`), the table with the new entry lit, and the boot test after the power comes back.
##
## Input comes as actions from `ArcadeMachine`: `hold(action, down)` for left, right, fire; `press(action)`
## for start, up, down, left, right, fire, back; `type_letter(letter)` for the name. `power_off()` and
## `power_on()` follow the arcade's plug.

signal sound_requested(sound: StringName)
## A score went into the table at `place` (0 = best) and was saved.
signal score_saved(place: int, score: int)

enum State {ATTRACT, PLAYING, PAUSED, OVER, NAME, TABLE, OFF, BOOT}

const TITLE: String = "VESMÍRNÁ HLÍDKA"
const SIZE: Vector2i = Vector2i(200, 240)
const TITLE_KEYS: String = "←→ POHYB  MEZERNÍK STŘELBA"
const PAGE_SEC: Array[float] = [7.0, 6.0, 16.0]      # attract pages: title, table, demo
const OVER_SEC: float = 2.6
const TABLE_SEC: float = 9.0
## The boot test: memory lines one after another, then the colour bars.
const BOOT_LINES: PackedStringArray = ["RAM ....... OK", "ROM ....... OK", "ZVUK ...... OK", "OBRAZ ..... OK"]
const BOOT_LINE_SEC: float = 0.32
const BOOT_BARS_SEC: float = 0.9
const BOOT_SEC: float = 0.5 + BOOT_LINE_SEC * 4.0 + BOOT_BARS_SEC

const COL_BG: Color = Color(0.0, 0.0, 0.006)
const COL_WHITE: Color = Color(1.0, 1.0, 1.0)
const COL_CYAN: Color = Color(0.20, 0.95, 1.0)
const COL_MAGENTA: Color = Color(1.0, 0.22, 0.86)
const COL_LIME: Color = Color(0.55, 1.0, 0.28)
const COL_YELLOW: Color = Color(1.0, 0.90, 0.22)
const COL_ORANGE: Color = Color(1.0, 0.52, 0.12)
const COL_RED: Color = Color(1.0, 0.18, 0.24)
const COL_VIOLET: Color = Color(0.58, 0.36, 1.0)
const COL_DIM: Color = Color(0.46, 0.40, 0.80)
const COL_GRID: Color = Color(0.80, 0.12, 0.85, 0.30)
const COL_SHADOW: Color = Color(0.0, 0.0, 0.0, 0.85)
## Crystal colours by size (3 big, 2 middle, 1 small).
const CRYSTAL: Dictionary[int, Color] = {3: COL_MAGENTA, 2: COL_ORANGE, 1: COL_YELLOW}
const CRYSTAL_SIDES: Dictionary[int, int] = {3: 6, 2: 5, 1: 4}
## The rows of the score table cycle through these.
const RAINBOW: Array[Color] = [COL_RED, COL_ORANGE, COL_YELLOW, COL_LIME, COL_CYAN, COL_VIOLET, COL_MAGENTA]
## Where the planet's surface starts; the neon floor grid runs from HORIZON down to it.
const HORIZON: float = 186.0
## Falling speeds of the three star layers (px/s): far, middle, near.
const STAR_SPEEDS: PackedFloat32Array = [8.0, 16.0, 30.0]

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
var _stars: Array[Vector3] = []         # x, y, layer speed
var _bits: Array[Dictionary] = []       # sparks: pos, vel, life, color
var _rings: Array[Dictionary] = []      # blast rings: pos, radius, grow, life, color
var _shake: float = 0.0
var _seed_counter: int = 0
var _boot_lines_shown: int = 0


func _ready() -> void:
	size = Vector2(SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77
	for index: int in range(60):
		_stars.append(Vector3(rng.randf_range(0.0, SIZE.x), rng.randf_range(0.0, HORIZON), STAR_SPEEDS[index % STAR_SPEEDS.size()]))
	if scores == null:
		scores = ArcadeScores.new()
		scores.load_file()


## Every frame (also while nobody plays: the attract loop runs in the room).
func tick(delta: float) -> void:
	_clock += delta
	_state_time += delta
	if state == State.OFF:
		return
	_shake = maxf(_shake - delta * 3.0, 0.0)
	var rush: float = 1.0 + (0.35 * float(game.wave - 1) if state == State.PLAYING and game != null else 0.0)
	for index: int in range(_stars.size()):
		var s: Vector3 = _stars[index]
		s.y += s.z * delta * rush
		if s.y > HORIZON:
			s.y = 0.0
			s.x = fmod(s.x * 7.31 + 53.0, float(SIZE.x))
		_stars[index] = s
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
		State.BOOT:
			_tick_boot()
	queue_redraw()


func is_playing() -> bool:
	return state == State.PLAYING


func is_powered() -> bool:
	return state != State.OFF


## A new game with a seed (-1: a new one each time).
func start_game(seed_value: int = -1) -> void:
	_seed_counter += 1
	game = SparkGame.new(int(Time.get_ticks_usec()) + _seed_counter if seed_value < 0 else seed_value)
	_bits.clear()
	_rings.clear()
	_set_state(State.PLAYING)
	sound_requested.emit(&"arcade_start")


## The player left the arcade: a running game waits.
func pause() -> void:
	if state == State.PLAYING:
		_set_state(State.PAUSED)
	_release_keys()


## The plug came out: the picture goes, a running game (or a name half entered) is lost. The table stays saved.
func power_off() -> void:
	game = null
	_demo = null
	_bits.clear()
	_rings.clear()
	_release_keys()
	last_place = -1
	_set_state(State.OFF)
	# No redraw: the last picture stays in the viewport while the tube squeezes it to a line and goes dark.


## The plug went back in: the boot test, then the attract loop.
func power_on() -> void:
	if state != State.OFF:
		return
	_boot_lines_shown = 0
	_set_state(State.BOOT)
	queue_redraw()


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
		State.OVER, State.OFF, State.BOOT:
			return ""
		_:
			return "[Enter] Hrát"


# --------------------------------------------------------------------------------------------

func _set_state(next: State) -> void:
	state = next
	_state_time = 0.0


func _release_keys() -> void:
	for action: StringName in _held:
		_held[action] = false


func _to_attract() -> void:
	_set_state(State.ATTRACT)
	page = 0
	page_time = 0.0
	_demo = null


func _tick_boot() -> void:
	var shown: int = clampi(int((_state_time - 0.5) / BOOT_LINE_SEC) + 1, 0, BOOT_LINES.size()) if _state_time >= 0.5 else 0
	while _boot_lines_shown < shown:
		_boot_lines_shown += 1
		sound_requested.emit(&"arcade_blip")
	if _state_time >= BOOT_SEC:
		_to_attract()
		sound_requested.emit(&"arcade_saved")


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
		_rings.clear()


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


## Sounds, sparks and rings for what the game reported (`loud`: the player's game; the demo is quiet).
func _react(happened: Array[Dictionary], loud: bool) -> void:
	for event: Dictionary in happened:
		var at: Vector2 = event.get("pos", Vector2.ZERO)
		match String(event["type"]):
			"shot":
				if loud:
					sound_requested.emit(&"arcade_shot")
			"split":
				var crystal: Color = CRYSTAL.get(int(event["size"]), COL_MAGENTA)
				_burst(at, crystal, 8 + 3 * int(event["size"]))
				_ring(at, crystal, 3.0 + 2.0 * int(event["size"]))
				if loud:
					sound_requested.emit(&"arcade_split")
			"melt":
				_burst(at, COL_YELLOW, 8)
				_ring(at, COL_WHITE, 3.0)
				if loud:
					sound_requested.emit(&"arcade_melt")
			"icicle":
				_burst(at, COL_RED, 9)
				_ring(at, COL_RED, 4.0)
				if loud:
					sound_requested.emit(&"arcade_melt")
			"hit":
				_burst(at, COL_WHITE, 3)
			"log":
				_burst(at, COL_LIME, 14)
				_ring(at, COL_LIME, 8.0)
				if loud:
					sound_requested.emit(&"arcade_log")
			"frost":
				_burst(Vector2(at.x, SparkGame.GROUND_Y), COL_RED, 5)
			"flame_lost":
				_burst(at, COL_CYAN, 22)
				_ring(at, COL_CYAN, 14.0)
				_shake = 1.0
				if loud:
					sound_requested.emit(&"arcade_lost")
			"over":
				if loud:
					sound_requested.emit(&"arcade_over")


func _burst(at: Vector2, color: Color, count: int) -> void:
	for index: int in range(count):
		var angle: float = TAU * float(index) / float(count) + randf() * 0.6
		_bits.append({"pos": at, "vel": Vector2(cos(angle), sin(angle)) * randf_range(25.0, 70.0), "life": randf_range(0.25, 0.6), "color": color})


func _ring(at: Vector2, color: Color, grow: float) -> void:
	_rings.append({"pos": at, "radius": 1.0, "grow": grow * 6.0, "life": 0.35, "color": color})


func _tick_bits(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for bit: Dictionary in _bits:
		bit["life"] = float(bit["life"]) - delta
		if float(bit["life"]) <= 0.0:
			continue
		bit["vel"] = (bit["vel"] as Vector2) * (1.0 - 2.5 * delta)
		bit["pos"] = (bit["pos"] as Vector2) + (bit["vel"] as Vector2) * delta
		kept.append(bit)
	_bits = kept
	var rings: Array[Dictionary] = []
	for ring: Dictionary in _rings:
		ring["life"] = float(ring["life"]) - delta
		if float(ring["life"]) <= 0.0:
			continue
		ring["radius"] = float(ring["radius"]) + float(ring["grow"]) * delta
		rings.append(ring)
	_rings = rings


# --------------------------------------------------------------------------------------------
# Drawing
# --------------------------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE)), COL_BG)
	if state == State.OFF:
		return
	if state == State.BOOT:
		_draw_boot()
		return
	var shake: Vector2 = Vector2(sin(_clock * 71.0), cos(_clock * 53.0)) * 2.0 * _shake
	draw_set_transform(shake.round())
	_draw_space()
	match state:
		State.ATTRACT:
			match page:
				0:
					_draw_title()
				1:
					_draw_table("NEJLEPŠÍ HLÍDKY", -1)
				2:
					if _demo != null:
						_draw_game(_demo)
					_draw_glow_text("DEMO", 92.0, 2.0, COL_CYAN)
					if fmod(_clock, 1.0) < 0.6:
						PixelFont.draw_centered(self, "STISKNI ENTER", SIZE.x * 0.5, 116.0, 1.0, COL_WHITE, COL_SHADOW)
		State.PLAYING, State.PAUSED, State.OVER:
			_draw_game(game)
			if state == State.PAUSED:
				_draw_panel(Rect2(40.0, 96.0, 120.0, 40.0), COL_CYAN)
				_draw_glow_text("PAUZA", 102.0, 2.0, COL_YELLOW)
				PixelFont.draw_centered(self, "ENTER = DÁL", SIZE.x * 0.5, 124.0, 1.0, COL_WHITE)
			elif state == State.OVER:
				_draw_panel(Rect2(30.0, 90.0, 140.0, 48.0), COL_MAGENTA)
				_draw_glow_text("KONEC HRY", 98.0, 2.0, COL_RED)
				PixelFont.draw_centered(self, "SKÓRE %d" % game.score, SIZE.x * 0.5, 122.0, 1.0, COL_WHITE)
		State.NAME:
			_draw_name()
		State.TABLE:
			_draw_table("NEJLEPŠÍ HLÍDKY", last_place)
	draw_set_transform(Vector2.ZERO)


## Text centred on the screen with a neon fringe: a darker copy of its colour a cell to each side.
func _draw_glow_text(text: String, top: float, cell: float, color: Color, fringe: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
	var edge: Color = fringe if fringe.a > 0.0 else Color(color.r * 0.45, color.g * 0.45, color.b * 0.45, 0.9)
	for offset: Vector2 in [Vector2(-1.0, 0.0), Vector2(1.0, 0.0), Vector2(0.0, -1.0), Vector2(0.0, 1.0)]:
		PixelFont.draw_centered(self, text, SIZE.x * 0.5 + offset.x, top + offset.y, cell, edge)
	PixelFont.draw_centered(self, text, SIZE.x * 0.5, top, cell, color)


## Stars falling past, a faint planet glow at the horizon and the neon floor grid running towards the viewer.
func _draw_space() -> void:
	for s: Vector3 in _stars:
		var layer: float = s.z / 30.0
		var tint: Color = COL_WHITE if s.z > 20.0 else (COL_CYAN if s.z > 10.0 else COL_VIOLET)
		tint.a = 0.35 + 0.65 * layer
		var length: float = 1.0 if s.z < 20.0 else 2.0
		draw_rect(Rect2(Vector2(s.x, s.y).floor(), Vector2(1.0, length)), tint)
	for band: int in range(6):
		var y: float = HORIZON - 6.0 + float(band)
		draw_rect(Rect2(0.0, y, SIZE.x, 1.0), Color(0.55, 0.10, 0.60, 0.05 * float(band)))
	draw_rect(Rect2(0.0, HORIZON, SIZE.x, SparkGame.GROUND_Y - HORIZON), Color(0.03, 0.0, 0.06))
	# Floor lines move towards the viewer and spread as they come.
	var depth: float = SparkGame.GROUND_Y - HORIZON
	var scroll: float = fmod(_clock * 0.9, 1.0)
	for line: int in range(7):
		var t: float = (float(line) + scroll) / 7.0
		var y2: float = HORIZON + depth * t * t
		var faint: Color = COL_GRID
		faint.a = COL_GRID.a * (0.35 + 0.65 * t)
		draw_rect(Rect2(0.0, floorf(y2), SIZE.x, 1.0), faint)
	var vanish: Vector2 = Vector2(SIZE.x * 0.5, HORIZON - 30.0)
	for lane: int in range(-7, 8):
		var foot: Vector2 = Vector2(SIZE.x * 0.5 + float(lane) * 26.0, SparkGame.GROUND_Y)
		var head: Vector2 = vanish.lerp(foot, 30.0 / (SparkGame.GROUND_Y - vanish.y))
		draw_line(head, foot, COL_GRID, 1.0)
	draw_rect(Rect2(0.0, HORIZON, SIZE.x, 1.0), Color(COL_MAGENTA, 0.55))


func _draw_panel(rect: Rect2, edge: Color) -> void:
	draw_rect(rect, Color(0.0, 0.0, 0.02, 0.90))
	draw_rect(rect, edge, false, 1.0)
	draw_rect(rect.grow(-2.0), Color(edge, 0.35), false, 1.0)


func _draw_boot() -> void:
	if _state_time < 0.5:
		# The tube warms up: a line across the middle that opens.
		var open: float = clampf(_state_time / 0.5, 0.0, 1.0)
		draw_rect(Rect2(0.0, SIZE.y * 0.5 - 1.0 - 30.0 * open, SIZE.x, 2.0 + 60.0 * open), Color(0.25, 0.25, 0.32, 1.0 - open))
		return
	var lines_end: float = 0.5 + BOOT_LINE_SEC * float(BOOT_LINES.size())
	if _state_time < lines_end + 0.15:
		PixelFont.draw(self, "TEST SYSTÉMU", Vector2(14.0, 30.0), 1.0, COL_WHITE)
		for index: int in range(_boot_lines_shown):
			PixelFont.draw(self, BOOT_LINES[index], Vector2(14.0, 54.0 + 16.0 * index), 1.0, COL_LIME)
		if fmod(_clock, 0.5) < 0.3:
			draw_rect(Rect2(14.0, 56.0 + 16.0 * _boot_lines_shown, 5.0, 7.0), COL_WHITE)
		return
	# Colour bars and a crosshatch, as the machine's own test picture.
	var colors: Array[Color] = [COL_WHITE, COL_YELLOW, COL_CYAN, COL_LIME, COL_MAGENTA, COL_RED, Color(0.15, 0.25, 1.0)]
	var bar: float = SIZE.x / float(colors.size())
	for index: int in range(colors.size()):
		draw_rect(Rect2(bar * index, 0.0, bar + 1.0, SIZE.y * 0.62), colors[index])
	for x: int in range(0, SIZE.x + 1, 20):
		draw_rect(Rect2(float(x), SIZE.y * 0.62, 1.0, SIZE.y * 0.38), COL_WHITE)
	for y: int in range(int(SIZE.y * 0.62), SIZE.y + 1, 20):
		draw_rect(Rect2(0.0, float(y), SIZE.x, 1.0), COL_WHITE)
	_draw_panel(Rect2(30.0, 176.0, 140.0, 28.0), COL_WHITE)
	PixelFont.draw_centered(self, TITLE, SIZE.x * 0.5, 186.0, 1.0, COL_WHITE)


func _draw_title() -> void:
	_draw_glow_text("VESMÍRNÁ", 22.0, 3.0, COL_CYAN, Color(0.05, 0.25, 0.75, 0.95))
	_draw_glow_text("HLÍDKA", 54.0, 4.0, COL_MAGENTA, Color(0.45, 0.05, 0.55, 0.95))
	var bob: float = sin(_clock * 2.0) * 3.0
	_draw_ship(Vector2(SIZE.x * 0.5, 128.0 + bob), 2.0, false)
	for side: float in [-1.0, 1.0]:
		_draw_crystal(Vector2(SIZE.x * 0.5 + side * 58.0, 118.0 + sin(_clock * 1.3 + side) * 6.0), 3, _clock * side)
		_draw_crystal(Vector2(SIZE.x * 0.5 + side * 82.0, 140.0 + cos(_clock * 1.1 + side) * 5.0), 1, -_clock * side)
	PixelFont.draw_centered(self, "CHRAŇ PLANETU!", SIZE.x * 0.5, 158.0, 1.0, COL_YELLOW, COL_SHADOW)
	# The keys, before the game starts (play test with Eda, F12e: nothing said it is played on the keyboard).
	PixelFont.draw_centered(self, TITLE_KEYS, SIZE.x * 0.5, 175.0, 1.0, COL_LIME, COL_SHADOW)
	if fmod(_clock, 1.0) < 0.6:
		PixelFont.draw_centered(self, "STISKNI ENTER", SIZE.x * 0.5, 192.0, 1.0, COL_WHITE, COL_SHADOW)
	if scores != null and scores.best() > 0:
		PixelFont.draw_centered(self, "REKORD %d" % scores.best(), SIZE.x * 0.5, 210.0, 1.0, COL_CYAN)
	PixelFont.draw_centered(self, "VOLNÁ HRA", SIZE.x * 0.5, 226.0, 1.0, COL_LIME)


func _draw_table(title: String, lit: int) -> void:
	_draw_glow_text(title, 10.0, 1.0, COL_YELLOW)
	draw_rect(Rect2(24.0, 26.0, SIZE.x - 48.0, 1.0), COL_MAGENTA)
	for row: int in range(ArcadeScores.MAX_ENTRIES):
		var y: float = 36.0 + row * 17.0
		var color: Color = RAINBOW[(row + int(_clock * 4.0)) % RAINBOW.size()] if row == 0 else RAINBOW[row % RAINBOW.size()]
		var entry_name: String = "---"
		var points: String = "-"
		if row < scores.entries.size():
			entry_name = String(scores.entries[row]["name"])
			points = str(int(scores.entries[row]["score"]))
		if row == lit:
			color = COL_WHITE if fmod(_clock, 0.5) < 0.3 else COL_YELLOW
			draw_rect(Rect2(20.0, y - 3.0, SIZE.x - 40.0, 14.0), Color(0.45, 0.05, 0.50, 0.55))
		PixelFont.draw(self, "%2d." % (row + 1), Vector2(26.0, y), 1.0, color)
		PixelFont.draw(self, entry_name, Vector2(62.0, y), 1.0, color)
		PixelFont.draw(self, points, Vector2(SIZE.x - 26.0 - PixelFont.text_width(points, 1.0), y), 1.0, color)
	if state == State.TABLE and fmod(_clock, 1.0) < 0.6:
		PixelFont.draw_centered(self, "ENTER = NOVÁ HRA", SIZE.x * 0.5, 216.0, 1.0, COL_CYAN)


func _draw_name() -> void:
	_draw_glow_text("NOVÝ REKORD!", 30.0, 2.0, COL_YELLOW, Color(0.6, 0.1, 0.1, 0.95))
	PixelFont.draw_centered(self, "SKÓRE %d" % game.score, SIZE.x * 0.5, 62.0, 1.0, COL_WHITE)
	PixelFont.draw_centered(self, "TVOJE ZNAČKA", SIZE.x * 0.5, 88.0, 1.0, COL_CYAN)
	var cell: float = 4.0
	var gap: float = 34.0
	var left: float = SIZE.x * 0.5 - gap
	for slot: int in range(ArcadeScores.NAME_LENGTH):
		var center: float = left + gap * slot
		var letter: String = ArcadeScores.LETTERS[name_letters[slot]]
		var selected: bool = slot == name_slot
		var color: Color = COL_MAGENTA if selected else COL_WHITE
		PixelFont.draw(self, letter, Vector2(center - PixelFont.text_width(letter, cell) * 0.5, 110.0), cell, color, Color(0.2, 0.0, 0.3, 0.9))
		if selected and fmod(_clock, 0.6) < 0.4:
			draw_rect(Rect2(center - 11.0, 152.0, 22.0, 2.0), COL_MAGENTA)
			# The arrow's lit rows (2..8) land at 103..109: under the label (ends at 96), over the letter (starts at 118).
			PixelFont.draw_centered(self, "↑", center, 101.0, 1.0, COL_DIM)
			PixelFont.draw_centered(self, "↓", center, 158.0, 1.0, COL_DIM)
	PixelFont.draw_centered(self, "↑↓ PÍSMENO  ENTER DÁL", SIZE.x * 0.5, 196.0, 1.0, COL_DIM)


func _draw_game(of: SparkGame) -> void:
	# The planet's surface and its shield: crystals that land use it up (the rules' frost).
	var ground: float = SparkGame.GROUND_Y
	var shield: float = 1.0 - float(of.frost) / float(SparkGame.FROST_FULL)
	var edge: Color = COL_CYAN if shield > 0.5 else (COL_YELLOW if shield > 0.25 else COL_RED)
	draw_rect(Rect2(0.0, ground, SIZE.x, SIZE.y - ground), Color(0.02, 0.0, 0.05))
	var shimmer: float = 0.75 + 0.25 * sin(_clock * 9.0)
	draw_rect(Rect2(0.0, ground, SIZE.x, 1.0), Color(edge, shimmer))
	for faller: SparkGame.Faller in of.fallers:
		match faller.kind:
			&"flake":
				_draw_crystal(faller.pos, faller.size, faller.phase)
			&"icicle":
				_draw_bolt(faller.pos)
			&"log":
				_draw_capsule(faller.pos)
	for shot: Vector2 in of.shots:
		var beam: Color = COL_LIME if of.is_triple() else COL_CYAN
		draw_rect(Rect2(shot.round() + Vector2(-1.0, -4.0), Vector2(3.0, 7.0)), Color(beam, 0.35))
		draw_rect(Rect2(shot.round() + Vector2(0.0, -4.0), Vector2(1.0, 7.0)), COL_WHITE)
	if not of.over and (of.safe_left <= 0.0 or fmod(of.safe_left, 0.2) < 0.12):
		_draw_ship(Vector2(of.player_x, SparkGame.PLAYER_Y), 1.0, of.is_triple())
	for ring: Dictionary in _rings:
		var tone: Color = ring["color"]
		tone.a = clampf(float(ring["life"]) / 0.35, 0.0, 1.0)
		draw_arc(ring["pos"] as Vector2, float(ring["radius"]), 0.0, TAU, 18, tone, 1.0)
	for bit: Dictionary in _bits:
		var color: Color = bit["color"]
		color.a = clampf(float(bit["life"]) * 3.0, 0.0, 1.0)
		draw_rect(Rect2((bit["pos"] as Vector2).floor(), Vector2.ONE * 2.0), color)
	# HUD: two rows like a real cabinet.
	draw_rect(Rect2(0.0, 0.0, SIZE.x, 22.0), Color(0.0, 0.0, 0.0, 0.65))
	if fmod(_clock, 0.8) < 0.5:
		PixelFont.draw(self, "1UP", Vector2(4.0, 1.0), 1.0, COL_RED)
	PixelFont.draw(self, "%06d" % of.score, Vector2(4.0, 11.0), 1.0, COL_WHITE)
	PixelFont.draw_centered(self, "REKORD", SIZE.x * 0.5, 1.0, 1.0, COL_RED)
	var best: int = maxi(scores.best() if scores != null else 0, of.score)
	PixelFont.draw_centered(self, "%06d" % best, SIZE.x * 0.5, 11.0, 1.0, COL_WHITE)
	for life: int in range(SparkGame.START_FLAMES):
		var at: Vector2 = Vector2(SIZE.x - 9.0 - 11.0 * life, 7.0)
		if life < of.flames:
			_draw_ship(at, 0.5, false)
		else:
			draw_rect(Rect2(at + Vector2(-1.0, -1.0), Vector2(2.0, 2.0)), Color(0.3, 0.3, 0.45))
	var wave_text: String = "VLNA %d" % of.wave
	PixelFont.draw(self, wave_text, Vector2(SIZE.x - 4.0 - PixelFont.text_width(wave_text, 1.0), 11.0), 1.0, COL_CYAN)
	# The shield: one cell per hit it can still take.
	var cells: int = SparkGame.FROST_FULL
	var cell_w: float = (SIZE.x - 8.0) / float(cells)
	for index: int in range(cells):
		var lit: bool = index < cells - of.frost
		draw_rect(Rect2(4.0 + cell_w * index, SIZE.y - 6.0, cell_w - 1.0, 3.0), edge if lit else Color(0.15, 0.10, 0.25))
	if of.is_triple():
		PixelFont.draw(self, "3×", Vector2(4.0, 25.0), 1.0, COL_LIME)
	if of.banner_left > 0.0 and not of.over:
		_draw_glow_text("VLNA %d" % of.wave, 96.0, 3.0, COL_MAGENTA, Color(0.1, 0.6, 0.8, 0.9))


## The patrol ship, nose up: `scale_by` 1 = the player's size (about 13 × 16 px); `hot` = the triple shot.
func _draw_ship(center: Vector2, scale_by: float, hot: bool) -> void:
	var k: float = scale_by
	var hull: PackedVector2Array = PackedVector2Array([Vector2(0.0, -8.0), Vector2(2.5, -3.0), Vector2(3.0, 1.0), Vector2(6.5, 4.0),
			Vector2(6.5, 7.0), Vector2(2.0, 5.0), Vector2(-2.0, 5.0), Vector2(-6.5, 7.0), Vector2(-6.5, 4.0), Vector2(-3.0, 1.0),
			Vector2(-2.5, -3.0)])
	var points: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in hull:
		points.append(center + p * k)
	var edge: Color = COL_LIME if hot else COL_CYAN
	draw_colored_polygon(points, Color(edge.r * 0.18, edge.g * 0.18, edge.b * 0.25))
	points.append(points[0])
	draw_polyline(points, edge, 1.0)
	draw_rect(Rect2(center + Vector2(-0.5, -3.5) * k, Vector2(1.0, 2.0) * maxf(k, 1.0)), COL_WHITE)
	if k >= 1.0:
		# The engine's flame, flickering.
		var flame: float = 2.0 + 2.0 * absf(sin(_clock * 31.0))
		draw_rect(Rect2(center + Vector2(-1.0, 5.0) * k, Vector2(2.0, flame) * k), COL_ORANGE)
		draw_rect(Rect2(center + Vector2(-0.5, 5.0) * k, Vector2(1.0, flame * 0.6) * k), COL_YELLOW)
		if hot:
			for side: float in [-1.0, 1.0]:
				draw_rect(Rect2(center + Vector2(side * 7.0 - 0.5, 1.0) * k, Vector2(1.0, 4.0) * k), COL_MAGENTA)


## A crystal: an outlined polygon (6, 5 or 4 corners by size) turning as it falls, with a dark inside.
func _draw_crystal(center: Vector2, crystal_size: int, spin: float) -> void:
	var radius: float = SparkGame.FLAKE_RADIUS.get(crystal_size, 4.0)
	var sides: int = CRYSTAL_SIDES.get(crystal_size, 4)
	var color: Color = CRYSTAL.get(crystal_size, COL_MAGENTA)
	var c: Vector2 = center.round()
	var points: PackedVector2Array = PackedVector2Array()
	for corner: int in range(sides):
		var angle: float = spin * 0.8 + TAU * corner / float(sides)
		points.append(c + Vector2(cos(angle), sin(angle)) * radius)
	draw_colored_polygon(points, Color(color.r * 0.22, color.g * 0.10, color.b * 0.25))
	points.append(points[0])
	draw_polyline(points, color, 1.0)
	if crystal_size >= 2:
		for corner: int in range(0, sides, 2):
			draw_line(c, points[corner], Color(color, 0.55), 1.0)
	draw_rect(Rect2(c - Vector2.ONE * 0.5, Vector2.ONE), COL_WHITE)


## An enemy plasma bolt falling straight down (the rules' icicle): a red streak with a white core and a tail.
func _draw_bolt(center: Vector2) -> void:
	var p: Vector2 = center.round()
	draw_rect(Rect2(p + Vector2(-1.0, -16.0), Vector2(3.0, 10.0)), Color(COL_RED, 0.25))
	draw_colored_polygon(PackedVector2Array([p + Vector2(0.0, -7.0), p + Vector2(2.5, 0.0), p + Vector2(0.0, 8.0), p + Vector2(-2.5, 0.0)]), COL_RED)
	draw_rect(Rect2(p + Vector2(-0.5, -4.0), Vector2(1.0, 9.0)), COL_WHITE)


## The power-up capsule (the rules' log): a blinking outlined pill with "3" in it.
func _draw_capsule(center: Vector2) -> void:
	var q: Vector2 = center.round()
	var color: Color = COL_LIME if fmod(_clock, 0.3) < 0.2 else COL_WHITE
	draw_rect(Rect2(q + Vector2(-8.0, -4.0), Vector2(16.0, 8.0)), Color(0.05, 0.25, 0.02))
	draw_rect(Rect2(q + Vector2(-8.0, -4.0), Vector2(16.0, 8.0)), color, false, 1.0)
	PixelFont.draw_centered(self, "3", q.x, q.y - 5.5, 1.0, color)
