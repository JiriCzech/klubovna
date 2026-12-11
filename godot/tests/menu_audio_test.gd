extends SceneTree
## Test of the title scene's sounds (plan_flow_vecera, block 2, step 2f) and of what it shares with the game scene:
## - every stream the scene, the game scene and the finale play loads, has a length, and loops exactly when it should;
## - each cue of the arrival (`ArrivalScene.cue`) plays its sounds, counted in `MenuAudio.played` / `sounds_played`;
## - the wind turns muffled and quieter when the door shuts, the neon's hum starts; no room tone anywhere;
## - the tune plays quietly and fades out when the arrival begins; the wind follows the gusts in level and pitch;
## - the game scene's neon hum has the level the title scene ends on;
## - the credits sheet names the two CC BY tunes the way the freesound manifest does.
##
##   godot --headless --path godot --script res://tests/menu_audio_test.gd
##
## Prints MENU_AUDIO_OK <checks> or MENU_AUDIO_FAIL with the failed checks; exit code 0 or 1. Takes about 15 s (the
## fades run in real time).

## The sounds each cue plays, each once (the gate's latch twice over the two cues, `step` `STEP_CUES` times).
const CUE_SOUNDS: Dictionary[StringName, Array] = {
	&"step": [&"snow_step"],
	&"gate_open": [&"gate_latch", &"gate_creak"],
	&"gate_shut": [&"gate_latch"],
	&"door_unlock": [&"key_unlock"],
	&"door_open": [&"door_open"],
	&"door_shut": [&"door_shut"],
	&"lights_on": [&"switch_click"],
	&"neon_on": [&"neon_start"],
}
const MANIFEST: String = "../../klubovna-progress/freesound/manifest.json"
const TUNE_IDS: Array[int] = [431520, 866785]
const STEP_CUES: int = 3

var _checks: int = 0
var _failures: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_streams()
	_test_game_levels()
	_test_credits()
	_test_steps()
	await _test_cues()
	await _test_tune_and_wind()
	if _failures.is_empty():
		print("MENU_AUDIO_OK %d checks" % _checks)
	else:
		print("MENU_AUDIO_FAIL %d of %d checks:\n  %s" % [_failures.size(), _checks, "\n  ".join(_failures)])
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok and _failures.size() < 40:
		_failures.append(what)


# --------------------------------------------------------------------------------------------
# The files
# --------------------------------------------------------------------------------------------

func _test_streams() -> void:
	var looped: Array[AudioStream] = MenuAudio.looped_streams()
	_check(looped.size() == 2, "two loops expected (the wind and the neon's hum), got %d" % looped.size())
	for stream: AudioStream in MenuAudio.all_streams():
		var vorbis: AudioStreamOggVorbis = stream as AudioStreamOggVorbis
		_check(vorbis != null, "%s is not an Ogg Vorbis stream" % stream)
		if vorbis == null:
			continue
		var file_name: String = vorbis.resource_path.get_file()
		_check(vorbis.get_length() > 0.05, "%s has no length" % file_name)
		_check(vorbis.loop == looped.has(stream), "%s: loop is %s, expected %s" % [file_name, vorbis.loop, looped.has(stream)])
	for stream: AudioStream in looped:
		var length: float = stream.get_length()
		_check(length >= 10.0 and length <= 90.0, "%s: a loop of %.1f s" % [stream.resource_path.get_file(), length])
	var finale: Dictionary = (load("res://scripts/finale/zombie_finale.gd") as Script).get_script_constant_map()
	var end_tune: AudioStreamOggVorbis = finale.get("END_TUNE") as AudioStreamOggVorbis
	_check(end_tune != null and end_tune.get_length() > 100.0 and not end_tune.loop, "the end card's tune is missing or loops")
	# The three sets of snow steps: each loads, has 5-6 short single steps, none loops.
	_check(MenuAudio.STEP_SETS.size() == 3 and MenuAudio.STEP_SETS.has("a") and MenuAudio.STEP_SETS.has("b") and MenuAudio.STEP_SETS.has("c"), "the step sets are not a, b and c")
	_check(MenuAudio.DEFAULT_STEP_SET == "a", "the default step set is %s, not a (the user's pick)" % MenuAudio.DEFAULT_STEP_SET)
	for set_name: String in MenuAudio.STEP_SETS:
		var streams: Array = MenuAudio.STEP_SETS[set_name]
		_check(streams.size() >= 5 and streams.size() <= 6, "step set %s has %d steps, expected 5-6" % [set_name, streams.size()])
		for stream: AudioStream in streams:
			var length: float = stream.get_length()
			_check(length >= 0.3 and length <= 1.0 and not (stream as AudioStreamOggVorbis).loop, "%s: a step of %.2f s" % [stream.resource_path.get_file(), length])
			_check(stream.resource_path.contains("snow_step_%s_" % set_name), "%s is in set %s" % [stream.resource_path.get_file(), set_name])
	# The door and the gate are short, as the play test asked.
	var sounds: Dictionary = (load("res://scripts/menu/menu_audio.gd") as Script).get_script_constant_map()["SOUNDS"]
	_check((sounds[&"door_open"] as AudioStream).get_length() <= 1.3, "the door's opening creak is %.2f s, over 1.3 s" % (sounds[&"door_open"] as AudioStream).get_length())
	_check((sounds[&"gate_creak"] as AudioStream).get_length() <= 1.2, "the gate's creak is %.2f s, over 1.2 s" % (sounds[&"gate_creak"] as AudioStream).get_length())


