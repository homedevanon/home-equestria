extends Node
## The mirror pool's copies, kept: a copy stays, wherever the pool is, until she is sent back into it by
## the spell Twilight cast in Too Many Pinkie Pies (Twilight and Starlight one at a time, the princesses
## any or all: pool_flow.gd _cast_from_gaze). While the mod is switched off in Settings > Mods they are
## kept but out of the world (_process), and come back when it is on again. Each is a pony of her own under
## an id of her own (pinkie_pie_copy_3), kept in the world's save as a row of this mod's save section
## (Mods.state: "copies": whose copy she is, what she remembered coming out, where she is), and spawned
## through the game like any resident (game_residents.gd _spawn_resident): once the player comes within the
## population's ACTIVATE_DISTANCE of her, and let go of again past its RELEASE_DISTANCE while he cannot see
## her, as pony_population.gd reconcile streams the town's residents.
## - She is made as the one she came from: the identity is the original's while her body's _ready runs, so
##   what the game sets up from a pony's id there (her cutie mark's fit, her tail, Celestia's size, Vinyl's
##   glasses) is the original's too; she takes her own id before the game wires her up (_named).
## - From the one she came from she has her standing with the player (bond, feelings), her talk, her gifts,
##   the clothes she wears by default (pony_wardrobe.gd DEFAULT_WEAR), whatever she had taken off, Pinkie's
##   bounce (pool_bounce.gd), and her schedule if she has one (the Mane 6 and Spike); in a game with
##   trading, her purse, belongings and tastes too (pool_mechanics.gd).
## - From then on she lives as herself: what she sees and hears goes into the journal under her own id like
##   anypony's, and the one she came from knows of it only what she was there for.
## - At most `limit` copies, and none that could take the world's bond records past what a save holds
##   (player_bonds.gd valid_save: 256): then the pool's magic runs dry.

## Emitted when a copy is made or sent back.
signal changed

const AI_CONFIG := preload("res://world/ai/ai_config.gd")
const WARDROBE := preload("res://world/characters/accessories/pony_wardrobe.gd")
const SEND_BACK := preload("res://mods/mirror_pool/send_back.gd")
const BOUNCE := preload("res://mods/mirror_pool/pool_bounce.gd")
const MECHANICS := preload("res://mods/mirror_pool/pool_mechanics.gd")
const LIMIT := 100
## player_bonds.gd valid_save refuses more than 256; the rest is room for ponies he has yet to meet.
const RECORDS_LIMIT := 250
## pony_population.gd ACTIVATE_DISTANCE and RELEASE_DISTANCE.
const ACTIVATE := 240.0
const RELEASE := 360.0
## Sent back all at once, the nearest this many fly back to the pool one after another, this far apart;
## the rest, and any farther off than SHOWN_FAR, simply go.
const SHOWN_MOST := 30
const SHOWN_FAR := 120.0
const STAGGER := 0.12
## Left resting after a command (pony_action_executor.gd _release: "rest_after_command") this long, a
## copy goes back to her day: a resident's day (the living world) takes her navigator back by itself,
## and a copy has none to.
const REST_FOR := 120.0
const RESTING := "rest_after_command"
const HEARD_MOST := 6
## hybrid_mare.gd's ai_profile before its _ready takes the identity's.
const DEFAULT_PROFILE := "res://world/ai/characters/rainbow_dash.json"
## Her meta while she is made: the id she takes once her body is ready (_named).
const MADE_AS := &"pool_made_as"
const COPY_PERSONA := "\n\nYOU ARE A COPY: you came out of Anon's mirror pool when %s went in, every bit as much her, with all her memories up to then. She (id %s) and her other copies (ids %s_copy_1, %s_copy_2 and so on) are you too, and none of you is less real. Since you came out you have lived your own life: she knows only what she was there for, and so do you."
const NICKNAMES := {"pinkie_pie": ["Pinky", "Pinks"]}
## What she remembers coming out: the journal's memory sections for the pony she came from
## (story_memory.gd context_for); a copy of a copy has her source's too, at most twice this.
const MEMORY_BUDGET := 4200

