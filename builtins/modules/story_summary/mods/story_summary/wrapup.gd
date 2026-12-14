extends Node
## The write-up queue: turns closed conversations into events, one LLM call at
## a time.
##
## Jobs:
##   {kind: "chain", chain: id}                       new event or merge
##   {kind: "resummary", event: id, instruction: ""}  rewrite an event
##   {kind: "luna_profile"}                           Luna's bedtime notes on Anon
##   {kind: "chronicle"}                              one batch of the chronicle
## Live conversations are queued automatically when they close. Conversations
## from the journal scan are queued only as a batch the player starts (after the
## cost warning). A batch can be stopped; the call in flight still finishes.

signal progress

const EVENTS := preload("res://mods/story_summary/events.gd")

var mod: Node
var ai: Node
var queue: Array = []
var current := {}
## Batch progress for the page: {active, total, done, failed, input, output, stopped}
var batch := {}
var last_error := ""
## Seconds to wait before trying again after a request could not start.
var _wait := 0.0


func setup(main: Node, ai_node: Node) -> void:
	mod = main
	ai = ai_node
	set_process(true)


func reset() -> void:
	queue.clear()
	current = {}
	batch = {}
	last_error = ""


## Queue a closed conversation (no duplicates).
func add_chain(chain_id: int, front := false) -> void:
	for job: Dictionary in queue:
		if job.kind == "chain" and int(job.chain) == chain_id:
			return
	if current.get("kind") == "chain" and int(current.get("chain", 0)) == chain_id:
		return
	var job := {"kind": "chain", "chain": chain_id}
	if front: queue.push_front(job)
	else: queue.append(job)
	progress.emit()


func add_luna_profile() -> void:
	for job: Dictionary in queue:
		if job.kind == "luna_profile":
			return
	queue.push_front({"kind": "luna_profile"})
	progress.emit()


## Chronicle runs go after any waiting write-ups, so they see the newest events.
func add_chronicle() -> void:
	for job: Dictionary in queue:
		if job.kind == "chronicle":
			return
	if current.get("kind") == "chronicle":
		return
	queue.append({"kind": "chronicle"})
	progress.emit()


func add_resummary(event_id: int, instruction := "") -> void:
	queue.push_front({"kind": "resummary", "event": event_id, "instruction": instruction})
	progress.emit()


## Starts a batch over the given chain ids, oldest first.
func start_batch(chain_ids: Array) -> void:
	var ids := chain_ids.duplicate()
	ids.sort()
	batch = {"active": true, "total": ids.size(), "done": 0, "failed": 0, "input": 0, "output": 0, "stopped": false, "ids": ids}
	for id in ids:
		add_chain(int(id))
	progress.emit()


func stop_batch() -> void:
	if batch.is_empty():
		return
	var ids: Array = batch.get("ids", [])
	queue = queue.filter(func (job: Dictionary) -> bool: return not (job.kind == "chain" and int(job.chain) in ids))
	batch.stopped = true
	batch.active = not current.is_empty()
	progress.emit()


## Chain ids waiting in the queue or being written up now.
func queued_chain_ids() -> Array:
	var ids: Array = []
	for job: Dictionary in queue:
		if job.kind == "chain":
			ids.append(int(job.chain))
	if current.get("kind") == "chain":
		ids.append(int(current.chain))
	return ids


func pending() -> int:
	return queue.size() + (0 if current.is_empty() else 1)


func _process(delta: float) -> void:
	_wait = maxf(0.0, _wait - delta)
	if _wait > 0.0 or not current.is_empty() or queue.is_empty() or mod == null or not mod.world_ready:
		return
	if ai.busy():
		return
	var reason: String = ai.not_ready_reason()
	if not reason.is_empty():
		_wait = 5.0  # AI settings are read from disk; check again in a few seconds
		if last_error != reason:
			last_error = reason
			progress.emit()
		return
	_start(queue.pop_front())


func _start(job: Dictionary) -> void:
	var st: Dictionary = mod.state()
	if st.is_empty():
		return
	var request := {}
	if job.kind == "chain":
		var chain := _chain(st, int(job.chain))
		if chain.is_empty() or chain.get("status") == "open" or int(chain.get("event", 0)) > 0:
			_next_in_batch(job, true, {})  # gone, still open, or already written
			return
		var related := EVENTS.related(st, chain)
		request = EVENTS.build_request(mod, [chain], related)
		job.related = related.map(func (e: Dictionary) -> int: return int(e.id))
		chain.status = "wrapping"
	elif job.kind == "resummary":
		var event := EVENTS.find_event(st, int(job.event))
		if event.is_empty():
			return
		request = EVENTS.build_request(mod, EVENTS.chains_of(st, event), [], str(job.get("instruction", "")))
	elif job.kind == "luna_profile":
		if mod.luna == null or not mod.luna.needs_profile():
			return
		request = mod.luna.profile_request()
	elif job.kind == "chronicle":
		request = mod.chronicle.build_request()
		if (request.get("ponies", []) as Array).is_empty():
			return
		job.request = request
	current = job
	progress.emit()
	var tokens := EVENTS.OUTPUT_TOKENS
	if job.kind == "luna_profile":
		tokens = 600
	elif job.kind == "chronicle":
		tokens = 1600
	var ok: bool = ai.request(str(request.system), str(request.user), tokens, _on_reply.bind(job))
	if not ok:
		current = {}
		if job.kind == "chain":
			var chain := _chain(st, int(job.chain))
			if not chain.is_empty() and chain.status == "wrapping":
				chain.status = "closed"
		queue.push_front(job)
		_wait = 3.0


