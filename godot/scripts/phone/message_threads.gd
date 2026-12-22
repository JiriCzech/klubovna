class_name MessageThreads
extends RefCounted
## The phone's message threads: what has been said, the replies the player can pick, and the answers
## that arrive after a short "typing" pause. No drawing: the messages app shows it, the tests drive it.
##
## Content is plain data (`data/phone/messages.json`):
##   {"contacts": {role: name}, "threads": [{"id", "title", "members": [roles], "history": [message],
##    "unread": n, "start": node id, "nodes": {node id: {"incoming": [message], "choices": [{"text", "next"}],
##    "photo": [{"if": subject, "next"}]}}, "photo_replies": pools}], "photo_replies": pools}
## A message is {"from": role, "text": "..."}. The roles a, b, c are the friends at the table and me is
## the player; their names come from the game. {a}, {b}, {c} and {me} in any text are filled in.
## A node without choices ends the thread.
## Photos: a photo the player sends takes the node's first "photo" handler whose subject is in the
## photo (or that names none) to its next node. Without one that fits, a member answers with a line of
## the thread's "photo_replies" (else the top-level ones): {"self": [...]} when that member is in the
## photo, {subject: [...]} for a subject in it, {"any": [...]} otherwise. The subjects of a photo are
## names the game gives to what the camera saw (the roles of the friends, "stove").
## Player threads (network game): threads between real players, added after `setup` with
## `add_player_thread`. Their roles are "p1".."p4" (the others) and me. Texts are typed, arrive at once
## and are shown as written (no {role} filling, no typing pause, no replies to pick, no photos).

## A message was added to a thread: {"from": role, "name": shown name, "text": filled text, "mine": bool,
## "photo": the file of a sent photo or ""}.
signal message_added(thread_id: String, message: Dictionary)
## Somebody started or stopped typing in a thread ("" = nobody).
signal typing_changed(thread_id: String, who: String)
## The player typed a message into a player thread (already cleaned): the game carries it to the others.
signal text_sent(thread_id: String, text: String)

const TEXT_MAX: int = 120                   # the longest typed message, in characters
const SHARED_THREAD: String = "all"         # the player thread of everybody
const DEFAULT_FILE: String = "res://data/phone/messages.json"
const READ_PAUSE: float = 0.9               # seconds before the friend starts typing
const TYPE_PER_CHAR: float = 0.035
const TYPE_LEAST: float = 0.7

## The thread being looked at: its new messages do not count as unread.
var viewing: String = ""

var _threads: Array[Dictionary] = []        # {id, title, members, messages, unread, node, queue, typing, wait, photos}
var _nodes: Dictionary[String, Dictionary] = {}     # thread id -> {node id -> node}
var _names: Dictionary[String, String] = {}
var _photo_replies: Dictionary[String, Dictionary] = {}     # thread id ("" = all threads) -> pools


## A typed text made fit to send: line breaks and tabs become spaces, other control characters go,
## trimmed, at most `TEXT_MAX` characters. "" when nothing is left.
static func clean_text(text: String) -> String:
	var out: String = ""
	for index: int in range(text.length()):
		var code: int = text.unicode_at(index)
		if code == 9 or code == 10 or code == 13 or code == 0x2028 or code == 0x2029:
			out += " "
		elif code >= 32 and not (code >= 127 and code < 160):
			out += text[index]
	return out.strip_edges().left(TEXT_MAX).strip_edges()


