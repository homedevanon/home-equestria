extends Node
## Golden Feather: Princess Celestia's alter ego. With the Changeling Amulet (amulet.gd) she takes the shape of an ordinary pegasus,
## Golden Feather: her own body (body.gd: a pegasus mare's, not her alicorn's), swapped in at the very spot she stood,
## inside the amulet's green flame (flame.gd), as the Queen Chrysalis mod changes its queen (with that author's
## permission; mask.gd, llm_ext.gd, story_ext.gd and flame.gd are adapted from it).
##
## To the game she is Celestia in either body (one id: her bond with Anon, her history and her journal are one); to
## every model she is Golden Feather while she wears it (mask.gd, llm_ext.gd, story_ext.gd, context_ext.gd). Her form
## belongs to one appearance: a visit decides it as she arrives and it ends when she leaves. She changes form when Anon
## asks her to (his own words, secret.gd request()) or by her own choice ([gf:disguise] / [gf:reveal]), after her reply
## is spoken, never while a pony who doesn't know could see her. Other ponies learn the secret when their own words say
## they're convinced (secret.gd verdict(), or a [gf:believe] tag); Twilight only by the Spell of Promethea.

const OWNER := "golden_feather"
const ID := "celestia"
const TWILIGHT := "twilight_sparkle"
## Her sister has always known about the amulet, in every world.
const LUNA := "luna"
const BASE := "res://mods/golden_feather/"
const BODY := preload("res://mods/golden_feather/body.gd")
const SECRET := preload("res://mods/golden_feather/secret.gd")
const MASK := preload("res://mods/golden_feather/mask.gd")
const FLAME := preload("res://mods/golden_feather/flame.gd")
const AMULET := preload("res://mods/golden_feather/amulet.gd")
const BONDS := preload("res://world/relationships/player_bonds.gd")

const EARSHOT := 10.0
## Twilight is convinced only by the spell's full title, from Golden Feather's own mouth, in her hearing.
const PROMETHEA := "spell of promethea"
## Ponies who could see her change: anypony within NEAR, or within SIGHT who can see her or whom she can see (the game's
## own line-of-sight check, pony_awareness.gd visible). Without that check, anypony within SIGHT counts.
const NEAR := 5.0
const SIGHT := 24.0
## Anon sees the change (and learns her secret) within this distance.
const SEEN_RANGE := 25.0
## The amulet's flame, in the shader's linear colours (the changelings' green is flame (0, 1, 0.03), core (0, 2.8, 0.4)).
## 0.6.8 (user): changeling green, as the Queen Chrysalis mod's flame (its shader's own colours; gold until 0.6.7: 1.0, 0.42, 0.0 / 2.6, 2.0, 0.55)
const FLAME_GREEN := Vector3(0.0, 1.0, 0.03)
const CORE_GREEN := Vector3(0.0, 2.8, 0.4)
## A change she asks for waits until her line is spoken (taking her body mid-line would cut it off): her own line to its
## end, LINE_BACKSTOP at most; one of a group exchange, LINE_WAIT at most.
const LINE_WAIT := 20.0
const LINE_BACKSTOP := 180.0
const KEEP_SECONDS := 0.5
const SETTLE_FRAMES := 3
const TAG_SECONDS := 180.0
## Anon's request to change waits this long for her reply (the change follows the reply).
const ASK_WAIT := 90.0
## Anon's request is honoured only from this step of his friendship with her (the game's ladder: 0 Stranger,
## 1 Acquaintance, 2 Friend, 3 Good Friend, 4 Best Friend, 5 Blood Brothers, 6 Kindred Soul).
const TRUST_LEVEL := 4
## A pony's words count as her verdict on the claim for this long after she heard it.
const CLAIM_WAIT := 180.0
const SUMMON_COOLDOWN := 20.0
const SUMMON_RETRY := 5.0
const SUMMON_WAIT := 300.0
const SUMMON_STAY := 30.0
const VISIT_GREETING := "[Observed situation, not player speech] You have come down to Ponyville for the day as Golden Feather, in disguise, and have just found Anon. Greet him warmly and briefly as Golden Feather; one or two short sentences, no action tags."
const SUMMON_GREETING := "[Observed situation, not player speech] Anon asked to see you as Golden Feather. You have just arrived for a quiet visit, in disguise, and are glad to spend a little time with him. Greet him warmly and briefly as Golden Feather; one or two short sentences, no action tags."

var game: Node
## Her form for the current appearance (saved, so a resident Celestia keeps it across a reload).
var disguised := false
## Her body now, in either form.
var actor: Node3D
## True while her body is being swapped.
var changing := false
var mask: Node
## The Changeling Amulet (amulet.gd): where it is; she can take Golden Feather's shape only while she wears it.
var amulet: Node