var mod: Node   # main.gd
## The most copies there may be, and the distances she streams in and out at; a test may change them.
var limit := LIMIT
var activate := ACTIVATE
var release := RELEASE
var rest_for := REST_FOR
var live := {}         # copy id -> her body, while she is out in the world
var _coming := {}      # copy id -> true while she is being made
var _spawning := ""    # the copy being streamed in (one at a time)
var _retry := {}       # copy id -> when (ms) to try her spawn again
var _resting := {}     # copy id -> since when (ms) she has rested after a command
var _tick := 0.0


func _ready() -> void:
	Mods.on_node(func(node: Node) -> bool: return node.has_meta(MADE_AS), _named)
	Mods.world_closed.connect(func(_world: Node) -> void:
		live.clear(); _coming.clear(); _retry.clear(); _spawning = "")


## This world's copies: id -> {of, from, day, memory, region, at, yaw}.
func rows() -> Dictionary:
	var state := Mods.state(mod.STATE_ID)
	if not state.get("copies") is Dictionary: state["copies"] = {}
	return state.copies


## The highest copy number each pony's copies have had in this world: original id -> number.
func _numbers() -> Dictionary:
	var state := Mods.state(mod.STATE_ID)
	if not state.get("numbers") is Dictionary: state["numbers"] = {}
	return state.numbers


func is_copy(id: String) -> bool:
	return rows().has(id)


## The pony a copy (or a copy of a copy) was first made from, or the id itself for a pony who is none.
func original_of(id: String) -> String:
	return str((rows().get(id, {}) as Dictionary).get("of", id))


## Her body out in the world, or null; also null if it was freed (`as` on a freed object is an error).
func body_of(id: String) -> Node3D:
	var copy: Variant = live.get(id)
	return copy as Node3D if is_instance_valid(copy) else null


func count() -> int:
	return rows().size()   # a copy being made has her row from the start (make)


## Room for one more copy: fewer than `limit`, and the bond records with every copy holding one (as each
## will, once she has met the player) still within a save's.
func room() -> bool:
	if count() >= limit: return false
	var context: Node = mod.game.get("world_context") if is_instance_valid(mod.game) else null
	var bonds: Node = context.get("player_bonds") if context != null else null
	if bonds == null: return true
	var records: Dictionary = bonds.data.get("records", {})
	var without := 1   # the one about to be made; those being made have rows, counted below
	for id: String in rows():
		if not records.has(id): without += 1
	return records.size() + without <= RECORDS_LIMIT


## At a world's load: the files written for another world's copies go, and the standing of any copy
## not in this world's list (one of a version before this one, which did not keep them).
func load_world() -> void:
	live.clear(); _coming.clear(); _retry.clear(); _spawning = ""
	var state := Mods.state(mod.STATE_ID)
	for key: String in state.keys():
		if key not in ["copies", "numbers", "open"]: state.erase(key)   # what versions before this one kept
	var folder := _folder()
	if DirAccess.dir_exists_absolute(folder):
		for file: String in DirAccess.get_files_at(folder): DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(file)))
	forget_standing()
	MECHANICS.load_world(_context(), rows())
	changed.emit()


func _process(delta: float) -> void:
	_tick -= delta
	if _tick > 0.0: return
	_tick = 1.0
	var game: Node = mod.game
	if not is_instance_valid(game) or game.get("title_active") == true: return
	var anchor := _anchor()
	if anchor == null: return
	# Switched off: kept with the world, but none out in it until the mod is on again (they stream back in
	# then, as ever). At the next launch without the mod, nopony makes them; its save section keeps them.
	if bool(mod.session.call("switched_off")):
		if not live.is_empty():
			var out := 0
			for id: String in live.keys():
				var copy: Variant = live[id]
				if is_instance_valid(copy):
					mod.pool_flow.release(copy as Node3D)
					game._despawn_resident(id, copy)
					out += 1
				live.erase(id)
			print("[pool] switched off: %d %s out of the world until it is on again" % [out, "copy" if out == 1 else "copies"])
		return
	var moved := false
	for id: String in live.keys():
		var copy := body_of(id)
		if copy == null or not copy.is_inside_tree():
			live.erase(id)
			continue
		moved = _note_where(id, copy) or moved
		_back_to_her_day(id, copy)
		if _flat(copy.global_position, anchor.global_position) > release and not _in_view(copy, anchor) and not _pinned(copy):
			print("[pool] %s streams out" % id)
			game._despawn_resident(id, copy)
			live.erase(id)
	if moved: Mods.save_changed()
	if _spawning != "": return
	var best := ""
	var best_distance := INF
	for id: String in rows():
		if live.has(id) or _coming.has(id) or Time.get_ticks_msec() < int(_retry.get(id, 0)): continue
		var distance := _flat(_vec(rows()[id].get("at")), anchor.global_position)
		if distance < activate and distance < best_distance:
			best = id
			best_distance = distance
	if best != "": _stream_in(best)


