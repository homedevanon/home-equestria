extends "res://mods/tease_shove/main.gd"
## Shove improvements from devanon: a patch for Anon's Tease & Discomfort Shove 2.2.1. His pack
## ships unchanged; this script extends his main.gd (mod.json "extends"), so his entry node runs
## with these rules. Only the decision of WHEN to shove changes; the shove itself, his three
## settings (L key since his later 2026-11-08 pack, and the Settings tab), the per-pony cooldowns and Rainbow Crash stay his.
##
## Why: 2.2.1 shoved without a reason from Anon. In "Get shoved a lot" an annoyed or angry mood
## alone gave a hard shove whatever Anon said (her mood is often about someone else), and a
## friendship or romance drop alone shoved. Tease words, pushback lines and uncomfortable thoughts
## were substring matches ("short" in "shortly", "plot" in "plotting", "butt" in "button", "mean"
## in "meaning"), so "Get shoved sometimes" fired on ordinary lines too. Anon's line counted as
## context for 120 s, for any pony, and an old stored mood could stand in for her reaction.
##
## Now a shove needs BOTH:
## 1. a cause from Anon: his own line, said to her in the last 20 s, holding a tease or insult
##    word (whole words only), or her reply pushing back at him ("quit it", "stop teasing",
##    "you jerk" ...) in a sentence that names nobody else. "Get shoved sometimes" takes only an
##    outright insult.
## 2. a visible uncomfortable reaction from her, from this reply: an annoyed, flustered or hurt
##    mood or face, a blush, an uncomfortable thought, pushing back at a tease, or a friendship /
##    romance drop (-1, or -2 in "Get shoved"). "Get shoved a lot" also counts stammering.
## An annoyed reaction (or a big drop with pushback) gives his hard shove, anything else his
## light one. Logs are English and off; LOG = true or the launch option `-- --shove-log` turns
## them on. No per-frame work is added: everything runs once per pony reply.

const LOG := false
const LINE_FRESH := 20.0      # Anon's line counts as the cause this long
const NOTE_FRESH := 20.0      # a stored mood / thought counts only when this new (seconds)
## "you're (so / such a / a little ...) " before a word.
const YOU_ARE := "(?:you'?re|you are|ur)(?: (?:so|too|kinda|pretty|really|such|a|an|little|total|big))* "
const YOU_NOUN := "(?:you|you big|you little|what a|such a) "

## Regex fragments, matched as whole words on lower-case text with plain apostrophes.
const TEASE_WORDS: Array[String] = [
	"scaredy(?: ?cat)?", "egg ?head", "slow ?poke", "drama queen", "party pooper", "marshmallow",
	"shorty", "short ?stack", "dorky?", "nerdy?", "klutz", "air ?head", "butt ?head", "chubby",
	"blushing", "kiss me", "bawk",
	"(?:nice|cute|big|fat|sexy|great) (?:flank|butt|plot|rump)", "your (?:butt|plot|rump)",
	YOU_ARE + "(?:short|tiny|small|chubby|chicken|baby|weirdo|nerd|dork|klutz|slowpoke)",
	YOU_NOUN + "(?:chicken|weirdo|nerd|dork|klutz|slowpoke)",
	"chicken(?:ed)? out",
]
const INSULT_WORDS: Array[String] = [
	"stupid", "dumb", "dummy", "idiot(?:ic)?", "moron(?:ic)?", "ugly", "hideous", "useless",
	"worthless", "pathetic", "liar", "loser", "jerk", "freak", "weirdo", "fatso", "shut up",
	"hate you", "screw you", "you suck", "blank ?-?flank", "(?:moon|sun) ?-?butt", "rainbow ?-?crash",
	YOU_ARE + "(?:fat|annoying|boring|lame|gross|mean|rude|creepy)",
]
const PUSHBACK_WORDS: Array[String] = [
	"quit it", "stop it", "cut it out", "knock it off", "stop that", "quit that",
	"please stop(?: it| that| teasing)", "stop teasing", "quit teasing", "(?:don't|dont|do not) tease",
	"back off", "hands off", "take that back", "how dare you", "excuse you", "not funny",
	"leave me alone", "shut up", "(?:don't|dont|do not) talk to me",
	"you (?:big )?(?:jerk|dork|dummy|idiot|meanie|creep|brute)", "meanie", "pervert", "personal space",
	"how rude", "(?:that was|that's|that is|so|very) rude", "(?:that was|that's|that is|so) mean",
	"(?:that was|that's|that is) not nice",
]
const DISCOMFORT_WORDS: Array[String] = [
	"teas(?:e|ed|es|ing)", "fluster(?:ed|ing|s)?", "embarrass(?:ed|es|ing)?", "blush(?:ed|es|ing)?",
	"uncomfortable", "awkward", "annoy(?:ed|ing|s)?", "rude", "(?:so|being|was|is) mean",
	"mean to me", "(?:the|some) nerve", "cheeky", "too far", "crossed (?:a|the) line",
	"mock(?:ed|ing|s)?", "taunt(?:ed|ing|s)?", "offen(?:ded|sive)", "insult(?:ed|ing|s)?",
	"creep(?:y)?", "boundar(?:y|ies)", "personal space", "smug", "pushing his luck", "hurtful", "upset",
]
## Names that make a pushback sentence about someone else ("Spike, quit it!"); every pony the
## director knows by name counts as well.
const OTHERS: Array[String] = ["spike", "gummy", "angel", "owlowiscious", "opal", "tank", "winona",
	"discord", "philomena", "peewee", "starlight", "trixie"]
