extends Node
## Story Summary v2: entry node.
##
## Added by the game's mod loader under /root/Mods/story_summary. It owns:
##   - player settings (settings.gd),
##   - the per-world saved state (Mods.state(STATE_ID)),
##   - world open/close tracking,
##   - live conversation tracking (chain_tracker.gd, stage 2),
##   - the journal rebuild scan (journal_scan.gd, stage 2),
##   - write-ups: conversations into events (ai.gd, events.gd, wrapup.gd, stage 3),
##   - the knowledge block in ponies' prompts (knowledge.gd via story_memory_ext.gd, stage 4),
##   - gossip: pieces spreading on outings and when said aloud (gossip.gd, stage 5),
##   - bedtime, the event icon and Luna (sleep_ext.gd, luna.gd, ui/*, stage 6),
##   - the chronicle: day notes, earlier summary, storylines (chronicle.gd, stage 7),
##   - logging and the data the Story Summary page shows.

signal changed

const GROUP := "story_summary_mod"
const MOD_ID := "story_summary"
## v1 stored its data under "story_summary"; v2 starts fresh under its own key.
const STATE_ID := "story_summary_v2"
const STATE_VERSION := 1
const VERSION := "2.0.0-dev7"
const SETTINGS := preload("res://mods/story_summary/settings.gd")
const TRACKER := preload("res://mods/story_summary/chain_tracker.gd")
const SCAN := preload("res://mods/story_summary/journal_scan.gd")
const JOURNAL := preload("res://mods/story_summary/journal.gd")
const CHAINS := preload("res://mods/story_summary/chains.gd")
const AI := preload("res://mods/story_summary/ai.gd")
const EVENTS := preload("res://mods/story_summary/events.gd")
const WRAPUP := preload("res://mods/story_summary/wrapup.gd")
const KNOWLEDGE := preload("res://mods/story_summary/knowledge.gd")
const GOSSIP := preload("res://mods/story_summary/gossip.gd")
const LUNA := preload("res://mods/story_summary/luna.gd")
const CHRONICLE := preload("res://mods/story_summary/chronicle.gd")
const ICON := preload("res://mods/story_summary/ui/event_icon.gd")
const REVIEW := preload("res://mods/story_summary/ui/review_window.gd")

## Top-level keys of the saved state and their empty values (see spec: Data model).
const STATE_SHAPE := {
	"chains": [],
	"events": [],
	"knowledge": {},
	"notes": {},
	"chronicle": {},
	"luna": {},
	"stats": {},
	"next_chain": 1,
	"next_event": 1,
}

var game: Node
var settings: RefCounted
var world_ready := false
var status := ""
var scanning := false
var tracker: Node
var ai: Node
var wrapup: Node
var gossip: Node
var luna: Node
var chronicle: Node
var icon: CanvasLayer
var _night_done := false


func _ready() -> void:
	add_to_group(GROUP)
	settings = SETTINGS.new()
	settings.load_from(_settings_path())
	settings.changed.connect(_on_setting_changed)
	tracker = TRACKER.new()
	tracker.name = "ChainTracker"
	tracker.set_process(false)
	add_child(tracker)
	# The pause menu pauses the whole tree. Write-ups (and their network
	# requests) keep running so the board updates while Settings is open;
	# conversation tracking stays paused with the game.
	ai = AI.new()
	ai.name = "Ai"
	ai.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ai)
	ai.setup(self)
	wrapup = WRAPUP.new()
	wrapup.name = "WrapUp"
	wrapup.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(wrapup)
	wrapup.setup(self, ai)
	wrapup.progress.connect(func () -> void: changed.emit())
	gossip = GOSSIP.new()
	gossip.name = "Gossip"
	add_child(gossip)
	luna = LUNA.new()
	luna.name = "Luna"
	add_child(luna)
	luna.setup(self)
	icon = ICON.new()
	icon.name = "EventIcon"
	add_child(icon)
	chronicle = CHRONICLE.new()
	chronicle.name = "Chronicle"
	add_child(chronicle)
	chronicle.setup(self)
	var mods := _mods()
	if mods == null:
		push_warning("[story_summary] /root/Mods not found; the mod stays idle.")
		status = "The game's mod system was not found."
		return
	mods.world_ready.connect(_on_world_ready)
	mods.world_closed.connect(_on_world_closed)
	status = "Load a world to start recording its story."
	print("[story_summary] %s loaded" % VERSION)
	# Switched on while a world is already running.
	if is_instance_valid(mods.get("game")):
		_on_world_ready.call_deferred(mods.get("game"))


