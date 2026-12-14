extends "res://world/ai/memory/story_memory.gd"

## Set only while the director synchronously builds this pony's solo prompt.
var pony_memory_actor := ""
var pony_memory_packet := ""

func _init() -> void:
	store = preload("res://mods/pony_memory/store.gd").new()

func context_for(pony: String, present: Array, cue: String, skip_player_chat := true, budget := 4200) -> String:
	if pony != "" and pony == pony_memory_actor and skip_player_chat:
		# Solo recall replaces the stock journal. Keep the same witness-only
		# summary that the optional Story Summary extension adds for this pony.
		if has_method("_ss_block"):
			var facts := str(call("_ss_block", pony, present, cue, false, budget))
			if not facts.is_empty():
				return facts if pony_memory_packet.is_empty() else pony_memory_packet + "\n\n" + facts
		return pony_memory_packet
	return super(pony, present, cue, skip_player_chat, budget)