var _pending := {}
var _tellers := {}
## When each pony last heard the claim (by _clock).
var _claim_at := {}
## Anon's request to change, waiting for her reply: {"on": bool, "at": clock}, or empty.
var _asked := {}
var _clock := 0.0
var _keep_in := 0.0
## A change she asked for, waiting for her line to end: -1 none, 0 back to Celestia, 1 to Golden Feather.
var _wanted := -1
var _wanted_since := -1.0
var _last_summon := -100.0
var _summon_until := -1.0
var _summon_next := 0.0


func _ready() -> void:
	add_to_group(OWNER + "_mod")
	add_to_group("pony_prompt_notes")
	AMULET.repair_shop_users(true)   # 0.6.11/0.6.13: a catalogue compiled before our shop extension (another mod's) can't hold the amulet
	mask = MASK.new()
	mask.name = "Mask"
	mask.mod = self
	add_child(mask)
	amulet = AMULET.new()
	amulet.name = "Amulet"
	amulet.mod = self
	add_child(amulet)
	Mods.world_ready.connect(_on_world_ready)
	Mods.world_closed.connect(_on_world_closed)
	# Her own tail must not share the template's cached anchored tail (body.gd before_ready / after_ready): her body is
	# caught as it enters the tree, before its _ready attaches the hair.
	get_tree().node_added.connect(_on_node_added)
	# Her body takes Celestia's id first, then it is recognised as hers (watchers run in this order, on the body's ready).
	Mods.on_node("class:CharacterBody3D", _actor_ready)
	Mods.on_node("res://world/ai/conversation_director.gd", _on_director)
	if Mods.game != null: _on_world_ready(Mods.game)


func _actor_ready(node: Node) -> void:
	if node.has_meta(BODY.MADE_AS): BODY.named(node)
	if _is_celestia(node): _on_celestia(node)


func _on_node_added(node: Node) -> void:
	if node.has_meta(BODY.MADE_AS): BODY.before_ready(node)


static func _is_celestia(node: Node) -> bool:
	if not is_instance_valid(node) or not node.has_method("refresh_geometry_variant") or not ("identity" in node): return false
	var who: Resource = node.get("identity")
	return who != null and str(who.get("id")) == ID


static func _is_director(node: Node) -> bool:
	return is_instance_valid(node) and node.has_signal("transcript") and node.has_method("register_character")


func _state() -> Dictionary:
	return Mods.state(OWNER)


func _save() -> void:
	Mods.save_changed()


func _on_world_ready(world: Node) -> void:
	game = world
	actor = null
	changing = false
	_wanted = -1
	_pending.clear()
	_tellers.clear()
	_claim_at.clear()
	_asked = {}
	_summon_until = -1.0
	var state := _state()
	if state.has("known"):
		if bool(state.known): state.anon_knows = true
		state.erase("known")
	_luna_knows()
	amulet.world_ready()
	# A visit always decides her form afresh, so a saved form only matters for a Celestia who lives here.
	# 0.7.0: stranded as Golden Feather (Anon has the amulet) she stays Golden Feather until she has it back.
	disguised = bool(state.get("disguised", false)) and ((_resident() and amulet.can_disguise()) or amulet.holder() == "anon")
	state.disguised = disguised
	mask.world_ready()
	var director := _director()
	if director != null: _on_director(director)


func _on_world_closed(_world: Variant = null) -> void:
	var director := _director()
	if director != null and director.transcript.is_connected(_on_player_line): director.transcript.disconnect(_on_player_line)
	game = null
	actor = null
	changing = false


func _on_director(node: Node) -> void:
	if _is_director(node) and not node.transcript.is_connected(_on_player_line): node.transcript.connect(_on_player_line)


## One of her bodies is ready. Golden Feather's gets her mane's paint. A resident Celestia whose saved form doesn't
## match the body the game gave her changes out of everypony's sight (no flame: nopony saw her arrive).
func _on_celestia(node: Node) -> void:
	if not _is_celestia(node): return
	# Her body is already here and this is another one (another mod's copy of her, such as a mirror's): not hers.
	if _here() and node != actor and not changing: return
	actor = node as Node3D
	if BODY.is_golden(node): BODY.dress(node)
	if not changing and BODY.is_golden(node) != disguised: _wanted = 1 if disguised else 0


func _exit_tree() -> void:
	actor = null


func _process(delta: float) -> void:
	_clock += delta
	_keep_in -= delta
	if _keep_in > 0.0 or not _playable(): return
	_keep_in = KEEP_SECONDS
	if _here():
		_summon_until = -1.0
		if BODY.is_golden(actor): BODY.keep(actor)
		if _wanted >= 0 and not changing and not _line_holds():
			var on := _wanted == 1
			_wanted = -1
			change_form(on, BODY.is_golden(actor) == disguised)
	amulet.recall_tick()
	if not _here() and _summon_until > _clock and _clock >= _summon_next:
		_try_summon()


func _playable() -> bool:
	return is_instance_valid(game) and game.get_node_or_null("LoadingCover") == null and game.get("title_active") != true


func _here() -> bool:
	return is_instance_valid(actor) and actor.is_inside_tree() and not actor.is_queued_for_deletion()


