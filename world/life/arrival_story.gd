extends Node
## Arrival (NEXT_STEPS first priority, bulk prompt package 9, dev 2026-09-27/30, 2026-10-01): a new
## world starts with Anon waking on the floor of the deep Everfree (world/life/arrival_wake.gd).
## The opening is the tutorial (world/life/arrival_tutorial.gd): in a small gap among the trees,
## held in by thorns and a fallen log (world/life/arrival_pocket.gd), he learns to walk, pick up,
## use his briefcase, eat and change clothes. Then Purple Smart finds him: she lifts the log
## aside with her magic, walks up slowly, talks, he learns to see how a pony feels about him; a
## timberwolf howls and she teleports them both straight inside Golden Oak Library, where she
## offers its guest bed. That is the whole opening (dev 2026-10-14: "remove the celeste bit
## altogether... twilight finds you and you can sleep in the guest bed if you want and thats it";
## landing inside also means he cannot wander off on the walk through town). Then he is free.
##
## State lives in the world context ("arrival": stage, home place id, one-time flags), so a save
## and reload resumes the current step and nothing is granted twice. Worlds that already had
## progress before this existed are marked done and never replay it.
##
## Before he wakes, in the black, the player chooses who he is (dev 2026-10-01,
## docs/ANONPONY_DESIGN_2026_10_01.md): human Anon or AnonPony (world/life/pony_creator.gd).
## The choice is stored once in the world context (world/life/player_form.gd) and applied on
## every load: AnonPony on desktop and seated VR (player/pony_form.gd); room-scale VR plays Anon.
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const CORE := preload("res://world/life/living_world.gd")
const FOOD_SPAWN := preload("res://world/food/food_spawn.gd")
const FOOD_CONTACT := preload("res://world/food/food_interaction.gd")
const EXECUTOR := preload("res://world/ai/pony_action_executor.gd")
const HOUSE := preload("res://world/buildings/house_interior.gd")
const MAGIC := preload("res://world/characters/magic/unicorn_magic.gd")
const PLACES := preload("res://world/navigation/place_directory.gd")
const TWILIGHT := "purple_smart"
## The middle of the Everfree, deep among the trees and over 300 m from every trail (dev
## 2026-10-01: "the MIDDLE of the everfree forest not on a path"; "no clearing, a dense everfree").
## The exact spot is the best natural gap among the streamed trees near here.
const WAKE := Vector3(380.0, 0.0, 1080.0)
## Conversation range from which Purple Smart may offer the teleport before her close approach.
const TELEPORT_TALK_RANGE := 12.0
## Purple Smart's teleport lands in Horseville itself, on open level ground 50 m north of Town Hall
## (dev 2026-10-02: from the Everfree's edge at (60, 312) it was "like a 5 minute walk", and her lead
## got stuck at a river bridge). Probed clear of buildings and water: tools/life/probe_landing_spots.gd.
const FOREST_EDGE := Vector3(124.0, 0.0, -154.0)
const POCKET := preload("res://world/life/arrival_pocket.gd")
const WAKE_SCENE := preload("res://world/life/arrival_wake.gd")
const TUTORIAL := preload("res://world/life/arrival_tutorial.gd")
const PLAYER_FORM := preload("res://world/life/player_form.gd")
const PONY_FORM := preload("res://player/pony_form.gd")
const CREATOR := preload("res://world/life/pony_creator.gd")
const FOREST_STAGES := ["wake", "tutorial", "found"]
## The tutorial waits for him, but never forever: Purple Smart comes after this long regardless.
const TUTORIAL_PATIENCE := 90.0
const LIBRARY := "house:golden_oak_library"
const RESCUE := "arrival_rescue"
const SHELTER := "arrival_shelter"
const GOLDEN_OAK := Vector3(-8.08, -10.757, -257.208)
const STARTING_BITS := 50
const BASKET := ["food:red-apple", "food:red-apple", "food:red-apple", "food:red-apple", "food:carrot",
	"food:carrot", "food:carrot", "food:carrot", "food:bread-loaf", "food:hayburger", "food:hayburger"]
## Factual purposes for AI generation. None is dialogue to recite.
const LINES := {
	"found":"Coming around a log in the dangerous Everfree, you suddenly find an unfamiliar thinking creature all alone. Speak softly and slowly, as you would to someone scared. You're startled and concerned; ask if they're okay or hurt. You have never met a creature like this, and your bookish curiosity might show, but stay kind and talk to them like a person rather than a specimen. Unless they tell you themselves, you don't know the word \"human\" for what they are, even if the body notes use it. Give your name only if it fits naturally, without starting with a formal introduction or grilling them on their memories. Don't diagnose injuries or amnesia, invent details about how they look, or answer for them.",
	"settle":"You've sat down a step away from the stranger you just found so you don't loom over them. Gently give your name and explain that they're in the Everfree Forest on the edge of Horseville, with night falling soon. Ask kindly, without pushing, for their name or how they got here, then wait for an answer. Keep it to two or three short, warm sentences.",
	"wolves":"A timberwolf just howled in the trees. Your ears shot up and you flinched, but keep your voice low and steady for the stranger. In a hushed tone, explain that timberwolves are wolves of wood and branches that prowl these woods at dusk, and it isn't safe here after dark. Don't offer to leave yet. Two short sentences.",
	"teleport":"Another howl sounds, closer this time. Gently ask if the stranger will let you take them to a warm guest bed in your home, the Golden Oak Library, safe in Horseville. Explain that you can teleport the two of you there, that the spell only tingles for a second, and that they should stay close. Keep it to two or three short, kind sentences. You haven't cast the spell yet.",
	"edge":"You have both just teleported to Horseville. In one short sentence, invite the newcomer to follow you to your nearby treehouse, Golden Oak Library, without describing the scene.",
	"shelter":"Your teleport has brought you and the newcomer safely out of the forest into your treehouse, Golden Oak Library. Gently let them know they can stay as long as they need, that the guest bed downstairs is theirs, and that Horseville is right outside whenever they feel like looking around. Speak in two or three short, warm sentences.",
	"welcome":"Purple Smart brought this newcomer from the Everfree. Welcome them to Equestria and explain their safety and the permanent, freely given Horseville house, with nothing owed. Ask Purple Smart to escort them home.",
	"home":"You've brought the newcomer to their new home. Welcome them and explain that it's theirs for free, with nothing owed. Ponies don't use keys or lock their doors, so they can walk right in.",
	"done":"The home and furnishing are confirmed. Explain the bed, furniture, welcome food and 50 bits already provided, and leave them free to choose their next activity. Briefly offer one optional outing: the library, paid counter work at Hayburger (8 am–10 pm), the market's produce or general-goods tent, or outfits at Charity's Boutique. Work is optional; their home is already secure. Do not turn the welcome into a list of chores.",
}
const LINES_PONY := {
	"found":"Out of nowhere, you stumble across an unfamiliar pony alone in the dangerous Everfree. You're startled and worried for them right away; ask if they're alright or hurt. They are a pony, not an alien or human, so read their species from the body details you're given. Keep your curiosity kind, and only react with surprise to rare features if those details actually mention them. Don't open with a formal introduction or quiz them about their memory, though you can give your name if it comes up naturally. Don't diagnose injuries or amnesia, make up how they look, invent a shared past, or speak for them.",
}
var game: Node
var data: Dictionary = {}
var _twilight: Node3D
var _executor: Node
var _own_executor := false
var _turn := 0
var _timer := 0.0
var _stage_time := 0.0
var _spawning := false
var pocket: Node3D
var tutorial: Node3D
var _wake_node: Node
var _forest_running := false
var _context_epoch := -1
## Scenario mods (world/modding/scenario.gd): while set, a new world's forest opening waits (the
## scenario's start node runs first; hold_opening()).
var _opening_held := false
var _town_prepared := false

## Retire the former handoff while retaining delivered speech and one-time grant receipts.
## Only this story's saved plan changes; unrelated encounters and recorded history remain.
func _migrate_key_handoff() -> void:
	if stage() == "key": data.stage = "home"
	for field: String in ["key_given", "key_taken", "key_token"]: data.erase(field)
	var context: Node = game.get("world_context") if game != null else null
	if context == null or not context.state.get("encounters") is Dictionary: return
	var encounters: Dictionary = context.state.encounters
	if not encounters.get(WELCOME) is Dictionary: return
	var row: Dictionary = encounters[WELCOME]
	if row.get("commitment") is Dictionary and row.commitment.has(TWILIGHT):
		row.commitment[TWILIGHT] = "Help Celeste welcome the newcomer, then show them their freely given home. Ponies do not use house keys or locks."
	if row.get("beats") is Array:
		for beat: Variant in row.beats:
			if beat is Dictionary and str(beat.get("id", "")) == "home":
				beat.label = "welcoming the newcomer home"
				if beat.has("intent"): beat.intent = LINES.home