func _stream_in(id: String) -> void:
	var copy := await _spawn(id, _vec(rows()[id].get("at")))
	if copy != null:
		copy.visible = true
		print("[pool] %s streams in" % id)


## A new copy of `actor`, under the pool at `at`, out of sight (pool_flow.gd shows her). Null when she
## could not be made.
func make(actor: Node3D, at: Vector3) -> Node3D:
	var source := str(actor.identity.id)
	var original := original_of(source)
	var number := next_number(original)
	var id := "%s_copy_%d" % [original, number]
	_numbers()[original] = number
	rows()[id] = {"of": original, "from": source, "day": int(TimeOfDay.day), "memory": _memory_for(source),
		"region": str(actor.get_meta("navigation_region", "ponyville")), "at": _list(at), "yaw": actor.rotation.y}
	_coming[id] = true
	var copy := await _spawn(id, at, false)
	_coming.erase(id)
	if copy == null:
		rows().erase(id)
		print("[pool] no copy of %s: %s" % [original, mod.game.get("spawn_failure") if is_instance_valid(mod.game) else "no world"])
		return null
	# Her size as the one who went in had it (a pony's size can differ from her kind's), when it does
	# differ. The setter takes the size before what her kind adds (hybrid_mare.gd: a filly's FILLY_SCALE),
	# so the size she has at 1.0 says what to ask for; asking for hers outright made fillies smaller twice.
	if copy.has_method("set_body_scale") and actor.get("body_scale") != null and copy.get("body_scale") != null and copy.get_script() == actor.get_script():
		var wanted := float(actor.body_scale)
		if not is_equal_approx(float(copy.body_scale), wanted):
			copy.set_body_scale(1.0)
			var kind := float(copy.body_scale)
			if kind > 0.0: copy.set_body_scale(wanted / kind)
	_share_standing(source, id)
	_share_talk(source, id)
	_share_wardrobe(source, id)
	MECHANICS.share(_context(), source, id, original)
	Mods.save_changed()
	changed.emit()
	print("[pool] %s came up as %s" % [source, id])
	return copy


## Her body, spawned at `at` through the game, made as the pony she is a copy of and dressed as her
## (_dress). Null when it could not be (she is tried again a while later).
func _spawn(id: String, at: Vector3, shown := true) -> Node3D:
	var game: Node = mod.game
	var population: Node = mod._population()
	var row: Dictionary = rows().get(id, {})
	if row.is_empty() or population == null or not is_instance_valid(game): return null
	var original := str(row.get("of", ""))
	var path := str(population.available.get(original, ""))
	var scene := load(path) as PackedScene if path != "" and ResourceLoader.exists(path) else null
	if scene == null: return _failed(id, "no scene for %s" % original)
	var rig: Node3D = scene.instantiate()
	var identity := rig.get("identity") as Resource
	if identity == null:
		rig.free()
		return _failed(id, "%s has no identity" % original)
	identity = identity.duplicate()
	var own := str(rig.get("ai_profile")) if rig.get("ai_profile") != null else ""
	var profile := _write_profile(id, row, own if own != "" and own != DEFAULT_PROFILE else str(identity.get("ai_profile")))
	if profile == "":
		rig.free()
		return _failed(id, "no profile for %s" % original)
	identity.ai_profile = profile
	rig.set("identity", identity)
	rig.set("ai_profile", profile)
	rig.set_meta(MADE_AS, id)
	rig.visible = shown
	var packed := PackedScene.new()
	var ok := packed.pack(rig) == OK
	rig.free()
	if not ok: return _failed(id, "could not pack her")
	_spawning = id
	var region := str(row.get("region", "ponyville"))
	var copy: Node3D = await game._spawn_resident(id, region, at, packed, region, self)
	if _spawning == id: _spawning = ""
	if copy == null: return _failed(id, str(game.get("spawn_failure")) if is_instance_valid(game) else "no world")
	# Sent back while she was spawning: she never came.
	if not rows().has(id):
		game._despawn_resident(id, copy)
		return null
	live[id] = copy
	_retry.erase(id)
	_dress(copy, rows()[id])
	return copy


