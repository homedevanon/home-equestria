extends Node
## Runs the day cards (world/life/day/day_planner.gd; docs/DAY_PLANS.md). Every morning each
## resident gets a card; when a step's hour comes she does it through its handler
## (world/life/day/actions/<handler>.gd), which owns her navigator as "day:<id>" while it runs.
## Between steps she is free: the living world takes her back for wandering, friends, company and
## invitations. A step that comes while she is already out with friends may wait (sidetracked)
## until its deadline, and is dropped after that. Bedtime (NightRest) wins over any step; night
## owls (NightRest's roll) get steps until their late bedtime.
##
## Unloaded residents keep their plans (dev 2026-09-26: "their MODEL should unload but their
## essence ... continues to live"): their steps run on the living world record instead
## (world/life/essence.gd), walking it to the place, staying, and moving on. A pony who streams
## in mid-step picks the step up with her body; one who streams out carries on as essence.

const CPU_PROFILE := preload("res://world/performance/cpu_profile.gd") # Timed only while an F9 trace records.
const PLANNER := preload("res://world/life/day/day_planner.gd")
## Agreed meetings with Anon become fixed steps (world/life/appointments/, docs/LETTERS_PLAN_2026_10_29.md).
const APPOINTMENT_STEPS := preload("res://world/life/appointments/appointment_steps.gd")
const ACTION := preload("res://world/life/day/day_action.gd")
const ESSENCE := preload("res://world/life/essence.gd")
const ACTION_DIR := "res://world/life/day/actions/"
const CALLING := preload("res://world/ai/awareness_events/calling.gd")
const SIM_CORE := preload("res://world/characters/crowd/sim_core_policy.gd")
const RIVER := preload("res://world/navigation/river_crossings.gd")
const RUNNER_PATH := "res://world/life/day/day_runner.gd"
const NAVIGATOR_PATH := "res://world/characters/navigation/pony_navigator.gd"
const BRIDGE_HANDLERS := ["visit", "cook_at_home", "shop", "go_to", "seasonal/pick_flowers"]
const NIGHT_REST := preload("res://world/life/night_rest.gd")
const KIT_STATE := preload("res://world/props/horseville_kit/kit_state.gd")
## Job targets ("job:cider_stand") resolve through the work_job handler (mechanics P7).
const WORK_JOB := preload("res://world/life/day/actions/work_job.gd")
const CHECK := 0.5
const FIDGETS := preload("res://world/life/day/pony_fidgets.gd")
## Idle fidget pickers by resident id (pony_fidgets.gd), ticked on the same half-second beat.
var _fidgets: Dictionary = {}
## Chat stops between free wanderers who meet (chat_stops.gd), same beat.
var chats: RefCounted = preload("res://world/life/day/chat_stops.gd").new()

var population: Node
var night_rest: Node
var clock: Node
var cards := {}          # id -> {"day", "steps", "index", "action", "ctx", "sidetracked", "essence", "shown_on", "mech"}
## Residents a town event holds for now, body or essence (show_audience.gd: walking to or
## watching Trixie's show): her day plan waits and carries on once she is let go.
var held: Dictionary = {}
var _timer := 0.0
static var _handlers := {}
static var _traits_cache := {}
const START_SCAN_LIMIT := 8
const HANDLER_LOAD_LIMIT := 4
var _starts: Dictionary = {}
var _start_frame := -1
static var _loading_handlers: Dictionary = {}
var _bounded_starts := false

var neighbourhood: Node


func setup(people: Node, rest: Node) -> void:
	population = people
	night_rest = rest
	clock = get_node_or_null("/root/TimeOfDay")
	_bounded_starts = get_script().resource_path == RUNNER_PATH and SIM_CORE.owns_script(get_script())
	if _bounded_starts and SIM_CORE.enabled: RIVER.warm()
	add_to_group("day_runner")
	var host := get_parent()
	if is_instance_valid(host) and is_instance_valid(host.get("mechanics")) and is_instance_valid(host.get("companions")):
		neighbourhood = preload("res://world/life/district/day.gd").new()
		neighbourhood.name = "Neighbourhood"
		add_child(neighbourhood)
		neighbourhood.setup(self,host)

func life() -> Node:
	return get_parent().get("life") if get_parent() != null else null

## The hour on the card's own clock: past midnight counts on from 24 until 05:00.
func _card_hours() -> float:
	var h := float(clock.hours)
	return h + 24.0 if h < 5.0 else h

func _day_key() -> int:
	return int(clock.day) - (1 if float(clock.hours) < 5.0 else 0)

func _physics_process(delta: float) -> void:
	var started := Time.get_ticks_usec() if CPU_PROFILE.enabled else 0
	if _bounded_starts and SIM_CORE.enabled:
		_poll_handler_loads()
		RIVER.reap_discarded_routes()
		_commit_pending_start()
	if not _to_warm.is_empty(): _warm_action()
	_physics_step(delta)
	if started > 0: CPU_PROFILE.record("day_runner", started)

## The half-second check spread over DAY_SLICE_TICKS physics steps (performance overhaul
## 2026-11-21): each resident is still checked once every CHECK seconds, in the same order, a slice
## of them per step instead of all of them in one step (1.2 to 1.5 ms in one step twice a second).
## Not over all 30 steps of the half second: each slice pays the per-frame costs again, most likely
## the population's house assignment that home_house() runs once per frame (30 slices measured twice the cost of one pass; six
## add about a fifth). The kit day, chat stops and the card clean-up run once per round as before.
## Rollback: SPREAD_RESIDENTS = false (one step does every resident).
const SPREAD_RESIDENTS := true
const DAY_SLICE_TICKS := 6
var _round_chunk := 1
var _round: Array = []
var _round_at := 0
var _round_live: Dictionary = {}
var _round_busy: Dictionary = {}

func _physics_step(delta: float) -> void:
	if not SPREAD_RESIDENTS:
		_whole_pass(delta)
		return
	_timer -= delta
	if population == null or clock == null: return
	if _round_at >= _round.size():
		if _timer > 0.0: return
		_end_round()
		_timer = CHECK
		_round = population.config.assignments.keys()
		_round_at = 0
		_round_chunk = maxi(1, ceili(float(_round.size()) / float(maxi(1, DAY_SLICE_TICKS))))
		var kit_state: Node = KIT_STATE.for_node(self)
		if kit_state != null: kit_state.advance_day(_day_key())
	var take := _round_chunk
	if take <= 0 or _round_at >= _round.size(): return
	var prof := CPU_PROFILE.enabled
	var lap := Time.get_ticks_usec() if prof else 0
	var day := _day_key()
	var hours := _card_hours()
	var assignments: Dictionary = population.config.assignments
	var stop := mini(_round.size(), _round_at + take)
	while _round_at < stop:
		var id: String = _round[_round_at]
		_round_at += 1
		if assignments.has(id): lap = _resident(id, day, hours, _round_live, _round_busy, prof, lap)

