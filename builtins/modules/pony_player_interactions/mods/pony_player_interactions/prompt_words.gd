extends Node
## The ponies' prompts while the player is a pony (only then; a human player's prompts are untouched).
## - A line in each pony's situation block (the game's "pony_prompt_notes" group, director_prompts.gd) saying what the
##   pony player can do with hooves, and how a pony is carried. The game's own player-body line already says the player
##   is a pony with hooves and gives the pronouns.
## - The game's carry, throw and bridal-carry texts say hands and arms. A pony player carries through the game's magic
##   hold (magic_carry.gd), but by default (the setting "Carry wording") only a unicorn's carry is told as magic; every
##   other race's is told as forelegs. They are reworded at the request boundary, where the game puts the player's own
##   prompt edits in (world/ai/prompt_overrides.gd apply, called by llm_client.gd build_request): these rules are added
##   after the player's own in that list, so a fragment the player edited keeps their wording; they are added again
##   whenever the game rebuilds the list (a prompt edit saved), and taken out when the world closes or the mod is
##   switched off. A boop is reported as one with a hoof.
## - A height line in each pony's situation block, from the player's pony against hers as the two are drawn (her
##   standing head height in her skeleton's rest pose, times her drawn scale, against the player's), and a build word in
##   the game's player-body line ("a big, heavily built light green earth pony stallion") once "Your size"
##   (body_size.gd) is at the stallion step or above; none when the player has edited that line on the Prompts page of
##   Settings.
## - That a lick or a hoof stroke goes on (0.1.19): the game tells a pony of a touch only as it starts (her contact turn,
##   a 20 s event, a memory; a held one counts once, a new count only after a 3 s pause, pony_touch_body.gd SESSION_GAP),
##   never that it is still going. While one does, and for TOUCH_AFTER_S after it, her situation block says so, a plain
##   fact (touching, from hoof_actions.gd each frame of a landed lick or stroke). A lick and a stroke are told apart, each
##   in its own line; a line goes after a jump of the game's clock (a sleep, a skip), as the game's own events do.
## Pronouns follow world/life/player_form.gd pronouns().

const PLAYER_FORM := preload("res://world/life/player_form.gd")
const OVERRIDES := preload("res://world/ai/prompt_overrides.gd")
const CHECK_SECONDS := 1.0