func _failed(id: String, why: String) -> Node3D:
	_retry[id] = Time.get_ticks_msec() + 20000
	print("[pool] %s could not spawn: %s" % [id, why])
	return null


## Her body is ready, made as the one she came from: her own id now, before the game wires her up
## (game_residents.gd _spawn_resident calls _wire_mare right after adding her). Mods.on_node calls this
## when the body's ready signal comes, after its _ready.
func _named(node: Node) -> void:
	var id := str(node.get_meta(MADE_AS))
	node.remove_meta(MADE_AS)
	var identity: Variant = node.get("identity")
	if identity is Resource: (identity as Resource).set("id", id)


## Whose copy she is (pool_copy_of), her heading, Pinkie's bounce and the schedule she shares.
func _dress(copy: Node3D, row: Dictionary) -> void:
	var original := str(row.get("of", ""))
	copy.set_meta("pool_copy_of", original)
	if row.get("yaw") is float or row.get("yaw") is int: copy.rotation.y = float(row.yaw)
	# The game gives the bounce to the pony whose id is pinkie_pie (hybrid_mare.gd _ready, pinkie_bounce.gd).
	if original == "pinkie_pie" and "pinkie_bounce" in copy:
		var bounce: RefCounted = BOUNCE.new()
		bounce.bind(copy)
		copy.set("pinkie_bounce", bounce)
	# game_mare_wiring.gd gives each pony the schedule under her own id; there is one for the Mane 6 and Spike.
	var path := "res://world/ai/schedules/%s.json" % original
	var schedule := copy.get_node_or_null("Schedule")
	if schedule != null and FileAccess.file_exists(path):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary:
			schedule.set("schedule_path", path)
			schedule.set("data", data)
			schedule.set("_slot", "")   # it chooses again at its next step


## Where she is now, into her row; true when that moved her a metre or more.
func _note_where(id: String, copy: Node3D) -> bool:
	var row: Dictionary = rows().get(id, {})
	if row.is_empty(): return false
	var was := _vec(row.get("at"))
	row.at = _list(copy.global_position)
	row.yaw = snappedf(copy.rotation.y, 0.01)
	row.region = str(copy.get_meta("navigation_region", row.get("region", "ponyville")))
	return not was.is_finite() or was.distance_to(copy.global_position) >= 1.0


## The number for a new copy of `original`: after every copy of hers there has been in this world (kept,
## coming, the highest number she has had, and every one the world's journal has lines from, for worlds
## from before that was kept), so no number is used twice in a world and the Journal keeps each copy
## apart ("Pinkie Pie Copy 3").
func next_number(original: String) -> int:
	var prefix := original + "_copy_"
	var number := int(_numbers().get(original, 0)) + 1
	for id: String in rows().keys() + _coming.keys():
		if id.begins_with(prefix) and id.substr(prefix.length()).is_valid_int(): number = maxi(number, int(id.substr(prefix.length())) + 1)
	var store := _journal()
	if store != null and store.has_method("_rows"):
		var sql := "SELECT DISTINCT speaker AS who FROM lines WHERE speaker LIKE ? UNION SELECT DISTINCT listener AS who FROM lines WHERE listener LIKE ?"
		for row: Variant in store.call("_rows", sql, [prefix + "%", prefix + "%"]):
			var who := str((row as Dictionary).get("who", "")) if row is Dictionary else ""
			if who.begins_with(prefix) and who.substr(prefix.length()).is_valid_int(): number = maxi(number, int(who.substr(prefix.length())) + 1)
	return number


