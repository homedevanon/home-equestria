extends RefCounted
## Rebuilds conversations from journal history recorded before Story Summary ran.
##
## No LLM calls. Walks every "say" line up to `history_through` (where live
## tracking began), groups them with the same chain builder live tracking uses,
## and closes a conversation when the in-game gap exceeds the rebuild gap
## setting (measured between Anon's own lines), a greeting after a shorter
## quiet spell, anything after a goodbye, or a new day. Produces chains with source "rebuilt",
## close_reason "rebuilt", not yet written up (event 0), plus a cost estimate.

const CHAINS := preload("res://mods/story_summary/chains.gd")
const JOURNAL := preload("res://mods/story_summary/journal.gd")

const BATCH := 2000
## Rough token costs for one write-up call, used only for the preview estimate.
const PROMPT_TOKENS := 700      # instructions, format, member list
const LINE_TOKENS := 12         # time, names and witness tag added to each line
const OUTPUT_TOKENS := 600
const RECENT_DAYS := 3


## Runs the scan as a coroutine (yields a frame between batches).
## Returns the summary stored in st.rebuild.
static func scan(mod: Node, store: Object, st: Dictionary) -> Dictionary:
	var through := int(st.get("history_through", 0))
	var gap := float(mod.setting("scan_gap_min")) * 60.0
	# A separate chain list, so history never mixes with live chains.
	var temp := {"chains": [], "next_chain": int(st.get("next_chain", 1))}
	var builder: RefCounted = CHAINS.new(temp, "rebuilt")
	builder.join_window = 5.0 * 60.0
	builder.split_after = gap
	builder.split_reason = "rebuilt"
	builder.greet_after = float(mod.setting("greet_gap_min")) * 60.0
	builder.bye_after = 2.0 * 60.0
	builder.names_of = mod.names_for
	var cursor := 0
	var lines_seen := 0
	while cursor < through:
		var rows: Array = JOURNAL.rows_after(store, cursor, BATCH)
		if rows.is_empty():
			break
		var heard := JOURNAL.witnesses(store, int(rows[0].id), mini(int(rows[-1].id), through))
		for row: Dictionary in rows:
			var id := int(row.id)
			if id > through:
				cursor = through
				break
			cursor = id
			if str(row.get("kind", "")) != "say":
				continue
			lines_seen += 1
			var day := int(row.get("day", 0)) + 1
			var now := (float(row.get("day", 0)) * 1440.0 + float(row.get("minute", 0))) * 60.0
			# A new day always starts new conversations. Within a day, the builder
			# splits on gaps in Anon's own speech.
			for chain: Dictionary in builder.open_chains():
				if int(chain.end_day) != day:
					builder.close(chain, "rebuilt")
			builder.feed(row, heard.get(id, []), now, true)
		await mod.get_tree().process_frame
		if not is_instance_valid(mod) or not mod.get("world_ready"):
			return {}
	for chain: Dictionary in builder.open_chains():
		builder.close(chain, "rebuilt")
	builder.prune_empty()
	for chain: Dictionary in temp.chains:
		chain.erase("last_witnesses")

	# Replace earlier rebuilt chains that were never written up; keep written ones.
	var kept: Array = (st.chains as Array).filter(func (c: Dictionary) -> bool:
		return str(c.get("source", "")) != "rebuilt" or int(c.get("event", 0)) != 0)
	var written_lines := {}
	for c: Dictionary in kept:
		if str(c.get("source", "")) == "rebuilt":
			for id in c.lines:
				written_lines[int(id)] = true
	var fresh: Array = (temp.chains as Array).filter(func (c: Dictionary) -> bool:
		return not (c.lines as Array).any(func (id: Variant) -> bool: return written_lines.has(int(id))))
	st.chains = fresh + kept
	st.next_chain = int(temp.next_chain)

	var summary := estimate(fresh)
	summary["scanned_through"] = through
	summary["say_lines"] = lines_seen
	summary["at_day"] = int(mod.call("_day"))
	st.rebuild = summary
	mod.save_state()
	return summary


## Conversation count, days and token estimate for a set of chains, overall
## and for the most recent RECENT_DAYS days among them.
static func estimate(chains: Array) -> Dictionary:
	var days := {}
	var last_day := 0
	for chain: Dictionary in chains:
		days[int(chain.day)] = true
		last_day = maxi(last_day, int(chain.end_day))
	var all := {"chains": 0, "tokens": 0}
	var recent := {"chains": 0, "tokens": 0}
	for chain: Dictionary in chains:
		var tokens := tokens_for(chain)
		all.chains += 1
		all.tokens += tokens
		if int(chain.end_day) > last_day - RECENT_DAYS:
			recent.chains += 1
			recent.tokens += tokens
	return {"chains": all.chains, "tokens": all.tokens, "days": days.size(),
		"recent_chains": recent.chains, "recent_tokens": recent.tokens, "recent_days": RECENT_DAYS}


static func tokens_for(chain: Dictionary) -> int:
	return int(chain.get("chars", 0)) / 4 + (chain.lines as Array).size() * LINE_TOKENS + PROMPT_TOKENS + OUTPUT_TOKENS