func _exit_tree() -> void:
	if world_ready:
		_on_world_closed(game)


# --- World lifecycle -------------------------------------------------------

func _on_world_ready(world: Node) -> void:
	if not is_instance_valid(world) or (world_ready and world == game):
		return
	game = world
	world_ready = true
	scanning = false
	var st := state()
	if st.is_empty():
		status = "The world's saved context is not ready."
		push_warning("[story_summary] world ready, but its context state is unavailable")
	else:
		status = "Recording conversations."
		tracker.start(self)
		gossip.start(self)
		luna.start()
		wrapup.reset()
		_queue_unwritten(st)
	log_debug("world ready (%s)" % _world_id())
	changed.emit()


func _on_world_closed(world: Node) -> void:
	if game != null and world != game:
		return
	log_debug("world closed (%s)" % _world_id())
	tracker.stop()
	gossip.stop()
	luna.stop()
	wrapup.reset()
	ai.cancel()
	game = null
	world_ready = false
	scanning = false
	status = "Load a world to start recording its story."
	changed.emit()


## Hook for the tracker: a conversation closed. Live conversations are written
## up automatically; every one is, however short (merges keep the board tidy).
func on_chain_closed(chain: Dictionary) -> void:
	bump_stat("chains_closed")
	if str(chain.get("source", "")) == "live" and int(chain.get("event", 0)) == 0:
		wrapup.add_chain(int(chain.id))


## Hook for the write-up queue: an event was created, merged into or rewritten.
func on_event_written(event: Dictionary, how: String) -> void:
	if how == "new":
		bump_stat("events")
		if bool(setting("notify_icon")) and not _xr():
			icon.flash()
	status = "Event %s: %s" % ["written" if how == "new" else how, str(event.get("title", ""))]
	changed.emit()


## On load: live conversations that closed but were never written up (or were
## mid-write-up when the game closed) are queued again.
func _queue_unwritten(st: Dictionary) -> void:
	for chain: Dictionary in st.chains:
		if str(chain.get("source", "")) != "live" or int(chain.get("event", 0)) != 0:
			continue
		if chain.get("status") == "wrapping":
			chain.status = "closed"
		if chain.get("status") == "closed":
			wrapup.add_chain(int(chain.id))


# --- Prompt injection ----------------------------------------------------------

## Called by story_memory_ext.gd for every pony prompt. Returns the knowledge
## block to add after the game's own memory, or "".
## group: true in a group or ambient conversation (the game's skip_player_chat
## is false there).
func knowledge_block(pony: String, present: Array, cue: String, group: bool, budget: int) -> String:
	if not world_ready:
		return ""
	var st := state()
	if st.is_empty():
		return ""
	var result: Dictionary = KNOWLEDGE.build(self, st, pony, present, cue, group, _anon_in_conversation(group), budget)
	var text := str(result.get("text", ""))
	if pony == "luna" and luna.dream_active():
		var opening: String = luna.opening_block().left(1600)
		text = opening + ("\n\n" + text if not text.is_empty() else "")
	if not text.is_empty():
		bump_stat("blocks")
		log_debug("knowledge for %s (%d chars, pieces %s%s)" % [pony, text.length(), result.shown,
			(", notes " + str(result.notes)) if not (result.notes as Array).is_empty() else ""])
	return text