## The world's story journal (story_store.gd), or null.
func _journal() -> Object:
	var context: Variant = mod.game.get("world_context") if is_instance_valid(mod.game) else null
	var story: Variant = (context as Object).get("story") if context is Object else null
	return (story as Object).get("store") if story is Object else null


## What a copy of `source` remembers coming out: the journal's memory of her as it is now, and for a
## copy of a copy, what her source remembered coming out before it, the oldest cut first.
func _memory_for(source: String) -> String:
	var own := _memory_of(source)
	if not is_copy(source): return own
	var before := str(rows()[source].get("memory", ""))
	var text := (before + ("\n\n" if before != "" and own != "" else "") + own).strip_edges()
	if text.length() <= MEMORY_BUDGET * 2: return text
	text = text.substr(text.length() - MEMORY_BUDGET * 2)
	var line := text.find("\n")
	return text.substr(line + 1) if line >= 0 else text


func _memory_of(id: String) -> String:
	var context: Node = mod.game.get("world_context") if is_instance_valid(mod.game) else null
	var story: Object = context.get("story") if context != null else null
	if story == null or not story.has_method("context_for") or not story.is_open(): return ""
	return str(story.context_for(id, [], "", true, MEMORY_BUDGET)).strip_edges()


## Her AI profile under her own id (the director keys characters by the profile's id: a copy sharing
## the original's file took her place): the original's as the game has it now, with her nicknames, and
## her persona with COPY_PERSONA and what she remembered coming out after it. She speaks with the
## original's voice, as the player's settings have it. Written into the mod's data folder each time she
## spawns: that folder is not the world's, so another world's copies may have used it since.
func _write_profile(id: String, row: Dictionary, source: String) -> String:
	if source == "" or not FileAccess.file_exists(source): return ""
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(source))
	if not data is Dictionary: return ""
	var profile: Dictionary = data
	var original := str(row.get("of", ""))
	profile["id"] = id
	var aliases: Array = profile.get("aliases", [])
	for nickname: String in NICKNAMES.get(original, []):
		if nickname not in aliases: aliases.append(nickname)
	profile["aliases"] = aliases
	var folder := _folder()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var name := str(profile.get("name", original))
	var text := AI_CONFIG.prompt_text(str(profile.get("prompt", ""))) + COPY_PERSONA % [name, original, original, original]
	var memory := str(row.get("memory", ""))
	if memory != "": text += "\n\nYOUR MEMORIES FROM BEFORE THE POOL (as they were the moment you came out)\n" + memory
	var told := folder.path_join(id + ".md")
	if not _write(told, text): return ""
	profile["prompt"] = told
	var path := folder.path_join(id + ".json")
	return path if _write(path, JSON.stringify(profile, "\t")) else ""


func _folder() -> String:
	return Mods.data_folder(mod.STATE_ID).path_join("copies")


