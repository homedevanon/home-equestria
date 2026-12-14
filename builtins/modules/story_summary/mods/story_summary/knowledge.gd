extends RefCounted
## Builds the knowledge block added to a pony's prompt (spec: Prompt injection).
##
## Order: one-time notes, things to ask Anon about, what she knows (relevant
## pieces only), what she could share with ponies here, and secrecy warnings.
## The block is added after the game's own memory, which is left unchanged.
## Hard cap: the `block_chars` setting (default 900 characters).

const EVENTS := preload("res://mods/story_summary/events.gd")

const MAX_ASK := 2
const MAX_KNOW := 5
const MAX_SHARE := 2
## Below this memory budget only notes and "ask Anon" items are added.
const SMALL_BUDGET := 1000

const HEAD_KNOW := "THINGS YOU KNOW (use only if it fits the talk; never add details you were not given)"
const HEAD_ASK := "YOU COULD ASK ANON ABOUT (you only know this second-hand)"
const HEAD_SHARE := "YOU COULD MENTION (the ponies named have not heard it yet; only if it fits)"
const HEAD_THREADS := "YOUR OPEN STORYLINES (unfinished; keep them in mind)"
const HEAD_SETTLED := "SETTLED (done or dropped; do not bring these up again)"
const HEAD_DAYS := "YOUR RECENT DAYS"