## Anon takes part in this conversation: always one-on-one with him; in a group,
## unless it is an ambient pony-to-pony chat.
func _anon_in_conversation(group: bool) -> bool:
	if not group:
		return true
	var director: Variant = game.get("director") if is_instance_valid(game) else null
	var g: Variant = director.get("group") if director is Node else null
	return g != null and not bool(g.get("ambient"))


# --- Bedtime ----------------------------------------------------------------------

## Called by sleep_ext.gd when Anon lies down in bed, before the wake-time
## picker. Coroutine: returns when the review window is closed.
func before_sleep() -> void:
	if not world_ready:
		return
	tracker.close_all("slept")
	var clock := get_node_or_null("/root/TimeOfDay")
	var bed := [int(clock.get("day")), float(clock.get("hours"))] if clock != null else [0, 22.0]
	luna.on_night(bed, [])
	_night_done = true
	if luna.needs_profile():
		wrapup.add_luna_profile()
	chronicle.queue_run()   # after today's write-ups in the queue
	if not _should_review():
		return
	var window: CanvasLayer = REVIEW.new()
	window.name = "StorySummaryReview"
	get_tree().root.add_child(window)
	window.open(self, _day())
	await window.finished
	var st := state()
	for event: Dictionary in st.get("events", []):
		if int(event.get("day", 0)) == _day():
			event.reviewed = true
	save_state()


## Called by sleep_ext.gd for every night (bed, nap, faint): Luna's dream clock
## learns the wake time; nights that skipped the bedtime steps still feed her ledger.
func on_pass_night(target: Array, _in_bed: bool, _luna_asked: bool) -> void:
	if not world_ready:
		return
	var clock := get_node_or_null("/root/TimeOfDay")
	var now := [int(clock.get("day")), float(clock.get("hours"))] if clock != null else [0, 22.0]
	if _night_done:
		luna.night = {"bed": luna.night.get("bed", now), "wake": target}
	else:
		luna.on_night(now, target)
	_night_done = false


func _should_review() -> bool:
	var mode := str(setting("review_window"))
	if mode == "off" or _xr():
		return false
	var st := state()
	var today: Array = (st.get("events", []) as Array).filter(func (e: Dictionary) -> bool: return int(e.get("day", 0)) == _day())
	if mode == "unreviewed":
		return today.any(func (e: Dictionary) -> bool: return not bool(e.get("reviewed", false)))
	return not today.is_empty() or wrapup.pending() > 0


func _xr() -> bool:
	return is_instance_valid(game) and bool(game.get("xr_active"))


## "Summarize now": queues a chronicle run if any pony has new events.
func summarize_now() -> void:
	if chronicle.queue_run():
		status = "Updating the chronicle..."
	else:
		status = "The chronicle is up to date."
	changed.emit()


## Data for the Chronicle tab.
func chronicle_info() -> Dictionary:
	var st := state()
	if st.is_empty():
		return {}
	var c: Dictionary = chronicle.chronicle(st)
	var ponies: Array = (c.ponies as Dictionary).keys()
	ponies.sort_custom(func (a: String, b: String) -> bool: return name_of(a) < name_of(b))
	return {"ponies": ponies, "records": c.ponies, "runs": int(c.get("runs", 0)), "last_run_day": int(c.get("last_run_day", 0)),
		"pending": chronicle.pending(st).size(), "town": chronicle.town_news(st)}


func settle_thread(pony: String, thread_id: int) -> void:
	chronicle.settle_thread(pony, thread_id)
	changed.emit()


func reopen_thread(pony: String, thread_id: int) -> void:
	chronicle.reopen_thread(pony, thread_id)
	changed.emit()


## Data for the Luna tab.
func luna_info() -> Dictionary:
	var st := state()
	if st.is_empty():
		return {}
	var record: Dictionary = luna.luna_state(st)
	var mine: Dictionary = (st.get("knowledge", {}) as Dictionary).get("luna", {})
	var dreamt := 0
	var raised := 0
	for piece_id: String in mine:
		if str((mine[piece_id] as Dictionary).get("level", "")) == "dreamt":
			dreamt += 1
			if bool((mine[piece_id] as Dictionary).get("mentioned", false)):
				raised += 1
	return {"profile": str(record.get("profile", "")), "profile_day": int(record.get("profile_day", 0)),
		"nights": (record.get("nights", []) as Array).duplicate(true), "opinion": (record.get("opinion", []) as Array).duplicate(true),
		"dreamt": dreamt, "raised": raised, "pending": bool(record.get("pending_profile", false)),
		"names": {}}