static func _write(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return false
	file.store_string(text)
	file.close()
	return true


## Her standing with the player goes with her: the bond (stage, familiarity, trust, what they have done
## together; player_bonds.gd), whether she has met him and knows his name, and her feelings about him
## (friendship and romance, mood, level progress; pony_impressions.gd), as the one she came from has them.
func _share_standing(from: String, to: String) -> void:
	var context: Node = mod.game.get("world_context") if is_instance_valid(mod.game) else null
	if context == null or bool(context.get("_read_only")): return
	var bonds: Node = context.get("player_bonds")
	if bonds != null:
		var data: Dictionary = bonds.data
		_copy_row(data.get("knowledge", {}), from, to)
		if (data.get("records", {}) as Dictionary).has(from): bonds._save(to, bonds.record_for(from))
		else: context.state.player_bonds = data.duplicate(true)
	var impressions: Node = context.get("impressions")
	if impressions != null and is_instance_valid(impressions.get("core")):
		_copy_row(impressions.core.get("_data"), from, to)
		_copy_row(impressions.notes, from, to)
		_copy_row(impressions.xp, from, to)
	context._changed()


static func _copy_row(rows_in: Variant, from: String, to: String) -> void:
	if not rows_in is Dictionary or not (rows_in as Dictionary).has(from): return
	var row: Variant = rows_in[from]
	rows_in[to] = row.duplicate(true) if row is Dictionary or row is Array else row


## Her talk with Anon, what she heard lately and said (the director keeps these per pony, outside the
## journal), as the one she came from has them: she goes on from the same conversation.
func _share_talk(from: String, to: String) -> void:
	var director: Node = mod.game.get("director") if is_instance_valid(mod.game) else null
	if director == null: return
	for i in 30:
		if not is_instance_valid(director) or director.characters.has(to): break
		await get_tree().process_frame
	if not is_instance_valid(director) or not director.characters.has(from) or not director.characters.has(to): return
	for key: String in ["history", "spoken", "heard"]:
		director.characters[to][key] = (director.characters[from][key] as Array).duplicate(true)


## What she wears: the gifts the one she came from has from Anon, the clothes she wears by default
## (as gifts of her own, before the others: a gift still wins its slot), and what she had taken off.
## Seasonal clothes are each pony's own choice (pony_wardrobe.gd wanted).
func _share_wardrobe(from: String, to: String) -> void:
	var wardrobe: Node = get_tree().get_first_node_in_group("pony_wardrobe")
	if wardrobe == null: return
	var gifts: Dictionary = wardrobe.gifts()
	var list: Array = (gifts.get(from, []) as Array).duplicate()
	var defaults: Dictionary = WARDROBE.DEFAULT_WEAR.get(original_of(from), {})
	for kind: String in defaults:
		var gift := "wear:%s:%d" % [kind, int(defaults[kind])]
		if gift not in list: list.push_front(gift)
	if not list.is_empty(): gifts[to] = list
	var off: Dictionary = wardrobe.taken_off()
	if off.has(from): off[to] = (off[from] as Array).duplicate()


## Sends her back into the pool: she glows in the magic and is gone in a flash, and the glow flies on
## to wherever `to` says (send_back.gd); `caster` lights her horn for it. Her row goes at once, so she is
## not streamed in again; the rest of her (her body, standing, files) goes when the flash takes her.
func send_back(id: String, to: Callable, caster: Node3D = null, delay := 0.0, arrive := Callable(), quiet := false) -> bool:
	if not rows().has(id): return false
	rows().erase(id)
	_retry.erase(id)
	var copy := body_of(id)
	live.erase(id)
	Mods.save_changed()
	print("[pool] %s goes back into the pool%s" % [id, (" (%s's spell)" % str(caster.identity.id)) if is_instance_valid(caster) and caster.get("identity") != null else ""])
	if is_instance_valid(copy) and copy.is_inside_tree():
		mod.pool_flow.hold(copy)
		SEND_BACK.launch(copy, to, caster, delay, _gone.bind(id, copy), arrive, quiet)
	else:
		_gone(id, null)
	return true


## A copy nopony has seen gone at once, with no streak (the pool was put away while she was being made).
func vanish(id: String) -> void:
	if not rows().has(id): return
	var copy := body_of(id)
	rows().erase(id)
	live.erase(id)
	_retry.erase(id)
	print("[pool] %s goes back into the pool unseen" % id)
	_gone(id, copy)


## These copies back into the pool at once (a princess's spell: main.gd send_back_group): the nearest to
## `from` fly back one after another (SHOWN_MOST, within SHOWN_FAR), the rest simply go. Whoever sees it is
## told first (pool_witness.gd), while the copies are still there to be seen. Returns how many went.
func send_back_many(which: Array, to: Callable, from: Vector3, caster: Node3D = null, arrive := Callable()) -> int:
	var ids: Array = which.filter(func(id: Variant) -> bool: return rows().has(str(id)))
	var away := func(id: String) -> float:
		var copy := body_of(id)
		return copy.global_position.distance_to(from) if is_instance_valid(copy) else INF
	ids.sort_custom(func(a: String, b: String) -> bool: return away.call(a) < away.call(b))
	var flying: Array = []
	var vanishing: Array = []
	for id: String in ids:
		if flying.size() < SHOWN_MOST and float(away.call(id)) < SHOWN_FAR: flying.append(id)
		else: vanishing.append(id)
	if mod.get("witness") != null: mod.witness.saw_all_back(flying, vanishing, from, caster)
	for i in flying.size():
		# The first few are heard; after them, one more each would only be noise.
		send_back(flying[i], to, caster, STAGGER * i, arrive, i >= HEARD_MOST)
	for id: String in vanishing:
		var copy := body_of(id)
		rows().erase(id)
		live.erase(id)
		_gone(id, copy)
	if not ids.is_empty(): print("[pool] %d %s back into it at once%s" % [ids.size(), "copy goes" if ids.size() == 1 else "copies go", (" (%s's spell)" % str(caster.identity.id)) if is_instance_valid(caster) and caster.get("identity") != null else ""])
	return ids.size()


## The last of her: her body through the game's own despawn (daily life, social memory, the director
## and the crowd let go of her), her talk the director keeps for a pony who streams back in, her
## standing, her clothes, the files written for her, and how the others felt about her. What she said
## and did stays in the journal, as the ponies who were there remember it.
func _gone(id: String, copy: Variant) -> void:
	var game: Node = mod.game
	if is_instance_valid(copy) and is_instance_valid(game):
		mod.pool_flow.release(copy)
		copy.visible = false   # release() shows a pony it let go of; this one is gone
		game._despawn_resident(id, copy)
	if is_instance_valid(game) and is_instance_valid(game.get("director")):
		var held: Variant = game.director.get("_resident_histories")
		if held is Dictionary: (held as Dictionary).erase(id)
	forget_standing(id)
	var wardrobe: Node = get_tree().get_first_node_in_group("pony_wardrobe") if is_inside_tree() else null
	if wardrobe != null:
		wardrobe.gifts().erase(id)
		wardrobe.taken_off().erase(id)
	var context: Node = game.get("world_context") if is_instance_valid(game) else null
	MECHANICS.forget(context, get_tree() if is_inside_tree() else null, id)
	if context != null and not bool(context.get("_read_only")) and context.state.get("relationships") is Dictionary:
		var feelings: Dictionary = context.state.relationships
		feelings.erase(id)
		for observer: Variant in feelings:
			if feelings[observer] is Dictionary: (feelings[observer] as Dictionary).erase(id)
		context._changed()
	var folder := _folder()
	for file: String in [id + ".md", id + ".json"]:
		if FileAccess.file_exists(folder.path_join(file)): DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(file)))
	Mods.save_changed()
	changed.emit()