## [the game's default text, magic wording, hooves (forelegs) wording], with {sub} {obj} {pos} for the player's
## pronouns; texts with % slots keep them, in the same order. The carry itself is the game's magic hold for every race,
## but that is only the interface: by default, a pony carried by a player who is not a unicorn is told she is in his
## forelegs.
const WORDS := [
	["Anon has been holding you off the ground in his hands for over five seconds. You can just enjoy being held in silence, or say a word or two if it adds something. Do not make up where he is taking you.",
		"Anon has been holding you off the ground in {pos} magic for over five seconds, floating in its glow. You can just enjoy being held in silence, or say a word or two if it adds something. Do not make up where {sub} is taking you.",
		"Anon has been holding you off the ground in {pos} forelegs for over five seconds. You can just enjoy being held in silence, or say a word or two if it adds something. Do not make up where {sub} is taking you."],
	["Anon has picked you up in his hands and is walking away with you. You don't know where he's going or what he's up to yet. Feel free to enjoy the ride in silence and only speak if something needs to be said.",
		"Anon has lifted you in {pos} magic and is walking away with you floating along. You don't know where {sub}'s going or what {sub}'s up to yet. Feel free to enjoy the ride in silence and only speak if something needs to be said.",
		"Anon has lifted you in {pos} forelegs and is walking away with you. You don't know where {sub}'s going or what {sub}'s up to yet. Feel free to enjoy the ride in silence and only speak if something needs to be said."],
	["Anon just threw you from his hands. Give a quick reaction in your own voice to being tossed, whether surprise, protest, or amusement, fitting your character and how you get along. Don't make up injuries or claim you've landed unless your situation confirms it.",
		"Anon just flung you out of {pos} magic. Give a quick reaction in your own voice to being tossed, fitting your character and how you get along. Don't make up injuries or claim you've landed unless your situation confirms it.",
		"Anon just tossed you from {pos} forelegs. Give a quick reaction in your own voice to being tossed, fitting your character and how you get along. Don't make up injuries or claim you've landed unless your situation confirms it."],
	["Anon is holding you in his arms like a bride, one arm under your back and the other under your legs, with your belly turned toward him. It is fine to just enjoy being held in silence, or say a word or two if it adds something. Don't make up where he plans to take you.",
		"Anon is holding you up in {pos} magic like a bride, cradled on your back in its glow, with your belly turned toward {obj}. It is fine to just enjoy being held in silence, or say a word or two if it adds something. Don't make up where {sub} plans to take you.",
		"Anon is holding you up in {pos} forelegs like a bride, cradled against {pos} chest, with your belly turned toward {obj}. It is fine to just enjoy being held in silence, or say a word or two if it adds something. Don't make up where {sub} plans to take you."],
	["Anon is carrying you in his arms like a bride, walking away from where he picked you up. You don't know where he is taking you or why yet. You can enjoy the ride in silence and speak only if something needs to be said.",
		"Anon is carrying you in {pos} magic like a bride, walking away from where {sub} picked you up. You don't know where {sub} is taking you or why yet. You can enjoy the ride in silence and speak only if something needs to be said.",
		"Anon is carrying you in {pos} forelegs like a bride, walking away from where {sub} picked you up. You don't know where {sub} is taking you or why yet. You can enjoy the ride in silence and speak only if something needs to be said."],
	["cradled in the player's arms like a bride right now, with one arm under your back and the other under your legs",
		"cradled in the player's magic like a bride right now, floating on your back in its glow",
		"cradled in the player's forelegs like a bride right now, held against {pos} chest"],
	["- It is past your bedtime and you are getting sleepy in Anon's arms, eyelids heavy, your head resting against his chest. You can just let yourself drift off without saying a thing.",
		"- It is past your bedtime and you are getting sleepy, cradled in Anon's magic, eyelids heavy, your head nodding in its glow. You can just let yourself drift off without saying a thing.",
		"- It is past your bedtime and you are getting sleepy in Anon's forelegs, eyelids heavy, your head resting against {pos} chest. You can just let yourself drift off without saying a thing."],
	["- It is night, and you are fast asleep in Anon's arms, held close with your eyes shut. A voice has half woken you. You are drowsy and yawning, and you'd rather go back to sleep. Use wake_up() if you decide to wake up properly, or just keep dozing in his arms.",
		"- It is night, and you are fast asleep, cradled in Anon's magic with your eyes shut. A voice has half woken you. You are drowsy and yawning, and you'd rather go back to sleep. Use wake_up() if you decide to wake up properly, or just keep dozing in {pos} magic.",
		"- It is night, and you are fast asleep in Anon's forelegs, held close with your eyes shut. A voice has half woken you. You are drowsy and yawning, and you'd rather go back to sleep. Use wake_up() if you decide to wake up properly, or just keep dozing in {pos} forelegs."],
	["Past your bedtime, you fell asleep in Anon's arms while he carried you.",
		"Past your bedtime, you fell asleep in Anon's magic while {sub} carried you.",
		"Past your bedtime, you fell asleep in Anon's forelegs while {sub} carried you."],
	["You were asleep in Anon's arms and stirred when he kissed you.",
		"You were asleep in Anon's magic and stirred when {sub} kissed you.",
		"You were asleep in Anon's forelegs and stirred when {sub} kissed you."],
	["You were asleep in Anon's arms and woke up groggy when he set you down.",
		"You were asleep in Anon's magic and woke up groggy when {sub} set you down.",
		"You were asleep in Anon's forelegs and woke up groggy when {sub} set you down."],
	["Anon carried you, %s in his arms, and put you in %s. You stirred, saw it wasn't your bed, and got up to go to your own.",
		"Anon carried you, %s in {pos} magic, and put you in %s. You stirred, saw it wasn't your bed, and got up to go to your own.",
		"Anon carried you, %s in {pos} forelegs, and put you in %s. You stirred, saw it wasn't your bed, and got up to go to your own."],
	["Anon carried you, %s in his arms, and tucked you into %s.",
		"Anon carried you, %s in {pos} magic, and tucked you into %s.",
		"Anon carried you, %s in {pos} forelegs, and tucked you into %s."],
	["being held in the player's arms right now",
		"being held up in the player's magic right now",
		"being held in the player's forelegs right now"],
	["booped your nose",
		"booped your nose with a hoof",
		"booped your nose with a hoof"],
]
## The standing line, carrying in magic or in the forelegs as the wording is.
const NOTE := "- Anon is a pony too: with a forehoof {sub} can boop your nose, stroke your coat or hold your hoof, rising a little on {pos} hind legs to reach higher, and {sub} can lift and carry a pony in {carry}."
const CARRY_MAGIC := "{pos} magic"
const CARRY_FORELEGS := "{pos} forelegs"
## The carried pony's own line while the player flies with her held (a pegasus's wing flight; the carry survives it).
const FLYING := "- Anon is flying with you held; you are off the ground and in the air."
## The height line, by the player's height over hers (r): BIG from HEIGHT_BIG, TALL from HEIGHT_TALL, nothing above
## HEIGHT_SAME and below HEIGHT_TALL, SHORTER down to HEIGHT_SHORTER, SMALLER below it. {noun} is stallion or
## mare, {obj} and {pos} the player's pronouns.
const HEIGHT_BIG := 1.30
const HEIGHT_TALL := 1.15
const HEIGHT_SAME := 0.90
const HEIGHT_SHORTER := 0.75
const BIG := "- Anon is a big {noun}, much taller and heavier than you; you have to look up to meet {pos} eyes."
const TALL := "- Anon is a tall {noun}, taller and broader than you."
const SHORTER := "- Anon is a little shorter than you."
const SMALLER := "- Anon is much smaller than you; you look down at {obj}."
## Her a lot bigger than an ordinary pony (her height per unit of scale over the player's, at least PRINCESS_SIZE) and
## the player notable among ordinary ponies ("Your size" at the stallion step or above): the "a little shorter" line
## says so.
const PRINCESS_SIZE := 1.2
const SHORTER_NOTABLE := "- Anon is a little shorter than you, though tall and broad for a {noun}."
## The build word in the player-body line (director_prompts.gd _anon_pony_line, player_form.gd describe): BUILD_BIG at
## the stallion step and above, BUILD_SMALL below SMALL_FACTOR (not reached by the setting's steps, which start at the
## game's own size); the ordinary range is left as the game words it.
## The word goes in after the line's article, whatever colour and race words follow ("a", or "an" before a vowel).
const BODY_STARTS := ["Player body: a ", "Player body: an "]
const BUILD_BIG := "big, heavily built "
const BUILD_SMALL := "small, slight "
const SMALL_FACTOR := 0.9
## The game's player-body fragments in its prompt catalog: an edit of either keeps the player's wording.
const BODY_PROMPTS := ["- Player body: %s, a pony with hooves", "a light green %s %s with %s eyes"]
## Heads, in the order looked for, for the standing height.
const HEAD_BONES := ["pony_head", "head", "Head", "DEF-head", "mHead"]