func set_luna_profile(text: String) -> void:
	var st := state()
	if st.is_empty():
		return
	luna.luna_state(st).profile = text.strip_edges().left(1500)
	save_state()
	changed.emit()


# --- Gossip ------------------------------------------------------------------------

## Called by the tracker for every line a pony says: pieces whose triggers she
## says aloud reach the ponies who heard her.
func on_spoken(speaker: String, text: String, heard: Array) -> void:
	if gossip.spoken(speaker, text, heard) > 0:
		save_state()


## Pieces that have spread beyond the ponies who were there, newest first:
## [{id, text, gist, title, day, secrecy, knowers: [{pony, name, level, from}]}].
func word_around_town() -> Array:
	var st := state()
	var out: Array = []
	for event: Dictionary in st.get("events", []):
		for piece: Dictionary in event.get("pieces", []):
			var knowers: Array = []
			var spread_day := 0
			var second_hand := false
			for pony: String in st.knowledge:
				var entry: Dictionary = (st.knowledge[pony] as Dictionary).get(str(piece.id), {})
				if entry.is_empty():
					continue
				var level := str(entry.get("level", ""))
				if level != "witnessed":
					second_hand = true
					spread_day = maxi(spread_day, int(entry.get("day", 0)))
				knowers.append({"pony": pony, "name": name_of(pony), "level": level, "from": name_of(str(entry.get("from", "")))})
			if not second_hand:
				continue
			knowers.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return str(a.level) > str(b.level))
			out.append({"id": str(piece.id), "text": str(piece.text), "gist": str(piece.get("gist", "")), "title": str(event.title),
				"day": int(event.get("day", 0)), "spread_day": spread_day, "secrecy": str(piece.get("secrecy", "")), "knowers": knowers})
	out.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return int(a.spread_day) > int(b.spread_day))
	return out


## Undoes the spread of a piece: everyone who only heard it second-hand forgets it.
func forget_spread(piece_id: String) -> void:
	var st := state()
	for pony: String in st.get("knowledge", {}):
		var mine: Dictionary = st.knowledge[pony]
		if mine.has(piece_id) and str((mine[piece_id] as Dictionary).get("level", "")) != "witnessed":
			mine.erase(piece_id)
	save_state()
	changed.emit()


# --- Write-up actions for the page --------------------------------------------

## Writes up the given conversations. One conversation is queued straight away;
## several form a batch (the page shows the cost warning before calling this).
func write_up(chain_ids: Array) -> void:
	var st := state()
	if st.is_empty() or chain_ids.is_empty():
		return
	for chain: Dictionary in st.chains:
		if int(chain.id) in chain_ids and chain.get("status") == "failed":
			chain.status = "closed"
			chain.erase("error")
	if chain_ids.size() == 1:
		wrapup.add_chain(int(chain_ids[0]), true)
	else:
		wrapup.start_batch(chain_ids)
	changed.emit()


func stop_write_up() -> void:
	wrapup.stop_batch()


func resummarize(event_id: int, instruction := "") -> void:
	wrapup.add_resummary(event_id, instruction)


func delete_event(event_id: int) -> void:
	var st := state()
	if st.is_empty():
		return
	EVENTS.delete(st, event_id)
	save_state()
	status = "Event deleted."
	changed.emit()


func edit_event(event_id: int, fields: Dictionary) -> void:
	var st := state()
	var event := EVENTS.find_event(st, event_id)
	if event.is_empty():
		return
	EVENTS.edit(st, event, fields)
	save_state()
	status = "Event saved."
	changed.emit()


