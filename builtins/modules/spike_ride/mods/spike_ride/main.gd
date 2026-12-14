extends Node
## Spike Rides Along: Spike rides on Twilight's back.
## - Usually (user's design, 0.2.0): whenever his day leaves him free he goes to Twilight (within 15 m since 0.8.1) and climbs on;
##   they are a pair. His routine wins: a step of his day card (day_runner.gd) that is due or running makes him hop
##   down / not climb on; once it's done he goes back to her. Bedtime (night_rest.gd, shared with her; 0.8.0, no margins):
##   he doesn't climb on, but if he's riding he stays up while she heads home and hops off at the library door (the
##   indoors rule), unless she's still out BED_RIDE_H after bedtime. In the morning he's free as soon as he's awake.
##   Not while he is in a conversation (he'd walk out of it). Told to get down: he stays off for 4 real minutes.
##   Console "ride auto off" switches the habit off (per world).
## - Understanding (0.4.0): judge.gd asks the game's AI model what the latest lines mean (climb on / get down / send away /
##   let back / nothing) after Spike or Twilight answers; the ponies' own replies decide. Phrase lists only without AI.
## - Asked for: they agree he gets on (Twilight invites or agrees, or Spike agrees to Anon's idea). Within 8 m of each other.
## - Sent off (0.3.0, user's design): Anon (or Twilight) tells Spike to leave them to themselves ("Spike, give us some
##   time alone", "run along, Spike"): he hops down, heads home (golden_oak_library) until he's 25 m away, and won't climb
##   on or come back by habit until Twilight's outing with Anon (player_bonds plan) is over, or the next day if there was
##   none. Anon asking for a ride, Twilight inviting him, or console "ride back" lifts it.
## - If he isn't right beside her he walks over first (the navigator's follow stops 1.8 m off; he hops from 2.2 m).
## - Riding: his own day is paused the way the hot-air balloon pauses a passenger (his navigator stops under our command
##   owner, so the living world holds his routine; his action executors wait). He goes wherever Twilight's routine
##   takes her, seated on her rump (spike_ext.gd places him on her hips bone every physics frame).
## - Getting off: Anon or Twilight tells him to hop down, Spike says he's hopping down, Twilight lies down / sleeps /
##   flies / is picked up (held, carried; 0.9.1 also ends his sitting with her group) or thrown, Spike is picked up, or either of them leaves the world. He hops down beside her and
##   his routine carries on.
## - Her own animations (0.6.0, user: he jumps off rather than stay on through them): she sits or lies down (her posture
##   state), or her back stops being level for POSE_HOLD_S (rump down POSE_DROP_M, or back tilted POSE_TILT_DEG, as
##   when she bends down to drink): he hops off, and climbs back on by habit once she has stood normally POSE_SETTLE_S.
##   0.6.1: the fountain drink (Ponyville Overhaul's fountain_drinker.gd: a "FountainDrinkPose" modifier on her body
##   skeleton while she squares up, rears onto the rim and sips) and any activity body pose (pony_locomotion
##   activity_mouth_pose, e.g. Applejack's bucking) make him hop off at once.
## - Indoors (0.7.0, user): when Twilight is inside a house, or her walk is taking her into one (house_travel entering,
##   within ENTER_M of its door), he hops off and follows her in (phase "tagging": navigator follow under our owner, his
##   routine still paused as her +1). Back outside, he climbs on again. No riding indoors.
## - Her navigation (0.7.0, user: she sometimes took him for a pony in her way): while he rides, his navigator leaves
##   the "pony_navigators" group (peer_passage / follow-driver peer lists) and his avoidance agent is off; both restored.
## - Their prompts say he is riding (and other ponies close by see it). A save made mid-ride: he climbs back on after
##   loading if they are still together.
## - Her company (0.8.1, user): Twilight sitting (or lying) down with one or more other ponies in a group in the street
##   (the game's pony_social_groups or the living world's shared activities: both put "social_group" on each member):
##   he hops off (or walks over, within AUTO_M), sits beside her facing the group, and stays until she gets back up;
##   then, standing normally POSE_SETTLE_S, she gets him back on by habit. His routine still wins.
## Console: ride [on|off|seat].

const JUDGE := preload("res://mods/spike_ride/judge.gd")

const OWNER := "spike_ride"
const NAV_OWNER := "spike_ride"
const RIDER := "spike"
const MOUNT := "twilight_sparkle"
const HIPS := ["pony_hips", "mPelvis"]
## Seat on her rump, in her skeleton's rest space (body.glb: hips bone at (0, 0.586, 0.293), the top of her back is
## 0.645 high from 0.15 to 0.20 behind the middle, the model faces -Z). Spike's origin is his sitting bottom.
const SEAT := Vector3(0.0, 0.645, 0.19)
const TOGETHER_M := 8.0          ## both this close for a ride to start
const HOP_M := 2.2               ## close enough to hop straight up (a following pony stops 1.8 m away)
const WALK_GIVE_UP_S := 90.0
const AUTO_M := 50.0             ## he goes to her by himself from this far (0.10.1, user: 50 m; 0.9.0 15 m, before 60 m)
const TAG_M := 50.0              ## he keeps following her indoors from this far (0.10.1, user: 50 m; 0.9.0 15 m, before 60 m)
const GROUP_POSTURES := ["sit", "lie_down"]
const GROUP_CENTRE_M := 12.0      ## members this close to her count for where the group's middle is
const TOLD_OFF_S := 240.0        ## told to get down: no climbing back on by himself for this long (real seconds)
const RETRY_S := 20.0            ## after any other ending / failed try
const TOGETHER_CHANCE := 50       ## 0.11.0: % of days that are "out together" days (console "ride days <percent>")
const BED_RIDE_H := 1.0          ## 0.8.0: at bedtime he rides her home (off at the door); still out this long after: off
const NIGHT_REST := preload("res://world/life/night_rest.gd")
const HOME := "golden_oak_library"
const AWAY_M := 25.0             ## sent off: he walks home until this far from her
const LEAVE_GIVE_UP_S := 90.0
const RESUME_WAIT_S := 60.0      ## after loading a save mid-ride, how long to wait for them both
const SEEN_M := 20.0             ## other ponies this close are told about it
const TICK := 0.2
const POSE_DROP_M := 0.07        ## her rump this much lower than standing: she's in some animation
const POSE_TILT_DEG := 15.0      ## or her back tilted this much
const POSE_HOLD_S := 0.3         ## for this long (a stumble or a step doesn't count)
const POSE_SETTLE_S := 3.0       ## standing normally this long before he climbs back on
const POSE_RETRY_S := 4.0
const SPINE := ["pony_spine3", "pony_spine2", "mChest", "mTorso"]
const HOUSE_TRAVEL := preload("res://world/characters/navigation/house_travel.gd")
const ENTER_M := 12.0            ## her house trip counts as "going in" this close to the door

