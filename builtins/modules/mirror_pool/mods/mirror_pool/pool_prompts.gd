extends "res://world/ai/director_prompts.gd"
## The director's prompts with the mirror pool's rules (pool_flow.gd). The game already answers the
## player with one request for everypony in a group exchange (director_group.gd: one reply script, one
## "speaker_id: words" line per speaker). When two or more of one pony (she and her copies) are in it,
## this tells the model each of them answers, every line a clearly different take, so one request voices
## the whole family instead of one each. A player-group reply holds at most four lines
## (pony_group_conversation.gd MAX_BEATS). A pony near the open pool is told what it is and how to go
## in, and while there are copies, one who knows the spell that sends a copy back is told how to cast
## it, each in her own part of the prompt (_durable_context). Swapped in for
## the director's own (main.gd), the way Voice Lookahead swaps its turns: plain inheritance, not a
## mod.json extends.

const FAMILY_RULE := "\n\nCOPIES: %s are all %s: she and her copies from the mirror pool, every one of them equally her. When Anon speaks, each of them answers in this reply with a line of her own (at most four lines in all), every line a clearly different variation (different words, a different idea, a different mood), as if they were all trying to answer first. This overrides \"no roll call\"."
const FLOW := preload("res://mods/mirror_pool/pool_flow.gd")
const AWARENESS := preload("res://world/ai/pony_awareness.gd")
## Twilight and Starlight cast at a copy this near (pony_awareness.gd VIEW_RANGE), with a clear line from
## her eyes; a princess at any copy anywhere, offered by name up to PRINCESS_MOST (nearest first; the rest
## through the many-at-once casts).
const CAST_REACH := 24.0
const PRINCESS_MOST := 24
## The pool is hers to go to within this of her, whichever way she faces (pony_awareness.gd VIEW_RANGE).
const POOL_REACH := 24.0
## The spot standing for the pool in a caster's prompt is this far over her head (spell_target).
const OVER_HEAD := 0.6
const ABOVE_HOOVES := 2.0

var mod: Node   # main.gd


## Her targets, and the mirror pool among them whenever she is near it (asked to hop in, she names
## [approach: mirror_pool], which the game drops unless it is among them). Her awareness lists only what
## is in front of her with a clear line from her eyes, and the pool lies flat on the ground, often behind
## her while she faces Anon. One who knows the spell has the pool among them wherever she is while there
## are copies (spell_target).
func _action_targets(id: String) -> Dictionary:
	var targets: Dictionary = super(id)
	var node: Variant = host.characters[id].node if host.characters.has(id) else null
	if not is_instance_valid(node): return targets
	if is_instance_valid(mod) and mod.pool_flow.can_cast(id) and int(mod.clones.count()) > 0 and not bool(mod.session.call("switched_off")):
		targets["mirror_pool"] = spell_target(node as Node3D)
		_add_casts(targets, node as Node3D)
		return targets
	if targets.has("mirror_pool"): return targets
	var landmark := pool_near(node as Node3D)
	if landmark != null: targets["mirror_pool"] = landmark
	return targets


## The open pool's landmark (mirror_pool.gd, there only while it lies open) within POOL_REACH of her,
## whichever way she faces, or null.
func pool_near(pony: Node3D) -> Node3D:
	for landmark: Node in host.get_tree().get_nodes_in_group("ai_observable"):
		if str(landmark.get_meta("ai_id", "")) == "mirror_pool" and (landmark as Node3D).global_position.distance_to(pony.global_position) <= POOL_REACH: return landmark as Node3D
	return null


## Where a caster sends a copy with [send_pony: COPY_ID, mirror_pool] wherever the pool is: a spot on
## her own body, just over her head. The coordinator sends a pony only to somewhere within hearing of
## the one who asks (pony_action_coordinator.gd dispatch_pony), and gives a pony already within 1.8 m
## of it no move at all; over her head it is always close to her and never that close to a pony
## standing by her. pool_flow.gd _spell casts the spell on the pony sent there.
func spell_target(caster: Node3D) -> Node3D:
	var spot := caster.get_node_or_null("PoolSpell") as Node3D
	if spot == null:
		spot = Node3D.new()
		spot.name = "PoolSpell"
		spot.set_meta(FLOW.SPELL, str(caster.identity.id))
		spot.set_meta("ai_id", "mirror_pool")
		spot.set_meta("ai_label", "Mirror Pool")
		caster.add_child(spot)
	var eye: Vector3 = caster.listen_point() if caster.has_method("listen_point") else caster.global_position + Vector3.UP
	spot.global_position = Vector3(caster.global_position.x, maxf(eye.y + OVER_HEAD, caster.global_position.y + ABOVE_HOOVES), caster.global_position.z)
	return spot