## The close of a spread round: chat stops over the residents met this round, then cards of
## residents no longer assigned (both ran right after the residents in the single-step pass).
func _end_round() -> void:
	if not _round.is_empty():
		var live: Dictionary = {}
		for id: String in _round_live:
			var actor: Variant = _round_live[id]
			if is_instance_valid(actor) and (actor as Node3D).is_inside_tree(): live[id] = actor
		var prof := CPU_PROFILE.enabled
		var lap := Time.get_ticks_usec() if prof else 0
		chats.tick(live, _round_busy, CHECK)
		if prof: lap = _lap("day_chats", lap)
		for id: String in cards.keys():
			if not population.config.assignments.has(id):
				_end_card(id, cards[id])
				cards.erase(id)
				_fidgets.erase(id)
	_round_live = {}
	_round_busy = {}

## One resident's half-second check (the body of the single-step pass). Returns the profile lap.
func _resident(id: String, day: int, hours: float, live: Dictionary, busy: Dictionary, prof: bool, lap: int) -> int:
	var actor: Node3D = population.live.get(id, {}).get("actor")
	var alive := is_instance_valid(actor) and actor.is_inside_tree()
	if not alive and not ESSENCE.unloaded(population, id): return lap   # away visiting
	if (held.has(id) or ESSENCE.on_trip(population,id)): return lap
	var card: Dictionary = cards.get(id, {})
	if card.is_empty() or card.get("day", -1) != day:
		_end_card(id, card)
		var mech := _rolled_mech(id, day)
		card = {"day": day, "steps": APPOINTMENT_STEPS.merge(id, day, PLANNER.roll(id, day, _info(id, actor if alive else null, day, mech)), _appointments()), "index": 0,
			"action": null, "ctx": {}, "sidetracked": false, "essence": {}, "shown_on": null, "mech": mech}
		card.index = mini(_resumed_index(id, day), card.steps.size())
		cards[id] = card
		if WARM_ACTIONS: _want_actions(card)
	if prof: lap = _lap("day_cards", lap)
	if alive:
		if not card.essence.is_empty(): _essence_to_body(id, card)
		if card.shown_on != actor: _publish(id, actor, card)
		_step(id, actor, card, hours)
		if prof: lap = _lap("day_step", lap)
		var picker: RefCounted = _fidgets.get(id)
		if picker == null:
			picker = FIDGETS.new()
			_fidgets[id] = picker
		picker.tick(actor, id, CHECK, not _idle_ok(id, card))
		if prof: lap = _lap("day_fidgets", lap)
		live[id] = actor
		if card.action != null or _starts.has(id): busy[id] = true
	else:
		if card.action != null: _body_to_essence(id, card)
		_step_essence(id, card, hours)
		if prof: lap = _lap("day_essence", lap)
	return lap

