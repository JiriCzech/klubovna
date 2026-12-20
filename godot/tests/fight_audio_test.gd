extends SceneTree
## Checks that every voice a `ZombieActor` may ask for exists as an imported OGG Vorbis stream and is found by
## `FinaleAudio.stream()` (so a renamed or missing file of `tools/build_fight_audio.py` is noticed):
##
##   godot --headless --path godot --script res://tests/fight_audio_test.gd [-- --also=<name>]
##
## `--also=<name>` adds one more name to look for; with a name that does not exist the test must fail (that is how
## the check itself is proved). Prints FIGHT_VOICES_OK <checks> or FIGHT_VOICES_FAIL with the names; exit code 0 or 1.

var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	var names: Array[StringName] = []
	for list: Array[StringName] in [ZombieActor.VOICE_IDLE, ZombieActor.VOICE_ATTACK, ZombieActor.VOICE_SNARL, ZombieActor.VOICE_HIT, ZombieActor.VOICE_DEATH]:
		names.append_array(list)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--also="):
			names.append(StringName(arg.trim_prefix("--also=")))
	var audio: FinaleAudio = FinaleAudio.new()
	var failures: PackedStringArray = PackedStringArray()
	var seen: Dictionary[StringName, bool] = {}
	for sound: StringName in names:
		if seen.has(sound):
			failures.append("%s is listed twice" % sound)
			continue
		seen[sound] = true
		var res: AudioStream = audio.stream(sound)
		if res == null:
			failures.append("%s: no stream" % sound)
		elif not res is AudioStreamOggVorbis:
			failures.append("%s: %s, not OGG Vorbis (an older file of the same name is found first)" % [sound, res.get_class()])
		elif res.get_length() < 0.1:
			failures.append("%s: only %.2f s long" % [sound, res.get_length()])
	audio.free()
	if failures.is_empty():
		print("FIGHT_VOICES_OK %d" % names.size())
		quit(0)
	else:
		print("FIGHT_VOICES_FAIL %d of %d:\n  %s" % [failures.size(), names.size(), "\n  ".join(failures)])
		quit(1)
	return false