var game: Node
var phase := ""                  ## "", "walking" (going over to her), "riding", "leaving" (sent off), "tagging" (following her indoors),
                                 ## "joining" (going to sit with her and her company), "group" (sitting with them)
var _clock := 0.0
var _tick := 0.0
var judge: Node
var _walk_from := 0.0
var _resume_until := -INF
var _auto_after := 0.0           ## his habit waits until then
var _row: Dictionary = {}        ## Spike's navigator and executors as they were before the ride
var _skeletons: Dictionary = {}  ## instance id -> [Skeleton3D, bone]
var _odd_since := INF            ## her pose has been unusual since then
var _ok_since := -INF            ## her pose has been normal since then
var _pose_why := ""              ## why the last _blocked() said no, if it was her pose
var _told_until := 0.0           ## told to get down: no joining her group by himself either until then
var _group: Array = []           ## the others in the group he sat down with


func _ready() -> void:
	add_to_group("spike_ride_mod")
	add_to_group("pony_prompt_notes")
	judge = JUDGE.new(); judge.name = "Judge"; add_child(judge); judge.setup(self)
	Mods.world_ready.connect(_on_world_ready)
	Mods.world_closed.connect(_on_world_closed)
	if Mods.game != null: _on_world_ready(Mods.game)


func _state() -> Dictionary:
	return Mods.state(OWNER)


func _on_world_ready(world: Node) -> void:
	game = world
	phase = ""; _row = {}; _skeletons.clear(); _group = []; _told_until = 0.0
	judge.reset()
	if bool(_state().get("riding", false)): _resume_until = _clock + RESUME_WAIT_S


func _on_world_closed(_world: Variant = null) -> void:
	judge.reset()
	game = null; phase = ""; _row = {}; _skeletons.clear()


func _process(delta: float) -> void:
	_clock += delta
	_tick += delta
	if _tick < TICK: return
	_tick = 0.0
	tick()


## One pass (also called by the test).
func tick() -> void:
	if not is_instance_valid(game): return
	var spike := _actor(RIDER)
	var twilight := _actor(MOUNT)
	if twilight != null: _pose_check(twilight)   # keeps her pose timers running (how long odd / normal)
	if spike != null and phase in ["", "leaving"]: _unstick(spike)
	match phase:
		"joining", "group":
			_group_tick(spike, twilight)
		"walking", "tagging":
			if phase == "walking" and spike != null and twilight != null and _may_join(spike, twilight):
				_join_group(spike, twilight); return
			if spike == null or twilight == null or _blocked(spike, twilight) != "" or plans_call() != "":
				_release(); phase = ""; _auto_after = _clock + RETRY_S; return
			if her_house(twilight) != "":
				if phase == "walking": print("[spike_ride] following Twilight inside: ", her_house(twilight))
				phase = "tagging"; _walk_from = _clock
				if _flat(spike.global_position, twilight.global_position) > TAG_M:
					_release(); phase = ""; _auto_after = _clock + RETRY_S
				return
			if phase == "tagging": phase = "walking"; _walk_from = _clock
			if _flat(spike.global_position, twilight.global_position) <= HOP_M: _climb(spike, twilight, true)
			elif _clock - _walk_from > WALK_GIVE_UP_S:
				print("[spike_ride] Spike couldn't reach Twilight")
				_release(); phase = ""; _auto_after = _clock + RETRY_S * 3.0
		"leaving":
			if spike == null or twilight == null or _flat(spike.global_position, twilight.global_position) > AWAY_M \
					or _clock - _walk_from > LEAVE_GIVE_UP_S or _row.is_empty():
				_release(); phase = ""; return
			var nav: Node = _row.get("nav")
			var home: Vector3 = nav.call("command_location", HOME) if is_instance_valid(nav) and nav.has_method("command_location") else Vector3.INF
			if not home.is_finite() or _flat(spike.global_position, home) < 3.0: _release(); phase = ""
		"riding":
			if spike == null:   # he left the world with her (or alone): nothing to put down
				_row = {}; phase = ""; _set_riding(false); return
			if not bool(spike.call("sr_riding")):   # picked up or thrown (him, or her: spike_ext ends it at once)
				var ended := str(spike.get("sr_ended"))
				spike.set("sr_ended", "")
				_release(); phase = ""; _set_riding(false); _stand(spike)
				if her_taken(twilight) != "": _auto_after = maxf(_auto_after, _clock + RETRY_S)
				print("[spike_ride] the ride is over: ", ended if ended != "" else "Spike was picked up")
				return
			if twilight != null and her_taken(twilight) != "":
				get_off(her_taken(twilight)); _stand(spike); return
			if twilight != null and _may_join(spike, twilight, true):
				get_off("Twilight sat down with company", 0.0)
				_join_group(spike, twilight)
				return
			var why := _blocked(spike, twilight) if twilight != null else "Twilight is gone"
			if why != "" and why == _pose_why:
				get_off(why, POSE_RETRY_S); return
			var house := her_house(twilight) if twilight != null else ""
			if why == "" and house != "":
				get_off(house, 0.0)
				_tag(spike, twilight)
				return
			if why == "": why = plans_call()
			# bedtime: she heads home too, so he rides her there (off at the door, the indoors rule); only if she's
			# still out an hour on does he hop down and go to bed by himself
			if why == "Spike's bedtime" and bed_hours() < BED_RIDE_H: why = ""
			if why != "": get_off(why)
		"":
			if _clock < _resume_until and spike != null and twilight != null:
				if _blocked(spike, twilight) == "" and _flat(spike.global_position, twilight.global_position) < 4.0:
					_resume_until = -INF
					start(false)
			elif _clock >= _resume_until and _resume_until > -INF:
				_resume_until = -INF; _set_riding(false); _set_agreed(false)
			else:
				_set_agreed(false)   # back to his own day: the agreement is over
				_habit(spike, twilight)


## His habit: free, awake, near her, not talking -> off he goes to ride.
func _habit(spike: Node3D, twilight: Node3D) -> void:
	if spike != null and twilight != null and auto_on() and _may_join(spike, twilight):
		_join_group(spike, twilight); return
	if spike == null or twilight == null or not auto_on() or _clock < _auto_after or sent_off() != "": return
	if plans_call() != "" or _engaged(RIDER) or _blocked(spike, twilight) != "": return
	if _flat(spike.global_position, twilight.global_position) > AUTO_M: return
	var failed := start(true, AUTO_M)
	if failed == "": print("[spike_ride] Spike goes for a ride (his habit)")
	else: _auto_after = _clock + RETRY_S


