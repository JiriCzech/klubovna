class_name SnakeApp
extends PhoneApp
## Had: the snake game on the phone. The rules are `SnakeGame`; this draws the board, takes the keys
## and the on-screen arrows, and keeps the best score in the phone's data file.

const COLUMNS: int = 18
const ROWS: int = 26
const CELL: float = 22.0
const BEST_KEY: String = "snake_best"
const COL_BOARD: Color = Color(0.09, 0.13, 0.09)
const COL_DOT: Color = Color(0.16, 0.22, 0.15)
const COL_BODY: Color = Color(0.56, 0.86, 0.28)
const COL_HEAD: Color = Color(0.74, 1.0, 0.40)
const COL_FOOD: Color = Color(0.95, 0.33, 0.24)

var game: SnakeGame = null
## True while the snake runs; false before the first key, while paused and after the end.
var playing: bool = false
var best: int = 0

var _board: Control = null
var _score: Label = null
var _overlay: PanelContainer = null
var _overlay_title: Label = null
var _overlay_hint: Label = null
var _again: Button = null
var _arrows: Dictionary[Vector2i, Button] = {}
var _step_left: float = 0.0


func build() -> void:
	var page: ColorRect = ColorRect.new()
	page.color = Color(0.05, 0.07, 0.05)
	page.size = size
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(page)
	add_child(PhoneUi.header("Had", os.go_home, true))
	_score = PhoneUi.label("", 18, Color(0.80, 0.95, 0.70), HORIZONTAL_ALIGNMENT_RIGHT)
	_score.position = Vector2(size.x - 220.0, 0.0)
	_score.size = Vector2(204.0, PhoneUi.HEADER_H)
	_score.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_score)
	_board = Control.new()
	_board.name = "Board"
	_board.size = Vector2(COLUMNS * CELL, ROWS * CELL)
	_board.position = Vector2((size.x - _board.size.x) * 0.5, PhoneUi.HEADER_H + 10.0)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.draw.connect(_draw_board)
	add_child(_board)
	var pad_top: float = _board.position.y + _board.size.y + 14.0
	var middle: float = size.x * 0.5
	var arrow_size: Vector2 = Vector2(96.0, 54.0)
	for entry: Array in [[SnakeGame.UP, Vector2(middle, pad_top + 27.0)], [SnakeGame.LEFT, Vector2(middle - 108.0, pad_top + 89.0)],
			[SnakeGame.DOWN, Vector2(middle, pad_top + 89.0)], [SnakeGame.RIGHT, Vector2(middle + 108.0, pad_top + 89.0)]]:
		var way: Vector2i = entry[0]
		var arrow: Button = PhoneUi.button("", 18, PhoneUi.COL_TEXT_LIGHT, Color(0.16, 0.22, 0.15), 14.0, _press_arrow.bind(way))
		arrow.name = "Arrow_%d_%d" % [way.x, way.y]
		arrow.size = arrow_size
		arrow.position = (entry[1] as Vector2) - arrow_size * 0.5
		arrow.draw.connect(_draw_arrow.bind(arrow, way))
		add_child(arrow)
		_arrows[way] = arrow
	_overlay = PanelContainer.new()
	_overlay.add_theme_stylebox_override("panel", PhoneUi.box(Color(0.0, 0.0, 0.0, 0.72), 18.0, 22.0, 18.0))
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(column)
	_overlay_title = PhoneUi.label("", 34, COL_HEAD, HORIZONTAL_ALIGNMENT_CENTER)
	column.add_child(_overlay_title)
	_overlay_hint = PhoneUi.label("", 18, PhoneUi.COL_TEXT_LIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	column.add_child(_overlay_hint)
	_again = PhoneUi.button("Znovu", 20, Color(0.06, 0.10, 0.05), COL_HEAD, 14.0, restart)
	_again.name = "Again"
	column.add_child(_again)
	best = int(os.load_value(BEST_KEY, 0))
	game = SnakeGame.new(COLUMNS, ROWS, Time.get_ticks_usec())
	_show_overlay("Had", "Šipky nebo WASD.", false)
	_update_score()


func opened() -> void:
	if playing:
		playing = false
		_show_overlay("Pauza", "Pokračuj šipkou.", false)


func closed() -> void:
	if playing:
		playing = false
		_show_overlay("Pauza", "Pokračuj šipkou.", false)


func key(keycode: Key) -> bool:
	var way: Vector2i = Vector2i.ZERO
	match keycode:
		KEY_UP, KEY_W:
			way = SnakeGame.UP
		KEY_DOWN, KEY_S:
			way = SnakeGame.DOWN
		KEY_LEFT, KEY_A:
			way = SnakeGame.LEFT
		KEY_RIGHT, KEY_D:
			way = SnakeGame.RIGHT
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not game.alive:
				restart()
				return true
			return false
		_:
			return false
	_press_arrow(way)
	return true


## A new game (a new random seed unless one is given).
func restart(seed_value: int = -1) -> void:
	game = SnakeGame.new(COLUMNS, ROWS, Time.get_ticks_usec() if seed_value < 0 else seed_value)
	playing = false
	_show_overlay("Had", "Šipky nebo WASD.", false)
	_update_score()
	_board.queue_redraw()


func tick(delta: float) -> void:
	if not playing or not visible or not os.awake:
		return
	_step_left -= delta
	while _step_left <= 0.0 and playing:
		_step_left += 1.0 / game.speed()
		var result: String = game.step()
		if result == "eat":
			os.play(&"snake_eat")
			_update_score()
		elif result == "crash" or result == "full":
			_game_over(result == "full")
	_board.queue_redraw()


## The middle of an on-screen arrow, in screen pixels (for the tests).
func arrow_center(way: Vector2i) -> Vector2:
	return PhoneUi.center_of(_arrows[way])


func again_center() -> Vector2:
	return PhoneUi.center_of(_again)


func _press_arrow(way: Vector2i) -> void:
	if not game.alive:
		return
	if not playing:
		playing = true
		_step_left = 1.0 / game.speed()
		_overlay.visible = false
	game.turn(way)


func _game_over(full: bool) -> void:
	playing = false
	os.play(&"snake_crash")
	if game.score > best:
		best = game.score
		os.save_value(BEST_KEY, best)
	_update_score()
	_show_overlay("Plno! Výhra." if full else "Konec hry", "Skóre %d" % game.score, true)


func _show_overlay(title: String, hint: String, with_again: bool) -> void:
	_overlay_title.text = title
	_overlay_hint.text = hint
	_again.visible = with_again
	_overlay.visible = true
	_overlay.reset_size()
	_overlay.position = _board.position + (_board.size - _overlay.get_combined_minimum_size()) * 0.5
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP if with_again else Control.MOUSE_FILTER_IGNORE


func _update_score() -> void:
	_score.text = "%d · rekord %d" % [game.score, best]


func _draw_board() -> void:
	_board.draw_style_box(PhoneUi.box(COL_BOARD, 10.0), Rect2(Vector2.ZERO, _board.size))
	for y: int in range(ROWS):
		for x: int in range(COLUMNS):
			_board.draw_rect(Rect2(Vector2(x + 0.5, y + 0.5) * CELL - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), COL_DOT)
	if game.food.x >= 0:
		_board.draw_circle((Vector2(game.food) + Vector2(0.5, 0.5)) * CELL, CELL * 0.36, COL_FOOD, true, -1.0, true)
	for index: int in range(game.body.size() - 1, -1, -1):
		var cell: Vector2 = Vector2(game.body[index]) * CELL
		var color: Color = COL_HEAD if index == 0 else COL_BODY.darkened(0.25 * float(index) / maxf(game.body.size(), 1.0))
		_board.draw_style_box(PhoneUi.box(color, 6.0), Rect2(cell + Vector2(1.5, 1.5), Vector2(CELL - 3.0, CELL - 3.0)))
	# Eyes on the head, looking where it goes.
	var head: Vector2 = (Vector2(game.body[0]) + Vector2(0.5, 0.5)) * CELL
	var ahead: Vector2 = Vector2(game.direction)
	var side: Vector2 = Vector2(-ahead.y, ahead.x)
	for eye_side: float in [-1.0, 1.0]:
		_board.draw_circle(head + ahead * 4.0 + side * eye_side * 4.5, 2.4, Color(0.05, 0.08, 0.05), true, -1.0, true)


func _draw_arrow(arrow: Button, way: Vector2i) -> void:
	var middle: Vector2 = arrow.size * 0.5
	var ahead: Vector2 = Vector2(way)
	var side: Vector2 = Vector2(-ahead.y, ahead.x)
	arrow.draw_colored_polygon(PackedVector2Array([middle + ahead * 12.0, middle - ahead * 8.0 + side * 13.0, middle - ahead * 8.0 - side * 13.0]),
			Color(0.80, 0.95, 0.70))
