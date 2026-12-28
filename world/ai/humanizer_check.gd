## Humanizer (27 December 2026), after github.com/blader/humanizer (MIT). Settings > World > Humanizer,
## off by default.
##
## Built like slop_check.gd, and both can be on. Only the rules that fit spoken dialogue are here:
## inflated importance, sales talk, chatbot courtesies, generic closers and stock AI words. Its rules
## about headings, bold, lists, sources and sentence shape are left out, and so are adverbs, questions,
## contractions, stammers and pet phrases: those are how ponies talk. As in the original, one stock word
## proves nothing (Charity may praise a vibrant tapestry); two different ones in a line do. A hit takes the
## director's one bounded rewrite; dashes are fixed locally at no cost.
const KEY := "ai/humanizer"
const PROMPT_LINE := "YOUR OWN VOICE: speak as yourself, with small everyday words and real details from your own day. Mix short and longer sentences, say what you honestly feel or think about it, and stop once it is said."
const PATTERNS := [
	# Inflated importance
	"\\bdelv(?:e|es|ed|ing) (?:into|deeper)\\b", "\\b(?:a|the) testament to\\b", "\\b(?:rich|vibrant|intricate) tapestry of\\b",
	"\\b(?:serves?|stands?|acts?) as (?:a|an|the) (?:reminder|testament|beacon|symbol|cornerstone)\\b", "\\ba beacon of\\b",
	"\\b(?:pivotal|defining|watershed) (?:moment|role|point)\\b", "\\bplays? an? (?:vital|crucial|pivotal|key|significant) role\\b",
	"\\bembark(?:s|ed|ing)? on (?:a|an|this|our|the) (?:\\w+ )?journey\\b", "\\bin the (?:ever[- ]\\w+ )?(?:realm|landscape) of\\b",
	"\\b(?:underscores?|highlights?|showcases?) (?:the|how|just how|our|its) (?:importance|power|value|significance|beauty|need)\\b",
	"\\b(?:that|this|it)'?s the (?:true |real )?(?:power|beauty|magic) of (?:community|connection|teamwork|collaboration)\\b",
	# Sales talk
	"\\bnestled in the heart of\\b", "\\bseamless(?:ly)?\\b", "\\bground-?breaking\\b", "\\bunlock (?:the|your|our) (?:full )?potential\\b",
	# Chatbot courtesies
	"\\b(?:that's |what )?an? (?:great|excellent|fantastic|wonderful) question\\b", "^\\W*(?:great|excellent) question\\b",
	"\\byou(?:'re| are) (?:absolutely|completely|totally) right\\b", "\\bi(?:'d| would) be (?:more than )?happy to (?:help|assist|explain)\\b",
	"\\b(?:i )?hope (?:this|that) helps\\b", "\\blet me know if you(?:'d| would)? (?:like|need|have) (?:any|me|more|anything)\\b", "\\bis there anything else i can\\b",
	# Generic closers
	"\\bthe future (?:looks|is) bright\\b", "\\bwhat a journey\\b", "\\bonly time will tell\\b", "\\bthe possibilities are endless\\b", "\\bexciting times (?:ahead|lie ahead)\\b",
	# A denial nobody asked for, then the correction
	"\\bnot (?:just|only|merely|simply) (?:a|an|the|about) [^.!?,;]{1,40}[,;] (?:but|it'?s|it is) (?:also )?(?:a|an|the|about)\\b",
]
## Stock words. Each is ordinary by itself; two different ones in one line are not.
const WORDS := "\\b(delv\\w*|tapestr\\w*|testament|pivotal|vibrant|showcas\\w*|underscor\\w*|foster(?:s|ed|ing)?|intricate|realms?|nuanced?|beacon|embark\\w*|crucial|enduring|multifaceted|robust|additionally|furthermore|moreover|landscape|meaningful|resonat\\w*|holistic|synergy|leverag\\w*|transformative)\\b"
static var _regexes: Array[RegEx] = []
static var _words: RegEx
static var _dash: RegEx

## Read through the tree (as slop_check.gd does), so the file also compiles in --script tests.
static func enabled() -> bool:
	var loop := Engine.get_main_loop()
	var settings: Node = (loop as SceneTree).root.get_node_or_null("Settings") if loop is SceneTree else null
	return settings != null and bool(settings.call("get_value", KEY))

## The first machine-sounding phrase in `text` as a rewrite reason, or "".
static func reason(text: String) -> String:
	if _regexes.is_empty():
		for pattern: String in PATTERNS: _regexes.append(RegEx.create_from_string("(?i)" + pattern))
		_words = RegEx.create_from_string("(?i)" + WORDS)
	for regex in _regexes:
		var found := regex.search(text)
		if found != null: return _why(found.get_string())
	var seen := PackedStringArray()
	for found in _words.search_all(text):
		var word := found.get_string().to_lower()
		if not seen.has(word.left(5)):
			seen.append(word.left(5))
			if seen.size() == 2: return _why(word)
	return ""

static func _why(phrase: String) -> String:
	return "\"%s\" sounds like a machine wrote it; say it in your own everyday words" % phrase.strip_edges()

## `prompt` with the voice line just before `last`, the part that has to stay at the end.
static func guided(prompt: String, last := "") -> String:
	if last != "" and prompt.ends_with(last): return prompt.trim_suffix(last) + PROMPT_LINE + "\n\n" + last
	return prompt + "\n\n" + PROMPT_LINE

## Em and spaced en dashes become commas (no new request).
static func local_fix(text: String) -> String:
	if _dash == null: _dash = RegEx.create_from_string("\\s*\u2014\\s*|\\s+\u2013\\s+")
	return _dash.sub(text, ", ", true)
