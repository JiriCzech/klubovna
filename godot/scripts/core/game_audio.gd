class_name GameAudio
extends RefCounted
## The game's audio buses and the player's three volumes (settings: Hlavní, Hudba, Zvuky).
##
##   Master  <-  Music   the gramophone's record, the menu's tune, the end tune
##           <-  Sfx     everything else
##
## A sound player picks "Music" itself; every other player that enters the tree still on "Master" is moved to
## "Sfx" (`route`, hooked to the tree by the autoload `App`), so no player has to name its bus. Effects that the
## game puts on the Master bus (the fight's low-pass, the tests' capture) still hear everything.

const BUS_MASTER: StringName = &"Master"
const BUS_MUSIC: StringName = &"Music"
const BUS_SFX: StringName = &"Sfx"
const BUSES: Dictionary[StringName, String] = {
	BUS_MASTER: GameSettings.KEY_VOLUME_MASTER, BUS_MUSIC: GameSettings.KEY_VOLUME_MUSIC, BUS_SFX: GameSettings.KEY_VOLUME_SFX}
## A slider at or under this is silence.
const SILENT_UNDER: float = 0.005


## Adds the Music and Sfx buses when they are missing. Safe to call again.
static func setup() -> void:
	for bus_name: StringName in [BUS_MUSIC, BUS_SFX]:
		if AudioServer.get_bus_index(bus_name) >= 0:
			continue
		AudioServer.add_bus()
		var bus: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, bus_name)
		AudioServer.set_bus_send(bus, BUS_MASTER)


## Sets the three buses to the player's volumes; with `defaults` to full volume (tests: they must not depend on
## what the player set).
static func apply(defaults: bool = false) -> void:
	for bus_name: StringName in BUSES:
		var bus: int = AudioServer.get_bus_index(bus_name)
		if bus < 0:
			continue
		var level: float = 1.0 if defaults else GameSettings.volume(BUSES[bus_name])
		AudioServer.set_bus_mute(bus, level <= SILENT_UNDER)
		AudioServer.set_bus_volume_db(bus, volume_db(level))


## A slider's 0..1 as decibels: the square of it, so the lower half of the slider is not all but silent.
static func volume_db(level: float) -> float:
	var clamped: float = clampf(level, 0.0, 1.0)
	return linear_to_db(maxf(clamped * clamped, 0.00001))


## A node entered the tree: a sound player still on Master belongs to Sfx.
static func route(node: Node) -> void:
	if node is AudioStreamPlayer:
		var plain: AudioStreamPlayer = node
		if plain.bus == BUS_MASTER:
			plain.bus = BUS_SFX
	elif node is AudioStreamPlayer3D:
		var spatial: AudioStreamPlayer3D = node
		if spatial.bus == BUS_MASTER:
			spatial.bus = BUS_SFX
	elif node is AudioStreamPlayer2D:
		var flat: AudioStreamPlayer2D = node
		if flat.bus == BUS_MASTER:
			flat.bus = BUS_SFX