## Director contexts that are not Anon's doing: the "he has been quiet" nudge and her own farewell.
const NOT_HIS_DOING: Array[String] = ["has been quiet since your last reply", "[your situation, not spoken dialogue]"]
## Words that turn a sentence of Anon's to her ("you dork"); a tease word in a longer sentence
## without them is about someone or something else ("Spike is being such a dork today").
const TO_HER: Array[String] = ["you", "your", "ya", "u", "ur", "yourself"]
## Words that make a pushback sentence of hers about a third pony when she never says "you".
const THIRD_PERSON: Array[String] = ["he", "she", "they", "him", "her", "them", "his", "hers", "their", "theirs"]

## The last decision, for tests and the log: {"pid", "shove": bool, "why"}.
var last_decision: Dictionary = {}
var _log_on := LOG
var _tease_words: RegEx
var _insult_words: RegEx
var _pushback_words: RegEx
var _discomfort_words: RegEx
var _sentences := RegEx.new()
var _word := RegEx.new()
var _spaces := RegEx.new()
var _of_a_thing := RegEx.new()

func _ready() -> void:
	_log_on = LOG or OS.get_cmdline_user_args().has("--shove-log")
	_tease_words = _words(TEASE_WORDS)
	_insult_words = _words(INSULT_WORDS)
	_pushback_words = _words(PUSHBACK_WORDS)
	_discomfort_words = _words(DISCOMFORT_WORDS)
	_sentences.compile("[^.!?]+[.!?]*")
	_word.compile("[a-z]+")
	_spaces.compile("\\s+")
	_of_a_thing.compile("(?:^|[^a-z])(?:this|that|the|these|those|my|his|their|its|our) $")
	super()

static func _words(fragments: Array[String]) -> RegEx:
	return RegEx.create_from_string("(?<![a-z0-9])(?:" + "|".join(PackedStringArray(fragments)) + ")(?![a-z0-9])")

# ------------------------------------------------------------- the decision
func _on_reply(pid: String, text: String) -> void:
	if pid.is_empty() or text.is_empty(): return
	_last_reply[pid] = {"text": text, "at": _now(), "line": _line_to(pid), "to_anon": _answers_anon(pid)}
	_evaluate(pid)

