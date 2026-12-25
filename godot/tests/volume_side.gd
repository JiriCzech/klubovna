extends RefCounted
## Side test of the sound (plan_playtest_eda.md, C4): the Music and Sfx buses and who plays on which, the three
## volumes of the settings, the gramophone's volume knob (pointer, click, wheel, the music's level) and the friend
## who asks to turn very loud music down (`--side-test`, see `clubhouse_game.gd`).


@warning_ignore("unsafe_method_access", "unsafe_property_access")
func run(game: Control) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	for index: int in range(240):
		if game._all_friends_seated():
			break
		await game._seconds(0.5)
	if not game._all_friends_seated():
		problems.append("the friends did not sit down")
		return problems
	await game._seconds(4.0)          # the "everybody here" line ends
	var decks: RecordPlayer = game._record_player
	var tt: TurntableState = decks.state
	var reactions: RoomReactions = game._room_reactions

	# 1. The buses: the record plays on Music, everything else in the tree on Sfx, nothing straight on Master.
	for bus_name: StringName in [GameAudio.BUS_MUSIC, GameAudio.BUS_SFX]:
		if AudioServer.get_bus_index(bus_name) < 0 or AudioServer.get_bus_send(AudioServer.get_bus_index(bus_name)) != GameAudio.BUS_MASTER:
			problems.append("the bus %s is missing or does not go to Master" % bus_name)
	var music: AudioStreamPlayer3D = decks.get_node("Music")
	if music.bus != GameAudio.BUS_MUSIC or (decks.get_node("Crackle") as AudioStreamPlayer3D).bus != GameAudio.BUS_MUSIC:
		problems.append("the record does not play on the Music bus (%s)" % music.bus)
	if (decks.get_node("Motor") as AudioStreamPlayer3D).bus != GameAudio.BUS_SFX:
		problems.append("the gramophone's motor is not on the Sfx bus")
	var on_master: PackedStringArray = PackedStringArray()
	var counted: int = _on_master(game.get_tree().root, on_master)
	if not on_master.is_empty() or counted < 10:
		problems.append("%d of %d sound players still play straight on Master: %s" % [on_master.size(), counted, ", ".join(on_master.slice(0, 5))])

	# 2. The three volumes: a slider's square in decibels, silence at zero, and the buses follow the settings.
	if absf(GameAudio.volume_db(1.0)) > 0.01 or absf(GameAudio.volume_db(0.5) + 12.04) > 0.05 or GameAudio.volume_db(0.0) > -90.0:
		problems.append("a volume of 1, 0.5, 0 is %.1f, %.1f, %.1f dB" % [GameAudio.volume_db(1.0), GameAudio.volume_db(0.5), GameAudio.volume_db(0.0)])
	var music_bus: int = AudioServer.get_bus_index(GameAudio.BUS_MUSIC)
	if absf(AudioServer.get_bus_volume_db(music_bus)) > 0.01 or AudioServer.is_bus_mute(music_bus):
		problems.append("under a test the Music bus is not at full volume")
	GameSettings.set_value(GameSettings.KEY_VOLUME_MUSIC, 0.5)
	GameAudio.apply()
	if absf(AudioServer.get_bus_volume_db(music_bus) + 12.04) > 0.05:
		problems.append("the Music bus does not follow its setting (%.1f dB at 50 %%)" % AudioServer.get_bus_volume_db(music_bus))
	GameSettings.set_value(GameSettings.KEY_VOLUME_MUSIC, 0.0)
	GameAudio.apply()
	if not AudioServer.is_bus_mute(music_bus):
		problems.append("the Music bus at 0 %% is not silent")
	GameSettings.set_value(GameSettings.KEY_VOLUME_MUSIC, 1.0)
	GameAudio.apply(true)

	# 3. The knob: the pointer finds it, a click turns it up, the wheel both ways, and it stops at its ends.
	game._enter_station(decks)
	await game._seconds(1.2)
	if decks._knob == null:
		problems.append("the gramophone has no volume knob")
		return problems
	decks.move_pointer_to(decks.screen_point_of("volume"))
	await game._frames(3)
	var start: int = TurntableState.VOLUME_START
	if decks.hover != "volume" or decks.hint() != StationTexts.GRAMO_VOLUME % [start + 1, TurntableState.VOLUME_STEPS]:
		problems.append("the pointer over the knob finds '%s' with the hint '%s'" % [decks.hover, decks.hint()])
	await game._shot("volume_knob", true)
	var turn_before: float = decks._knob_turn
	await game._gramophone_click("volume")
	await game._seconds(0.4)
	if tt.volume_step != start + 1 or is_equal_approx(decks._knob_turn, turn_before):
		problems.append("a click did not turn the knob up a step (step %d, turned %.2f)" % [tt.volume_step, decks._knob_turn - turn_before])
	if int(decks.sounds_played.get(&"tt_button", 0)) < 1:
		problems.append("the knob made no sound")
	for _notch: int in range(3):
		decks.mouse_button(_wheel(true))
	await game._seconds(0.4)
	if tt.volume_step != TurntableState.VOLUME_STEPS - 1 or not tt.is_loud():
		problems.append("the wheel did not turn the knob to its top (step %d)" % tt.volume_step)
	for _notch: int in range(7):
		decks.mouse_button(_wheel(false))
	if tt.volume_step != 0:
		problems.append("the wheel did not turn the knob down to its lowest (step %d)" % tt.volume_step)
	# Away from the knob the wheel still leafs through the covers.
	var front: int = decks.sleeve_order()[0]
	decks.move_pointer_to(decks.screen_point_of("sleeve:%d" % front))
	await game._frames(3)
	decks.mouse_button(_wheel(false))
	await game._seconds(1.0)
	if tt.volume_step != 0 or decks.sleeve_order()[0] == front:
		problems.append("away from the knob the wheel does not leaf through the covers (front %d, step %d)" % [decks.sleeve_order()[0], tt.volume_step])
	# A shut lid covers the knob with the rest of the deck.
	tt.toggle_lid()
	await game._seconds(0.8)
	decks.move_pointer_to(decks.screen_point_of("volume"))
	await game._frames(3)
	if decks.hover == "volume":
		problems.append("the knob is reached through the shut lid")
	tt.toggle_lid()
	await game._seconds(0.8)

	# 4. Music: its level follows the knob; at the top a friend asks to turn it down, lower nobody minds.
	var record_id: int = tt.tray[0]
	tt.take_out(record_id)
	tt.place_on_platter()
	tt.motor_on = true
	tt.platter_speed = 1.0
	tt.arm_radius = tt.music_in - 0.004
	tt.cue_down = true
	tt.needle_height = 0.0
	await game._seconds(1.0)
	if not tt.playing() or not music.playing:
		problems.append("the test could not start the music (zone %s, playing %s)" % [tt.zone(), music.playing])
		return problems
	for step: int in [0, 2, 4]:
		tt.set_volume(step)
		await game._frames(3)
		if absf(music.volume_db - RecordPlayer.VOLUME_DB[step]) > 0.01:
			problems.append("at step %d the music plays at %.1f dB, not %.1f" % [step, music.volume_db, RecordPlayer.VOLUME_DB[step]])
	if RecordPlayer.VOLUME_DB[TurntableState.VOLUME_START] > -6.0 or RecordPlayer.VOLUME_DB[TurntableState.VOLUME_STEPS - 1] != 0.0:
		problems.append("the gramophone does not start clearly quieter than it used to play")
	await game._seconds(game.LOUD_MUSIC_AFTER_SEC + 2.5)
	var said: Dictionary = reactions.history[reactions.history.size() - 1] if not reactions.history.is_empty() else {}
	if String(said.get("event", "")) != "music_loud":
		problems.append("nobody minds the music at the knob's top (last %s)" % [said])
	await game._shot("volume_loud", true)
	var count: int = reactions.history.size()
	tt.set_volume(TurntableState.VOLUME_STEPS - 2)
	reactions.tick(120.0)             # the cooldown is over: lower music still gets no word
	await game._seconds(game.LOUD_MUSIC_AFTER_SEC + 2.5)
	if reactions.history.size() != count:
		problems.append("a friend minds music below the knob's top")
	# The state carries the knob to the other players.
	var saved: Dictionary = tt.snapshot()
	tt.set_volume(0)
	tt.restore(saved)
	if tt.volume_step != TurntableState.VOLUME_STEPS - 2:
		problems.append("the knob's step does not travel in the turntable's snapshot")
	print("VOLUME said: %s" % [reactions.history])
	return problems


func _wheel(up: bool) -> InputEventMouseButton:
	var wheel: InputEventMouseButton = InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	return wheel


## Counts the sound players under `node` and names those that play straight on the Master bus.
func _on_master(node: Node, found: PackedStringArray) -> int:
	var count: int = 0
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D:
		count = 1
		@warning_ignore("unsafe_property_access")
		if node.bus == GameAudio.BUS_MASTER:
			found.append(String(node.get_path()))
	for child: Node in node.get_children():
		count += _on_master(child, found)
	return count
