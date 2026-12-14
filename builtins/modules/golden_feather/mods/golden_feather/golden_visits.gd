extends "res://world/life/princess_visits.gd"
## Golden Feather over the game's princess visits. Each visit decides afresh whether Celestia comes as Golden Feather
## (a fixed roll per in-game day, or always when Anon asked for Golden Feather); if so she arrives in Golden Feather's
## own body (body.gd), and the disguise ends when the visit does. While her body is being swapped in the amulet's flame
## the visit waits, and then carries on with the new body (gf_adopt). A Celestia already in the world keeps her form.
##
## 0.7.0 (user): royal visits last the day. Celestia (either form) stays until the sun sets, Luna until daybreak, instead
## of the game's few minutes (MAX_VISIT 420 s, MAX_WITH_PLAYER 240 s). She still comes to Anon and greets him as the game
## does; then, instead of a farewell and three short chats before flying home, she spends the day in town: chats with
## ponies nearby, strolls, rests, and comes back to Anon whenever he talks to her. At sunset (Luna: daybreak) she says a
## short goodbye if he's near and flies home. Anon going to sleep no longer ends the visit.
## As in the game, after greeting Anon she first chats with up to three ponies nearby (SUBJECTS), no farewell.
## A visit is saved with the world (Mods.state "golden_feather" .visit) and comes back on load the same day (night):
## she is spawned near Anon, already greeted, and goes about her day.

const GF_CHANCE := 0.4
## Royal visits last until sunset (Celestia) / daybreak (Luna). false = the game's own short visits.
const ROYAL_DAY := true
## Ponies she chats with in one round in town, and how long before the same pony is chatted with again (seconds).
const TOWN_CHATS := 2
const TOWN_REPEAT_S := 600.0
## Between rounds in town: a pause (seconds), and how far a stroll goes (metres).
const TOWN_PAUSE := Vector2(40.0, 100.0)
const STROLL := Vector2(15.0, 45.0)
## Anon within this distance at sunset/daybreak: she says goodbye first.
const GOODBYE_RANGE := 30.0
const STATE_ID := "golden_feather"

const DAY_END := {
	"celestia": "The sun is setting, and your day in Ponyville is over. Say a brief, warm goodbye to Anon; you are heading home to Canterlot.",
	"luna": "Dawn is near, and your night in Ponyville is over. Say a brief goodbye to Anon; you are returning to the night sky.",
}


## `golden` is this mod's optional sixth argument; the game calls only the first five.
func start(id: String, greeting := "", min_stay := MIN_WITH_PLAYER, fly_in := false, story := false, golden: Variant = null) -> bool:
	var mod := _gf_mod()
	if id != "celestia" or mod == null or _gf_live(id): return super.start(id, greeting, min_stay, fly_in, story)
	var before := bool(mod.get("disguised"))
	mod.call("begin_visit", bool(golden) if golden is bool else _gf_roll())
	var ok := super.start(id, greeting, min_stay, fly_in, story)
	if not ok: mod.call("begin_visit", before)
	return ok


## She arrives in the body of the form the visit chose.
func _spawn(packed: PackedScene) -> void:
	var mod := _gf_mod()
	if mod != null and str(visit.get("id", "")) == "celestia" and bool(mod.get("disguised")):
		var golden: Variant = mod.call("golden_packed")
		if golden is PackedScene: packed = golden
	await super._spawn(packed)


func _process(delta: float) -> void:
	if visit.is_empty() and not _gf_restore_tried: _gf_restore()
	super._process(delta)


var _gf_restore_tried := false
var _gf_saved := {}


## The visit as saved: enough to bring her back.
func _gf_record() -> Dictionary:
	if not royal_day() or bool(visit.get("ending", false)) or visit.phase == "leaving": return {}
	var mod := _gf_mod()
	return {"id": str(visit.id), "key": _gf_day_key(str(visit.id)), "greeted": bool(visit.get("greeted", false)),
		"story": bool(visit.get("story", false)), "min_stay": float(visit.get("min_stay", MIN_WITH_PLAYER)),
		"golden": str(visit.id) == "celestia" and mod != null and bool(mod.get("disguised"))}


func _gf_keep() -> void:
	if not _gf_restore_tried: return   # a world just loaded: its saved visit hasn't been looked at yet
	var record := {} if visit.is_empty() else _gf_record()
	if record == _gf_saved: return
	_gf_saved = record
	var state: Dictionary = Mods.state(STATE_ID)
	if record.is_empty(): state.erase("visit")
	else: state["visit"] = record.duplicate()
	Mods.save_changed()


