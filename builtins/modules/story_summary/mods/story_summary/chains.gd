extends RefCounted
## Builds conversation chains from journal "say" rows.
##
## Shared by live tracking (chain_tracker.gd) and the journal rebuild
## (journal_scan.gd), so both group lines the same way. Callers decide when a
## chain closes; this class only opens chains, adds lines and closes on request.
##
## Journal facts this relies on (checked against the game's code):
##   - Anon's lines have speaker "player"; lines to Anon have listener "player".
##   - Anon addressing a group may have listener "none".
##   - The witnesses table lists ponies only. Anon is never a witness.

const PLAYER := "player"
const NOBODY := ["", "none", "player"]

var st: Dictionary
var source := "live"
## Seconds of game time (minutes * 60) or real seconds: callers pass "now" in
## whatever clock they use, and the same clock for every row.
var join_window := 30.0
## Anon's speech anchors a conversation: once this long has passed since Anon
## last spoke in a chain, his next line (or a pony's line to him) starts a new
## conversation, and ponies talking among themselves no longer extend it.
## Same clock as `now`.
var split_after := 120.0
## close_reason used when a chain is split by a gap in Anon's speech.
var split_reason := "faded"
## A line that opens like a greeting (or with the pony's name) starts a new
## conversation when the chain has been quiet at least this long. Shorter than
## split_after, longer than a normal back-and-forth. 0 = off.
var greet_after := 25.0
## After a goodbye in the chain, Anon's next line this long later starts a new one.
var bye_after := 10.0
## Callable(pony_id) -> Array of lowercase names she is called by ("pinkie pie",
## "pinkie"). Used to spot a line that opens with her name.
var names_of := Callable()

## Openers: matched at the start of a line (lowercase, punctuation stripped).
const GREETINGS := ["hi", "hello", "hey", "heya", "hiya", "howdy", "yo", "greetings", "good morning",
	"good afternoon", "good evening", "morning", "afternoon", "evening", "how are you", "how are ya",
	"how're you", "hows it going", "how's it going", "how have you been", "how've you been",
	"whats up", "what's up", "sup", "nice to see you", "good to see you", "great to see you",
	"long time no see", "there you are", "oh hi", "oh hey", "well hello", "hey there", "hi there"]
## Goodbyes: matched anywhere in a line.
const FAREWELLS := ["bye", "goodbye", "good night", "goodnight", "see you", "see ya", "take care",
	"farewell", "gotta go", "got to go", "have to go", "catch you later", "talk later", "talk to you later",
	"until next time", "later then", "so long"]

## Called with (chain) after a new chain is opened.
var on_open := Callable()
## Called with (chain, reason) when the builder itself closes a chain (a split).
var on_close := Callable()


func _init(state: Dictionary, chain_source: String) -> void:
	st = state
	source = chain_source


## Feeds one "say" row. `witnesses` are pony ids that heard it. `now` is the
## caller's clock for the row. Returns the chain the row went into, or {}.
func feed(row: Dictionary, witnesses: Array, now: float, allow_pony_pair := true) -> Dictionary:
	var speaker := str(row.get("speaker", ""))
	var listener := str(row.get("listener", ""))
	var chain := {}
	if speaker == PLAYER or listener == PLAYER:
		var pony := listener if speaker == PLAYER else speaker
		if pony in NOBODY:
			# Anon spoke to nobody in particular (e.g. a group): attach to an open
			# chain one of the hearers is in, else start a chain the first
			# answering pony will join.
			chain = _open_with_any(row, witnesses, now)
			if chain.is_empty() and not witnesses.is_empty():
				chain = _open_chain(row, [], now)
		else:
			chain = open_chain_for(pony)
			if not chain.is_empty() and starts_new(chain, row, pony, now):
				_split(chain)
				chain = {}
			if chain.is_empty():
				chain = _joinable(pony, now)
			if chain.is_empty():
				chain = _open_chain(row, [pony], now)
			elif not pony in chain.members:
				(chain.members as Array).append(pony)
	elif allow_pony_pair and not speaker in NOBODY:
		# Ponies talking to each other inside a conversation with Anon: only
		# while Anon's last line in it is recent.
		chain = open_chain_for(speaker)
		if chain.is_empty() and not listener in NOBODY:
			chain = open_chain_for(listener)
		if chain.is_empty() or lapsed(chain, now):
			return {}
		for id in [speaker, listener]:
			if not id in NOBODY and not id in chain.members:
				(chain.members as Array).append(id)
	else:
		return {}
	add_line(chain, row, witnesses, now)
	return chain


func add_line(chain: Dictionary, row: Dictionary, witnesses: Array, now: float) -> void:
	var id := int(row.get("id", 0))
	var lines: Array = chain.lines
	if id in lines:
		return
	lines.append(id)
	if int(chain.first_line) <= 0:
		chain.first_line = id
		chain.day = int(row.get("day", 0)) + 1
		chain.start = int(row.get("minute", 0))
	chain.last_line = id
	chain.end_day = int(row.get("day", 0)) + 1
	chain.end = int(row.get("minute", 0))
	var place := str(row.get("place", ""))
	if not place.is_empty():
		chain.place = place
	var heard: Array = chain.witnesses
	for who in witnesses:
		var pony := str(who)
		if not pony in NOBODY and not pony in heard:
			heard.append(pony)
	chain.last_witnesses = witnesses.duplicate()
	chain.chars = int(chain.get("chars", 0)) + str(row.get("text", "")).length()
	chain.last_clock = now
	if str(row.get("speaker", "")) == PLAYER:
		chain.anon_clock = now
	if is_farewell(str(row.get("text", ""))):
		chain.bye_clock = now


