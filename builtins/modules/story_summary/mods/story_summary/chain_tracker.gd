extends Node
## Live conversation tracking.
##
## Once a second it reads new journal lines and feeds "say" rows to the chain
## builder, then applies the close rules from the spec:
##   farewell   - the game's farewell flow ran for a member and she is released
##   faded      - Anon has not spoken in it for `chain_silence_s` seconds of play
##                (ponies chatting among themselves do not keep it alive)
##   walked_off - Anon started talking to a pony out of earshot of every member
##                while the chain was still active (members get a one-time note)
##   slept      - Anon went to sleep (Luna's dream chain is exempt)
##   dream_end  - the Luna dream ended
## Chains open when the world is saved stay open and are resumed on load.
## The clock only runs while the game runs, so pausing in menus does not fade
## a conversation.

const CHAINS := preload("res://mods/story_summary/chains.gd")
const KNOWLEDGE := preload("res://mods/story_summary/knowledge.gd")
const EVENTS := preload("res://mods/story_summary/events.gd")
const JOURNAL := preload("res://mods/story_summary/journal.gd")

const POLL_SECONDS := 1.0
const BATCH := 200
## A pony who heard the latest line within this many seconds joins that chain.
const JOIN_SECONDS := 30.0
## After a load, how long to keep trying to let a pony resume an open conversation.
const RESUME_SECONDS := 60.0
## Distance within which a pony counts as having seen Anon walk off to someone.
const SEE_METRES := 40.0
const RESUME_CONTEXT := "[Observed situation, not player speech] You and Anon were in the middle of a conversation a moment ago, and you lost your train of thought. Pick it back up where it left off in one or two short sentences, in character, like \"What was I saying? Oh, right!\" Don't invent anything he said. No action tags needed.\nYour last lines together:\n%s"

var mod: Node
var builder: RefCounted
var _clock := 0.0
var _poll := 0.0
var _initialized := false
var _dream_was := false
## pony id -> chain id, for ponies who may pick a conversation back up after a load.
var _resume := {}


func start(main: Node) -> void:
	mod = main
	var st: Dictionary = mod.state()
	if st.is_empty():
		builder = null
		return
	builder = CHAINS.new(st, "live")
	builder.join_window = JOIN_SECONDS
	builder.split_after = float(mod.setting("chain_silence_s"))
	builder.split_reason = "faded"
	builder.greet_after = float(mod.setting("greet_gap_s"))
	builder.bye_after = 10.0
	builder.names_of = mod.names_for
	builder.on_open = _on_open
	builder.on_close = _on_split
	_clock = 0.0
	_poll = POLL_SECONDS
	_initialized = false
	_dream_was = false
	for chain: Dictionary in builder.open_chains():
		chain.last_clock = 0.0
		chain.anon_clock = 0.0
		chain.resumed = true
		for pony in CHAINS.ponies(chain):
			_resume[str(pony)] = int(chain.id)
	set_process(true)


func stop() -> void:
	builder = null
	_resume.clear()
	_initialized = false
	set_process(false)


func _process(delta: float) -> void:
	if builder == null:
		return
	_clock += delta
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = POLL_SECONDS
	var store: Object = mod.store()
	if store == null:
		return
	var changed := false
	if not _initialized:
		changed = _init_cursor(store)
		_initialized = true
	changed = _read_new(store) or changed
	changed = _apply_close_rules() or changed
	if not _resume.is_empty():
		changed = _try_resume() or changed
	if changed:
		builder.prune_empty()
		mod.save_state()
		mod.changed.emit()


## First poll in a world: remember where live tracking starts. Everything
## before it is "history" the journal rebuild can process.
func _init_cursor(store: Object) -> bool:
	var st: Dictionary = builder.st
	var last := JOURNAL.last_id(store)
	if not st.has("cursor"):
		st.cursor = last
		st.history_through = last
		mod.log_debug("tracking starts after journal line %d" % last)
		return true
	if int(st.cursor) > last:
		# An earlier save was loaded and the game rolled the journal back.
		mod.log_debug("journal rolled back from %d to %d" % [int(st.cursor), last])
		st.cursor = last
		st.history_through = mini(int(st.get("history_through", last)), last)
		_trim_after(last)
		return true
	return false


func _trim_after(last: int) -> void:
	var st: Dictionary = builder.st
	var kept: Array = []
	for chain: Dictionary in st.chains:
		var lines: Array = (chain.lines as Array).filter(func (id: Variant) -> bool: return int(id) <= last)
		if lines.is_empty():
			continue
		chain.lines = lines
		chain.last_line = int(lines.back())
		kept.append(chain)
	st.chains = kept


