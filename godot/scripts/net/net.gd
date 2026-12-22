extends Node
## Autoload `Net`: the connection of 2 to 4 players on one local network, and who they are.
##
## One player creates the game (the host, participant 1), the others join by its address. The host decides
## everything about the world (`plan_multiplayer.md`); this node only carries messages and keeps the list of
## players. Every message is a kind and an array of plain values, so both builds agree on a handful of remote
## calls that never change. Without a network game everything here answers "off" and costs nothing.
##
## Messages that come before the game scene is ready wait in an inbox (`attach`), so a computer that loads
## slower misses nothing.

## The list of players changed (somebody joined or left, on every computer).
signal lobby_changed
## On a joining computer: the host took us in.
signal joined
## Joining or creating did not work, or the host refused; the text is for the player.
signal failed(reason: String)
## The host starts the evening: everybody goes into the game.
signal game_starting(mode: int)
## A message for the running game. `from`: the participant who sent it (1 = the host).
signal received(kind: StringName, from: int, data: Array)
## A player is gone from the running game.
signal player_left(participant: int)
## The network game is over for this computer; the text is for the player ("" = left by choice).
signal ended(reason: String)

enum Role { OFF, HOST, CLIENT }

const PORT: int = 24857
const MAX_PLAYERS: int = 4
const HOST_ID: int = 1
## Raise it whenever the messages change: builds that differ do not play together.
const PROTOCOL: int = 1
const BUILD_FILE: String = "res://data/build.json"
const JOIN_TIMEOUT_SEC: float = 8.0
const CHANNEL_FAST: int = 1

const TEXT_CANNOT_HOST: String = "Hru se nepodařilo založit. Neběží už na tomhle počítači jednou?"
const TEXT_BAD_ADDRESS: String = "Tahle adresa nevypadá správně."
const TEXT_NO_ANSWER: String = "Nikdo neodpovídá. Zkontroluj adresu, Wi-Fi a firewall."
const TEXT_OTHER_BUILD: String = "Každý máte jinou verzi hry."
const TEXT_FULL: String = "Hra je plná."
const TEXT_RUNNING: String = "Hra už běží."
const TEXT_HOST_GONE: String = "Spojení se ztratilo."

var role: Role = Role.OFF:
	set(value):
		role = value
		App.shared_time = role != Role.OFF
## participant -> {"name": String, "look": Dictionary}
var players: Dictionary[int, Dictionary] = {}
## The evening runs (nobody can join any more).
var running: bool = false

var _my_id: int = HOST_ID
var _peer_of: Dictionary[int, int] = {}          # host only: participant -> network peer
var _look: Dictionary = {}
var _name: String = ""
var _join_left: float = -1.0
var _attached: bool = false
var _inbox: Array[Array] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)


func is_on() -> bool:
	return role != Role.OFF


func is_host() -> bool:
	return role == Role.HOST


func is_client() -> bool:
	return role == Role.CLIENT


## This computer's participant (1 in a solo game).
func my_id() -> int:
	return _my_id


## The participants of the game in order (only this one in a solo game).
func ids() -> Array[int]:
	var out: Array[int] = []
	for id: int in players:
		out.append(id)
	out.sort()
	return out


func name_of(participant: int) -> String:
	return String(players.get(participant, {}).get("name", ""))


## What both builds must agree on.
func build_id() -> String:
	var stamp: String = ""
	if FileAccess.file_exists(BUILD_FILE):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUILD_FILE))
		if parsed is Dictionary:
			stamp = String((parsed as Dictionary).get("build", ""))
	return "%d/%s" % [PROTOCOL, stamp]


## The addresses of this computer on local networks, the most likely one first.
func local_addresses() -> PackedStringArray:
	var home: PackedStringArray = PackedStringArray()
	var other: PackedStringArray = PackedStringArray()
	for address: String in IP.get_local_addresses():
		if not address.is_valid_ip_address() or address.contains(":") or address.begins_with("127.") or address.begins_with("169.254."):
			continue
		if address.begins_with("192.168."):
			home.append(address)
		elif address.begins_with("10.") or address.begins_with("172."):
			other.append(address)
	home.append_array(other)
	return home