func _evaluate(pid: String) -> void:
	var row: Variant = _last_reply.get(pid)
	if not (row is Dictionary): return
	var info: Dictionary = row
	var line := str(info.get("line", ""))
	var reply_raw := str(info.get("text", ""))
	var reply := _plain(reply_raw)
	var insult := _aimed_at_her(_insult_words, line, pid)
	var tease := insult or _aimed_at_her(_tease_words, line, pid)
	var pushback := bool(info.get("to_anon", false)) and _pushes_back(reply, pid)
	var cause := ""
	if _mode == MODE_SOMETIMES:
		if insult: cause = "insult"
	elif tease: cause = "insult" if insult else "tease"
	elif pushback: cause = "she pushes back at Anon"
	if cause.is_empty():
		_decide(pid, false, "nothing Anon said to her calls for it"); return
	# The pony is looked up only now (audit 2026-11-20): for a speaker more than 6 m away
	# _pony_by_id() walks the whole scene tree in script, and this runs twice for every line Anon
	# overhears. Most lines give no cause, and no cause never shoved, so the decision is the same.
	var pony := _pony_by_id(pid)
	if pony == null:
		_decide(pid, false, "pony not found"); return
	if _cooldown(pid):
		_decide(pid, false, "cooldown"); return
	var dist := _horizontal(pony.global_position, _feet())
	if dist > REACH:
		_decide(pid, false, "%.1f m away" % dist); return
	var imp := _impression_for(pid)
	var mood := str(imp.get("mood", "")).to_lower()
	var thought := _plain(str(imp.get("thought", "")))
	var drop := mini(_as_int(imp.get("friendship")), _as_int(imp.get("romance")))
	var face := _face_from_text(reply_raw)
	if face.is_empty(): face = mood
	var annoyed := mood in ANNOYED or face in ANNOYED
	var thought_bad := _found(_discomfort_words, thought)
	var signs := PackedStringArray()
	if annoyed: signs.append("annoyed")
	if mood in FLUSTERED or face in FLUSTERED: signs.append("flustered")
	if mood in HURT or face in HURT: signs.append("hurt")
	if _blushing(pony): signs.append("blushing")
	if thought_bad: signs.append("uncomfortable thought")
	if pushback and (tease or insult): signs.append("pushes back")
	if drop <= (-2 if _mode == MODE_NORMAL else -1): signs.append("friendship drop %d" % drop)
	if _mode == MODE_A_LOT and _stammer.search(reply) != null: signs.append("stammers")
	if signs.is_empty():
		_decide(pid, false, "%s, but she took it calmly" % cause); return
	var heavy := annoyed or (drop <= -2 and (thought_bad or pushback))
	_try_shove(pony, pid, heavy, "%s; %s" % [cause, ", ".join(signs)])

## The line Anon said to this pony in the last LINE_FRESH seconds ("" when her reply answers
## nothing he said: another pony's turn, her own greeting, ambient chatter).
func _line_to(pid: String) -> String:
	if _now() - _player_line_at > LINE_FRESH or not is_instance_valid(_director): return ""
	var current: Variant = _director.get("_current")
	var listener: Variant = _director.get("_listener_id")
	var said: Variant = _director.get("_player_text")
	if current == null or listener == null or said == null:
		return _plain(_player_line)   # a director without these fields: his fresh line
	if str(current) != pid or str(listener) != "player": return ""
	return _plain(str(said))

## True when this reply of hers is spoken to Anon, answering his words or his touch.
func _answers_anon(pid: String) -> bool:
	if not is_instance_valid(_director): return false
	var current: Variant = _director.get("_current")
	var listener: Variant = _director.get("_listener_id")
	if current == null or listener == null: return _now() - _player_line_at <= LINE_FRESH
	if str(current) != pid or str(listener) != "player": return false
	var proactive: Variant = _director.get("_proactive_turn")
	if proactive is bool and proactive: return false
	var said: Variant = _director.get("_player_text")
	var touch: Variant = _director.get("_physical_context")
	var spoke := said is String and not str(said).strip_edges().is_empty() and _now() - _player_line_at <= LINE_FRESH
	if spoke: return true
	if not (touch is String) or str(touch).is_empty(): return false
	var context := str(touch).to_lower()
	for marker: String in NOT_HIS_DOING:
		if context.contains(marker): return false
	return true

## A pushback phrase in a sentence of hers that names nobody else and is not about a third
## pony ("she was so rude to me" without "you" is about someone else).
func _pushes_back(reply: String, pid: String) -> bool:
	if _pushback_words.search(reply) == null: return false
	for sentence: RegExMatch in _sentences.search_all(reply):
		var text := sentence.get_string()
		if _pushback_words.search(text) == null or _about_a_third(text): continue
		# Names are looked for outside the phrase itself: "you big jerk" names no Big McIntosh.
		if not _names_someone_else(_pushback_words.sub(text, " ", true), pid): return true
	return false

