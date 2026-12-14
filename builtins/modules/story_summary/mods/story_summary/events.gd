extends RefCounted
## Events: building the wrap-up prompt, parsing the model's reply, and keeping
## events, pieces and knowledge in the world state.
##
## State used (see spec, Data model):
##   st.events    : Array of event dictionaries
##   st.knowledge : pony_id -> {piece_id -> {level, from, day, mentioned, hops}}
##   st.chains    : conversations; each wrapped chain points at its event

const JOURNAL := preload("res://mods/story_summary/journal.gd")
const CHAINS := preload("res://mods/story_summary/chains.gd")

const KINDS := ["promise", "plan", "secret", "relationship", "conflict", "deed", "news", "detail"]
const SECRECY := ["public", "normal", "private", "secret"]
const LEVELS := {"witnessed": 3, "told": 2, "rumour": 1}
const MAX_PIECES := 5
const MAX_LINES_CHARS := 14000
const OUTPUT_TOKENS := 800

const SYSTEM := """You write short memory notes for a pony life game. The player is called Anon. You are given one conversation from the game's journal, who took part, who overheard it, and sometimes related events from the same day.

Write exactly this format and nothing else:
TITLE: <one line, under 12 words>
SUMMARY: <1 to 4 sentences: what happened, as the ponies who were there saw it>
PIECE: <one fact worth remembering, one sentence>
  GIST: <a shorter, vaguer version, as it would sound as second-hand gossip>
  KIND: <promise|plan|secret|relationship|conflict|deed|news|detail> | SECRECY: <public|normal|private|secret> | HIDDEN_FROM: <pony ids, or none> | WEIGHT: <1-3> | EXPIRES: <day N, or none>
  TRIGGERS: <names, places and 2 to 4 topic words, comma separated, include plurals>
(repeat PIECE blocks, 1 to 5 of them; fewer when the talk was light)

Rules:
- Use only what the lines say. Never invent events, feelings, plans or witnesses.
- Call the player Anon. Call a disguised pony by the name others see.
- SECRECY: public = town news; normal = ordinary talk; private = personal feelings or matters; secret = someone asked to keep it quiet, or it is clearly a hidden plan or confession.
- HIDDEN_FROM lists ponies who must not learn the piece (e.g. the subject of a surprise), using the pony ids given.
- WEIGHT: 3 = promises, confessions, big plans and turning points; 2 = notable; 1 = minor detail.
- The gist must be safe to hear second-hand and shorter than the fact.
- No bullet points, headings or commentary outside the format."""

const MERGE_RULES := """
Related events from today are listed below. If this conversation continues, repeats or adds to one of them (the same plan, topic or relationship thread), start your answer with the line:
MERGE: <event id>
and then write the combined event: its title, summary and pieces replace the old ones. Keep the merged event about as short as a single one: drop repeated details and keep the newest version of anything that changed. In a merge, add to each piece's KIND line: | SOURCE: <new|earlier|both> (new = only from this conversation, earlier = only from the listed event, both = both).
If it is a different matter, do not write MERGE; write a new event."""


# --- Prompt --------------------------------------------------------------------