func auto_on() -> bool:
	return bool(_state().get("auto", true))


## Sends him off: hops down, heads home, stays away until her outing with Anon is over (or tomorrow).
func send_off(by := "Anon") -> String:
	var spike := _actor(RIDER)
	var twilight := _actor(MOUNT)
	var plan := _outing()
	_state()["away"] = {"plan": plan, "day": _day_key(), "by": by}
	_state().erase("agreed")
	if Mods.has_method("save_changed"): Mods.save_changed()
	if phase == "riding": get_off("sent off by " + by, 0.0)
	elif phase in ["walking", "tagging"]: _release(); phase = ""
	elif phase in ["joining", "group"]: _leave_group("sent off by " + by)
	if phase == "" and spike != null and twilight != null and _flat(spike.global_position, twilight.global_position) < AWAY_M:
		_take(spike, false)
		var nav: Node = _row.get("nav")
		var home: Vector3 = nav.call("command_location", HOME) if is_instance_valid(nav) and nav.has_method("command_location") else Vector3.INF
		if home.is_finite() and _flat(home, twilight.global_position) > 10.0:
			nav.go_to(home)
			_walk_from = _clock
			phase = "leaving"
		else:
			_release()
	print("[spike_ride] Spike sent off by %s (%s)" % [by, ("until outing " + plan) if plan != "" else "for today"])
	return ""


## Why he keeps away from her back now ("" = he doesn't). Clears itself once the outing is over or the day turns.
func sent_off() -> String:
	var away: Variant = _state().get("away")
	if not away is Dictionary: return ""
	var plan := str((away as Dictionary).get("plan", ""))
	if int(away.get("day", -1)) != _day_key() or (plan != "" and _outing() != plan):
		_state().erase("away")
		if Mods.has_method("save_changed"): Mods.save_changed()
		return ""
	return ("until Twilight's outing with Anon is over" if plan != "" else "for the rest of today")


func lift_send_off() -> void:
	if _state().has("away"):
		_state().erase("away")
		if Mods.has_method("save_changed"): Mods.save_changed()
	if phase == "leaving": _release(); phase = ""


## Twilight's current outing with Anon (her player_bonds plan id; "" = none).
func _outing() -> String:
	var context: Variant = game.get("world_context") if is_instance_valid(game) else null
	var bonds: Variant = (context as Node).get("player_bonds") if context is Node and is_instance_valid(context) else null
	if not bonds is Node or not (bonds as Node).has_method("peek"): return ""
	var plan: Variant = (bonds.call("peek", MOUNT) as Dictionary).get("plan")
	return str((plan as Dictionary).get("id", "")) if plan is Dictionary and not (plan as Dictionary).is_empty() else ""


func _day_key() -> int:
	var clock: Node = get_node_or_null("/root/TimeOfDay")
	if clock == null: return 0
	return int(clock.get("day")) - (1 if float(clock.get("hours")) < 5.0 else 0)


## What his own day wants of him right now ("" = nothing: he's free to ride).
func routine_calls() -> String:
	var runner: Node = get_tree().get_first_node_in_group("day_runner") if is_inside_tree() else null
	var clock: Node = get_node_or_null("/root/TimeOfDay")
	if clock == null: return ""
	var hours := float(clock.get("hours"))
	var day := int(clock.get("day")) - (1 if hours < 5.0 else 0)
	var h := hours + (24.0 if hours < 5.0 else 0.0)
	if bed_hours() >= 0.0: return "Spike's bedtime"
	if runner == null: return ""
	var card: Variant = (runner.get("cards") as Dictionary).get(RIDER) if runner.get("cards") is Dictionary else null
	if not card is Dictionary or int((card as Dictionary).get("day", -1)) != day: return ""
	if (card as Dictionary).get("action") != null: return "Spike is busy with his day"
	var steps: Array = card.get("steps", [])
	var index := int(card.get("index", 0))
	if index < steps.size():
		var step: Dictionary = steps[index]
		if h >= float(step.get("start", INF)) and h <= float(step.get("until", -INF)):
			return "time for Spike's plan: %s" % str(step.get("phrase", step.get("action", "")))
	return ""


## 0.10.0 (user: Twilight offered to go to the market, they agreed he'd ride, and he hopped straight off for his own
## market errand). A ride agreed in talk (judged CLIMB_ON, or the console's "ride on") holds over his day plan, the way
## the game lets the player's or a command's claim on a pony end her step (day_runner: a running step ends when her
## navigator has another owner; one that can't start lapses when its hour passes). Bedtime still counts. The agreement
## lasts while he's with her (riding, walking over, tagging along indoors, sitting with her company) and ends once he's
## back to his own day, is told down or is sent off. Rides he starts by habit still give way to his plans.
func agreed() -> bool:
	return bool(_state().get("agreed", false))


func _set_agreed(on: bool) -> void:
	if on == agreed(): return
	if on: _state()["agreed"] = true
	else: _state().erase("agreed")
	if Mods.has_method("save_changed"): Mods.save_changed()


## What his day asks of him now, as the ride sees it: routine_calls(), minus his plans while the ride was agreed.
func plans_call() -> String:
	var why := routine_calls()
	if why != "" and why != "Spike's bedtime" and (agreed() or together_day()): return ""
	return why


## 0.11.0 (user: "have his schedule disabled if he is with Twilight. Maybe a dice roll at the start of every day to see
## if they're gonna be out together"). Each day (from 05:00, as _day_key) is rolled once: on a together day his own
## plans give way whenever he's with her (riding, walking over to her, tagging along, sitting with her company), as an
## agreed ride does; the game's day_runner lets the step lapse. Bedtime still counts. On other days his plans come
## first, as before. The roll is seeded by a per-world number and the day, so a reload gives the same answer;
## "ride today together|apart" settles today by hand.
func together_day() -> bool:
	var day := _day_key()
	var forced: Variant = _state().get("today")
	if forced is Dictionary and int((forced as Dictionary).get("day", -1)) == day: return bool(forced.get("together", false))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:%d" % [_salt(), day])
	return rng.randi_range(1, 100) <= together_chance()


func together_chance() -> int:
	return clampi(int(_state().get("together_chance", TOGETHER_CHANCE)), 0, 100)


func _salt() -> int:
	if not _state().has("salt"):
		_state()["salt"] = randi()
		if Mods.has_method("save_changed"): Mods.save_changed()
	return int(_state().get("salt"))