## The JSON content as a dictionary, or {} when the file is missing or broken.
static func read_file(path: String = DEFAULT_FILE) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## Takes the content and the names of the roles (e.g. {"a": "Kuba", "me": "Bára"}). Returns the
## problems found in the content (empty when it is fine); broken threads are left out.
func setup(data: Dictionary, names: Dictionary[String, String]) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	_threads.clear()
	_nodes.clear()
	_names = {}
	_photo_replies = {}
	if data.get("photo_replies", null) is Dictionary:
		_photo_replies[""] = data["photo_replies"]
	var contacts: Variant = data.get("contacts", {})
	if contacts is Dictionary:
		for role: Variant in contacts:
			_names[String(role)] = String(contacts[role])
	for role: String in names:
		_names[role] = names[role]
	var list: Variant = data.get("threads", [])
	if not list is Array:
		problems.append("threads is not a list")
		return problems
	for entry: Variant in list:
		if not entry is Dictionary:
			problems.append("a thread is not an object")
			continue
		var raw: Dictionary = entry
		var thread_id: String = String(raw.get("id", ""))
		var nodes: Variant = raw.get("nodes", {})
		var start: String = String(raw.get("start", ""))
		if thread_id.is_empty() or not nodes is Dictionary or not (nodes as Dictionary).has(start):
			problems.append("thread '%s' has no id, no nodes or no start node" % thread_id)
			continue
		var node_problems: PackedStringArray = _check_nodes(thread_id, nodes)
		if not node_problems.is_empty():
			problems.append_array(node_problems)
			continue
		var roles: Array[String] = []
		for role: Variant in raw.get("members", []):
			roles.append(String(role))
		var thread: Dictionary = {"id": thread_id, "title": fill(String(raw.get("title", thread_id))), "members": roles,
				"messages": [], "unread": 0, "node": start, "queue": [], "typing": "", "wait": 0.0, "photos": 0}
		if raw.get("photo_replies", null) is Dictionary:
			_photo_replies[thread_id] = raw["photo_replies"]
		for message: Variant in raw.get("history", []):
			if message is Dictionary:
				(thread["messages"] as Array).append(_message(String(message.get("from", "")), String(message.get("text", ""))))
		thread["unread"] = mini(int(raw.get("unread", 0)), (thread["messages"] as Array).size())
		_threads.append(thread)
		_nodes[thread_id] = nodes
		_queue_incoming(thread)
	return problems


## Adds a thread between real players, above the other threads. `roles`: the roles of the others.
## False when the id is empty or taken.
func add_player_thread(thread_id: String, shown_title: String, roles: Array[String]) -> bool:
	if thread_id.is_empty() or not _thread(thread_id).is_empty():
		return false
	var thread: Dictionary = {"id": thread_id, "title": shown_title, "members": roles.duplicate(), "messages": [],
			"unread": 0, "node": "", "queue": [], "typing": "", "wait": 0.0, "photos": 0, "player": true}
	var at: int = 0
	while at < _threads.size() and _threads[at].has("player"):
		at += 1
	_threads.insert(at, thread)
	_nodes[thread_id] = {}
	return true


## The shown name of a role that the content does not name (a real player).
func set_role_name(role: String, shown: String) -> void:
	_names[role] = shown


## True for a player thread: the player writes into it on the keyboard.
func can_type(thread_id: String) -> bool:
	return _thread(thread_id).has("player")


## The player's own typed message into a player thread. False when it is not one or the text is empty.
func send_text(thread_id: String, text: String) -> bool:
	var found: Dictionary = _thread(thread_id)
	var words: String = clean_text(text)
	if not found.has("player") or words.is_empty():
		return false
	_add(found, _typed("me", words))
	text_sent.emit(thread_id, words)
	return true


## Another player's message: it is there at once. False for an unknown thread or sender, or no text.
func receive(thread_id: String, from_role: String, text: String) -> bool:
	var found: Dictionary = _thread(thread_id)
	var words: String = clean_text(text)
	if not found.has("player") or words.is_empty() or not (found["members"] as Array).has(from_role):
		return false
	_add(found, _typed(from_role, words))
	return true


## Fills {a}, {b}, {c}, {me} and the contacts' roles with names.
func fill(text: String) -> String:
	var out: String = text
	for role: String in _names:
		out = out.replace("{%s}" % role, _names[role])
	return out


## The shown name of a role.
func name_of(role: String) -> String:
	return _names.get(role, role)


func thread_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	for thread: Dictionary in _threads:
		ids.append(String(thread["id"]))
	return ids


func title(thread_id: String) -> String:
	return String(_thread(thread_id).get("title", ""))


func members(thread_id: String) -> Array[String]:
	var found: Dictionary = _thread(thread_id)
	return found["members"] if found.has("members") else []


## The messages of a thread so far, oldest first (each as in `message_added`).
func messages(thread_id: String) -> Array:
	return _thread(thread_id).get("messages", [])


func unread(thread_id: String) -> int:
	return int(_thread(thread_id).get("unread", 0))


func unread_total() -> int:
	var total: int = 0
	for thread: Dictionary in _threads:
		total += int(thread["unread"])
	return total


func mark_read(thread_id: String) -> void:
	var found: Dictionary = _thread(thread_id)
	if not found.is_empty():
		found["unread"] = 0


