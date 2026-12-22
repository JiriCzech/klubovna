class_name NetStory
extends RefCounted
## What each player of a network game finds in the phone: one contact of their own (slot 1: Máma,
## exactly as in `messages.json`; slots 2-4: `messages_net.json`) and that contact's message at the turn
## of the evening. The player threads are added on top (`MessageThreads.add_player_thread`).

const DEFAULT_FILE: String = "res://data/phone/messages_net.json"
const SLOTS: int = 4
const NIGHT_NODE: String = "night_alert"


## The content for player `slot` (1..4) as `MessageThreads.setup` takes it, or {} for no such slot.
static func content(slot: int) -> Dictionary:
	var entry: Dictionary = _slot(slot)
	if entry.is_empty():
		return {}
	var source: Dictionary = entry
	var thread: Dictionary = {}
	var from_solo: String = String(entry.get("solo_thread", ""))
	if not from_solo.is_empty():
		# The solo game's own thread, so a change there is in the network game too.
		source = MessageThreads.read_file()
		for candidate: Variant in source.get("threads", []):
			if String((candidate as Dictionary).get("id", "")) == from_solo:
				thread = candidate
	else:
		thread = entry.get("thread", {})
	if thread.is_empty():
		return {}
	var role: String = String((thread.get("members", [""]) as Array)[0])
	var out: Dictionary = {"contacts": {role: String((source.get("contacts", {}) as Dictionary).get(role,
			entry.get("name", role)))}, "threads": [thread]}
	if source.get("photo_replies", null) is Dictionary:
		out["photo_replies"] = source["photo_replies"]
	return out


## The turn's message of player `slot`: {"thread", "role", "text", "next"} for `MessageThreads.post`,
## or {} for no such slot.
static func night_message(slot: int) -> Dictionary:
	var found: Dictionary = content(slot)
	if found.is_empty():
		return {}
	var thread: Dictionary = (found["threads"] as Array)[0]
	var text: String = String(_slot(slot).get("night", NightTurn.MESSAGE_TEXT))
	return {"thread": String(thread["id"]), "role": String((thread["members"] as Array)[0]), "text": text, "next": NIGHT_NODE}


static func _slot(slot: int) -> Dictionary:
	var data: Dictionary = MessageThreads.read_file(DEFAULT_FILE)
	var slots: Variant = data.get("slots", [])
	if not slots is Array or slot < 1 or slot > (slots as Array).size():
		return {}
	return (slots as Array)[slot - 1]
