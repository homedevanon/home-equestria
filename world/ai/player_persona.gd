extends RefCounted
## What the player writes about himself for the ponies (Settings > Story & AI > Your looks, and the
## chat commands /persona and /look):
## - the persona: lasting looks and manner. One setting ("player/persona") for every world, like his
##   other settings. It stands behind the player-body line, in the part of a request that stays the same.
## - the note: something passing ("covered in flour"). It belongs to the running world and is saved in
##   its context.json (NOTE_KEY), so it does not follow him into another save. It stands in the live part.
## The director adds both to whatever prompt builder is in place (conversation_director.gd
## situation_block, system_prompt, _group_prompt): bundled modules bring their own director_prompts.gd.
## Empty text changes no byte of a prompt.
const PERSONA_KEY := "player/persona"
const NOTE_KEY := "player_look"
## Characters. Both ride in every request at full price, so the page and the chat box show the count.
const PERSONA_MAX := 600
const NOTE_MAX := 200
const PERSONA_LINE := "- Player looks and manner, plain for anypony to see: \"%s\". Seeing this does not mean you know the player's name or past, or the word human. The player body line and the worn clothes line win over it."
const NOTE_LINE := "- On the player right now, plain for anypony to see: \"%s\"."
const COMMANDS := {"/persona": "persona", "/look": "look"}
const CLEAR := "clear"
## The longest line the chat box takes for a command.
const COMMAND_MAX := PERSONA_MAX + 9
const HELP := "/look TEXT  what ponies see on you now  ·  /persona TEXT  your lasting looks\n(clear as the text empties it)  ·  /ooc TEXT  direct the next reply  ·  /cast WORD  a spell"
const NOTICE_SECONDS := 8.0


## As typed, line breaks kept, without control characters and cut to `limit`.
static func clean(raw: String, limit: int) -> String:
	var out := ""
	for c: String in raw.replace("\r\n", "\n").replace("\r", "\n"):
		var code := c.unicode_at(0)
		if code in [9, 0x85, 0x2028, 0x2029]: out += " " if code == 9 else "\n"
		elif code == 10 or (code >= 32 and (code < 127 or code > 159)): out += c
	return out.strip_edges().left(limit).strip_edges()


## One line for the prompt, inside double quotes: breaks and runs of blanks become one space, and
## double quotes become single ones.
static func flat(text: String) -> String:
	return " ".join(text.replace("\n", " ").split(" ", false)).replace("\"", "'")


static func persona(tree: SceneTree) -> String:
	var settings: Node = tree.root.get_node_or_null("Settings") if tree != null else null
	var value: Variant = settings.get_value(PERSONA_KEY) if settings != null else ""
	return str(value) if value is String else ""


static func set_persona(tree: SceneTree, text: String) -> String:
	var settings: Node = tree.root.get_node_or_null("Settings") if tree != null else null
	if settings == null: return "Your settings are not available."
	settings.set_value(PERSONA_KEY, clean(text, PERSONA_MAX))
	return ""


## The running world's context (world/ai/world_context.gd) from the director, or null.
static func world_of(director: Variant) -> Node:
	if not is_instance_valid(director): return null
	var context: Variant = director.get("world_context")
	if not is_instance_valid(context) or not context.get("state") is Dictionary: return null
	return context as Node if context.get("world_id") is String and context.get("world_id") != "" else null


static func note(context: Node) -> String:
	if not is_instance_valid(context) or not context.get("state") is Dictionary: return ""
	var value: Variant = (context.get("state") as Dictionary).get(NOTE_KEY, "")
	return clean(value, NOTE_MAX) if value is String else ""


## "" when kept, else why not.
static func set_note(context: Node, text: String) -> String:
	if not is_instance_valid(context): return "Start or load a world first."
	if context.get("_read_only") == true: return "This world's memory cannot be changed right now."
	var words := clean(text, NOTE_MAX)
	if words == note(context): return ""
	if words.is_empty(): context.state.erase(NOTE_KEY)
	else: context.state[NOTE_KEY] = words
	context._changed()
	context.save_soon()
	return ""


static func persona_line(tree: SceneTree) -> String:
	var words := flat(persona(tree))
	return "" if words.is_empty() else PERSONA_LINE % words


static func note_line(context: Node) -> String:
	var words := flat(note(context))
	return "" if words.is_empty() else NOTE_LINE % words


## `prompt` with `lines` straight behind the player-body line. A solo head writes that line without
## its dash, so the lines behind it lose theirs too. Unchanged when there is nothing to add.
static func behind_body(prompt: String, body_line: String, lines: Array) -> String:
	var body := body_line.trim_prefix("- ")
	var at := prompt.find(body) if not body.is_empty() else -1
	if at < 0: return prompt
	var dash := at >= 2 and prompt.substr(at - 2, 2) == "- "
	var added := ""
	for line: String in lines:
		if not line.is_empty(): added += "\n" + (line if dash else line.trim_prefix("- "))
	return prompt if added.is_empty() else prompt.insert(at + body.length(), added)


## [which, words] for a typed /persona or /look, [] for anything else.
static func command(raw: String) -> PackedStringArray:
	var line := raw.strip_edges()
	for word: String in COMMANDS:
		if not line.to_lower().begins_with(word): continue
		var rest := line.substr(word.length())
		if rest.is_empty() or rest[0] in [" ", "\t", "\n"]: return PackedStringArray([COMMANDS[word], rest.strip_edges()])
	return PackedStringArray()


## Runs a typed command and returns the words for the player; "" when `raw` is no command.
static func run(tree: SceneTree, director: Variant, raw: String) -> String:
	var typed := command(raw)
	if typed.is_empty(): return ""
	var lasting := typed[0] == "persona"
	var title := "Your looks" if lasting else "Seen on you now"
	var limit := PERSONA_MAX if lasting else NOTE_MAX
	var context := world_of(director)
	if typed[1].is_empty():
		var held := persona(tree) if lasting else note(context)
		if held.is_empty(): return "%s: nothing. Type /%s and a description." % [title, typed[0]]
		return "%s (%d/%d): %s" % [title, held.length(), limit, flat(held)]
	var wanted := "" if typed[1].to_lower() == CLEAR else typed[1]
	var problem := set_persona(tree, wanted) if lasting else set_note(context, wanted)
	if not problem.is_empty(): return problem
	if wanted.is_empty(): return title + ": cleared."
	var kept := clean(wanted, limit)
	return "%s (%d/%d%s): %s" % [title, kept.length(), limit, ", the rest was cut" if wanted.length() > limit else "", flat(kept)]


## The gate for typed lines: a command runs, shows its answer on the HUD and is never speech.
static func typed(director: Node, raw: String) -> bool:
	if not is_instance_valid(director) or not director.is_inside_tree(): return not command(raw).is_empty()
	var tree := director.get_tree()
	var message := run(tree, director, raw)
	if message.is_empty(): return false
	var hud: Variant = director.get("hud")
	# A pony's line on screen is left alone; the answer shows in every other state.
	if not is_instance_valid(hud) or not (hud as Node).has_method("set_state") or str(hud.get("state")) == "speaking": return true
	var state := str(hud.get("state")) if hud.get("state") != null else "idle"
	hud.set_state(state, message)
	var keep: WeakRef = weakref(hud)
	tree.create_timer(NOTICE_SECONDS).timeout.connect(func() -> void:
		var shown := keep.get_ref() as Node
		if is_instance_valid(shown) and str(shown.get("detail")) == message: shown.set_state(str(shown.get("state")), ""))
	return true