## True when a sentence speaks of he / she / they and never says "you".
func _about_a_third(sentence: String) -> bool:
	var third := false
	for m: RegExMatch in _word.search_all(sentence):
		var word := m.get_string()
		if word in TO_HER: return false
		if word in THIRD_PERSON: third = true
	return third

## A tease or insult word in Anon's line that is aimed at her: in a sentence that speaks to her
## ("you", her name, or a bare call such as "Blank flank!"), names nobody else and is not said of
## a thing ("this stupid rain", "my dumb luck").
func _aimed_at_her(words: RegEx, line: String, pid: String) -> bool:
	if line.is_empty() or words.search(line) == null: return false
	var own := _first_name(pid)
	for sentence: RegExMatch in _sentences.search_all(line):
		var text := sentence.get_string()
		var aimed := false
		for hit: RegExMatch in words.search_all(text):
			if _of_a_thing.search(text.left(hit.get_start())) == null:
				aimed = true
				break
		if not aimed or _names_someone_else(words.sub(text, " ", true), pid): continue
		var said := {}
		var count := 0
		for m: RegExMatch in _word.search_all(text):
			said[m.get_string()] = true
			count += 1
		if count <= 3 or (not own.is_empty() and said.has(own)): return true
		for word: String in TO_HER:
			if said.has(word): return true
	return false

func _names_someone_else(sentence: String, pid: String) -> bool:
	var words := {}
	for m: RegExMatch in _word.search_all(sentence): words[m.get_string()] = true
	var own := _first_name(pid)   # "Twilight" said to Twilight Sparkle names no Twilight Velvet
	for other: String in OTHERS:
		if other != own and words.has(other): return true
	var chars: Variant = _director.get("characters") if is_instance_valid(_director) else null
	if not (chars is Dictionary): return false
	for id: Variant in chars:
		if str(id) == pid: continue
		var row: Variant = (chars as Dictionary)[id]
		var profile: Variant = (row as Dictionary).get("profile") if row is Dictionary else null
		var full: Variant = (profile as Dictionary).get("name") if profile is Dictionary else null
		if not (full is String): continue
		var first := str(full).to_lower().get_slice(" ", 0)
		if first.length() >= 3 and first != own and words.has(first): return true
	return false

## Her own first name, lower case, from the director's roster ("" when unknown).
func _first_name(pid: String) -> String:
	var chars: Variant = _director.get("characters") if is_instance_valid(_director) else null
	var row: Variant = (chars as Dictionary).get(pid) if chars is Dictionary else null
	var profile: Variant = (row as Dictionary).get("profile") if row is Dictionary else null
	var full: Variant = (profile as Dictionary).get("name") if profile is Dictionary else null
	return str(full).to_lower().get_slice(" ", 0) if full is String else ""

## Her impression for THIS reply: the director's pending one only while it is her turn, else a
## stored mood / thought only when it was just written (the commit right after her line).
func _impression_for(pid: String) -> Dictionary:
	if is_instance_valid(_director):
		var current: Variant = _director.get("_current")
		var pending: Variant = _director.get("_pending_impression")
		if pending is Dictionary and not (pending as Dictionary).is_empty() and (current == null or str(current) == pid):
			return pending
	if is_instance_valid(_impressions):
		var notes: Variant = _impressions.get("notes")
		var entry: Variant = (notes as Dictionary).get(pid) if notes is Dictionary else null
		if entry is Dictionary:
			var note: Dictionary = entry
			var now := Time.get_unix_time_from_system()
			var out := {}
			if now - _seconds(note.get("mood_at")) <= NOTE_FRESH: out["mood"] = note.get("mood", "")
			if now - _seconds(note.get("thought_at")) <= NOTE_FRESH: out["thought"] = note.get("thought", "")
			return out
	return {}

## His Settings tab describes each setting; these say what the settings do with this patch.
func _mode_help(mode: String) -> String:
	match mode:
		MODE_A_LOT:
			return "A pony shoves you when you tease or insult her, or she pushes back at something you did, and she reacts uncomfortably: annoyed, flustered, hurt, blushing, stammering or liking you a little less. 2 minute cooldown per pony. (Shove improvements from devanon)"
		MODE_NORMAL:
			return "The same causes, but she needs a clear reaction: stammering alone or a small friendship dip is not enough, and each pony waits longer before shoving again. (Shove improvements from devanon)"
		MODE_SOMETIMES:
			return "Only an outright insult she takes badly ends in a shove, for example calling Rainbow Dash Rainbow Crash. Normal conversations never end in a shove. (Shove improvements from devanon)"
	return ""

