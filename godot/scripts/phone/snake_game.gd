class_name SnakeGame
extends RefCounted
## The rules of the snake game on the phone: a grid, a snake that moves one cell per step and food
## from a seeded random generator. No drawing and no input: the app and the tests drive it.

const UP: Vector2i = Vector2i(0, -1)
const DOWN: Vector2i = Vector2i(0, 1)
const LEFT: Vector2i = Vector2i(-1, 0)
const RIGHT: Vector2i = Vector2i(1, 0)
const START_LENGTH: int = 3
## Turns pressed quickly one after another wait for the next steps, at most this many.
const MAX_QUEUED_TURNS: int = 2
const START_SPEED: float = 6.0      # steps per second
const SPEED_PER_FOOD: float = 0.35
const TOP_SPEED: float = 14.0

var width: int = 18
var height: int = 28
## The cells of the snake, head first.
var body: Array[Vector2i] = []
## The direction of the last step.
var direction: Vector2i = RIGHT
## Where the food lies; (-1, -1) when the board is full.
var food: Vector2i = Vector2i(-1, -1)
var alive: bool = true
var score: int = 0
var steps: int = 0

var _turns: Array[Vector2i] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(grid_width: int = 18, grid_height: int = 28, seed_value: int = 1) -> void:
	width = grid_width
	height = grid_height
	_rng.seed = seed_value
	reset()


## A new game: a short snake in the middle heading right, and food.
func reset() -> void:
	var middle: Vector2i = Vector2i(floori(width * 0.5), floori(height * 0.5))
	body.clear()
	for index: int in range(START_LENGTH):
		body.append(middle - RIGHT * index)
	direction = RIGHT
	_turns.clear()
	alive = true
	score = 0
	steps = 0
	_place_food()


## Asks the snake to turn at its next free step. A turn straight back, the same direction again or a
## third waiting turn is ignored. Returns whether the turn was taken.
func turn(wanted: Vector2i) -> bool:
	if not alive:
		return false
	var last: Vector2i = direction if _turns.is_empty() else _turns[_turns.size() - 1]
	if wanted == last or wanted == -last or _turns.size() >= MAX_QUEUED_TURNS:
		return false
	_turns.append(wanted)
	return true


## One step forward: "move", "eat", "crash" (a wall or itself; the game is over) or "full" (it ate
## the last free cell: the board is full and the game is won).
func step() -> String:
	if not alive:
		return "crash"
	if not _turns.is_empty():
		direction = _turns[0]
		_turns.remove_at(0)
	var head: Vector2i = body[0] + direction
	if head.x < 0 or head.y < 0 or head.x >= width or head.y >= height:
		alive = false
		return "crash"
	var eating: bool = head == food
	# The tail leaves its cell in this step, unless the snake grows.
	var solid: int = body.size() if eating else body.size() - 1
	for index: int in range(solid):
		if body[index] == head:
			alive = false
			return "crash"
	body.insert(0, head)
	steps += 1
	if not eating:
		body.remove_at(body.size() - 1)
		return "move"
	score += 1
	if not _place_food():
		alive = false
		return "full"
	return "eat"


## Steps per second at the current score.
func speed() -> float:
	return minf(START_SPEED + SPEED_PER_FOOD * score, TOP_SPEED)


## Puts the food on a random free cell; false when there is none.
func _place_food() -> bool:
	var free: Array[Vector2i] = []
	for y: int in range(height):
		for x: int in range(width):
			var cell: Vector2i = Vector2i(x, y)
			if not body.has(cell):
				free.append(cell)
	if free.is_empty():
		food = Vector2i(-1, -1)
		return false
	food = free[_rng.randi_range(0, free.size() - 1)]
	return true
