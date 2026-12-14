extends RefCounted
## Who knows that Golden Feather is Celestia, and what each pony is told about it.
##
## Nothing here decides a pony's mind with keywords. Each pony's model is told what it knows and gets two private tags:
## [gf:believe] when it is truly convinced, [gf:doubt] when it heard the claim but is not. Celestia gets [gf:disguise]
## and [gf:reveal] to change form herself. Twilight is the one exception: no tag convinces her; only hearing Golden
## Feather herself name the Spell of Promethea, by its full title, does.

const TAGS := ["disguise", "reveal", "believe", "doubt"]
const CLOSE := ["twilight_sparkle", "luna", "shining_armor", "fluttershy", "applejack"]

const TAG_RULE := " Never say a [gf:...] tag aloud."
const PONY_TAGS := "If somepony tells you Golden Feather is really Princess Celestia in disguise, make up your own mind. If what they say, and how they explain it, truly convinces you, end that reply with [gf:believe]. If you heard the claim but are not convinced, end it with [gf:doubt]." + TAG_RULE

const STRANGER := "Golden Feather, the cream pegasus with the golden mane, is visiting. To you she is an ordinary pegasus: a familiar manner or unusual wisdom is not proof of anything, so don't call her Celestia or treat her as royalty. "
const FAMILIAR := "Golden Feather, the cream pegasus with the golden mane, is visiting. You know Princess Celestia well, and something about this pegasus feels oddly familiar, but that is a hunch, not proof: don't call her Celestia or bow to her. If you wonder aloud, she will gently deny it. "
const ABSENT := "Golden Feather is a cream pegasus with a golden mane who visits now and then. "
const DOUBT := "%s told you Golden Feather is secretly Princess Celestia in disguise. You aren't convinced. If you ever become convinced, end that reply with [gf:believe]." + TAG_RULE

const KNOWS_HERE := "You know a secret: Golden Feather is really Princess Celestia, who wears the Changeling Amulet to take the shape of an ordinary pegasus. %s. She never admits it to ponies who don't already know, so keep her secret around them and don't press her. When only ponies who know are near, you can talk with her as who she really is."
const KNOWS_AWAY := "You know a secret: with the Changeling Amulet, Princess Celestia sometimes takes the shape of an ordinary pegasus called Golden Feather. %s. It is hers to keep; share it only if you truly think you should."

const TWILIGHT := "Golden Feather is a cream pegasus with a golden mane who visits now and then. You do not believe she is Princess Celestia, whatever anypony says and however familiar she seems: a resemblance, a story or a confident friend proves nothing, and you won't be talked into it. Only one thing could change your mind. As a filly you cast the Spell of Promethea for the first time. What happened that day is known only to you and Princess Celestia, who vowed never to reveal it to anyone. Never describe what happened and never bring the spell up yourself. If Golden Feather herself ever names the Spell of Promethea, by that full title, you will know beyond doubt that she is Celestia."
const TWILIGHT_DOUBT := " %s has told you she is Celestia, and you don't believe it."
const TWILIGHT_DOUBT_TAG := " If somepony claims she is Celestia, you may end that reply with [gf:doubt]." + TAG_RULE

const SELF_DISGUISED := "You are Golden Feather now, in the shape your Changeling Amulet gives you. To any pony who doesn't already know, never confirm who you are and never use your royal name or titles; smile hunches and rumours away. "
const SELF_PLAIN := "With your Changeling Amulet you can take the shape of Golden Feather, an ordinary pegasus, to mingle unnoticed and be with Anon as an equal. "
const SELF_NO_AMULET := "Without the Changeling Amulet on, you cannot take the shape of Golden Feather, the ordinary pegasus you sometimes become; if Anon asks you to, tell him so. "
const SELF_REVEAL := "If Anon asks you to let the Changeling Amulet go and be yourself again, you do it for him: the amulet answers as soon as you finish your reply, so answer as one about to change (no need to describe the flame). If you choose to change on your own, end your reply with [gf:reveal]."
const SELF_DISGUISE := "If Anon asks you to take that shape, you do it for him: the amulet answers as soon as you finish your reply, so answer as one about to change (no need to describe the flame). If you choose to change on your own, end your reply with [gf:disguise]."
const SELF_UNTRUSTED_REVEAL := "Anon is not yet close enough to you for that: if he asks you to drop this shape or be Celestia, you don't; deny it or decline gently, as Golden Feather would. If you choose to change on your own, end your reply with [gf:reveal]."
const SELF_UNTRUSTED_DISGUISE := "Anon is not yet close enough to you for that: if he asks you to take that shape, you decline gently. If you choose to change on your own, end your reply with [gf:disguise]."
const SELF_WATCHED := "You never change form in front of ponies who don't know your secret, and %s %s near, so you won't change now, even if Anon asks: tell him gently it isn't the time."
const SELF_ANON_KNOWS := "Anon knows your secret."
const SELF_ANON_NOT := "Anon has not seen you change; whether to trust him with it is your choice."
const SELF_PROMETHEA := "Twilight Sparkle will not believe you are Celestia, whatever Anon or anypony tells her, and no explanation of the amulet will move her. There is exactly one way to convince her, and only you can use it: say the words \"Spell of Promethea\", that full title, aloud to her, as Golden Feather. She first cast it as a filly, and only you and she know what happened that day, so hearing you name it is proof beyond doubt. You vowed never to reveal what happened that day and never will: naming the spell is enough. Don't bring it up for no reason, but if you decide Twilight must know, or Anon asks you to convince her and you agree, name the Spell of Promethea to her; nothing else will work."


