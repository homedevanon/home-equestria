## Plain speech check (dev 2026-12-06: "add a way for it to be enabled in-game"), after
## github.com/hardikpandya/stop-slop (MIT). Settings > World > Plain speech, off by default.
##
## Only the stop-slop rules that fit spoken dialogue are here: essay throat-clearing, emphasis
## crutches, business jargon and the "it's not X, it's Y" contrast. Its essay rules (no adverbs, no
## passive voice, no Wh- openers, two items not three) are left out: in speech they would cut normal
## questions and the real disfluency dev wants kept. A hit sends the director's one bounded rewrite
## (conversation_director.gd _on_reply), like a dialogue_variety.gd stock line; em dashes are fixed
## locally at no cost. The prompt line describes the wanted speech instead of listing bans (dev's
## character prompt rule: positive wording).
const KEY := "ai/stop_slop"
const PROMPT_LINE := "HOW YOU TALK: plain, direct words, the way a pony talks to a friend. Say the thing itself, in your own words, with no lead-in."
const PATTERNS := [
	"\\bhere'?s the (?:thing|deal|problem|truth|kicker)\\b", "\\bhere'?s (?:what|why|how) (?:i|it|that|this) (?:means?|matters?|think|find)\\b",
	"\\bthe (?:uncomfortable |honest |simple |real )?truth is\\b", "\\bthe reality is\\b", "\\bit turns out\\b", "\\blet me be (?:clear|honest)\\b",
	"\\bmake no mistake\\b", "\\blet that sink in\\b", "\\bfull stop\\b", "\\band that'?s (?:okay|ok|alright)\\b", "\\bthink about it\\b[:.!]",
	"\\bat the end of the day\\b", "\\bit'?s worth noting\\b", "\\bin today'?s\\b", "\\bin a world where\\b", "\\bwhat if i told you\\b",
	"\\bat (?:its|the) core\\b", "\\bwhen it comes to\\b", "\\bthis matters because\\b",
	"\\bdeep[- ]dive\\b", "\\bcircle back\\b", "\\blean(?:ing)? into\\b", "\\bdoubl(?:e|ing) down\\b", "\\bgame[- ]changer\\b", "\\bmoving forward\\b",
	"\\bon the same page\\b", "\\bunpack(?:ing)? (?:this|that|it)\\b", "\\bnavigat(?:e|ing) (?:the|these|this|those) (?:challenges?|complexit\\w*|uncertaint\\w*)\\b",
	"\\bnot because [^.!?]{1,60}[.,;]\\s*(?:but )?because\\b", "\\b(?:it|that|this)(?:'s| is) not (?:about|just|only|merely|really) [^.!?,;]{1,40}[,.;]\\s*(?:it|that|this)(?:'s| is)\\b",
	"\\b(?:it|that|this) isn'?t (?:about|just|only|merely|really) [^.!?,;]{1,40}[,.;]\\s*(?:it|that|this)(?:'s| is)\\b",
]
static var _regexes: Array[RegEx] = []
static var _dash: RegEx

## Read through the tree (as bond_reader.gd does), so the file also compiles in --script tests,
## which load before the autoloads exist.
static func enabled() -> bool:
	var loop := Engine.get_main_loop()
	var settings: Node = (loop as SceneTree).root.get_node_or_null("Settings") if loop is SceneTree else null
	return settings != null and bool(settings.call("get_value", KEY))

## The first stop-slop phrase in `text` as a rewrite reason, or "".
static func reason(text: String) -> String:
	if _regexes.is_empty():
		for pattern: String in PATTERNS: _regexes.append(RegEx.create_from_string("(?i)" + pattern))
	for regex in _regexes:
		var found := regex.search(text)
		if found != null: return "Stock written-essay phrasing \"%s\"; say it the plain way a pony talks" % found.get_string().strip_edges()
	return ""

## Em and spaced en dashes become commas (no new request).
static func local_fix(text: String) -> String:
	if _dash == null: _dash = RegEx.create_from_string("\\s*\u2014\\s*|\\s+\u2013\\s+")
	return _dash.sub(text, ", ", true)