## Hours since his bedtime began (they share it with Twilight: one household), or -1 while it's his day.
## No margins (0.8.0, user): he rides her home and hops off at the library door; mornings, he's up when he wakes.
func bed_hours() -> float:
	var clock: Node = get_node_or_null("/root/TimeOfDay")
	if clock == null: return -1.0
	var hours := float(clock.get("hours"))
	var day := int(clock.get("day")) - (1 if hours < 5.0 else 0)
	var h := hours + (24.0 if hours < 5.0 else 0.0)
	var times: Vector2 = NIGHT_REST.bedtime(RIDER, day)
	var bed := times.x + (24.0 if times.x < 12.0 else 0.0)
	var wake: float = NIGHT_REST.bedtime(RIDER, day - 1).y
	if h >= bed: return h - bed
	if h < wake: return 99.0
	return -1.0


func _engaged(id: String) -> bool:
	var director := _director()
	return director != null and director.has_method("engaged") and bool(director.call("engaged", id))


# --- On and off ---------------------------------------------------------------------------------------------------

## Starts the ride (hop = false: straight onto her back). Returns "" or why not.
func start(hop := true, reach := TOGETHER_M) -> String:
	if phase == "leaving": _release(); phase = ""
	if phase != "": return "already " + phase
	var spike := _actor(RIDER)
	var twilight := _actor(MOUNT)
	if spike == null: return "Spike isn't here"
	if twilight == null: return "Twilight isn't here"
	if not spike.has_method("sr_start"): return "Spike's body has no riding (the mod's Spike extension didn't load)"
	var why := _blocked(spike, twilight)
	if why != "": return why
	var apart := _flat(spike.global_position, twilight.global_position)
	if apart > reach: return "they are %.0f m apart" % apart
	if her_house(twilight) != "":   # no riding indoors: he goes in with her
		_tag(spike, twilight)
		return ""
	if apart <= HOP_M or not hop:
		_climb(spike, twilight, hop)
	else:
		_take(spike, false)
		var nav: Node = _row.get("nav")
		if is_instance_valid(nav): nav.follow(twilight)
		_walk_from = _clock
		phase = "walking"
	return ""


## Off her back (or not on it yet), he follows her indoors.
func _tag(spike: Node3D, twilight: Node3D) -> void:
	_take(spike, false)
	var nav: Node = _row.get("nav")
	if is_instance_valid(nav): nav.follow(twilight)
	_walk_from = _clock
	phase = "tagging"
	print("[spike_ride] Spike goes inside with Twilight: ", her_house(twilight))


## Twilight inside a house, or on her way through its door: why (with the house), or "".
func her_house(twilight: Node3D) -> String:
	if not is_instance_valid(twilight) or not twilight.is_inside_tree(): return ""
	var inside: Node3D = HOUSE_TRAVEL.house_at(twilight.get_tree(), twilight.global_position)
	if inside != null: return "Twilight is inside %s" % _house_name(inside)
	var nav := twilight.get_node_or_null("Navigator")
	var travel: Variant = nav.get("house_travel") if nav != null else null
	if travel is Object and (travel as Object).has_method("active") and bool(travel.call("active")) and travel.get("entering") == true:
		var home: Variant = travel.get("home")
		if home is Node3D and is_instance_valid(home):
			var door: Vector3 = home.call("outside") if (home as Node3D).has_method("outside") else (home as Node3D).global_position
			if not door.is_finite() or _flat(twilight.global_position, door) < ENTER_M:
				return "Twilight is going into %s" % _house_name(home)
	return ""


static func _house_name(house: Node3D) -> String:
	var id: Variant = house.call("place_id") if house.has_method("place_id") else ""
	var name := str(id) if str(id) != "" else str(house.get_parent().name if house.get_parent() != null else house.name)
	return name.replace("_01", "").replace("_", " ")


func _climb(spike: Node3D, twilight: Node3D, hop: bool) -> void:
	if _row.is_empty(): _take(spike, true)
	else: _freeze()
	spike.call("sr_start", twilight, seat_of.bind(twilight), hop)
	phase = "riding"
	_set_riding(true)
	print("[spike_ride] Spike climbed onto Twilight's back")


## Ends the ride: he hops down beside her.
func get_off(why := "", stay_off := RETRY_S) -> String:
	_auto_after = maxf(_auto_after, _clock + stay_off)
	if phase in ["walking", "tagging"]:
		_release(); phase = ""; return ""
	if phase != "riding": return "Spike isn't riding"
	var spike := _actor(RIDER)
	var twilight := _actor(MOUNT)
	if spike != null and bool(spike.call("sr_riding")):
		spike.call("sr_stop", _landing(spike, twilight), twilight != null)
	_release()
	phase = ""
	_set_riding(false)
	print("[spike_ride] Spike got down: ", why)
	return ""


func _set_riding(on: bool) -> void:
	if on: _state()["riding"] = true
	else: _state().erase("riding")
	if Mods.has_method("save_changed"): Mods.save_changed()


## Why the ride can't go on (or start) now: "" = fine.
func _blocked(spike: Node3D, twilight: Node3D) -> String:
	_pose_why = ""
	if twilight.get("sleeping") == true: return "Twilight is asleep"
	if twilight.has_method("posture_status"):
		var p: Dictionary = twilight.posture_status()
		if str(p.get("kind", "")) == "lie_down" or str(p.get("requested", "")) == "lie_down": return "Twilight is lying down"
	var pose := _pose_check(twilight)
	if pose != "":
		_pose_why = pose
		return pose
	var flight: Variant = twilight.get("flight")
	if flight is RefCounted and (flight as RefCounted).has_method("active") and bool(flight.active()): return "Twilight is flying"
	var taken := her_taken(twilight)
	if taken != "": return taken
	var water: Variant = twilight.get("water_escape")
	if water is RefCounted and water.get("active") == true: return "Twilight is in the water"
	if twilight.has_meta("balloon_passenger"): return "Twilight is in the balloon"
	if spike.get("sleeping") == true and phase != "riding": return "Spike is asleep"
	if spike.get("_held") == true: return "Spike is being held"
	if spike.has_meta("balloon_passenger"): return "Spike is in the balloon"
	return ""


## Her own animations: sitting (posture), or her back out of its standing shape. While he rides, a pose change has to
## last POSE_HOLD_S; before he climbs on, she must have stood normally for POSE_SETTLE_S.
func _pose_check(twilight: Node3D) -> String:
	var why := her_pose(twilight)
	if why == "":
		_odd_since = INF
		if _ok_since == INF: _ok_since = _clock
	else:
		_ok_since = INF
		if _odd_since == INF: _odd_since = _clock
	if phase == "riding":
		var gradual := why in ["Twilight is crouching down", "Twilight is bending down"]
		if (why != "" and not gradual) or (why != "" and _clock - _odd_since >= POSE_HOLD_S): return why
		return ""
	if why != "": return why
	if _clock - _ok_since < POSE_SETTLE_S: return "Twilight is just getting up"
	return ""