## Who is typing in the thread right now ("" = nobody).
func typing(thread_id: String) -> String:
	return String(_thread(thread_id).get("typing", ""))


## The replies the player can pick now (filled texts). Empty while friends still write or at the end.
func choices(thread_id: String) -> PackedStringArray:
	var found: Dictionary = _thread(thread_id)
	var out: PackedStringArray = PackedStringArray()
	if found.is_empty() or not (found["queue"] as Array).is_empty():
		return out
	var node: Dictionary = _nodes[thread_id].get(String(found["node"]), {})
	for choice: Variant in node.get("choices", []):
		out.append(fill(String((choice as Dictionary).get("text", ""))))
	return out


## The player picks a reply: it is sent, and the next node's messages start to come.
func choose(thread_id: String, index: int) -> bool:
	var found: Dictionary = _thread(thread_id)
	if found.is_empty() or not (found["queue"] as Array).is_empty():
		return false
	var node: Dictionary = _nodes[thread_id].get(String(found["node"]), {})
	var options: Array = node.get("choices", [])
	if index < 0 or index >= options.size():
		return false
	var choice: Dictionary = options[index]
	# The thread moves on before the reply is announced: whoever redraws on `message_added` must already
	# see the next node (no choices while answers are on their way), not the choices just used.
	found["node"] = String(choice.get("next", ""))
	_queue_incoming(found)
	_add(found, _message("me", String(choice.get("text", ""))))
	return true


## A message from `role` that the game sends into a thread while it runs (G3: "on the way"). It comes
## after the usual typing pause, behind any message already on its way. When `next_node` is provided
## (either a valid node id or `"__clear__"` to drop stale unanswered choices), the thread moves to that node
## immediately so old earlier replies cannot linger under a new event message.
func post(thread_id: String, role: String, text: String, next_node: String = "") -> bool:
	var found: Dictionary = _thread(thread_id)
	if found.is_empty() or text.strip_edges().is_empty() or not (found["members"] as Array).has(role):
		return false
	if next_node == "__clear__":
		found["node"] = ""
	elif not next_node.is_empty() and _nodes[thread_id].has(next_node):
		found["node"] = next_node
	_enqueue(found, role, text)
	return true


## Moves a thread directly to `node_id` (or `""` to clear any remaining reply choices).
func set_node(thread_id: String, node_id: String) -> void:
	var found: Dictionary = _thread(thread_id)
	if found.is_empty():
		return
	if node_id.is_empty() or _nodes[thread_id].has(node_id):
		found["node"] = node_id


## The player sends a photo (a file) into a thread: it shows as their message, and the thread answers
## (see the top of this file). `subjects`: what the camera saw in it. False for an unknown thread or
## no file.
func send_photo(thread_id: String, path: String, subjects: PackedStringArray = PackedStringArray()) -> bool:
	var found: Dictionary = _thread(thread_id)
	if found.is_empty() or found.has("player") or path.is_empty():
		return false
	found["photos"] = int(found["photos"]) + 1
	var node: Dictionary = _nodes[thread_id].get(String(found["node"]), {})
	var next: String = ""
	for handler: Variant in node.get("photo", []):
		if not handler is Dictionary:
			continue
		var subject: String = String((handler as Dictionary).get("if", ""))
		if subject.is_empty() or subjects.has(subject):
			next = String((handler as Dictionary).get("next", ""))
			break
	# As with a reply: the answer is on its way before the photo is announced.
	if not next.is_empty():
		found["node"] = next
		_queue_incoming(found)
	else:
		_queue_photo_reply(found, subjects)
	var message: Dictionary = _message("me", "")
	message["photo"] = path
	_add(found, message)
	return true


## Advances the typing pauses; due messages arrive.
func tick(delta: float) -> void:
	for thread: Dictionary in _threads:
		var queue: Array = thread["queue"]
		if queue.is_empty():
			continue
		thread["wait"] = float(thread["wait"]) - delta
		var next: Dictionary = queue[0]
		var who: String = String(next["from"])
		if String(thread["typing"]).is_empty() and float(thread["wait"]) <= float(next["type_time"]):
			thread["typing"] = who
			typing_changed.emit(String(thread["id"]), who)
		if float(thread["wait"]) > 0.0:
			continue
		queue.remove_at(0)
		thread["typing"] = ""
		typing_changed.emit(String(thread["id"]), "")
		_add(thread, _message(who, String(next["text"])))
		if not queue.is_empty():
			thread["wait"] = READ_PAUSE * 0.5 + float((queue[0] as Dictionary)["type_time"])


