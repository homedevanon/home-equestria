extends RefCounted
## In-memory BM25 over one pony's witnessed speech. The store drops this index on
## close/restore/rollback. Each query extends it only up to the pre-turn cutoff.
const STOP := ["the", "and", "for", "with", "what", "when", "where", "who", "does", "did", "about", "that", "this", "have", "was", "are", "you", "your", "our", "remember", "memory", "lore", "search",
	"how", "can", "could", "would", "will", "please", "tell", "said", "were", "then", "again", "last", "time", "hello", "hey", "yes", "let", "just", "some", "something", "anything", "really", "like"]
const FILLER := ["alright", "always", "actually", "curious", "discussion", "doing", "don", "guess",
	"here", "huh", "let", "maybe", "reminisce", "sounds", "taking", "wanna", "wondering"]
# Routine directions and salutations supply little evidence by themselves.
const ROUTINE := ["beautiful", "close", "door", "evening", "follow", "goodbye", "goodnight",
	"lead", "meant", "morning", "night"]
const MEETINGS := preload("res://mods/pony_memory/recall_meetings.gd")
# The variety filter already has the game's conversational stop words.
static var common_words := preload("res://world/ai/dialogue_variety.gd").STOP_WORDS.split(" ")
static var _ignored: Dictionary = _ignored_words()
const MIN_SCORE := 4.0
const MAX_SPAN := 20
var actor := ""
var cutoff := 0
var lines: Array[Dictionary] = []
var postings := {} # term -> {chronological row index: occurrences}
var total_words := 0
var scene := 0
var scene_place := ""
var separators := RegEx.create_from_string("[^a-z0-9]+")

## Constant query exclusions only. Routine words and names can be useful to
## another query. The unfiltered word counts below still determine BM25 scores.
static func _ignored_words() -> Dictionary:
	var result := {}
	for word: String in STOP: result[word] = true
	for word: String in FILLER: result[word] = true
	for word: String in common_words: result[word] = true
	return result

func _words(text: String) -> PackedStringArray:
	return separators.sub(text.to_lower(), " ", true).split(" ", false)

func _append(row: Dictionary) -> void:
	var place := str(row.place)
	if not lines.is_empty():
		var prev: Dictionary = lines.back()
		var gap := int(row.minute) - int(prev.minute)
		if row.day != prev.day or gap < 0 or gap > 12 or (place != "" and scene_place != "" and place != scene_place):
			scene += 1
			scene_place = ""
	if place != "": scene_place = place
	var words := _words("%s %s %s %s" % [row.text, row.speaker, row.listener, place])
	var index := lines.size()
	for word: String in words:
		if word.length() <= 2 or _ignored.has(word): continue
		if not postings.has(word): postings[word] = {}
		var hits: Dictionary = postings[word]
		hits[index] = int(hits.get(index, 0)) + 1
	row["at_minute"] = MEETINGS.minute_of(row)
	row["word_count"] = words.size()
	row["scene"] = scene
	total_words += words.size()
	lines.append(row)

## When a casual remark matches only one unusual word, its surrounding speech
## must also match a different cue word before we revive the subject.
func _supported_nearby(anchor: int, terms: Array[String], before_minute: int) -> bool:
	for term in terms:
		var hits: Dictionary = postings.get(term, {})
		if hits.is_empty() or hits.has(anchor): continue
		for i in range(maxi(0, anchor-3), mini(lines.size(), anchor+4)):
			if hits.has(i) and lines[i].scene == lines[anchor].scene and int(lines[i].at_minute) < before_minute:
				return true
	return false

func select(store: RefCounted, pony: String, cue: String, before: int, before_minute: int, display_name: String) -> Array:
	var terms: Array[String] = []
	var name_words := _words(pony + " " + display_name)
	var cue_words := _words(cue)
	var phrase := " " + " ".join(cue_words) + " "
	var explicit := "remember" in cue_words or "promise" in cue_words or "promised" in cue_words \
		or " you said " in phrase or " you mentioned " in phrase or " last time " in phrase or " we made a date " in phrase
	for word: String in cue_words:
		if not explicit and word in ROUTINE: continue
		if word.length() > 2 and not _ignored.has(word) and word not in name_words and word not in terms:
			terms.append(word)
		if terms.size() == 16: break
	if terms.is_empty(): return []
	if actor != pony or before < cutoff:
		lines.clear(); postings.clear(); total_words = 0; cutoff = 0; scene = 0; scene_place = ""
	actor = pony
	if before > cutoff:
		for row: Dictionary in store.witnessed_speech_between(pony, cutoff, before):
			_append(row)
		cutoff = before
	if lines.is_empty(): return []
	var scores := {}
	var matches := {}
	var distinctive := {}
	# Use the witness's vocabulary to recognise a rare detail even in a long question.
	var rare_idf := 0.75 * log(1.0 + lines.size())
	var mean_length := float(total_words) / lines.size()
	for term: String in terms:
		var hits: Dictionary = postings.get(term, {})
		var idf := log(1.0 + (lines.size() - hits.size() + 0.5) / (hits.size() + 0.5))
		for i: int in hits:
			if int(lines[i].at_minute) >= before_minute: continue
			if idf >= rare_idf and (explicit or terms.size() == 1 or (term.length() >= 9 and hits.size() == 1)):
				distinctive[i] = true
			if idf >= 1.0: matches[i] = int(matches.get(i, 0)) + 1
			var tf := int(hits[i])
			var norm := 1.2 * (0.25 + 0.75 * int(lines[i].word_count) / maxf(1.0, mean_length))
			scores[i] = float(scores.get(i, 0.0)) + idf * 2.2 * tf / (tf + norm)
	var first := -1
	var threshold := minf(MIN_SCORE, 0.65 * log(1.0 + lines.size()))
	# An ordinary remark needs overlapping subject matter. A deliberate callback
	# can identify an episode with fewer words (e.g. a name in a long question).
	var needed := 2
	if not explicit: needed = maxi(needed, ceili(0.5 * terms.size()))
	var best := threshold
	for i: int in scores:
		if int(matches.get(i, 0)) < needed:
			if not distinctive.has(i): continue
			if not explicit and terms.size() > 1 and not _supported_nearby(i, terms, before_minute): continue
		var score := float(scores[i])
		if score > best or (score == best and i > first):
			best = score; first = i
	if first < 0: return []
	# Two strong hits can bracket the reason a visit happened. Keep both anchors
	# and examine the middle; a single hit gets its own surrounding exchange.
	var other := first
	var support := maxf(threshold, 0.6 * best)
	for i in range(maxi(0, first-MAX_SPAN), mini(lines.size(), first+MAX_SPAN+1)):
		if i == first or lines[i].scene != lines[first].scene or absi(int(lines[i].minute)-int(lines[first].minute)) > 60: continue
		var score := float(scores.get(i, 0.0))
		if score >= support:
			support = score; other = i
	var center := floori((first + other) / 2.0)
	# Priority order for the byte budget. The caller renders the selected rows
	# chronologically with journal timestamps, even when a long line is omitted.
	var selected: Array = [lines[first]]
	if other != first: selected.append(lines[other])
	for offset: int in [0, 1, -1, 2, -2, 3]:
		var i := center + offset
		if i >= 0 and i < lines.size() and int(lines[i].at_minute) < before_minute and i != first and i != other and lines[i].scene == lines[first].scene:
			selected.append(lines[i])
	return selected
