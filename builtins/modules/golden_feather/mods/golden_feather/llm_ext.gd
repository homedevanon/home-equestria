extends "res://world/ai/llm_client.gd"
## Golden Feather: the director's model client with one change, adapted from the Queen Chrysalis mod's changeling_llm.gd
## (with the author's permission). While Celestia is Golden Feather, her id never reaches a model: in every request the
## director sends (other ponies', groups, ambient chatter, contacts) it is the stand-in "golden_feather" instead, which
## the game names "Golden Feather", and in the reply the stand-in is her id again where the game reads ids (a line's
## speaker, a note's pony, a [tag], an exchange's ids), never in spoken words. Two exceptions: her own requests (she
## knows who she is), and the player's own words, which reach every model as he said them (kept_system, kept_messages).
## What a request carries of her past is written as she was at the time: the world's events from her Golden Feather
## times as Golden Feather, the rest of hers as Princess Celestia (presented); and where Anon asks after Celestia while
## she is Golden Feather, she is at Canterlot as far as anypony knows (_where). With the mod's node gone it is the game's
## client. It logs nothing of a request or a reply: the client holds the player's API key.

const GF_GROUP := "golden_feather_mod"
const GF_ID := "celestia"
const GF_NAME := "Princess Celestia"
const GF_SHOWN := "Golden Feather"
## mask.gd HERSELF: her own heard lines as Celestia while she is Golden Feather.
const GF_HERSELF := "princess celestia"
const GF_JSON_IDS := ["speaker_id", "listener_id", "actor_id", "target_id"]
const GF_WHERE := "- Where they really are now (beats any rumour you heard): "
const GF_TIME := "- Time: "
const GF_AWAY := "Princess Celestia: away at Canterlot Castle, as far as anypony knows"
## The player's own words, where the game writes them into a request (see the Chrysalis mod's notes on each).
const GF_HIS_HEARD := "\"speaker_id\":\"player\",\"text\":\"((?:[^\"\\\\]|\\\\.)*)\""
const GF_HIS_LINE := "(?m)(?:^|, )Anon(?: to [^:\"\\n]+)?: \"(.*)\"$"
const GF_HIS_PAST := "(?m)\\[Past heard_speech; speaker player to [^\\]\\n]*\\] (.*)$"
const GF_HIS_LETTER := "(?m)^- Anon's letter to you \\([^)\\n]*\\): \"(.*?)\"(?: You wrote back: \"[^\\n]*)?$"
const GF_HIS_NOTES := "^(?:\\[[^\\n]*\\]\\n)*"
const GF_TO_GROUP := "Respond to the player's latest words: "
const GF_GAME_CUES := ["[Observed situation", "[Observed physical event", "[Your situation", "[Current game purpose", "[Game state right now"]
## Stands for her id's word inside his words while a request is rewritten: a private-use character no text has.
const GF_KEPT := ""

var _gf_patterns := {}
## The request out now was masked with this pair, so its reply is unmasked as it comes back (_finish).
var _gf_masked_out: Array = []


func _complete(system: String, messages: Array, on_done: Callable, limits: Dictionary) -> bool:
	var mod: Node = get_tree().get_first_node_in_group(GF_GROUP) if is_inside_tree() else null
	if mod == null: return _gf_sent(super(system, messages, on_done, limits), [])
	var out := gf_rewritten(system, messages, limits, mod)
	return _gf_sent(super(str(out[0]), out[1] as Array, on_done, limits), out[2] as Array)


func _finish(reply: String, error: String, outcome: String) -> void:
	var pair := _gf_masked_out
	_gf_masked_out = []
	super(gf_unmasked(reply, pair) if not pair.is_empty() else reply, error, outcome)


func _gf_sent(started: bool, pair: Array) -> bool:
	if started: _gf_masked_out = pair
	return started


## A request as it goes to the model: [system text, messages (new dictionaries), the pair its reply is unmasked with].
func gf_rewritten(system: String, messages: Array, limits: Dictionary, mod: Node) -> Array:
	var events: Dictionary = mod.call("presented_events") if mod.has_method("presented_events") else {}
	var pair: Variant = mod.call("id_mask") if mod.has_method("id_mask") else []
	if not (pair is Array and (pair as Array).size() == 2): pair = []
	var director := get_parent()
	var keep := not GF_KEPT in system
	if keep:
		system = gf_kept_system(system)
		messages = gf_kept_messages(messages, str(director.get("_player_text")) if director != null and "_player_text" in director else "")
	var change: Callable
	if _gf_hers(director) or str(limits.get("purpose", "")).begins_with("golden_feather_"):
		change = func(text: String) -> String: return _gf_as_her(text)
	else:
		var masked_now := not (pair as Array).is_empty()
		change = func(text: String) -> String:
			var shown := gf_presented(text, events, masked_now)
			return _gf_where(shown, director) if masked_now else shown
	system = change.call(system)
	messages = _gf_each(messages, change)
	if (pair as Array).is_empty(): return [_gf_restored(system, keep), _gf_each(messages, _gf_restored.bind(keep)), []]
	var masker := func(text: String) -> String: return gf_masked(text, pair)
	return [_gf_restored(gf_masked(system, pair), keep), _gf_each(_gf_each(messages, masker), _gf_restored.bind(keep)), pair]