## Why her body isn't in a plain standing (or walking) shape, or "".
func her_pose(twilight: Node3D) -> String:
	if twilight.has_method("posture_status"):
		var p: Dictionary = twilight.posture_status()
		if "sit" in [str(p.get("kind", "")), str(p.get("requested", ""))]: return "Twilight is sitting down"
	var body_sk: Variant = twilight.get("skeleton")
	if body_sk is Skeleton3D and is_instance_valid(body_sk) and (body_sk as Node).get_node_or_null("FountainDrinkPose") != null:
		return "Twilight is drinking at the fountain"
	var activity: Variant = twilight.get("activity_mouth_pose")
	if activity is Object and is_instance_valid(activity) and (activity as Object).has_method("active") and bool(activity.call("active")):
		return "Twilight is busy with something (an activity pose)"
	var shape := pose_numbers(twilight)
	if shape.x > POSE_DROP_M: return "Twilight is crouching down"
	if shape.y > POSE_TILT_DEG: return "Twilight is bending down"
	return ""


## (how far her rump is below standing in m, how far her back is tilted in degrees), from her skeleton's rest pose.
func pose_numbers(twilight: Node3D) -> Vector2:
	var found := _hips(twilight)
	if found.is_empty(): return Vector2.ZERO
	var sk: Skeleton3D = found[0]
	var hips: int = found[1]
	var rest: Transform3D = sk.get_bone_global_rest(hips)
	var pose: Transform3D = sk.get_bone_global_pose(hips)
	var out := Vector2((rest.origin.y - pose.origin.y) * sk.global_basis.get_scale().y, 0.0)
	for name: String in SPINE:
		var spine := sk.find_bone(name)
		if spine < 0: continue
		var was := sk.get_bone_global_rest(spine).origin - rest.origin
		var now := sk.get_bone_global_pose(spine).origin - pose.origin
		if was.length() > 0.01 and now.length() > 0.01: out.y = rad_to_deg(was.angle_to(now))
		break
	return out


## Where he lands: beside her (right, left, then behind), the first spot no wall is in the way of.
func _landing(spike: Node3D, twilight: Node3D) -> Vector3:
	if twilight == null: return Vector3(spike.global_position.x, spike.global_position.y - SEAT.y, spike.global_position.z)
	var basis := Basis(Vector3.UP, twilight.global_rotation.y)
	var foot := twilight.global_position
	var from := spike.global_position + Vector3.UP * 0.3
	var space: PhysicsDirectSpaceState3D = spike.get_world_3d().direct_space_state if spike.is_inside_tree() else null
	for side: Vector3 in [Vector3(0.6, 0, 0.1), Vector3(-0.6, 0, 0.1), Vector3(0, 0, 1.0)]:
		var spot := foot + basis * side
		if space == null: return spot
		var query := PhysicsRayQueryParameters3D.create(from, spot + Vector3.UP * 0.3, 1, [spike.get_rid(), twilight.get_rid()])
		if space.intersect_ray(query).is_empty(): return _grounded(space, spot, [spike.get_rid(), twilight.get_rid()])
	return _grounded(space, foot + basis * Vector3(0.6, 0, 0.1), [spike.get_rid(), twilight.get_rid()]) if space != null else foot + basis * Vector3(0.6, 0, 0.1)


## The ground under `spot` (0.9.1: she may be up in Anon's hands), else spot.
static func _grounded(space: PhysicsDirectSpaceState3D, spot: Vector3, skip: Array) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 0.3, spot + Vector3.DOWN * 4.0, 1, skip)
	var hit := space.intersect_ray(query)
	return hit.position if not hit.is_empty() else spot


# --- His day, paused (as the balloon does for a passenger) ----------------------------------------------------------

func _take(spike: Node3D, freeze: bool) -> void:
	var nav: Node = spike.get_node_or_null("Navigator")
	_row = {"actor": spike, "nav": nav, "executors": []}
	if is_instance_valid(nav):
		_row.merge({"processing": nav.is_physics_processing(), "owner": str(nav.command_owner), "wander": bool(nav.wander_enabled), "follow": nav.get("_follow_target")})
		nav.stay()
		nav.command_owner = NAV_OWNER
		nav.wander_enabled = false
	if freeze: _freeze()


func _freeze() -> void:
	var nav: Node = _row.get("nav")
	if is_instance_valid(nav):
		nav.stay()
		nav.set_physics_process(false)
		# on her back he is no pony in anyone's way: out of the peer lists, no avoidance disc
		if nav.is_in_group("pony_navigators") and not _row.has("peer"):
			_row["peer"] = true
			nav.remove_from_group("pony_navigators")
			_invalidate_peers()
		var agent: Variant = nav.get("agent")
		if agent is NavigationAgent3D and is_instance_valid(agent) and not _row.has("avoid"):
			_row["avoid"] = (agent as NavigationAgent3D).avoidance_enabled
			(agent as NavigationAgent3D).avoidance_enabled = false
	var director := _director()
	var actions: Node = director.get("actions") as Node if director != null else null
	if actions != null and (_row.executors as Array).is_empty():
		for executor: Node in (actions.get("executors") as Dictionary).values():
			if is_instance_valid(executor) and executor.get("actor") == _row.actor:
				_row.executors.append({"node": executor, "processing": executor.is_physics_processing()})
				executor.set_physics_process(false)


func _release() -> void:
	if _row.is_empty(): return
	var nav: Node = _row.get("nav")
	if is_instance_valid(nav):
		if str(nav.command_owner) == NAV_OWNER:
			nav.stay()
			nav.command_owner = str(_row.get("owner", "")) if str(_row.get("owner", "")) != NAV_OWNER else ""
			nav.wander_enabled = bool(_row.get("wander", true))
			var follow: Variant = _row.get("follow")
			if is_instance_valid(follow) and follow != _actor(MOUNT): nav.follow(follow)
		nav.set_physics_process(bool(_row.get("processing", true)))
		if bool(_row.get("peer", false)) and not nav.is_in_group("pony_navigators"):
			nav.add_to_group("pony_navigators")
			_invalidate_peers()
		var agent: Variant = nav.get("agent")
		if _row.has("avoid") and agent is NavigationAgent3D and is_instance_valid(agent):
			(agent as NavigationAgent3D).avoidance_enabled = bool(_row.avoid)
	for executor: Dictionary in _row.executors:
		if is_instance_valid(executor.node): (executor.node as Node).set_physics_process(bool(executor.processing))
	_row = {}


func _invalidate_peers() -> void:
	if is_inside_tree(): get_tree().call_group("native_follow_drivers", "_invalidate_peers")


# --- The seat -----------------------------------------------------------------------------------------------------