func _queue_incoming(thread: Dictionary) -> void:
	var node: Dictionary = _nodes[String(thread["id"])].get(String(thread["node"]), {})
	for message: Variant in node.get("incoming", []):
		_enqueue(thread, String((message as Dictionary).get("from", "")), String((message as Dictionary).get("text", "")))


## A message on its way into a thread, behind those already on their way; the first one waits for the
## friend to read and type.
func _enqueue(thread: Dictionary, role: String, text: String) -> void:
	var queue: Array = thread["queue"]
	queue.append({"from": role, "text": text, "type_time": maxf(TYPE_LEAST, TYPE_PER_CHAR * text.length())})
	if queue.size() == 1:
		thread["wait"] = READ_PAUSE + float((queue[0] as Dictionary)["type_time"])


## A member answers a photo that no node handles: one who is in it ("self"), else a line about a
## subject in it, else any line. Lines and members take turns by the thread's photo count.
func _queue_photo_reply(thread: Dictionary, subjects: PackedStringArray) -> void:
	var roles: Array = thread["members"]
	var pools: Dictionary = _photo_replies.get(String(thread["id"]), _photo_replies.get("", {}))
	if roles.is_empty() or pools.is_empty():
		return
	var turn: int = int(thread["photos"]) - 1
	var who: String = String(roles[turn % roles.size()])
	var pool: Array = []
	for role: Variant in roles:
		if subjects.has(String(role)) and pools.get("self", null) is Array:
			who = String(role)
			pool = pools["self"]
			break
	if pool.is_empty():
		for subject: String in subjects:
			if subject != "self" and subject != "any" and pools.get(subject, null) is Array:
				pool = pools[subject]
				break
	if pool.is_empty() and pools.get("any", null) is Array:
		pool = pools["any"]
	if not pool.is_empty():
		_enqueue(thread, who, String(pool[turn % pool.size()]))


func _add(thread: Dictionary, message: Dictionary) -> void:
	(thread["messages"] as Array).append(message)
	if not bool(message["mine"]) and viewing != String(thread["id"]):
		thread["unread"] = int(thread["unread"]) + 1
	message_added.emit(String(thread["id"]), message)


func _message(role: String, text: String) -> Dictionary:
	return {"from": role, "name": name_of(role), "text": fill(text), "mine": role == "me", "photo": ""}


## A message as a person typed it: nothing in it is filled in.
func _typed(role: String, words: String) -> Dictionary:
	return {"from": role, "name": name_of(role), "text": words, "mine": role == "me", "photo": ""}


func _thread(thread_id: String) -> Dictionary:
	for thread: Dictionary in _threads:
		if String(thread["id"]) == thread_id:
			return thread
	return {}


## Every "next" names a node of the thread, and every message and choice has text.
func _check_nodes(thread_id: String, nodes: Dictionary) -> PackedStringArray:
	var problems: PackedStringArray = PackedStringArray()
	for node_id: Variant in nodes:
		var node: Variant = nodes[node_id]
		if not node is Dictionary:
			problems.append("%s/%s is not an object" % [thread_id, node_id])
			continue
		for message: Variant in (node as Dictionary).get("incoming", []):
			if not message is Dictionary or String((message as Dictionary).get("text", "")).is_empty():
				problems.append("%s/%s has a message without text" % [thread_id, node_id])
		for choice: Variant in (node as Dictionary).get("choices", []):
			if not choice is Dictionary or String((choice as Dictionary).get("text", "")).is_empty():
				problems.append("%s/%s has a choice without text" % [thread_id, node_id])
			elif not nodes.has(String((choice as Dictionary).get("next", ""))):
				problems.append("%s/%s leads to a missing node '%s'" % [thread_id, node_id, (choice as Dictionary).get("next", "")])
		for handler: Variant in (node as Dictionary).get("photo", []):
			if not handler is Dictionary or not nodes.has(String((handler as Dictionary).get("next", ""))):
				problems.append("%s/%s has a photo answer that leads nowhere" % [thread_id, node_id])
	return problems