## Builds the request for `chains` (one chain for a new wrap-up; all of an
## event's chains for a re-summary). `related` are candidate events to merge into.
static func build_request(mod: Node, chains: Array, related: Array, instruction := "") -> Dictionary:
	var people := {}
	var lines_text: PackedStringArray = []
	var used := 0
	var store: Object = mod.store()
	for chain: Dictionary in chains:
		for pony in CHAINS.ponies(chain):
			people[str(pony)] = "took part"
		for pony in chain.get("witnesses", []):
			if not people.has(str(pony)):
				people[str(pony)] = "overheard"
		var rows := JOURNAL.rows_by_ids(store, chain.get("lines", []))
		var heard := JOURNAL.witnesses(store, int(rows[0].id), int(rows[-1].id)) if not rows.is_empty() else {}
		var place := str(chain.get("place", "")).replace("_", " ").replace(":", ", ").strip_edges()
		lines_text.append("CONVERSATION (Day %d%s):" % [int(chain.get("day", 0)), (", " + place) if not place.is_empty() else ""])
		for row: Dictionary in rows:
			var line := _line(mod, row, heard.get(int(row.id), []))
			if line.is_empty():
				continue
			if used + line.length() > MAX_LINES_CHARS:
				lines_text.append("(later lines left out for length)")
				break
			lines_text.append(line)
			used += line.length()
		lines_text.append("")

	var people_text: PackedStringArray = []
	for id: String in people:
		people_text.append("- %s = %s (%s)" % [id, mod.name_of(id), people[id]])

	var user := "TODAY: Day %d.\n\nPEOPLE:\n%s\n\n%s" % [int(chains[0].get("day", 0)) if not chains.is_empty() else 0, "\n".join(people_text), "\n".join(lines_text)]
	var known := _known_pieces(mod.state(), people.keys(), related)
	if not known.is_empty():
		user += "\nTHEY ALREADY KNOW (do not repeat these as new pieces):\n" + "\n".join(known) + "\n"
	var system := SYSTEM
	if not related.is_empty():
		system += MERGE_RULES
		var blocks: PackedStringArray = []
		for event: Dictionary in related:
			blocks.append(describe(event))
		user += "\nRELATED EVENTS FROM TODAY:\n" + "\n\n".join(blocks) + "\n"
	if not instruction.strip_edges().is_empty():
		user += "\nTHE PLAYER'S INSTRUCTION FOR THIS WRITE-UP (follow it):\n" + instruction.strip_edges() + "\n"
	return {"system": system, "user": user, "chars": system.length() + user.length()}


## An event in the same format the model writes, for merges and context.
static func describe(event: Dictionary) -> String:
	var out: PackedStringArray = ["EVENT %d" % int(event.id), "TITLE: " + str(event.title), "SUMMARY: " + str(event.summary)]
	for piece: Dictionary in event.get("pieces", []):
		out.append("PIECE: " + str(piece.text))
		out.append("  KIND: %s | SECRECY: %s | HIDDEN_FROM: %s" % [piece.kind, piece.secrecy, ", ".join(piece.get("hidden_from", [])) if not (piece.get("hidden_from", []) as Array).is_empty() else "none"])
	return "\n".join(out)


static func _line(mod: Node, row: Dictionary, heard: Array) -> String:
	var text := clean(str(row.get("text", "")), _alias(mod))
	if text.is_empty():
		return ""
	var minute := int(row.get("minute", 0))
	var speaker := str(row.get("speaker", ""))
	var listener := str(row.get("listener", ""))
	var to := ""
	if not listener in ["", "none"]:
		to = " to " + mod.name_of(listener)
	var tag := (" [heard by: %s]" % ", ".join(heard)) if not heard.is_empty() else ""
	return "%02d:%02d %s%s: \"%s\"%s" % [int(minute / 60) % 24, minute % 60, mod.name_of(speaker), to, text, tag]


static func _known_pieces(st: Dictionary, ponies: Array, related: Array) -> Array:
	var skip := {}
	for event: Dictionary in related:
		skip[int(event.id)] = true
	var seen := {}
	var out: Array = []
	var knowledge: Dictionary = st.get("knowledge", {})
	for pony in ponies:
		var mine: Dictionary = knowledge.get(str(pony), {})
		for piece_id: String in mine:
			if seen.has(piece_id) or skip.has(int(piece_id.get_slice(".", 0))):
				continue
			seen[piece_id] = true
	var ids := seen.keys()
	ids.sort_custom(func (a: String, b: String) -> bool: return int(a.get_slice(".", 0)) > int(b.get_slice(".", 0)))
	for piece_id: String in ids.slice(0, 10):
		var piece := find_piece(st, piece_id)
		if not piece.is_empty():
			out.append("- " + str(piece.text))
	return out


