extends Node
## Luna (spec: Luna).
##
## - Dream ledger: every night Anon sleeps, Luna learns (level "dreamt") the
##   pieces known by ponies who are asleep. No LLM call.
## - Picture of Anon: at bedtime, when there is new material, one small LLM
##   call rewrites her profile of Anon and says whether her opinion of him went
##   up, down or stayed; the change is made through the game's own friendship
##   ladder, at most one step a night.
## - Opening block: during a dream, her prompt gets her profile, a few topics
##   she has not raised, bedtime and nights since the last visit.
## - Dream length: each line adds time; near the chosen wake time (dawn) or
##   when the time runs low she says goodbye herself and the dream ends.

const EVENTS := preload("res://mods/story_summary/events.gd")
const BOND := preload("res://world/relationships/bond_rules.gd")
const PLAYER_FORM := preload("res://world/life/player_form.gd")

const DREAM_MAX := 300.0          # luna_dream.gd MAX_SECONDS
const MIN_LEFT := 60.0
const FAREWELL_TIMEOUT := 45.0
const PROFILE_TOKENS := 600
const MAX_TOPICS := 3

const PROFILE_SYSTEM := """You keep Princess Luna's private notes about Anon, the player in a pony life game. Luna watches over the dreams of sleeping ponies, so she learns what they know without being told. You get her previous notes, what the ponies know about Anon, and new things she saw in their dreams.

Write exactly:
PROFILE: <at most 150 words in Luna's private voice: what Anon is, what he is called (only if the ponies know his name), his personality as others see him, notable deeds, who he is close to, and anything she finds curious>
OPINION: <up|down|same> - <one short line saying why>

Rules: use only the material given; never invent events. OPINION up when Anon has been kind or helpful to ponies, down when he has been cruel or malicious to them, same otherwise. A single small thing is not enough to change it."""

const FAREWELL_REASON := "The sky beyond the moon is paling; dawn is near and Anon has a day to meet. Even if you are enjoying his company, it is your duty to send him back to the waking world now. Say a warm goodbye in your own words."
const OUT_OF_TIME_REASON := "The dream is fading and Anon will soon wake. Say a gentle goodbye in your own words."

var mod: Node
## Dream visit state (only while a dream is active).
var _dream := {}
var _dream_was := false
## Set at bedtime by the sleep extension: {bed: [day, hours], wake: [day, hours]}.
var night := {}


func setup(main: Node) -> void:
	mod = main


func start() -> void:
	var director := _director()
	if director == null:
		return
	if director.has_signal("reply") and not director.reply.is_connected(_on_reply):
		director.reply.connect(_on_reply)
	if director.has_signal("transcript") and not director.transcript.is_connected(_on_transcript):
		director.transcript.connect(_on_transcript)


func stop() -> void:
	var director := _director()
	if director != null:
		if director.has_signal("reply") and director.reply.is_connected(_on_reply):
			director.reply.disconnect(_on_reply)
		if director.has_signal("transcript") and director.transcript.is_connected(_on_transcript):
			director.transcript.disconnect(_on_transcript)
	_dream = {}
	_dream_was = false


func luna_state(st: Dictionary) -> Dictionary:
	if not st.get("luna") is Dictionary or (st.luna as Dictionary).is_empty():
		st.luna = {"profile": "", "profile_day": 0, "nights": [], "opinion": [], "pending_profile": false}
	return st.luna


# --- Bedtime -------------------------------------------------------------------

## Called when Anon goes to bed or naps (any sleep). `bed` and `wake` are
## [day, hours]. Copies sleeping ponies' pieces to Luna.
func on_night(bed: Array, wake: Array) -> Dictionary:
	night = {"bed": bed, "wake": wake}
	var st: Dictionary = mod.state()
	if st.is_empty() or not bool(mod.setting("luna_ledger")):
		return {}
	var luna := luna_state(st)
	var rest := get_tree().get_first_node_in_group("night_rest")
	var dreamers: Array = []
	var learned := 0
	var about_anon := 0
	for pony: String in (st.get("knowledge", {}) as Dictionary).keys():
		if pony == "luna" or rest == null or not rest.has_method("is_asleep") or not bool(rest.is_asleep(pony)):
			continue
		dreamers.append(pony)
		var mine: Dictionary = st.knowledge[pony]
		for piece_id: String in mine:
			if str((mine[piece_id] as Dictionary).get("level", "")) == "dreamt":
				continue
			if EVENTS.grant(st, "luna", piece_id, "dreamt", pony, int(mod.call("_day")), 0):
				learned += 1
				about_anon += 1   # every event involves Anon
	var record := {"day": int(mod.call("_day")), "dreamers": dreamers, "learned": learned, "bed": bed}
	(luna.nights as Array).append(record)
	if (luna.nights as Array).size() > 60:
		luna.nights = (luna.nights as Array).slice(-60)
	if about_anon > 0 and bool(mod.setting("luna_profile")):
		luna.pending_profile = true
	mod.log_debug("Luna's night: %d dreamer(s), %d piece(s) learned" % [dreamers.size(), learned])
	mod.save_state()
	return record


