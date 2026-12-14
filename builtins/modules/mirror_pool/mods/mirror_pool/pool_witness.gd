extends RefCounted
## Who saw what the pool did, and what they make of it. A pony going in and coming out as two, a copy sent
## back by the spell, and many at once by a princess's are each put into the world's memory
## (world_context.gd record) for whoever could see it happen: every pony within sight of it
## (pony_awareness.gd VIEW_RANGE) with nothing solid between, and the player if he was that near. It goes
## into each one's context for her next replies, and into the journal. Then one of them who is near enough
## the player to be heard says what she makes of it (a generated line, as the pony who came out gets:
## pool_flow.gd _react), at most every REMARK_GAP, and only if she gets to say it soon.

const AWARENESS := preload("res://world/ai/pony_awareness.gd")
const GROUP := preload("res://world/ai/pony_group_conversation.gd")
const KIND := "mirror_pool"
## How far a pony sees (pony_awareness.gd VIEW_RANGE).
const VIEW := 24.0
## A remark not begun within this long is dropped; another bystander remarks at most this often.
const SAY_WITHIN := 45.0
const REMARK_GAP := 20.0
## A list of copies names at most this many, then how many more.
const MOST_NAMES := 8
const REACT := " React to it, in character, in one or two sentences."

var mod: Node   # main.gd
## REMARK_GAP, and the last remark queued ({speaker, intent, msec}): vars, so a test can read and
## change them.
var remark_gap := REMARK_GAP
var last_remark := {}
var _quiet_until := 0
var _copy_id := RegEx.create_from_string("^(.+)_copy_([0-9]+)$")


## A pony went into the pool (walked or led in, or thrown: `thrown`) and she and `copy` came out.
func saw_copy_made(actor: Node3D, copy: Node3D, thrown: bool, at: Vector3) -> void:
	if not is_instance_valid(actor) or not is_instance_valid(copy): return
	var id := str(actor.identity.id)
	var copy_id := str(copy.identity.id)
	var her := name_of(id)
	var what := ("Anon threw %s into his mirror pool, and two of her came flying out: %s and a new copy of her, %s." if thrown
		else "%s went into Anon's mirror pool, and two of her came out: %s and a new copy of her, %s.") % [her, her, name_of(copy_id)]
	var seen := seen_by(at, [id, copy_id])
	var known := seen.duplicate()
	known.append_array([id, copy_id])
	_record(what, known, [id, copy_id], at)
	var saw := ("You just saw Anon throw %s into his mirror pool, and two of her came flying out: her, and a copy of her who is every bit as much her." if thrown
		else "You just saw %s go into Anon's mirror pool, and two of her came out: her, and a copy of her who is every bit as much her.") % her
	var kin: int = (mod.clones.rows() as Dictionary).values().filter(func(row: Dictionary) -> bool: return str(row.get("of", "")) == original_of(id)).size() + 1
	if kin > 2: saw += " There are %d of her now, counting every copy." % kin
	_remark(seen, at, func(_speaker: String) -> String: return saw + REACT)


## `caster` sent the copy `id` back with the spell: her glow flew from `at` to the pool.
func saw_spell(id: String, caster: Node3D, copy: Node3D) -> void:
	if not is_instance_valid(copy): return
	var caster_id := str(caster.identity.id) if is_instance_valid(caster) and caster.get("identity") != null else ""
	var at := _chest(copy)
	var seen := seen_by(at, [id, caster_id], copy)
	# A copy may cast it on herself (a copy of a caster's: pool_flow.gd can_cast); she is gone, so she
	# neither keeps it nor says anything about it, and the others say what they make of it.
	var herself := caster_id == id
	var known := seen.duplicate()
	var subjects := [id]
	if caster_id != "" and not herself:
		known.append(caster_id)
		subjects.push_front(caster_id)
	var who := name_of(caster_id) if caster_id != "" else "Somepony"
	var copy_name := name_of(id)
	_record(("%s cast the spell that sends a copy back on herself: she glowed pink and flew off as a streak of light, back into Anon's mirror pool." % who) if herself
		else ("%s cast the spell that sends a copy back on %s: she glowed pink and flew off as a streak of light, back into Anon's mirror pool." % [who, copy_name]),
		known, subjects, at)
	var from_her := "Your spell just worked: %s glowed pink and flew back into Anon's mirror pool as a streak of light." % copy_name
	var from_them := ("You just saw %s cast a spell on herself: she glowed pink and flew back into Anon's mirror pool as a streak of light." % who) if herself \
		else ("You just saw %s cast a spell on %s: she glowed pink and flew back into Anon's mirror pool as a streak of light." % [who, copy_name])
	var of := original_of(id)
	if caster_id != "" and not herself: seen.append(caster_id)
	_remark(seen, at, func(speaker: String) -> String:
		return (from_her if speaker == caster_id else from_them) + (" She was a copy of you." if original_of(speaker) == of else "") + REACT, "" if herself else caster_id)


