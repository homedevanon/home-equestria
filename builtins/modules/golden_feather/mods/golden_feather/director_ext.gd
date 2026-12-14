extends "res://world/ai/conversation_director.gd"
## Golden Feather over the conversation director. Three small hooks, nothing else changes:
## - take_story_notes() sees every raw reply (solo and group) before the game decodes it: the mod takes its own
##   [gf:...] tags out there, so the game never drops or speaks them.
## - _record_heard() runs for every line actually spoken, with the ponies who heard it: tags take effect then.
## - _group_prompt(): the game gives a pony the mods' notes (the "pony_prompt_notes" group) only when she talks alone with
##   Anon; with two or more ponies in the exchange it builds one group prompt without them. Each member's note is added
##   there, for her lines only, before the game's reply format.
## (Her persona needs no hook: each of her bodies carries its own profile, which the game registers as it spawns.)


func take_story_notes(text: String, group_reply: bool) -> String:
	var mod := _gf_mod()
	if mod != null: text = str(mod.call("take_tags", text, _current, group_reply))
	return super.take_story_notes(text, group_reply)


func _record_heard(speaker_id: String, listener_id: String, text: String, audience: Array[String]) -> void:
	super._record_heard(speaker_id, listener_id, text, audience)
	var mod := _gf_mod()
	if mod != null: mod.call("heard", speaker_id, listener_id, text, audience)


func _group_prompt() -> String:
	var prompt := super._group_prompt()
	var mod := _gf_mod()
	var members: Variant = group.get("members") if group != null else null
	if mod == null or not members is Array: return prompt
	var notes := str(mod.call("group_notes", members))
	if notes.is_empty(): return prompt
	var at := prompt.find(GF_PROTOCOL)
	return prompt.insert(at, notes + "\n\n") if at >= 0 else prompt + "\n\n" + notes


const GF_PROTOCOL := "Group exchange protocol"


func _gf_mod() -> Node:
	return get_tree().get_first_node_in_group("golden_feather_mod") if is_inside_tree() else null