## The game scene's neon hum plays at the level the title scene's arrival ends on; neither scene has a room tone.
func _test_game_levels() -> void:
	var game: Dictionary = (load("res://scripts/world/clubhouse_game.gd") as Script).get_script_constant_map()
	var mine: Dictionary = (load("res://scripts/menu/menu_audio.gd") as Script).get_script_constant_map()
	for key: String in ["ROOM_TONE", "ROOM_TONE_DB"]:
		_check(not game.has(key) and not mine.has(key), "%s is back: the room is to be silent" % key)
	for key: String in ["NEON_HUM_DB", "NEON_HUM_UNIT_SIZE"]:
		_check(game.has(key) and mine.has(key) and is_equal_approx(float(game[key]), float(mine[key])),
				"%s differs between the game scene and the title scene" % key)
	for key: String in ["NEON_HUM"]:
		var stream: AudioStreamOggVorbis = game.get(key) as AudioStreamOggVorbis
		_check(stream != null and stream.loop, "the game scene's %s is missing or does not loop" % key)
		_check(stream != null and stream.resource_path == (mine.get(key) as AudioStream).resource_path, "the game scene's %s is not the title scene's file" % key)
	# In the room the hum is faint and heard only near the sign (about 1.5 m), gone before the table in the middle.
	_check(float(game.get("NEON_HUM_NEAR_DB", 0.0)) <= -6.0, "the game's hum is not quieter than the arrival's (NEON_HUM_NEAR_DB %s)" % game.get("NEON_HUM_NEAR_DB"))
	var reach: float = float(game.get("NEON_HUM_MAX_DISTANCE", 0.0))
	_check(reach >= 2.0 and reach <= 3.5, "the game's hum reaches %.1f m, expected 2-3.5 m" % reach)
	_check(float(mine.get("NEON_HUM_REST_DB", 0.0)) <= -24.0 and float(mine.get("NEON_HUM_REST_DB", 0.0)) >= -28.0, "the arrival's hum rests at %s dB, expected about -26" % mine.get("NEON_HUM_REST_DB"))