## Many copies sent back at once by `caster`'s spell (a princess's: pool_clones.gd send_back_many) from
## `from`: `shown` fly back as streaks, the rest (`gone`) simply vanish. Taken before any of them goes. Those
## who saw her cast it know all of it; a pony who only saw copies go knows those.
func saw_all_back(shown: Array, gone: Array, from: Vector3, caster: Node3D = null) -> void:
	var copies: Array = shown + gone
	if copies.is_empty(): return
	var caster_id := str(caster.identity.id) if is_instance_valid(caster) and caster.get("identity") != null else ""
	var at := from + Vector3.UP * 0.6
	var near := seen_by(at, copies + [caster_id], caster)
	if caster_id != "": near.append(caster_id)
	var names: Array = copies.map(func(id: String) -> String: return name_of(id))
	var who := name_of(caster_id) if caster_id != "" else "The spell"
	_record("%s cast the spell that sends copies back, and %s went back into Anon's mirror pool: %s. Each one near glowed pink and flew back to it as a streak of light; the rest simply vanished." % [
		who, "one copy" if copies.size() == 1 else "%d copies" % copies.size(), _listed(names)], near, ([caster_id] if caster_id != "" else []) + copies.slice(0, 127), at)
	# Elsewhere, who saw which copies go, and how: one record for each like set of witnesses.
	var saw := {}   # witness -> [[copy id, flew], ...]
	for id: String in copies:
		var copy: Node3D = mod.clones.body_of(id)
		if not is_instance_valid(copy) or not copy.is_inside_tree(): continue
		for witness: String in seen_by(_chest(copy), copies, copy):
			if witness in near: continue
			if not saw.has(witness): saw[witness] = []
			(saw[witness] as Array).append([id, id in shown])
	var groups := {}   # text -> [witness, ...]
	var about := {}    # text -> [copy id, ...]
	for witness: String in saw:
		var flew: Array = (saw[witness] as Array).filter(func(row: Array) -> bool: return row[1]).map(func(row: Array) -> String: return row[0])
		var vanished: Array = (saw[witness] as Array).filter(func(row: Array) -> bool: return not row[1]).map(func(row: Array) -> String: return row[0])
		var parts: PackedStringArray = []
		if not flew.is_empty(): parts.append("%s glowed pink and flew off as %s, back to Anon's mirror pool." % [_listed(flew.map(func(id: String) -> String: return name_of(id))), "a streak of light" if flew.size() == 1 else "streaks of light"])
		if not vanished.is_empty(): parts.append("%s suddenly vanished, called back into Anon's mirror pool." % _listed(vanished.map(func(id: String) -> String: return name_of(id))))
		var text := " ".join(parts)
		if not groups.has(text):
			groups[text] = []
			about[text] = flew + vanished
		(groups[text] as Array).append(witness)
	for text: String in groups:
		_record(text, groups[text], (about[text] as Array).slice(0, 128), at)
	var originals := copies.map(func(id: String) -> String: return original_of(id))
	var from_her := "Your spell just worked: %s went back into Anon's mirror pool as streaks of pink light." % _listed(names)
	var from_them := "You just saw %s cast a spell, and %s went back into Anon's mirror pool as streaks of pink light." % [who, _listed(names)]
	_remark(near, at, func(speaker: String) -> String:
		return (from_her if speaker == caster_id else from_them) + (" One of them was a copy of you." if original_of(speaker) in originals else "") + REACT, caster_id)


## Ponies (ids) who can see `at`: within VIEW of it, nothing solid between (pony_awareness.gd clear_path;
## a ray that meets `target` itself counts), leaving out `leave_out` and anypony the pool has hidden; and
## "player" if he is within VIEW of it.
func seen_by(at: Vector3, leave_out: Array = [], target: Node = null) -> Array[String]:
	var who: Array[String] = []
	var director := _director()
	if director == null: return who
	var awareness: Object = director.get("awareness")
	var characters: Dictionary = director.get("characters")
	for id: String in characters:
		if id in leave_out: continue
		var body := _body(characters, id)
		if body == null or not body.is_inside_tree() or not body.is_visible_in_tree(): continue
		if AWARENESS.point(body).distance_to(at) > VIEW: continue
		if awareness != null and not bool(awareness.call("clear_path", body, at, target)): continue
		who.append(id)
	var head := director.get("player_head") as Node3D
	if is_instance_valid(head) and head.global_position.distance_to(at) <= VIEW: who.append("player")
	return who


