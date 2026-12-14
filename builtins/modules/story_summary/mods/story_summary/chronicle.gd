extends Node
## The chronicle (spec: Chronicle and multi-day summaries).
##
## Per pony: a short note for each of her last few days, one rolling "earlier"
## summary that older days fold into, and her open storylines (promises, plans,
## conflicts, secrets to keep), each open or settled. Built from event
## summaries, not raw journal lines, by one LLM call per batch of ponies.
##
## Runs in a lull (nobody talking, no write-ups waiting, no new journal line for
## lull_wait_s, and enough new material), at bedtime, or on "Summarize now".
##
## State: st.chronicle = {ponies: {id: {days: {"5": text}, earlier, threads: [...],
##   seen: {event_id: version}}}, runs, last_run_day}

const EVENTS := preload("res://mods/story_summary/events.gd")
const CHAINS := preload("res://mods/story_summary/chains.gd")

const BATCH_PONIES := 8
const OUTPUT_TOKENS := 1600
const MAX_OPEN_THREADS := 6
const SETTLED_KEEP := 10

const SYSTEM := """You keep the multi-day memory of ponies in a pony life game where the player is called Anon. For each pony listed, update her own memory from the new events she took part in or overheard. A pony only knows what is listed under her name; never move knowledge between ponies.

For each pony write exactly:
PONY <pony_id>
DAY <n>: <40 to 80 words on what happened to her that day worth remembering, third person, past tense; if the day already has text, rewrite it to include the new events>
(one DAY line for each day that has new events)
EARLIER: <at most 150 words>  (only when the pony's block asks you to fold days into EARLIER: merge those days into the earlier summary)
THREAD open: <one line: an unfinished storyline she is part of, such as a promise, a plan, a conflict or a secret she keeps>
THREAD settled <thread id>: <a few words on how it was settled>

Rules:
- Use only what is given. Keep exact names, places, promises and firsts; drop trivia and running jokes.
- Do not repeat a thread that is already open. Settle a thread only when the events show it was done, dropped or resolved.
- No commentary, headings or bullet points outside this format."""

var mod: Node
var _quiet := 0.0
var _last_cursor := -1
var _poll := 0.0


func setup(main: Node) -> void:
	mod = main


func chronicle(st: Dictionary) -> Dictionary:
	if not st.get("chronicle") is Dictionary or not (st.chronicle as Dictionary).has("ponies"):
		st.chronicle = {"ponies": {}, "runs": 0, "last_run_day": 0}
	return st.chronicle


func pony_record(st: Dictionary, pony: String) -> Dictionary:
	var ponies: Dictionary = chronicle(st).ponies
	if not ponies.has(pony):
		ponies[pony] = {"days": {}, "earlier": "", "threads": [], "seen": {}, "next_thread": 1}
	return ponies[pony]


# --- What needs doing --------------------------------------------------------------

## Ponies with events (by version) not yet in their chronicle: {pony: [event, ...]}.
func pending(st: Dictionary) -> Dictionary:
	var out := {}
	for event: Dictionary in st.get("events", []):
		var ponies: Array = []
		for p in (event.get("members", []) as Array) + (event.get("witnesses", []) as Array):
			if not str(p) in ponies and not str(p) in ["", "player", "none"]:
				ponies.append(str(p))
		for pony: String in ponies:
			var seen: Dictionary = pony_record(st, pony).seen
			if int(seen.get(str(event.id), 0)) != int(event.get("version", 1)):
				if not out.has(pony):
					out[pony] = []
				(out[pony] as Array).append(event)
	return out


## Enough new material for a lull run: lull_min_events new events, or one
## with an important (weight 3) piece.
func worth_running(st: Dictionary) -> bool:
	var events := {}
	var important := false
	var todo := pending(st)
	for pony: String in todo:
		for event: Dictionary in todo[pony]:
			events[int(event.id)] = true
			for piece: Dictionary in event.get("pieces", []):
				if int(piece.get("weight", 1)) >= 3:
					important = true
	return events.size() >= int(mod.setting("lull_min_events")) or (important and not events.is_empty())


# --- Lull trigger -----------------------------------------------------------------