func _context() -> Node:
	return mod.game.get("world_context") as Node if is_instance_valid(mod.game) else null


## The standing of a copy who is gone (`only`), or with no id given, of every copy not in this world's
## list: her bond and what she knew of the player (player_bonds.gd), her feelings about him
## (pony_impressions.gd). With no id given, also her gifts and clothes and how the others felt about
## her (what _gone takes away when the flash takes her: a save made in the moment between her row
## going and that flash still held them).
func forget_standing(only := "") -> void:
	var context: Node = mod.game.get("world_context") if is_instance_valid(mod.game) else null
	if context == null or bool(context.get("_read_only")): return
	var copy_id := RegEx.create_from_string("_copy_[0-9]+$")
	var kept := rows()
	var gone := func(id: Variant) -> bool:
		var key := str(id).get_slice(":", 0)   # player_bonds.gd "seen" keys: "<pony>:<event>"
		return key == only if only != "" else (copy_id.search(key) != null and not kept.has(key))
	var tables: Array = []
	var bonds: Node = context.get("player_bonds")
	if bonds != null: tables += [bonds.data.get("records"), bonds.data.get("knowledge"), bonds.data.get("seen")]
	var impressions: Node = context.get("impressions")
	if impressions != null and is_instance_valid(impressions.get("core")):
		tables += [impressions.core.get("_data"), impressions.notes, impressions.xp, impressions.sessions]
	var dropped := 0
	if only == "":
		var wardrobe: Node = get_tree().get_first_node_in_group("pony_wardrobe") if is_inside_tree() else null
		if wardrobe != null: tables += [wardrobe.gifts(), wardrobe.taken_off()]
		var feelings: Variant = context.state.get("relationships")
		if feelings is Dictionary:
			tables.append(feelings)
			for observer: Variant in feelings: tables.append((feelings as Dictionary)[observer])
	for table: Variant in tables:
		if not table is Dictionary: continue
		for id: Variant in (table as Dictionary).keys().filter(gone):
			(table as Dictionary).erase(id)
			dropped += 1
	if dropped == 0: return
	if bonds != null: context.state.player_bonds = bonds.data.duplicate(true)
	context._changed()