# --- Profile and opinion ----------------------------------------------------------

func needs_profile() -> bool:
	var st: Dictionary = mod.state()
	return not st.is_empty() and bool(luna_state(st).get("pending_profile", false)) and bool(mod.setting("luna_profile"))


func profile_request() -> Dictionary:
	var st: Dictionary = mod.state()
	var luna := luna_state(st)
	var mine: Dictionary = (st.knowledge as Dictionary).get("luna", {})
	var since := int(luna.get("profile_day", 0))
	var fresh: Array = []
	var dreamers := {}
	for piece_id: String in mine:
		var entry: Dictionary = mine[piece_id]
		if str(entry.get("level", "")) != "dreamt" or int(entry.get("day", 0)) < since:
			continue
		var piece := EVENTS.find_piece(st, piece_id)
		if piece.is_empty():
			continue
		fresh.append("- %s (from %s's dream)" % [piece.text, mod.name_of(str(entry.get("from", "")))])
		dreamers[str(entry.get("from", ""))] = true
	var known: PackedStringArray = []
	var bonds: Variant = _bonds()
	for pony: String in dreamers.keys().slice(0, 4):
		if bonds != null and bonds.has_method("knowledge_line"):
			known.append("%s: %s" % [mod.name_of(pony), str(bonds.knowledge_line(pony)).left(500)])
	var form := "a human"
	var tree := get_tree()
	if tree != null and PLAYER_FORM.is_pony(PLAYER_FORM.active(tree)):
		form = "a pony"
	var user := "ANON IS: %s.\n\nLUNA'S PREVIOUS NOTES:\n%s\n\nWHAT THE PONIES KNOW ABOUT ANON:\n%s\n\nNEW FROM TONIGHT'S DREAMS:\n%s\n" % [
		form, str(luna.get("profile", "")) if not str(luna.get("profile", "")).is_empty() else "(none yet)",
		"\n".join(known) if not known.is_empty() else "(nothing more)", "\n".join(fresh.slice(0, 20)) if not fresh.is_empty() else "(nothing new)"]
	return {"system": PROFILE_SYSTEM, "user": user}


## Applies the model's PROFILE / OPINION reply. Returns false when unusable.
func apply_profile(text: String, usage: Dictionary) -> bool:
	var st: Dictionary = mod.state()
	var luna := luna_state(st)
	var profile := ""
	var opinion := ""
	var why := ""
	for raw in text.replace("\r", "").split("\n"):
		var line := str(raw).replace("**", "").strip_edges()
		if line.to_upper().begins_with("PROFILE:"):
			profile = line.substr(8).strip_edges()
		elif line.to_upper().begins_with("OPINION:"):
			var rest := line.substr(8).strip_edges()
			opinion = rest.get_slice(" ", 0).to_lower().trim_suffix(",").trim_suffix("-")
			var cut := rest.find("-")
			why = rest.substr(cut + 1).strip_edges() if cut >= 0 else ""
		elif not profile.is_empty() and opinion.is_empty() and not line.is_empty():
			profile += " " + line
	var stats: Dictionary = st.stats
	var totals: Dictionary = stats.get("usage", {})
	var row: Dictionary = totals.get("luna", {"calls": 0, "input": 0, "output": 0})
	row.calls = int(row.calls) + 1
	row.input = int(row.input) + int(usage.get("input", 0))
	row.output = int(row.output) + int(usage.get("output", 0))
	totals.luna = row
	stats.usage = totals
	if profile.is_empty():
		return false
	luna.profile = profile.left(1500)
	luna.profile_day = int(mod.call("_day"))
	luna.pending_profile = false
	if opinion in ["up", "down"]:
		var change := _change_opinion(opinion, why)
		(luna.opinion as Array).append({"day": int(mod.call("_day")), "direction": opinion, "why": why, "result": change})
	mod.save_state()
	return true