func _test_credits() -> void:
	var shown: String = CreditsPanel.new().text()
	for line: String in CreditsPanel.TUNE_LINES:
		_check(shown.contains(line), "the credits lack: %s" % line)
	_check(shown.contains("CC BY") or shown.contains("Attribution 4.0"), "the credits do not name the licence of the tunes")
	var path: String = ProjectSettings.globalize_path("res://").path_join(MANIFEST).simplify_path()
	if not FileAccess.file_exists(path):
		print("MENU_AUDIO note: %s not found, the credits are not compared with the manifest" % path)
		return
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	_check(manifest is Array, "the manifest does not parse")
	if not manifest is Array:
		return
	for tune_id: int in TUNE_IDS:
		var found: bool = false
		for entry: Dictionary in manifest:
			if int(entry["id"]) == tune_id:
				found = true
				_check(shown.contains(String(entry["name"])), "the credits lack the title of %d: %s" % [tune_id, entry["name"]])
				_check(shown.contains(String(entry["author"])), "the credits lack the author of %d: %s" % [tune_id, entry["author"]])
				_check(String(entry["license"]).contains("/by/4.0"), "%d is not CC BY 4.0 in the manifest" % tune_id)
		_check(found, "%d is not in the manifest" % tune_id)


# --------------------------------------------------------------------------------------------
# The snow steps
# --------------------------------------------------------------------------------------------

## `step_set` chooses the set; every step is a file of that set, never the same one twice in a row, a little different
## in level and pitch each time, and quiet.
func _test_steps() -> void:
	var audio: MenuAudio = MenuAudio.new()
	root.add_child(audio)
	_check(audio.step_set == "a", "the steps do not start from set a (%s)" % audio.step_set)
	var at: Vector3 = Vector3(0.0, 0.0, -3.0)
	for set_name: String in ["a", "b", "c"]:
		audio.step_set = set_name
		_check(audio.step_set == set_name, "step_set does not switch to %s" % set_name)
		audio.step_history.clear()
		var used: Dictionary[String, bool] = {}
		var lowest_db: float = 100.0
		var highest_db: float = -100.0
		var lowest_pitch: float = 10.0
		var highest_pitch: float = 0.0
		for _i: int in range(40):
			audio.play_step(at)
			used[audio.last_step_path] = true
			_check(audio.last_step_path.contains("snow_step_%s_" % set_name), "set %s played %s" % [set_name, audio.last_step_path])
			lowest_db = minf(lowest_db, audio.last_step_db)
			highest_db = maxf(highest_db, audio.last_step_db)
			lowest_pitch = minf(lowest_pitch, audio.last_step_pitch)
			highest_pitch = maxf(highest_pitch, audio.last_step_pitch)
		var repeated: int = 0
		for i: int in range(1, audio.step_history.size()):
			if audio.step_history[i] == audio.step_history[i - 1]:
				repeated += 1
		_check(repeated == 0, "set %s: the same step twice in a row, %d times" % [set_name, repeated])
		_check(used.size() >= 4, "set %s uses only %d of its steps" % [set_name, used.size()])
		_check(highest_db <= -7.0 and lowest_db >= -11.0, "set %s: steps at %.1f..%.1f dB, expected -10.5..-7.5" % [set_name, lowest_db, highest_db])
		_check(highest_db - lowest_db > 1.0, "set %s: the level hardly varies (%.2f dB)" % [set_name, highest_db - lowest_db])
		_check(highest_pitch - lowest_pitch > 0.04 and lowest_pitch >= 0.93 and highest_pitch <= 1.07, "set %s: pitch %.3f..%.3f" % [set_name, lowest_pitch, highest_pitch])
	audio.step_set = "z"
	_check(audio.step_set == "c", "a step set that does not exist was accepted (%s)" % audio.step_set)
	audio.free()


## Waits until `seconds` after `since_msec` (a `Time.get_ticks_msec()` value) have passed.
func _wait_until(since_msec: int, seconds: float) -> void:
	var left: float = seconds - float(Time.get_ticks_msec() - since_msec) / 1000.0
	if left > 0.0:
		await create_timer(left).timeout


# --------------------------------------------------------------------------------------------
# The arrival's cues
# --------------------------------------------------------------------------------------------

func _quiet_night() -> YardNight:
	var night: YardNight = YardNight.new()
	night.running = false           # the gusts are set by the test
	root.add_child(night)
	return night


