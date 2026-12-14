extends Node
## Spike Rides Along: understanding what was said (0.4.0, the user's wish: natural language, not fixed phrases).
## The game lets each pony's own AI decide what Anon's words mean. In the same spirit, after Spike or Twilight answers
## (or 12 s after Anon speaks near them, if neither does), the latest lines go to the model from the game's AI Settings
## with one small question: do they change Spike riding on Twilight's back? One word comes back:
##   CLIMB_ON, GET_DOWN, SEND_AWAY (optionally "by Twilight"), LET_BACK or NONE.
## Refusals, jokes, maybes and unanswered requests are NONE, so the ponies' own replies decide.
## Without AI (switched off, no model set, a failed request) the old phrase lists in words.gd stand in.
## Calls are logged in the game's AI usage under "spike_ride".

const LLM := preload("res://world/ai/llm_client.gd")
const CONFIG := preload("res://world/ai/ai_config.gd")
const WORDS := preload("res://mods/spike_ride/words.gd")
const PURPOSE := "spike_ride"
const RIDER := "spike"
const MOUNT := "twilight_sparkle"
const VERDICTS := ["CLIMB_ON", "GET_DOWN", "SEND_AWAY", "LET_BACK", "NONE"]
const AFTER_PONY_S := 2.5        ## a reply may come in several lines: wait this long after the last
const AFTER_ANON_S := 12.0       ## Anon spoke and nobody answered
const KEEP_LINES := 12
const CONTEXT_LINES := 4
const ASK_WINDOW_S := 60.0       ## words fallback: a request stays open this long
const NEAR_M := 12.0

var mod: Node
var fake_model: Callable         ## tests: (system, user) -> reply text, used instead of the model
var use_ai := true               ## console "ride judge words" turns it off for the session
var last := {}                   ## the last judgment, for the console
var _llm: Node
var _lines: Array = []           ## {n, who, text, at}
var _serial := 0
var _judged := 0                 ## lines up to this serial have been judged
var _due := INF
var _clock := 0.0
var _waiting := false
var _asked_by := ""              ## words fallback
var _asked_at := -INF
const SYSTEM := """You read the latest lines of a conversation in a pony life game and report one thing only: what they mean for Spike riding on Twilight Sparkle's back. Spike is a young dragon who often sits on Twilight's back and rides along with her; Anon is the player.

Right now: %s

Answer with exactly one of these words on the first line, then nothing else:
CLIMB_ON - they have just settled that Spike gets onto Twilight's back now: Twilight invites him or agrees to it, or Spike agrees when Anon suggests it and Twilight doesn't object. Only if he isn't on her back already.
GET_DOWN - Spike should get off her back now: Anon or Twilight asks him to, or Spike says he's getting down. Only if he is on her back.
SEND_AWAY - Anon or Twilight asks Spike to leave the two of them alone, to go somewhere else, or to give them some time or space. Add "by Twilight" if it was Twilight who asked.
LET_BACK - after Spike was sent away, Anon or Twilight says he may come back or ride with Twilight again.
NONE - none of these: it was only mentioned, joked about, asked but not yet agreed, refused, about something else, or unclear."""


func setup(main: Node) -> void:
	mod = main
	if _llm == null:
		_llm = LLM.new()
		_llm.name = "SpikeRideLlm"
		_llm.status_path = ""
		add_child(_llm)


func reset() -> void:
	_lines.clear(); _judged = _serial; _due = INF; _asked_by = ""; _asked_at = -INF


## Every line actually spoken near the pair (main.gd heard()).
func add(speaker: String, text: String, audience: Array) -> void:
	if text.strip_edges().is_empty(): return
	var ours := speaker == RIDER or speaker == MOUNT
	var for_them := RIDER in audience or MOUNT in audience
	if speaker == "player" and not for_them and not bool(mod.call("near_anon", NEAR_M)): return
	if not ours and speaker != "player" and not for_them: return
	_serial += 1
	_lines.append({"n": _serial, "who": speaker, "text": text.strip_edges().left(600), "at": _clock})
	while _lines.size() > KEEP_LINES: _lines.pop_front()
	if ours: _due = _clock + AFTER_PONY_S
	elif speaker == "player": _due = minf(_due, _clock + AFTER_ANON_S) if _due > _clock else _clock + AFTER_ANON_S


func _process(delta: float) -> void:
	_clock += delta
	if _clock >= _due: judge_now()