func _process(delta: float) -> void:
	if mod == null or not mod.world_ready:
		return
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = 1.0
	var st: Dictionary = mod.state()
	if st.is_empty():
		return
	var cursor := int(st.get("cursor", 0))
	if cursor != _last_cursor or not _calm():
		_last_cursor = cursor
		_quiet = 0.0
		return
	_quiet += 1.0
	if _quiet < float(mod.setting("lull_wait_s")):
		return
	_quiet = 0.0
	if worth_running(st):
		mod.log_debug("chronicle: quiet moment, updating")
		queue_run()


## Nobody is talking, no group chat runs, and no write-ups are waiting.
func _calm() -> bool:
	if mod.wrapup.pending() > 0:
		return false
	var game: Node = mod.get("game")
	var director: Variant = game.get("director") if is_instance_valid(game) else null
	if director is Node:
		if str(director.get("state")) != "idle":
			return false
		var speech: Variant = director.get("speech")
		if speech != null and str(speech.get("state")) == "hearing":
			return false
		var group: Variant = director.get("group")
		if group != null and group.has_method("active") and bool(group.active()):
			return false
	return true


## Queues a chronicle run (one batch; more batches follow while ponies remain).
func queue_run() -> bool:
	var st: Dictionary = mod.state()
	if st.is_empty() or pending(st).is_empty():
		return false
	mod.wrapup.add_chronicle()
	return true


# --- Request ------------------------------------------------------------------------

## Builds one batch. Returns {system, user, ponies, events: {pony: {id: version}}}.
func build_request() -> Dictionary:
	var st: Dictionary = mod.state()
	var todo := pending(st)
	var ponies: Array = todo.keys()
	ponies.sort_custom(func (a: String, b: String) -> bool: return (todo[a] as Array).size() > (todo[b] as Array).size())
	ponies = ponies.slice(0, BATCH_PONIES)
	var keep := int(mod.setting("days_detailed"))
	var blocks: PackedStringArray = []
	var versions := {}
	for pony: String in ponies:
		var rec := pony_record(st, pony)
		var events: Array = todo[pony]
		events.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return int(a.id) < int(b.id))
		var days := {}
		versions[pony] = {}
		for event: Dictionary in events:
			days[int(event.get("day", 0))] = true
			versions[pony][str(event.id)] = int(event.get("version", 1))
		var lines: PackedStringArray = ["PONY %s (%s)" % [pony, mod.name_of(pony)]]
		for day in _sorted_keys(days):
			var old := str((rec.days as Dictionary).get(str(day), ""))
			lines.append("DAY %d SO FAR: %s" % [day, old if not old.is_empty() else "(nothing yet)"])
		var fold := _days_to_fold(rec, days, keep)
		if not fold.is_empty():
			lines.append("FOLD INTO EARLIER (these days drop out of the detailed window):")
			for day in fold:
				lines.append("  day %d: %s" % [day, str((rec.days as Dictionary).get(str(day), ""))])
			lines.append("EARLIER SO FAR: " + (str(rec.earlier) if not str(rec.earlier).is_empty() else "(nothing yet)"))
		var open := (rec.threads as Array).filter(func (t: Dictionary) -> bool: return t.status == "open")
		if not open.is_empty():
			lines.append("OPEN THREADS:")
			for t: Dictionary in open:
				lines.append("  t%d: %s (since day %d)" % [int(t.id), t.text, int(t.day)])
		lines.append("NEW EVENTS SHE TOOK PART IN OR OVERHEARD:")
		for event: Dictionary in events:
			var role := "took part" if pony in (event.get("members", []) as Array) else "overheard"
			lines.append("  day %d (%s): %s. %s" % [int(event.get("day", 0)), role, str(event.title), str(event.summary)])
		blocks.append("\n".join(lines))
	var user := "TODAY: Day %d.\n\n%s\n" % [int(mod.call("_day")), "\n\n".join(blocks)]
	return {"system": SYSTEM, "user": user, "ponies": ponies, "versions": versions}


func _days_to_fold(rec: Dictionary, new_days: Dictionary, keep: int) -> Array:
	var all := {}
	for d in (rec.days as Dictionary).keys():
		all[int(d)] = true
	for d in new_days.keys():
		all[int(d)] = true
	var sorted := _sorted_keys(all)
	if sorted.size() <= keep:
		return []
	return sorted.slice(0, sorted.size() - keep).filter(func (d: int) -> bool: return (rec.days as Dictionary).has(str(d)))