## Celestia's day / Luna's night (a night belongs to the day it began: before noon, the day before).
func _gf_day_key(id: String) -> int:
	var clock := get_node_or_null("/root/TimeOfDay")
	if clock == null: return -1
	var day := int(clock.get("day"))
	return day - 1 if id == "luna" and float(clock.get("hours")) < 12.0 else day


## Once the world is up: a visit saved today (tonight) comes back.
func _gf_restore() -> void:
	if game == null or game.get_node_or_null("LoadingCover") != null or _camera() == null or game.get("population") == null: return
	var arrival: Variant = game.get("arrival")
	if arrival is Node and is_instance_valid(arrival) and (arrival as Node).has_method("stage") and str((arrival as Node).call("stage")) != "done": return
	_gf_restore_tried = true
	var state: Dictionary = Mods.state(STATE_ID)
	var saved: Variant = state.get("visit")
	if not (saved is Dictionary) or not ROYAL_DAY: return
	var record := saved as Dictionary
	var id := str(record.get("id", ""))
	_gf_saved = record.duplicate()
	visit = {"id": id}   # for day_over()
	var over := day_over()
	visit = {}
	if id not in ["celestia", "luna"] or int(record.get("key", -2)) != _gf_day_key(id) or over:
		print("[visit] the saved %s visit is over" % id)
		state.erase("visit"); _gf_saved = {}
		return
	var golden: Variant = bool(record.get("golden", false)) if id == "celestia" else null
	if not start(id, "", float(record.get("min_stay", MIN_WITH_PLAYER)), false, true, golden):
		print("[visit] the saved %s visit couldn't come back" % id)
		state.erase("visit"); _gf_saved = {}
		return
	visit.story = bool(record.get("story", false))
	visit.restored = true
	visit.greeted = bool(record.get("greeted", false))
	print("[visit] %s's visit carries on after the load" % id)


## Nothing moves on while her body is being swapped (the old one is gone for a moment; the game would end the visit).
func _advance(dt: float) -> void:
	if _gf_changing(): return
	super._advance(dt)
	_gf_keep()
	if not visit.is_empty() and visit.phase == "town":
		var actor: Node3D = visit.get("actor")
		if is_instance_valid(actor): _town(actor)
		else: _finish()


func _cut_short() -> bool:
	if _gf_changing(): return false
	if not royal_day(): return super._cut_short()
	# The game's checks, without its time limits and without ending the visit when Anon sleeps.
	var runtime: Node = get_tree().get_first_node_in_group("encounters")
	if runtime != null and runtime.claimed(str(visit.id)): return false
	if visit.phase == "spawning" or visit.phase == "leaving" or bool(visit.get("ending", false)): return false
	if not day_over(): return false
	visit.ending = true
	print("[visit] %s: %s, the visit is over" % [visit.id, "sunset" if str(visit.id) == "celestia" else "daybreak"])
	if visit.phase in ["loading", "arriving"] or not bool(visit.get("greeted", false)):
		if visit.phase == "loading" or not is_instance_valid(visit.get("actor")): _finish(); return true
		_set_phase("leaving"); return false
	var camera := _camera()
	var actor: Node3D = visit.get("actor")
	if game.director != null and camera != null and is_instance_valid(actor) and actor.global_position.distance_to(camera.global_position) <= GOODBYE_RANGE:
		game.director.request_farewell(str(visit.id), DAY_END.get(str(visit.id), ""))
	visit.subjects = []
	_set_phase("leaving")
	return false


## This visit lasts the day (a royal visit while ROYAL_DAY is on).
func royal_day() -> bool:
	return ROYAL_DAY and not visit.is_empty() and str(visit.get("id", "")) in ["celestia", "luna"]


## The sun has set (Celestia) / the night is over (Luna).
func day_over() -> bool:
	var clock := get_node_or_null("/root/TimeOfDay")
	if clock == null: return false
	return bool(clock.call("is_night")) if str(visit.get("id", "")) == "celestia" else not bool(clock.call("is_night"))


## Leaving before the day is over means the next round in town.
func _set_phase(phase: String) -> void:
	if phase == "leaving" and royal_day() and not bool(visit.get("ending", false)): phase = "town"
	# A visit brought back after a load: she was already with Anon, so she goes on with her day.
	if phase == "approach" and bool(visit.get("restored", false)) and bool(visit.get("greeted", false)):
		visit.erase("restored")
		phase = "town"
	super._set_phase(phase)