## Unwritten conversations from the journal scan: all, or only the last
## `days` days among them. Oldest first.
func unwritten_rebuilt(days := 0) -> Array:
	var st := state()
	var list: Array = (st.get("chains", []) as Array).filter(func (c: Dictionary) -> bool:
		return str(c.get("source", "")) == "rebuilt" and int(c.get("event", 0)) == 0 and c.get("status") in ["closed", "failed"])
	if days > 0 and not list.is_empty():
		var last := 0
		for c: Dictionary in list:
			last = maxi(last, int(c.get("end_day", 0)))
		list = list.filter(func (c: Dictionary) -> bool: return int(c.get("end_day", 0)) > last - days)
	return list


## Figures for the cost warning: conversations, days, estimated tokens, model.
func cost_preview(chains: Array) -> Dictionary:
	var estimate: Dictionary = SCAN.estimate(chains)
	estimate["model"] = ai.model_label()
	estimate["not_ready"] = ai.not_ready_reason()
	return estimate


func event_knowers(piece_id: String) -> Dictionary:
	return EVENTS.knowers(state(), piece_id)


# --- Journal rebuild ---------------------------------------------------------

## Scans journal history from before the mod ran (no LLM). Coroutine.
func scan_history() -> Dictionary:
	if scanning or not world_ready:
		return {}
	var st := state()
	var journal_store := store()
	if st.is_empty() or journal_store == null or not st.has("history_through"):
		status = "The journal is not open yet; try again in a moment."
		changed.emit()
		return {}
	scanning = true
	status = "Scanning the journal..."
	changed.emit()
	var summary: Dictionary = await SCAN.scan(self, journal_store, st)
	scanning = false
	if summary.is_empty():
		status = "Scan stopped."
	else:
		status = "Found %d conversations over %d days." % [int(summary.chains), int(summary.days)]
		log_debug("journal scan: %s" % summary)
	changed.emit()
	return summary


# --- Saved state -----------------------------------------------------------

## The world's Story Summary state. Empty when no world is open.
## Missing keys are filled in, so older saves gain new fields without losing data.
func state() -> Dictionary:
	if not world_ready:
		return {}
	var mods := _mods()
	if mods == null or not mods.has_method("state"):
		return {}
	var st: Dictionary = mods.state(STATE_ID)
	if st.is_empty() and not _context_ready():
		return {}
	if not st.has("version"):
		st["version"] = STATE_VERSION
		st["created_day"] = _day()
		st["mod_version"] = VERSION
	for key: String in STATE_SHAPE:
		if st.has(key):
			continue
		var empty: Variant = STATE_SHAPE[key]
		if empty is Array:
			st[key] = (empty as Array).duplicate(true)
		elif empty is Dictionary:
			st[key] = (empty as Dictionary).duplicate(true)
		else:
			st[key] = empty
	return st


## Mark the world as changed so the game saves it with its next autosave.
func save_state() -> void:
	var mods := _mods()
	if mods != null and mods.has_method("save_changed"):
		mods.save_changed()


func bump_stat(key: String, amount := 1) -> void:
	var st := state()
	if st.is_empty():
		return
	var stats: Dictionary = st.stats
	stats[key] = int(stats.get(key, 0)) + amount


## The world's story journal store, or null while it is not open.
func store() -> Object:
	if not _context_ready():
		return null
	var story: Variant = game.world_context.get("story")
	if story == null or not story.has_method("is_open") or not story.is_open():
		return null
	var s: Variant = story.get("store")
	return s if s is Object else null


func name_of(id: String) -> String:
	if id == "player":
		return "Anon"
	if id.is_empty() or id == "none":
		return ""
	if _context_ready():
		var story: Variant = game.world_context.get("story")
		if story != null and story.has_method("name_of"):
			var name := str(story.name_of(id))
			if not name.is_empty():
				return name
	return " ".join(Array(id.split("_", false)).map(func (w: String) -> String: return w.capitalize()))