func _director() -> Node:
	var director: Node = game.get("director") as Node if is_instance_valid(game) else null
	return director if _is_director(director) else null


func _population() -> Node:
	return game.get("population") as Node if is_instance_valid(game) else null


func _resident() -> bool:
	var population := _population()
	var config: Object = population.get("config") as Object if population != null and "config" in population else null
	var assignments: Variant = config.get("assignments") if config != null else null
	return assignments is Dictionary and (assignments as Dictionary).has(ID)


# --- The mask's questions, from llm_ext.gd ------------------------------------------------------------------------


func id_mask() -> Array:
	return mask.call("pair")


func presented_events() -> Dictionary:
	return mask.call("presented_events")


func golden_packed() -> PackedScene:
	return BODY.packed(_population())


# --- Her form ---------------------------------------------------------------------------------------------------


## Called by golden_visits.gd as a visit begins (only when she is not already in the world).
func begin_visit(golden: bool) -> void:
	_set_disguised((golden and amulet.can_disguise()) or amulet.stranded())


## Called by golden_visits.gd when a visit ends: the disguise of that visit ends with it.
func end_visit() -> void:
	actor = null
	_wanted = -1
	_set_disguised(amulet.stranded())


func _set_disguised(on: bool) -> void:
	var was := disguised
	disguised = on
	var state := _state()
	state.disguised = on
	if on: state.seen = true
	if was != on: mask.call("changed", on)
	_save()


## Her body swapped for the other form's, at the spot she stands, facing the same way. With `effect`, inside the
## amulet's green flame (and Anon, if he's near, sees it: he knows her secret then).
func change_form(on: bool, effect := true) -> bool:
	if changing or not _here() or (BODY.is_golden(actor) == on and disguised == on): return false
	if on and not amulet.can_disguise():
		print("[golden_feather] she can't become Golden Feather: she isn't wearing the Changeling Amulet")
		return false
	if not on and amulet.stranded():
		print("[golden_feather] she can't be Celestia again: Anon has the Changeling Amulet")
		return false
	var packed := _packed_for(on)
	if packed == null: return false
	_swap(on, packed, effect)
	return true


func _swap(on: bool, packed: PackedScene, effect: bool) -> void:
	changing = true
	var old := actor
	var at := old.global_position
	var heading := old.global_basis.orthonormalized()
	var world := game
	var seen := effect and _player_near(old, SEEN_RANGE)
	var flame: Node3D = null
	if effect:
		flame = FLAME.new()
		flame.name = "GoldenFeatherFlame"
		game.add_child(flame)
		flame.call("setup", BASE, old)
		flame.call("tint", FLAME_GREEN, CORE_GREEN)
		flame.set("hold", true)
		await flame.peak
		if world != game: return
	var chat := _chat_clock()
	var resident := _live_entry(old)
	# While neither body is on the population's list, it must not spawn a Celestia of its own (it would, for a resident
	# Celestia, and there would be two): the game's own "visiting" mark keeps it from her, as during a princess visit.
	var held := _hold_population()
	_set_disguised(on)
	actor = null
	_gone(old)
	var body := await _bring(packed, at, heading, flame)
	if world != game: return
	if body == null:
		print("[golden_feather] her other body couldn't come; she stays as she was")
		_set_disguised(not on)
		body = await _bring(_packed_for(not on), at, heading, flame)
		if world != game: return
		seen = false
	if body != null:
		_carry_chat(chat)
		var stray := _take_stray(old, body)
		_settle(body, resident)
		if stray: _rewire(body)
		_dress_now(body)
	if held: _release_population()
	if is_instance_valid(flame): flame.call("release")
	changing = false
	if seen:
		_state().anon_knows = true
		_save()
	print("[golden_feather] %s" % ("the amulet's flame: she is Golden Feather" if disguised else "the amulet's flame: she is Princess Celestia again"))


## Her wardrobe (the Changeling Amulet) on the new body at once, not at the wardrobe's next round.
func _dress_now(body: Node3D) -> void:
	var wardrobe := get_tree().get_first_node_in_group("pony_wardrobe")
	if wardrobe != null and wardrobe.has_method("dress") and is_instance_valid(body): wardrobe.call("dress", body, ID, wardrobe.call("_season"))


## Mark her as visiting for the population while her body is swapped. True when this call set the mark (a princess
## visit sets its own, and keeps it).
func _hold_population() -> bool:
	var population := _population()
	var visiting: Variant = population.get("visiting") if population != null and "visiting" in population else null
	if not visiting is Dictionary or (visiting as Dictionary).has(ID): return false
	(visiting as Dictionary)[ID] = true
	return true


func _release_population() -> void:
	var population := _population()
	var visiting: Variant = population.get("visiting") if population != null and "visiting" in population else null
	if visiting is Dictionary: (visiting as Dictionary).erase(ID)