## Busy with the pool, held, flying, in a story, walked by a command, or with the player: not streamed
## out now. As pony_population.gd pinned, but resting after a command is no reason to stay: nothing
## else would ever end it for a copy (_back_to_her_day).
func _pinned(copy: Node3D) -> bool:
	if mod.pool_flow.has_her(copy): return true
	if copy.has_method("is_held") and copy.is_held(): return true
	if copy.get("flight") != null and copy.flight.active(): return true
	if copy.has_method("action_interruption_reason"):
		var interruption := str(copy.action_interruption_reason())
		if interruption != "" and interruption != "Waiting for safe ground support": return true
	var nav := copy.get_node_or_null("Navigator")
	if nav != null and nav.get("reserved_by") != null and str(nav.get("reserved_by")) != "": return true
	if nav != null:
		var owner := str(nav.get("command_owner"))
		if owner != "" and owner != RESTING and not ["social:", "life:", "rail:", "day:"].any(func(prefix: String) -> bool: return owner.begins_with(prefix)): return true
	var director: Node = mod.game.get("director") if is_instance_valid(mod.game) else null
	return director != null and bool(director.engaged(str(copy.identity.id)))


## A copy left resting after a command (a stay ended, a walk arrived) goes back to her day after
## rest_for, as pony_action_executor.gd _release does for a routine end: her navigator free, wandering
## on, and her schedule if she has one. Not while the player has her attention (director_holds.gd
## engaged): she waits for him.
func _back_to_her_day(id: String, copy: Node3D) -> void:
	var nav := copy.get_node_or_null("Navigator")
	if nav == null or str(nav.get("command_owner")) != RESTING:
		_resting.erase(id)
		return
	var now := Time.get_ticks_msec()
	if not _resting.has(id): _resting[id] = now
	var director: Node = mod.game.get("director") if is_instance_valid(mod.game) else null
	if director != null and bool(director.engaged(id)): _resting[id] = now
	if now - int(_resting[id]) < int(rest_for * 1000.0): return
	_resting.erase(id)
	nav.set("command_owner", "")
	if "wander_enabled" in nav: nav.set("wander_enabled", true)
	var schedule := copy.get_node_or_null("Schedule")
	if schedule != null and schedule.has_method("_apply"): schedule.call("_apply")


## In the player's view (the crowd hides a pony out of it: pony_crowd.gd), as the population tells.
static func _in_view(copy: Node3D, anchor: Node3D) -> bool:
	if "pivot" in copy: return not bool(copy.get_meta("crowd_hidden", false))
	return anchor is Camera3D and (anchor as Camera3D).is_position_in_frustum(copy.global_position + Vector3.UP * 0.6)


func _anchor() -> Node3D:
	var population: Node = mod._population()
	var anchor: Variant = population.get("anchor") if population != null else null
	if anchor is Node3D and is_instance_valid(anchor) and (anchor as Node3D).is_inside_tree(): return anchor
	return get_viewport().get_camera_3d() if is_inside_tree() else null


static func _list(at: Vector3) -> Array:
	return [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)]


static func _vec(value: Variant) -> Vector3:
	if value is Array and (value as Array).size() == 3: return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return Vector3.INF


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