## Lowercase names a pony is called by: full name and first word ("pinkie pie",
## "pinkie"), plus her id with spaces. Used to spot lines that greet her by name.
func names_for(id: String) -> Array:
	var out: Array = []
	var full := name_of(id).to_lower().strip_edges()
	for n in [full, full.get_slice(" ", 0), id.replace("_", " "), id.get_slice("_", 0)]:
		var name := str(n).strip_edges()
		if name.length() >= 3 and not name in out and not name in ["the", "miss", "mister", "princess", "doctor", "mayor", "captain"]:
			out.append(name)
	return out


# --- Data for the Story Summary page ----------------------------------------

func panel_state() -> Dictionary:
	var st := state()
	var events: Array = st.get("events", [])
	var chains: Array = st.get("chains", [])
	var history := int(st.get("history_through", 0))
	return {
		"version": VERSION,
		"has_world": world_ready and not st.is_empty(),
		"status": status if not status.is_empty() else "Ready.",
		"events": events,
		"chains": chains,
		"event_count": events.size(),
		"chain_count": chains.size(),
		"open_count": chains.filter(func (c: Dictionary) -> bool: return c.get("status") == "open").size(),
		"history_lines": history,
		"rebuild": (st.get("rebuild", {}) as Dictionary).duplicate(),
		"scanning": scanning,
		"queue": wrapup.pending() if wrapup != null else 0,
		"queued_ids": wrapup.queued_chain_ids() if wrapup != null else [],
		"writing": wrapup.current.duplicate() if wrapup != null else {},
		"batch": wrapup.batch.duplicate() if wrapup != null else {},
		"write_error": wrapup.last_error if wrapup != null else "",
		"ai_ready": ai.not_ready_reason() if ai != null else "",
		"stats": (st.get("stats", {}) as Dictionary).duplicate(),
		"day": _day(),
	}


## Transcript lines of a chain for the board: [{time, who, to, text, heard}].
func transcript(chain_id: int) -> Array:
	var st := state()
	var chain := {}
	for c: Dictionary in st.get("chains", []):
		if int(c.id) == chain_id:
			chain = c
			break
	if chain.is_empty():
		return []
	var s := store()
	var rows := JOURNAL.rows_by_ids(s, chain.lines)
	if rows.is_empty():
		return []
	var heard := JOURNAL.witnesses(s, int(rows[0].id), int(rows[-1].id))
	var out: Array = []
	for row: Dictionary in rows:
		var minute := int(row.get("minute", 0))
		out.append({
			"time": "%02d:%02d" % [int(minute / 60) % 24, minute % 60],
			"who": name_of(str(row.get("speaker", ""))),
			"to": name_of(str(row.get("listener", ""))),
			"text": str(row.get("text", "")),
			"heard": (heard.get(int(row.id), []) as Array).map(func (id: Variant) -> String: return name_of(str(id))),
		})
	return out


# --- Helpers ---------------------------------------------------------------

func log_debug(message: String) -> void:
	if settings != null and bool(settings.get_value("debug")):
		print("[story_summary] " + message)


func setting(key: String) -> Variant:
	return settings.get_value(key) if settings != null else SETTINGS.DEFAULTS.get(key)


func _on_setting_changed(key: String) -> void:
	log_debug("setting changed: %s = %s" % [key, str(settings.get_value(key)) if not key.is_empty() else "(reset)"])
	changed.emit()


func _mods() -> Node:
	return get_node_or_null("/root/Mods")


func _context_ready() -> bool:
	return is_instance_valid(game) and game.get("world_context") != null


func _world_id() -> String:
	if not _context_ready():
		return ""
	return str(game.world_context.get("world_id"))


## In-game day, 1-based as shown to the player.
func _day() -> int:
	var clock := get_node_or_null("/root/TimeOfDay")
	return int(clock.get("day")) + 1 if clock != null else 0


func _settings_path() -> String:
	var mods := _mods()
	if mods != null and mods.has_method("data_folder"):
		return str(mods.data_folder(MOD_ID)).path_join("settings.cfg")
	return "user://story_summary_settings.cfg"