## Before loading: read or start the story; a new world puts the player at the wake spot.
func prepare(host: Node, resumed: Dictionary) -> void:
	game = host
	add_to_group("arrival_story")
	_context_epoch = int(game.world_context.epoch)
	var state: Dictionary = game.world_context.state
	if state.get("arrival") is Dictionary:
		data = (state.arrival as Dictionary).duplicate(true)
	elif resumed.is_empty() and (state.get("events", []) as Array).is_empty():
		data = {"stage": "wake"}
	else:
		data = {"stage": "done", "skipped": "world older than the arrival story"}
	_migrate_key_handoff()
	# The Celeste morning and the walk home are gone (dev 2026-10-14): a save waiting for them
	# is simply done; the guest bed stays offered.
	if stage() in ["overnight", "welcome", "to_home", "home", "key"]: data.stage = "done"
	# The saved encounter owns dialogue purposes and pony reservations separately
	# from the stage. Retire unfinished old purposes without inventing speech receipts.
	# Include already-migrated done saves; completed/cancelled history stays intact.
	if stage() == "done":
		var encounters := _encounters()
		if encounters != null:
			for id: String in [RESCUE, SHELTER, WELCOME]:
				if encounters.active(id): encounters.cancel(id, "The arrival opening now ends with the Golden Oak guest-bed offer.")
	# A save can capture the flash before either actor moves. Resume the transport,
	# never an escort stranded at the old forest coordinates.
	var resume_teleport := stage() == "teleport"
	if resume_teleport: data.stage = "to_library"; data.teleported = true
	# Preserve already delivered welcomes/grants; only unfinished old escorts change destination.
	if stage() == "to_town_hall":
		data.stage = "to_library"
		if _encounters() != null: _encounters().cancel("arrival_welcome", "The newcomer now shelters at Golden Oak first")
	_save()
	# A saved AnonPony is the player in every stage, finished worlds included. Here, after the
	# save's context is restored and before anything places him, under the loading cover.
	_apply_form()
	# A world from before the Horseville overhaul: its home, furniture and places move into the new town, once.
	preload("res://world/towns/horseville/overhaul_migration.gd").run(self, resumed)
	if resume_teleport: _place_player(FOREST_EDGE, Vector3.FORWARD)
	if stage() == "done": return
	if stage() in FOREST_STAGES:
		var spot: Vector3 = Vector3(data.pocket[0], data.pocket[1], data.pocket[2]) if data.get("pocket") is Array else WAKE
		# A skipped opening wakes the player in Golden Oak. Stream the town
		# under the cover so resident meshes and their shaders warm there.
		# Scenario start nodes still choose the location for their own openings.
		if stage() == "wake" and _skip_opening_wanted() and preload("res://world/modding/scenario.gd").active_scenario().is_empty():
			spot = FOREST_EDGE
			_town_prepared = true
		_place_player(spot, Vector3.FORWARD)
		# Black from the first frame: he wakes with his eyes shut (world/life/arrival_wake.gd).
		if stage() == "wake":
			_wake_node = WAKE_SCENE.new(); _wake_node.name = "ArrivalWake"; add_child(_wake_node); _wake_node.setup(game)
	print("[arrival] stage ", stage())

## Puts Anon's feet at `at` (on the terrain), facing `facing`, and streams the world there.
func _place_player(at: Vector3, facing: Vector3) -> void:
	var body: Node3D = game.player.get_node("Body") if game.xr_active else game.player
	var ground: float = WorldTerrain.instance.height_at(at) if is_instance_valid(WorldTerrain.instance) else NAN
	var feet := Vector3(at.x, (ground if is_finite(ground) else at.y) + 0.15, at.z)
	var camera: Camera3D = game._find_camera(game.player)
	facing.y = 0.0
	var heading := atan2(-facing.x, -facing.z)
	if game.xr_active:
		var origin := body.find_child("XROrigin", true, false) as Node3D
		if origin != null and camera != null: origin.rotate_y(heading - camera.global_rotation.y)
		var destination:=body.global_position+feet-Vector3(camera.global_position.x,body.global_position.y,camera.global_position.z) if camera!=null else feet
		# The physics hands are top-level bodies: moving the view alone strands them
		# at the previous location and leaves nearby pony contact asleep.
		if body.has_method("teleport"):body.teleport(destination)
		else:body.global_position=destination
	else:
		# The rig's own feet on the spot, turned so the view faces `facing`. For human desktop this
		# equals setting the heading and moving the camera's XZ there (its camera has no yaw or XZ
		# of its own); an AnonPony's eye sits a head ahead of its feet, and a seated headset adds
		# the tracked head, so neither is used for the position.
		var yaw: float = camera.global_rotation.y if camera != null else NAN
		if is_finite(yaw): body.rotate_y(heading - yaw)
		else: body.rotation.y = heading
		body.global_position = feet
	if "velocity" in body: body.set("velocity", Vector3.ZERO)
	if is_instance_valid(WorldTerrain.instance): WorldTerrain.instance.focus(feet)

## A saved AnonPony becomes the player's body (player/pony_form.gd) on desktop and in seated VR.
## Room-scale VR plays as Anon and keeps the saved form. `chosen` is the creator's answer, applied
## even when a read-only world could not store it.
func _apply_form(chosen: Dictionary = {}) -> void:
	var context: Node = game.get("world_context")
	var form: Dictionary = chosen
	if form.is_empty() and context != null: form = PLAYER_FORM.saved(context.get("state"))
	if not PLAYER_FORM.is_pony(form): return
	if game.xr_active:
		print("[arrival] pony form kept; room-scale VR plays as Anon")
		return
	var driver: Node = PONY_FORM.attach(game, form)
	print("[arrival] the player is AnonPony, ", PLAYER_FORM.describe(form), "" if driver != null else " (not attached)")

## Before he wakes, in the black: human Anon or AnonPony. The answer is stored and flushed at
## once, so a crash right after choosing loses nothing; an autosave before it keeps stage "wake"
## without a form, so a reload asks again.
func _choose_form() -> void:
	var creator: Node = CREATOR.new(); creator.name = "PonyCreator"
	# The last child of game: its _input hears every key before the menus and hotkeys do.
	game.add_child(creator)
	var form: Dictionary = await creator.run(game)
	if is_instance_valid(creator): creator.queue_free()
	if not _alive() or form.is_empty(): return
	PLAYER_FORM.store(game, form)
	_apply_form(form)

## The form the player has right now (a pony only while PonyForm drives one).
func _pony_now() -> bool:
	return PLAYER_FORM.is_pony(PLAYER_FORM.active(get_tree()))

func stage() -> String:
	return str(data.get("stage", "done"))

func _set_stage(value: String) -> void:
	data.stage = value; _stage_time = 0.0; _save()
	_recovering_follower = false
	_road_started = false
	print("[arrival] stage ", value)

func _save() -> void:
	var context: Node = game.world_context
	if context == null or context.get("_read_only") == true: return
	context.state["arrival"] = data.duplicate(true)
	if context.has_method("_changed"): context._changed()

func _player() -> Node3D:
	return game._find_camera(game.player)

func _feet() -> Vector3:
	var camera := _player()
	var body: Node3D = game.player.get_node("Body") if game.xr_active else game.player
	return Vector3(camera.global_position.x, body.global_position.y, camera.global_position.z)

var _reserve_timer := 0.0
func _physics_process(delta: float) -> void:
	if not _alive(): return
	_reserve_timer -= delta
	if _reserve_timer <= 0.0:
		_reserve_timer = 2.0
		_home_reserved()
		_permit_tick()
		if data.has("welcome_address") and not data.get("furnished",false):_welcome_at_home()
	if stage() == "done" or game == null or game.get("title_active") == true: return
	# Purple Smart belongs to the story until it ends: the population does not spawn her elsewhere.
	if is_instance_valid(game.get("population")) and not game.population.visiting.has(TWILIGHT): game.population.visiting[TWILIGHT] = true
	if game.get_node_or_null("LoadingCover") != null: return
	if _opening_held and stage() in FOREST_STAGES: return
	_stage_time += delta
	if stage() in FOREST_STAGES:
		if stage() == "found": _tick_transport_request(delta)
		if not _forest_running: _forest()
		return
	if stage() == "teleport": return
	_timer -= delta
	if _timer > 0.0: return
	_timer = 0.25
	if stage() == "to_library": _to_library()

# ---------------------------------------------------------------- the forest opening
## Wake, tutorial and Purple Smart's arrival run as one sequence. Each stage is saved, so a reload
## resumes at the start of the stage it was in; the pocket keeps the same place.
func _forest() -> void:
	_forest_running = true
	# A fresh world asks who he is first, under the wake's black and before the ringing. Room-scale
	# VR never asks and stores nothing, so that world stays human once the stage moves on.
	if stage() == "wake" and not game.xr_active and PLAYER_FORM.saved(game.world_context.state).is_empty():
		if not is_instance_valid(_wake_node):
			_wake_node = WAKE_SCENE.new(); _wake_node.name = "ArrivalWake"; add_child(_wake_node); _wake_node.setup(game)
		await _choose_form()
		if not _alive(): return
	if stage() == "wake" and _skip_opening_wanted():
		await _skip_opening()
		return
	var at := Vector3.INF
	if data.get("pocket") is Array: at = Vector3(data.pocket[0], data.pocket[1], data.pocket[2])
	var waited := 0.0
	while not at.is_finite() and waited < 15.0:
		at = POCKET.find(WAKE)
		if at.is_finite(): break
		if not await _wait(0.5): return
		waited += 0.5
	if not at.is_finite():
		var h: float = WorldTerrain.instance.height_at(WAKE) if is_instance_valid(WorldTerrain.instance) else 0.0
		at = Vector3(WAKE.x, h if is_finite(h) else 0.0, WAKE.z)
		print("[arrival] no tree gap found near ", WAKE, "; using it directly")
	data.pocket = [at.x, at.y, at.z]; _save()
	var body: Node = game.player.get_node("Body") if game.xr_active else game.player
	# The pocket wall goes on whatever really moves: AnonPony's body, else the rig.
	pocket = POCKET.new(); add_child(pocket); pocket.build(game, at, body.motion_body() if body.has_method("motion_body") else body)
	tutorial = TUTORIAL.new(); add_child(tutorial)
	var saved_receipts: Dictionary = data.get("tutorial_receipts", {}) if data.get("tutorial_receipts", {}) is Dictionary else {}
	tutorial.receipts_changed.connect(func() -> void:
		data.tutorial_receipts = tutorial.receipts.duplicate(true)
		_save())
	tutorial.setup(game, pocket, saved_receipts)
	var lie: Vector3 = pocket.centre - pocket.gate_dir * 0.4
	if stage() == "wake":
		if not is_instance_valid(_wake_node):
			_wake_node = WAKE_SCENE.new(); _wake_node.name = "ArrivalWake"; add_child(_wake_node); _wake_node.setup(game)
		await _wake_node.play(lie, pocket.gate_dir)
		if not _alive(): return
		data.tutorial = 0
		_set_stage("tutorial")
	else:
		_place_player(lie - pocket.gate_dir * 0.35, pocket.gate_dir)
	if stage() == "tutorial":
		var began := _stage_time
		while int(data.get("tutorial", 0)) < TUTORIAL.STEPS.size():
			var step_id: String = TUTORIAL.STEPS[int(data.get("tutorial", 0))]
			# AnonPony wears no clothes: the wardrobe step is passed over (STEPS and saved indices
			# stay as they are).
			if step_id == "clothes" and _pony_now():
				data.tutorial = int(data.get("tutorial", 0)) + 1; _save()
				continue
			tutorial.start(step_id)
			while not str(tutorial.step).is_empty() and _stage_time - began < TUTORIAL_PATIENCE:
				if not await _wait(0.25): return
			if not str(tutorial.step).is_empty(): break
			data.tutorial = int(data.get("tutorial", 0)) + 1; _save()
		tutorial.stop()
		_set_stage("found")
	await _encounter()

