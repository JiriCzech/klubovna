class_name MessageThreads
extends RefCounted
## The phone's message threads: what has been said, the replies the player can pick, and the answers
## that arrive after a short "typing" pause. No drawing: the messages app shows it, the tests drive it.
##
## Content is plain data (`data/phone/messages.json`):
##   {"contacts": {role: name}, "threads": [{"id", "title", "members": [roles], "history": [message],
##    "unread": n, "start": node id, "nodes": {node id: {"incoming": [message], "choices": [{"text", "next"}]}}}]}
## A message is {"from": role, "text": "..."}. The roles a, b, c are the friends at the table and me is
## the player; their names come from the game. {a}, {b}, {c} and {me} in any text are filled in.
## A node without choices ends the thread.

## A message was added to a thread: {"from": role, "name": shown name, "text": filled text, "mine": bool}.
signal message_added(thread_id: String, message: Dictionary)
## Somebody started or stopped typing in a thread ("" = nobody).
signal typing_changed(thread_id: String, who: String)

const DEFAULT_FILE: String = "res://data/phone/messages.json"
const READ_PAUSE: float = 0.9               # seconds before the friend starts typing
const TYPE_PER_CHAR: float = 0.035
const TYPE_LEAST: float = 0.7

## The thread being looked at: its new messages do not count as unread.
var viewing: String = ""

var _threads: Array[Dictionary] = []        # {id, title, members, messages, unread, node, queue, typing, wait}
var _nodes: Dictionary[String, Dictionary] = {}     # thread id -> {node id -> node}
var _names: Dictionary[String, String] = {}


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
				"messages": [], "unread": 0, "node": start, "queue": [], "typing": "", "wait": 0.0}
		for message: Variant in raw.get("history", []):
			if message is Dictionary:
				(thread["messages"] as Array).append(_message(String(message.get("from", "")), String(message.get("text", ""))))
		thread["unread"] = mini(int(raw.get("unread", 0)), (thread["messages"] as Array).size())
		_threads.append(thread)
		_nodes[thread_id] = nodes
		_queue_incoming(thread)
	return problems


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
## after the usual typing pause, behind any message already on its way. False for an unknown thread,
## a role that is not a member, or no text.
func post(thread_id: String, role: String, text: String) -> bool:
	var found: Dictionary = _thread(thread_id)
	if found.is_empty() or text.strip_edges().is_empty() or not (found["members"] as Array).has(role):
		return false
	var queue: Array = found["queue"]
	queue.append({"from": role, "text": text, "type_time": maxf(TYPE_LEAST, TYPE_PER_CHAR * text.length())})
	if queue.size() == 1:
		found["wait"] = READ_PAUSE + float((queue[0] as Dictionary)["type_time"])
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
	var queue: Array = thread["queue"]
	for message: Variant in node.get("incoming", []):
		var text: String = String((message as Dictionary).get("text", ""))
		queue.append({"from": String((message as Dictionary).get("from", "")), "text": text,
				"type_time": maxf(TYPE_LEAST, TYPE_PER_CHAR * text.length())})
	if not queue.is_empty():
		thread["wait"] = READ_PAUSE + float((queue[0] as Dictionary)["type_time"])


func _add(thread: Dictionary, message: Dictionary) -> void:
	(thread["messages"] as Array).append(message)
	if not bool(message["mine"]) and viewing != String(thread["id"]):
		thread["unread"] = int(thread["unread"]) + 1
	message_added.emit(String(thread["id"]), message)


func _message(role: String, text: String) -> Dictionary:
	return {"from": role, "name": name_of(role), "text": fill(text), "mine": role == "me"}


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
	return problems