## A touch going on: a pause longer than TOUCH_GAP_S starts a new one; told for TOUCH_AFTER_S after it ends. The lines by
## kind [going on, going on for a moment, over, over after a moment], with {where} the place it is on now, {places}
## every place it went over in that one touch and {over} those places when there are several (0.1.20), each in the
## game's words (director_contacts.gd _pet_words), {how_long} and {ago}.
const TOUCH_GAP_S := 1.5
const TOUCH_AFTER_S := 60.0
const TOUCH_LINES := {
	"lick": ["- Anon is licking your {where} right now, and has been for {how_long}{over}.", "- Anon is licking your {where} right now.",
		"- Anon licked your {places} for {how_long}, until {ago}.", "- Anon licked your {places} {ago}."],
	"stroke": ["- Anon is stroking your {where} with a forehoof right now, and has been for {how_long}{over}.",
		"- Anon is stroking your {where} with a forehoof right now.",
		"- Anon stroked your {places} with a forehoof for {how_long}, until {ago}.", "- Anon stroked your {places} with a forehoof {ago}."],
}
const PET_WORDS := {"barrel": "side", "leg": "leg", "wing": "wing", "withers": "withers"}

## The carry (magic_carry.gd), for the flight line.
var carry: Node
## "<pony id>:<kind>" -> the touch going on or just over: {kind, where, places, since, last, clock} (s; places in the order
## first touched; clock in the game's hours).
var _touching := {}
var _id_node: Node3D
var _id_found := ""
## The mod's settings (settings.gd), for the wording.
var settings: Object
## The world (its director, for each pony's body) and "Your size" (body_size.gd).
var game: Node
var body_size: Node
## The player's pony form (its avatar).
var form: Node
## For tests and debugging: the last height line's numbers, per pony id.
var heights := {}
var _build_rule: Array = []
var _build_word := ""
var magic := false
var _form := {}
var _rules: Array = []
var _note := ""
var _wait := 0.0