## Strips the game's hidden blocks and action tags from a journal line.
static func clean(text: String, alias: RegEx = null) -> String:
	var out := text.replace("\r", " ").replace("\n", " ")
	out = RegEx.create_from_string("(?is)<(?:brain|story)>.*?</(?:brain|story)>").sub(out, " ", true)
	out = RegEx.create_from_string("\\[\\s*whisper to ([^\\]]+)\\]").sub(out, "(whispered to $1)", true)
	out = RegEx.create_from_string("\\[[^\\]]{0,80}\\]").sub(out, " ", true)
	if alias != null:
		out = alias.sub(out, "Anon", true)
	out = RegEx.create_from_string("\\s+").sub(out, " ", true)
	return out.strip_edges().left(700)


## The player's chosen name, if not "Anon", as a whole-word pattern.
static func _alias(mod: Node) -> RegEx:
	var config: RefCounted = preload("res://world/ai/ai_config.gd").load_config()
	var name := ""
	if config != null and config.has_method("get_value"):
		name = str(config.get_value("player_name", "Anon")).strip_edges()
	if name.is_empty() or name.to_lower() == "anon":
		return null
	var escaped := ""
	for ch in name:
		escaped += ("\\" + ch) if ch in "\\^$.|?*+()[]{}" else ch
	return RegEx.create_from_string("(?i)(?<![A-Za-z0-9])" + escaped + "(?![A-Za-z0-9])")


# --- Parsing --------------------------------------------------------------------

## Parses the model's reply. Returns {merge, title, summary, pieces, error}.
## Tolerant of markdown bold, bullets, lower-case keys and missing fields.
static func parse(text: String, known_ids := []) -> Dictionary:
	var out := {"merge": 0, "title": "", "summary": "", "pieces": [], "error": ""}
	var piece := {}
	var in_summary := false
	for raw in text.replace("\r", "").split("\n"):
		var line := str(raw).strip_edges()
		line = line.trim_prefix("- ").trim_prefix("* ").replace("**", "").strip_edges()
		if line.is_empty():
			in_summary = false
			continue
		var key := line.get_slice(":", 0).strip_edges().to_upper() if line.contains(":") else ""
		var value := line.substr(line.find(":") + 1).strip_edges() if line.contains(":") else line
		match key:
			"MERGE":
				var n := int(value.replace("EVENT", "").replace("event", "").strip_edges())
				out.merge = n if n > 0 else 0
				in_summary = false
			"TITLE":
				out.title = value.left(160)
				in_summary = false
			"SUMMARY":
				out.summary = value
				in_summary = true
			"PIECE":
				if not piece.is_empty():
					(out.pieces as Array).append(piece)
				piece = _new_piece(value)
				in_summary = false
			"GIST":
				if not piece.is_empty():
					piece.gist = value
			"TRIGGERS":
				if not piece.is_empty():
					piece.triggers = _list(value)
			"KIND":
				if not piece.is_empty():
					_fields(piece, line)
			_:
				if line.to_upper().contains("SECRECY:") and not piece.is_empty():
					_fields(piece, line)
				elif in_summary:
					out.summary = str(out.summary) + " " + line
	if not piece.is_empty():
		(out.pieces as Array).append(piece)
	out.summary = str(out.summary).strip_edges().left(1200)
	var pieces: Array = []
	for p: Dictionary in out.pieces:
		if str(p.text).length() < 6:
			continue
		if str(p.gist).strip_edges().is_empty():
			p.gist = p.text
		pieces.append(p)
	out.pieces = pieces.slice(0, MAX_PIECES)
	if int(out.merge) > 0 and not known_ids.is_empty() and not int(out.merge) in known_ids:
		out.merge = 0
	if str(out.title).is_empty() or str(out.summary).is_empty():
		out.error = "the model's reply had no TITLE or SUMMARY"
	return out


static func _new_piece(text: String) -> Dictionary:
	return {"text": text.left(400), "gist": "", "kind": "detail", "secrecy": "normal", "hidden_from": [],
		"weight": 1, "expires_day": 0, "triggers": [], "source": "both"}


