extends Node
## Gossip: pieces spread between ponies without any LLM call (spec: Gossip
## spreading).
##
## 1. Outings. The game records a "shared_outing" event, with its member list,
##    whenever ponies finish spending time together, near Anon or off-screen.
##    Each member may pass one or two pieces she knows to companions who don't.
## 2. Spoken lines. When a pony says a line that contains a piece's triggers,
##    every pony who heard the line learns that piece (fed by the tracker).
##
## Knowledge fades with each retelling: witnessed -> told (gist, with source)
## -> rumour -> rumour (one more hop), up to the rumour_hops setting.

const EVENTS := preload("res://mods/story_summary/events.gd")
const KNOWLEDGE := preload("res://mods/story_summary/knowledge.gd")
const LIVING := preload("res://world/life/living_world_runtime.gd")

const SOCIABLE := 0.7   # tellers at or above this pass up to two pieces per outing

var mod: Node
var rng := RandomNumberGenerator.new()
var _context: Node


func _ready() -> void:
	rng.randomize()


func start(main: Node) -> void:
	mod = main
	stop()
	var game: Node = mod.get("game")
	_context = game.get("world_context") if is_instance_valid(game) else null
	if is_instance_valid(_context) and _context.has_signal("event_recorded"):
		_context.event_recorded.connect(_on_event)


func stop() -> void:
	if is_instance_valid(_context) and _context.event_recorded.is_connected(_on_event):
		_context.event_recorded.disconnect(_on_event)
	_context = null


func _on_event(event: Dictionary) -> void:
	if str(event.get("kind", "")) != "shared_outing":
		return
	var members: Array = []
	for who in event.get("witnesses", []):
		var id := str(who)
		if not id in ["", "player", "none"] and not id in members:
			members.append(id)
	if members.size() < 2:
		return
	outing(members, str(event.get("text", "")))


## One finished outing: each member may tell companions something.
## Returns the number of pieces passed on.
func outing(members: Array, what := "") -> int:
	var st: Dictionary = mod.state()
	if st.is_empty() or not bool(mod.setting("gossip")):
		return 0
	mod.bump_stat("outings")
	var passed := 0
	var lines := {}   # listener -> [teller, gist] for the journal
	for teller in members:
		var companions: Array = members.filter(func (m: Variant) -> bool: return m != teller)
		var picks := _choose(st, str(teller), companions)
		for item: Dictionary in picks:
			for listener in companions:
				if EVENTS.find_piece(st, item.id).is_empty() or _knows(st, str(listener), item.id):
					continue
				if str(listener) in (item.piece.get("hidden_from", []) as Array):
					continue
				var chance := clampf(_sociability(str(teller)) * (0.5 + _liking(str(teller), str(listener))), 0.1, 0.9) * float(mod.setting("gossip_chance"))
				if rng.randf() >= chance:
					continue
				if _pass(st, str(teller), str(listener), item):
					passed += 1
					if not lines.has(listener):
						lines[listener] = [str(teller), str(item.piece.get("gist", item.piece.text))]
	if passed > 0:
		mod.bump_stat("pieces_passed", passed)
		mod.log_debug("outing %s: %d piece(s) passed on%s" % [members, passed, (" (" + what + ")") if not what.is_empty() else ""])
		if bool(mod.setting("gossip_journal")):
			for listener in lines:
				_journal(str(listener), str(lines[listener][0]), str(lines[listener][1]))
		mod.save_state()
		mod.changed.emit()
	return passed


## A pony said `text` aloud and `heard` ponies heard it: pieces she knows whose
## triggers the line contains pass to them. Secrets too: it was said out loud.
func spoken(speaker: String, text: String, heard: Array) -> int:
	var st: Dictionary = mod.state()
	if st.is_empty() or not bool(mod.setting("gossip")) or heard.is_empty():
		return 0
	var mine: Dictionary = (st.get("knowledge", {}) as Dictionary).get(speaker, {})
	var passed := 0
	var by_id := EVENTS.event_index(st, mine.size())
	var line := ""
	for piece_id: String in mine:
		var piece := EVENTS.find_piece(st, piece_id, by_id)
		var triggers: Array = piece.get("triggers", [])
		if triggers.is_empty():
			continue
		if line.is_empty():
			line = KNOWLEDGE.prepare_line(text)
		var enough := mini(2, triggers.size())
		if KNOWLEDGE.hits_in_line(line, triggers, enough) < enough:
			continue
		var item := {"id": piece_id, "piece": piece, "entry": mine[piece_id]}
		for listener in heard:
			if str(listener) != speaker and _pass(st, speaker, str(listener), item):
				passed += 1
	if passed > 0:
		mod.bump_stat("pieces_passed", passed)
		mod.log_debug("%s said something others now know (%d piece(s) passed on)" % [speaker, passed])
	return passed


