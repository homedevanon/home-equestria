extends "res://world/ai/conversation_director.gd"
## Spike Rides Along over the conversation director:
## - _record_heard() runs for every line actually spoken (Anon's as "player"): the mod listens for the ride being asked
##   for, agreed to, or ended.
## - Group prompts never carry pony_prompt_notes (the game adds them only to a solo prompt), so each member's riding
##   note is inserted before the group protocol.


func _record_heard(speaker_id: String, listener_id: String, text: String, audience: Array[String]) -> void:
	super._record_heard(speaker_id, listener_id, text, audience)
	var mod := _sr_mod()
	if mod != null: mod.call("heard", speaker_id, listener_id, text, audience)


func _group_prompt() -> String:
	var prompt := super._group_prompt()
	var mod := _sr_mod()
	var members: Variant = group.get("members") if group != null else null
	if mod == null or not members is Array: return prompt
	var notes := PackedStringArray()
	for id: Variant in members:
		var note := str(mod.call("prompt_note", str(id)))
		if not note.is_empty(): notes.append("Participant %s only:\n%s" % [id, note])
	if notes.is_empty(): return prompt
	var text := "\n\n".join(notes)
	var at := prompt.find(_SR_PROTOCOL)
	return prompt.insert(at, text + "\n\n") if at >= 0 else prompt + "\n\n" + text


const _SR_PROTOCOL := "Group exchange protocol"


func _sr_mod() -> Node:
	return get_tree().get_first_node_in_group("spike_ride_mod") if is_inside_tree() else null