## Reads "KIND: x | SECRECY: y | HIDDEN_FROM: a, b | WEIGHT: n | EXPIRES: day N | SOURCE: new".
static func _fields(piece: Dictionary, line: String) -> void:
	for part in line.split("|"):
		var key := str(part).get_slice(":", 0).strip_edges().to_upper()
		var value := str(part).substr(str(part).find(":") + 1).strip_edges().to_lower()
		match key:
			"KIND":
				piece.kind = value if value in KINDS else "detail"
			"SECRECY":
				piece.secrecy = value if value in SECRECY else "normal"
			"HIDDEN_FROM":
				piece.hidden_from = [] if value in ["", "none", "nobody", "-"] else _list(value).map(func (n: String) -> String: return n.replace(" ", "_"))
			"WEIGHT":
				piece.weight = clampi(int(value.substr(0, 1)) if not value.is_empty() else 1, 1, 3)
			"EXPIRES":
				var m := RegEx.create_from_string("(\\d+)").search(value)
				piece.expires_day = int(m.get_string(1)) if m != null and not value.begins_with("none") else 0
			"SOURCE":
				piece.source = value if value in ["new", "earlier", "both"] else "both"


static func _list(value: String) -> Array:
	var out: Array = []
	for part in value.split(",", false):
		var item := str(part).strip_edges().to_lower().trim_suffix(".")
		if not item.is_empty() and not item in out:
			out.append(item)
	return out


# --- Applying results -------------------------------------------------------------

## Creates a new event from `chains` and the parsed reply.
static func create(mod: Node, st: Dictionary, chains: Array, parsed: Dictionary, usage: Dictionary, call_kind := "wrap-up") -> Dictionary:
	var id := int(st.get("next_event", 1))
	st.next_event = id + 1
	var first: Dictionary = chains[0]
	var event := {
		"id": id, "chains": [], "day": int(first.get("day", 0)), "place": str(first.get("place", "")),
		"title": str(parsed.title), "summary": str(parsed.summary), "involves_anon": true,
		"pieces": [], "members": [], "witnesses": [],
		"edited": false, "reviewed": false, "version": 1,
		"usage": {"calls": 0, "input": 0, "output": 0, "cached": 0, "reasoning": 0, "estimated": false},
		"calls": [], "created_day": int(mod.call("_day")),
	}
	(st.events as Array).append(event)
	for chain: Dictionary in chains:
		_attach(event, chain)
	_set_pieces(st, event, parsed.pieces, chains, "witnessed")
	add_usage(event, usage, call_kind, int(mod.call("_day")))
	for chain: Dictionary in chains:
		chain.status = "done"
	return event


## Merges a new chain into an existing event, replacing its text and pieces.
static func merge(mod: Node, st: Dictionary, event: Dictionary, chain: Dictionary, parsed: Dictionary, usage: Dictionary) -> void:
	var earlier: Array = chains_of(st, event)
	_attach(event, chain)
	event.title = str(parsed.title)
	event.summary = str(parsed.summary)
	event.version = int(event.get("version", 1)) + 1
	_set_pieces(st, event, parsed.pieces, earlier, "witnessed", [chain])
	add_usage(event, usage, "merge", int(mod.call("_day")))
	chain.status = "merged"


## Replaces an event's text and pieces from a re-summary of all its chains.
static func resummarize(mod: Node, st: Dictionary, event: Dictionary, parsed: Dictionary, usage: Dictionary) -> void:
	event.title = str(parsed.title)
	event.summary = str(parsed.summary)
	event.version = int(event.get("version", 1)) + 1
	event.edited = false
	_set_pieces(st, event, parsed.pieces, chains_of(st, event), "witnessed")
	add_usage(event, usage, "re-summary", int(mod.call("_day")))


## Deletes an event: its pieces leave everyone's knowledge, and its chains are
## marked discarded so they are not written up again automatically.
static func delete(st: Dictionary, event_id: int) -> void:
	var event := find_event(st, event_id)
	if event.is_empty():
		return
	for piece: Dictionary in event.get("pieces", []):
		forget_piece(st, str(piece.id))
	for chain: Dictionary in st.chains:
		if int(chain.get("event", 0)) == event_id:
			chain.event = -1
			chain.status = "discarded"
	st.events = (st.events as Array).filter(func (e: Dictionary) -> bool: return int(e.id) != event_id)