func _alive() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and is_instance_valid(game) and (_context_epoch < 0 or (is_instance_valid(game.world_context) and int(game.world_context.epoch) == _context_epoch))

func _wait(seconds: float) -> bool:
	if not await SHUTDOWN.seconds(self, seconds): return false
	return _alive()

func _found_ongoing() -> bool:
	return stage() == "found" and not bool(data.get("transport_requested", false))

## A pause for him to answer: at least `seconds`, longer while either of them is still talking
## (her reply to him included), never more than a minute.
func _breathe(seconds: float) -> bool:
	var waited := 0.0
	while waited < 60.0:
		if not await _wait(0.25) or not _found_ongoing(): return false
		waited += 0.25
		var director: Node = game.get("director") if game != null else null
		var talking: bool = is_instance_valid(_twilight) and _twilight.get("head") != null and _twilight.head.is_speaking()
		if director != null and director.has_method("is_busy"): talking = talking or bool(director.is_busy())
		if waited >= seconds and not talking: return true
	return true

## Purple Smart finds him: a snapped twig and rustling past the log, her voice, the log lifted aside
## by her magic, then she walks up slowly and stays while she talks (dev 2026-10-01: she ran up
## and walked away straight after).
func _encounter() -> void:
	_transport_restoring_path = bool(data.get("transport_requested", false))
	_begin_rescue()
	var outside: Vector3 = pocket.gate + pocket.gate_dir * 11.0
	_rustle(pocket.gate + pocket.gate_dir * 9.0)
	if not await _wait(1.4): return
	var tries := 0
	while not is_instance_valid(_twilight) and tries < 12:
		if not _spawning: _bring_twilight(_ground(outside + pocket.gate_dir.rotated(Vector3.UP, PI * 0.5) * float(tries % 3 - 1) * 4.0))
		if not await _wait(1.0): return
		if not _spawning and not is_instance_valid(_twilight): tries += 1
	if not is_instance_valid(_twilight):
		print("[arrival] Purple Smart could not reach the forest: ", game.get("spawn_failure"))
		# Keep the unfinished rescue pending, rather than silently skipping it without her.
		if await _wait(3.0): _encounter()
		return
	# A saved request resumes only after the rescue and its actual actor are restored.
	if bool(data.get("transport_requested", false)):
		# Rebuilt pockets restore the fallen log closed. Clear the real path
		# before the pending request resumes its close-range reunion.
		await _lift_log()
		_transport_restoring_path = false
		return
	# Through the trees to just outside the log at a trot (dev 2026-10-02: at a walk she took
	# "WAY too slowly" to come into the scene); the last steps up to him stay a walk.
	var outside_log: Vector3 = pocket.gate + pocket.gate_dir * 1.6
	_command([{"id": "arrival_to_log", "type": "go_to", "location_id": _point_id(Vector2(outside_log.x, outside_log.z)), "pace": "trot"}])
	var walked := 0.0
	while is_instance_valid(_twilight) and walked < 30.0 and _flat(_twilight.global_position, outside_log) > 1.4:
		if not await _wait(0.25): return
		walked += 0.25
		if is_instance_valid(_twilight) and _idle() and walked > 3.0 and _flat(_twilight.global_position, outside_log) > 1.4:
			_command([{"id": "arrival_to_log_again", "type": "go_to", "location_id": _point_id(Vector2(outside_log.x, outside_log.z)), "pace": "trot"}])
	_command([{"id": "arrival_wait_log", "type": "stay", "duration_s": 600.0}, {"id": "arrival_look_log", "type": "look_at", "target_id": "player", "duration_s": 30.0}])
	# The rustle and visible approach establish her arrival; avoid an extra model/TTS wait.
	await _lift_log()
	if not _alive(): return
	# M-ARR-03: she can leave the tree during the walk or the lift (despawn, rescue); a freed
	# actor read below would stop this coroutine with a script error. Find her again instead.
	if not is_instance_valid(_twilight):
		if await _wait(1.0): _encounter()
		return
	# She comes in slowly, stops a comfortable step away, and stays.
	var approached := 0.0
	_command([{"id": "arrival_approach", "type": "approach", "target_id": "player", "distance_m": 1.7, "pace": "walk"}])
	while is_instance_valid(_twilight) and approached < 40.0 and _flat(_twilight.global_position, _feet()) > 2.3:
		if not await _wait(0.25): return
		approached += 0.25
		if not is_instance_valid(_twilight): break
		if _idle() and _flat(_twilight.global_position, _feet()) > 2.3 and fmod(approached, 4.0) < 0.25:
			# A refused approach falls back to a fixed spot beside him, inside the pocket.
			var beside: Vector3 = _feet() + (_twilight.global_position - _feet()).normalized() * 1.8
			if approached > 8.0: _command([{"id": "arrival_beside", "type": "go_to", "location_id": _point_id(Vector2(beside.x, beside.z)), "pace": "walk"}])
			else: _command([{"id": "arrival_approach_again", "type": "approach", "target_id": "player", "distance_m": 1.7, "pace": "walk"}])
	if not is_instance_valid(_twilight):
		if await _wait(1.0): _encounter()
		return
	_command([{"id": "arrival_stay", "type": "stay", "duration_s": 600.0}, {"id": "arrival_look", "type": "look_at", "target_id": "player", "duration_s": 30.0}])
	# The encounter begins before spawning; only her actual close approach proves
	# she has found the newcomer, even if their first speech is interrupted.
	if _flat(_twilight.global_position, _feet()) <= 2.3 and _twilight.global_position.distance_to(_feet()) <= 3.0 and not bool(data.get("forest_met", false)):
		data.forest_met = true; _save()
	# Offer inspection while she greets the player, rather than adding a silent
	# fifteen-second pause afterward. An opened profile still gets reading time.
	tutorial.twilight = _twilight
	tutorial.start("inspect")
	# M-ARR-05 (threads 43664204, 43665023: "I press J, click Purple Smart... nothing happens"). With AI
	# usage off there is no director: no pony can speak, and every line below waited forever.
	# Then she still takes him out of the forest, once he has looked at her (or after 20 s).
	if not _dialogue_available():
		var waited := 0.0
		while str(tutorial.step) == "inspect" and waited < 20.0:
			if not await _wait(0.25) or not _found_ongoing(): return
			waited += 0.25
		tutorial.stop()
		print("[arrival] no AI dialogue: Purple Smart takes the newcomer to safety without talking")
		if _found_ongoing() and is_instance_valid(_twilight): request_teleport_to_horseville(TWILIGHT, _twilight, _context_epoch)
		return
	# With dialogue, the opening now waits for him to answer her: say how, once he has looked.
	var talk_hint := func(id: String) -> void:
		if id == "inspect" and _found_ongoing() and is_instance_valid(tutorial): tutorial.start("talk")
	tutorial.step_done.connect(talk_hint)
	if not await _line("found") or stage() != "found" or bool(data.get("transport_requested", false)):
		if is_instance_valid(tutorial):
			if tutorial.step_done.is_connected(talk_hint): tutorial.step_done.disconnect(talk_hint)
			tutorial.stop()
		return
	var looked := 0.0
	while str(tutorial.step) == "inspect" and looked < 15.0 and (looked < 3.0 or bool(tutorial._seen_open)):
		if not await _wait(0.25) or stage() != "found" or bool(data.get("transport_requested", false)): return
		looked += 0.25
	if tutorial.step_done.is_connected(talk_hint): tutorial.step_done.disconnect(talk_hint)
	tutorial.stop()
	tutorial.start("talk")
	# Let it breathe (dev 2026-10-14: "Hi. Are you ok? That's a timberwolf. Ok let's go."): she
	# waits for him to answer, sits beside him, says who she is and where he is, listens; only
	# then the howls, her quiet worry, and the offer.
	if not await _breathe(8.0): return
	tutorial.stop()
	_command([{"id": "arrival_sit", "type": "sit"}, {"id": "arrival_look_sit", "type": "look_at", "target_id": "player", "duration_s": 60.0}])
	if not await _wait(1.5) or not _found_ongoing(): return
	if not await _line("settle") or not _found_ongoing(): return
	if not await _breathe(18.0): return
	_howl()
	if not await _wait(1.2) or not _found_ongoing(): return
	_command([{"id": "arrival_stand", "type": "stand"}, {"id": "arrival_look_wolf", "type": "look_at", "target_id": "player", "duration_s": 30.0}])
	if not await _line("wolves") or not _found_ongoing(): return
	if not await _breathe(5.0): return
	_howl()
	if not await _wait(1.0) or not _found_ongoing(): return
	if not await _line("teleport") or stage() != "found" or bool(data.get("transport_requested", false)): return
	if not _alive(): return
	request_teleport_to_horseville(TWILIGHT, _twilight, _context_epoch)