## Creates a game on this computer. `look`: the own character (`CharacterAppearance.to_dict()`).
func host(player_name: String, look: Dictionary, port: int = PORT) -> bool:
	leave()
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	if peer.create_server(port, MAX_PLAYERS - 1) != OK:
		failed.emit(TEXT_CANNOT_HOST)
		return false
	multiplayer.multiplayer_peer = peer
	role = Role.HOST
	_my_id = HOST_ID
	players = {HOST_ID: {"name": player_name, "look": look}}
	lobby_changed.emit()
	return true


## Joins the game at `address`; `joined` or `failed` tells how it went.
func join(address: String, player_name: String, look: Dictionary, port: int = PORT) -> bool:
	leave()
	var clean: String = address.strip_edges()
	if not clean.is_valid_ip_address():
		failed.emit(TEXT_BAD_ADDRESS)
		return false
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	if peer.create_client(clean, port) != OK:
		failed.emit(TEXT_NO_ANSWER)
		return false
	multiplayer.multiplayer_peer = peer
	role = Role.CLIENT
	_name = player_name
	_look = look
	_join_left = JOIN_TIMEOUT_SEC
	return true


## Ends the network game on this computer (the host's leaving ends it for everybody).
func leave() -> void:
	if role == Role.OFF:
		return
	role = Role.OFF
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	players.clear()
	_peer_of.clear()
	_inbox.clear()
	_attached = false
	_my_id = HOST_ID
	_join_left = -1.0
	running = false
	lobby_changed.emit()


## Host: everybody goes into the game. `mode`: how the evening starts (`EveningStart.Mode`).
func start_game(mode: int) -> void:
	if role != Role.HOST or running:
		return
	running = true
	_start.rpc(mode)
	game_starting.emit(mode)


## Host: another round with the same players. Everybody's scene closes its part of the network and loads anew; what
## comes meanwhile waits for the new one (`attach`).
func play_again(mode: int) -> void:
	if role != Role.HOST or not running:
		return
	_start.rpc(mode)
	game_starting.emit(mode)


## The game scene is ready to take messages: those that waited come now, in their order.
func attach() -> void:
	_attached = true
	var waiting: Array[Array] = _inbox.duplicate()
	_inbox.clear()
	for message: Array in waiting:
		received.emit(message[0], message[1], message[2])


## The game scene is going away.
func detach() -> void:
	_attached = false


# --------------------------------------------------------------------------------------------
# Sending
# --------------------------------------------------------------------------------------------

## A joined player's wish for the host. On the host itself it is delivered at once.
func to_host(kind: StringName, data: Array = []) -> void:
	if role == Role.CLIENT:
		if _connected():
			_message.rpc_id(1, kind, data)
	elif role == Role.HOST:
		_deliver(kind, HOST_ID, data)


## Host: false for a computer that is just leaving; sending to it only prints an error.
func _reachable(peer: int) -> bool:
	var enet: ENetMultiplayerPeer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var line: ENetPacketPeer = enet.get_peer(peer) if enet != null else null
	return line != null and line.get_state() == ENetPacketPeer.STATE_CONNECTED


## The host tells everybody else; `except` already knows it.
func to_all(kind: StringName, data: Array = [], except: int = 0) -> void:
	if role != Role.HOST:
		return
	for participant: int in _peer_of:
		if participant != except and _reachable(_peer_of[participant]):
			_message.rpc_id(_peer_of[participant], kind, data)


func to_player(participant: int, kind: StringName, data: Array = []) -> void:
	if role == Role.HOST and _peer_of.has(participant) and _reachable(_peer_of[participant]):
		_message.rpc_id(_peer_of[participant], kind, data)


## Positions and the like: the newest counts, a lost one does not matter.
func to_all_fast(kind: StringName, data: Array, except: int = 0) -> void:
	if role != Role.HOST:
		return
	for participant: int in _peer_of:
		if participant != except and _reachable(_peer_of[participant]):
			_quick.rpc_id(_peer_of[participant], kind, data)


func to_host_fast(kind: StringName, data: Array) -> void:
	if role == Role.CLIENT and _connected():
		_quick.rpc_id(1, kind, data)


func _connected() -> bool:
	return multiplayer.multiplayer_peer != null \
			and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _deliver(kind: StringName, from: int, data: Array) -> void:
	if _attached:
		received.emit(kind, from, data)