## A Celestia the population put on its list while her body was being swapped (it shouldn't, with the visiting mark;
## this is the safeguard): that one body is taken away. Any other Celestia in the world (another mod's copy of her, say)
## is left alone. True when one was taken (her new body then needs wiring back: the game's despawn unhooks the id).
func _take_stray(old: Variant, body: Node3D) -> bool:
	var population := _population()
	var live: Variant = population.get("live") if population != null else null
	var entry: Variant = (live as Dictionary).get(ID) if live is Dictionary else null
	if not entry is Dictionary: return false
	var other: Variant = (entry as Dictionary).get("actor")
	if not is_instance_valid(other) or not (other is Node3D) or other == body or (is_instance_valid(old) and other == old): return false
	(live as Dictionary).erase(ID)
	print("[golden_feather] the population spawned a second Celestia during her change: taken away")
	if not (other as Node3D).is_queued_for_deletion(): game.call("_despawn_resident", ID, other)
	return true


## Everything the game keys by her id, pointed at `body` again.
func _rewire(body: Node3D) -> void:
	var director := _director()
	if director != null and director.has_method("register_character") and "ai_profile" in body:
		director.call("register_character", body, String(body.get("ai_profile")))
	var social: Variant = game.get("social")
	if social is Object and is_instance_valid(social) and (social as Object).has_method("register_actor"): social.call("register_actor", ID, body)
	var runtime: Variant = game.get("relationship_runtime")
	if runtime is Object and is_instance_valid(runtime) and (runtime as Object).has_method("register_actor"): runtime.call("register_actor", body)
	var population := _population()
	var live: Variant = population.get("live") if population != null else null
	var resident: bool = live is Dictionary and ((live as Dictionary).get(ID, {}) as Dictionary).get("actor") == body
	var life: Node = game.get("life") as Node
	if resident and is_instance_valid(life) and life.has_method("attach"): life.call("attach", ID, body, false)


func _packed_for(on: bool) -> PackedScene:
	return BODY.packed(_population()) if on else BODY.celestia_packed()


## Her body through the game's resident spawn, then put exactly at `at`, facing `heading`, hidden, and held there a few
## physics frames against the game's settling before it shows (the game places a new pony 3 m clear of the others,
## which would put her outside the flame). `flame` grows round her first if she is the bigger form.
func _bring(packed: PackedScene, at: Vector3, heading: Basis, flame: Node3D) -> Node3D:
	if packed == null or not is_instance_valid(game): return null
	var population := _population()
	if population == null: return null
	var region := str(WorldLayout.nearest(at).get("id", "ponyville"))
	var config: Object = population.get("config") as Object if "config" in population else null
	var assignments: Variant = config.get("assignments") if config != null else null
	var home := str((assignments as Dictionary).get(ID, region)) if assignments is Dictionary else region
	var world := game
	var body: Node3D = await game.call("_spawn_resident", ID, home, at, packed, region, self)
	if world != game or not is_instance_valid(body): return null
	body.visible = false
	var place := Transform3D(heading, at)
	if body.has_method("reset_motion"): body.call("reset_motion", place)
	var nav: Node = body.get_node_or_null("Navigator")
	if nav != null:
		nav.set("command_owner", OWNER)
		if nav.has_method("stay"): nav.call("stay")
	for frame in SETTLE_FRAMES:
		if not is_inside_tree(): break
		await get_tree().physics_frame
		if not is_instance_valid(body): return null
		if Vector2(body.global_position.x - at.x, body.global_position.z - at.z).length() > 0.02 and body.has_method("reset_motion"): body.call("reset_motion", place)
	if is_instance_valid(flame) and bool(flame.call("fit", body)): await Signal(flame, &"fitted")
	if not is_instance_valid(body): return null
	body.visible = true
	actor = body
	return body


## The new body takes the old one's place: in her visit, or as a resident on the population's list and in the living
## world.
func _settle(body: Node3D, resident: Dictionary) -> void:
	var visits: Node = game.get_node_or_null("PrincessVisits")
	if visits != null and visits.has_method("gf_adopt") and bool(visits.call("gf_adopt", body)): return
	var nav: Node = body.get_node_or_null("Navigator")
	if nav != null:
		nav.set("command_owner", "")
		nav.set("wander_enabled", true)
	if resident.is_empty(): return
	var population := _population()
	var live: Variant = population.get("live") if population != null else null
	if live is Dictionary:
		var entry := resident.duplicate()
		entry["actor"] = body
		(live as Dictionary)[ID] = entry
	var life: Node = game.get("life") as Node
	if is_instance_valid(life) and life.has_method("attach"):
		if life.has_method("detach"): life.call("detach", ID)
		life.call("attach", ID, body, false)


func _live_entry(body: Node3D) -> Dictionary:
	var population := _population()
	var live: Variant = population.get("live") if population != null else null
	var entry: Variant = (live as Dictionary).get(ID) if live is Dictionary else null
	return (entry as Dictionary).duplicate() if entry is Dictionary and (entry as Dictionary).get("actor") == body else {}