# --- Reply ------------------------------------------------------------------------------

## Applies the model's reply. Returns the number of ponies updated.
func apply(text: String, request: Dictionary, usage: Dictionary) -> int:
	var st: Dictionary = mod.state()
	var blocks := parse(text)
	var keep := int(mod.setting("days_detailed"))
	var updated := 0
	for pony: String in request.get("ponies", []):
		if not blocks.has(pony):
			continue
		var block: Dictionary = blocks[pony]
		var rec := pony_record(st, pony)
		var days: Dictionary = rec.days
		for day: String in block.days:
			days[day] = str(block.days[day]).left(800)
		if not str(block.earlier).is_empty():
			rec.earlier = str(block.earlier).left(1200)
			# Folded days leave the detailed window.
			var sorted := _int_keys(days)
			while sorted.size() > keep:
				days.erase(str(sorted.pop_front()))
		var threads: Array = rec.threads
		for line: String in block.opened:
			if threads.any(func (t: Dictionary) -> bool: return t.status == "open" and _similar(str(t.text), line)):
				continue
			var id := int(rec.get("next_thread", 1))
			rec.next_thread = id + 1
			threads.append({"id": id, "text": line.left(240), "status": "open", "day": int(mod.call("_day")), "shown_settled": false})
		for pair: Array in block.settled:
			for t: Dictionary in threads:
				if int(t.id) == int(pair[0]) and t.status == "open":
					t.status = "settled"
					t.settled_day = int(mod.call("_day"))
					t.how = str(pair[1]).left(160)
					t.shown_settled = false
		_trim_threads(rec)
		var seen: Dictionary = rec.seen
		for event_id: String in (request.versions as Dictionary).get(pony, {}):
			seen[event_id] = int(request.versions[pony][event_id])
		updated += 1
	var c := chronicle(st)
	c.runs = int(c.get("runs", 0)) + 1
	c.last_run_day = int(mod.call("_day"))
	var stats: Dictionary = st.stats
	var totals: Dictionary = stats.get("usage", {})
	var row: Dictionary = totals.get("chronicle", {"calls": 0, "input": 0, "output": 0})
	row.calls = int(row.calls) + 1
	row.input = int(row.input) + int(usage.get("input", 0))
	row.output = int(row.output) + int(usage.get("output", 0))
	totals.chronicle = row
	stats.usage = totals
	mod.save_state()
	return updated


## Reply -> {pony: {days: {"5": text}, earlier, opened: [text], settled: [[id, how]]}}
static func parse(text: String) -> Dictionary:
	var out := {}
	var current := ""
	for raw in text.replace("\r", "").split("\n"):
		var line := str(raw).replace("**", "").strip_edges().trim_prefix("- ").strip_edges()
		if line.is_empty():
			continue
		var upper := line.to_upper()
		if upper.begins_with("PONY "):
			current = line.substr(5).strip_edges().get_slice(" ", 0).to_lower().trim_suffix(":")
			out[current] = {"days": {}, "earlier": "", "opened": [], "settled": []}
			continue
		if current.is_empty():
			continue
		var block: Dictionary = out[current]
		if upper.begins_with("DAY "):
			var m := RegEx.create_from_string("(?i)^day\\s+(\\d+)\\s*:\\s*(.+)$").search(line)
			if m != null:
				block.days[m.get_string(1)] = m.get_string(2).strip_edges()
		elif upper.begins_with("EARLIER:"):
			block.earlier = line.substr(8).strip_edges()
		elif upper.begins_with("THREAD OPEN"):
			var body := line.substr(line.find(":") + 1).strip_edges() if line.contains(":") else ""
			if body.length() >= 6:
				(block.opened as Array).append(body)
		elif upper.begins_with("THREAD SETTLED"):
			var m := RegEx.create_from_string("(?i)thread settled\\s+t?(\\d+)\\s*:?\\s*(.*)$").search(line)
			if m != null:
				(block.settled as Array).append([int(m.get_string(1)), m.get_string(2).strip_edges()])
	return out


# --- For the prompt and the page -------------------------------------------------------

