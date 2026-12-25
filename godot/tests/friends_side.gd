extends RefCounted
## Side test of the friends as people (plan_playtest_eda.md, D1 and D2): the three friends of the sheets come with
## their names, each says their name once after the greeting, the name shows over a friend's head when the player
## looks at them (and not before they said it), and at the cards each talks and plays by their own sheet
## (`--side-test`, see `clubhouse_game.gd`).

const NAMES: PackedStringArray = ["Verča", "Týna", "Štěpán"]


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	var sheets: FriendSheets = game._friend_sheets
	var order: Array[int] = game._friend_order
	if sheets == null or order.size() != NAMES.size():
		return PackedStringArray(["%d friends came to the evening" % order.size()])
	for index: int in range(order.size()):
		var friend: PlayerController = game._participants[order[index]]
		if friend.appearance.display_name != NAMES[index] or game._sheet_index(order[index]) != index:
			problems.append("friend %d is '%s' with sheet %d" % [index, friend.appearance.display_name, game._sheet_index(order[index])])
	if not game._introduced.is_empty():
		problems.append("%d friends are known before anybody came" % game._introduced.size())

	# 1. They come in, greet, and each says their name once.
	var waited: float = 0.0
	var pictured: bool = false
	while not game._all_friends_seated() and waited < 170.0:
		await game._seconds(0.5)
		waited += 0.5
		if not pictured and game._introduced.size() == 1 and not game._evening_line.is_empty():
			pictured = true                  # the first friend is saying their name
			await game._shot("friends_intro", true)
	if not game._all_friends_seated():
		problems.append("the friends were not seated after %.0f s" % waited)
		return problems
	await game._seconds(game.GREETING_SEC * 2.0 + 1.0)
	var intros: Array = game._arrival_log["intros"]
	if intros.size() != NAMES.size() or game._introduced.size() != NAMES.size():
		problems.append("%d friends said their name, %d are known: %s" % [intros.size(), game._introduced.size(), " | ".join(PackedStringArray(intros))])
	for friend_name: String in NAMES:
		var said: int = 0
		for line: String in intros:
			if line.contains(friend_name):
				said += 1
		if said != 1:
			problems.append("%s said their name %d times" % [friend_name, said])
	print("FRIENDS intros: %s" % " | ".join(PackedStringArray(intros)))

	# 2. The name over the head of the friend the player looks at, and only theirs.
	var looked: PlayerController = game._participants[order[0]]
	await game._stand_and_look(looked.eye_position(), Vector3(0.45, 0.0, 1.0).normalized(), 1.7)
	await game._seconds(0.8)
	var tag: NameTag = game._friend_tags[order[0]]
	var other: NameTag = game._friend_tags[order[2]]
	if not tag.visible or tag.modulate.a < 0.9 or tag.text != NAMES[0]:
		problems.append("looking at %s shows '%s' (visible %s, %.2f)" % [NAMES[0], tag.text, tag.visible, tag.modulate.a])
	if other.visible:
		problems.append("the name of %s shows though nobody looks at them" % NAMES[2])
	await game._shot("friends_name_tag", true)

	# 3. At the cards each friend talks and plays by their sheet, whatever chair that is.
	if not game._state.request_sit(game._me, "south") or not game._state.request_open_table_game(game._me, game.CARD_BOX_ID):
		problems.append("the player could not sit down and open the card game")
		return problems
	await game._seconds(1.5)
	if game._talk == null:
		problems.append("the cards are out and nobody talks")
		return problems
	for index: int in range(order.size()):
		var seat: int = game._talk_participants.find(order[index])
		var card_seat: Dictionary = game._card_table._seats[seat] if seat >= 0 else {}
		if seat < 0 or game._talk.character(seat) != sheets.temperament(index) or int(card_seat.get("profile", -1)) != sheets.play_profile(index) \
				or card_seat.get("brain") == null:
			problems.append("%s at card seat %d talks as '%s' and plays by profile %d (sheet: %s, %d)" % [NAMES[index], seat,
					game._talk.character(seat) if seat >= 0 else "", int(card_seat.get("profile", -1)), sheets.temperament(index), sheets.play_profile(index)])
	print("FRIENDS at the cards: %s" % ", ".join(PackedStringArray(range(order.size()).map(func(index: int) -> String:
		return "%s %s/%s" % [NAMES[index], sheets.temperament(index), FriendSheets.PLAY[sheets.play_profile(index)]]))))
	return problems