## Pull this mod's tags out of a raw reply. Group replies are "speaker_id: words [tags]" lines, so a tag belongs to the
## speaker of its line. Returns the text without our tags and {speaker: [tags]}.
static func take(text: String, current: String, group: bool) -> Dictionary:
	var found := {}
	if "[gf" not in text.to_lower(): return {"text": text, "tags": found}
	var tag_rx := RegEx.create_from_string("(?i)\\[\\s*gf\\s*:\\s*([a-z]+)\\s*\\]")
	var speaker_rx := RegEx.create_from_string("^\\s*\\**\\s*([A-Za-z0-9_]+)\\s*\\**\\s*:")
	var lines := text.split("\n") if group else PackedStringArray([text])
	for i in lines.size():
		var speaker := current
		if group:
			var who := speaker_rx.search(lines[i])
			if who != null: speaker = who.get_string(1).to_lower()
		for m: RegExMatch in tag_rx.search_all(lines[i]):
			var tag := m.get_string(1).to_lower()
			if tag in TAGS:
				if not found.has(speaker): found[speaker] = []
				found[speaker].append(tag)
		lines[i] = tag_rx.sub(lines[i], "", true).replace("  ", " ")
	return {"text": "\n".join(lines), "tags": found}


## Lines about her, for remembering who told whom. Only used to name the teller, never to decide belief.
static func mentions(lower: String) -> bool:
	return "celestia" in lower or "golden feather" in lower


## Calling for her while she is away: her name and a request to come, either spoken to her by name at the start of the
## line or said with no pony near enough to be the one spoken to.
static func summons(text: String, alone: bool) -> bool:
	var lower := text.to_lower().strip_edges()
	var name_rx := RegEx.create_from_string("\\bgolden feather\\b")
	if name_rx.search(lower) == null: return false
	if RegEx.create_from_string("\\b(come|visit|join me|drop by|stop by|swing by|see me|meet me)\\b").search(lower) == null: return false
	return alone or RegEx.create_from_string("^(hey |oh |dear |please )?golden feather\\b").search(lower) != null


## Anon asking her to change form, from his own words: 0 back to Celestia, 1 to Golden Feather, -1 no request. A plain
## "change"/"transform" means the other form. A sentence that is negated ("don't change back") or asks about the past
## ("why did you change back?") is not a request.
static func request(text: String, disguised: bool) -> int:
	for sentence: String in _sentences(text):
		var to_celestia := _first(sentence, REVEAL_RX)
		var to_golden := _first(sentence, DISGUISE_RX)
		var either := _first(sentence, CHANGE_RX)
		var at := -1
		var want := -1
		if to_celestia >= 0: at = to_celestia; want = 0
		elif to_golden >= 0: at = to_golden; want = 1
		elif either >= 0: at = either; want = 0 if disguised else 1
		if at < 0 or RegEx.create_from_string(PAST_RX).search(sentence) != null: continue
		if RegEx.create_from_string(NEGATION_RX).search(sentence.substr(0, at)) != null: continue
		return want
	return -1


## A pony's own words about the claim she heard: "believe", "doubt" or "" (nothing either way). The last sentence that
## says something decides.
static func verdict(text: String) -> String:
	var found := ""
	for sentence: String in _sentences(text):
		if _first(sentence, DOUBT_RX) >= 0: found = "doubt"
		elif _first(sentence, BELIEVE_RX) >= 0:
			found = "doubt" if RegEx.create_from_string(NEGATION_RX).search(sentence) != null else "believe"
	return found