## Required generated speech stays pending through provider failure or absence.
func _line(key: String) -> bool:
	var intent: String = LINES_PONY[key] if LINES_PONY.has(key) and _pony_now() else LINES[key]
	var delivered_key := "speech_" + key
	var context: Node = game.world_context
	var epoch: int = int(context.epoch)
	var line_stage := stage()
	while _alive() and not bool(data.get(delivered_key,false)):
		if int(context.epoch) != epoch or stage() != line_stage or (key in ["found", "settle", "wolves", "teleport"] and bool(data.get("transport_requested", false))): return false
		# Story speech can wait on a provider or a player interruption for any length
		# of time. If the player walks off after teleport, she comes with them.
		if key in ["found", "settle", "wolves", "teleport", "edge"] and is_instance_valid(_twilight) and game.get("player") != null:
			if not _recover_follower():
				var executor := _exec()
				if executor != null and str(executor.movement.get("type", "")) != "stay":
					_command([{"id": "arrival_rejoin_stay", "type": "stay", "duration_s": 600.0}])
		_say(TWILIGHT,intent,"arrival_" + key,null,func() -> void:
			data[delivered_key] = true; _save())
		if not await _wait(0.25): return false
	if not _alive() or int(context.epoch) != epoch or (key in ["found", "settle", "wolves", "teleport"] and bool(data.get("transport_requested", false))): return false
	if not await _wait(0.15): return false
	return int(context.epoch) == epoch and not (key in ["found", "settle", "wolves", "teleport"] and bool(data.get("transport_requested", false)))

## Purple Smart lifts the fallen log out of the way with her magic.
func _lift_log() -> void:
	if not is_instance_valid(pocket) or not is_instance_valid(pocket.log_node): return
	var log_node: Node3D = pocket.log_node
	var magic: Node = _twilight.get("magic") if is_instance_valid(_twilight) else null
	var meshes: Array = []
	if magic != null:
		magic.hold(true)
		meshes = magic.glow_object(log_node)
	var from := log_node.global_transform
	var aside: Vector3 = pocket.gate_dir.cross(Vector3.UP).normalized() * 2.4 + pocket.gate_dir * 0.8
	var to := Transform3D(from.basis.rotated(Vector3.UP, 1.1), from.origin + aside)
	var t := 0.0
	var lifting := true
	while t < 2.6:
		# M-ARR-03: the teleport can free the pocket (and its log) mid-lift, and a quit or reload
		# ends the wait; either way stop moving it and still let the glow and horn go.
		if not await _wait(0.03) or not is_instance_valid(log_node) or not log_node.is_inside_tree():
			lifting = false; break
		t += 0.03
		var k := smoothstep(0.0, 1.0, t / 2.6)
		var lifted := from.interpolate_with(to, k)
		lifted.origin.y += sin(k * PI) * 0.9
		log_node.global_transform = lifted
	MAGIC.unglow_object(meshes)
	if is_instance_valid(magic): magic.hold(false)
	if lifting: await _wait(0.5)

## Intent remains available throughout the local rescue. Casting still requires
## Purple Smart to physically rejoin the newcomer at the original close distance.
var _transport_running := false
var _transport_started := false
var _transport_queued := false
var _transport_retry := 0.0
var _transport_restoring_path := false
func can_teleport_to_horseville(id: String, actor: Node3D) -> bool:
	return teleport_block_reason(id, actor).is_empty()

## Why Purple Smart cannot offer the teleport right now; empty when she can. Logged when a
## spoken teleport is refused, so a failure in play names its cause.
func teleport_block_reason(id: String, actor: Node3D) -> String:
	if not _alive(): return "arrival story not running"
	if id != TWILIGHT: return "only Purple Smart teleports"
	if not is_instance_valid(actor) or actor != _twilight: return "speaker is not the story's Purple Smart"
	if stage() != "found": return "stage is " + stage()
	if _transport_running: return "teleport already running"
	if bool(data.get("teleported", false)): return "already teleported"
	var feet := _feet()
	# Meeting is her close approach, or talking with the newcomer from conversation range:
	# the cast itself still waits until she regroups beside them (_transport_ready).
	if not bool(data.get("forest_met", false)) and not (feet.is_finite() and _flat(actor.global_position, feet) <= TELEPORT_TALK_RANGE):
		return "Purple Smart has not reached the newcomer"
	var runtime := _encounters()
	if runtime == null or not runtime.active(RESCUE): return "rescue encounter not active"
	var origin := WAKE
	if data.get("pocket") is Array:
		if data.pocket.size() != 3: return "saved forest pocket is invalid"
		origin = Vector3(data.pocket[0], data.pocket[1], data.pocket[2])
	if not (origin.is_finite() and feet.is_finite() and actor.global_position.is_finite()): return "positions not finite"
	if _flat(feet, origin) > 100.0 or _flat(actor.global_position, origin) > 100.0: return "too far from the forest pocket"
	return ""

## The forest intro keeps Purple Smart on her script until the teleport lands in Horseville; every
## later scene lets the model send her places, follow or lead (dev 2026-10-15).
func holds_actions() -> bool:
	return _alive() and not bool(data.get("teleported", false))

## The same journey already requested or under way, from the story's own line or an earlier reply.
func teleport_pending() -> bool:
	return bool(data.get("transport_requested", false)) or _transport_running or bool(data.get("teleported", false)) or stage() == "teleport"

func _transport_ready() -> bool:
	return can_teleport_to_horseville(TWILIGHT, _twilight) and _flat(_feet(), _twilight.global_position) <= 2.3 and _feet().distance_to(_twilight.global_position) <= 3.0

func request_teleport_to_horseville(id: String, actor: Node3D, epoch: int) -> bool:
	if not can_teleport_to_horseville(id, actor) or int(game.world_context.epoch) != epoch: return false
	if bool(data.get("transport_requested", false)): return true
	# This durable action receipt never claims that interrupted speech finished.
	data.transport_requested = true
	_save()
	_cancel_forest_speech()
	if is_instance_valid(tutorial): tutorial.stop()
	_tick_transport_request(0.0)
	return true

func _cancel_forest_speech() -> void:
	var director: Node = game.get("director")
	if director != null and director.has_method("cancel_authored_line"):
		for key: String in ["arrival_found", "arrival_teleport"]: director.cancel_authored_line(key)

## Serviced even while the original encounter coroutine is waiting on speech.
## Missing Purple Smart on a found-stage reload waits for _encounter to restore her.
func _tick_transport_request(delta: float) -> void:
	if not bool(data.get("transport_requested", false)) or _transport_running or bool(data.get("teleported", false)): return
	if not _alive() or stage() != "found" or _transport_restoring_path: return
	var runtime := _encounters()
	if runtime == null or not runtime.active(RESCUE): return
	if not is_instance_valid(_twilight): return
	if not can_teleport_to_horseville(TWILIGHT, _twilight): return
	if _transport_ready():
		if not _transport_queued:
			_transport_queued = true
			_begin_transport.call_deferred()
		return
	_transport_retry -= delta
	if _transport_retry > 0.0: return
	_transport_retry = 2.0
	var executor := _exec()
	var movement: Dictionary = executor.movement if executor != null else {}
	var healthy_follow := str(movement.get("type", "")) == "follow" and str(movement.get("target_id", "")) == "player" and is_equal_approx(float(movement.get("distance_m", 0.0)), 1.7) and str(movement.get("status", "")) not in ["completed", "failed", "cancelled", "stopped"]
	if healthy_follow: return
	_command([{"id": "arrival_transport_rejoin", "type": "follow", "target_id": "player", "formation": "right", "distance_m": 1.7}])

func _begin_transport() -> void:
	_transport_queued = false
	# Speech completion schedules intent, not an unchecked remote cast. Recheck
	# after deferral too: the player or world may have moved since the request.
	if not bool(data.get("transport_requested", false)) or _transport_restoring_path or not _transport_ready(): return
	_transport_running = true
	_set_stage("teleport")
	_teleport()

## The flash of her teleport: both of them into Horseville, then inside Golden Oak Library.
func _teleport() -> void:
	if not _alive() or _transport_started or (stage() != "found" and stage() != "teleport") or bool(data.get("teleported", false)): return
	_transport_started = true
	_transport_running = true
	_set_stage("teleport")
	if is_instance_valid(_twilight) and _twilight.has_method("cast_magic"): _twilight.cast_magic(3.0)
	var colour := Color("d86ef0")
	var identity: Resource = _twilight.get("identity") if is_instance_valid(_twilight) else null
	if identity != null: colour = MAGIC.color_for(identity)
	var body: Node3D = game.player.get_node("Body") if game.xr_active else game.player
	# Around the player at about chest height: AnonPony's is lower than a human's.
	var lift := 1.0
	var camera := _player()
	if _pony_now() and camera != null: lift = clampf(0.8 * (camera.global_position.y - body.global_position.y), 0.3, 1.0)
	MAGIC.burst(body, Vector3.UP * lift, colour, 2.4, 0.9)
	if is_instance_valid(_twilight): MAGIC.burst(_twilight, Vector3.UP * 1.0, colour, 2.4, 0.9)
	var flash := WAKE_SCENE.new(); flash.name = "TeleportFlash"; add_child(flash); flash.setup(game)
	flash.whiten(); flash._set_closed(0.0)
	await flash._lids(1.0, 1.1)
	if not _alive(): return
	if is_instance_valid(tutorial): tutorial.queue_free()
	if is_instance_valid(pocket): pocket.open(); pocket.queue_free()
	for apple: Node in get_tree().get_nodes_in_group("arrival_apples"): apple.queue_free()
	if is_instance_valid(_twilight):
		var actor := _twilight
		_twilight = null
		game._despawn_resident(TWILIGHT, actor)
		if _own_executor and is_instance_valid(_executor): _executor.queue_free()
		_executor = null
	_place_player(FOREST_EDGE, Vector3(0.0, 0.0, -1.0))
	await ZoneManager.wait_until_idle()
	if not await _wait(0.6): return
	# Once Horseville is streamed, land just outside the actual library entrance under
	# the same flash. Its authored exterior approach avoids a long Town Hall detour.
	# Land inside the library itself: no walk through town to wander off from.
	var library := _library()
	var twilight_at := _feet() + Vector3(2.2, 0.0, 0.6)
	if library != null:
		var inward: Vector3 = library.center() - library.inside(); inward.y = 0.0
		_place_player(library.inside() + (inward.normalized() * 0.8 if inward.length() > 0.01 else Vector3.ZERO), inward.normalized() if inward.length() > 0.01 else Vector3(0, 0, -1))
		twilight_at = library.center()
	var spawned := 0.0
	while not is_instance_valid(_twilight) and spawned < 20.0:
		if not _spawning: _bring_twilight(twilight_at)
		if not await _wait(0.5): return
		spawned += 0.5
	if is_instance_valid(_twilight):
		_command([{"id": "arrival_edge_stay", "type": "stay", "duration_s": 60.0}, {"id": "arrival_edge_look", "type": "look_at", "target_id": "player", "duration_s": 15.0}])
	data.teleported = true; _save()
	await flash._lids(0.0, 1.2)
	flash.queue_free()
	if not _alive(): return
	_set_stage("to_library")