## One step on the game's friendship ladder, through the game's own call.
## Never below acquaintance (the ladder has no dislike levels), and only once
## Luna has met Anon.
func _change_opinion(direction: String, why: String) -> String:
	var bonds: Variant = _bonds()
	if bonds == null or not bonds.has_method("standing") or not bonds.has_method("stand"):
		return "no relationship system"
	var standing: Dictionary = bonds.standing("luna")
	var now := str(standing.get("closeness", "stranger"))
	if now == "stranger" or now.is_empty():
		return "not met yet"
	var at := BOND.CLOSENESS.find(now)
	var to := ""
	if direction == "up":
		to = BOND.next_closeness(now)
	elif at > BOND.CLOSENESS.find("acquaintance"):
		to = str(BOND.CLOSENESS[at - 1])
	if to.is_empty():
		return "already at the %s end" % ("top" if direction == "up" else "lowest")
	var result: Dictionary = bonds.stand("luna", "friend", to, why if not why.is_empty() else "what she saw in dreams", {"source": "story_summary"})
	mod.log_debug("Luna's opinion of Anon %s: %s -> %s (%s)" % [direction, now, to, result])
	return "%s -> %s" % [now, to] if bool(result.get("changed", false)) else str(result.get("reason", "unchanged"))


# --- Opening block ---------------------------------------------------------------

func dream_active() -> bool:
	var dream := get_tree().get_first_node_in_group("luna_dream")
	return dream != null and bool(dream.get("active"))


## Added to Luna's knowledge block while a dream is active.
func opening_block() -> String:
	var st: Dictionary = mod.state()
	if st.is_empty():
		return ""
	var luna := luna_state(st)
	var parts: PackedStringArray = ["TONIGHT'S DREAM VISIT"]
	var profile := str(luna.get("profile", "")).strip_edges()
	if not profile.is_empty():
		parts.append("What you know of Anon (your private notes): " + profile)
	var bedtime := _bedtime_text()
	if not bedtime.is_empty():
		parts.append(bedtime)
	var visits := _visits_text()
	if not visits.is_empty():
		parts.append(visits)
	var topics := _topics(st)
	if not topics.is_empty():
		parts.append("Things you saw in the ponies' dreams that you have not raised with him yet (pick one as an icebreaker instead of a plain greeting, if it suits you; you learned them in dreams, so he may be surprised you know):\n" + "\n".join(topics))
	return "\n".join(parts)


func _topics(st: Dictionary) -> Array:
	var mine: Dictionary = (st.knowledge as Dictionary).get("luna", {})
	var items: Array = []
	for piece_id: String in mine:
		var entry: Dictionary = mine[piece_id]
		if str(entry.get("level", "")) != "dreamt" or bool(entry.get("mentioned", false)):
			continue
		var piece := EVENTS.find_piece(st, piece_id)
		if piece.is_empty():
			continue
		items.append({"text": str(piece.text), "from": str(entry.get("from", "")), "score": int(piece.get("weight", 1)) * 10 + int(entry.get("day", 0)),
			"secret": str(piece.get("secrecy", "")) in ["secret", "private"]})
	items.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return int(a.score) > int(b.score))
	var out: Array = []
	for item: Dictionary in items.slice(0, MAX_TOPICS):
		out.append("- %s (from %s's dream%s)" % [item.text, mod.name_of(str(item.from)), "; a secret" if item.secret else ""])
	return out


func _bedtime_text() -> String:
	if night.is_empty():
		return ""
	var hours := float((night.bed as Array)[1])
	var hh := int(hours) % 24
	var mm := int(round((hours - floor(hours)) * 60.0)) % 60
	var when := "late at night" if hh < 4 else ("very early in the morning" if hh < 7 else ("during the day, a nap" if hh < 18 else ("early in the evening" if hh < 21 else "at a sensible hour")))
	return "Anon fell asleep at %02d:%02d (%s)." % [hh, mm, when]


func _visits_text() -> String:
	var game: Node = mod.get("game")
	var context: Variant = game.get("world_context") if is_instance_valid(game) else null
	var record: Variant = (context.state as Dictionary).get("luna_dreams") if context != null and context.get("state") is Dictionary else null
	if not record is Dictionary:
		return ""
	var visits := int(record.get("visits", 0))
	if visits == 0:
		return "This is the first time you have drawn Anon's dream up to the moon."
	var st: Dictionary = mod.state()
	var nights: Array = luna_state(st).get("nights", [])
	var since := 0
	for i in range(nights.size() - 1, -1, -1):
		if bool((nights[i] as Dictionary).get("visited", false)) and i < nights.size() - 1:
			break
		since += 1
	return "He has visited you %d time%s before; tonight is %d night%s since the last visit." % [visits, "" if visits == 1 else "s", maxi(1, since), "" if since <= 1 else "s"]