# --- Rules -----------------------------------------------------------------------

## Pieces `teller` would bring up with `companions`, best first.
func _choose(st: Dictionary, teller: String, companions: Array) -> Array:
	var mine: Dictionary = (st.get("knowledge", {}) as Dictionary).get(teller, {})
	var today := int(mod.call("_day"))
	var hops_max := int(mod.setting("rumour_hops"))
	var is_luna := teller == "luna"
	var items: Array = []
	var by_id := EVENTS.event_index(st, mine.size())
	for piece_id: String in mine:
		var entry: Dictionary = mine[piece_id]
		var piece := EVENTS.find_piece(st, piece_id, by_id)
		if piece.is_empty():
			continue
		if int(piece.get("expires_day", 0)) > 0 and today > int(piece.expires_day):
			continue
		var secretish := str(piece.get("secrecy", "")) in ["secret", "private"]
		# Luna may hint at secrets (they arrive as rumours); others keep them.
		if secretish and not is_luna:
			continue
		var hidden: Array = piece.get("hidden_from", [])
		if companions.any(func (c: Variant) -> bool: return str(c) in hidden):
			continue
		if str(entry.get("level", "")) == "rumour" and int(entry.get("hops", 0)) >= hops_max:
			continue
		if companions.all(func (c: Variant) -> bool: return _knows(st, str(c), piece_id)):
			continue
		var age := maxi(0, today - int(entry.get("day", today)))
		var recency := 1.0 if age == 0 else (0.5 if age <= 2 else 0.25)
		var score := float(piece.get("weight", 1)) * recency * (1.5 if str(entry.get("level", "")) == "witnessed" else 1.0)
		items.append({"id": piece_id, "piece": piece, "entry": entry, "score": score})
	items.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return float(a.score) > float(b.score))
	return items.slice(0, 2 if _sociability(teller) >= SOCIABLE else 1)


## Gives `listener` the piece one level fainter than `teller` knows it.
func _pass(st: Dictionary, teller: String, listener: String, item: Dictionary) -> bool:
	var entry: Dictionary = item.entry
	var level := str(entry.get("level", ""))
	var hops := int(entry.get("hops", 0))
	var to_level := "told"
	var to_hops := 1
	match level:
		"witnessed":
			to_level = "told"; to_hops = 1
		"told":
			to_level = "rumour"; to_hops = hops + 1
		"rumour":
			to_level = "rumour"; to_hops = hops + 1
		"dreamt":
			to_level = "rumour"; to_hops = 1
		_:
			return false
	if teller == "luna" and str(item.piece.get("secrecy", "")) in ["secret", "private"]:
		to_level = "rumour"   # a gentle hint, never the secret outright
	if to_level == "rumour" and to_hops > int(mod.setting("rumour_hops")):
		return false
	return EVENTS.grant(st, listener, str(item.id), to_level, teller, int(mod.call("_day")), to_hops)


func _knows(st: Dictionary, pony: String, piece_id: String) -> bool:
	return ((st.get("knowledge", {}) as Dictionary).get(pony, {}) as Dictionary).has(piece_id)


## The game's own sociability (living world resident profile), 0..1.
func _sociability(id: String) -> float:
	var game: Node = mod.get("game")
	var life: Variant = game.get("life") if is_instance_valid(game) else null
	var core: Variant = life.get("core") if life is Node else null
	if core != null and core.get("state") is Dictionary:
		var resident: Variant = (core.state as Dictionary).get("residents", {}).get(id)
		if resident is Dictionary:
			return float((resident as Dictionary).get("profile", {}).get("sociability", 0.65))
	if LIVING.PROFILES.has(id):
		return float(LIVING.PROFILES[id].sociability)
	return 0.45 + float(absi(id.hash()) % 45) / 100.0


## How much `a` likes `b` (the game's relationship preference), 0..1.
func _liking(a: String, b: String) -> float:
	if not is_instance_valid(_context) or not _context.has_method("relationship"):
		return 0.3
	return clampf(float((_context.relationship(a, b) as Dictionary).get("preference", 0.0)), 0.0, 1.0)


## Writes "Pinkie told you: ..." to the listener's journal, as the game does for
## its own gossip, so the game's per-pony summaries pick it up too.
func _journal(listener: String, teller: String, gist: String) -> void:
	if not is_instance_valid(_context) or not _context.has_method("record"):
		return
	var text := "%s told you: %s" % [mod.name_of(teller), gist.strip_edges()]
	_context.record("gossip", text, [listener], [teller, listener], "ss-gossip:%s:%s:%s" % [teller, listener, text.md5_text().left(8)])
