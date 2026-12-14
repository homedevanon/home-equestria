extends "res://world/ai/conversation_director.gd"

const MEETINGS := preload("res://mods/pony_memory/recall_meetings.gd")
const RECOLLECTION := preload("res://mods/pony_memory/recollection.gd")
var _meetings := MEETINGS.new()
var _seen_releases := {}
var _solo_player_turn := -1
var _selected_turn := -1
var _selected_packet := ""

func _on_world_reopened(world_id: String) -> void:
	_meetings = MEETINGS.new()
	_seen_releases.clear()
	_solo_player_turn = -1
	_selected_turn = -1
	_selected_packet = ""
	super(world_id)

func unregister_character(id: String) -> void:
	_meetings.away(id, _now())
	super(id)

## The stock director resolves the participants here, before writing the player's line.
func _group_candidates(first: String) -> Array[String]:
	var members := super(first)
	_solo_player_turn = _turn_id if members.size() < 2 else -1
	return members

func _remember_contact(id: String, memory: RefCounted) -> int:
	return _meetings.together(id, _now(), MEETINGS.minute_of(memory._now()))

func _set_attention(id: String, listener: Node3D) -> void:
	# The game sets a release timestamp immediately before freeing a chat partner.
	if _released.has(id) and _seen_releases.get(id) != _released[id]:
		_seen_releases[id] = _released[id]
		_meetings.goodbye(id)
	super(id, listener)

func _physics_step(delta: float) -> void:
	# Use the game's round-robin sample. Only one pony is observed per tick.
	var witness := ""
	if _awareness_wait <= delta and not characters.is_empty() and is_instance_valid(player_head):
		witness = characters.keys()[_awareness_cursor % characters.size()]
	super(delta)
	if witness.is_empty(): return
	var pony: Node3D = characters.get(witness, {}).get("node")
	var audible := false
	if is_instance_valid(pony) and pony.is_inside_tree() and is_instance_valid(player_head):
		if pony.global_position.distance_to(player_head.global_position) < 32.0:
			audible = awareness._observations.get(witness, {}).get("player_audible", false)
		else:
			audible = awareness.can_hear(pony, player_head, _earshot(witness))
	if not audible:
		_meetings.away(witness, _now())
	elif is_instance_valid(world_context) and world_context.story != null and world_context.story.is_open():
		_remember_contact(witness, world_context.story)

func _audience(source: Node3D) -> Array[String]:
	var audience := super(source)
	if source == player_head and is_instance_valid(world_context) and world_context.story != null and world_context.story.is_open():
		for witness in audience:
			_remember_contact(witness, world_context.story)
	return audience

func pony_memory_supports(client: Node) -> bool:
	if not is_instance_valid(client) or client.get("provider") != "openai": return false
	if client.has_method("is_local") and client.is_local(): return true
	return CONFIG.is_openrouter(str(client.get("base_url")))

func system_prompt(id: String) -> String:
	if id != _current or _turn_id != _solo_player_turn or state != "thinking" or _player_text.is_empty():
		return super(id)
	var memory := story()
	if memory == null or not "pony_memory_actor" in memory or not memory.store.has_method("pony_memory_exchange_for"):
		return super(id)
	if _selected_turn != _turn_id:
		if not pony_memory_supports(llm) or _prompts._encounter_claimed(id) or not _authored_active.is_empty():
			return super(id)
		if VISION.mode(config) != "off" and not VISION.held_photo(get_tree()).is_empty():
			return super(id)
		var cutoff: int = memory.store.last_line_id() + 1
		_selected_packet = RECOLLECTION.context_for(memory, id, _player_text, cutoff, _remember_contact(id, memory), _turn_id)
		_selected_turn = _turn_id
	memory.pony_memory_actor = id
	memory.pony_memory_packet = _selected_packet
	var prompt := super(id)
	memory.pony_memory_actor = ""
	memory.pony_memory_packet = ""
	return prompt