## Settings → World → Opening "skip" (dev 2026-10-23: "skip the intro every time and just have
## it in the ai context"): after choosing who he is, he wakes inside Golden Oak Library, and the
## world remembers the same arrival the forest opening leaves behind (Purple Smart found him in the
## Everfree and offered her guest bed). No forest, tutorial or teleport scene.
func _skip_opening_wanted() -> bool:
	var settings: Node = get_node_or_null("/root/Settings")
	return settings != null and str(settings.get_value("world/opening")) == "skip"

func _skip_opening() -> void:
	# If the setting changed or a scenario put us elsewhere, the placement
	# helper still streams the town when the library is not available.
	if not await place_at_golden_oak(not _town_prepared): return
	data.opening_skipped = true; data.teleported = true; data.shelter_explained = true
	game.world_context.record("arrival", "Purple Smart found the newcomer in the Everfree, teleported them to Golden Oak Library and offered her guest bed for as long as they need.", [TWILIGHT], [TWILIGHT])
	_finish()
	print("[arrival] opening skipped; the newcomer starts in Golden Oak Library")
	if is_instance_valid(_wake_node):
		await _wake_node._lids(0.0, 1.2)
		if is_instance_valid(_wake_node): _wake_node.queue_free()

# ---------------------------------------------------------------- scenario hooks
## For scenario mods' start nodes (world/modding/scenario.gd, res://mods/README.md "Scenario mods"),
## so a mod never copies this story. end_opening() and hold_opening() belong before the opening
## starts (a start node's prepare()); the placement helpers work at any time after that.

## The opening is over without being played: no forest, tutorial, form choice or Purple Smart scene;
## the stage is "done" (saved), Purple Smart goes back to her day, the player stays where he is.
## A scenario with "skip_opening" gets this on its new world before its start node's prepare().
func end_opening(note := "") -> void:
	if stage() == "done": return
	if is_instance_valid(_wake_node):
		# Gone at once (its black must not cover the scenario's own start).
		if _wake_node.get_parent() != null: _wake_node.get_parent().remove_child(_wake_node)
		_wake_node.queue_free()
	_wake_node = null
	if is_instance_valid(tutorial): tutorial.stop()
	data.opening_skipped = true
	if not note.is_empty(): data.skipped = note
	_finish()
	print("[arrival] opening ended by ", note if not note.is_empty() else "a mod")

## While `on`, a new world's forest opening (the black wake included) waits; the scenario start
## node releases it when it emits `finished`.
func hold_opening(on: bool) -> void:
	_opening_held = on

## Puts the player's feet at `at` on the ground, facing `facing`, and streams the world there.
## Under the loading cover (in prepare()) the world then loads around that place.
func place_player(at: Vector3, facing: Vector3) -> void:
	_place_player(at, facing)

## Inside Golden Oak Library, facing in, as the "skip the opening" setting does. `via_town`: first
## stand in Horseville and let the streaming settle (needed when he is far away). Returns false
## when the world is being left. A coroutine: await it.
func place_at_golden_oak(via_town := true) -> bool:
	if via_town or _library() == null:
		_place_player(FOREST_EDGE, Vector3(0.0, 0.0, -1.0))
		await ZoneManager.wait_until_idle()
		if not await _wait(0.6): return false
	var library := _library()
	if library != null:
		var inward: Vector3 = library.center() - library.inside(); inward.y = 0.0
		_place_player(library.inside() + (inward.normalized() * 0.8 if inward.length() > 0.01 else Vector3.ZERO), inward.normalized() if inward.length() > 0.01 else Vector3(0, 0, -1))
	return _alive()

## The whole "skip the opening" start: he wakes in Golden Oak Library, the world remembers that
## Purple Smart found him and offered her guest bed, and the story is done. A coroutine.
func skip_to_free_home() -> void:
	if stage() == "done": return
	if is_instance_valid(tutorial): tutorial.stop()
	await _skip_opening()

## The human Anon / AnonPony choice of a new world (stored in the world), for a scenario that
## skips the opening but still lets the player choose. A coroutine.
func choose_form() -> void:
	if game.xr_active or not PLAYER_FORM.saved(game.world_context.state).is_empty(): return
	await _choose_form()

func _ground(p: Vector3) -> Vector3:
	var h: float = WorldTerrain.instance.height_at(p) if is_instance_valid(WorldTerrain.instance) else NAN
	return Vector3(p.x, h if is_finite(h) else p.y, p.z)

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

## A twig snapping and leaves rustling in the trees at `at`.
func _rustle(at: Vector3) -> void:
	var sound := AudioStreamPlayer3D.new()
	sound.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	sound.stream = _rustle_wav(); sound.unit_size = 6.0; sound.max_distance = 60.0; sound.volume_db = -2.0
	add_child(sound); sound.global_position = at; sound.play()
	sound.finished.connect(sound.queue_free)

static func _rustle_wav() -> AudioStreamWAV:
	var rate := 22050; var length := int(rate * 1.6)
	var bytes := PackedByteArray(); bytes.resize(length * 2)
	var noise := RandomNumberGenerator.new(); noise.seed = 11
	var low := 0.0
	for i in length:
		var t := float(i) / rate
		var snap := exp(-absf(t - 0.05) * 220.0) * 1.2 + exp(-absf(t - 0.09) * 260.0) * 0.6
		low = lerpf(low, noise.randf_range(-1.0, 1.0), 0.18)
		var rustle := low * 0.55 * smoothstep(0.15, 0.35, t) * (1.0 - smoothstep(0.9, 1.6, t)) * (0.6 + 0.4 * sin(t * 23.0))
		var v := noise.randf_range(-1.0, 1.0) * snap + rustle
		bytes.encode_s16(i * 2, roundi(clampf(v, -1.0, 1.0) * 32767))
	var wav := AudioStreamWAV.new(); wav.format = AudioStreamWAV.FORMAT_16_BITS; wav.mix_rate = rate; wav.data = bytes
	return wav

## A timberwolf howling somewhere off in the trees.
func _howl() -> void:
	var sound := AudioStreamPlayer3D.new()
	sound.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	sound.stream = load("res://world/audio/everfree/wolf01.ogg"); sound.unit_size = 30.0; sound.max_distance = 300.0; sound.volume_db = 2.0
	add_child(sound)
	var away: Vector3 = -pocket.gate_dir if is_instance_valid(pocket) else Vector3.BACK
	sound.global_position = _feet() + away.rotated(Vector3.UP, 0.6) * 45.0 + Vector3.UP * 2.0
	sound.play(); sound.finished.connect(sound.queue_free)

## Purple Smart is out of the town for this: she walks in from the trees near the player.
func _bring_twilight(at: Vector3) -> void:
	_spawning = true
	var live: Dictionary = game.population.live.get(TWILIGHT, {})
	if is_instance_valid(live.get("actor")):
		_adopt(live.actor); _spawning = false; return
	var path: String = game.population.available.get(TWILIGHT, "")
	if path == "": _spawning = false; return
	if ResourceLoader.load_threaded_request(path, "PackedScene") != OK: _spawning = false; return
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if not await SHUTDOWN.frame(self) or not _alive(): _spawning = false; return
	if not _alive(): _spawning = false; return
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	var actor: Node3D = null
	for region: String in ["everfree", "horseville"]:
		if actor == null and packed != null: actor = await game._spawn_resident(TWILIGHT, "horseville", at, packed, region)
		if not _alive():
			if is_instance_valid(actor): game._despawn_resident(TWILIGHT, actor)
			_spawning = false; return
	if actor == null:
		print("[arrival] Purple Smart could not arrive yet: ", game.get("spawn_failure"))
		_timer = 3.0; _spawning = false; return
	_adopt(actor)
	_spawning = false

func _adopt(actor: Node3D) -> void:
	_twilight = actor
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null:
		nav.wander_enabled = false
		if _encounters() != null: _encounters()._sync_presence()

## Her action executor: the AI director's own one when the AI runs (so two never drive her),
## else one owned by the story.
func _exec() -> Node:
	var director: Node = game.get("director")
	if director != null and director.get("actions") != null:
		_own_executor = false
		_executor = director.actions.executors.get(TWILIGHT)
		return _executor if is_instance_valid(_executor) else null
	if not is_instance_valid(_executor) and is_instance_valid(_twilight):
		_executor = EXECUTOR.new(); add_child(_executor); _executor.bind(_twilight); _own_executor = true
	return _executor