func _gone(body: Node3D) -> void:
	if not is_instance_valid(body) or not is_instance_valid(game): return
	var population := _population()
	var live: Variant = population.get("live") if population != null else null
	if live is Dictionary and ((live as Dictionary).get(ID, {}) as Dictionary).get("actor") == body: (live as Dictionary).erase(ID)
	if not body.is_queued_for_deletion(): game.call("_despawn_resident", ID, body)


## The director carries her history from one body to the next, but not when Anon last talked with her: kept across.
func _chat_clock() -> Dictionary:
	var entry := _director_entry()
	var out := {}
	for key: String in ["chat_since", "chat_last"]:
		if entry.has(key): out[key] = entry[key]
	return out


func _carry_chat(clock: Dictionary) -> void:
	var entry := _director_entry()
	for key: String in clock: entry[key] = clock[key]


func _director_entry() -> Dictionary:
	var director := _director()
	var entry: Variant = (director.get("characters") as Dictionary).get(ID) if director != null else null
	return entry if entry is Dictionary else {}


## Her own line, to its end (LINE_BACKSTOP at most), or a group exchange she is in (LINE_WAIT at most).
func _line_holds() -> bool:
	var director := _director()
	var speaking := director != null and director.has_method("participant_busy") and bool(director.call("participant_busy", ID))
	if not speaking:
		_wanted_since = -1.0
		return false
	if _wanted_since < 0.0: _wanted_since = _clock
	var own := "_current" in director and str(director.get("_current")) == ID
	if _clock - _wanted_since <= (LINE_BACKSTOP if own else LINE_WAIT): return true
	_wanted_since = -1.0
	return false


func _player_near(body: Node3D, distance: float) -> bool:
	var player: Node3D = game.get("player") as Node3D if is_instance_valid(game) else null
	return player != null and player.is_inside_tree() and player.global_position.distance_to(body.global_position) <= distance


# --- The tags and what ponies hear (from director_ext.gd) --------------------------------------------------------


## The raw reply before the game decodes it: keep our tags until the line is really heard.
func take_tags(text: String, current: String, group: bool) -> String:
	var taken := SECRET.take(text, current, group)
	for speaker: String in taken.tags:
		_pending[speaker] = {"tags": taken.tags[speaker], "at": _clock}
		print("[golden_feather] %s used %s" % [speaker, ", ".join(PackedStringArray(taken.tags[speaker]))])
	return taken.text


## Every line that was actually spoken, with the ponies who heard it.
func heard(speaker: String, listener: String, text: String, audience: Array) -> void:
	amulet.heard(speaker, listener, text, audience)
	for id: String in _pending.keys():
		if _clock - float(_pending[id].at) > TAG_SECONDS: _pending.erase(id)
	var lower := text.to_lower()
	if SECRET.mentions(lower):
		for id: String in audience:
			if id != speaker:
				_tellers[id] = speaker
				# The claim itself: both her names, or Celestia's while Golden Feather is here.
				if "celestia" in lower and ("golden feather" in lower or (disguised and _here())): _claim_at[id] = _clock
	if _pending.has(speaker):
		var tags: Array = _pending[speaker].tags
		_pending.erase(speaker)
		_commit(speaker, tags, audience)
	_listen(speaker, listener, text, lower, audience)
	if not (disguised and _here()): return
	if speaker == ID and PROMETHEA in lower and TWILIGHT in audience and not _knows(TWILIGHT):
		_learn(TWILIGHT, "promethea")
	if (speaker == ID and listener == "player") or (speaker == "player" and listener == ID):
		if not bool(_state().get("anon_met", false)):
			_state().anon_met = true
			_save()


func _commit(speaker: String, tags: Array, audience: Array) -> void:
	for tag: String in tags:
		match tag:
			"disguise", "reveal":
				if speaker != ID or not _here(): continue
				var watchers := _watchers()
				for id: String in audience:
					if id != ID and not _knows(id) and id not in watchers: watchers.append(id)
				if watchers.is_empty():
					_wanted = 1 if tag == "disguise" else 0
					_wanted_since = -1.0
				else: print("[golden_feather] she won't change form in front of %s" % ", ".join(watchers))
			"believe":
				# Twilight is convinced only by the Spell of Promethea; Celestia needs no convincing.
				if speaker != ID and speaker != TWILIGHT and not _knows(speaker): _learn(speaker, str(_tellers.get(speaker, "")))
			"doubt":
				if speaker != ID and speaker != "player" and not _knows(speaker):
					_list("doubters")[speaker] = {"from": str(_tellers.get(speaker, "")), "day": _day()}
					_save()