## The single-step pass as it was before 2026-11-21 (SPREAD_RESIDENTS = false).
func _whole_pass(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0 or population == null or clock == null: return
	_timer = CHECK
	var prof := CPU_PROFILE.enabled
	var lap := Time.get_ticks_usec() if prof else 0
	var day := _day_key()
	var kit_state: Node = KIT_STATE.for_node(self)
	if kit_state != null: kit_state.advance_day(day)
	if prof: lap = _lap("day_kit_state", lap)
	var hours := _card_hours()
	var live: Dictionary = {}
	var busy: Dictionary = {}
	for id: String in population.config.assignments.keys():
		var actor: Node3D = population.live.get(id, {}).get("actor")
		var alive := is_instance_valid(actor) and actor.is_inside_tree()
		if not alive and not ESSENCE.unloaded(population, id): continue   # away visiting
		if (held.has(id) or ESSENCE.on_trip(population,id)): continue
		var card: Dictionary = cards.get(id, {})
		if card.is_empty() or card.get("day", -1) != day:
			_end_card(id, card)
			var mech := _rolled_mech(id, day)
			card = {"day": day, "steps": APPOINTMENT_STEPS.merge(id, day, PLANNER.roll(id, day, _info(id, actor if alive else null, day, mech)), _appointments()), "index": 0,
				"action": null, "ctx": {}, "sidetracked": false, "essence": {}, "shown_on": null, "mech": mech}
			card.index = mini(_resumed_index(id, day), card.steps.size())
			cards[id] = card
		if prof: lap = _lap("day_cards", lap)
		if alive:
			if not card.essence.is_empty(): _essence_to_body(id, card)
			if card.shown_on != actor: _publish(id, actor, card)
			_step(id, actor, card, hours)
			if prof: lap = _lap("day_step", lap)
			var picker: RefCounted = _fidgets.get(id)
			if picker == null:
				picker = FIDGETS.new()
				_fidgets[id] = picker
			picker.tick(actor, id, CHECK, not _idle_ok(id, card))
			if prof: lap = _lap("day_fidgets", lap)
			live[id] = actor
			if card.action != null or _starts.has(id): busy[id] = true
		else:
			if card.action != null: _body_to_essence(id, card)
			_step_essence(id, card, hours)
			if prof: lap = _lap("day_essence", lap)
	chats.tick(live, busy, CHECK)
	if prof: lap = _lap("day_chats", lap)
	for id: String in cards.keys():
		if not population.config.assignments.has(id):
			_end_card(id, cards[id])
			cards.erase(id)
			_fidgets.erase(id)

## Records `label` from `since` and returns the next checkpoint (only under CPU_PROFILE.enabled).
static func _lap(label: String, since: int) -> int:
	CPU_PROFILE.record(label, since)
	return Time.get_ticks_usec()

## Where each resident is in today's card, for the save (game_saves.gd "day_plans"). A step
## running at save time starts again on load; earlier ones are not redone.
const CHECKPOINT_INJECTED_ONLY := true

func checkpoint() -> Dictionary:
	var result := {}
	var pending: Variant = population.get("resumed_plans") if population != null else null
	if pending is Dictionary: result = (pending as Dictionary).duplicate(true)
	for id: String in cards:
		var card: Dictionary = cards[id]
		if card.is_empty(): continue
		# Steps a [use] put in (inject_now) are not in the rolled card a load rebuilds.
		var index := int(card.index)
		# Only a card inject_now() touched can hold injected steps (a rolled card never does);
		# the walk over every card's steps was most of this checkpoint's 0.5 ms in the autosave
		# frame (performance overhaul 2026-11-21). Rollback: CHECKPOINT_INJECTED_ONLY = false.
		if card.get("injected_any", false) or not CHECKPOINT_INJECTED_ONLY:
			for i: int in mini(index, card.steps.size()):
				if bool(card.steps[i].get("injected", false)): index -= 1
		# Saving as the customer walks out must not buy the same meal
		# a second time. The paid slot and purse are already in the save.
		if int(card.index) < card.steps.size() and card.steps[card.index].get("city_paid", false):
			index += 1
		result[id] = {"day": int(card.day), "index": index}
		# The mechanics answers the card rolled with (_rolled_mech), so a load rolls the same steps.
		var mech: Variant = card.get("mech")
		if mech is Dictionary and not (mech as Dictionary).is_empty(): result[id].mech = (mech as Dictionary).duplicate(true)
	return result

## The step a loaded save had her on (pony_population.resumed_plans), when it is today's card.
func _resumed_index(id: String, day: int) -> int:
	var plans: Variant = population.get("resumed_plans")
	if not plans is Dictionary or not (plans as Dictionary).has(id): return 0
	var row: Dictionary = plans[id]
	(plans as Dictionary).erase(id)
	return int(row.index) if int(row.day) == day else 0

## Today's card again after a meeting was agreed, moved or called off (appointments.gd): the steps
## from card.index on are merged anew; done steps and a running one are never touched.
func refresh_appointments(id: String) -> void:
	var card: Dictionary = cards.get(id, {})
	if card.is_empty() or clock == null or int(card.get("day", -1)) != _day_key(): return
	_starts.erase(id)
	var keep := mini(int(card.index) + (1 if card.get("action") != null or not (card.get("essence", {}) as Dictionary).is_empty() else 0), card.steps.size())
	var steps: Array = card.steps
	card.steps = steps.slice(0, keep) + APPOINTMENT_STEPS.merge(id, int(card.day), steps.slice(keep), _appointments())
	var actor: Node3D = population.live.get(id, {}).get("actor") if population != null else null
	if is_instance_valid(actor) and actor.is_inside_tree(): _publish(id, actor, card)

func _appointments() -> Node:
	return get_tree().get_first_node_in_group("appointments") if is_inside_tree() else null

## A covered overnight move starts a fresh local day without retaining an old-town action.
func changed_residence(id: String) -> void:
	_end_card(id, cards.get(id, {}))
	cards.erase(id)
	_fidgets.erase(id)

func _end_card(id: String, card: Dictionary) -> void:
	_starts.erase(id)
	if card.is_empty(): return
	if card.get("action") != null: card.action.stop(card.ctx)
	_cancel_step_state(card.get("ctx", {}))
	card.action = null
	card.essence = {}
	_set_busy(id, false)

## Cleanup still runs after a streamed/freed actor loses its Navigator.
func _cancel_step_state(ctx: Dictionary) -> void:
	var state: Node = ctx.get("kit_state") if is_instance_valid(ctx.get("kit_state")) else KIT_STATE.for_node(self)
	if state != null: state.cancel_step(str(ctx.get("step_key", "")))

func _set_busy(id: String, busy: bool) -> void:
	var resident := ESSENCE.record(population, id)
	if resident.is_empty(): return
	if busy: resident["day_busy"] = true
	else: resident.erase("day_busy")

func _scheduled_hours(id:String,day:int)->Vector2:
	if is_instance_valid(night_rest) and night_rest.has_method("planned_hours"):return night_rest.planned_hours(id,day)
	return NIGHT_REST.bedtime(id,day)


func _info(id: String, actor: Node3D, day: int, mech: Variant = null) -> Dictionary:
	var times: Vector2 = _scheduled_hours(id,day)
	var bed := times.x + (24.0 if times.x < 12.0 else 0.0)
	var friends: Array = []
	var core = life().get("core") if life() != null else null
	if core != null and core.state.residents.has(id):
		var profile: Dictionary = core.state.residents[id].get("profile", {})
		var weights: Dictionary = profile.get("friends", {})
		for f in weights:
			if float(weights[f]) > 0.0 and population.config.assignments.has(f): friends.append(f)
	var others: Array = population.config.assignments.keys()
	var traits := _traits(id, actor)
	var info := {"spots": ACTION.SPOTS.available(population, id), "wings": traits.wings, "horn": traits.horn, "filly": bool(traits.get("filly", false)), "friends": friends, "others": others, "bed": bed, "wake": _scheduled_hours(id,day-1).y}
	info.merge(mech if mech is Dictionary else _mechanics_info(day))
	info.region = population.residence_region(id) if population.has_method("residence_region") else str(population.config.assignments.get(id, ""))
	info.residences = population.config.assignments
	# the overhaul's street benches are seats, not kit spots: "sit on a bench" may still come up (bench_rest.gd town_bench)
	if not (info.spots as Dictionary).has("bench") and preload("res://world/life/day/actions/bench_rest.gd").town_has_benches(get_tree()):
		info.spots["bench"] = true
	return info

## The mechanics answers a card rolls with: the saved card's (game_saves "day_plans" mech) when a
## load rebuilds today's card, else the live ones. Watering the row or a show starting later that
## day changes the live answers, and a different candidate list re-rolls every later step, so the
## saved index would point into another card.
func _rolled_mech(id: String, day: int) -> Dictionary:
	var plans: Variant = population.get("resumed_plans") if population != null else null
	var row: Variant = (plans as Dictionary).get(id) if plans is Dictionary else null
	if row is Dictionary and int((row as Dictionary).get("day", -1)) == day and (row as Dictionary).get("mech") is Dictionary:
		return ((row as Dictionary).mech as Dictionary).duplicate(true)
	return _mechanics_info(day)

## Today's season, town events and station work for the planner's `when` (day_planner._fits;
## docs/MECHANICS_ARCHITECTURE_2026_11_01.md 10.1). Empty without the mechanics hub, so cards roll
## as before. Read once per card.
func _mechanics_info(day: int) -> Dictionary:
	var tree: SceneTree = get_tree() if is_inside_tree() else null
	var calendar: Node = tree.get_first_node_in_group("town_calendar") if tree != null else null
	var stations: Node = tree.get_first_node_in_group("mechanics_stations") if tree != null else null
	var info := {}
	if calendar != null:
		if calendar.has_method("season_name"): info.season = str(calendar.call("season_name", day))
		var events: Array = []
		if calendar.has_method("today_events"):
			for event: Variant in calendar.call("today_events"):
				if event is Dictionary: events.append(str((event as Dictionary).get("id", "")))
		info.events = events
	if stations != null and stations.has_method("pending_work"):
		var needs: Variant = stations.call("pending_work")
		if needs is Array: info.station_needs = needs
	return info

## Wings and horn from her identity: the live rig's, or read from her scene's identity file
## without loading the model (race and can_fly lines; absent = the script defaults, a pegasus
## who can fly).
func _traits(id: String, actor: Node3D) -> Dictionary:
	var identity = actor.get("identity") if actor != null else null
	if identity != null:
		var can_fly: bool = identity.get("can_fly") if identity.get("can_fly") != null else true
		_traits_cache[id] = {"wings": identity.has_wings() and can_fly, "horn": identity.has_method("has_horn") and identity.has_horn(),
			"filly": identity.get("filly") == true}
	if _traits_cache.has(id): return _traits_cache[id]
	var result := {"wings": false, "horn": false, "filly": false}
	var scene: String = population.available.get(id, "")
	if FileAccess.file_exists(scene):
		var text := FileAccess.get_file_as_string(scene)
		var ref := RegEx.create_from_string("identity = ExtResource\\(\"([^\"]+)\"\\)").search(text)
		if ref != null:
			var res := RegEx.create_from_string("\\[ext_resource[^\\]]*path=\"([^\"]+)\"[^\\]]*id=\"" + ref.get_string(1) + "\"").search(text)
			if res != null and FileAccess.file_exists(res.get_string(1)):
				var tres := FileAccess.get_file_as_string(res.get_string(1))
				var race_match := RegEx.create_from_string("(?m)^race = (\\d+)").search(tres)
				var race := int(race_match.get_string(1)) if race_match != null else 1
				var grounded := RegEx.create_from_string("(?m)^can_fly = false").search(tres) != null
				# A foal (filly or colt) goes to school (play test 2026-11-16, tables/routines.json).
				var young := RegEx.create_from_string("(?m)^filly = true").search(tres) != null
				result = {"wings": race in [1, 3] and not grounded, "horn": race in [2, 3], "filly": young}
	_traits_cache[id] = result
	return result

func _step(id: String, actor: Node3D, card: Dictionary, hours: float) -> void:
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null:
		if card.get("action") != null:
			_end_card(id, card)
			card.index += 1
		return
	var running = card.get("action")
	if running != null:
		# Somepony or something else took her (bedtime, the player, a command): the step ends.
		if str(nav.command_owner) != "day:" + id:
			running.stop(card.ctx)
			_cancel_step_state(card.ctx)
			card.action = null
			card.index += 1
			_set_busy(id, false)
			_publish(id, actor, card)
			return
		if _talking(id) and not _ai_step(card) and not (actor.get("flight") != null and actor.flight.active()):
			if nav.get("_has_target") == true:
				# On her way somewhere when he spoke to her: she stops, and takes the step up again
				# after the chat while its hour lasts.
				running.stop(card.ctx)
				_cancel_step_state(card.ctx)
				card.action = null
				_set_busy(id, false)
				_publish(id, actor, card)
			return   # at it in place: the step and its clock wait for the chat
		var tick_at := Time.get_ticks_usec() if CPU_PROFILE.enabled else 0
		var result: String = running.tick(card.ctx, CHECK)
		if tick_at > 0: CPU_PROFILE.record("day_tick:" + str(card.steps[card.index].get("handler", "")) if card.index < card.steps.size() else "day_tick:?", tick_at)
		if result != "running":
			# "made": done, and the handler wrote its own memory (use_station.gd: the station's made fact).
			if result == "done": _remember(id, actor, card.steps[card.index])
			running.release(card.ctx)
			_cancel_step_state(card.ctx)
			card.action = null
			card.index += 1
			card.sidetracked = false
			_set_busy(id, false)
			_publish(id, actor, card)
		return
	if card.index >= card.steps.size(): return
	var step: Dictionary = card.steps[card.index]
	var handler := str(step.handler)
	if _bounded_starts and SIM_CORE.enabled and hours + 0.25 >= float(step.start) and hours <= float(step.until):
		_request_handler_load(handler)
	if hours > float(step.until):
		card.index += 1   # the moment passed (sidetracked, asleep, busy): let it go
		_publish(id, actor, card)
		return
	if actor.has_meta(&"recent_dropoff") and preload("res://world/vehicles/disembarkation.gd").waiting(get_parent(),actor,step):return
	if hours < float(step.start) or not _free(actor, nav) or (_talking(id) and not bool(step.get("ai", false))): return
	if _defer_visit(step,hours):return
	# Out with friends when the next thing comes up: sometimes she stays with them.
	var group: Dictionary = actor.get_meta("social_group", {})
	if group.get("members", []).size() > 1 and _sidetracked(id, card, step): return
	if not _bounded_starts or not SIM_CORE.enabled:
		_start_action(id, actor, nav, card, step)
		return
	if not _starts.has(id):
		_starts[id] = {"card": card, "step": step, "index": int(card.index), "actor": actor.get_instance_id()}

## Keep the command and lease mutations on physics. Re-read live state at commit, since a
## pending resident can stream out, get an appointment, or come under a different owner.
func _commit_pending_start() -> void:
	if _starts.is_empty() or not is_instance_valid(population) or not is_instance_valid(clock): return
	var frame := Engine.get_process_frames()
	if frame == _start_frame: return
	_start_frame = frame
	var day := _day_key()
	var hours := _card_hours()
	var scanned := 0
	for id: String in _starts.keys():
		if scanned >= START_SCAN_LIMIT: return
		scanned += 1
		var pending: Dictionary = _starts[id]
		_starts.erase(id)
		var card: Dictionary = cards.get(id, {})
		if not is_same(card, pending.card) or int(card.day) != day or int(card.index) != int(pending.index) \
				or card.action != null or (held.has(id) or ESSENCE.on_trip(population,id)) or not population.config.assignments.has(id): continue
		if int(card.index) >= card.steps.size(): continue
		var step: Dictionary = card.steps[card.index]
		if not is_same(step, pending.step) or hours < float(step.start) or hours > float(step.until): continue
		var actor: Node3D = population.live.get(id, {}).get("actor")
		if not is_instance_valid(actor) or not actor.is_inside_tree() or actor.is_queued_for_deletion() \
				or actor.get_instance_id() != int(pending.actor): continue
		var nav := actor.get_node_or_null("Navigator")
		if nav == null or not _free(actor, nav) or (_talking(id) and not bool(step.get("ai", false))): continue
		if actor.has_meta(&"recent_dropoff") and preload("res://world/vehicles/disembarkation.gd").waiting(get_parent(),actor,step):continue
		# A host can leave while a handler is waiting for its load slot.
		if _defer_visit(step,hours):continue
		var handler := str(step.handler)
		if not _request_handler_load(handler):
			_starts[id] = pending
			continue
		_start_action(id, actor, nav, card, step)
		return

## A day-plan visit can wait for the next free interval in its original
## window. Do not add another timer, extend an appointment or publish a
## meeting that never happened. Apply the same rule outside streaming range.
func _occupied_host(id:String)->bool:
	var person:Node3D=population.live.get(id,{}).get("actor")
	if is_instance_valid(person):return CALLING.otherwise_engaged(person)
	var elsewhere:=ESSENCE.record(population,id)
	return elsewhere.get("paused",false)==true or elsewhere.get("day_busy",false)==true


func _defer_visit(step:Dictionary,hours:float)->bool:
	if step.handler!="visit" or step.get("fixed",false) or not _occupied_host(str(step.target)):return false
	step.start=minf(hours+.2,float(step.until))
	return true


func _start_action(id: String, actor: Node3D, nav: Node, card: Dictionary, step: Dictionary) -> void:
	if str(step.handler) != "joyride" and not bool(step.get("fixed", false)) and not _in_home_town(id, _step_point(id, step)):
		card.index += 1
		_publish(id, actor, card)
		return
	if _keeps_out_of_school(id, actor, card, step):
		card.index += 1
		_publish(id, actor, card)
		return
	var start_at := Time.get_ticks_usec() if CPU_PROFILE.enabled else 0
	var action: RefCounted = _handler(str(step.handler))
	if action == null:
		card.index += 1; return
	var ctx := {"id": id, "actor": actor, "nav": nav, "step": step, "runner": self, "population": population,
		"night_rest": night_rest, "tree": get_tree(), "kit_state": KIT_STATE.for_node(self),
		"day": int(card.day), "step_key": "%s:%d:%d" % [id, int(card.day), int(card.index)]}
	var prepare_bridge: bool = _bounded_starts and SIM_CORE.enabled and str(step.handler) in BRIDGE_HANDLERS \
		and action.get_script().resource_path == ACTION_DIR + str(step.handler) + ".gd" and SIM_CORE.owns_script(action.get_script()) \
		and nav.get_script() != null and nav.get_script().resource_path == NAVIGATOR_PATH and SIM_CORE.owns_script(nav.get_script())
	if prepare_bridge: nav._simcore_prepare_day_route = true
	var began: bool = action.start(ctx)
	if prepare_bridge and is_instance_valid(nav): nav._simcore_prepare_day_route = false
	if began:
		card.action = action
		card.ctx = ctx
		_set_busy(id, true)
		actor.set_meta("life_intent", "Today's plan: " + _text(step))
	else:
		# A refused start may have taken a spot, prop or lease before refusing; stop() frees only
		# what this handler owns (exact "day:<id>" owner), so a newer owner keeps her.
		action.stop(ctx)
		card.index += 1
	if start_at > 0: CPU_PROFILE.record("day_start:" + str(step.handler), start_at)
	_publish(id, actor, card)

## Handlers whose "stay" phase is only standing (or sitting) about at a place: she may fidget
## there (pony_fidgets.gd). Any other step works her body, or travels.
const IDLE_STAYS := ["go_to", "visit", "appointment", "sky_visit"]
const SKY_DAY := preload("res://world/cloudsdale/sky_day.gd")

## Free for idle fidgets: no step, or a step that is just spending time; never while the arrival
## story or a visit elsewhere holds her (population.visiting).
func _idle_ok(id: String, card: Dictionary) -> bool:
	var visiting: Variant = population.get("visiting")
	if visiting is Dictionary and (visiting as Dictionary).has(id): return false
	var running: RefCounted = card.get("action")
	if running == null: return not _starts.has(id)
	if card.index >= card.steps.size() or str(card.steps[card.index].get("handler", "")) not in IDLE_STAYS: return false
	return str(running.get("_phase")) == "stay"

## Rolled once per step: true when she stays with her friends for now (the step waits 45 game
## minutes, up to its deadline).
func _sidetracked(id: String, card: Dictionary, step: Dictionary) -> bool:
	# An agreed meeting is kept, and so is a routine (school, the clubhouse, the fields).
	if card.sidetracked or bool(step.get("fixed", false)) or bool(step.get("routine", false)): return false
	card.sidetracked = true
	var roll := float(absi(hash("%s:%d:%d:side" % [id, card.day, card.index])) % 1000) / 1000.0
	if roll < float(PLANNER.tables().get("day", {}).get("sidetrack_chance", 0.35)):
		step.start = minf(float(step.start) + 0.75, float(step.until))
		return true
	return false

## In a chat with the player she stays put (player reports 2026-10-28: ponies walked away
## mid-conversation; a step's hour came, or a step walked on, while he talked to her). The director lets her go
## after her goodbye, ~60 s of quiet, or when he walks off (director_holds.gd holds_in_place).
## A move the AI chose for her ([follow], [go_to], [lead]) owns her navigator: never held here.
func _talking(id: String) -> bool:
	var director: Variant = get_parent().get("director") if get_parent() != null else null
	return is_instance_valid(director) and director is Node and (director as Node).has_method("holds_in_place") \
		and bool((director as Node).call("holds_in_place", id))

## Free for a plan step: nopony holds her, no player/AI command, not asleep, not flying on
## another errand; the living world's own outings and wandering may be interrupted.
func _free(actor: Node3D, nav: Node) -> bool:
	if not _body_free(actor): return false
	var owner := str(nav.command_owner)
	return owner.is_empty() or owner.begins_with("life:") or owner.begins_with("social:")

## Her body is hers to move: not held or carried, not flying, not asleep, not interrupted.
func _body_free(actor: Node3D) -> bool:
	if actor.get("_held") or (actor.get("hoof_hold") != null and actor.hoof_hold.active()): return false
	if actor.get("flight") != null and actor.flight.active(): return false
	if actor.get("sleeping"): return false
	if actor.has_method("action_interruption_reason") and not str(actor.action_interruption_reason()).is_empty(): return false
	return true

# --- Unloaded residents -------------------------------------------------------------------------

func _step_essence(id: String, card: Dictionary, hours: float) -> void:
	_starts.erase(id)
	var resident := ESSENCE.record(population, id)
	if resident.is_empty(): return
	if not card.essence.is_empty():
		# Bedtime took her (NightRest put her essence to bed): the step ends there.
		if resident.get("asleep", false):
			card.essence = {}
			card.index += 1
			_set_busy(id, false)
			return
		var outcome := _essence_tick(id, resident, card.essence)
		if outcome != "running":
			if outcome == "done": _offscreen(id, card)
			card.essence = {}
			card.index += 1
			card.sidetracked = false
			_set_busy(id, false)
		return
	if card.index >= card.steps.size(): return
	var step: Dictionary = card.steps[card.index]
	if hours > float(step.until):
		card.index += 1
		return
	if hours < float(step.start) or resident.get("asleep", false) or resident.get("paused", false): return
	if _defer_visit(step,hours):return
	var outing: Dictionary = life().core.state.activities.get(resident.activity, {}) if life() != null else {}
	if outing.get("members", []).size() > 1 and _sidetracked(id, card, step): return
	var run := _essence_run(id, resident, step)
	if run.is_empty() or (str(step.handler) != "joyride" and not bool(step.get("fixed", false)) and not _in_home_town(id, run.to)):
		card.index += 1   # nowhere known to go (its zone was never loaded), or out of her town
		return
	ESSENCE.leave_outing(population, id, "Off to " + _text(step))
	if _bounded_starts and SIM_CORE.enabled: _request_handler_load(str(step.handler))
	card.essence = run
	_set_busy(id, true)
	resident.last_reason = "Today's plan: " + _text(step)

## Where the step takes her essence and for how long: {"phase", "to", "host", "speed", "stay"}.
func _essence_run(id: String, resident: Dictionary, step: Dictionary) -> Dictionary:
	var here := ESSENCE.position(resident)
	var run := {"phase": "travel", "host": "", "stay": ACTION.new().duration(float(step.minutes)), "left": 0.0}
	# A routine lasts until its hour (school lets out at 14:45), however late she set off.
	if step.has("end"): run.stay = ACTION.new().duration(maxf(5.0, (float(step.end) - _card_hours()) * 60.0))
	match str(step.handler):
		"appointment":
			var schedule:=_appointments()
			if schedule==null:return {}
			run.appointment=str(step.appointment_id)
			run.destination=str(step.target)
			run.day=int(_day_key())
			run.hour=float(step.hour)
			run.to=schedule.place_point(step.target)
		"city_visit":
			# Only physical attendance can serve a customer or spend
			# money. A coarse walk reaches the public meeting point.
			run.to = _place(id, str(step.target))
			run.city_end = float(step.until)
		"sky_work":
			# Nopony is counted at the line or behind a counter while no body stands there.
			run.to = _place(id, str(step.target))
			run.city_end = float(step.until)
		"town_errand":
			if not is_instance_valid(neighbourhood):return {}
			run.errand = step.get("occasion","")
			run.to = neighbourhood.approach(run.errand,id)
		"joyride":
			run.to = here   # off flying loops somewhere nopony is looking
		"visit":
			run.host = str(step.target)
			run.to = _pony_position(run.host)
			run.meeting_area=run.to
		_:
			run.to = _place(id, str(step.target))
			# A routine handler may name a better spot than the place's anchor (school.gd: the
			# schoolyard, not the middle of the schoolhouse; play test 2026-11-16).
			var action: RefCounted = _handler(str(step.handler)) if bool(step.get("routine", false)) else null
			if action != null and action.has_method("essence_point"):
				var point: Vector3 = action.call("essence_point", get_tree(), step)
				if point.is_finite(): run.to = point
	if not (run.to as Vector3).is_finite(): return {}
	run.speed = travel_speed(id,here,run.to)
	return run

func travel_speed(id: String, here: Vector3, there: Vector3) -> float:
	var far:=Vector2(there.x-here.x,there.z-here.z).length()>120.0 or absf(there.y-here.y)>15.0
	return ESSENCE.FLY_SPEED if far and _traits(id,null).wings else ESSENCE.WALK_SPEED

## Don't simulate admission through a shut private door, or book a
## meeting with somebody asleep. A body which streams in on the way
## still starts the regular call at the door.
func _private_host(id: String, other: String, there: Vector3) -> Node3D:
	if not is_inside_tree() or not is_instance_valid(population) or not population.has_method("home_house"): return null
	var company: Node = get_parent().get("companions") if get_parent() != null else null
	if company == null or company.get("neighbours") == null or not company.neighbours.enabled: return null
	var home: Node3D = population.home_house(other)
	if home == null or not home.has_method("contains") or not home.contains(there): return null
	var rooms: RefCounted = company.neighbours.access
	return null if rooms.may_enter(id, home, rooms.level(home, there)) else home


func _essence_tick(id: String, resident: Dictionary, run: Dictionary) -> String:
	if run.has("city_end") and _card_hours() >= run.city_end: return "failed"
	if run.has("appointment"):
		var schedule:=_appointments()
		if schedule==null:return "failed"
		var agreed:Dictionary=schedule.row(run.appointment)
		if agreed.get("status") not in ["planned","waiting"] or agreed.get("pony")!=id:return "failed"
		if agreed.get("place")!=run.destination or not is_equal_approx(float(agreed.hour),run.hour):return "failed"
		if _day_key()!=int(agreed.day) or run.day!=int(agreed.day) or _card_hours()>float(agreed.hour)+APPOINTMENT_STEPS.WAIT:return "failed"
	if run.has("errand") and (not is_instance_valid(neighbourhood) or not neighbourhood.current(run.errand,id)):return "failed"
	var visiting := not str(run.host).is_empty()
	if visiting:
		var there := _pony_position(str(run.host))
		if not there.is_finite(): return "failed"   # she has gone somewhere nopony can follow
		if _occupied_host(str(run.host)):return "done" if run.phase=="stay" else "failed"
		var start:Vector3=run.get("meeting_area",run.to)
		if run.phase=="travel" and start.distance_squared_to(there)>CALLING.CALL_RADIUS*CALLING.CALL_RADIUS:return "failed"
		var home := _private_host(id, str(run.host), there)
		if is_instance_valid(home):
			if not home.has_method("outside"): return "failed"
			var doorstep: Vector3 = home.outside()
			if not doorstep.is_finite(): return "failed"
			if ESSENCE.walk(resident, doorstep, float(run.speed), CHECK): return "failed"
			return "running"
		if ESSENCE.record(population, str(run.host)).get("asleep", false): return "failed"
		run.to = there
	match run.phase:
		"travel":
			var goal: Vector3 = _beside(resident, run.to) if visiting else run.to
			if ESSENCE.walk(resident, goal, float(run.speed), CHECK):
				run.phase = "stay"
				run.left = float(run.stay)
				if visiting and life() != null: life().core.note_company([id, str(run.host)])
		"stay":
			if run.has("errand"):
				return neighbourhood.attend(run.errand,id,CHECK,ESSENCE.position(resident),null)
			# Keep her friend company when she wanders about.
			if visiting: ESSENCE.walk(resident, _beside(resident, run.to), ESSENCE.WALK_SPEED, CHECK)
			run.left = float(run.left) - CHECK
			if float(run.left) <= 0.0: return "done"
	return "running"

## A spot 1.6 m from the pony she is visiting, on her own side.
static func _beside(resident: Dictionary, host_at: Vector3) -> Vector3:
	var here := ESSENCE.position(resident)
	var away := Vector3(here.x - host_at.x, 0.0, here.z - host_at.z)
	away = away.normalized() if away.length() > .1 else Vector3.FORWARD
	return host_at + away * 1.6

## Another resident's position: her body when loaded, else her essence.
func _pony_position(id: String) -> Vector3:
	var actor: Node3D = population.live.get(id, {}).get("actor")
	if is_instance_valid(actor) and actor.is_inside_tree(): return actor.global_position
	return ESSENCE.position(ESSENCE.record(population, id))

## The step's places lie in or near her home region: the tables name Horseville's places, and a
## Cantertown or Appleloosa resident does not trek across Equestria for a hay dog.
func _in_home_town(id: String, at: Vector3) -> bool:
	var region_id: String = population.residence_region(id) if population.has_method("residence_region") else str(population.config.assignments.get(id, ""))
	var region := WorldLayout.region(region_id)
	if region.is_empty() or not at.is_finite(): return false
	return WorldLayout.footprint(region).grow(300.0).has_point(Vector2(at.x, at.z))

## Where the step leads (her own spot for a joyride), for the home-town check.
func _step_point(id: String, step: Dictionary) -> Vector3:
	match str(step.handler):
		"joyride": return _pony_position(id)
		"visit": return _pony_position(str(step.target))
	return _place(id, str(step.target))

## The schoolhouse's grounds in class (2026-11-21 play test, Horseville overhaul: "Adult ponies shouldn't loiter at the
## schoolhouse during class"; Sunshower Raindrops stood about in the schoolyard). On a school day from Teacherlee's
## start to the end of school, only she and the foals may begin a step whose destination lies within SCHOOL_GROUNDS of
## the schoolhouse: a visit to a friend who is in class there, a seat or picnic table in the yard, a walk to the
## schoolhouse. Such a step is let go, as one whose moment has passed; the rest of her day goes on.
const SCHOOL_GROUNDS := 20.0
const SCHOOL_HOURS := [7.3, 15.0]
func _keeps_out_of_school(id: String, actor: Node3D, card: Dictionary, step: Dictionary) -> bool:
	if str(step.handler) == "school" or id == "teacherlee": return false
	var hours := _card_hours()
	if hours < float(SCHOOL_HOURS[0]) or hours > float(SCHOOL_HOURS[1]) or not PLANNER.school_day(int(card.day)): return false
	if bool(_traits(id, actor).get("filly", false)): return false
	var school_at: Vector3 = ACTION.PLACES.resolve(get_tree(), "landmark:schoolhouse_01")
	if not school_at.is_finite(): return false
	var to := _step_point(id, step)
	if not to.is_finite() or Vector2(to.x - school_at.x, to.z - school_at.z).length() > SCHOOL_GROUNDS: return false
	print("[day] %s stays out of the schoolyard in class (%s)" % [id, str(step.handler)])
	return true

## A table target as a point, with or without its zone loaded (remembered from when it was).
func _place(id: String, target: String) -> Vector3:
	if target == "orchard_fence":
		var garden := get_tree().get_first_node_in_group("community_garden") if is_inside_tree() else null
		if garden == null or not garden.playable():return Vector3.INF
		return garden.stance(garden.boards[1])
	if target.begins_with("spot:"):
		var record := ACTION.SPOTS.resolve(population, id, target)
		return record.get("approach", Vector3.INF)
	if target == "home": return ESSENCE.home(population, id)
	if target.begins_with("station:"):
		# A mechanics station (world/mechanics/stations/stations.gd): its work point, loaded or not.
		var tree: SceneTree = get_tree() if is_inside_tree() else Engine.get_main_loop() as SceneTree
		var stations: Node = tree.get_first_node_in_group("mechanics_stations") if tree != null else null
		return stations.work_point(target.trim_prefix("station:")) if stations != null else Vector3.INF
	if target.begins_with("job:"):
		# A mechanics job (world/mechanics/jobs/jobs.gd): where its worker stands (work_job.gd).
		return WORK_JOB.job_point(get_tree() if is_inside_tree() else Engine.get_main_loop() as SceneTree, target)
	if SKY_DAY.mine(target): return SKY_DAY.point(target)
	var at := ACTION.PLACES.resolve(get_tree(), target)
	if at.is_finite():
		ESSENCE.remember(population, target, at)
		# her own open spot round it, the one her body would walk to (place_spread.gd: not on a stall's awning)
		return preload("res://world/life/day/place_spread.gd").point(get_tree(), id, target, at)
	return ESSENCE.known(population, target)

## She streamed in mid-step: her body picks the step up for the time that is left.
func _essence_to_body(id: String, card: Dictionary) -> void:
	var run: Dictionary = card.essence
	card.essence = {}
	_set_busy(id, false)
	if card.index >= card.steps.size(): return
	var left: float = float(run.left) if run.phase == "stay" else float(run.stay)
	var step: Dictionary = card.steps[card.index]
	step.minutes = maxf(1.0, left / (ACTION.new().duration(60.0) / 60.0))

## Her body streamed out mid-step: the essence carries on to the same place for the time left.
func _body_to_essence(id: String, card: Dictionary) -> void:
	var action: RefCounted = card.action
	var step: Dictionary = card.steps[card.index] if card.index < card.steps.size() else {}
	action.stop(card.ctx)
	_cancel_step_state(card.ctx)
	card.action = null
	card.ctx = {}
	var resident := ESSENCE.record(population, id)
	if step.is_empty() or resident.is_empty(): _set_busy(id, false); return
	var run := _essence_run(id, resident, step)
	if run.is_empty():
		card.index += 1
		_set_busy(id, false)
		return
	if str(action.get("_phase")) == "stay":
		run.phase = "stay"
		run.left = maxf(CHECK, float(run.stay) - float(action.seconds))
	card.essence = run
	_set_busy(id, true)

## The step her essence just finished: its handler's static offscreen(ctx) completes it without a
## body (use_station.gd: the station makes its output facts-only), when the handler has one.
func _offscreen(id: String, card: Dictionary) -> void:
	if card.index >= card.steps.size(): return
	var step: Dictionary = card.steps[card.index]
	var action: RefCounted = _handler(str(step.get("handler", "")))
	if action != null and action.has_method("offscreen"):
		action.call("offscreen", {"id": id, "step": step, "population": population, "tree": get_tree(), "day": int(card.day)})

## The step she is on was asked for by her model ([use]): a chat does not hold it, as with
## her model's own moves.
func _ai_step(card: Dictionary) -> bool:
	return card.index < card.steps.size() and bool(card.steps[card.index].get("ai", false))

## Whether inject_now could put a step in her card now: a resident with today's card, no town event
## holding her and, while loaded, her body free. `strict` (inject_now itself) also needs her
## navigator free or on a day step; the capability check (mechanics.gd) skips that, as the
## executor lets go of her own model moves before [use] dispatches.
func can_inject(id: String, strict := false) -> bool:
	if population == null or clock == null or (held.has(id) or ESSENCE.on_trip(population,id)) or not population.config.assignments.has(id): return false
	var card: Dictionary = cards.get(id, {})
	if card.is_empty() or int(card.get("day", -1)) != _day_key(): return false
	var live: Variant = population.live.get(id) if population.get("live") is Dictionary else null
	var actor: Variant = (live as Dictionary).get("actor") if live is Dictionary else null
	if not (is_instance_valid(actor) and actor is Node3D): return true
	if not _body_free(actor): return false
	var nav: Node = (actor as Node3D).get_node_or_null("Navigator")
	return not strict or nav == null or _free(actor, nav) or str(nav.command_owner) == "day:" + id

## [use: STATION] (world/mechanics/stations/stations.gd request_use): puts `step` first in her
## day card now, as a fixed step until an hour on (step.hours). A running step ends the way a
## foreign owner ends it. False when she has no card today, a town event holds her, or she is
## not a resident here, or her loaded body is not free (can_inject).
func inject_now(id: String, step: Dictionary) -> bool:
	if not can_inject(id, true): return false
	_starts.erase(id)
	var card: Dictionary = cards.get(id, {})
	var now := _card_hours()
	var entry := step.duplicate(true)
	for key: String in ["action", "handler", "target", "phrase", "item", "reason"]:
		if not entry.get(key) is String: entry[key] = ""
	entry.minutes = float(entry.get("minutes", 20.0)) if (entry.get("minutes") is float or entry.get("minutes") is int) else 20.0
	entry.start = now
	entry.until = now + clampf(float(entry.get("hours", 1.0)) if (entry.get("hours") is float or entry.get("hours") is int) else 1.0, 0.25, 4.0)
	entry.fixed = true
	entry.injected = true
	card["injected_any"] = true
	if card.get("action") != null:
		card.action.stop(card.ctx)
		_cancel_step_state(card.ctx)
		card.action = null
		card.index += 1
		_set_busy(id, false)
	elif not (card.get("essence", {}) as Dictionary).is_empty():
		card.essence = {}
		card.index += 1
		_set_busy(id, false)
	card.index = mini(int(card.index), card.steps.size())
	(card.steps as Array).insert(card.index, entry)
	card.sidetracked = false
	var actor: Variant = population.live.get(id, {}).get("actor")
	if actor is Node3D and is_instance_valid(actor): _publish(id, actor, card)
	return true

## The day card owns the walk, labour, production and interruption.
## Only its exact transient injection may be observed or cancelled.
func work_command(id:String,key:String)->Dictionary:
	var card:Dictionary=cards.get(id,{})
	if card.is_empty() or key.is_empty() or card.index>=card.steps.size():return {}
	var step:Dictionary=card.steps[card.index]
	return step if step.get("work_command")==key and step.get("injected",false) else {}


func cancel_work(id:String,key:String)->void:
	var card:Dictionary=cards.get(id,{})
	if card.is_empty() or key.is_empty():return
	for index in range(card.index,card.steps.size()):
		var step:Dictionary=card.steps[index]
		if step.get("work_command")!=key or not step.get("injected",false):continue
		if index==card.index:_end_card(id,card)
		card.steps.remove_at(index)
		var actor:Node3D=population.live.get(id,{}).get("actor") if is_instance_valid(population) else null
		if is_instance_valid(actor):_publish(id,actor,card)
		return


func _handler(name: String) -> RefCounted:
	var script := _handler_script(name)
	return script.new() if script != null else null

func _handler_script(name: String) -> Script:
	if not _handlers.has(name):
		var path := ACTION_DIR + name + ".gd"
		_handlers[name] = load(path) if ResourceLoader.exists(path) else null
	return _handlers[name]

## An action's script used to be read at the first step that needs it, in play: 29 ms in one physics step
## (24 December, Cantertown). The ones on today's cards are read while the loading cover is up, one a step.
## What is not read by then (a new action on a later day, one her model asks for) loads at its first use, as before.
## Rollback: WARM_ACTIONS = false.
const WARM_ACTIONS := true
var _to_warm: Array[String] = []

func _want_actions(card: Dictionary) -> void:
	for step: Dictionary in card.steps:
		var name := str(step.get("handler", ""))
		if name != "" and not _handlers.has(name) and not _loading_handlers.has(name) and name not in _to_warm: _to_warm.append(name)

func _warm_action() -> void:
	if get_parent().has_node("LoadingCover"): _handler_script(_to_warm.pop_back())
	else: _to_warm.clear()

func _request_handler_load(name: String) -> bool:
	if _handlers.has(name): return true
	if _loading_handlers.has(name): return false
	var path := ACTION_DIR + name + ".gd"
	if ResourceLoader.has_cached(path): return true
	if not ResourceLoader.exists(path):
		_handlers[name] = null
		return true
	if _loading_handlers.size() >= HANDLER_LOAD_LIMIT: return false
	if ResourceLoader.load_threaded_request(path, "Script") == OK:
		_loading_handlers[name] = path
		return false
	# A cold load rejected by ResourceLoader must not block a physics callback.
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return false
	if status != ResourceLoader.THREAD_LOAD_LOADED: _handlers[name] = null
	return true

func _poll_handler_loads() -> void:
	for name: String in _loading_handlers.keys():
		var path: String = _loading_handlers[name]
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_handlers[name] = ResourceLoader.load_threaded_get(path) as Script
		elif status == ResourceLoader.THREAD_LOAD_FAILED:
			ResourceLoader.load_threaded_get(path)
			_handlers[name] = null
		_loading_handlers.erase(name)

func _text(step: Dictionary) -> String:
	return PLANNER.describe(step, func(t): return ACTION.label(get_tree(), str(t)))

## A finished step goes into the story journal (world_context -> story_memory): she and the
## ponies within 15 m saw it, so it is something to talk about later.
func _remember(id: String, actor: Node3D, step: Dictionary) -> void:
	var context: Node = get_parent().get("world_context") if get_parent() != null else null
	if context == null or not is_instance_valid(actor): return
	var witnesses: Array = [id]
	for other: String in population.live:
		var body: Node3D = population.live[other].get("actor")
		if other != id and is_instance_valid(body) and body.is_inside_tree() and not body.is_queued_for_deletion() and body.global_position.distance_squared_to(actor.global_position) < 225.0:
			witnesses.append(other)
	var who := id.replace("_", " ").capitalize()
	context.record("day", "%s finished: %s." % [who, _text(step)], witnesses, [id])

## Her plan for talk: the whole day, and what she is on now / up to next.
func _publish(id: String, actor: Node3D, card: Dictionary) -> void:
	var lines := PackedStringArray()
	for i in card.steps.size():
		var step: Dictionary = card.steps[i]
		var mark := "done" if i < card.index else ("now" if i == card.index and card.action != null else "later")
		if i < card.index and str(step.get("handler")) in ["city_visit", "sky_work", "sky_visit"]:
			mark = "past plan"
		lines.append("%s (%s, around %s)" % [_text(step), mark, _clock(float(step.start))])
	actor.set_meta("day_plan", "; ".join(lines))
	card.shown_on = actor

static func _clock(h: float) -> String:
	var hh := int(floor(h)) % 24
	return "%d:%02d" % [hh, int((h - floor(h)) * 60.0)]

## Debug: one resident's card (playtest bridge).
func debug_resident(id: String) -> Dictionary:
	var card: Dictionary = cards.get(id, {})
	if card.is_empty(): return {}
	var steps: Array = []
	for step: Dictionary in card.steps: steps.append({"text": _text(step), "start": step.start, "until": step.until})
	var essence := {}
	if not card.essence.is_empty():
		essence = {"phase": card.essence.phase, "to": card.essence.to, "left": card.essence.left,
			"at": ESSENCE.position(ESSENCE.record(population, id))}
	return {"day": card.day, "index": card.index, "running": card.action != null, "essence": essence, "steps": steps}

func _exit_tree() -> void:
	_starts.clear()
	RIVER.shutdown()
	chats.clear()