func _idle() -> bool:
	var executor := _exec()
	return executor != null and (executor.movement as Dictionary).is_empty()

var _sent := 0
func _command(actions: Array) -> void:
	if _exec() == null: return
	var director: Node = game.get("director")
	# Share the director's turn counter, so its own later actions are never refused as stale.
	_turn = int(director.get("_turn_id")) if director != null and not _own_executor else _turn + 1
	# The executor drops a repeat of the same id within one turn as a replay. Sharing the
	# director's turn, every re-issued lead ("asking again") was dropped while the AI was quiet
	# (dev 2026-10-01: Purple Smart never led him to Horseville with the AI on), so each submission
	# gets its own id.
	_sent += 1
	var stamped: Array = []
	for action: Dictionary in actions:
		var copy := action.duplicate()
		copy.id = "%s#%d" % [str(action.get("id", "arrival")), _sent]
		stamped.append(copy)
	_executor.submit(stamped, {"player": _player()}, _turn)

# ---------------------------------------------------------------- Shelter and the following morning
func _begin_rescue() -> void:
	var runtime := _encounters()
	if runtime == null: return
	var begun: bool = runtime.begin(RESCUE, {
		"title": "helping the stranger found in the Everfree", "place": "Everfree Forest, then Golden Oak Library",
		"participants": [TWILIGHT],
		"knows": {TWILIGHT: ["You just met this confused newcomer. Don't make up a shared past, or invent answers about where they came from or what they forgot."]},
		"commitment": {TWILIGHT: "Make sure the newcomer is safe, introduce yourself, and get them out of danger to your treehouse library. Offer them the guest bed for as long as they need. If something interrupts, answer briefly and do not leave them behind."},
		"movers": {TWILIGHT: ["arrival"]},
		"beats": [{"id": "shelter", "speaker": TWILIGHT, "label": "bring the newcomer safely inside Golden Oak and offer shelter"}]})
	if begun: runtime._sync_presence()

func _library() -> Node3D:
	for home: Node in get_tree().get_nodes_in_group("house_interiors"):
		if home.has_method("place_id") and home.place_id() == LIBRARY: return home as Node3D
	return null

## A resumed indoor story brings Purple Smart to the real entrance, not an offset through a wall.
func _twilight_spawn_hint(offset: Vector3) -> Vector3:
	var feet := _feet()
	var home := HOUSE.at(get_tree(), feet)
	return home.outside() if home != null else feet + offset

var _recovering_follower := false
func _recover_follower() -> bool:
	if not is_instance_valid(_twilight): return false
	var feet := _feet()
	var gap := _flat(_twilight.global_position, feet)
	var player_room := HOUSE.at(get_tree(), feet)
	var pony_room := HOUSE.at(get_tree(), _twilight.global_position)
	var different_rooms := player_room != pony_room
	var executor := _exec()
	var movement: Dictionary = executor.movement if executor != null else {}
	if different_rooms and gap <= 4.0 and absf(feet.y - _twilight.global_position.y) < 1.0:
		var nav: Node = _twilight.get_node_or_null("Navigator")
		# Crossing the room boundary is expected while leading through a door. Replacing
		# that owned passage with follow/stay strands her between the room and grid floor.
		if nav != null and nav.house_travel.active() and nav.house_travel.phase == nav.house_travel.Phase.CROSS \
				and str(movement.get("type", "")) == "lead" and str(movement.get("status", "")) in ["accepted", "running", "blocked"] \
				and str(nav.command_owner) == str(movement.get("id", "")):
			var passage: Node3D = nav.house_travel.home
			if (player_room == null or player_room == passage) and (pony_room == null or pony_room == passage):
				different_rooms = false
	if gap > 10.0 or different_rooms or (_recovering_follower and gap > 4.0):
		var following: bool = str(movement.get("type", "")) == "follow" and str(movement.get("status", "")) not in ["completed", "failed", "cancelled"]
		if not _recovering_follower or not following:
			_command([{"id": "arrival_recover_player", "type": "follow", "target_id": "player", "formation": "right", "distance_m": 2.5}])
		_recovering_follower = true
		return true
	if _recovering_follower:
		_recovering_follower = false
		_command([{"id": "arrival_reunited", "type": "stay", "duration_s": 1.0}])
		_road_started = false
		return true
	return false

func _to_library() -> void:
	_begin_rescue()
	if not is_instance_valid(_twilight):
		if not _spawning: _bring_twilight(_twilight_spawn_hint(Vector3(-4.0, 0.0, -4.0)))
		return
	var home := _library()
	# Walking off outdoors instead of following her home turns the escort down (player board
	# #39: she would not stop following and reminding about the bed). The guest bed stays
	# offered and the opening ends here, as it does inside the library.
	if home != null and _flat(_twilight.global_position, _feet()) > 12.0 and HOUSE.at(get_tree(), _feet()) == null \
			and not home.contains(_twilight.global_position):
		if not bool(data.get("shelter_explained", false)):
			data.shelter_explained = true
			game.world_context.record("arrival", "Purple Smart teleported the newcomer out of the Everfree to Horseville and offered her guest bed at Golden Oak Library for as long as they need. They chose to look around on their own first; the bed is theirs whenever they want it.", [TWILIGHT], [TWILIGHT])
			_save()
		if _encounters() != null: _encounters().complete(RESCUE)
		_finish()
		return
	if _recover_follower(): return
	if home == null: return
	if home.contains(_feet()) and home.contains(_twilight.global_position):
		var executor := _exec()
		if executor != null and str(executor.movement.get("type", "")) != "stay":
			_command([{"id": "arrival_shelter_stay", "type": "stay", "duration_s": 600.0}])
		if not bool(data.get("shelter_explained", false)):
			# With AI usage off nopony can say it: the shelter is simply his (M-ARR-05).
			if _dialogue_available(): _say(TWILIGHT, LINES.shelter, "arrival_shelter", null, _shelter_delivered)
			else: _shelter_delivered()
		if not bool(data.get("shelter_explained", false)): return
		if _encounters() != null: _encounters().complete(RESCUE)
		_finish()
		return
	if not _road_started or _idle():
		_road_started = true
		_lead(LIBRARY, "arrival_lead_library")
	# The executor retries a failed lead through the actual house adapter.

func _shelter_delivered() -> void:
	if not _alive() or bool(data.get("shelter_explained", false)): return
	data.shelter_explained = true
	game.world_context.record("arrival", "Purple Smart found the newcomer in the Everfree, teleported them to Golden Oak Library and offered her guest bed for as long as they need.", [TWILIGHT], [TWILIGHT])
	_save()

# ---------------------------------------------------------------- leading on foot
## The retired Celeste welcome's encounter id: old saves still carry its row, which prepare()
## cancels or migrates (the welcome, overnight and walk-home stages were retired on 2026-10-14;
## their code is in archive/arrival-legacy-routing-2026-11-08/).
const WELCOME := "arrival_welcome"
var _road_started := false    # the lead to the library was issued this stage

static func _point_id(point: Vector2) -> String:
	return "point:%.1f,%.1f" % [point.x, point.y]

func _lead(goal: String, action_id: String) -> void:
	_command([{"id": action_id, "type": "lead", "target_id": "player", "location_id": goal, "wait_distance_m": 7.0, "pace": "trot"}])

func _encounters() -> Node:
	return game.get("encounters") if game != null else null

## A pony can speak at all: the conversation director exists (game_player_rig.gd leaves it out
## exactly when AI usage is off or --no-ai is given).
func _dialogue_available() -> bool:
	return game != null and game.get("director") != null

# ---------------------------------------------------------------- the house
## The Horseville plot house with the fewest residents, nearest `near` among equals (only the
## house `only` when one is named).
func _free_house(near: Vector3, only := "") -> Node3D:
	var population: Node = game.get("population") if game != null else null
	if population == null: return null
	var best: Node3D = null
	var best_score := INF
	var counts := {}
	population._assign_houses()
	for id: String in population.houses: counts[population.houses[id]] = int(counts.get(population.houses[id], 0)) + 1
	for node: Node in get_tree().get_nodes_in_group("house_interiors"):
		var candidate := node as Node3D
		if candidate == null or candidate.has_meta("reserved_for") or not str(candidate.get_path()).contains("HorsevilleTown/plot"): continue
		if not only.is_empty() and candidate.place_id() != only: continue
		var score := float(counts.get(candidate.place_id(), 0)) * 1000.0 + candidate.global_position.distance_to(near)
		if score < best_score: best = candidate; best_score = score
	return best

## A house can still be given: he has none yet (the opening no longer grants one, dev 2026-10-14).
func can_grant_home() -> bool:
	return _alive() and str(data.get("home", "")) == ""

## Thread fix 2026-11-19 (docs/THREAD_FIX_RESIDENCY_2026_11_19.md; posts 43713804, 43713828,
## 43716602): his home is decided by where he and the granter actually are, never by a guess. A
## grant gives an empty Horseville house at once only when he is in it or at its door (and, to move
## an existing home, the granter is there with him). Otherwise it is a permit (`home_permit`) he
## spends by reaching the house she led him to, by standing at an empty house with her, or by
## claiming one at the board beside its door (world/housing/home_boards.gd). Asking again later
## gives a permit to move. Rollback: FACT_GRANTS = false (nearest free house, first grant only).
const FACT_GRANTS := true

## The Mayor or Celeste may offer [give_house]: a first home, or (FACT_GRANTS) a move.
func can_offer_home() -> bool:
	return can_grant_home() or (FACT_GRANTS and _alive())

## He may claim `house` at its board now: he holds a permit and it is an empty plot house.
func can_claim(house: Node3D) -> bool:
	return FACT_GRANTS and _alive() and data.get("home_permit") is Dictionary and _empty(house)