func _read_new(store: Object) -> bool:
	var st: Dictionary = builder.st
	var any := false
	while true:
		var rows: Array = JOURNAL.rows_after(store, int(st.cursor), BATCH)
		if rows.is_empty():
			break
		var heard := JOURNAL.witnesses(store, int(rows[0].id), int(rows[-1].id))
		var pairs_ok := not _ambient_group_running()
		for row: Dictionary in rows:
			st.cursor = int(row.id)
			if str(row.get("kind", "")) != "say":
				continue
			var chain: Dictionary = builder.feed(row, heard.get(int(row.id), []), _clock, pairs_ok)
			if not chain.is_empty():
				any = true
			if str(row.get("listener", "")) == "player" and not str(row.get("speaker", "")) in ["", "player", "none"]:
				_after_line_to_anon(str(row.speaker), str(row.get("text", "")))
			if not str(row.get("speaker", "")) in ["", "player", "none"] and mod.has_method("on_spoken"):
				var hearers: Array = (heard.get(int(row.id), []) as Array).filter(func (p: Variant) -> bool: return str(p) != str(row.speaker))
				mod.on_spoken(str(row.speaker), str(row.get("text", "")), hearers)
		any = true
		if rows.size() < BATCH:
			break
	return any


func _apply_close_rules() -> bool:
	var director := _director()
	builder.split_after = float(mod.setting("chain_silence_s"))
	builder.greet_after = float(mod.setting("greet_gap_s"))
	var sleeping := _sleeping()
	var dream := _dream_active()
	var closed := false
	var farewells: Dictionary = director.get("_farewell") if director != null and director.get("_farewell") is Dictionary else {}
	for chain: Dictionary in builder.open_chains():
		var ponies: Array = CHAINS.ponies(chain)
		var with_luna := "luna" in ponies
		if with_luna and _dream_was and not dream:
			closed = _close(chain, "dream_end") or closed
			continue
		if sleeping and not with_luna:
			closed = _close(chain, "slept") or closed
			continue
		for pony in ponies:
			if farewells.has(pony):
				chain.farewell = true
		if bool(chain.get("farewell", false)) and director != null:
			var still := false
			for pony in ponies:
				if director.has_method("engaged") and bool(director.engaged(pony)):
					still = true
			if not still:
				closed = _close(chain, "farewell") or closed
				continue
		# Faded: Anon has not spoken in it for chain_silence_s seconds of play.
		if builder.lapsed(chain, _clock):
			closed = _close(chain, "faded") or closed
	_dream_was = dream
	return closed


## Called by the builder when a new chain opens: other recent chains whose
## members are all out of earshot of the new pony were walked away from.
func _on_open(chain: Dictionary) -> void:
	var new_ponies: Array = CHAINS.ponies(chain)
	if new_ponies.is_empty():
		return
	var newcomer := str(new_ponies[0])
	for other: Dictionary in builder.open_chains():
		if other == chain or bool(other.get("farewell", false)):
			continue
		if builder.lapsed(other, _clock):
			continue
		var members: Array = CHAINS.ponies(other)
		if members.is_empty() or members.any(func (m: Variant) -> bool: return _can_hear(str(m), newcomer)):
			continue
		_close(other, "walked_off")
		var notes: Dictionary = builder.st.notes
		for m in members:
			notes[str(m)] = {"kind": "walked_off", "chain": int(other.id), "other": newcomer, "day": mod.call("_day"),
				"seen": _distance(str(m), newcomer) <= SEE_METRES}
		mod.log_debug("chain %d: Anon walked off to talk to %s" % [int(other.id), newcomer])


## The builder split a chain itself (Anon spoke again after a long gap).
func _on_split(chain: Dictionary, reason: String) -> void:
	_after_close(chain, reason)


func _close(chain: Dictionary, reason: String) -> bool:
	if chain.get("status") != "open":
		return false
	builder.close(chain, reason)
	_after_close(chain, reason)
	return true


func _after_close(chain: Dictionary, reason: String) -> void:
	chain.erase("last_witnesses")
	mod.log_debug("chain %d closed: %s (%d lines, %s)" % [int(chain.id), reason, (chain.lines as Array).size(), ", ".join(CHAINS.ponies(chain))])
	if mod.has_method("on_chain_closed"):
		mod.on_chain_closed(chain)


# --- Game queries ----------------------------------------------------------------

func _director() -> Node:
	var game: Node = mod.get("game")
	return game.get("director") if is_instance_valid(game) and game.get("director") is Node else null


func _ambient_group_running() -> bool:
	var director := _director()
	if director == null:
		return false
	var group: Variant = director.get("group")
	return group != null and group.has_method("active") and bool(group.active()) and bool(group.get("ambient"))