## Applies the player's manual edits. `fields` may hold title, summary and
## pieces (each piece: text, gist, kind, secrecy, hidden_from, triggers, weight).
static func edit(st: Dictionary, event: Dictionary, fields: Dictionary) -> void:
	if fields.has("title"):
		event.title = str(fields.title).strip_edges().left(160)
	if fields.has("summary"):
		event.summary = str(fields.summary).strip_edges().left(1200)
	if fields.has("pieces"):
		var pieces: Array = event.pieces
		for i in mini(pieces.size(), (fields.pieces as Array).size()):
			var piece: Dictionary = pieces[i]
			var change: Dictionary = fields.pieces[i]
			for key in ["text", "gist"]:
				if change.has(key):
					piece[key] = str(change[key]).strip_edges().left(400)
			if change.has("kind") and str(change.kind) in KINDS:
				piece.kind = str(change.kind)
			if change.has("secrecy") and str(change.secrecy) in SECRECY:
				piece.secrecy = str(change.secrecy)
			if change.has("hidden_from"):
				piece.hidden_from = (change.hidden_from as Array).duplicate()
			if change.has("triggers"):
				piece.triggers = (change.triggers as Array).duplicate()
			if change.has("weight"):
				piece.weight = clampi(int(change.weight), 1, 3)
		var removed: Array = fields.get("remove_pieces", [])
		for piece_id in removed:
			forget_piece(st, str(piece_id))
		event.pieces = pieces.filter(func (p: Dictionary) -> bool: return not str(p.id) in removed)
	event.edited = true
	event.version = int(event.get("version", 1)) + 1


static func add_usage(event: Dictionary, usage: Dictionary, call_kind: String, day: int) -> void:
	var total: Dictionary = event.usage
	total.calls = int(total.get("calls", 0)) + 1
	for key in ["input", "output", "cached", "reasoning"]:
		total[key] = int(total.get(key, 0)) + int(usage.get(key, 0))
	if bool(usage.get("estimated", false)):
		total.estimated = true
	(event.calls as Array).append({"kind": call_kind, "day": day, "input": int(usage.get("input", 0)),
		"output": int(usage.get("output", 0)), "estimated": bool(usage.get("estimated", false))})


# --- Knowledge ------------------------------------------------------------------

## Gives `pony` a piece at `level` unless she already knows it at a higher level.
static func grant(st: Dictionary, pony: String, piece_id: String, level: String, from := "", day := 0, hops := 0) -> bool:
	if pony.is_empty() or pony in ["player", "none"]:
		return false
	var knowledge: Dictionary = st.knowledge
	if not knowledge.has(pony):
		knowledge[pony] = {}
	var mine: Dictionary = knowledge[pony]
	var old: Dictionary = mine.get(piece_id, {})
	if not old.is_empty() and int(LEVELS.get(str(old.level), 0)) >= int(LEVELS.get(level, 0)):
		return false
	mine[piece_id] = {"level": level, "from": from, "day": day, "mentioned": bool(old.get("mentioned", false)), "hops": hops}
	return true


static func forget_piece(st: Dictionary, piece_id: String) -> void:
	for pony: String in st.knowledge:
		(st.knowledge[pony] as Dictionary).erase(piece_id)


## Ponies who know a piece, as {pony: level}.
static func knowers(st: Dictionary, piece_id: String) -> Dictionary:
	var out := {}
	for pony: String in st.knowledge:
		var entry: Dictionary = (st.knowledge[pony] as Dictionary).get(piece_id, {})
		if not entry.is_empty():
			out[pony] = str(entry.level)
	return out


# --- Lookups -----------------------------------------------------------------------

static func find_event(st: Dictionary, id: int) -> Dictionary:
	for event: Dictionary in st.get("events", []):
		if int(event.id) == id:
			return event
	return {}


## Per prompt or conversation only. Keep find_event's first match, even for
## imported events with duplicate ids. Never keep references across edits or loads.
static func event_index(st: Dictionary, lookups: int) -> Dictionary:
	var by_id := {}
	if lookups < 8:
		return by_id
	var events: Array = st.get("events", [])
	if events.size() >= 8:
		for event: Dictionary in events:
			var id := int(event.id)
			if not by_id.has(id):
				by_id[id] = event
	return by_id