## The board claim (home_boards.gd): spends the permit on this empty house. "" or why not.
func claim_home(house: Node3D) -> String:
	if not data.get("home_permit") is Dictionary: return "Ask the Mayor or Princess Celeste for a house first"
	if not _empty(house): return "Somepony lives here"
	_give(house, str((data.home_permit as Dictionary).get("by", "")))
	return ""

## A grant asked of `by` ([give_house]); `place` is the house she leads him to in the same reply.
## {"status": "given", "house"} | {"status": "permit", "offer": label or "", "nearest": label or ""}
## | {"status": "failed", "reason"}.
func request_home(by: String, place := "") -> Dictionary:
	if not _alive() or game.get("player") == null: return {"status": "failed", "reason": "Nopony can give a house right now"}
	var moving := not str(data.get("home", "")).is_empty()
	var feet := _feet()
	var here := _population_house(feet)
	var granter := _granter(by)
	var together := granter != null and _population_house(granter.global_position) == here
	if _empty(here) and (not moving or together):
		_give(here, by)
		return {"status": "given", "house": here}
	var offered := _house_by_id(place)
	data.home_permit = {"by": by, "offer": offered.place_id() if _empty(offered) else "", "day": int(_clock_day())}
	_save()
	print("[arrival] home permit from ", by, " (offer ", data.home_permit.offer, ")")
	var nearest := _nearest_empty(feet)
	return {"status": "permit", "offer": offered.label() if _empty(offered) else "",
		"nearest": "%s (%s)" % [nearest.label(), nearest.place_id()] if nearest != null else ""}

## A permit is spent when he reaches the house she led him to, or stands at an empty house together
## with the pony who gave it (every 2 s with the reservation tick, only while a permit is held).
func _permit_tick() -> void:
	var permit: Variant = data.get("home_permit")
	if not FACT_GRANTS or not permit is Dictionary or game.get("player") == null: return
	var here := _population_house(_feet())
	if not _empty(here): return
	var by := str((permit as Dictionary).get("by", ""))
	var granter := _granter(by)
	if here.place_id() == str((permit as Dictionary).get("offer", "")) or (granter != null and _population_house(granter.global_position) == here):
		_give(here, by)

## Makes `house` his home; a home he had is released in the same frame.
func _give(house: Node3D, by: String) -> void:
	var old := _home_house()
	var moved := old != null and old != house
	if moved and str(old.get_meta("reserved_for", "")) == "player": old.remove_meta("reserved_for")
	# A first permit issued after the optional introduction can carry
	# the town's welcome. Moving or buying a second house never does.
	if str(data.get("home","")).is_empty() and stage()=="done" and by in ["mayor_mare","celeste"] and not data.get("furnished",false):
		var state:Dictionary=game.world_context.state
		var page:Variant=state.get("first_walk")
		var welcome:Variant=page.get("welcome") if page is Dictionary else null
		if welcome is Dictionary and welcome.get("by")=="celeste" and welcome.get("first_home")==true:
			data.welcome_address=house.place_id()
	data.home = house.place_id(); data.home_given_by = by; data.erase("home_permit"); _save()
	_home_reserved()
	var before: String = old.place_id() if moved else ""
	print("[arrival] home ", data.home, " given by ", by, (" (moved from " + before + ")") if moved else "")
	var population: Node = game.get("population")
	if population != null and is_instance_valid(population.get("boards")): population.boards.call("refresh_now")
	var context: Node = game.get("world_context")
	if context == null or by.is_empty(): return
	var giver := by.replace("_", " ").capitalize()
	if moved: context.record("home", "%s let Anon move his Horseville home to %s; he no longer lives at %s." % [giver, house.label(), old.label()], [by], [by])
	else: context.record("home", "%s officially gave Anon %s as his own Horseville home, freely and for good." % [giver, house.label()], [by], [by])

func _empty(house: Node3D) -> bool:
	var population: Node = game.get("population") if game != null else null
	return house != null and population != null and population.has_method("empty_plot") and bool(population.empty_plot(house))

func _population_house(point: Vector3) -> Node3D:
	var population: Node = game.get("population") if game != null else null
	return population.house_at(point) if population != null and population.has_method("house_at") else HOUSE.at(get_tree(), point)

func _house_by_id(place: String) -> Node3D:
	if place.is_empty() or not is_inside_tree(): return null
	for node: Node in get_tree().get_nodes_in_group("house_interiors"):
		if node is Node3D and node.has_method("place_id") and node.place_id() == place: return node as Node3D
	return null

func _nearest_empty(near: Vector3) -> Node3D:
	var best: Node3D = null
	var gap := INF
	for node: Node in get_tree().get_nodes_in_group("house_interiors"):
		if not node is Node3D or not _empty(node as Node3D): continue
		var distance := (node as Node3D).global_position.distance_to(near)
		if distance < gap: best = node as Node3D; gap = distance
	return best

## The granting pony's body, wherever it is (her AI executor, else the population's live list).
func _granter(by: String) -> Node3D:
	if by.is_empty(): return null
	var director: Node = game.get("director")
	if director != null and director.get("actions") != null:
		var executor: Variant = director.actions.executors.get(by)
		if is_instance_valid(executor) and is_instance_valid(executor.actor) and executor.actor.is_inside_tree(): return executor.actor
	var population: Node = game.get("population")
	if population != null and "live" in population:
		var actor: Variant = (population.live as Dictionary).get(by, {}).get("actor")
		if actor is Node3D and is_instance_valid(actor) and (actor as Node3D).is_inside_tree(): return actor
	return null

func _clock_day() -> int:
	var clock := get_node_or_null("/root/TimeOfDay")
	return int(clock.get("day")) if clock != null else 0

## A pony's house grant ([give_house], pony_action_coordinator.gd): the vacant house he is in
## or beside (else the nearest free one) becomes his through the same saved `home` the welcome
## used, so _home_reserved keeps it his on every load: his bed, furnishing, "Your home" on the
## map and "Anon's house" in every pony's places. `place` is the house she is leading him to in
## the same reply, used when it is a vacant plot. Returns the house, or null when none is given.
func grant_home(by: String, place := "") -> Node3D:
	if FACT_GRANTS:
		# Same contract for older callers: the house when one is given now, else null.
		var result := request_home(by, place)
		return result.get("house") as Node3D if str(result.get("status", "")) == "given" else null
	if not can_grant_home() or game.get("player") == null: return null
	var house: Node3D = null
	if not place.is_empty():
		var named := _free_house(Vector3.ZERO, place)
		if named != null and game.population.residents_of(place).is_empty(): house = named
	if house == null: house = _free_house(_feet())
	if house == null: return null
	data.home = house.place_id(); data.home_given_by = by; _save()
	_home_reserved()
	print("[arrival] home ", data.home, " given by ", by)
	var context: Node = game.get("world_context")
	if context != null:
		context.record("home", "%s officially gave Anon %s as his own Horseville home, freely and for good." % [by.replace("_", " ").capitalize(), house.label()], [by], [by])
	return house

func _home_house() -> Node3D:
	var place := str(data.get("home", ""))
	if place == "": return null
	for node: Node in get_tree().get_nodes_in_group("house_interiors"):
		if (node as Node3D) != null and node.place_id() == place: return node
	return null

## Keep the granted house reserved for the player after every load (house nodes stream in).
func remember_extra_home(house: Node3D) -> void:
	if game.world_context != null and str(game.world_context.get("path")) != "":
		preload("res://world/towns/horseville/town_density.gd").remember_extra(str(game.world_context.path).get_base_dir(),house)

var _remembered_deeds := {}
func _home_reserved() -> void:
	var deeds: Variant = data.get("extra_homes")
	if deeds is Dictionary and _remembered_deeds.size() != deeds.size():
		for room: Node3D in get_tree().get_nodes_in_group("house_interiors"):
			if not room.get_meta("additional_home",false) or not room.has_method("place_id"): continue
			var address: String = room.place_id()
			if deeds.has(address) and not _remembered_deeds.has(address):
				remember_extra_home(room)
				_remembered_deeds[address] = true
	if str(data.get("home", "")) == "": return
	var house := _home_house()
	if house == null: return
	# Kept at every town density (town_density.gd): where this world's home stands.
	if game.world_context != null and str(game.world_context.get("path")) != "":
		preload("res://world/towns/horseville/town_density.gd").remember_home(str(game.world_context.path).get_base_dir(), house)
	# New grants reserve a real table before optional decoration. Persist that layout
	# choice for streamed/reloaded homes, without rearranging older completed homes.
	# The elected first walk reserves only the first vacant plot,
	# never a later address or a home that was furnished in an old save.
	var welcome_grant:bool = str(data.get("home_given_by", "")) == "" or data.get("welcome_address")==house.place_id()
	if welcome_grant and (not bool(data.get("furnished", false)) or bool(data.get("welcome_table_required", false))):
		if not bool(data.get("welcome_table_required", false)):
			data.welcome_table_required = true; _save()
		if house.has_method("require_welcome_table"): house.require_welcome_table()
	if str(house.get_meta("reserved_for", "")) == "player": return
	house.set_meta("reserved_for", "player")
	# M-ARR-01: the grant's own _free_house already ran this frame's assignment pass, so a plain
	# _assign_houses() returned early and the old residents stayed listed in the house until a
	# later frame. Reassign now, then refresh the desktop map (else it waits for its 2 s sample).
	var population: Node = game.get("population")
	if population == null: return
	if population.has_method("reassign_houses"): population.reassign_houses()
	else:
		population.set("_house_signature", 0)
		population._assign_houses()
	var hud: Variant = game.get("world_map")
	if not is_instance_valid(hud): return
	var map: Variant = (hud as Object).get("map")
	var tracked: Variant = (hud as Object).get("tracked")
	# The VR map (world_map_vr.gd) has no `tracked`; it samples from the head camera.
	if not is_instance_valid(tracked): tracked = (hud as Object).get("camera")
	if is_instance_valid(map) and is_instance_valid(tracked) and (map as Object).has_method("update_ponies"):
		(map as Object).call("update_ponies", tracked, true)