## The game's time with Anon, without its farewell: when the talk is done she goes about town (no "heading back").
func _with_player(actor: Node3D) -> void:
	if not royal_day():
		super._with_player(actor)
		return
	var camera := _camera()
	var director: Node = game.director
	var id: String = visit.id
	if camera == null: _set_phase("town"); return
	var runtime: Node = get_tree().get_first_node_in_group("encounters")
	var claimed: bool = runtime != null and runtime.claimed(id)
	if director == null:
		if claimed:
			if actor.global_position.distance_to(camera.global_position) > 5.0 or HOUSE.at(get_tree(), actor.global_position) != HOUSE.at(get_tree(), camera.global_position): _set_phase("approach")
		elif visit.time >= float(visit.get("min_stay", MIN_WITH_PLAYER)): _set_phase("town")
		return
	var away := Vector2(actor.global_position.x - camera.global_position.x, actor.global_position.z - camera.global_position.z).length()
	if (away > (5.0 if claimed else 14.0) or (claimed and HOUSE.at(get_tree(), actor.global_position) != HOUSE.at(get_tree(), camera.global_position))) and (claimed or visit.time < MAX_WITH_PLAYER):
		_set_phase("approach"); return
	var last_chat := float(director.characters.get(id, {}).get("chat_last", -1000000000.0))
	var quiet: float = director._now() - last_chat
	if visit.time < float(visit.get("min_stay", MIN_WITH_PLAYER)) or (director.engaged(id) and quiet < QUIET_BEFORE_LEAVING and visit.time < MAX_WITH_PLAYER): return
	if claimed: return
	# As the game does: up to three ponies nearby first (no farewell: she isn't leaving), then her day in town.
	var subjects := _pick_subjects(actor)
	var recent: Dictionary = visit.get("recent", {})
	var now := Time.get_ticks_msec() / 1000.0
	for p: Node in subjects: recent[str(p.identity.id)] = now
	visit.recent = recent
	visit.subjects = subjects
	visit.subject = null
	_set_phase("subjects")


## Her day in town: back to Anon when he talks to her; otherwise chats with ponies nearby, strolls and rests.
func _town(actor: Node3D) -> void:
	var nav: Node = actor.get_node_or_null("Navigator")
	var director: Node = game.director
	var id: String = visit.id
	if nav == null: return
	if director != null and director.engaged(id):
		_set_phase("approach")   # greeted already: she comes over and stays with him while they talk
		return
	if visit.time < float(visit.get("town_next", 0.0)): return
	visit.town_next = visit.time + randf_range(TOWN_PAUSE.x, TOWN_PAUSE.y)
	var recent: Dictionary = visit.get("recent", {})
	var now := Time.get_ticks_msec() / 1000.0
	var fresh: Array = _pick_subjects(actor).filter(func(p: Node) -> bool: return now - float(recent.get(str(p.identity.id), -1.0e9)) > TOWN_REPEAT_S)
	if not fresh.is_empty():
		fresh = fresh.slice(0, TOWN_CHATS)
		for p: Node in fresh: recent[str(p.identity.id)] = now
		visit.recent = recent
		visit.subjects = fresh
		_set_phase("subjects")   # the game's own chats; when done, back to town (_set_phase)
		return
	var angle := randf() * TAU
	var goal: Vector3 = actor.global_position + Vector3(cos(angle), 0.0, sin(angle)) * randf_range(STROLL.x, STROLL.y)
	if HOUSE.at(get_tree(), actor.global_position) == null:
		var support: Vector3 = nav.command_support(goal)
		if support.is_finite(): nav.command_destination(support, "walk")
		else: nav.stay()
	else: nav.stay()


func _finish() -> void:
	var celestia := str(visit.get("id", "")) == "celestia"
	super._finish()
	_gf_keep()
	var mod := _gf_mod()
	if celestia and mod != null: mod.call("end_visit")


## Her new body after a change takes the old one's place in the visit. False when there's no visit of hers.
func gf_adopt(actor: Node3D) -> bool:
	if visit.is_empty() or str(visit.get("id", "")) != "celestia": return false
	visit.actor = actor
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null:
		nav.set("command_owner", OWNER + "celestia")
		nav.set("wander_enabled", false)
	return true


func _gf_changing() -> bool:
	var mod := _gf_mod()
	return mod != null and str(visit.get("id", "")) == "celestia" and bool(mod.get("changing"))


func _gf_live(id: String) -> bool:
	var population: Object = game.get("population") as Object if is_instance_valid(game) else null
	var live: Variant = population.get("live") if population != null else null
	return live is Dictionary and (live as Dictionary).has(id)


## The same answer all day, different between worlds.
func _gf_roll() -> bool:
	var clock := get_node_or_null("/root/TimeOfDay")
	var population: Object = game.get("population") as Object if is_instance_valid(game) else null
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s:golden_feather:%d" % [str(population.get("config_path")) if population != null else "", int(clock.get("day")) if clock != null else 0])
	return rng.randf() < GF_CHANCE


func _gf_mod() -> Node:
	return get_tree().get_first_node_in_group("golden_feather_mod") if is_inside_tree() else null