func _test_cues() -> void:
	var arrival: ArrivalScene = ArrivalScene.new()     # not set up: only its `cue` signal is used
	root.add_child(arrival)
	var night: YardNight = _quiet_night()
	var audio: MenuAudio = MenuAudio.new()
	root.add_child(audio)
	audio.setup(arrival, night)
	_check(audio.tune_playing(), "the menu tune does not play at the start")
	_check(AudioServer.get_bus_index(MenuAudio.WIND_BUS) >= 0, "the wind has no bus")
	_check(audio.wind_cutoff_hz() > 10000.0, "the wind is muffled before the door shuts (%.0f Hz)" % audio.wind_cutoff_hz())
	_check(not audio.hum_playing(), "the hum plays before the arrival")

	var at: Vector3 = Vector3(1.0, 1.0, 5.0)
	for _i: int in range(STEP_CUES):
		arrival.cue.emit(&"step", at)
	arrival.cue.emit(&"gate_open", at)
	_check(int(audio.sounds_played.get(&"gate_latch", 0)) == 1 and int(audio.sounds_played.get(&"gate_creak", 0)) == 0, "gate_open does not start with the latch alone")
	await create_timer(MenuAudio.GATE_CREAK_DELAY_SEC + 0.3).timeout
	_check(int(audio.sounds_played.get(&"gate_creak", 0)) == 1, "the gate's creak does not follow its latch")
	# gate_shut: only a quiet latch, at once (no creak, no delay).
	arrival.cue.emit(&"gate_shut", at)
	_check(int(audio.sounds_played.get(&"gate_latch", 0)) == 2, "gate_shut does not play its latch at once (latch played %d times)" % audio.sounds_played.get(&"gate_latch", 0))
	_check(int(audio.sounds_played.get(&"gate_creak", 0)) == 1, "gate_shut plays a creak")
	await create_timer(0.4).timeout
	arrival.cue.emit(&"door_unlock", at)
	arrival.cue.emit(&"door_open", at)
	await create_timer(0.2).timeout
	arrival.cue.emit(&"door_shut", at)
	await create_timer(MenuAudio.WIND_MUFFLE_SEC + 0.3).timeout
	_check(audio.wind_cutoff_hz() < 2000.0, "the wind is not muffled after the door shut (%.0f Hz)" % audio.wind_cutoff_hz())
	_check(is_equal_approx(audio.wind_base_db, MenuAudio.WIND_INSIDE_DB), "the wind is not quieter inside (%.1f dB)" % audio.wind_base_db)
	arrival.cue.emit(&"lights_on", at)
	arrival.cue.emit(&"neon_on", at)
	var neon_msec: int = Time.get_ticks_msec()
	_check(not audio.hum_playing(), "the neon's hum starts with its first flicker")
	await create_timer(MenuAudio.NEON_HUM_DELAY_SEC + 0.4).timeout
	_check(audio.hum_playing(), "the neon's hum does not start after its start sound")
	# The hum fades in, holds its level, then dims to the rest level and stays there.
	var fade_end: float = MenuAudio.NEON_HUM_DELAY_SEC + MenuAudio.NEON_HUM_FADE_SEC
	await _wait_until(neon_msec, fade_end + 0.4)
	_check(audio.hum_volume_db() >= MenuAudio.NEON_HUM_DB - 1.5, "the hum is not at its level after its fade-in (%.1f dB)" % audio.hum_volume_db())
	await _wait_until(neon_msec, fade_end + MenuAudio.NEON_HUM_HOLD_SEC * 0.8)
	_check(audio.hum_volume_db() >= MenuAudio.NEON_HUM_DB - 1.5, "the hum does not hold its level (%.1f dB at 80 %% of the hold)" % audio.hum_volume_db())
	await _wait_until(neon_msec, fade_end + MenuAudio.NEON_HUM_HOLD_SEC + MenuAudio.NEON_HUM_DIM_SEC * 0.5)
	var dimming: float = audio.hum_volume_db()
	_check(dimming < MenuAudio.NEON_HUM_DB - 3.0 and dimming > MenuAudio.NEON_HUM_REST_DB + 3.0, "the hum does not dim gradually (%.1f dB halfway)" % dimming)
	await _wait_until(neon_msec, fade_end + MenuAudio.NEON_HUM_HOLD_SEC + MenuAudio.NEON_HUM_DIM_SEC + 0.4)
	_check(absf(audio.hum_volume_db() - MenuAudio.NEON_HUM_REST_DB) < 1.0, "the hum does not rest at %.0f dB (%.1f dB)" % [MenuAudio.NEON_HUM_REST_DB, audio.hum_volume_db()])
	_check(audio.hum_playing(), "the hum stops instead of resting")

	for id: StringName in CUE_SOUNDS:
		_check(int(audio.played.get(id, 0)) == (STEP_CUES if id == &"step" else 1), "cue %s was heard %d times" % [id, audio.played.get(id, 0)])
	var expected: Dictionary[StringName, int] = {}
	for id: StringName in CUE_SOUNDS:
		for sound: StringName in CUE_SOUNDS[id]:
			expected[sound] = int(expected.get(sound, 0)) + (STEP_CUES if id == &"step" else 1)
	expected[MenuAudio.HUM_SOUND] = 1
	expected[MenuAudio.WIND_SOUND] = 1
	expected[MenuAudio.TUNE_SOUND] = 1
	for sound: StringName in expected:
		_check(int(audio.sounds_played.get(sound, 0)) == expected[sound], "sound %s played %d times, expected %d" % [sound, audio.sounds_played.get(sound, 0), expected[sound]])
	for sound: StringName in audio.sounds_played:
		_check(expected.has(sound), "an unexpected sound played: %s" % sound)
	audio.free()
	arrival.free()
	night.free()
	_check(AudioServer.get_bus_index(MenuAudio.WIND_BUS) < 0, "the wind's bus stays after the scene is gone")