func first_welcome_here() -> bool:
	var address:String=str(data.get("welcome_address",""))
	if address.is_empty() or data.get("home")!=address or bool(data.get("furnished",false)) or stage()!="done":return false
	if not _alive() or not is_instance_valid(game.get("player")) or game.get("title_active")==true or game.player_sleeping:return false
	var ctx:Node=game.world_context
	var page:Variant=ctx.state.get("first_walk")
	var welcome:Variant=page.get("welcome") if page is Dictionary else null
	if not welcome is Dictionary or welcome.get("by")!="celeste" or welcome.get("first_home")!=true:return false
	var house:=_home_house()
	return is_instance_valid(house) and house.get_meta("reserved_for","")=="player" and house.contains(_feet())


func _welcome_at_home() -> void:
	if not first_welcome_here():return
	var saves:Node=game.get("saves")
	if saves==null or not saves.ready_to_save or saves.restoring or saves.busy:return
	var ui:Node=game.get("inventory")
	if not is_instance_valid(ui) or not ui.inventory.writable or not ui.clothing.writable:return
	if not _furnish():return
	if is_instance_valid(game.get("companions")):game.companions.hint.emit("", "Welcome home! Food and %d bits."%STARTING_BITS)
	game.world_context.record("home","The town provided Anon with food and %d bits on his first visit home."%STARTING_BITS,["player"],["player"],"arrival_food",str(data.home))


## The retired welcome's home step and its one-time furnishing (welcome food, starting bits).
## No stage reaches it any more (prepare() retires "home"); kept because the welcome-table
## reservation above and its fixtures (tools/life/test_welcome_food_surface.gd,
## arrival_shelter_fixture.gd, persistence_run.gd) still use the same receipts.
## Complete the welcome after reaching home; no physical token gates its use.
func _home_step() -> void:
	if not is_instance_valid(_twilight):
		if not _spawning: _bring_twilight(_twilight_spawn_hint(Vector3(4.0, 0.0, 4.0)))
		return
	if _recover_follower(): return
	if not _furnish(): return
	_say(TWILIGHT,LINES.done,"arrival_done",null,func() -> void:
		data.done_explained = true; _save())
	if not bool(data.get("done_explained",false)): return
	var runtime := _encounters()
	if runtime != null: runtime.mark_delivered(WELCOME,"home")
	_finish()

## One-time welcome food and starting bits. Furnishing runs asynchronously, so keep
## the home welcome pending until the generated furniture has a real support surface.
func _furnish() -> bool:
	if bool(data.get("furnished", false)): return true
	var house := _home_house()
	if house == null or not bool(house.get("furnish_done")): return false
	var table := _table_top(house)
	if not table.is_finite(): return false
	var granted := clampi(int(data.get("welcome_items_granted", 0)), 0, BASKET.size())
	for i in range(granted, BASKET.size()):
		var offset := _welcome_basis * _gift_offset(i)
		var rest := FOOD_CONTACT.rest_height(BASKET[i], _welcome_basis)
		var gift: RigidBody3D = game.inventory.spawn_owned_drop(BASKET[i], Transform3D(_welcome_basis, table + offset + Vector3.UP * rest))
		if gift == null: return false
		data.welcome_items_granted = i + 1; _save()
	var proposed: Dictionary = data.duplicate(true)
	proposed.furnished = true
	var saves: Node = game.get("saves")
	if not is_instance_valid(saves) or not saves.has_method("commit_arrival_welcome") or not saves.commit_arrival_welcome(proposed): return false
	data = proposed; _save()
	return true

var _welcome_basis := Basis.IDENTITY

# Arrange like portions together. Centre each row on the measured food mesh,
# leave grabbing room between rows and keep the centres away from the plank seam.
# The order of the saved per-portion receipts stays the same.
func _gift_offset(index: int) -> Vector3:
	var bounds := FOOD_CONTACT.item_bounds(BASKET[index])
	var centre := bounds.get_center()
	var x := 0.0
	var z := 0.27
	if index < 4:
		x = (index - 1.5) * (bounds.size.x + 0.022)
		z = -0.253
	elif index < 8:
		x = (index - 5.5) * (bounds.size.x + 0.022)
		z = -0.124
	elif index > 8:
		x = (index - 9.5) * (bounds.size.x + 0.04)
		z = 0.068
	return Vector3(x - centre.x, 0.0, z - centre.z)

func _gift_support_points() -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in BASKET.size():
		var bounds := FOOD_CONTACT.item_bounds(BASKET[i])
		var offset := _gift_offset(i)
		points.append(offset)
		for x: float in [bounds.position.x, bounds.end.x]:
			for z: float in [bounds.position.z, bounds.end.z]: points.append(offset + Vector3(x, 0.0, z))
	return points

## Only a measured, flat furniture collider can support the welcome food. The old
## floor fallback permanently granted it before the asynchronous layout was ready.
func _table_top(house: Node3D) -> Vector3:
	var space := house.get_world_3d().direct_space_state
	var footprint := _gift_support_points()
	var candidates := house.find_children("*", "Node3D", true, false)
	# A kitchen's whole-model box includes its sink/tap and can sit above the visible
	# counter. Prefer actual tables, and require rendered support as well as physics.
	candidates.sort_custom(func(a: Node, b: Node):
		var a_welcome := bool(a.get_meta("welcome_table", false))
		var b_welcome := bool(b.get_meta("welcome_table", false))
		if a_welcome != b_welcome: return a_welcome
		return int("table" in str(a.name).to_lower()) > int("table" in str(b.name).to_lower()))
	for node: Node in candidates:
		var name := str(node.name).to_lower()
		if not ("table" in name or "island" in name or "kitchen" in name): continue
		var surface_basis := Basis(Vector3.UP, atan2(node.global_basis.z.x, node.global_basis.z.z))
		for collision: CollisionShape3D in node.find_children("*", "CollisionShape3D", true, false):
			if collision.disabled or not collision.shape is BoxShape3D: continue
			var body := collision.get_parent() as StaticBody3D
			if body == null or (body.collision_layer & 1) == 0: continue
			var size: Vector3 = (collision.shape as BoxShape3D).size
			var box: AABB = collision.global_transform * AABB(-size * 0.5, size)
			if box.size.y < 0.3 or box.size.y > 1.4: continue
			var top := Vector3(box.get_center().x, box.end.y, box.get_center().z)
			# The whole gift footprint, not just the centre, needs tabletop support.
			var supported := true
			for offset: Vector3 in footprint:
				var point := top + surface_basis * offset
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.12, point - Vector3.UP * 0.12, 1))
				if hit.is_empty() or hit.get("collider") != body or Vector3(hit.get("normal", Vector3.ZERO)).y < 0.95 or absf(Vector3(hit.get("position", Vector3.ZERO)).y - top.y) > 0.02 or not _visible_surface_at(node, point):
					supported = false; break
			if supported:
				_welcome_basis = surface_basis
				return top
	return Vector3.INF

## Inspect real triangles near the contact height, not another whole-model AABB.
## This is used once when the welcome grant is ready, never as a locomotion rule.
func _visible_surface_at(furniture: Node3D, point: Vector3) -> bool:
	for mesh: MeshInstance3D in furniture.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.visible: continue
		var inverse := mesh.global_transform.affine_inverse()
		var start := inverse * (point + Vector3.UP * 0.02)
		var end := inverse * (point - Vector3.UP * 0.02)
		if not mesh.get_aabb().grow(0.0001).intersects_segment(start, end): continue
		var faces := mesh.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			if Geometry3D.segment_intersects_triangle(start, end, faces[i], faces[i + 1], faces[i + 2]) != null: return true
	return false

func _finish() -> void:
	_set_stage("done")
	var runtime := _encounters()
	if runtime != null: runtime.complete(WELCOME)
	var population: Node = game.get("population")
	if is_instance_valid(_twilight):
		_command([{"id": "arrival_home_again", "type": "resume_routine"}])
		# Back in the town's hands: the population and living world own her from here.
		if population != null:
			population.visiting.erase(TWILIGHT)
			if not population.live.has(TWILIGHT):
				population.live[TWILIGHT] = {"actor": _twilight, "region": "horseville"}
				if is_instance_valid(game.get("life")): game.life.attach(TWILIGHT, _twilight)
		var nav: Node = _twilight.get_node_or_null("Navigator")
		if nav != null: nav.wander_enabled = true; nav.set("face_point", Vector3.INF)
	elif population != null:
		population.visiting.erase(TWILIGHT)
	if _own_executor and is_instance_valid(_executor): _executor.queue_free()
	_executor = null

# ---------------------------------------------------------------- speech
## Queue facts and purpose; only AI-generated, completed speech satisfies the callback.
func _say(id: String, intent: String, key: String, _actor: Node3D = null, finished := Callable()) -> void:
	if game == null: return
	var director: Node = game.get("director")
	if director == null or not director.has_method("queue_generated_intent"): return
	var context: Node = game.world_context
	var epoch: int = int(context.epoch)
	var current_stage := stage()
	var pacing := "Use at most three short spoken sentences or an equivalent brief burst, about 50 words maximum; let the reaction flow naturally rather than completing a checklist." if key == "arrival_found" else "Use at most two short sentences."
	var purpose := intent + " Speak naturally in character to the listener. " + pacing + " Never report the weather or season, describe the scene, add stage directions, or repeat prompt info. Stick to their current species and what you actually know."
	director.queue_generated_intent(id,purpose,key,func() -> bool:
		return _alive() and int(context.epoch) == epoch and stage() == current_stage,finished)