## Her seat in world space: SEAT carried by her hips bone (so he bobs and leans with her), facing her heading.
func seat_of(twilight: Node3D) -> Transform3D:
	if not is_instance_valid(twilight): return Transform3D(Basis(), Vector3.INF)
	var heading := Basis(Vector3.UP, twilight.global_rotation.y)
	var seat := SEAT + _nudge()
	var pos := Vector3.INF
	var found := _hips(twilight)
	if not found.is_empty():
		var sk: Skeleton3D = found[0]
		var bone: int = found[1]
		var local: Vector3 = sk.get_bone_global_pose(bone) * (sk.get_bone_global_rest(bone).affine_inverse() * seat)
		pos = sk.global_transform * local
		if not pos.is_finite() or pos.distance_to(twilight.global_position) > 2.0: pos = Vector3.INF
	if not pos.is_finite(): pos = twilight.global_position + heading * seat
	return Transform3D(heading, pos)


func _hips(twilight: Node3D) -> Array:
	var key := twilight.get_instance_id()
	var known: Variant = _skeletons.get(key)
	if known is Array and is_instance_valid((known as Array)[0]) and (known[0] as Node).is_inside_tree(): return known
	_skeletons.erase(key)
	for sk: Node in twilight.find_children("*", "Skeleton3D", true, false):
		for name: String in HIPS:
			var bone := (sk as Skeleton3D).find_bone(name)
			if bone >= 0:
				_skeletons[key] = [sk, bone]
				return _skeletons[key]
	return []


## The player's seat adjustment (console "ride seat"), in her rest space: up, back (cm).
func _nudge() -> Vector3:
	var n: Variant = _state().get("seat")
	if n is Array and (n as Array).size() == 2: return Vector3(0.0, float(n[0]) / 100.0, float(n[1]) / 100.0)
	return Vector3.ZERO


# --- What was said --------------------------------------------------------------------------------------------------

## Every line actually spoken (director_ext.gd): judge.gd decides what it means.
func heard(speaker: String, _listener: String, text: String, audience: Array) -> void:
	if is_instance_valid(game): judge.add(speaker, text, audience)


## judge.gd's verdict on the latest lines.
func judged(verdict: String, by := "Anon") -> void:
	match verdict:
		"CLIMB_ON":
			if phase in ["", "leaving"]:
				lift_send_off()
				_auto_after = 0.0
				_set_agreed(true)
				_try_start("they agreed")
				if phase == "": _set_agreed(false)   # couldn't start: nothing to hold
		"GET_DOWN":
			if phase in ["riding", "walking", "tagging"]: get_off("asked to get down", TOLD_OFF_S)
			_told_until = _clock + TOLD_OFF_S
			_set_agreed(false)
		"SEND_AWAY":
			send_off(by)
		"LET_BACK":
			if sent_off() != "": lift_send_off(); _auto_after = 0.0


## How things stand, for the judge's question.
func situation() -> String:
	var parts := PackedStringArray()
	match phase:
		"riding": parts.append("Spike is sitting on Twilight's back.")
		"walking": parts.append("Spike is walking over to climb onto Twilight's back.")
		"joining", "group": parts.append("Twilight has sat down with %s; Spike hopped off and is sitting with them until she gets up." % _names(_group))
		_: parts.append("Spike is not on Twilight's back.")
	var away := sent_off()
	if away != "": parts.append("He was sent away to leave Anon and Twilight to themselves %s." % away)
	if _outing() != "": parts.append("Twilight and Anon are on an outing together.")
	return " ".join(parts)


## Spike or Twilight within this distance of Anon.
func near_anon(metres: float) -> bool:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null: return false
	for id: String in [RIDER, MOUNT]:
		var actor := _actor(id)
		if actor != null and camera.global_position.distance_to(actor.global_position) < metres: return true
	return false


func _try_start(why: String) -> void:
	var failed := start(true)
	if failed == "": print("[spike_ride] ", why)
	else: print("[spike_ride] no ride (%s): %s" % [why, failed])


# --- What they know -----------------------------------------------------------------------------------------------

## The game asks every turn (pony_prompt_notes).
func prompt_note(id: String) -> String:
	if not is_instance_valid(game): return ""
	if phase == "riding":
		if together_day() and not agreed():
			if id == RIDER: return "RIDING: You are sitting on Twilight Sparkle's back, on her rump, riding along wherever she goes. Today is one of your days out together, so your own plans can wait. You hop down at bedtime, or whenever you say you're hopping down."
			if id == MOUNT: return "RIDING: Spike is sitting on your back, riding along wherever you go. Today is one of your days out together, so his own errands wait. He hops down at bedtime, or when you or he says so."
		if agreed():
			if id == RIDER: return "RIDING: You are sitting on Twilight Sparkle's back, on her rump, riding along wherever she goes; you agreed to come along, so your own plans for the day can wait. You hop down at bedtime, or whenever you say you're hopping down."
			if id == MOUNT: return "RIDING: Spike is sitting on your back, riding along wherever you go; he agreed to come along, so his own errands wait. He hops down at bedtime, or when you or he says so."
		if id == RIDER: return "RIDING: You are sitting on Twilight Sparkle's back, on her rump, riding along wherever she goes. It's how you two usually get around together; you hop down when your own plans for the day need you somewhere, at bedtime, or whenever you say you're hopping down."
		if id == MOUNT: return "RIDING: Spike is sitting on your back, riding along wherever you go, as he usually does. He hops down when his own plans need him, at bedtime, or when you or he says so."
		var spike := _actor(RIDER)
		var other := _actor(id)
		if spike != null and other != null and other.global_position.distance_to(spike.global_position) < SEEN_M:
			return "You can see Spike riding on Twilight Sparkle's back."
		return ""
	if phase == "walking" and id == RIDER: return "You are on your way over to climb onto Twilight Sparkle's back for a ride."
	if phase in ["joining", "group"]:
		if id == RIDER: return "SITTING WITH TWILIGHT: Twilight Sparkle sat down with %s, so you hopped off her back and sat down with them. You'll climb back on when she gets up." % _names(_group)
		if id == MOUNT: return "Spike hopped off your back and is sitting with you and %s; he'll climb back on when you get up." % _names(_group)
	if phase == "tagging":
		if id == RIDER: return "TAGGING ALONG: you hopped off Twilight Sparkle's back to go indoors with her (no riding inside); you follow her about and climb back on once you're both outside."
		if id == MOUNT: return "Spike hopped off your back to come indoors with you; he's tagging along."
	var away := sent_off()
	if away != "":
		var who := str((_state().get("away") as Dictionary).get("by", "Anon"))
		if id == RIDER: return "GIVING THEM SPACE: %s asked you to leave Twilight and Anon to themselves. Don't climb on Twilight's back or tag along with them %s." % [who, away]
		if id == MOUNT: return "Spike has left you and Anon to yourselves %s." % away
	if phase == "" and id in [RIDER, MOUNT]:
		var spike := _actor(RIDER)
		var twilight := _actor(MOUNT)
		if spike != null and twilight != null and _flat(spike.global_position, twilight.global_position) < TOGETHER_M:
			return "Spike often rides along on Twilight's back; whether he climbs up right now is up to the two of you." if id == MOUNT \
				else "You often ride along on Twilight's back; whether you climb up right now is up to the two of you."
	return ""