# --------------------------------------------------------------------------------------------
# The menu: the tune and the wind
# --------------------------------------------------------------------------------------------

func _test_tune_and_wind() -> void:
	var night: YardNight = _quiet_night()
	var audio: MenuAudio = MenuAudio.new()
	root.add_child(audio)
	audio.setup(null, night)
	await create_timer(MenuAudio.TUNE_FADE_IN_SEC + 0.3).timeout
	_check(audio.tune_playing() and absf(audio.tune_volume_db() - MenuAudio.TUNE_DB) < 0.5, "the tune is not at its level after its fade-in (%.1f dB)" % audio.tune_volume_db())
	_check(absf(audio.wind_volume_db() - MenuAudio.WIND_CALM_DB) < 0.5, "the calm wind is at %.1f dB, not %.1f" % [audio.wind_volume_db(), MenuAudio.WIND_CALM_DB])
	_check(absf(audio.wind_pitch() - 1.0) < 0.005, "the calm wind's pitch is %.3f" % audio.wind_pitch())
	night.gust = 1.0
	await create_timer(1.6).timeout
	_check(audio.wind_volume_db() > MenuAudio.WIND_CALM_DB + 0.8 * MenuAudio.WIND_GUST_DB, "a full gust does not raise the wind (%.1f dB)" % audio.wind_volume_db())
	_check(audio.wind_pitch() > 1.0 + 0.8 * MenuAudio.WIND_GUST_PITCH, "a full gust does not lift the wind's pitch (%.3f)" % audio.wind_pitch())
	night.gust = 0.0

	audio.begin_arrival()
	await create_timer(MenuAudio.TUNE_FADE_OUT_SEC * 0.5).timeout
	var half: float = audio.tune_volume_db()
	_check(audio.tune_playing() and half < MenuAudio.TUNE_DB - 3.0 and half > MenuAudio.SILENT_DB + 3.0, "the tune does not fade out gradually (%.1f dB after half the time)" % half)
	await create_timer(MenuAudio.TUNE_FADE_OUT_SEC * 0.5 + 0.4).timeout
	_check(not audio.tune_playing(), "the tune still plays after its fade-out")
	audio.free()
	night.free()
