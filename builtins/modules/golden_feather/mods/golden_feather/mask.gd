extends Node
## Golden Feather: what the models see of her, adapted from the Queen Chrysalis mod's changeling_mask.gd (with the
## author's permission). The game knows Golden Feather by Celestia's id: without this, every pony near her has
## "celestia" in its prompt beside the name Golden Feather, and afterwards every line of hers is named after whichever
## form she wears now. One character underneath (the director, the bonds, the histories and the journal keep her id);
## what the models see is as she was at the time.
## - While she is Golden Feather, her id reaches the models as STAND_IN (llm_ext.gd), whose name the game makes
##   "Golden Feather" by itself (director_prompts.gd _name capitalises an id it doesn't know).
## - The record (Mods.state("golden_feather").presented, in the world's save): the story journal's lines from each time
##   she was Golden Feather (spans: [first line id, last line id or -1 while she is]), and the world's events she was in
##   then (events: event id -> true; only those the world still keeps). From it:
##   - every pony's heard lines read as she was: Golden Feather's under STAND_IN, and while she is Golden Feather now,
##     her lines as Celestia under HERSELF (_seal: only speaker_id and listener_id; the event's id stays);
##   - the journal's lines are written into prompts and summaries as she was (story_ext.gd);
##   - the world's events, where the story journal isn't open, are written into requests as she was (llm_ext.gd).
## - A deed of Anon's against her while she is Golden Feather is talked of by the town as done to Golden Feather.

const ID := "celestia"
const STAND_IN := "golden_feather"
const NAME := "Golden Feather"
## Her own heard lines as Celestia while she is Golden Feather: the director names it "Princess Celestia", and the
## mask (llm_ext.gd: her id's whole token, not after "princess ") leaves it alone.
const HERSELF := "princess celestia"
const OWNER := "golden_feather"
const CHECK_SECONDS := 1.0
const EVENTS_SLACK := 512

var mod: Node
var _context: Node
var _tick := 0.0
var _events := {}
var _events_from := -1
var _version := 0
var _seal_waiting := false
var _sealed_mark := 0
var seals := 0
var _impressions: Object
var _seen_deed: Variant = null


## A world opened: she is herself in it until she takes the form again, so a span a save left open is closed where the
## journal stands, and the record keeps only the events the world still has.
func world_ready() -> void:
	_follow()
	_close_span()
	_prune_events()
	_version += 1


## Her form changed (main.gd): the span closed or opened, and the heard lines sealed as she was.
func changed(golden: bool) -> void:
	_close_span()
	_seen_deed = _last_deed()
	if golden: _open_span()
	_version += 1
	Mods.save_changed()
	_seal()


## [her id, the stand-in] while she is Golden Feather, else [].
func pair() -> Array:
	return [ID, STAND_IN] if bool(mod.get("disguised")) else []


## The world's events from her Golden Feather times: event id -> the stand-in.
func presented_events() -> Dictionary:
	if _version == _events_from: return _events
	var out := {}
	for id: String in _part("events"): out[id] = STAND_IN
	_events = out
	_events_from = _version
	return out


func _process(delta: float) -> void:
	_tick += delta
	if _tick < CHECK_SECONDS: return
	_tick = 0.0
	var game: Node = mod.get("game")
	if not is_instance_valid(game): return
	_follow()
	var director: Node = game.get("director") as Node
	if director != null and not (presented_events().is_empty() and pair().is_empty()) and _lists_mark(director) != _sealed_mark: _seal_soon()


## The world's context followed: its events and reopening, and Anon's deeds (at once when a world opens, then on each
## check in case the game replaces it).
func _follow() -> void:
	var game: Node = mod.get("game")
	var context: Node = game.get("world_context") as Node if is_instance_valid(game) else null
	if context != _context:
		if is_instance_valid(_context):
			if _context.is_connected("event_recorded", _on_event): _context.disconnect("event_recorded", _on_event)
			if _context.is_connected("reopened", _on_reopened): _context.disconnect("reopened", _on_reopened)
		_context = context
		_version += 1
		if is_instance_valid(_context):
			if _context.has_signal("event_recorded"): _context.connect("event_recorded", _on_event)
			if _context.has_signal("reopened"): _context.connect("reopened", _on_reopened)
	_watch_impressions(context)