## Lines for a pony's knowledge block: open storylines, threads settled since
## she last saw them (shown once), and her recent days.
func prompt_parts(st: Dictionary, pony: String) -> Dictionary:
	var c: Dictionary = st.get("chronicle", {})
	var rec: Dictionary = (c.get("ponies", {}) as Dictionary).get(pony, {})
	if rec.is_empty():
		return {}
	var open: PackedStringArray = []
	var settled: PackedStringArray = []
	for t: Dictionary in rec.get("threads", []):
		if t.status == "open":
			open.append("- " + str(t.text))
		elif not bool(t.get("shown_settled", false)):
			settled.append("- %s (%s)" % [t.text, str(t.get("how", "settled"))])
			t.shown_settled = true
	# Compact, to fit the knowledge block's cap: the latest day in full, older
	# days to their first sentence, the earlier summary to about 300 characters.
	var days: Array = []
	var keys := _int_keys(rec.get("days", {}))
	for i in keys.size():
		var d: int = keys[i]
		var text := str(rec.days[str(d)])
		days.append("Day %d: %s" % [d, text if i == keys.size() - 1 else _first_sentence(text, 180)])
	if not str(rec.get("earlier", "")).is_empty():
		days.push_front("Before that: " + _first_sentence(str(rec.earlier), 300, true))
	return {"open": open, "settled": settled, "days": days}


## The first sentence (or sentences up to `cap` when `more`), cut at `cap`.
static func _first_sentence(text: String, cap: int, more := false) -> String:
	var t := text.strip_edges()
	if t.length() <= cap and not more:
		var end := t.find(". ")
		return t if end < 0 else t.left(end + 1)
	if t.length() <= cap:
		return t
	var cut := t.left(cap)
	var at := maxi(cut.rfind(". "), maxi(cut.rfind("! "), cut.rfind("? ")))
	return cut.left(at + 1) if at > cap / 3 else cut.strip_edges() + "..."


func settle_thread(pony: String, thread_id: int, how := "settled by the player") -> void:
	var st: Dictionary = mod.state()
	for t: Dictionary in pony_record(st, pony).threads:
		if int(t.id) == thread_id:
			t.status = "settled"; t.how = how; t.shown_settled = false
			t.settled_day = int(mod.call("_day"))
	mod.save_state()


func reopen_thread(pony: String, thread_id: int) -> void:
	var st: Dictionary = mod.state()
	for t: Dictionary in pony_record(st, pony).threads:
		if int(t.id) == thread_id:
			t.status = "open"
	mod.save_state()


## Town news: public pieces by day, newest first (no AI).
func town_news(st: Dictionary) -> Array:
	var out: Array = []
	for event: Dictionary in st.get("events", []):
		for piece: Dictionary in event.get("pieces", []):
			if str(piece.get("secrecy", "")) == "public":
				out.append({"day": int(event.get("day", 0)), "text": str(piece.text)})
	out.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return int(a.day) > int(b.day))
	return out


func _trim_threads(rec: Dictionary) -> void:
	var threads: Array = rec.threads
	var open := threads.filter(func (t: Dictionary) -> bool: return t.status == "open")
	var settled := threads.filter(func (t: Dictionary) -> bool: return t.status != "open")
	if open.size() > MAX_OPEN_THREADS:
		open = open.slice(open.size() - MAX_OPEN_THREADS)
	if settled.size() > SETTLED_KEEP:
		settled = settled.slice(settled.size() - SETTLED_KEEP)
	rec.threads = open + settled


static func _sorted_keys(values: Dictionary) -> Array:
	return _int_keys(values)


## Dictionary keys as sorted ints ("5" and 5 both become 5).
static func _int_keys(values: Dictionary) -> Array:
	var keys: Array = []
	for k in values.keys():
		if not int(k) in keys:
			keys.append(int(k))
	keys.sort()
	return keys


static func _similar(a: String, b: String) -> bool:
	var x := " " + a.to_lower() + " "
	var y := b.to_lower()
	var words: Array = Array(y.split(" ", false)).filter(func (w: String) -> bool: return w.length() >= 4)
	if words.is_empty():
		return false
	var hits: int = words.filter(func (w: String) -> bool: return x.contains(" " + w)).size()
	return float(hits) / float(words.size()) >= 0.7