## Closes every open conversation now (used at bedtime, before the review).
func close_all(reason: String) -> int:
	if builder == null:
		return 0
	var n := 0
	for chain: Dictionary in builder.open_chains():
		if not "luna" in CHAINS.ponies(chain) and _close(chain, reason):
			n += 1
	if n > 0:
		builder.prune_empty()
		mod.save_state()
		mod.changed.emit()
	return n


## A pony just spoke to Anon: second-hand pieces she brought up count as
## mentioned (so she stops being nudged to ask), and a one-time note she has
## already been given is cleared.
func _after_line_to_anon(pony: String, text: String) -> void:
	var st: Dictionary = builder.st
	var notes: Dictionary = st.get("notes", {})
	if notes.has(pony) and bool((notes[pony] as Dictionary).get("shown", false)):
		notes.erase(pony)
		_resume.erase(pony)
	var mine: Dictionary = (st.get("knowledge", {}) as Dictionary).get(pony, {})
	var line := ""
	var by_id := {}
	for piece_id: String in mine:
		var entry: Dictionary = mine[piece_id]
		if bool(entry.get("mentioned", false)) or not str(entry.get("level", "")) in ["told", "rumour", "dreamt"]:
			continue
		if line.is_empty():
			line = KNOWLEDGE.prepare_line(text)
			by_id = EVENTS.event_index(st, mine.size())
		var triggers: Array = EVENTS.find_piece(st, piece_id, by_id).get("triggers", [])
		var enough := mini(2, triggers.size())
		if enough > 0 and KNOWLEDGE.hits_in_line(line, triggers, enough) >= enough:
			entry.mentioned = true
			mod.log_debug("%s brought up piece %s with Anon" % [pony, piece_id])


## After a load: each pony of a conversation that was open gets a resume note,
## and the first one close enough (about 4 m) picks it back up herself.
func _try_resume() -> bool:
	var st: Dictionary = builder.st
	var changed := false
	if _clock > RESUME_SECONDS:
		_resume.clear()
		return false
	var director := _director()
	for pony: String in _resume.keys():
		var chain := {}
		for c: Dictionary in builder.open_chains():
			if int(c.id) == int(_resume[pony]):
				chain = c
		if chain.is_empty():
			_resume.erase(pony)
			continue
		var notes: Dictionary = st.notes
		if not notes.has(pony):
			notes[pony] = {"kind": "resume", "chain": int(chain.id), "lines": _last_lines(int(chain.id), 4), "day": mod.call("_day")}
			changed = true
		if director != null and director.has_method("begin_player_greeting"):
			var context := RESUME_CONTEXT % str((notes[pony] as Dictionary).get("lines", ""))
			if bool(director.begin_player_greeting(pony, context)):
				mod.log_debug("%s picks the conversation back up" % pony)
				notes.erase(pony)
				_resume.clear()  # one pony speaks first; the others keep their notes
				return true
	return changed


func _last_lines(chain_id: int, count: int) -> String:
	var lines: Array = mod.transcript(chain_id)
	var out: PackedStringArray = []
	for line: Dictionary in lines.slice(maxi(0, lines.size() - count)):
		out.append("%s: %s" % [line.who, EVENTS.clean(str(line.text))])
	return "\n".join(out)


func _distance(a: String, b: String) -> float:
	var director := _director()
	if director == null:
		return INF
	var characters: Variant = director.get("characters")
	if not characters is Dictionary or not characters.has(a) or not characters.has(b):
		return INF
	var na: Variant = characters[a].get("node")
	var nb: Variant = characters[b].get("node")
	if not (na is Node3D and nb is Node3D) or not is_instance_valid(na) or not is_instance_valid(nb):
		return INF
	return (na as Node3D).global_position.distance_to((nb as Node3D).global_position)


## True when `listener` is within earshot of `speaker` (by the director's own
## earshot distance). Unknown or unloaded ponies count as out of earshot.
func _can_hear(speaker: String, listener: String) -> bool:
	var director := _director()
	if director == null:
		return true
	var characters: Variant = director.get("characters")
	if not characters is Dictionary or not characters.has(speaker) or not characters.has(listener):
		return false
	var a: Variant = characters[speaker].get("node")
	var b: Variant = characters[listener].get("node")
	if not (a is Node3D and b is Node3D) or not is_instance_valid(a) or not is_instance_valid(b):
		return false
	var reach := 18.0
	if director.has_method("_earshot"):
		reach = float(director.call("_earshot", speaker))
	return (a as Node3D).global_position.distance_to((b as Node3D).global_position) <= reach


func _sleeping() -> bool:
	var sleeper := get_tree().get_first_node_in_group("player_sleep")
	return sleeper != null and bool(sleeper.get("sleeping"))


func _dream_active() -> bool:
	var dream := get_tree().get_first_node_in_group("luna_dream")
	return dream != null and bool(dream.get("active"))