@rpc("any_peer", "call_remote", "reliable")
func _message(kind: StringName, data: Array) -> void:
	var from: int = _sender()
	if from == 0:
		return
	if _attached:
		received.emit(kind, from, data)
	else:
		_inbox.append([kind, from, data])


@rpc("any_peer", "call_remote", "unreliable_ordered", CHANNEL_FAST)
func _quick(kind: StringName, data: Array) -> void:
	var from: int = _sender()
	if from != 0:
		_deliver(kind, from, data)


## The participant behind the peer whose message is being handled (0 = nobody we know).
func _sender() -> int:
	var peer: int = multiplayer.get_remote_sender_id()
	if role == Role.CLIENT:
		return HOST_ID if peer == 1 else 0
	for participant: int in _peer_of:
		if _peer_of[participant] == peer:
			return participant
	return 0


# --------------------------------------------------------------------------------------------
# Coming and going
# --------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _join_left >= 0.0:
		_join_left -= delta
		if _join_left < 0.0:
			_give_up(TEXT_NO_ANSWER)


func _give_up(reason: String) -> void:
	leave()
	failed.emit(reason)


func _on_connected() -> void:
	_hello.rpc_id(1, build_id(), _name, _look)


func _on_connection_failed() -> void:
	if role == Role.CLIENT:
		_give_up(TEXT_NO_ANSWER)


func _on_server_gone() -> void:
	if role != Role.CLIENT:
		return
	var in_lobby: bool = players.is_empty()
	leave()
	if in_lobby:
		failed.emit(TEXT_HOST_GONE)
	else:
		ended.emit(TEXT_HOST_GONE)


func _on_peer_connected(_peer: int) -> void:
	pass        # the newcomer introduces themselves (`_hello`)


func _on_peer_disconnected(peer: int) -> void:
	if role != Role.HOST:
		return
	for participant: int in _peer_of.keys():
		if _peer_of[participant] == peer:
			_peer_of.erase(participant)
			players.erase(participant)
			for other: int in _peer_of.values():
				if _reachable(other):
					_roster.rpc_id(other, players)
					if running:
						_gone.rpc_id(other, participant)
			lobby_changed.emit()
			if running:
				player_left.emit(participant)
			return


@rpc("any_peer", "call_remote", "reliable")
func _hello(build: String, player_name: String, look: Dictionary) -> void:
	if role != Role.HOST:
		return
	var peer: int = multiplayer.get_remote_sender_id()
	var refusal: String = ""
	if build != build_id():
		refusal = TEXT_OTHER_BUILD
	elif running:
		refusal = TEXT_RUNNING
	elif players.size() >= MAX_PLAYERS:
		refusal = TEXT_FULL
	if not refusal.is_empty():
		_refused.rpc_id(peer, refusal)
		return
	var participant: int = 0
	for id: int in range(HOST_ID + 1, MAX_PLAYERS + 1):
		if not players.has(id):
			participant = id
			break
	_peer_of[participant] = peer
	players[participant] = {"name": _free_name(player_name), "look": look}
	_welcome.rpc_id(peer, participant)
	_roster.rpc(players)
	lobby_changed.emit()


## Two players of one name would be hard to tell apart in the messages: the second one gets a number.
func _free_name(wanted: String) -> String:
	var base: String = wanted.strip_edges().substr(0, 20)
	if base.is_empty():
		base = "Hráč"
	var taken: PackedStringArray = PackedStringArray()
	for participant: int in players:
		taken.append(name_of(participant))
	var out: String = base
	var number: int = 2
	while taken.has(out):
		out = "%s %d" % [base, number]
		number += 1
	return out


@rpc("authority", "call_remote", "reliable")
func _welcome(participant: int) -> void:
	_my_id = participant
	_join_left = -1.0
	joined.emit()


@rpc("authority", "call_remote", "reliable")
func _refused(reason: String) -> void:
	_give_up(reason)


@rpc("authority", "call_remote", "reliable")
func _roster(list: Dictionary) -> void:
	players.clear()
	for participant: int in list:
		players[participant] = list[participant]
	lobby_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _start(mode: int) -> void:
	running = true
	game_starting.emit(mode)


@rpc("authority", "call_remote", "reliable")
func _gone(participant: int) -> void:
	player_left.emit(participant)