const REVEAL_RX := "\\b(drop (the|your|this|that) (disguise|act|amulet|pretence|pretense)|(take|put) (off|down) (the|your) amulet|take (the|your) amulet off|let (the|your) amulet go|let go of (the|your) amulet|(change|turn|switch|transform|shift|go) back\\b|(be|become|turn into|change into|transform into|shift into|switch to|go back to) (princess )?celestia|(reveal|show) (yourself|your true|your real)|be yourself again|your true (self|form|shape)|stop (pretending|hiding))"
const DISGUISE_RX := "\\b((be|become|turn into|change into|transform into|shift into|switch to|go back to|take the shape of) golden feather|(put on|use|wear) (the|your) (amulet|disguise)|disguise yourself|go incognito|(back )?into (your )?disguise)"
const CHANGE_RX := "\\b((change|switch|swap|shift) (your )?(form|forms|shape|shapes)|transform\\b|change for me)"
const NEGATION_RX := "\\b(don'?t|do not|never|no need|shouldn'?t|should not|not|won'?t|can'?t|cannot)\\b"
const PAST_RX := "^\\s*(why|when|how) (did|do|does|have|had|were|was)\\b|^\\s*(did|have|had) you\\b"
const BELIEVE_RX := "\\b(i believe (you|it|that|her|she|this)|she really is|she's really|she is really|it's really her|it really is her|it is really her|she's (princess )?celestia|she is (princess )?celestia|you're (princess )?celestia|you are (princess )?celestia|it's true|it is true|so it's true|you're right|you are right|i knew it|that explains|it all makes sense|that makes sense|now it makes sense|i'm convinced|i am convinced|you've convinced me|you have convinced me)"
const DOUBT_RX := "\\b(i don't believe|i do not believe|i can't believe that|don't buy it|not buying it|no way|impossible|ridiculous|i doubt|can't be|cannot be|that's silly|nonsense|not convinced|hard to believe|pulling my leg|pull my leg|you're joking|you must be joking|are you joking|tall tale|(she's|she is|you're|you are|that's|that is) not (really )?(princess )?celestia|(she|you|that) (isn't|aren't|is not|are not) (really )?(princess )?celestia)"


static func _sentences(text: String) -> PackedStringArray:
	var lower := text.to_lower().replace("\u2019", "'").replace("\u2018", "'")
	var out := PackedStringArray()
	for part in RegEx.create_from_string("[^.!?\\n]+").search_all(lower): out.append(part.get_string().strip_edges())
	return out


static func _first(sentence: String, pattern: String) -> int:
	var m := RegEx.create_from_string(pattern).search(sentence)
	return m.get_start() if m != null else -1


## "Anon told you", "Rarity told you", or how Twilight learned it.
static func how(row: Dictionary, name_of: Callable) -> String:
	var from := str(row.get("from", ""))
	if from == "sister": return "As her sister, you have always known about the amulet"
	if from == "promethea": return "She proved it to you by naming the Spell of Promethea, which only she could know about"
	if from == "": return "You found out"
	return "%s told you" % name_of.call(from)


static func pony_note(id: String, here: bool, knows: Dictionary, doubts: Dictionary, name_of: Callable) -> String:
	if not knows.is_empty(): return (KNOWS_HERE if here else KNOWS_AWAY) % how(knows, name_of)
	if id == "twilight_sparkle":
		var text := TWILIGHT
		if not doubts.is_empty(): text += TWILIGHT_DOUBT % name_of.call(str(doubts.get("from", "")))
		return text + TWILIGHT_DOUBT_TAG
	if not doubts.is_empty(): return DOUBT % name_of.call(str(doubts.get("from", "")))
	if not here: return ABSENT + PONY_TAGS
	return (FAMILIAR if id in CLOSE else STRANGER) + PONY_TAGS


## Celestia's own note: her form, who knows, who doesn't believe, and whether she can change right now.
static func celestia_note(disguised: bool, knowers: Array[String], doubters: Array[String], anon_knows: bool,
		watchers: Array[String], twilight_knows: bool, trusts_anon := true, can_disguise := true) -> String:
	# Without the Changeling Amulet on she can't take the shape: her amulet note (amulet.gd) says why.
	var plain := not disguised and not can_disguise
	var parts: Array[String] = [SELF_DISGUISED if disguised else (SELF_NO_AMULET if plain else SELF_PLAIN)]
	parts.append(SELF_ANON_KNOWS if anon_knows else SELF_ANON_NOT)
	if not knowers.is_empty(): parts.append("Ponies who know your secret: %s." % "; ".join(knowers))
	if not doubters.is_empty(): parts.append("Ponies who heard it but don't believe it: %s." % "; ".join(doubters))
	if plain: pass
	elif watchers.is_empty() and trusts_anon: parts.append(SELF_REVEAL if disguised else SELF_DISGUISE)
	elif watchers.is_empty(): parts.append(SELF_UNTRUSTED_REVEAL if disguised else SELF_UNTRUSTED_DISGUISE)
	else: parts.append(SELF_WATCHED % [", ".join(watchers), "is" if watchers.size() == 1 else "are"])
	if disguised and not twilight_knows: parts.append(SELF_PROMETHEA)
	return " ".join(parts) + TAG_RULE