## Whether a line between Anon and `pony` should start a new conversation
## instead of continuing `chain`: a long pause in Anon's speech, a greeting
## after a short pause, or anything after a goodbye.
func starts_new(chain: Dictionary, row: Dictionary, pony: String, now: float) -> bool:
	if lapsed(chain, now):
		return true
	if chain.has("bye_clock") and now - float(chain.bye_clock) > bye_after:
		return true
	if greet_after > 0.0 and now - float(chain.get("last_clock", now)) > greet_after:
		return is_opener(str(row.get("text", "")), pony)
	return false


## True when the line opens with a greeting or with the pony's name.
func is_opener(text: String, pony := "") -> bool:
	var plain := _plain(text)
	if plain.is_empty():
		return false
	for greeting: String in GREETINGS:
		if plain == greeting or plain.begins_with(greeting + " "):
			return true
	if not pony.is_empty() and names_of.is_valid():
		for name in names_of.call(pony):
			var n := str(name).to_lower().strip_edges()
			if n.length() >= 3 and (plain == n or plain.begins_with(n + " ")):
				return true
	return false


static func is_farewell(text: String) -> bool:
	var plain := " " + _plain(text) + " "
	for word: String in FAREWELLS:
		if plain.contains(" " + word + " "):
			return true
	return false


## Lowercase, apostrophes kept, other punctuation turned into spaces, single-spaced.
static func _plain(text: String) -> String:
	var out := ""
	for ch in text.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "'":
			out += ch
		else:
			out += " "
	return " ".join(out.split(" ", false))


## True when Anon has not spoken in the chain for longer than split_after.
func lapsed(chain: Dictionary, now: float) -> bool:
	return now - float(chain.get("anon_clock", chain.get("last_clock", 0.0))) > split_after


func close(chain: Dictionary, reason: String) -> void:
	if chain.get("status") != "open":
		return
	chain.status = "closed"
	chain.close_reason = reason


func open_chains() -> Array:
	var out: Array = []
	for chain: Dictionary in st.chains:
		if chain.get("status") == "open":
			out.append(chain)
	return out


func open_chain_for(pony: String) -> Dictionary:
	for chain: Dictionary in open_chains():
		if pony in chain.members:
			return chain
	return {}


## Ponies in a chain other than Anon.
static func ponies(chain: Dictionary) -> Array:
	return (chain.get("members", []) as Array).filter(func (id: Variant) -> bool: return str(id) != PLAYER)


## Drops chains that never got a pony (Anon spoke and nobody answered).
func prune_empty() -> int:
	var before := (st.chains as Array).size()
	st.chains = (st.chains as Array).filter(func (chain: Dictionary) -> bool:
		return chain.get("status") == "open" or not ponies(chain).is_empty())
	return before - (st.chains as Array).size()


# --- Internals -----------------------------------------------------------------

func _split(chain: Dictionary) -> void:
	close(chain, split_reason)
	if on_close.is_valid():
		on_close.call(chain, split_reason)


## A pony who just heard the latest line of a recent open chain joins it:
## that is a group conversation, not a new one.
func _joinable(pony: String, now: float) -> Dictionary:
	var best := {}
	for chain: Dictionary in open_chains():
		if now - float(chain.get("last_clock", 0.0)) > join_window or lapsed(chain, now):
			continue
		if pony in (chain.get("last_witnesses", []) as Array):
			if best.is_empty() or float(chain.last_clock) > float(best.last_clock):
				best = chain
	return best


func _open_with_any(row: Dictionary, witnesses: Array, now: float) -> Dictionary:
	for chain: Dictionary in open_chains():
		if not witnesses.any(func (who: Variant) -> bool: return str(who) in chain.members):
			continue
		if starts_new(chain, row, "", now):
			_split(chain)
			continue
		return chain
	return {}


func _open_chain(row: Dictionary, ponies_in: Array, now: float) -> Dictionary:
	var id := int(st.get("next_chain", 1))
	st.next_chain = id + 1
	var chain := {
		"id": id,
		"source": source,
		"status": "open",
		"close_reason": "",
		"members": [PLAYER] + ponies_in,
		"witnesses": [],
		"last_witnesses": [],
		"lines": [],
		"first_line": 0,
		"last_line": 0,
		"day": int(row.get("day", 0)) + 1,
		"start": int(row.get("minute", 0)),
		"end_day": int(row.get("day", 0)) + 1,
		"end": int(row.get("minute", 0)),
		"place": str(row.get("place", "")),
		"chars": 0,
		"event": 0,
		"last_clock": now,
		"anon_clock": now,
	}
	(st.chains as Array).append(chain)
	if on_open.is_valid():
		on_open.call(chain)
	return chain
