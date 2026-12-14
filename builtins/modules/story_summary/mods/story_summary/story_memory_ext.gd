extends "res://world/ai/memory/story_memory.gd"
## Adds the Story Summary knowledge block to every pony's durable AI context.
##
## The game's own memory (summary, day, threads, heard lines) is returned whole
## and unchanged; the mod's block follows it, with its own size cap, so nothing
## the game already gives a pony is trimmed. Names are prefixed ss_ because other
## mods may extend this script too.


func context_for(pony: String, present: Array, cue: String, skip_player_chat: = true, budget: = 4200) -> String:
	var base := super.context_for(pony, present, cue, skip_player_chat, budget)
	var block := _ss_block(pony, present, cue, not skip_player_chat, budget)
	if block.is_empty():
		return base
	if base.is_empty():
		return block
	return base + "\n\n" + block


func _ss_block(pony: String, present: Array, cue: String, group: bool, budget: int) -> String:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null:
		return ""
	var mod := loop.get_first_node_in_group("story_summary_mod")
	if mod == null or not mod.has_method("knowledge_block"):
		return ""
	return str(mod.call("knowledge_block", pony, present, cue, group, budget))