## Returns {text, shown: [piece ids], notes: [kinds]}.
## present: pony ids around her (not Anon). group: true in group or ambient talk.
## anon_here: Anon is part of this conversation.
static func build(mod: Node, st: Dictionary, pony: String, present: Array, cue: String, group: bool, anon_here: bool, budget: int) -> Dictionary:
	var out := {"text": "", "shown": [], "notes": []}
	if st.is_empty() or pony.is_empty() or pony == "player":
		return out
	var cap := int(mod.setting("block_chars"))
	var small := budget < SMALL_BUDGET
	var others: Array = present.filter(func (p: Variant) -> bool: return str(p) != pony and str(p) != "player")
	var listeners: Array = others if group else []
	var mine: Dictionary = (st.get("knowledge", {}) as Dictionary).get(pony, {})
	var today := int(mod.call("_day"))
	var cue_text := " " + _plain(cue + " " + " ".join(others.map(func (p: Variant) -> String: return mod.name_of(str(p)))) ) + " "

	var parts: PackedStringArray = []

	# 1. One-time notes.
	var note: Dictionary = (st.get("notes", {}) as Dictionary).get(pony, {})
	if not note.is_empty() and anon_here:
		var line := _note_text(mod, note)
		if not line.is_empty():
			parts.append(line)
			note.shown = true
			(out.notes as Array).append(str(note.get("kind", "")))

	# Gather candidate pieces.
	var ask: Array = []
	var know: Array = []
	var share: Array = []
	var warnings: PackedStringArray = []
	var by_id := EVENTS.event_index(st, mine.size())
	for piece_id: String in mine:
		var entry: Dictionary = mine[piece_id]
		var piece := EVENTS.find_piece(st, piece_id, by_id)
		if piece.is_empty():
			continue
		if int(piece.get("expires_day", 0)) > 0 and today > int(piece.expires_day):
			continue
		var secretish := str(piece.get("secrecy", "")) in ["secret", "private"]
		var hidden: Array = piece.get("hidden_from", [])
		var hidden_here: Array = others.filter(func (p: Variant) -> bool: return str(p) in hidden)
		if not hidden_here.is_empty():
			# Someone it is hidden from is around: never show it; warn instead.
			warnings.append("%s is nearby: say nothing about %s." % [mod.name_of(str(hidden_here[0])), _short(str(piece.get("gist", piece.text)))])
			continue
		if group and secretish and listeners.any(func (p: Variant) -> bool: return not _knows(st, str(p), piece_id)):
			continue
		var matched := _matches(cue_text, piece.get("triggers", []))
		var item := {"id": piece_id, "piece": piece, "entry": entry, "matched": matched,
			"score": (100 if matched else 0) + int(piece.get("weight", 1)) * 10 + _recency(today, int(entry.get("day", 0)))}
		var level := str(entry.get("level", ""))
		if anon_here and level in ["told", "rumour"] and not bool(entry.get("mentioned", false)):
			ask.append(item)
		if matched or int(piece.get("weight", 1)) >= 3:
			know.append(item)
		if group and not secretish and listeners.any(func (p: Variant) -> bool: return not _knows(st, str(p), piece_id)):
			share.append(item)

	var by_score := func (a: Dictionary, b: Dictionary) -> bool: return int(a.score) > int(b.score)
	ask.sort_custom(by_score)
	know.sort_custom(by_score)
	share.sort_custom(by_score)

	# 2. Things to ask Anon about.
	var ask_lines: PackedStringArray = []
	for item: Dictionary in ask.slice(0, MAX_ASK):
		ask_lines.append("- " + _second_hand(mod, item))
		(out.shown as Array).append(item.id)
	if not ask_lines.is_empty():
		parts.append(HEAD_ASK + "\n" + "\n".join(ask_lines))
	if not warnings.is_empty():
		parts.append("KEEP QUIET\n" + "\n".join(warnings.slice(0, 2)))

	# Chronicle: open storylines (always), settled ones once, recent days.
	var chronicle: Variant = mod.get("chronicle")
	var story: Dictionary = chronicle.prompt_parts(st, pony) if chronicle != null and chronicle.has_method("prompt_parts") else {}
	if not (story.get("open", []) as Array).is_empty():
		parts.append(HEAD_THREADS + "\n" + "\n".join(story.open))
	if not (story.get("settled", []) as Array).is_empty():
		parts.append(HEAD_SETTLED + "\n" + "\n".join(story.settled))

	if not small:
		# 3. What she knows (relevant ones), not repeating the ask items.
		var asked: Array = ask.slice(0, MAX_ASK).map(func (i: Dictionary) -> String: return str(i.id))
		var know_lines: PackedStringArray = []
		for item: Dictionary in know:
			if know_lines.size() >= MAX_KNOW:
				break
			if str(item.id) in asked:
				continue
			know_lines.append("- " + _known_line(mod, item))
			(out.shown as Array).append(item.id)
		if not know_lines.is_empty():
			parts.append(HEAD_KNOW + "\n" + "\n".join(know_lines))
		if not (story.get("days", []) as Array).is_empty():
			parts.append(HEAD_DAYS + "\n" + "\n".join(story.days))
		# 4. Could share with ponies here.
		var share_lines: PackedStringArray = []
		for item: Dictionary in share.slice(0, MAX_SHARE):
			var lacking: Array = listeners.filter(func (p: Variant) -> bool: return not _knows(st, str(p), str(item.id)))
			share_lines.append("- %s (%s %s not heard it)" % [_text_for(item), _join(lacking.map(func (p: Variant) -> String: return mod.name_of(str(p)))), "has" if lacking.size() == 1 else "have"])
		if not share_lines.is_empty():
			parts.append(HEAD_SHARE + "\n" + "\n".join(share_lines))

	out.text = _fit(parts, cap)
	return out


# --- Text ------------------------------------------------------------------------

static func _note_text(mod: Node, note: Dictionary) -> String:
	match str(note.get("kind", "")):
		"walked_off":
			var other := str(note.get("other", ""))
			var to := (" to go and talk to %s" % mod.name_of(other)) if bool(note.get("seen", false)) and not other.is_empty() else ""
			return "NOTE (once): Last time you were talking with Anon, he walked off in the middle of the conversation%s. React in character if it matters to you." % to
		"resume":
			var lines := str(note.get("lines", "")).strip_edges()
			return "NOTE (once): You and Anon were in the middle of a conversation when you lost your train of thought for a moment. Pick it back up where it left off.%s" % (("\nLast lines:\n" + lines) if not lines.is_empty() else "")
	return ""