static func find_piece(st: Dictionary, piece_id: String, by_id: Dictionary = {}) -> Dictionary:
	var id := int(piece_id.get_slice(".", 0))
	var event: Dictionary = find_event(st, id) if by_id.is_empty() else by_id.get(id, {})
	for piece: Dictionary in event.get("pieces", []):
		if str(piece.id) == piece_id:
			return piece
	return {}


static func chains_of(st: Dictionary, event: Dictionary) -> Array:
	var ids: Array = event.get("chains", [])
	return (st.chains as Array).filter(func (c: Dictionary) -> bool: return int(c.id) in ids)


## Today's events (same day as `chain`) that share a pony with it, newest first,
## not edited by the player: candidates for a merge.
static func related(st: Dictionary, chain: Dictionary, limit := 5) -> Array:
	var ponies := {}
	for p in CHAINS.ponies(chain) + (chain.get("witnesses", []) as Array):
		ponies[str(p)] = true
	var out: Array = []
	for event: Dictionary in st.get("events", []):
		if int(event.get("day", 0)) != int(chain.get("day", 0)) or bool(event.get("edited", false)):
			continue
		var shared := false
		for p in (event.get("members", []) as Array) + (event.get("witnesses", []) as Array):
			if ponies.has(str(p)):
				shared = true
				break
		if shared:
			out.append(event)
	out.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return int(a.id) > int(b.id))
	return out.slice(0, limit)


# --- Internals ---------------------------------------------------------------------

static func _attach(event: Dictionary, chain: Dictionary) -> void:
	if not int(chain.id) in event.chains:
		(event.chains as Array).append(int(chain.id))
	chain.event = int(event.id)
	for p in CHAINS.ponies(chain):
		if not p in event.members:
			(event.members as Array).append(p)
	for p in chain.get("witnesses", []):
		if not p in event.witnesses:
			(event.witnesses as Array).append(p)


## Replaces an event's pieces and gives them to the ponies who were there.
## `earlier` chains' ponies get pieces sourced "earlier"/"both"; `newer` chains'
## ponies get "new"/"both" (only used by merges). Knowledge of pieces whose
## index no longer exists is removed; knowledge of kept indices stays.
static func _set_pieces(st: Dictionary, event: Dictionary, parsed_pieces: Array, earlier: Array, level: String, newer: Array = []) -> void:
	var old_count := (event.get("pieces", []) as Array).size()
	var pieces: Array = []
	for i in parsed_pieces.size():
		var p: Dictionary = (parsed_pieces[i] as Dictionary).duplicate(true)
		p.id = "%d.%d" % [int(event.id), i + 1]
		pieces.append(p)
	for i in range(pieces.size(), old_count):
		forget_piece(st, "%d.%d" % [int(event.id), i + 1])
	# First-hand knowledge is re-granted below from the new sources, so a slot
	# whose content changed is not left with the wrong witnesses. Second-hand
	# knowledge (gossip) of a kept slot stays.
	for i in mini(pieces.size(), old_count):
		var piece_id := "%d.%d" % [int(event.id), i + 1]
		for pony: String in st.knowledge:
			var mine: Dictionary = st.knowledge[pony]
			if str((mine.get(piece_id, {}) as Dictionary).get("level", "")) == "witnessed":
				mine.erase(piece_id)
	event.pieces = pieces
	var day := int(event.get("day", 0))
	for p: Dictionary in pieces:
		var source := str(p.get("source", "both"))
		if newer.is_empty() or source in ["earlier", "both"]:
			for pony in _ponies_of(earlier):
				grant(st, pony, str(p.id), level, "", day)
		if not newer.is_empty() and source in ["new", "both"]:
			for pony in _ponies_of(newer):
				grant(st, pony, str(p.id), level, "", day)
		p.erase("source")


static func _ponies_of(chains: Array) -> Array:
	var out: Array = []
	for chain: Dictionary in chains:
		for p in CHAINS.ponies(chain) + (chain.get("witnesses", []) as Array):
			if not str(p) in out and not str(p) in ["player", "none", ""]:
				out.append(str(p))
	return out
