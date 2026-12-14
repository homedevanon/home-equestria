extends "res://world/ai/memory/story_memory.gd"
## Golden Feather: the story journal's prompt text with one change, adapted from the Queen Chrysalis mod's
## changeling_story.gd (with the author's permission). Every line she is in reads as she was when it was written: from
## her Golden Feather times, to a pony who doesn't know her secret its speaker, listener and witness are "Golden
## Feather", to one who knows "Golden Feather (Princess Celestia in disguise)", to her own view "You (as Golden
## Feather)"; as herself, "Princess Celestia", never the form she wears now (the game names a pony by her director
## profile, which is Golden Feather's while she wears it). The journal itself (story.db) is never changed. Which lines
## were hers as Golden Feather is the mod's own record (mask.gd spans).

const GF_GROUP := "golden_feather_mod"
const GF_OWNER := "golden_feather"
const GF_ID := "celestia"
const GF_NAME := "Princess Celestia"
const GF_STAND_IN := "golden_feather"
const GF_SHOWN := "Golden Feather"
const GF_KNOWN := "Golden Feather (Princess Celestia in disguise)"
## Pseudo-ids for a line of her Golden Feather times: as she saw it, and as a pony who knows saw it.
const GF_SELF := "~gf-self~"
const GF_TO_SELF := "~gf-to-self~"
const GF_SEEN := "~gf-known~"

var _gf_warned := false
## While true, her id is named as herself (a line of hers as Celestia; a summary request).
var _gf_herself := false
var _gf_token: RegEx


func name_of(id: String) -> String:
	if _gf_here():
		if id == GF_ID and _gf_herself: return GF_NAME
		if id == GF_STAND_IN: return GF_SHOWN
		if id == GF_SEEN: return GF_KNOWN
		if id == GF_SELF: return "You (as %s)" % GF_SHOWN
		if id == GF_TO_SELF: return "you (as %s)" % GF_SHOWN
	return super(id)


func line_text(row: Dictionary, pony: String, with_day := false) -> String:
	if not _gf_here() or not _gf_has_her(row): return super(row, pony, with_day)
	var copy := row.duplicate()
	var said := str(row.get("kind", "")) == "say"
	if not gf_line_golden(row):
		# As herself: her own view is the game's; to anypony else she is Princess Celestia, whatever she wears now.
		if pony == GF_ID: return super(row, pony, with_day)
		if not said: copy["text"] = _gf_her().sub(str(copy.get("text", "")), GF_NAME, true)
		var was := _gf_herself
		_gf_herself = true
		var text := super(copy, pony, with_day)
		_gf_herself = was
		return text
	var as_ := GF_SELF if pony == GF_ID else (GF_SEEN if _gf_knows(pony) else GF_STAND_IN)
	if str(row.get("speaker", "")) == GF_ID: copy["speaker"] = as_
	if str(row.get("listener", "")) == GF_ID: copy["listener"] = GF_TO_SELF if pony == GF_ID else as_
	if pony != GF_ID and not said: copy["text"] = _gf_shape_text(str(copy.get("text", "")), str(row.get("kind", "")))
	return super(copy, pony, with_day)


func summary_request(max_chars := SUMMARY_BATCH_CHARS) -> Dictionary:
	if not _gf_here(): return super(max_chars)
	var was := _gf_herself
	_gf_herself = true
	var request: Dictionary = super(max_chars)
	_gf_herself = was
	return request


func apply_summary(text: String, through: int, request: Dictionary = {}, complete := true) -> int:
	if not _gf_here(): return super(text, through, request, complete)
	var was := _gf_herself
	_gf_herself = true
	var stored: int = super(text, through, request, complete)
	_gf_herself = was
	return stored