## What words alone decide: Anon asking her to change (it happens after her reply to him), and a pony who heard the
## claim saying she believes it or not. Twilight's mind is never changed this way.
func _listen(speaker: String, listener: String, text: String, lower: String, audience: Array) -> void:
	if speaker == "player":
		if _here() and not changing and (listener == ID or (ID in audience and SECRET.mentions(lower))):
			var want := SECRET.request(text, disguised)
			if want >= 0 and (want == 1) != disguised and not bool(_state().get("anon_knows", false)):
				print("[golden_feather] Anon asked her to change, but he doesn't know her secret")
			elif want == 1 and not disguised and not amulet.can_disguise():
				print("[golden_feather] Anon asked her to become Golden Feather, but she isn't wearing the Changeling Amulet")
			elif want >= 0 and (want == 1) != disguised and not _trusts_anon():
				print("[golden_feather] Anon asked her to change, but he isn't her best friend yet (%s)" % _friendship()[1])
			elif want >= 0 and (want == 1) != disguised:
				_asked = {"on": want == 1, "at": _clock}
				print("[golden_feather] Anon asked her to become %s" % ("Golden Feather" if want == 1 else "Celestia"))
		return
	if speaker == ID:
		if not _asked.is_empty():
			var asked := _asked
			_asked = {}
			if _clock - float(asked.at) <= ASK_WAIT and bool(asked.on) != disguised:
				_commit(ID, ["disguise" if bool(asked.on) else "reveal"], audience)
		return
	if speaker == TWILIGHT or _knows(speaker) or not _claim_at.has(speaker): return
	if _clock - float(_claim_at[speaker]) > CLAIM_WAIT: return
	var said := SECRET.verdict(text)
	if said == "believe":
		_learn(speaker, str(_tellers.get(speaker, "")))
		_claim_at.erase(speaker)
	elif said == "doubt" and not _list("doubters").has(speaker):
		_list("doubters")[speaker] = {"from": str(_tellers.get(speaker, "")), "day": _day()}
		_save()
		print("[golden_feather] %s heard it and doesn't believe it" % speaker)


## Anon's friendship with her, as the game's ladder shows it: [level, name].
func _friendship() -> Array:
	var context: Node = game.get("world_context") as Node if is_instance_valid(game) else null
	var bonds: Variant = context.get("player_bonds") if context != null else null
	if not (bonds is Object) or not is_instance_valid(bonds) or not (bonds as Object).has_method("bond_state"): return [0, "unknown"]
	var row: Variant = (bonds as Object).call("bond_state", ID)
	if not row is Dictionary: return [0, "unknown"]
	return [int((row as Dictionary).get("friend_level", 0)), str((row as Dictionary).get("friend_name", ""))]


func _trusts_anon() -> bool:
	return int(_friendship()[0]) >= TRUST_LEVEL


func _learn(id: String, from: String) -> void:
	_list("knowers")[id] = {"from": from, "day": _day()}
	_list("doubters").erase(id)
	_save()
	print("[golden_feather] %s now knows Golden Feather is Celestia (%s)" % [id, from])


func _luna_knows() -> void:
	var knowers := _list("knowers")
	if str((knowers.get(LUNA, {}) as Dictionary).get("from", "")) == "sister": return
	knowers[LUNA] = {"from": "sister", "day": 0}
	_list("doubters").erase(LUNA)
	_save()


func _knows(id: String) -> bool:
	return _list("knowers").has(id)


func _list(key: String) -> Dictionary:
	var state := _state()
	if not (state.get(key) is Dictionary): state[key] = {}
	return state[key]


func _day() -> int:
	var clock := get_node_or_null("/root/TimeOfDay")
	return int(clock.get("day")) if clock != null else 0


## Ponies who don't know the secret and could see her: she will not change form in front of them.
func _watchers() -> Array[String]:
	var found: Array[String] = []
	var director := _director()
	if director == null or not _here(): return found
	var awareness: Variant = director.get("awareness")
	var sight := awareness is Object and is_instance_valid(awareness) and (awareness as Object).has_method("visible")
	var characters: Dictionary = director.get("characters")
	for id: String in characters:
		var node: Variant = (characters[id] as Dictionary).get("node")
		if id == ID or _knows(id) or not is_instance_valid(node) or not (node is Node3D) or not (node as Node3D).is_inside_tree() or not (node as Node3D).is_visible_in_tree(): continue
		var apart := (node as Node3D).global_position.distance_to(actor.global_position)
		if apart <= NEAR or (apart <= SIGHT and (not sight or bool(awareness.call("visible", node, actor)) or bool(awareness.call("visible", actor, node)))): found.append(id)
	return found


func _name_of(id: String) -> String:
	if id == "player": return "Anon"
	var director := _director()
	var entry: Variant = (director.get("characters") as Dictionary).get(id) if director != null else null
	if entry is Dictionary: return str((entry.profile as Dictionary).get("name", id)) if entry.get("profile") is Dictionary else id
	return id.capitalize() if id != "" else "Somepony"