func gf_kept_system(text: String) -> String:
	if not GF_ID in text: return text
	for pattern: String in [GF_HIS_HEARD, GF_HIS_LINE, GF_HIS_PAST, GF_HIS_LETTER]: text = _gf_kept_in(text, _gf_regex(pattern))
	return text


## The messages with her id's word set aside inside the player's own words (this turn's line, and his lines in a
## pony's history after the game's notes). A cue of the game's own stays as it is.
func gf_kept_messages(messages: Array, said: String) -> Array:
	var out: Array = []
	for i in messages.size():
		var message: Variant = messages[i]
		var content: Variant = (message as Dictionary).get("content") if message is Dictionary else null
		if not content is String or str((message as Dictionary).get("role", "")) != "user" or not GF_ID in (content as String):
			out.append(message)
			continue
		var text := content as String
		var notes := _gf_regex(GF_HIS_NOTES).search(text)
		var from := notes.get_end() if notes != null else 0
		var to := text.length()
		if i < messages.size() - 1:
			if _gf_game_cue(text.substr(from)): from = -1
		elif said == "": from = -1
		elif text.begins_with(GF_TO_GROUP + said):
			from = GF_TO_GROUP.length()
			to = from + said.length()
		elif text.substr(from).begins_with(said): to = from + said.length()
		elif text.ends_with(said): from = text.length() - said.length()
		else: from = -1
		if from < 0:
			out.append(message)
			continue
		var copy := (message as Dictionary).duplicate()
		copy["content"] = text.substr(0, from) + _gf_kept(text.substr(from, to - from)) + text.substr(to)
		out.append(copy)
	return out


func _gf_game_cue(text: String) -> bool:
	for mark: String in GF_GAME_CUES:
		if text.begins_with(mark): return true
	return false


func _gf_kept_in(text: String, pattern: RegEx) -> String:
	var out := ""
	var at := 0
	for found: RegExMatch in pattern.search_all(text):
		var from := found.get_start(1)
		var to := found.get_end(1)
		if from < at or to <= from: continue
		out += text.substr(at, from - at) + _gf_kept(text.substr(from, to - from))
		at = to
	return out + text.substr(at) if at > 0 else text


func _gf_kept(words: String) -> String:
	return _gf_regex("\\b" + GF_ID + "\\b").sub(words, GF_KEPT, true) if GF_ID in words else words


func _gf_restored(text: String, keep: bool) -> String:
	return text.replace(GF_KEPT, GF_ID) if keep and GF_KEPT in text else text


func _gf_regex(source: String) -> RegEx:
	if not _gf_patterns.has(source): _gf_patterns[source] = RegEx.create_from_string(source)
	return _gf_patterns[source]


## Her own reply alone with Anon (the director is this client's parent): her own view.
func _gf_hers(director: Node) -> bool:
	if director == null or not ("_current" in director) or str(director.get("_current")) != GF_ID: return false
	var group: Variant = director.get("group") if "group" in director else null
	return not (group is Object and (group as Object).has_method("active") and bool((group as Object).call("active")))


## Past events with her in them ("[Past <kind>[; speaker <id> to <id>]; <provenance>; <event id>] <text>",
## world_context.gd context_for) written as she was: from her Golden Feather times, her id as the stand-in and her name
## as Golden Feather's; the rest, while she is Golden Feather now (`masked`), with her name, so the mask can't make them
## Golden Feather's. Spoken words stay as they were said.
func gf_presented(text: String, events: Dictionary, masked: bool) -> String:
	if not "[Past " in text or (events.is_empty() and not masked): return text
	var token := _gf_pattern(GF_ID)
	var lines := text.split("\n")
	for i in lines.size():
		var line := lines[i]
		var start := line.find("[Past ")
		var close := line.find("]", start)
		if start < 0 or close < 0: continue
		var header := line.substr(start + 6, close - start - 6)
		var event := header.get_slice(";", header.count(";")).strip_edges()
		var as_ := str(events.get(event, ""))
		var kind := header.get_slice(";", 0).strip_edges()
		if as_ != "" and kind not in ["say", "heard_speech", "golden_feather"] and line.find(GF_NAME, close) > close:
			line = line.substr(0, close) + line.substr(close).replace(GF_NAME, GF_SHOWN)
		if as_ != "" and kind in ["day", "gossip"] and line.substr(close + 1).begins_with(" Celestia "):
			line = line.substr(0, close + 2) + GF_SHOWN + line.substr(close + 2 + "Celestia".length())
		if token.search(line) != null:
			if as_ != "": line = token.sub(line, as_, true)
			elif masked: line = token.sub(line, GF_NAME, true)
		lines[i] = line
	return "\n".join(lines)