func _watch_impressions(context: Node) -> void:
	var impressions: Variant = context.get("impressions") if is_instance_valid(context) else null
	if not impressions is Object or not is_instance_valid(impressions): impressions = null
	if impressions == _impressions: return
	if is_instance_valid(_impressions) and _impressions.has_signal("changed") and _impressions.is_connected("changed", _on_impressions):
		_impressions.disconnect("changed", _on_impressions)
	_impressions = impressions
	_seen_deed = _last_deed()
	if _impressions != null and _impressions.has_signal("changed"): _impressions.connect("changed", _on_impressions)


## A new deed of Anon's against her while she is Golden Feather: the town saw him do it to Golden Feather.
func _on_impressions(_id: Variant = null) -> void:
	var deed: Variant = _last_deed()
	if deed == null or is_same(deed, _seen_deed): return
	_seen_deed = deed
	if pair().is_empty(): return
	var row := deed as Dictionary
	if str(row.get("victim", "")) != ID or not _impressions.has_method("deed_text"): return
	var as_herself := str(_impressions.call("deed_text", str(row.get("kind", "")), ID))
	if str(row.get("text", "")) != as_herself: return
	var renamed := as_herself
	for name: String in ["Princess Celestia", "Celestia"]: renamed = renamed.replace(name, NAME)
	if renamed == as_herself: return
	row["text"] = renamed
	if _impressions.has_method("_save"): _impressions.call("_save")


func _last_deed() -> Variant:
	if not is_instance_valid(_impressions): return null
	var notoriety: Variant = _impressions.get("notoriety")
	var deeds: Variant = (notoriety as Dictionary).get("deeds") if notoriety is Dictionary else null
	return (deeds as Array).back() if deeds is Array and not (deeds as Array).is_empty() and (deeds as Array).back() is Dictionary else null


## An event recorded while she is Golden Feather, with her in it: kept by its id. The heard lines are sealed after
## (deferred: director_group.gd gives a heard line its event's id once this returns).
func _on_event(event: Dictionary) -> void:
	if not pair().is_empty() and str(event.get("kind", "")) != OWNER:
		if ID in (event.get("subjects", []) as Array) or ID in (event.get("witnesses", []) as Array):
			var events := _part("events")
			events[str(event.get("id", ""))] = true
			_version += 1
			if events.size() > _events_kept() + EVENTS_SLACK: _prune_events()
	if not pair().is_empty() or not presented_events().is_empty(): _seal_soon()


func _on_reopened(_world_id: String) -> void:
	_version += 1
	_seen_deed = _last_deed()
	_seal_soon()


func _seal_soon() -> void:
	if _seal_waiting: return
	_seal_waiting = true
	_seal_now.call_deferred()


func _seal_now() -> void:
	_seal_waiting = false
	_seal()


## The director's lists by their ends: who is registered, and each one's length and newest line.
func _lists_mark(director: Node) -> int:
	var characters: Variant = director.get("characters")
	if not characters is Dictionary: return 0
	var ends: Array = []
	for who: Variant in (characters as Dictionary):
		ends.append(who)
		var entry: Variant = (characters as Dictionary)[who]
		var heard: Variant = (entry as Dictionary).get("heard") if entry is Dictionary else null
		if not heard is Array or (heard as Array).is_empty(): continue
		ends.append((heard as Array).size())
		var last: Variant = (heard as Array).back()
		if last is Dictionary: ends.append("%s|%s|%s" % [str((last as Dictionary).get("id", "")), str((last as Dictionary).get("speaker_id", "")), str((last as Dictionary).get("listener_id", ""))])
	return ends.hash()