# --- Console ------------------------------------------------------------------------------------------------------

func debug(action: String, rest: String) -> String:
	match action:
		"on":
			_set_agreed(true)
			var failed := start(true)
			if phase == "": _set_agreed(false)
			return "Spike is climbing onto Twilight's back." if failed == "" else "Can't: " + failed
		"off":
			_told_until = _clock + TOLD_OFF_S
			_set_agreed(false)
			if phase in ["joining", "group"]:
				_leave_group("console"); return "Spike gets up and leaves Twilight's company."
			var failed := get_off("console", TOLD_OFF_S)
			return "Spike hops down." if failed == "" else "Can't: " + failed
		"judge":
			if rest in ["ai", "words"]: judge.set("use_ai", rest == "ai")
			return "Spike Rides Along understands talk with %s." % ("the AI model" if bool(judge.get("use_ai")) else "its phrase lists")
		"away":
			send_off("console"); return "Spike leaves them to themselves (%s)." % sent_off()
		"back":
			lift_send_off(); return "Spike may ride with Twilight again."
		"auto":
			if rest in ["on", "off"]:
				_state()["auto"] = rest == "on"
				if Mods.has_method("save_changed"): Mods.save_changed()
				if rest == "on": _auto_after = 0.0
			return "Spike rides with Twilight by habit: %s." % ("on" if auto_on() else "off")
		"days":
			if rest.is_valid_int():
				_state()["together_chance"] = clampi(int(rest), 0, 100)
				if Mods.has_method("save_changed"): Mods.save_changed()
			return "Days out together: %d%% of days. Today: %s." % [together_chance(), "together" if together_day() else "apart (his own plans first)"]
		"today":
			if rest in ["together", "apart"]:
				_state()["today"] = {"day": _day_key(), "together": rest == "together"}
				if Mods.has_method("save_changed"): Mods.save_changed()
				_auto_after = 0.0
			return "Today Spike and Twilight are %s." % ("out together: his plans wait while he's with her" if together_day() else "apart: his own plans come first")
		"seat":
			if rest == "reset":
				_state().erase("seat"); return "Seat back to the default."
			var parts := rest.split(" ", false)
			if parts.size() == 2 and parts[0].is_valid_float() and parts[1].is_valid_float():
				_state()["seat"] = [clampf(float(parts[0]), -30.0, 30.0), clampf(float(parts[1]), -40.0, 40.0)]
				if Mods.has_method("save_changed"): Mods.save_changed()
			var n := _nudge()
			return "Seat: %+.1f cm up, %+.1f cm back (from %s)." % [n.y * 100.0, n.z * 100.0, SEAT]
		_:
			var spike := _actor(RIDER)
			var twilight := _actor(MOUNT)
			var lines := PackedStringArray(["Spike Rides Along: " + (phase if phase != "" else "not riding")])
			lines.append("Spike: %s, Twilight: %s" % ["here" if spike != null else "not here", "here" if twilight != null else "not here"])
			if spike != null and twilight != null:
				lines.append("Apart: %.1f m. %s" % [_flat(spike.global_position, twilight.global_position), _blocked(spike, twilight)])
				lines.append("Hips bone: %s" % ("found" if not _hips(twilight).is_empty() else "not found (using her position)"))
			var her := _actor(MOUNT)
			if her != null:
				var shape := pose_numbers(her)
				lines.append("Twilight's pose: rump %.0f cm below standing, back tilted %.0f deg (he hops off past %.0f cm / %.0f deg)%s" % [shape.x * 100.0, shape.y, POSE_DROP_M * 100.0, POSE_TILT_DEG, (": " + her_pose(her)) if her_pose(her) != "" else ""])
			var j: Dictionary = judge.get("last")
			var why: String = JUDGE.not_ready_reason()
			var how := "the AI model"
			if why != "": how = "phrase lists (%s)" % why
			elif not bool(judge.get("use_ai")): how = "phrase lists (switched to words)"
			lines.append("Understanding: %s. Last judgment: %s" % [how, ("%s by %s" % [j.verdict, j.how]) if not j.is_empty() else "none yet"])
			var routine := routine_calls()
			lines.append("Habit: %s. His day: %s.%s" % ["on" if auto_on() else "off", routine if routine != "" else "free", " This ride was agreed: his plans wait." if agreed() else ""])
			lines.append("Today: %s (%d%% of days are)." % ["out together, his plans wait while he's with her" if together_day() else "apart, his own plans come first", together_chance()])
			var away := sent_off()
			if away != "": lines.append("Sent off " + away + ".")
			if _clock < _auto_after: lines.append("Waits %.0f s more before climbing back on by himself." % (_auto_after - _clock))
			return "\n".join(lines)


# --- Her company (0.8.1) ----------------------------------------------------------------------------------------

## 0.9.1: Twilight picked up (held in Anon's hands or arms, carried) or thrown: "" if neither. Her posture can still
## read "sitting" while she's held, so this comes before every sitting check (user: Spike stayed sitting on the ground).
static func her_taken(twilight: Node) -> String:
	if twilight == null: return ""
	if twilight.get("_held") == true or (twilight.has_method("is_held") and bool(twilight.call("is_held"))): return "Twilight is being held"
	var carry: Variant = twilight.get("carry")
	if carry is Object and is_instance_valid(carry) and (carry as Object).get("active") == true: return "Twilight is being held"
	var thrown: Variant = twilight.get("thrown")
	if thrown is RefCounted and (thrown as RefCounted).has_method("active") and bool(thrown.active()): return "Twilight was thrown"
	return ""


## Twilight sitting or lying down with one or more other ponies in one of the game's groups: their ids, else [].
## pony_social_groups.gd (_publish) and living_world_runtime.gd (shared activities) both set "social_group"
## {id, members, leader, state, intention} on every member.
func her_group(twilight: Node3D) -> Array:
	if twilight == null or not twilight.has_meta("social_group") or not twilight.has_method("posture_status"): return []
	var group: Variant = twilight.get_meta("social_group")
	if not group is Dictionary: return []
	var others: Array = []
	for id: Variant in (group as Dictionary).get("members", []):
		if not str(id) in [RIDER, MOUNT] and not str(id) in others: others.append(str(id))
	if others.is_empty() or not her_seated(twilight) or her_taken(twilight) != "": return []
	return others