static func _seconds(value: Variant) -> float:
	return float(value) if value is int or value is float else 0.0

func _plain(text: String) -> String:
	var out := _strip_tags(text).to_lower().replace("’", "'").replace("‘", "'")
	return _spaces.sub(out, " ", true).strip_edges()

static func _found(words: RegEx, text: String) -> bool:
	return not text.is_empty() and words.search(text) != null

func _decide(pid: String, shove: bool, why: String) -> void:
	last_decision = {"pid": pid, "shove": shove, "why": why}
	if _log_on: print("[shove_improvements] %s: %s (%s)" % [pid, "shove" if shove else "no shove", why])

func _say(text: String) -> void:
	if _log_on: print("[shove_improvements] " + text)

# ------------------------------------------- his shove, unchanged apart from quiet English logs
func _try_shove(pony: CharacterBody3D, pid: String, heavy: bool, why: String) -> void:
	if why.begins_with("Rainbow Crash"): why = "Rainbow Crash"   # his reason text is German
	if _cooldown(pid):
		_decide(pid, false, "cooldown"); return
	if not _pending.is_empty() or not _shove.is_empty():
		_decide(pid, false, "another shove is under way"); return
	if pony.has_method("is_held") and bool(pony.call("is_held")):
		_decide(pid, false, "she is being carried"); return
	var sleeping: Variant = pony.get("sleeping")
	if sleeping is bool and sleeping:
		_decide(pid, false, "she is asleep"); return
	_cooldowns[pid] = _cooldown_seconds()

	var spec: Dictionary = ANGRY_PUSH if heavy else FLUSTER_PUSH
	var expr: Variant = pony.get("expressions")
	if not heavy and expr is RefCounted and expr.has_method("fluster"):
		expr.call("fluster", 3.5, true)
	var boop: Variant = pony.get("boop_node")
	if not heavy and boop is Node and (boop as Node).has_method("sustain_blush"):
		(boop as Node).call("sustain_blush", 0.9)
	if pony.has_method("gesture"):
		pony.call("gesture", "hoofraise")
	if pony.has_method("face_direction"):
		var to_anon := _feet() - pony.global_position
		to_anon.y = 0.0
		if to_anon.length_squared() > 0.01:
			pony.call("face_direction", to_anon.normalized())
	var posture: Variant = pony.get("posture")
	if posture is RefCounted and bool(posture.call("active")):
		pony.call("request_posture", "stand")
	_vocal(pony, heavy)
	_pending = {
		"pony": pony, "pid": pid, "heavy": heavy,
		"left": float(spec.windup), "timeout": 3.0,
	}
	_decide(pid, true, ("hard: " if heavy else "light: ") + why)

func _step_pending(delta: float) -> void:
	if _pending.is_empty(): return
	var pony: Variant = _pending.pony
	if not (pony is CharacterBody3D and is_instance_valid(pony)):
		_pending = {}; return
	var posture: Variant = (pony as CharacterBody3D).get("posture")
	var sitting: bool = posture is RefCounted and bool(posture.call("active"))
	_pending.timeout -= delta
	var expired: bool = float(_pending.timeout) <= 0.0
	if not expired:
		var dist_now := _horizontal((pony as CharacterBody3D).global_position, _feet())
		if dist_now > REACH + 1.0:
			_say("%s: wind-up dropped, Anon is %.1f m away" % [str(_pending.pid), dist_now])
			_pending = {}; return
		if pony.has_method("is_held") and bool(pony.call("is_held")):
			_say("%s: wind-up dropped, she is being carried" % str(_pending.pid))
			_pending = {}; return
		if sitting: return
		if not _player_can_be_shoved(): return
		_pending.left -= delta
		if _pending.left > 0.0: return
	var heavy := bool(_pending.heavy)
	var pid := str(_pending.pid)
	_pending = {}
	if expired and sitting:
		if not _player_can_be_shoved():
			_say("%s: wind-up dropped, Anon cannot be shoved now" % pid)
			return
		_say("%s: shoves from sitting after 3 s" % pid)
	_execute_shove(pony as CharacterBody3D, pid, heavy)