## The game asks this for every pony's situation block.
func prompt_note(id: String) -> String:
	var state := _state()
	var here := disguised and _here()
	if id == ID:
		if not _here(): return ""
		var knowers: Array[String] = []
		var doubters: Array[String] = []
		for who: String in _list("knowers"): knowers.append("%s (%s)" % [_name_of(who), SECRET.how(_list("knowers")[who], _name_of).to_lower()])
		for who: String in _list("doubters"): doubters.append(_name_of(who))
		var watchers: Array[String] = []
		for who: String in _watchers(): watchers.append(_name_of(who))
		# 0.7.0 (user): Anon may ask her to change only when he knows her secret (and is her Best Friend or closer).
		var note: String = SECRET.celestia_note(disguised, knowers, doubters, bool(state.get("anon_knows", false)), watchers, _knows(TWILIGHT),
			_trusts_anon() and bool(state.get("anon_knows", false)), amulet.can_disguise()) + " " + amulet.celestia_note()
		return note + _visit_note(id)
	# Luna's knowing alone (she always does) doesn't bring Golden Feather into other ponies' notes; her own note has it.
	var others := _list("knowers").keys().filter(func(who: Variant) -> bool: return str(who) != LUNA)
	var in_play := bool(state.get("seen", false)) or bool(state.get("anon_knows", false)) or not others.is_empty()
	if not (here or in_play or id == LUNA): return _visit_note(id).strip_edges() if id == LUNA else ""
	var note := SECRET.pony_note(id, here, _list("knowers").get(id, {}), _list("doubters").get(id, {}), _name_of)
	if id == LUNA and not amulet.luna_note().is_empty(): note += " " + amulet.luna_note()
	return note + (_visit_note(id) if id == LUNA else "")


# --- The debug console (console_ext.gd) ------------------------------------------------------------------------


## The pony knows, as if Anon had told her and she believed him (Twilight: as if Golden Feather had named the Spell of
## Promethea to her, the only way she can know).
func debug_tell(id: String, pony_name: String) -> String:
	if id == ID: return "Celestia knows her own secret."
	if _knows(id): return "%s already knows." % pony_name
	_learn(id, "promethea" if id == TWILIGHT else "player")
	return "%s now knows Golden Feather is Princess Celestia." % pony_name


func debug_forget(id: String, pony_name: String) -> String:
	if id == LUNA: return "Luna always knows: she is Celestia's sister."
	var had := _knows(id) or _list("doubters").has(id)
	_list("knowers").erase(id)
	_list("doubters").erase(id)
	_save()
	return ("%s no longer knows." % pony_name) if had else ("%s didn't know." % pony_name)


## Change her form now, from the console: in the flame, whoever is watching (it reports who saw).
func debug_change(on: bool) -> String:
	if not _here(): return "Golden Feather isn't here: she can only change while she's in the world."
	if changing: return "She is already changing form."
	if BODY.is_golden(actor) == on and disguised == on: return "She is already %s." % ("Golden Feather" if on else "Princess Celestia")
	if not on and amulet.stranded(): return "She can't: Anon has the Changeling Amulet (gf amulet celestia gives it back)."
	var watchers: Array[String] = []
	for who: String in _watchers(): watchers.append(_name_of(who))
	_wanted = -1
	if not change_form(on): return "She couldn't change form (her other body couldn't be made)."
	var seen := (" %s saw it, but still doesn't know (use gf tell)." % ", ".join(watchers)) if not watchers.is_empty() else ""
	return "She changes into %s.%s" % ["Golden Feather" if on else "Princess Celestia", seen]


func debug_who() -> String:
	var knowers: Array[String] = []
	for who: String in _list("knowers"): knowers.append("%s (%s)" % [_name_of(who), SECRET.how(_list("knowers")[who], _name_of).to_lower()])
	var doubters: Array[String] = []
	for who: String in _list("doubters"): doubters.append(_name_of(who))
	var lines: Array[String] = []
	lines.append("Golden Feather: she is %s." % ("Golden Feather now" if disguised and _here() else ("Princess Celestia now" if _here() else "away")))
	lines.append("Anon knows: %s" % ("yes" if bool(_state().get("anon_knows", false)) else "no"))
	var friendship := _friendship()
	lines.append("Anon's friendship: %s (asking her to change works from Best Friend: %s)" % [friendship[1], "yes" if _trusts_anon() else "not yet"])
	lines.append("Know: %s" % (", ".join(knowers) if not knowers.is_empty() else "nopony"))
	lines.append("Doubt: %s" % (", ".join(doubters) if not doubters.is_empty() else "nopony"))
	lines.append(amulet.status())
	if _here():
		var watchers: Array[String] = []
		for who: String in _watchers(): watchers.append(_name_of(who))
		if changing: lines.append("Changing form now.")
		elif not watchers.is_empty(): lines.append("She won't change form now: %s could see her and %s know." % [", ".join(watchers), "doesn't" if watchers.size() == 1 else "don't"])
		else: lines.append("She may change form now if she chooses (her notes offer it).")
	return "\n".join(lines)