## Twilight sitting or lying down (or on her way down).
static func her_seated(twilight: Node3D) -> bool:
	if twilight == null or not twilight.has_method("posture_status"): return false
	var p: Dictionary = twilight.posture_status()
	return str(p.get("requested", "")) in GROUP_POSTURES or (str(p.get("requested", "")) == "" and str(p.get("kind", "")) in GROUP_POSTURES)


## Whether he goes (or hops off) to sit with her company now. `riding`: he's on her back already.
func _may_join(spike: Node3D, twilight: Node3D, riding := false) -> bool:
	if her_group(twilight).is_empty() or her_house(twilight) != "" or plans_call() != "" or sent_off() != "": return false
	if riding: return true
	if _clock < _told_until or _engaged(RIDER) or _flat(spike.global_position, twilight.global_position) > AUTO_M: return false
	if spike.get("sleeping") == true or spike.get("_held") == true or spike.has_meta("balloon_passenger"): return false
	return not spike.has_method("sr_busy") or not bool(spike.call("sr_busy"))


func _join_group(spike: Node3D, twilight: Node3D) -> void:
	_group = her_group(twilight)
	if _row.is_empty(): _take(spike, false)
	var nav: Node = _row.get("nav")
	if is_instance_valid(nav): nav.follow(twilight)
	_walk_from = _clock
	phase = "joining"
	print("[spike_ride] Spike goes to sit with Twilight and ", _names(_group))


func _group_tick(spike: Node3D, twilight: Node3D) -> void:
	if spike == null or twilight == null: _leave_group("one of them is gone"); return
	var taken := her_taken(twilight)
	if taken != "": _leave_group(taken); return
	if not her_seated(twilight): _leave_group("Twilight got up"); return
	var why := plans_call()
	if why == "" and spike.get("_held") == true: why = "Spike is being held"
	if why == "" and _flat(spike.global_position, twilight.global_position) > AUTO_M: why = "too far from Twilight"
	if why != "": _leave_group(why); return
	if spike.has_method("sr_busy") and bool(spike.call("sr_busy")): return   # still hopping down
	var now := her_group(twilight)
	if not now.is_empty(): _group = now
	var nav: Node = _row.get("nav")
	var centre := group_centre(twilight, _group)
	if phase == "joining":
		if _flat(spike.global_position, twilight.global_position) <= HOP_M:
			if is_instance_valid(nav):
				nav.stay()
				nav.set("face_point", centre)
			if spike.has_method("request_posture"): spike.call("request_posture", "sit")
			phase = "group"
			print("[spike_ride] Spike sat down with Twilight and ", _names(_group))
		elif _clock - _walk_from > WALK_GIVE_UP_S:
			_leave_group("couldn't reach Twilight's group")
			_auto_after = _clock + RETRY_S * 3.0
		return
	if is_instance_valid(nav): nav.set("face_point", centre)
	if spike.has_method("posture_status") and spike.has_method("request_posture"):
		if str((spike.call("posture_status") as Dictionary).get("requested", "")) != "sit": spike.call("request_posture", "sit")


## 0.9.1 safety net: not riding or hopping, yet something of the ride is still on him (his collision off, his
## navigator still ours or switched off, out of the peer lists): put it back. "leaving" keeps our nav owner.
func _unstick(spike: Node3D) -> void:
	if spike.has_method("sr_busy") and bool(spike.call("sr_busy")): return
	if spike.has_method("sr_unstick") and bool(spike.call("sr_unstick")): print("[spike_ride] safety net: Spike's collision back on")
	if phase == "leaving": return
	if not _row.is_empty():
		_release(); print("[spike_ride] safety net: Spike's day given back")
		return
	var nav: Node = spike.get_node_or_null("Navigator")
	if is_instance_valid(nav) and str(nav.get("command_owner")) == NAV_OWNER:
		nav.set("command_owner", ""); nav.set("wander_enabled", true); nav.set_physics_process(true)
		print("[spike_ride] safety net: Spike's navigator given back")


## Back on his feet if anything left him sitting (his own posture; the ride's "sit" clip ends with the ride).
func _stand(spike: Node3D) -> void:
	if spike == null or not spike.has_method("posture_status") or not spike.has_method("request_posture"): return
	var p: Dictionary = spike.call("posture_status")
	if str(p.get("requested", "")) in GROUP_POSTURES or str(p.get("kind", "")) in GROUP_POSTURES: spike.call("request_posture", "stand")


## Gets up, and his day is his own again (his habit climbs back on once she has stood normally a moment).
func _leave_group(why: String) -> void:
	var spike: Node3D = _row.get("actor") as Node3D if is_instance_valid(_row.get("actor")) else _actor(RIDER)
	var nav: Node = _row.get("nav")
	if is_instance_valid(nav): nav.set("face_point", Vector3.INF)
	if spike != null and spike.has_method("request_posture"): spike.call("request_posture", "stand")
	_release()
	phase = ""
	_group = []
	print("[spike_ride] Spike leaves Twilight's company: ", why)


## The middle of Twilight's group (her and the members near her).
func group_centre(twilight: Node3D, others: Array) -> Vector3:
	var sum := twilight.global_position
	var count := 1
	for id: String in others:
		var actor := _actor(id)
		if actor != null and _flat(actor.global_position, twilight.global_position) < GROUP_CENTRE_M:
			sum += actor.global_position; count += 1
	return sum / count if count > 1 else Vector3.INF


func _names(ids: Array) -> String:
	var names := PackedStringArray()
	for id: String in ids: names.append(id.replace("_", " ").capitalize())
	if names.is_empty(): return "company"
	if names.size() == 1: return names[0]
	return ", ".join(names.slice(0, names.size() - 1)) + " and " + names[names.size() - 1]


# --- Lookups ------------------------------------------------------------------------------------------------------

func _director() -> Node:
	return game.get("director") if is_instance_valid(game) else null


func _actor(id: String) -> Node3D:
	var director := _director()
	if director != null:
		var entry: Variant = (director.get("characters") as Dictionary).get(id)
		var node: Variant = (entry as Dictionary).get("node") if entry is Dictionary else null
		if is_instance_valid(node) and (node as Node).is_inside_tree(): return node as Node3D
	var population: Variant = game.get("population") if is_instance_valid(game) else null
	if population is Node and is_instance_valid(population):
		var row: Variant = (population.get("live") as Dictionary).get(id)
		var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
		if is_instance_valid(actor) and (actor as Node).is_inside_tree(): return actor as Node3D
	return null


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