func _ready() -> void:
	add_to_group("pony_prompt_notes")
	_form = PLAYER_FORM.active(get_tree())
	if not PLAYER_FORM.is_pony(_form):
		return
	if settings != null and settings.has_signal("changed"):
		settings.connect("changed", _on_setting)
	_build()
	_install()


## The wording the setting asks for ("race": a unicorn's magic, every other race's hooves).
func _wants_magic() -> bool:
	var chosen := str(settings.call("get_value", "carry_words")) if settings != null else "race"
	if chosen == "race": return str(_form.get("race", "")) == "unicorn"
	return chosen == "magic"


func _build() -> void:
	magic = _wants_magic()
	var words: Dictionary = PLAYER_FORM.pronouns(_form)
	_note = _fill(NOTE.replace("{carry}", CARRY_MAGIC if magic else CARRY_FORELEGS), words)
	_rules = []
	for row: Array in WORDS:
		var original := str(row[0])
		var replacement := _fill(str(row[1] if magic else row[2]), words)
		_rules.append([original, replacement, OVERRIDES._pattern(original) if original.contains("%s") else null])
	_build_word = _build_words()
	_build_rule = []
	if not _build_word.is_empty():
		for start: String in BODY_STARTS: _build_rule.append([start, "Player body: a " + _build_word, null])
	_rules.append_array(_build_rule)


func _on_setting(key: String) -> void:
	if not key in ["carry_words", "your_size"] or _rules.is_empty(): return
	_uninstall()
	_build()
	_install()


static func _fill(text: String, words: Dictionary) -> String:
	return text.replace("{sub}", str(words.subject)).replace("{obj}", str(words.object)).replace("{pos}", str(words.possessive))


## The pony_prompt_notes call (director_prompts.gd): the same line for every pony (none for a character of another
## kind, _pony), and for the pony he carries while he flies, that he is flying with her held.
func prompt_note(id: String) -> String:
	var lines := PackedStringArray()
	if _pony(id): lines.append(_note)
	var height := height_line(id)
	if not height.is_empty(): lines.append(height)
	if is_instance_valid(carry) and bool(carry.call("flying_with", id)): lines.append(FLYING)
	var touch := _touch_line(id)
	if not touch.is_empty(): lines.append(touch)
	return "\n".join(lines)


## Each frame of a lick or a hoof stroke landed on her (hoof_actions.gd): `kind` "lick" or "stroke", `where` her region.
func touching(her: Node3D, kind: String, where: String) -> void:
	var id := _id_of(her)
	if id.is_empty() or not TOUCH_LINES.has(kind): return
	var key := id + ":" + kind
	var now := Time.get_ticks_msec() / 1000.0
	var row: Dictionary = _touching.get(key, {})
	if row.is_empty() or now - float(row.last) > TOUCH_GAP_S:
		row = {"kind": kind, "since": now, "places": []}
	row["last"] = now
	row["clock"] = _clock()
	row["where"] = where
	var word := _place_word(where)
	if not (row.places as Array).has(word):
		(row.places as Array).append(word)
	_touching[key] = row


## Her lines for touches going on or just over, a lick's and a stroke's each, "" when none.
func _touch_line(id: String) -> String:
	var lines := PackedStringArray()
	for kind: String in TOUCH_LINES:
		var line := _kind_line(id + ":" + kind)
		if not line.is_empty(): lines.append(line)
	return "\n".join(lines)


