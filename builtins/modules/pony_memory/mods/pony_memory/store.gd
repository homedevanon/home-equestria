extends "res://world/ai/memory/story_store.gd"

var _pony_memory_index: RefCounted

func witnessed_speech_between(pony: String, first: int, before: int) -> Array:
	return _rows("SELECT lines.* FROM witnesses JOIN lines ON lines.id = witnesses.line WHERE witnesses.pony = ? AND witnesses.line >= ? AND witnesses.line < ? AND lines.kind = 'say' ORDER BY witnesses.line;", [pony, first, before])

func pony_memory_exchange_for(pony: String, cue: String, before: int, before_minute: int, display_name: String) -> Array:
	if _pony_memory_index == null:
		_pony_memory_index = preload("res://mods/pony_memory/exchange_recall.gd").new()
	return _pony_memory_index.select(self, pony, cue, before, before_minute, display_name)

func close() -> void:
	_pony_memory_index = null
	super()

func rollback(through: int) -> void:
	_pony_memory_index = null
	super(through)
