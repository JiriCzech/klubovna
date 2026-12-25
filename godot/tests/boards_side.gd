extends RefCounted
## Side test of boarding up a window (plan_playtest_eda.md, E1): one click puts a board up, one blow drives a nail
## home (three clicks a board); a board left loose is pushed harder and harder and torn off at the fourth push, with
## no nail or with one, and it is back on the pile; a board nailed at a player's pace is never torn off
## (`--side-test`, see `clubhouse_game.gd`). The window is not boarded to its last board: that belongs to the night.

const KEY: String = "front_window"


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var player: PlayerController = game._player
	var boards: NightBoards = game.night_boards(KEY)
	if boards == null:
		return PackedStringArray(["the front window has no boards"])
	if NightBoards.BLOWS_PER_NAIL != 1 or NightBoards.AIM_RADIUS < 0.12 or NightBoards.NAIL_HEAD_RADIUS < 0.015:
		problems.append("a nail takes %d blows, is aimed at within %.3f m and its head is %.3f m" % [
				NightBoards.BLOWS_PER_NAIL, NightBoards.AIM_RADIUS, NightBoards.NAIL_HEAD_RADIUS])
	var top_of_pile: Node3D = game._room.fixture("board_%d" % (game.LEANING_BOARDS - 1))
	game._begin_boarding(KEY)
	game._move_player(boards.centre() * Vector3(1.0, 0.0, 1.0) + boards.inward() * 1.15, -boards.inward())
	await game._physics_frames(3)
	var children: int = boards.get_child_count()

	# 1. One click puts a board up; it hangs loose with two nails to hit.
	player.look_at_point(boards.next_point())
	await game._frames(2)
	var first: String = game._prompt_text(game._options(player))
	if first != "[LTM] %s" % NightBoards.TEXT_PLACE:
		problems.append("the bare window offers '%s'" % first)
	if not game._act(player, game.VERB_PRIMARY) or boards.boards_up != 1 or not boards.has_loose_board():
		problems.append("a click did not put a board up (%d up, loose %s)" % [boards.boards_up, boards.has_loose_board()])
		return problems
	if top_of_pile != null and top_of_pile.visible:
		problems.append("the board that went up still leans on the pile")
	await game._seconds(0.3)
	player.look_at_point(boards.next_point())
	await game._frames(3)
	await game._shot("boards_nails", true)

	# 2. Left alone: it rattles, and the fourth push tears it off; it is back on the pile and a line says so.
	var waited: float = 0.0
	while boards.boards_torn < 1 and waited < 16.0:
		await game._seconds(0.25)
		waited += 0.25
	if boards.boards_torn != 1 or boards.boards_up != 0 or boards.has_loose_board():
		problems.append("a board left alone for %.1f s was not torn off (torn %d, up %d)" % [waited, boards.boards_torn, boards.boards_up])
		return problems
	if waited < NightBoards.PUSH_GAP.x * float(NightBoards.TEAR_AT_PUSH) - 0.5 or int(boards.sounds_played.get(&"rattle", 0)) < NightBoards.TEAR_AT_PUSH:
		problems.append("the board was torn off after %.1f s and %d rattles" % [waited, int(boards.sounds_played.get(&"rattle", 0))])
	await game._frames(8)
	await game._shot("boards_falling", true)
	if game._notice != game.BOARD_TORN_NOTICE or game._boards_taken != 0 or (top_of_pile != null and not top_of_pile.visible):
		problems.append("after the tear the notice is '%s', %d boards are off the pile" % [game._notice, game._boards_taken])
	await game._seconds(1.6)
	if boards.get_child_count() != children:
		problems.append("the torn board did not go away (%d nodes, %d before)" % [boards.get_child_count(), children])

	# 3. On one nail and left alone: torn off too.
	player.look_at_point(boards.next_point())
	await game._frames(2)
	game._act(player, game.VERB_PRIMARY)
	await game._seconds(0.35)
	player.look_at_point(boards.next_point())
	await game._frames(2)
	var nail: String = game._prompt_text(game._options(player))
	if nail != "[LTM] %s" % NightBoards.TEXT_NAIL or not game._act(player, game.VERB_PRIMARY):
		problems.append("a nail offers '%s'" % nail)
	await game._seconds(0.4)
	if boards.blows_total != 1 or not boards.has_loose_board():
		problems.append("one blow on the first nail: %d blows, loose %s" % [boards.blows_total, boards.has_loose_board()])
	waited = 0.0
	while boards.boards_torn < 2 and waited < 16.0:
		await game._seconds(0.25)
		waited += 0.25
	if boards.boards_torn != 2 or boards.boards_up != 0:
		problems.append("a board on one nail left alone for %.1f s was not torn off (torn %d, up %d)" % [waited, boards.boards_torn, boards.boards_up])
	await game._seconds(1.6)

	# 4. At a player's pace: three clicks a board, nothing is torn off. (All but the last board.)
	var clicks: int = 0
	var guard: int = 0
	while boards.boards_up < boards.slots - 1 or boards.has_loose_board():
		guard += 1
		if guard > 60:
			break
		player.look_at_point(boards.next_point())
		await game._frames(2)
		if game._act(player, game.VERB_PRIMARY):
			clicks += 1
		await game._seconds(0.45)
	var want: int = (boards.slots - 1) * 3
	if clicks != want or boards.boards_torn != 2 or boards.boards_up != boards.slots - 1 or int(boards.sounds_played.get(&"home", 0)) < 2 * (boards.slots - 1):
		problems.append("%d boards took %d clicks (expected %d), %d torn off in all" % [boards.boards_up, clicks, want, boards.boards_torn])
	player.look_at_point(boards.centre())
	await game._frames(3)
	await game._shot("boards_held", true)
	print("BOARDS %d clicks for %d boards, %d torn off, %d blows" % [clicks, boards.boards_up, boards.boards_torn, boards.blows_total])
	return problems