## Her stored context (world facts and memory), and in her own part, outside the world facts, except in
## ponies' own chats: near the open pool, what it is and how to go in (FLOW.NEAR_POOL_LINE); for one who
## knows the spell, while there are copies, how to cast it (FLOW.CAST_LINE). World facts get 1200
## characters for a pony alone with Anon and 700 or less each in a group (world_context.gd lore_for,
## highest priority first), where the pool's note and the spell's did not both fit: there she was never
## told how. Added here, they push none of the game's own notes out.
func _durable_context(id: String, audience: Array = [], scale := 1.0, group_facts: Variant = null) -> String:
	var durable: String = super(id, audience, scale, group_facts)
	if not is_instance_valid(mod) or bool(mod.session.call("switched_off")): return durable
	# Not in ponies' own chats (director_group.gd ambient): asked by the player is what these are for,
	# and those requests have a size cap (ambient_budget.gd).
	if host.group.active() and bool(host.group.get("ambient")): return durable
	var lines: PackedStringArray = []
	var node: Variant = host.characters[id].node if host.characters.has(id) else null
	if is_instance_valid(node) and pool_near(node as Node3D) != null: lines.append(FLOW.NEAR_POOL_LINE)
	if mod.pool_flow.can_cast(id) and int(mod.clones.count()) > 0:
		var line: String = FLOW.PRINCESS_CAST_LINE if mod.pool_flow.princess(id) else FLOW.CAST_LINE
		if bool(mod.clones.is_copy(id)): line += FLOW.SELF_CAST_LINE % id
		lines.append(line)
	if lines.is_empty(): return durable
	var own := "\n\n".join(lines)
	return own if durable == "" else durable + "\n\n" + own


## The casts open to her, one send_back_ target each (pool_flow.gd _cast_from_gaze). Twilight and
## Starlight: each copy within CAST_REACH with a clear line from her eyes, whichever way she faces and
## whoever carries either of them (her awareness lists only what is in front of her). A princess: any copy
## wherever she is (out of the world too), every copy of one pony (send_back_all_ and his id), and every
## copy there is (send_back_all).
func _add_casts(targets: Dictionary, caster: Node3D) -> void:
	var princess: bool = mod.pool_flow.princess(str(caster.identity.id))
	var awareness: Object = host.get("awareness")
	var from := AWARENESS.point(caster)
	var reach: Array = []   # [distance, copy id, her body or null]
	for copy_id: String in mod.clones.rows():
		var copy: Variant = mod.clones.live.get(copy_id)
		var out: bool = is_instance_valid(copy) and (copy as Node3D).is_inside_tree() and (copy as Node3D).visible
		var distance := AWARENESS.point(copy as Node3D).distance_to(from) if out else INF
		if not princess:
			if not out or distance > CAST_REACH: continue
			if awareness != null and not bool(awareness.call("clear_path", caster, AWARENESS.point(copy as Node3D), copy)): continue
		reach.append([distance, copy_id, copy if out else null])
	reach.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for row: Array in reach.slice(0, PRINCESS_MOST if princess else reach.size()):
		var copy_id := str(row[1])
		targets[FLOW.SEND_BACK_KEY + copy_id] = send_back_target(row[2] as Node3D, copy_id) if row[2] != null \
			else _spell_spot(caster, "PoolSendBack_" + copy_id, FLOW.SEND_BACK, copy_id)
	if not princess: return
	var originals := {}
	for copy_id: String in mod.clones.rows(): originals[str(mod.clones.original_of(copy_id))] = true
	for original: String in originals:
		targets[FLOW.SEND_BACK_ALL_KEY + "_" + original] = _spell_spot(caster, "PoolSendBackOf_" + original, FLOW.SEND_BACK_OF, original)
	targets[FLOW.SEND_BACK_ALL_KEY] = _spell_spot(caster, "PoolSendBackAll", FLOW.SEND_BACK_ALL, true)


## A spot over a princess's head standing for copies she cannot see from here (far off, or many at once):
## she looks up as she casts. Named for what it stands for, so each keeps its own.
func _spell_spot(caster: Node3D, spot_name: String, meta: StringName, value: Variant) -> Node3D:
	var spot := caster.get_node_or_null(spot_name) as Node3D
	if spot == null:
		spot = Node3D.new()
		spot.name = spot_name
		spot.set_meta(meta, value)
		caster.add_child(spot)
	spot.position = Vector3.UP * 2.4
	return spot


## The spot a caster casts at for this copy: on her, at her chest, so she looks at her as she casts.
func send_back_target(copy: Node3D, copy_id: String) -> Node3D:
	var spot := copy.get_node_or_null("PoolSendBack") as Node3D
	if spot == null:
		spot = Node3D.new()
		spot.name = "PoolSendBack"
		spot.set_meta(FLOW.SEND_BACK, copy_id)
		spot.set_meta("ai_id", FLOW.SEND_BACK_KEY + copy_id)
		spot.set_meta("ai_label", "send back " + copy_id)
		copy.add_child(spot)
	spot.position = Vector3.UP * 0.6 * (float(copy.get("body_scale")) if copy.get("body_scale") != null else 1.0)
	return spot


func _player_group_prompt(scale := 1.0) -> String:
	var prompt: String = super(scale)
	var families := {}
	for member: Variant in host.group.members:
		var id := str(member)
		var original := id.get_slice("_copy_", 0)
		if not families.has(original): families[original] = []
		(families[original] as Array).append(id)
	for original: String in families:
		var ids: Array = families[original]
		if ids.size() < 2: continue
		var name := original
		if host.characters.has(original): name = str(host.characters[original].profile.get("name", original))
		prompt += FAMILY_RULE % [", ".join(ids), name]
	return prompt
