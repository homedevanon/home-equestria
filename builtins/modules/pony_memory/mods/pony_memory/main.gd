extends Node

func _ready() -> void:
	get_node("/root/Mods").on_node("res://world/ai/world_context.gd", _attach_journal)

func _attach_journal(context: Node) -> void:
	# The world adds this node before opening its journal. Supply the game-compatible
	# reader here even when a bundled script has already preloaded the stock class.
	if context.get("story") == null:
		context.story = preload("res://mods/pony_memory/story.gd").new()