func _kind_line(key: String) -> String:
	if not _touching.has(key): return ""
	var row: Dictionary = _touching[key]
	var now := Time.get_ticks_msec() / 1000.0
	var ago := now - float(row.last)
	if ago > TOUCH_AFTER_S or absf(_clock() - float(row.get("clock", _clock()))) >= 1.0:
		_touching.erase(key)
		return ""
	var span := float(row.last) - float(row.since)
	var places: Array = row.places
	var texts: Array = TOUCH_LINES[str(row.kind)]
	var pick := (0 if span >= 3.0 else 1) if ago <= TOUCH_GAP_S else (2 if span >= 3.0 else 3)
	return str(texts[pick]).format({"where": _place_word(str(row.where)), "places": _listed(places),
		"over": (", over your " + _listed(places)) if places.size() > 1 else "", "how_long": _span_words(span), "ago": _ago_words(ago)})


static func _place_word(where: String) -> String:
	return str(PET_WORDS.get(where, where if not where.is_empty() else "coat"))


## "a", "a and b", "a, b and c".
static func _listed(words: Array) -> String:
	if words.size() <= 1:
		return str(words[0]) if words.size() == 1 else "coat"
	var head := PackedStringArray()
	for i in words.size() - 1:
		head.append(str(words[i]))
	return ", ".join(head) + " and " + str(words[words.size() - 1])


static func _span_words(seconds: float) -> String:
	if seconds < 10.0: return "a few seconds"
	if seconds < 50.0: return "about %d seconds" % (roundi(seconds / 10.0) * 10)
	if seconds < 90.0: return "about a minute"
	return "about %d minutes" % maxi(2, roundi(seconds / 60.0))


static func _ago_words(seconds: float) -> String:
	if seconds < 5.0: return "a moment ago"
	return "about %d seconds ago" % (roundi(seconds / 5.0) * 5)


## Her character id as the conversation director knows her (its characters, as tongue.gd finds her), else her
## identity's; "" when she has none. The last one found is kept: this runs every frame of a touch.
func _id_of(her: Node3D) -> String:
	if not is_instance_valid(her): return ""
	if her == _id_node and not _id_found.is_empty(): return _id_found
	var found := ""
	var director: Variant = game.get("director") if is_instance_valid(game) and "director" in game else null
	var characters: Variant = (director as Object).get("characters") if director is Object and is_instance_valid(director) else null
	if characters is Dictionary:
		for id: Variant in characters:
			var entry: Variant = (characters as Dictionary)[id]
			if entry is Dictionary and (entry as Dictionary).get("node") == her:
				found = str(id)
				break
	if found.is_empty():
		var identity: Variant = her.get("identity")
		if identity is Object and (identity as Object).get("id") != null: found = str((identity as Object).get("id"))
	_id_node = her
	_id_found = found
	return found


## The game's clock in hours (TimeOfDay: day x 24 + hours), 0 without it.
func _clock() -> float:
	var day_clock: Node = get_node_or_null("/root/TimeOfDay")
	var day: Variant = day_clock.get("day") if day_clock != null else null
	var hours: Variant = day_clock.get("hours") if day_clock != null else null
	if day == null or hours == null: return 0.0
	return float(day) * 24.0 + float(hours)


## Whether character `id` is a pony: the game gives a character of another kind a species on its identity (Spike's
## "dragon", Zecora's "zebra"); a pony's identity has none. A character not found is taken for a pony.
func _pony(id: String) -> bool:
	var her := _node(id)
	var identity: Variant = her.get("identity") if her != null else null
	var species: Variant = (identity as Object).get("species") if identity is Object else null
	return species == null or str(species) == "pony"


## The "Your size" factor now (1 without the part).
func _factor() -> float:
	return float(body_size.call("wanted")) if is_instance_valid(body_size) else 1.0


func _notch() -> float:
	return float(body_size.call("stallion_factor", game)) if is_instance_valid(body_size) else 1.2


## The player-body line's build words, "" for the ordinary range or when the player edited that line.
func _build_words() -> String:
	if PLAYER_FORM.is_young(_form) or _body_edited(): return ""
	var f := _factor()
	if f >= _notch() - 0.005: return BUILD_BIG
	if f < SMALL_FACTOR: return BUILD_SMALL
	return ""


static func _body_edited() -> bool:
	for entry: Variant in OVERRIDES.catalog():
		if not (entry is Dictionary): continue
		var text := str((entry as Dictionary).get("text", ""))
		for start: String in BODY_PROMPTS:
			if text.begins_with(start) and OVERRIDES.is_edited(str((entry as Dictionary).get("id", ""))): return true
	return false