func _on_reply(text: String, error: String, usage: Dictionary, job: Dictionary) -> void:
	current = {}
	var st: Dictionary = mod.state()
	if st.is_empty() or not mod.world_ready:
		return
	if job.kind == "chronicle":
		var n: int = mod.chronicle.apply(text, job.get("request", {}), usage)
		if n == 0:
			last_error = "The chronicle could not be updated: " + (error if not error.is_empty() else "the reply had no PONY blocks")
		else:
			last_error = ""
			mod.log_debug("chronicle updated for %d pon%s" % [n, "y" if n == 1 else "ies"])
			# More ponies waiting: run the next batch.
			if not mod.chronicle.pending(st).is_empty():
				add_chronicle()
		mod.changed.emit()
		progress.emit()
		return
	if job.kind == "luna_profile":
		if not mod.luna.apply_profile(text, usage):
			last_error = "Luna's notes could not be updated: " + (error if not error.is_empty() else "the reply had no PROFILE line")
		else:
			last_error = ""
		mod.save_state()
		progress.emit()
		return
	var parsed := EVENTS.parse(text, job.get("related", []))
	var ok := str(parsed.error).is_empty()
	if job.kind == "chain":
		var chain := _chain(st, int(job.chain))
		if chain.is_empty():
			return
		if not ok:
			chain.status = "failed"
			chain.error = error if not error.is_empty() else str(parsed.error)
			last_error = "Write-up failed: " + str(chain.error)
			mod.bump_stat("wrapups_failed")
		else:
			var target := EVENTS.find_event(st, int(parsed.merge)) if int(parsed.merge) > 0 else {}
			if not target.is_empty() and not bool(target.get("edited", false)):
				EVENTS.merge(mod, st, target, chain, parsed, usage)
				mod.log_debug("chain %d merged into event %d" % [int(chain.id), int(target.id)])
				mod.on_event_written(target, "merged")
			else:
				var event := EVENTS.create(mod, st, [chain], parsed, usage)
				mod.log_debug("chain %d written up as event %d: %s" % [int(chain.id), int(event.id), event.title])
				mod.on_event_written(event, "new")
			last_error = ""
			mod.bump_stat("wrapups")
		_next_in_batch(job, ok, usage)
	elif job.kind == "resummary":
		var event := EVENTS.find_event(st, int(job.event))
		if event.is_empty():
			return
		if ok:
			EVENTS.resummarize(mod, st, event, parsed, usage)
			last_error = ""
			mod.on_event_written(event, "resummarized")
		else:
			last_error = "Re-summary failed: " + (error if not error.is_empty() else str(parsed.error))
			EVENTS.add_usage(event, usage, "re-summary (failed)", int(mod.call("_day")))
	_count_usage(st, usage)
	mod.save_state()
	progress.emit()


func _next_in_batch(job: Dictionary, ok: bool, usage: Dictionary) -> void:
	if batch.is_empty() or not int(job.get("chain", -1)) in batch.get("ids", []):
		return
	batch.done = int(batch.done) + 1
	if not ok:
		batch.failed = int(batch.failed) + 1
	batch.input = int(batch.input) + int(usage.get("input", 0))
	batch.output = int(batch.output) + int(usage.get("output", 0))
	var left := queue.any(func (j: Dictionary) -> bool: return j.kind == "chain" and int(j.chain) in batch.ids)
	if not left:
		batch.active = false


func _count_usage(st: Dictionary, usage: Dictionary) -> void:
	var stats: Dictionary = st.stats
	var totals: Dictionary = stats.get("usage", {})
	var today := str(mod.call("_day"))
	for scope in ["events", "day_" + today]:
		var row: Dictionary = totals.get(scope, {"calls": 0, "input": 0, "output": 0})
		row.calls = int(row.calls) + 1
		row.input = int(row.input) + int(usage.get("input", 0))
		row.output = int(row.output) + int(usage.get("output", 0))
		totals[scope] = row
	stats.usage = totals


func _chain(st: Dictionary, id: int) -> Dictionary:
	for chain: Dictionary in st.get("chains", []):
		if int(chain.id) == id:
			return chain
	return {}