# --- Dream length and dawn ----------------------------------------------------------

func _process(delta: float) -> void:
	if mod == null or not mod.world_ready:
		return
	var dream := get_tree().get_first_node_in_group("luna_dream")
	var active: bool = dream != null and bool(dream.get("active"))
	if active and not _dream_was:
		_begin_dream(dream)
	elif not active and _dream_was:
		_end_dream()
	_dream_was = active
	if active and not _dream.is_empty():
		_tick_dream(dream, delta)


func _begin_dream(dream: Node) -> void:
	_dream = {"real": 0.0, "farewell": false, "farewell_at": 0.0, "quiet": 0.0}
	dream.set("_time", DREAM_MAX - float(mod.setting("dream_budget_s")))
	var st: Dictionary = mod.state()
	if not st.is_empty():
		var nights: Array = luna_state(st).get("nights", [])
		if not nights.is_empty():
			(nights[-1] as Dictionary).visited = true
	mod.log_debug("dream begins")


func _end_dream() -> void:
	_dream = {}
	mod.log_debug("dream ends")


func _tick_dream(dream: Node, delta: float) -> void:
	_dream.real = float(_dream.real) + delta
	var director := _director()
	var left := DREAM_MAX - float(dream.get("_time"))
	if not bool(_dream.farewell):
		var dawn := _dawn_close()
		if dawn or left < 25.0:
			_say_goodbye(dream, FAREWELL_REASON if dawn else OUT_OF_TIME_REASON)
		return
	# Goodbye requested: end once she has finished speaking, or after a timeout.
	if director != null and str(director.get("state")) == "idle":
		_dream.quiet = float(_dream.quiet) + delta
	else:
		_dream.quiet = 0.0
	if float(_dream.quiet) >= 2.5 or float(_dream.real) - float(_dream.farewell_at) > FAREWELL_TIMEOUT:
		dream.set("_end", true)


func _say_goodbye(dream: Node, reason: String) -> void:
	var director := _director()
	_dream.farewell = true
	_dream.farewell_at = float(_dream.real)
	_dream.quiet = 0.0
	# Keep the dream alive until her goodbye has been said.
	dream.set("_time", minf(float(dream.get("_time")), DREAM_MAX - FAREWELL_TIMEOUT - 5.0))
	var asked := false
	if director != null and director.has_method("request_farewell"):
		asked = bool(director.request_farewell("luna", reason))
	if not asked:
		_dream.quiet = 2.0  # she is not in a conversation: end almost at once
	mod.log_debug("Luna says goodbye (%s)" % ("dawn" if reason == FAREWELL_REASON else "out of time"))


## True when the dream clock (bedtime + play time at the dream pace) has
## reached the chosen wake time minus the dawn warning.
func _dawn_close() -> bool:
	if night.is_empty():
		return false
	var bed: Array = night.bed
	var wake: Array = night.wake
	var start := float(bed[0]) * 24.0 + float(bed[1])
	var end := float(wake[0]) * 24.0 + float(wake[1])
	var now := start + float(_dream.real) / 60.0 * float(mod.setting("dream_pace")) / 60.0
	return now >= end - float(mod.setting("dawn_warning_min")) / 60.0


func dream_clock_hours() -> float:
	if night.is_empty() or _dream.is_empty():
		return -1.0
	return float(night.bed[1]) + float(_dream.real) / 60.0 * float(mod.setting("dream_pace")) / 60.0


## Each line in the dream adds time (spec: Dream length).
func _on_reply(character_id: String, text: String) -> void:
	if character_id == "luna":
		_add_time(text.length() / 15.0 + 20.0)


func _on_transcript(text: String) -> void:
	_add_time(3.0 + text.length() / 12.0 + 30.0)


func _add_time(seconds: float) -> void:
	if _dream.is_empty() or bool(_dream.get("farewell", false)):
		return
	var dream := get_tree().get_first_node_in_group("luna_dream")
	if dream == null or not bool(dream.get("active")):
		return
	var t := float(dream.get("_time")) - seconds * float(mod.setting("dream_line_mult"))
	t = minf(t, DREAM_MAX - MIN_LEFT)
	dream.set("_time", t)


func _director() -> Node:
	var game: Node = mod.get("game") if mod != null else null
	return game.get("director") if is_instance_valid(game) and game.get("director") is Node else null


func _bonds() -> Variant:
	var game: Node = mod.get("game")
	var context: Variant = game.get("world_context") if is_instance_valid(game) else null
	return context.get("player_bonds") if context != null and is_instance_valid(context.get("player_bonds")) else null