## The notes of every member of a group exchange (director_ext.gd), each for her own lines only.
func group_notes(members: Array) -> String:
	var parts: Array[String] = []
	for id: Variant in members:
		var note := prompt_note(str(id))
		if not note.is_empty(): parts.append("Participant %s only (private; the others are not told this):\n%s" % [str(id), note])
	if parts.is_empty(): return ""
	return "GOLDEN FEATHER NOTES\nIn this exchange, a participant's [gf:...] tag, when her own note offers it, is one of her own tags: it goes at the end of her own line, is private, and is never spoken. \"Your reply\" in a note means that participant's own line.\n\n" + "\n\n".join(parts)


# --- Asking for her while she is away ---------------------------------------------------------------------------


## 0.7.0 (user): Anon can no longer call Golden Feather by words; only the debug console's `gf visit` brings her.
const WORD_SUMMON := false


func _on_player_line(text: String) -> void:
	if not WORD_SUMMON: return
	if not _playable() or _here() or _clock - _last_summon < SUMMON_COOLDOWN: return
	if not SECRET.summons(text, _alone()) or not _may_summon(): return
	if not amulet.can_disguise():
		print("[golden_feather] Anon called Golden Feather, but Celestia isn't wearing the Changeling Amulet")
		return
	_last_summon = _clock
	_summon_until = _clock + SUMMON_WAIT
	_try_summon()


## Console `gf visit`: a visit as Golden Feather now (the game's own visit, story-style so it isn't refused for the
## town's assignments or Anon being indoors). "" when she's on her way, else why not.
func debug_visit() -> String:
	if not _playable(): return "No world is running."
	if _here(): return "Celestia is already here (as %s)." % ("Golden Feather" if disguised else "Princess Celestia")
	if not amulet.can_disguise() and not amulet.stranded(): return "Celestia isn't wearing the Changeling Amulet: she can't come as Golden Feather."
	var clock := get_node_or_null("/root/TimeOfDay")
	if clock != null and bool(clock.call("is_night")): return "It's night: her day visit would end at once. Try again in daylight."
	var visits: Node = game.get_node_or_null("PrincessVisits")
	if visits == null: return "The game's princess visits aren't running."
	if not (visits.get("visit") as Dictionary).is_empty(): return "Another princess visit is under way (%s)." % str((visits.get("visit") as Dictionary).get("id", "?"))
	if not bool(visits.call("start", ID, VISIT_GREETING, SUMMON_STAY, false, true, true)): return "The visit couldn't start (no camera or population yet?)."
	return "Golden Feather is on her way; she'll stay until sunset."


## A royal visit lasting the day (golden_visits.gd): the princess knows she has the whole day (night) here.
func _visit_note(id: String) -> String:
	var visits: Node = game.get_node_or_null("PrincessVisits") if is_instance_valid(game) else null
	if visits == null or not visits.has_method("royal_day") or not bool(visits.call("royal_day")): return ""
	if str((visits.get("visit") as Dictionary).get("id", "")) != id: return ""
	if id == LUNA: return " You are spending the whole night in Ponyville and will return to the night sky at daybreak: there is no need to hurry away."
	return " You are spending the whole day in Ponyville and will fly home to Canterlot at sunset: there is no need to hurry back."


## If a visit can't start yet (another princess is here, Anon is indoors...), keep asking for a few minutes.
func _try_summon() -> void:
	_summon_next = _clock + SUMMON_RETRY
	var visits: Node = game.get_node_or_null("PrincessVisits")
	if visits != null and bool(visits.call("start", ID, SUMMON_GREETING, SUMMON_STAY, false, true, true)): _summon_until = -1.0


func _alone() -> bool:
	var director := _director()
	var player: Node3D = game.get("player") as Node3D
	if director == null or player == null: return true
	for entry: Variant in (director.get("characters") as Dictionary).values():
		var node: Variant = (entry as Dictionary).get("node")
		if is_instance_valid(node) and node is Node3D and (node as Node3D).is_inside_tree() \
				and (node as Node3D).global_position.distance_to(player.global_position) <= EARSHOT: return false
	return true


## Anon can call her if he knows her secret, has met Golden Feather, has met Celestia, or is her friend or more.
func _may_summon() -> bool:
	var state := _state()
	if bool(state.get("anon_knows", false)) or bool(state.get("anon_met", false)): return true
	var context: Node = game.get("world_context") as Node
	var bonds: Node = context.get("player_bonds") as Node if context != null else null
	if bonds != null:
		var known: Variant = bonds.call("knowledge", ID)
		if known is Dictionary and bool(known.get("met", false)): return true
		var row: Variant = bonds.call("record_for", ID)
		if row is Dictionary and BONDS.STAGES.find(str(row.get("stage", ""))) >= BONDS.STAGES.find("friend"): return true
	var impressions: Variant = context.get("impressions") if context != null else null
	if impressions is Node and is_instance_valid(impressions):
		var profile: Variant = impressions.call("profile", ID)
		if profile is Dictionary: return int(profile.get("friendship", 0)) >= 25 or int(profile.get("love", 0)) >= 5
	return false