## Her line for the player's height against hers (pony `id`), "" between HEIGHT_SAME and HEIGHT_TALL or when not measured.
func height_line(id: String) -> String:
	if PLAYER_FORM.is_young(_form) or not is_instance_valid(form): return ""
	var her := _node(id)
	var mine: Variant = form.get("avatar")
	if her == null or not (mine is Node3D) or not is_instance_valid(mine): return ""
	var his_height := stature(mine as Node3D)
	var her_height := stature(her)
	if his_height <= 0.0 or her_height <= 0.0: return ""
	var r := his_height / her_height
	var his_unit := his_height / maxf(float((mine as Node).get("body_scale")), 0.01)
	var her_scale: Variant = her.get("body_scale")
	var her_unit := her_height / (float(her_scale) if her_scale is float and float(her_scale) > 0.0 else 1.0)
	var notable := _factor() >= _notch() - 0.005
	var princess := her_unit >= his_unit * PRINCESS_SIZE
	var line := ""
	if r >= HEIGHT_BIG: line = BIG
	elif r >= HEIGHT_TALL: line = TALL
	elif r > HEIGHT_SAME: line = ""
	elif r >= HEIGHT_SHORTER: line = SHORTER_NOTABLE if princess and notable else SHORTER
	else: line = SMALLER
	heights[id] = {"his": his_height, "hers": her_height, "ratio": r, "princess": princess, "notable": notable, "line": line}
	if line.is_empty(): return ""
	var words: Dictionary = PLAYER_FORM.pronouns(_form)
	return _fill(line.replace("{noun}", str(words.noun)), words)


func _node(id: String) -> Node3D:
	var director: Variant = game.get("director") if is_instance_valid(game) and "director" in game else null
	var characters: Variant = (director as Object).get("characters") if director is Object and is_instance_valid(director) else null
	if not (characters is Dictionary) or not (characters as Dictionary).has(id): return null
	var entry: Variant = (characters as Dictionary)[id]
	var node: Variant = (entry as Dictionary).get("node") if entry is Dictionary else null
	return node as Node3D if node is Node3D and is_instance_valid(node) else null


## A pony's standing height as drawn: her head's height in her skeleton's rest pose, times the skeleton's drawn
## scale (her model and her body_scale); her collision capsule's height when she has no such head; 0 when neither.
static func stature(pony: Node3D) -> float:
	var skeleton: Variant = pony.get("skeleton") if "skeleton" in pony else null
	if skeleton is Skeleton3D and is_instance_valid(skeleton):
		var sk := skeleton as Skeleton3D
		var bone := -1
		for bone_name: String in HEAD_BONES:
			bone = sk.find_bone(bone_name)
			if bone >= 0: break
		if bone < 0:
			for i in sk.get_bone_count():
				if sk.get_bone_name(i).to_lower().contains("head"):
					bone = i
					break
		if bone >= 0:
			var up := sk.global_basis.y.length()
			return sk.get_bone_global_rest(bone).origin.y * up
	for child: Node in pony.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape is CapsuleShape3D:
			return ((child as CollisionShape3D).shape as CapsuleShape3D).height
	return 0.0


func _process(delta: float) -> void:
	if _rules.is_empty():
		return
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = CHECK_SECONDS
	if not _installed():
		_build()
		_install()


func _installed() -> bool:
	var list: Array = OVERRIDES._rules
	return not list.is_empty() and list.has(_rules[0]) and list.has(_rules[_rules.size() - 1])


## Ours after the player's own: loaded first (the list is filled from the player's edits on first use), then appended.
func _install() -> void:
	OVERRIDES.overrides()
	_uninstall()
	var list: Array = OVERRIDES._rules
	list.append_array(_rules)


func _uninstall() -> void:
	var list: Array = OVERRIDES._rules
	for rule: Array in _rules:
		while list.has(rule):
			list.erase(rule)


func _exit_tree() -> void:
	if settings != null and settings.has_signal("changed") and settings.is_connected("changed", _on_setting):
		settings.disconnect("changed", _on_setting)
	_uninstall()


## For tests and debugging: the request boundary's view of `text` (what a pony's prompt would say).
static func applied(text: String) -> String:
	return OVERRIDES.apply(text)