## A pony by name: a copy as "<her original's name>'s copy <number>", the player as Anon.
func name_of(id: String) -> String:
	if id == "player": return "Anon"
	var found := _copy_id.search(id)
	if found != null: return "%s's copy %s" % [_named(found.get_string(1)), found.get_string(2)]
	return _named(id)


## The pony a copy was made from, by her id (it holds even once she is gone).
func original_of(id: String) -> String:
	var found := _copy_id.search(id)
	return found.get_string(1) if found != null else id


func _named(id: String) -> String:
	var director := _director()
	var characters: Dictionary = director.get("characters") if director != null else {}
	if characters.has(id):
		var profile: Variant = (characters[id] as Dictionary).get("profile")
		if profile is Dictionary and str((profile as Dictionary).get("name", "")) != "": return str((profile as Dictionary)["name"])
	return id.replace("_", " ").capitalize()


func _record(text: String, witnesses: Array, subjects: Array, at: Vector3) -> void:
	var context: Node = mod.game.get("world_context") if is_instance_valid(mod.game) else null
	if context == null or witnesses.is_empty(): return
	var place := str(AWARENESS.place_at(at).get("id", ""))
	var saved := str(context.call("record", KIND, text, witnesses, subjects, "", place))
	print("[pool] seen by %d: %s" % [witnesses.size(), "recorded" if saved != "" else "not recorded"])


## One of `witnesses` near enough the player to be heard says what she makes of it: `first` if she can,
## else the one nearest `at`. Not a pony the pool has hold of.
func _remark(witnesses: Array, at: Vector3, intent_for: Callable, first := "") -> void:
	if Time.get_ticks_msec() < _quiet_until: return
	var director := _director()
	if director == null or not director.has_method("queue_generated_intent"): return
	var head := director.get("player_head") as Node3D
	var awareness: Object = director.get("awareness")
	var characters: Dictionary = director.get("characters")
	if not is_instance_valid(head) or awareness == null: return
	var speaker := ""
	var nearest := INF
	for id: String in witnesses:
		if id == "player" or not characters.has(id): continue
		var body := _body(characters, id)
		if body == null or not body.is_visible_in_tree() or mod.pool_flow.has_her(body): continue
		if not bool(awareness.call("can_hear", body, head, GROUP.RANGE)): continue
		if id == first:
			speaker = id
			break
		var distance := AWARENESS.point(body).distance_to(at)
		if distance < nearest:
			nearest = distance
			speaker = id
	if speaker == "": return
	var them := _body(characters, speaker)
	var until := Time.get_ticks_msec() + int(SAY_WITHIN * 1000.0)
	var key := "mirror_pool_seen_%s_%d" % [speaker, Time.get_ticks_msec()]
	# Held weakly: the director asks this while the line waits, and a pony sent back by then is freed (a
	# lambda holding a freed object is an engine error each time it is called).
	var them_ref: WeakRef = weakref(them)
	var valid := func() -> bool:
		var body := them_ref.get_ref() as Node
		return body != null and body.is_inside_tree() and Time.get_ticks_msec() < until
	var intent := str(intent_for.call(speaker))
	if bool(director.call("queue_generated_intent", speaker, intent, key, valid, Callable(), true, false)):
		_quiet_until = Time.get_ticks_msec() + int(remark_gap * 1000.0)
		last_remark = {"speaker": speaker, "intent": intent, "msec": Time.get_ticks_msec()}
		print("[pool] %s has something to say about it" % speaker)


func _director() -> Node:
	return mod.game.get("director") as Node if is_instance_valid(mod.game) else null


## The director's body for this id, or null (also if it was freed: `as` on a freed object is an error).
static func _body(characters: Dictionary, id: String) -> Node3D:
	var node: Variant = (characters[id] as Dictionary).get("node")
	return node as Node3D if is_instance_valid(node) else null


static func _chest(body: Node3D) -> Vector3:
	var size := float(body.get("body_scale")) if body.get("body_scale") != null else 1.0
	return body.global_position + Vector3.UP * 0.6 * size


static func _listed(names: Array) -> String:
	var shown: Array = names.slice(0, MOST_NAMES)
	var more := names.size() - shown.size()
	if more > 0: return "%s and %d more" % [", ".join(PackedStringArray(shown)), more]
	if shown.size() <= 1: return "".join(PackedStringArray(shown))
	return "%s and %s" % [", ".join(PackedStringArray(shown.slice(0, shown.size() - 1))), shown[shown.size() - 1]]