## The summaries' rows: her place in a line from her Golden Feather times goes to the stand-in, so the batch reads
## "Golden Feather", and she is left out of its witnesses (her own diary would have them under that name; she still
## has them as hers in what she heard and her memories). A line only she witnessed stays as the game has it.
func _story_rows(after: int, limit := 4000) -> Array:
	var rows: Array = super(after, limit)
	if not _gf_here() or _gf_spans().is_empty(): return rows
	for row: Variant in rows:
		if not row is Dictionary: continue
		var line := row as Dictionary
		if not (line.has("speaker") and line.has("listener") and line.get("witness_list") is Array and line.get("fresh") is Array and line.has("story")):
			if not _gf_warned:
				_gf_warned = true
				push_warning("[golden_feather] the story journal's rows aren't as this mod knows them: Golden Feather's lines go to the summaries as the game has them")
			return rows
		var witnesses: Array = line.witness_list
		if not (_gf_has_her(line) or GF_ID in witnesses) or not gf_line_golden(line): continue
		if witnesses.filter(func(who: Variant) -> bool: return str(who) != "player") == [GF_ID]: continue
		if str(line.speaker) == GF_ID: line["speaker"] = GF_STAND_IN
		if str(line.listener) == GF_ID: line["listener"] = GF_STAND_IN
		line["witness_list"] = witnesses.filter(func(who: Variant) -> bool: return str(who) != GF_ID)
		line["fresh"] = (line.fresh as Array).filter(func(who: Variant) -> bool: return str(who) != GF_ID)
		if (line.fresh as Array).is_empty(): line["story"] = ""
		elif str(line.get("kind", "")) != "say": line["story"] = _gf_shape_text(str(line.story), str(line.get("kind", "")))
	return rows


## The town's talk leaves her out while she is Golden Feather (where she is, and what she did).
func town_note(tree: SceneTree, present: Array) -> String:
	if not _gf_here() or GF_ID in present or not _gf_disguised(): return super(tree, present)
	return super(tree, present + [GF_ID])


## A line's text from her Golden Feather times: her id as "Golden Feather" (prose, never the stand-in id), and a line
## built from her name (a day step's, town talk she passed on) with Golden Feather's.
func _gf_shape_text(text: String, kind: String) -> String:
	text = _gf_her().sub(text, GF_SHOWN, true)
	if kind in ["day", "gossip"]:
		for name: String in [GF_NAME, "Celestia"]:
			if text.begins_with(name + " "): return GF_SHOWN + text.substr(name.length())
	return text


## She is in the line: its speaker or listener, or named by id in its text.
func _gf_has_her(row: Dictionary) -> bool:
	if str(row.get("speaker", "")) == GF_ID or str(row.get("listener", "")) == GF_ID: return true
	return str(row.get("kind", "")) != "say" and _gf_her().search(str(row.get("text", ""))) != null


## Whether a journal line (by its id) was written while she was Golden Feather.
func gf_line_golden(row: Dictionary) -> bool:
	var id := int(row.get("id", -1))
	for span: Variant in _gf_spans():
		if not span is Array or (span as Array).size() != 2: continue
		if id >= int(span[0]) and (int(span[1]) < 0 or id <= int(span[1])): return true
	return false


func _gf_her() -> RegEx:
	if _gf_token == null: _gf_token = RegEx.create_from_string("(?<!princess )\\b" + GF_ID + "\\b")
	return _gf_token


func _gf_state() -> Dictionary:
	return Mods.state(GF_OWNER)


func _gf_spans() -> Array:
	var presented: Variant = _gf_state().get("presented")
	var spans: Variant = (presented as Dictionary).get("spans") if presented is Dictionary else null
	return spans if spans is Array else []


func _gf_knows(pony: String) -> bool:
	var knowers: Variant = _gf_state().get("knowers")
	return knowers is Dictionary and (knowers as Dictionary).has(pony)


func _gf_disguised() -> bool:
	return bool(_gf_state().get("disguised", false))


## The mod is running (with its node gone, this is the game's own text).
func _gf_here() -> bool:
	var loop := Engine.get_main_loop() as SceneTree
	return loop != null and loop.get_first_node_in_group(GF_GROUP) != null