## Judges the lines not judged yet (also called by the test).
func judge_now() -> void:
	_due = INF
	var fresh := _lines.filter(func(l: Dictionary) -> bool: return int(l.n) > _judged)
	if fresh.is_empty(): return
	if _waiting:
		_due = _clock + 2.0; return
	var upto := int(fresh.back().n)
	var earlier := _lines.filter(func(l: Dictionary) -> bool: return int(l.n) <= _judged)
	earlier = earlier.slice(maxi(0, earlier.size() - CONTEXT_LINES))
	_judged = upto
	var user := ""
	if not earlier.is_empty(): user += "Earlier lines (context only, already handled):\n" + _transcript(earlier) + "\n\n"
	user += "New lines:\n" + _transcript(fresh)
	var system := SYSTEM % str(mod.call("situation"))
	if fake_model.is_valid():
		_verdict(str(fake_model.call(system, user)), "", fresh)
		return
	var why := not_ready_reason()
	if why != "" or not use_ai:
		_words(fresh, "words (%s)" % (why if why != "" else "AI judging off"))
		return
	var config: RefCounted = CONFIG.load_config()
	_llm.configure(config.section("llm"))
	_llm.max_tokens = 400
	_waiting = _llm.complete_limited(system, [{"role": "user", "content": user}], _on_reply.bind(fresh),
		{"output_tokens": 16, "reasoning_room": 2048, "purpose": PURPOSE, "max_attempts": 2})
	if not _waiting: _words(fresh, "words (model busy)")


func _on_reply(text: String, error: String, fresh: Array) -> void:
	_waiting = false
	var raw: Variant = _llm.get("last_usage")
	if raw is Dictionary and not (raw as Dictionary).is_empty(): _record_usage(raw)
	_verdict(text, error, fresh)


func _verdict(text: String, error: String, fresh: Array) -> void:
	var word := parse(text) if error == "" else ""
	if word == "":
		_words(fresh, "words (model: %s)" % (error if error != "" else "no clear answer"))
		return
	var by := "Twilight" if word == "SEND_AWAY" and text.to_lower().contains("twilight") else "Anon"
	last = {"verdict": word, "by": by, "how": "model", "lines": fresh.size()}
	if word != "NONE": print("[spike_ride] judged %s (model)" % word)
	mod.call("judged", word, by)


## The first verdict word in the reply ("" = none).
static func parse(text: String) -> String:
	var upper := text.to_upper().replace(" ", "_").replace("-", "_")
	var best := ""
	var at := 1 << 30
	for word: String in VERDICTS:
		var i := upper.find(word)
		if i >= 0 and i < at: at = i; best = word
	return best


## Without the model: the phrase lists (0.3.0's rules).
func _words(fresh: Array, how: String) -> void:
	var riding := str(mod.get("phase")) in ["riding", "walking", "tagging"]
	var verdict := "NONE"
	var by := "Anon"
	for line: Dictionary in fresh:
		var who := str(line.who)
		var text := str(line.text)
		var lower := text.to_lower()
		if who == "player":
			if WORDS.sends_off(text) and (riding or WORDS._spike(lower) or bool(mod.call("near_anon", 15.0))): verdict = "SEND_AWAY"; by = "Anon"
			elif riding and WORDS.tells_down(text): verdict = "GET_DOWN"
			elif not riding and WORDS.anon_asks(text): _asked_by = "player"; _asked_at = _clock
		elif who == MOUNT:
			if WORDS.sends_off(text) and WORDS._spike(lower): verdict = "SEND_AWAY"; by = "Twilight"
			elif riding and WORDS.tells_down(text): verdict = "GET_DOWN"
			elif not riding and WORDS.twilight_invites(text): verdict = "CLIMB_ON"
			elif not riding and _asking() and _asked_by != MOUNT:
				if WORDS.refuses(text): _asked_by = ""
				elif WORDS.agrees(text): verdict = "CLIMB_ON"
		elif who == RIDER:
			if riding and WORDS.says_down(text): verdict = "GET_DOWN"
			elif not riding and _asking() and _asked_by == "player" and WORDS.agrees(text) and not WORDS.refuses(text): verdict = "CLIMB_ON"
			elif not riding and WORDS.spike_asks(text): _asked_by = RIDER; _asked_at = _clock
	if verdict == "CLIMB_ON": _asked_by = ""
	last = {"verdict": verdict, "by": by, "how": how, "lines": fresh.size()}
	if verdict != "NONE": print("[spike_ride] judged %s (%s)" % [verdict, how])
	mod.call("judged", verdict, by)


func _asking() -> bool:
	return _asked_by != "" and _clock - _asked_at < ASK_WINDOW_S


static func _transcript(lines: Array) -> String:
	var out := PackedStringArray()
	for line: Dictionary in lines: out.append("%s: %s" % [_name(str(line.who)), str(line.text)])
	return "\n".join(out)


static func _name(id: String) -> String:
	match id:
		"player": return "Anon"
		RIDER: return "Spike"
		MOUNT: return "Twilight"
	return id.replace("_", " ").capitalize()


## Empty when the model can be asked; otherwise why not.
static func not_ready_reason() -> String:
	var config: RefCounted = CONFIG.load_config()
	if config == null or not CONFIG.ai_enabled(config): return "AI is switched off"
	var section: Dictionary = config.section("llm")
	if str(section.get("base_url", "")).strip_edges().is_empty() or str(section.get("model", "")).strip_edges().is_empty():
		return "no AI model set"
	return ""


func _record_usage(raw: Dictionary) -> void:
	var game: Variant = mod.get("game") if mod != null else null
	if not game is Node or not is_instance_valid(game) or (game as Node).get("world_context") == null: return
	var story: Variant = (game as Node).world_context.get("story")
	if story != null and story.has_method("record_usage"): story.record_usage(PURPOSE, raw)