func _execute_shove(pony: CharacterBody3D, pid: String, heavy: bool) -> void:
	var body := _motion_body()
	if body == null:
		_say("%s: no player body to shove" % pid)
		return
	var spec: Dictionary = ANGRY_PUSH if heavy else FLUSTER_PUSH
	var push := body.global_position - pony.global_position
	push.y = 0.0
	if push.length_squared() < 0.001:
		push = -body.global_basis.z; push.y = 0.0
	push = push.normalized()
	var seat: Variant = _player.get("seat")
	if seat != null and _player.has_method("stand_up"):
		_player.call("stand_up")
	if pony.has_method("face_direction"): pony.call("face_direction", push)
	if pony.has_method("lunge"): pony.call("lunge", push * LUNGE_SPEED, LUNGE_SECONDS)
	SOUNDS.play_at(pony, "prop_impact", body.global_position + Vector3.UP * 0.9)
	_haptic()
	if BUCK_ON_BIG_ANGER and heavy and _player.has_method("receive_buck"):
		_player.call("receive_buck", push * 6.0 + Vector3.UP * 2.5)
		_say("%s bucks Anon over" % pid)
		return
	var vp := get_viewport()
	var vr: bool = vp != null and vp.use_xr
	var origin: XROrigin3D = null
	if vr:
		origin = _xr_origin_for(_player)
	_shove = {
		"body": body, "dir": push, "speed": float(spec.speed),
		"left": float(spec.seconds), "span": float(spec.seconds), "jolt": float(spec.jolt),
		"from": body.global_position,
	}
	# The hop (lift) only on desktop: in VR a vertical jolt would pull at the head.
	if float(spec.lift) > 0.0 and origin == null:
		body.velocity.y = maxf(body.velocity.y, float(spec.lift))
	_flinch(float(spec.jolt))
	_say("%s shoves Anon (about %.1f m)" % [pid, float(spec.speed) * float(spec.seconds) / 3.0])

func _step_shove(delta: float) -> void:
	if _shove.is_empty(): return
	var body: Variant = _shove.body
	if not (body is CharacterBody3D and is_instance_valid(body)):
		_shove = {}; return
	var left := maxf(0.0, float(_shove.left) - delta)
	_shove.left = left
	var t := left / maxf(0.0001, float(_shove.span))
	var v := float(_shove.speed) * t * t
	var dir: Vector3 = _shove.dir
	var cb := body as CharacterBody3D
	var vp := get_viewport()
	var vr: bool = vp != null and vp.use_xr
	var origin: XROrigin3D = null
	if vr:
		origin = _xr_origin_for(_player)
	if origin != null:
		# VR: move the play space; the XR body follows its origin.
		origin.global_position += dir * (v * delta)
	else:
		if vr and not bool(_shove.get("origin_warned", false)):
			_shove.origin_warned = true
			_say("VR without an XROrigin: falling back to body velocity")
		cb.velocity = Vector3(dir.x * v, cb.velocity.y, dir.z * v)
		cb.move_and_slide()
	var jolt := float(_shove.jolt)
	if jolt > 0.0 and is_instance_valid(_player) and "_pitch" in _player:
		_player.set("_pitch", clampf(float(_player.get("_pitch")) - (jolt / float(_shove.span)) * delta, -1.4, 1.4))
	if left <= 0.0:
		_say("shove done (%s): Anon moved %.2f m" % ["XROrigin" if origin != null else "body velocity", _horizontal(cb.global_position, _shove.from)])
		_shove = {}


## His 2.2.1 cleanup at quit (from _exit_tree) tests `page is Node` first, and a Settings page freed
## before the mod logs "Left operand of 'is' is a previously freed instance". Same cleanup, with
## the freed check first.
func _clear_injected_settings() -> void:
	for entry: Dictionary in _injected_settings:
		var page: Variant = entry.get("page")
		if not is_instance_valid(page) or not page is Node: continue
		var node: Node = page
		for key: String in ["tease_ui", "tease_button"]:
			var item: Variant = node.get_meta(key) if node.has_meta(key) else null
			if is_instance_valid(item) and item is Node: (item as Node).queue_free()
		for key: String in ["tease_tab", "tease_ui", "tease_button"]:
			if node.has_meta(key): node.remove_meta(key)
	_injected_settings.clear()