## Every pony's heard lines (and the streamed-out ponies' kept ones) as she was: Golden Feather's under the stand-in,
## and while she is Golden Feather now, her lines as Celestia under HERSELF. As copies.
func _seal() -> void:
	var events := presented_events()
	var masked := not pair().is_empty()
	if events.is_empty() and not masked: return
	var game: Node = mod.get("game")
	var director: Node = game.get("director") as Node if is_instance_valid(game) else null
	if director == null: return
	seals += 1
	var lists: Array = []
	var characters: Dictionary = director.get("characters")
	for who: String in characters:
		if (characters[who] as Dictionary).get("heard") is Array: lists.append(characters[who].heard)
	var kept: Variant = director.get("_resident_histories")
	if kept is Dictionary:
		for who: String in kept:
			if (kept as Dictionary)[who] is Dictionary and ((kept as Dictionary)[who] as Dictionary).get("heard") is Array: lists.append(kept[who].heard)
	for heard: Array in lists:
		for i in heard.size():
			var line: Variant = heard[i]
			if not line is Dictionary: continue
			if str((line as Dictionary).get("speaker_id", "")) != ID and str((line as Dictionary).get("listener_id", "")) != ID: continue
			var as_: String = events.get(str((line as Dictionary).get("id", "")), "")
			if as_ == "":
				if not masked: continue
				as_ = HERSELF
			var copy := (line as Dictionary).duplicate()
			if str(copy.get("speaker_id", "")) == ID: copy["speaker_id"] = as_
			if str(copy.get("listener_id", "")) == ID: copy["listener_id"] = as_
			heard[i] = copy
	_sealed_mark = _lists_mark(director)


## {spans: [[first story journal line id, last (or -1 while she is Golden Feather)], ...], events: {event id: true}}.
func _record() -> Dictionary:
	var state := Mods.state(OWNER)
	if not state.get("presented") is Dictionary: state["presented"] = {"spans": [], "events": {}}
	var presented: Dictionary = state["presented"]
	if not presented.get("events") is Dictionary: presented["events"] = {}
	if not presented.get("spans") is Array: presented["spans"] = []
	return presented


func _part(key: String) -> Dictionary:
	return _record()[key]


func spans() -> Array:
	return _record()["spans"]


func _store() -> Object:
	var game: Node = mod.get("game")
	var context: Node = game.get("world_context") as Node if is_instance_valid(game) else null
	var story: Variant = context.get("story") if context != null else null
	if not (story is Object and (story as Object).has_method("is_open")) or not bool((story as Object).call("is_open")): return null
	var store: Variant = (story as Object).get("store")
	return store if store is Object and (store as Object).has_method("last_line_id") else null


func _open_span() -> void:
	var store := _store()
	if store == null: return
	spans().append([int(store.call("last_line_id")) + 1, -1])


## The open span (if any) closed at the journal's last line; a span that never had a line goes.
func _close_span() -> void:
	var all := spans()
	if all.is_empty(): return
	var store := _store()
	var last := int(store.call("last_line_id")) if store != null else -1
	for span: Variant in all:
		if span is Array and (span as Array).size() == 2 and int(span[1]) < 0: span[1] = last
	var kept := all.filter(func(span: Variant) -> bool: return span is Array and (span as Array).size() == 2 and int(span[1]) >= int(span[0]))
	if kept.size() != all.size():
		all.clear()
		all.append_array(kept)


func _prune_events() -> void:
	var events := _part("events")
	if events.is_empty(): return
	var game: Node = mod.get("game")
	var context: Node = _context if is_instance_valid(_context) else (game.get("world_context") as Node if is_instance_valid(game) else null)
	var state: Variant = context.get("state") if context != null else null
	var all: Variant = (state as Dictionary).get("events") if state is Dictionary else null
	if not all is Array: return
	var have := {}
	for event: Variant in all:
		if event is Dictionary: have[str((event as Dictionary).get("id", ""))] = true
	var before := events.size()
	for id: String in events.keys():
		if not have.has(id): events.erase(id)
	if events.size() != before: _version += 1


func _events_kept() -> int:
	var most: Variant = _context.get("MAX_EVENTS") if is_instance_valid(_context) else null
	return int(most) if most != null else 4096