static func _known_line(mod: Node, item: Dictionary) -> String:
	var piece: Dictionary = item.piece
	var entry: Dictionary = item.entry
	var level := str(entry.get("level", ""))
	var text := str(piece.text) if level == "witnessed" else _second_hand(mod, item)
	if str(piece.get("secrecy", "")) == "secret":
		var hidden: Array = piece.get("hidden_from", [])
		text += " (Secret%s.)" % ((" - keep it from " + _join(hidden.map(func (p: Variant) -> String: return mod.name_of(str(p))))) if not hidden.is_empty() else "")
	elif str(piece.get("secrecy", "")) == "private":
		text += " (Private.)"
	return text


static func _second_hand(mod: Node, item: Dictionary) -> String:
	var entry: Dictionary = item.entry
	var gist := str(item.piece.get("gist", item.piece.text))
	match str(entry.get("level", "")):
		"told":
			var from := str(entry.get("from", ""))
			return "%s (%s told you; you only know that much)" % [gist, mod.name_of(from) if not from.is_empty() else "someone"]
		"rumour":
			return "%s (a rumour you heard; you are not sure it is true)" % gist
		"dreamt":
			var dreamer := str(entry.get("from", ""))
			return "%s (you saw this in %s's dream; nobody told you)" % [str(item.piece.text), mod.name_of(dreamer) if not dreamer.is_empty() else "a pony"]
	return str(item.piece.text)


static func _text_for(item: Dictionary) -> String:
	return str(item.piece.text) if str(item.entry.get("level", "")) == "witnessed" else str(item.piece.get("gist", item.piece.text))


## Joins sections, dropping whole lines from the end until it fits `cap`.
static func _fit(parts: PackedStringArray, cap: int) -> String:
	var text := "\n\n".join(parts)
	if text.length() <= cap:
		return text
	var lines := text.split("\n")
	while not lines.is_empty() and "\n".join(lines).length() > cap:
		lines.remove_at(lines.size() - 1)
	# Drop a heading left without items.
	var headings := [HEAD_KNOW, HEAD_ASK, HEAD_SHARE, "KEEP QUIET", HEAD_THREADS, HEAD_SETTLED, HEAD_DAYS]
	while not lines.is_empty() and (str(lines[-1]).strip_edges().is_empty() or str(lines[-1]) in headings):
		lines.remove_at(lines.size() - 1)
	return "\n".join(lines)


# --- Helpers ----------------------------------------------------------------------

static func _knows(st: Dictionary, pony: String, piece_id: String) -> bool:
	return ((st.get("knowledge", {}) as Dictionary).get(pony, {}) as Dictionary).has(piece_id)


## True when any trigger appears in `padded` (" lowercase words ") as whole words.
static func _matches(padded: String, triggers: Array) -> bool:
	for t in triggers:
		var word := _plain(str(t))
		if word.length() >= 3 and padded.contains(" " + word + " "):
			return true
	return false


## How many of `triggers` appear in `text` as whole words.
static func trigger_hits(text: String, triggers: Array) -> int:
	return hits_in_line(prepare_line(text), triggers)


## All pieces tested against one spoken line share the same whole-word boundaries.
static func prepare_line(text: String) -> String:
	return " " + _plain(text) + " "


static func hits_in_line(padded: String, triggers: Array, enough := 0) -> int:
	var n := 0
	for t in triggers:
		var word := _plain(str(t))
		if word.length() >= 3 and padded.contains(" " + word + " "):
			n += 1
			if n == enough:
				break
	return n


static func _recency(today: int, day: int) -> int:
	var age := maxi(0, today - day)
	return 9 if age == 0 else (6 if age <= 1 else (3 if age <= 3 else 0))


static func _short(text: String) -> String:
	var t := text.strip_edges().trim_suffix(".")
	return ("\"" + t.left(80) + ("...\"" if t.length() > 80 else "\""))


static func _join(names: Array) -> String:
	if names.size() <= 1:
		return "" if names.is_empty() else str(names[0])
	return ", ".join(names.slice(0, names.size() - 1)) + " and " + str(names[-1])


static func _plain(text: String) -> String:
	var out := ""
	for ch in text.to_lower():
		out += ch if ((ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "'") else " "
	return " ".join(out.split(" ", false))