## Where they really are now, while she is Golden Feather: the game would place Celestia where Golden Feather stands.
## That entry goes, and where Anon's words name Celestia she is at Canterlot Castle, as far as anypony knows.
func _gf_where(text: String, director: Node) -> String:
	var said_text := str(director.get("_player_text")) if director != null and "_player_text" in director else ""
	var said := " " + _gf_regex("[^a-z0-9]+").sub(said_text.to_lower(), " ", true) + " "
	var named := said.contains(" celestia ")
	if not GF_WHERE in text and not named: return text
	var out := PackedStringArray()
	var placed := false
	for line: String in text.split("\n"):
		if not line.begins_with(GF_WHERE):
			out.append(line)
			continue
		var entries := Array(line.trim_prefix(GF_WHERE).trim_suffix(".").split("; ", false))
		var told := entries.any(func(entry: String) -> bool: return entry.begins_with(GF_NAME + ":"))
		entries = entries.filter(func(entry: String) -> bool: return not entry.begins_with(GF_NAME + ":"))
		if named or told: entries.append(GF_AWAY)
		placed = true
		if not entries.is_empty(): out.append(GF_WHERE + "; ".join(entries) + ".")
	if named and not placed:
		for i in out.size():
			if out[i].begins_with(GF_TIME):
				out.insert(i + 1, GF_WHERE + GF_AWAY + ".")
				break
	return "\n".join(out)


## Her own view: the stand-in, and HERSELF where a heard line has it as an id, are her id again.
func _gf_as_her(text: String) -> String:
	var stand_in := "golden_feather"
	if stand_in in text: text = _gf_pattern(stand_in).sub(text, GF_ID, true)
	if GF_HERSELF in text:
		for key: String in ["speaker_id", "listener_id"]:
			text = text.replace("\"%s\":\"%s\"" % [key, GF_HERSELF], "\"%s\":\"%s\"" % [key, GF_ID])
	return text


## `text` with her id (the whole token, never inside "princess celestia") as the stand-in.
func gf_masked(text: String, pair: Array) -> String:
	return _gf_pattern(str(pair[0])).sub(text, str(pair[1]), true)


static func _gf_each(messages: Array, change: Callable) -> Array:
	var out: Array = []
	for message: Variant in messages:
		if not message is Dictionary:
			out.append(message)
			continue
		var copy := (message as Dictionary).duplicate()
		var content: Variant = copy.get("content")
		if content is String: copy["content"] = change.call(content)
		elif content is Array:
			var parts: Array = []
			for part: Variant in content:
				if part is Dictionary and (part as Dictionary).get("text") is String:
					var piece := (part as Dictionary).duplicate()
					piece["text"] = change.call(str(piece["text"]))
					parts.append(piece)
				else: parts.append(part)
			copy["content"] = parts
		out.append(copy)
	return out


## The reply with the stand-in as her id again, only where the game reads ids: a line's speaker before its colon, a
## note's pony, inside [tags], and an exchange's ids written as JSON. Spoken words keep whatever the model wrote.
func gf_unmasked(reply: String, pair: Array) -> String:
	if reply.is_empty(): return reply
	var real := str(pair[0])
	var stand_in := str(pair[1])
	var lines := reply.split("\n")
	for i in lines.size(): lines[i] = _gf_line_unmasked(lines[i], real, stand_in)
	var out := "\n".join(lines)
	var notes := RegEx.create_from_string("(?mi)((?:^|<brain>|<story>)[ \\t]*(?:WANT|DONE)[ \\t]+)%s([ \\t]*:)" % _gf_escaped(stand_in))
	out = notes.sub(out, "$1" + real + "$2", true)
	var token := _gf_pattern(stand_in)
	var tags := RegEx.create_from_string("\\[[^\\[\\]]*\\]")
	var built := ""
	var at := 0
	for found: RegExMatch in tags.search_all(out):
		built += out.substr(at, found.get_start() - at) + token.sub(found.get_string(), real, true)
		at = found.get_end()
	out = built + out.substr(at)
	var ids := RegEx.create_from_string("(\"(?:%s)\"\\s*:\\s*\")%s\"" % ["|".join(GF_JSON_IDS), _gf_escaped(stand_in)])
	return ids.sub(out, "$1" + real + "\"", true)


func _gf_line_unmasked(line: String, real: String, stand_in: String) -> String:
	var body := line.strip_edges().trim_prefix("-").strip_edges()
	var colon := body.find(":")
	if colon <= 0: return line
	var lead := line.left(line.find(body)) if line.find(body) > 0 else ""
	var speaker := body.left(colon).strip_edges().to_lower().replace(" ", "_").trim_prefix("**").trim_suffix("**")
	return lead + real + body.substr(colon) if speaker == stand_in else line


## Her id, "celestia", is also the last word of HERSELF ("princess celestia"): her id's pattern passes over it.
func _gf_pattern(text: String) -> RegEx:
	if not _gf_patterns.has("id:" + text): _gf_patterns["id:" + text] = RegEx.create_from_string(("(?<!princess )" if text == GF_ID else "") + "\\b" + _gf_escaped(text) + "\\b")
	return _gf_patterns["id:" + text]


static func _gf_escaped(text: String) -> String:
	var out := ""
	for c in text:
		out += ("\\" + c) if c in ".^$*+?()[]{}|\\-" else c
	return out
