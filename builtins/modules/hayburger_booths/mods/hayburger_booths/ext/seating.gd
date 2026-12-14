extends "res://world/life/seating.gd"
## Hayburger Booths: how ponies use the new booth seats (ext/hayburger_interior.gd builds them).
## - She gets on at the bench's open end (seat meta "front_local", room coordinates): a deeper seat
##   on a long bench is reached by hopping onto the end seat and shuffling along, seat by seat, and
##   left the same way back (user 2026-12-02: no gliding 2 m in one hop).
## - Each bench offers only its deepest free seat that is reachable from the open end, so benches
##   fill from the wall inward and nobody climbs past a sitter.
## - Asked to sit while Anon sits in a booth ("sit with me": the action's 30 m search), she takes
##   the seat across the table from him (else the nearest one in his booth).
## - Booth seats are only offered to ponies already inside the restaurant: a pony walking past
##   outside never comes in just to sit down.
## - The restaurant's customers get the same seats through booth_seats().

const HB_ROOM := "hb_room"
const HB_HOP := 0.5             # seconds: floor to the end seat (as the game's own hop)
const HB_SHUFFLE := 0.32        # seconds per shuffle along the bench
const HB_SHUFFLE_BOB := 0.04    # metres her body lifts on each shuffle
const HB_ASKED := 25.0          # a search this wide is a request ("sit down"), not idle wandering
const HB_BACK_ROOM := 0.42      # metres further forward per unit of body_scale over 1
const HB_JOIN_RANGE := 25.0     # a pony following Anon this close joins him when he sits in a booth
const HB_REACH_SECONDS := 120.0 # time she has to reach a booth seat (the game allows 60 s for any seat)
const HB_SIT_FORWARD := 0.12    # metres she sits out from the SitSpot towards the table (her rump swings back)
const HB_RESUME_WAIT := 12.0    # seconds she gets to climb down before following again anyway

## Followers (user 2026-12-02: Rarity on a date followed Anon to the Hayburger, he sat in a long booth
## inside the front window, and her follow found a "close enough" spot on the street outside the
## glass and stopped there). When Anon sits down in a booth, each pony following him is asked to
## sit (her own "sit_on_seat" action, which takes the seat across from him); when he gets up, the
## ones still on our seats climb down and follow him again.
var _hb_anon_seat: Node3D = null
var _hb_joined: Array = []      # [{pony, executor, since}] seated by us while Anon sits
var _hb_tick := 0.0
var _hb_clock := 0.0


func _physics_process(delta: float) -> void:
	if not _users.is_empty(): _hb_keep_walking()
	super(delta)
	_hb_clock += delta
	_hb_tick += delta
	if _hb_tick < 0.5: return
	_hb_tick = 0.0
	var seat := _hb_player_seat()
	if seat != _hb_anon_seat:
		if seat != null and _hb_anon_seat == null: _hb_seat_followers(seat)
		elif seat == null: _hb_stand_followers(); _hb_came_over.clear()
		_hb_anon_seat = seat
	if seat != null: _hb_seat_callers(seat)
	_hb_resume_followers()
	_hb_door_help()


# ------------------------------------------------------------------ the front door
## Followers through the door (user 2026-12-03: Pinkie followed Anon to the Hayburger and "would stop
## outside and stand there"; carried in, she walked about fine). The follow's route finder finds no
## way through the doorway and settles for the nearest spot outside. While Anon is inside, a pony
## following him who stands still near the door outside for HB_DOOR_STILL seconds is sent to just
## inside the door (a plain walk there gets through where the follow does not); if that walk fails
## twice or takes over HB_DOOR_TIMEOUT, she walks through the doorway on a straight line, as if led
## by the hoof. Inside, she follows him again.
const HB_DOOR_OUT := Vector3(0.0, 0.0, 6.4)     # room coordinates: the street just outside the door
const HB_DOOR_NEAR := 10.0                     # metres from the door
const HB_DOOR_STILL := 2.0                     # seconds standing before she gets help
const HB_DOOR_TIMEOUT := 15.0
const HB_DOOR_PACE := 1.1                      # m/s on the straight walk through
var _hb_door := {}                             # pony id -> {pony, still, helping, since, tries}

func _hb_door_help() -> void:
	var room: Node3D = get_tree().get_first_node_in_group("hb_rooms")
	var game: Node = get_parent()
	var body: Variant = game.get("player") if game != null else null
	if room == null or not is_instance_valid(body) or not _hb_inside(room, (body as Node3D).global_position):
		_hb_door.clear(); return
	var outside := room.global_transform * HB_DOOR_OUT
	var inside := room.global_transform * HB_DOOR_INSIDE
	for pony: Node in get_tree().get_nodes_in_group("sim_ponies"):
		if not pony is Node3D: continue
		var p := pony as Node3D
		var key := p.get_instance_id()
		var state: Dictionary = _hb_door.get(key, {})
		var in_room := _hb_inside(room, p.global_position)
		if bool(state.get("helping", false)):
			if in_room:
				_hb_door.erase(key)
				var executor := _hb_executor(p)
				if executor != null: _hb_submit(executor, {"type": "follow", "target_id": "player", "formation": "right", "distance_m": 1.5}, {"player": body})
				print("[hayburger_booths] %s is in through the door: follows Anon again" % p.name)
				continue
			if bool(state.get("leading", false)): continue
			var nav: Node = p.get_node_or_null("Navigator")
			var stopped: bool = nav == null or not bool(nav.get("_has_target")) or nav.state in [nav.State.UNREACHABLE, nav.State.BLOCKED]
			if _hb_clock - float(state.since) > HB_DOOR_TIMEOUT or (stopped and int(state.tries) >= 2):
				_hb_lead_through(p, outside, inside, state)
			elif stopped:
				state.tries = int(state.tries) + 1
				nav.go_to(inside, 1)
			continue
		# Not helping yet: is she a follower standing outside by the door?
		if in_room or not bool(p.get_meta("active_follow", false)) or _users.has(key) or p.get("motion_paused") == true or p.get("_held") == true \
				or p.global_position.distance_to(outside) > HB_DOOR_NEAR or p.global_position.distance_to((body as Node3D).global_position) > HB_JOIN_RANGE:
			_hb_door.erase(key); continue
		var moving := (p as Object).get("velocity") is Vector3 and Vector2((p.get("velocity") as Vector3).x, (p.get("velocity") as Vector3).z).length() > 0.2
		state["pony"] = p
		state["still"] = 0.0 if moving else float(state.get("still", 0.0)) + 0.5
		_hb_door[key] = state
		if float(state.still) < HB_DOOR_STILL: continue
		var nav: Node = p.get_node_or_null("Navigator")
		if nav == null: continue
		state["helping"] = true
		state["since"] = _hb_clock
		state["tries"] = 0
		nav.go_to(inside, 1)
		print("[hayburger_booths] %s stopped outside the door while following Anon: walking her in" % p.name)


## Straight through the doorway: to the street spot in front of the door, then in.
func _hb_lead_through(p: Node3D, outside: Vector3, inside: Vector3, state: Dictionary) -> void:
	state["leading"] = true
	var nav: Node = p.get_node_or_null("Navigator")
	if nav != null: nav.stay()
	p.motion_paused = true
	var points: Array = [Vector3(outside.x, p.global_position.y, outside.z), inside]
	var tween := create_tween().bind_node(p)
	var from := p.global_position
	for to: Vector3 in points:
		var a := from
		var b := to
		var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
		if flat.length() < 0.05: continue
		var turn := Basis.looking_at(flat.normalized(), Vector3.UP).get_rotation_quaternion()
		tween.tween_method(func(t: float):
			p.global_position = a.lerp(b, t) + Vector3.UP * absf(sin(t * flat.length() * 6.0)) * 0.02
			p.global_basis = Basis(p.global_basis.get_rotation_quaternion().slerp(turn, minf(1.0, t * 4.0))), 0.0, 1.0, flat.length() / HB_DOOR_PACE)
		from = b
	tween.tween_callback(func():
		p.motion_paused = false
		if p.has_method("reset_motion"): p.reset_motion(Transform3D(p.global_basis, inside + Vector3.UP * 0.02))
		state["leading"] = false)
	print("[hayburger_booths] %s could not find the way in: led through the doorway" % p.name)


# ------------------------------------------------------------------ getting there
## Walks to our seats that drop out on the way (user 2026-12-02, Nurse Redheart: "heads for" then
## "gave up" on the same spot by the door, her route planner having found no way in at that moment
## and ended the walk where she stood; Hayburger customers give up the same way, "Search budget
## reached"). Instead of letting the seating service release her, she waits a second and walks
## again, up to HB_RETRIES times within HB_REACH_SECONDS. From outside the restaurant she walks to
## just inside the door first: two short routes are found where the long one through the door is not.
const HB_RETRIES := 12
const HB_RETRY_AFTER := 1.0                      # seconds
const HB_DOOR_INSIDE := Vector3(0.0, 0.0, 3.3)   # room coordinates: the aisle just inside the door
var _hb_waiting := {}                            # actor id -> {entry, at}

func _hb_keep_walking() -> void:
	var now := Time.get_ticks_msec()
	for key: Variant in _users.keys():
		var entry: Dictionary = _users[key]
		var seat: Variant = entry.get("seat")
		var actor: Variant = entry.get("actor")
		if str(entry.get("phase", "")) != "approach" or not is_instance_valid(seat) or not (seat as Node).has_meta(HB_ROOM) or not is_instance_valid(actor): continue
		var nav: Node = (actor as Node).get_node_or_null("Navigator")
		if nav == null or (bool(nav.get("_has_target")) and nav.state not in [nav.State.UNREACHABLE, nav.State.BLOCKED]): continue
		if _hb_near(actor as Node3D, entry.get("front", Vector3.INF)) or now > int(entry.until): continue
		if entry.has("owner") and str(nav.command_owner) != str(entry.owner): continue
		var tries := int(entry.get("hb_tries", 0))
		if tries >= HB_RETRIES: continue
		entry["hb_tries"] = tries + 1
		_users.erase(key)
		_hb_waiting[key] = {"entry": entry, "at": now + int(HB_RETRY_AFTER * 1000.0)}
		var what := "is inside the door at %s" if int(nav.state) == int(nav.State.ARRIVED) else "lost her way to the booth at %s"
		print(("[hayburger_booths] %s " + what + " (nav: %s %s), walking on (%d)") % [(actor as Node).name,
			(actor as Node3D).global_position.snappedf(0.1), str(nav.State.keys()[int(nav.state)]), str(nav.get("reason")), tries + 1])
	for key: Variant in _hb_waiting.keys():
		var wait: Dictionary = _hb_waiting[key]
		if now < int(wait.at): continue
		_hb_waiting.erase(key)
		var entry: Dictionary = wait.entry
		var seat: Variant = entry.get("seat")
		var actor: Variant = entry.get("actor")
		if not is_instance_valid(actor) or not is_instance_valid(seat) or not is_same((seat as Node).get_meta("occupant", null), actor):
			if is_instance_valid(actor): _users[key] = entry; _release(entry)
			continue
		_users[key] = entry
		_hb_walk(actor as Node3D, entry)


## Off to her seat's front; from outside the restaurant, to just inside the door first.
func _hb_walk(actor: Node3D, entry: Dictionary) -> void:
	var nav: Node = actor.get_node_or_null("Navigator")
	var seat: Node3D = entry.seat
	var room: Variant = seat.get_meta(HB_ROOM)
	var goal: Vector3 = entry.get("front", _hb_front(seat))
	if is_instance_valid(room) and not _hb_inside(room as Node3D, actor.global_position):
		goal = (room as Node3D).global_transform * HB_DOOR_INSIDE
	if nav != null: nav.go_to(goal, 1)


func _hb_near(actor: Node3D, front: Variant) -> bool:
	if not front is Vector3 or not (front as Vector3).is_finite(): return false
	var f: Vector3 = front
	var scale: float = actor.get("body_scale") if actor.get("body_scale") != null else 1.0
	return Vector2(actor.global_position.x - f.x, actor.global_position.z - f.z).length() < 0.6 * maxf(1.0, scale) and absf(actor.global_position.y - f.y) < 0.4


## A pony waiting to walk again is still on her way (her "sit down" action must not end).
func phase(actor: Node3D) -> String:
	if is_instance_valid(actor) and _hb_waiting.has(actor.get_instance_id()): return "approach"
	return super(actor)


# ------------------------------------------------------------------ coming over to him
## While Anon sits in a booth, a pony who walks up to him (her talk's "approach": user 2026-12-02,
## "here you can take the seat with me" became [approach] because the game keeps one movement per
## reply) sits down across from him once she is there. Once per pony per time he sits down.
const HB_CALLED_NEAR := 3.5     # metres from his seat
var _hb_came_over := {}         # pony instance id -> true

func _hb_seat_callers(seat: Node3D) -> void:
	for pony: Node in get_tree().get_nodes_in_group("sim_ponies"):
		if not pony is Node3D or _hb_came_over.has(pony.get_instance_id()): continue
		if (pony as Node3D).global_position.distance_to(seat.global_position) > HB_CALLED_NEAR: continue
		var nav: Node = pony.get_node_or_null("Navigator")
		if nav == null or not str(nav.get("command_owner")).ends_with("-approach"): continue
		if _users.has(pony.get_instance_id()) or _hb_waiting.has(pony.get_instance_id()): continue
		var executor := _hb_executor(pony as Node3D)
		if executor == null: continue
		_hb_came_over[pony.get_instance_id()] = true
		_hb_submit(executor, {"type": "sit_on_seat"}, {})
		print("[hayburger_booths] %s came over to Anon in his booth: sits with him" % pony.name)


## The booth seat Anon sits on, or null.
func _hb_player_seat() -> Node3D:
	var game: Node = get_parent()
	var body: Variant = game.get("player") if game != null else null
	if not is_instance_valid(body): return null
	var seat: Variant = (body as Object).get("seat")
	if is_instance_valid(seat) and (seat as Node).has_meta(HB_ROOM): return seat as Node3D
	return null


## The pony's action executor (the one her talk's actions go through), or null.
var _hb_coordinator: Node = null

func _hb_executor(pony: Node3D) -> Node:
	if not is_instance_valid(_hb_coordinator):
		_hb_coordinator = null
		for node: Node in get_tree().root.find_children("*", "Node", true, false):
			if node.get("executors") is Dictionary and node.has_method("register_actor"): _hb_coordinator = node; break
	if _hb_coordinator == null: return null
	for executor: Variant in (_hb_coordinator.get("executors") as Dictionary).values():
		if is_instance_valid(executor) and (executor as Node).get("actor") == pony and (executor as Node).has_method("submit"): return executor
	return null


## Her next action, numbered as her latest talk turn so her later replies are never refused.
func _hb_submit(executor: Node, action: Dictionary, targets: Dictionary) -> void:
	var turn: int = maxi(int(executor.get("_latest_turn")), 0)
	action["id"] = "hayburger_booths_%s_%d" % [action.type, Time.get_ticks_msec()]
	executor.call("submit", [action], targets, turn)


func _hb_seat_followers(seat: Node3D) -> void:
	for pony: Node in get_tree().get_nodes_in_group("sim_ponies"):
		if not pony is Node3D or not bool(pony.get_meta("active_follow", false)): continue
		if (pony as Node3D).global_position.distance_to(seat.global_position) > HB_JOIN_RANGE: continue
		var executor := _hb_executor(pony as Node3D)
		if executor == null: continue
		_hb_submit(executor, {"type": "sit_on_seat"}, {})
		_hb_joined.append({"pony": pony, "executor": executor, "since": -1.0})
		print("[hayburger_booths] %s was following Anon: sits with him" % pony.name)


## Anon got up: the ones we sat down climb off (then follow him again in _hb_resume_followers).
func _hb_stand_followers() -> void:
	for entry: Dictionary in _hb_joined:
		var pony: Variant = entry.pony
		if not is_instance_valid(pony): continue
		var on: Variant = seat_of_hb(pony as Node3D)
		if on == null: entry.since = -2.0; continue      # she is not on our seat (any more): leave her be
		(pony as Node3D).call("request_posture", "stand")
		entry.since = _hb_clock


func _hb_resume_followers() -> void:
	if _hb_joined.is_empty() or _hb_anon_seat != null: return
	var game: Node = get_parent()
	var body: Variant = game.get("player") if game != null else null
	for entry: Dictionary in _hb_joined.duplicate():
		var pony: Variant = entry.pony
		if not is_instance_valid(pony) or not is_instance_valid(entry.executor) or float(entry.since) == -2.0 or not is_instance_valid(body):
			_hb_joined.erase(entry); continue
		if float(entry.since) < 0.0: entry.since = _hb_clock   # Anon got up before she sat: follow at once
		var now := phase(pony as Node3D)
		if now in ["climbing", "sitting_down", "seated", "leaving"] and _hb_clock - float(entry.since) < HB_RESUME_WAIT: continue
		# Still on her way to the seat (he got up first): she stops going there.
		if now == "approach" and _users.has((pony as Node3D).get_instance_id()): _release(_users[(pony as Node3D).get_instance_id()])
		_hb_submit(entry.executor, {"type": "follow", "target_id": "player", "formation": "right", "distance_m": 1.5}, {"player": body})
		print("[hayburger_booths] %s follows Anon again" % (pony as Node).name)
		_hb_joined.erase(entry)


## The booth seat she is using (on her way, on it or getting off), or null.
func seat_of_hb(pony: Node3D) -> Variant:
	var entry: Dictionary = _users.get(pony.get_instance_id(), {})
	var seat: Variant = entry.get("seat")
	return seat if is_instance_valid(seat) and (seat as Node).has_meta(HB_ROOM) else null


func booth_seats(room: Node3D) -> Array:
	if is_instance_valid(room) and room.has_meta("hb_benches"): return _hb_offered(room, null)
	return super(room)


func free_seat_near(at: Vector3, radius: float, actor: Node3D = null) -> Node3D:
	var best: Node3D = null
	var best_d := radius
	for seat in seats:
		if not is_instance_valid(seat) or seat.has_meta(HB_ROOM) or not _free(seat, actor): continue
		var d := seat.global_position.distance_to(at)
		if d < best_d: best = seat; best_d = d
	if not is_inside_tree(): return best
	for room: Node in get_tree().get_nodes_in_group("hb_rooms"):
		if not room is Node3D or not room.has_meta("hb_benches"): continue
		# Asked to sit while Anon sits in a booth: the seat across from him, even from the street
		# (she was following him in: user 2026-12-02, Rarity on a date stopped outside the window).
		if radius >= HB_ASKED:
			var across := _hb_across(room as Node3D, actor)
			if across != null and across.global_position.distance_to(at) < radius: return across
		if not _hb_inside(room as Node3D, at): continue
		for seat: Node3D in _hb_offered(room as Node3D, actor):
			var d := seat.global_position.distance_to(at)
			if d < best_d: best = seat; best_d = d
	return best


## Our seats are got on at the bench's open end: that floor spot goes in as her "front" (both the
## game's and the Ponyville Overhaul's sit() use a given front for the walk and the way down).
## _front itself is not overridden: the overhaul changes its signature.
func sit(actor: Node3D, radius: float, seat: Node3D = null, rest: Dictionary = {}) -> bool:
	if seat == null and _ready_done and is_instance_valid(actor): seat = free_seat_near(actor.global_position, radius, actor)
	if seat == null or not seat.has_meta(HB_ROOM): return super(actor, radius, seat, rest)
	if not rest.has("front"):
		rest = rest.duplicate()
		rest["front"] = _hb_front(seat)
	var ok: bool = super(actor, radius, seat, rest)
	# Two minutes to get there, not the usual one: the Hayburger doorway is often busy with customers
	# (user 2026-12-02: Vinyl Scratch stood in it and Rarity waited outside).
	if ok and _users.has(actor.get_instance_id()): _users[actor.get_instance_id()]["until"] = Time.get_ticks_msec() + int(HB_REACH_SECONDS * 1000.0)
	# From the street: just inside the door first (_hb_walk), then on to the seat.
	if ok and _users.has(actor.get_instance_id()): _hb_walk(actor, _users[actor.get_instance_id()])
	print("[hayburger_booths] %s heads for %s %s from %s: %s" % [actor.name, seat.get_meta("hb_bench").get_meta("hb_booth").name, seat.name, actor.global_position.snappedf(0.1), ok])
	return ok


## Logs a pony who gives up on her way to one of our seats (time out or no route), for the player's log.
func _release(entry: Dictionary) -> void:
	var seat: Variant = entry.get("seat")
	var actor: Variant = entry.get("actor")
	if is_instance_valid(seat) and (seat as Node).has_meta(HB_ROOM) and str(entry.get("phase", "")) == "approach" and is_instance_valid(actor):
		var nav: Node = (actor as Node).get_node_or_null("Navigator")
		print("[hayburger_booths] %s gave up on her way to the booth at %s (nav: %s %s)" % [(actor as Node).name, (actor as Node3D).global_position.snappedf(0.1),
			str(nav.State.keys()[int(nav.state)]) if nav != null else "?", str(nav.get("reason")) if nav != null else ""])
	if is_instance_valid(seat) and (seat as Node).has_meta(HB_ROOM) and is_instance_valid(actor) and actor is PhysicsBody3D:
		var pedestal := _hb_pedestal(seat as Node3D)
		if pedestal != null: (actor as PhysicsBody3D).remove_collision_exception_with(pedestal)
	super(entry)


## The table post of the seat's booth. A sitting pony's body capsule reaches past the table's edge and
## caught on it (2026-12-02: pushed back into the backrest, or lifted onto it), so she may overlap it
## while on the bench, as she may the backrest.
func _hb_pedestal(seat: Node3D) -> PhysicsBody3D:
	var bench: Node = seat.get_parent()
	var booth: Variant = bench.get_meta("hb_booth") if bench != null and bench.has_meta("hb_booth") else null
	return (booth as Node).get_node_or_null("TablePedestal") as PhysicsBody3D if is_instance_valid(booth) else null


## The floor spot by the bench's open end, in the world.
func _hb_front(seat: Node3D) -> Vector3:
	var room: Variant = seat.get_meta(HB_ROOM)
	if not is_instance_valid(room): return seat.global_position
	return (room as Node3D).global_transform * (seat.get_meta("front_local") as Vector3)


## Per bench, the deepest free seat she can reach from the open end (nothing taken on the way).
func _hb_offered(room: Node3D, actor: Node3D) -> Array:
	var out: Array = []
	for bench: Variant in room.get_meta("hb_benches"):
		if not is_instance_valid(bench): continue
		var reach := _hb_reachable(bench as Node3D, actor)
		if reach.is_empty(): continue
		var seat: Node3D = reach.back()
		seat.set_meta("front", _hb_front(seat))     # the customers' _take_booth reads it
		out.append(seat)
	return out


## The bench's free seats from the open end inward, up to the first one taken.
func _hb_reachable(bench: Node3D, actor: Node3D) -> Array:
	var out: Array = []
	for seat: Variant in bench.get_meta("hb_seats", []):
		if not is_instance_valid(seat) or not _free(seat as Node3D, actor): break
		out.append(seat)
	return out


## Anon sits in this room's booth: the reachable seat on the other bench of his booth nearest the
## spot facing him; else the nearest reachable one on his own bench. null when he is not seated here.
func _hb_across(room: Node3D, actor: Node3D) -> Node3D:
	var his: Node3D = null
	for bench: Variant in room.get_meta("hb_benches"):
		if not is_instance_valid(bench): continue
		for seat: Variant in (bench as Node3D).get_meta("hb_seats", []):
			if not is_instance_valid(seat) or not (seat as Node3D).has_meta("occupant"): continue
			var who: Variant = (seat as Node3D).get_meta("occupant")
			if is_instance_valid(who) and who != actor and is_same((who as Object).get("seat"), seat): his = seat; break
		if his != null: break
	if his == null: return null
	var his_bench: Node3D = his.get_meta("hb_bench")
	var booth: Variant = his_bench.get_meta("hb_booth")
	var facing := his.global_position - his.global_basis.z * 1.0     # across the table from him
	var best: Node3D = null
	var best_d := INF
	for pass_bench: int in 2:
		for bench: Variant in room.get_meta("hb_benches"):
			if not is_instance_valid(bench) or (bench as Node3D).get_meta("hb_booth") != booth: continue
			if (pass_bench == 0) == (bench == his_bench): continue
			for seat: Node3D in _hb_reachable(bench as Node3D, actor):
				var d := seat.global_position.distance_to(facing if pass_bench == 0 else his.global_position)
				if d < best_d: best = seat; best_d = d
		if best != null: break
	if best != null: best.set_meta("front", _hb_front(best))
	return best


func _hb_inside(room: Node3D, at: Vector3) -> bool:
	var p := room.global_transform.affine_inverse() * at
	return absf(p.x) < 6.0 and absf(p.z) < 5.1 and p.y > -1.0 and p.y < 3.0


## The seat's way in along the bench (world), aisle end first; empty for the end seat.
func _hb_path(seat: Node3D) -> Array:
	var room: Variant = seat.get_meta(HB_ROOM)
	var out: Array = []
	if not is_instance_valid(room): return out
	for p: Variant in seat.get_meta("scoot_local", []):
		out.append((room as Node3D).global_transform * (p as Vector3) + Vector3.UP * 0.02)
	return out


func _hop_on(entry: Dictionary, actor: Node3D, seat: Node3D) -> void:
	if not seat.has_meta(HB_ROOM) or entry.has("couch"):
		super(entry, actor, seat)
		return
	entry.phase = "climbing"
	actor.set_meta("seated", true)
	actor.get_node("Navigator").stay()
	actor.motion_paused = true
	var rest: Transform3D = entry.get("rest", Transform3D(seat.global_basis.orthonormalized(), seat.global_position + Vector3.UP * 0.02))
	var scale: float = actor.get("body_scale") if actor.get("body_scale") != null else 1.0
	# The game's sitting pose swings her rump well behind where she stood (measured 2026-12-02, Berry
	# Punch: hips 0.44 m behind her origin, in the backrest; user's screenshots). On a booth bench she
	# stands further out on the seat, more so for a bigger pony.
	var forward := -seat.global_basis.orthonormalized().z * (HB_SIT_FORWARD * scale + maxf(0.0, scale - 1.0) * HB_BACK_ROOM)
	if not entry.has("rest"): rest.origin += forward
	for upper in seat.get_parent().find_children("SeatUpper", "StaticBody3D", false, false): actor.add_collision_exception_with(upper)
	var pedestal := _hb_pedestal(seat)
	if pedestal != null and actor is PhysicsBody3D: (actor as PhysicsBody3D).add_collision_exception_with(pedestal)
	var points: Array = []
	for p: Vector3 in _hb_path(seat): points.append(p + forward)
	points.append(rest.origin)
	var start := actor.global_position
	var start_rotation := actor.global_basis.get_rotation_quaternion()
	var facing := rest.basis.get_rotation_quaternion()
	var tween := create_tween().bind_node(actor)
	entry.tween = tween
	# Up onto the end seat, turning to face the table...
	var first: Vector3 = points[0]
	tween.tween_method(func(t: float):
		actor.global_position = start.lerp(first, t) + Vector3.UP * sin(PI * t) * 0.3 * scale
		actor.global_basis = Basis(start_rotation.slerp(facing, t)), 0.0, 1.0, HB_HOP)
	# ...then along the bench, one shuffle per seat.
	for i in range(1, points.size()):
		var from: Vector3 = points[i - 1]
		var to: Vector3 = points[i]
		tween.tween_method(func(t: float):
			actor.global_position = from.lerp(to, t) + Vector3.UP * sin(PI * t) * HB_SHUFFLE_BOB * scale, 0.0, 1.0, HB_SHUFFLE)
	tween.tween_callback(func():
		actor.motion_paused = false
		actor.reset_motion(rest)
		entry.tries = 0
		entry.phase = "sitting_down")


func _hop_off(entry: Dictionary, actor: Node3D, seat: Node3D) -> void:
	if not seat.has_meta(HB_ROOM) or entry.has("couch") or _hb_path(seat).is_empty():
		super(entry, actor, seat)
		return
	entry.phase = "leaving"
	actor.motion_paused = true
	var scale: float = actor.get("body_scale") if actor.get("body_scale") != null else 1.0
	var forward := -seat.global_basis.orthonormalized().z * (HB_SIT_FORWARD * scale + maxf(0.0, scale - 1.0) * HB_BACK_ROOM)
	var points: Array = []
	for p: Vector3 in _hb_path(seat): points.push_front(p + forward)   # as she came, the other way
	var start := actor.global_position
	var land: Vector3 = entry.get("front", _front(seat))
	var tween := create_tween().bind_node(actor)
	entry.tween = tween
	# Back along the bench to the open end...
	var from := start
	for p: Variant in points:
		var a := from
		var b: Vector3 = p
		tween.tween_method(func(t: float):
			actor.global_position = a.lerp(b, t) + Vector3.UP * sin(PI * t) * HB_SHUFFLE_BOB * scale, 0.0, 1.0, HB_SHUFFLE)
		from = b
	# ...and down to the floor.
	var last := from
	tween.tween_method(func(t: float):
		actor.global_position = last.lerp(land, t) + Vector3.UP * sin(PI * t) * 0.25 * scale, 0.0, 1.0, 0.45)
	tween.tween_callback(func():
		actor.motion_paused = false
		actor.reset_motion(Transform3D(actor.global_basis, land + Vector3.UP * 0.02))
		_release(entry))


# ------------------------------------------------------------------ test helpers (playtest bridge)
func _hb_pony(name: String) -> Node3D:
	var want := name.to_lower()
	for pony: Node in get_tree().get_nodes_in_group("sim_ponies"):
		var identity: Variant = pony.get("identity")
		var shown := str(identity.display_name) if identity != null and "display_name" in identity else str(pony.name)
		if shown.to_lower().contains(want) or str(pony.name).to_lower().contains(want): return pony as Node3D
	return null

func _hb_bench(i: int) -> Node3D:
	var room: Node = get_tree().get_first_node_in_group("hb_rooms")
	if room == null: return null
	var benches: Array = room.get_meta("hb_benches")
	return benches[i] if i >= 0 and i < benches.size() else null

## Every bench: its booth, seats (world position, front, occupant) in open-end order.
func hb_debug_info() -> Dictionary:
	var room: Node3D = get_tree().get_first_node_in_group("hb_rooms")
	if room == null: return {"error": "no booth room"}
	var out := {"room": room.global_position, "benches": []}
	for bench: Variant in room.get_meta("hb_benches"):
		var b := {"booth": str((bench as Node3D).get_meta("hb_booth").name), "bench": str((bench as Node3D).name), "seats": []}
		for seat: Variant in (bench as Node3D).get_meta("hb_seats"):
			var s := seat as Node3D
			var who: Variant = s.get_meta("occupant") if s.has_meta("occupant") else null
			b.seats.append({"at": s.global_position, "front": _hb_front(s), "facing": -s.global_basis.z,
				"who": str((who as Node).name) if is_instance_valid(who) else "", "scoot": (s.get_meta("scoot_local", []) as Array).size()})
		out.benches.append(b)
	return out

## Brings a pony into the room (a step in from the door) so she can be sent to a seat.
func hb_debug_bring(name: String, x: float, z: float) -> String:
	var local := Vector3(x, 0.05, z)
	var pony := _hb_pony(name)
	var room: Node3D = get_tree().get_first_node_in_group("hb_rooms")
	if pony == null or room == null: return "no pony/room"
	var nav: Node = pony.get_node_or_null("Navigator")
	if nav != null:
		nav.set("command_owner", "hb_test")
		nav.call("stay")
	pony.call("reset_motion", Transform3D(pony.global_basis, room.global_transform * local))
	return "%s at %s" % [pony.name, pony.global_position]

## Sends a pony to bench i, seat j (-1: the bench's offered seat).
func hb_debug_sit(name: String, i: int, j: int) -> String:
	var pony := _hb_pony(name)
	var bench := _hb_bench(i)
	if pony == null or bench == null: return "no pony/bench"
	var seat: Node3D = null
	if j < 0:
		var reach := _hb_reachable(bench, pony)
		seat = reach.back() if not reach.is_empty() else null
	else: seat = (bench.get_meta("hb_seats") as Array)[j]
	if seat == null: return "no seat"
	return "%s -> %s/%s: %s" % [pony.name, bench.name, seat.name, sit(pony, 0.0, seat, {"owner": "hb_test"})]

## As the "sit down" action does: the nearest seat in a 30 m search.
func hb_debug_ask(name: String) -> String:
	var pony := _hb_pony(name)
	if pony == null: return "no pony"
	var seat := free_seat_near(pony.global_position, 30.0, pony)
	var picked := "%s/%s/%s" % [seat.get_parent().get_meta("hb_booth").name, seat.get_parent().name, seat.name] if seat != null and seat.has_meta(HB_ROOM) else str(seat)
	return "%s picks %s: %s" % [pony.name, picked, sit(pony, 30.0, seat, {"owner": "hb_test"})]

func hb_debug_stand(name: String) -> String:
	var pony := _hb_pony(name)
	if pony == null: return "no pony"
	pony.call("request_posture", "stand")
	return "%s phase %s" % [pony.name, phase(pony)]

## Anon onto bench i seat j (stands him beside it first, as E would from the aisle).
func hb_debug_anon_sit(i: int, j: int) -> String:
	var bench := _hb_bench(i)
	var body: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	if body == null:
		var game: Node = get_parent()
		body = game.get("player") as Node3D
	if bench == null or body == null: return "no bench/player"
	var seat: Node3D = (bench.get_meta("hb_seats") as Array)[j]
	body.global_position = _hb_front(seat) + Vector3.UP * 0.1
	if "velocity" in body: body.velocity = Vector3.ZERO
	return "anon sit %s/%s: %s" % [bench.name, seat.name, body.call("sit_on", seat)]

## The pony follows Anon, as a date or "follow me" does (her action executor's follow).
func hb_debug_follow(name: String) -> String:
	var pony := _hb_pony(name)
	var body: Node3D = get_parent().get("player") as Node3D
	if pony == null or body == null: return "no pony/player"
	var executor := _hb_executor(pony)
	if executor == null: return "no executor for " + str(pony.name)
	_hb_submit(executor, {"type": "follow", "target_id": "player", "formation": "right", "distance_m": 1.5}, {"player": body})
	return "%s follows" % pony.name

## Anon gets up from his seat.
func hb_debug_anon_stand() -> String:
	var body: Node3D = get_parent().get("player") as Node3D
	if body == null: return "no player"
	body.call("stand_up")
	return "anon seat now %s" % str(body.get("seat"))

## The pony walks up to Anon, as her talk's [approach] does (id ends with "-approach" like a tag's).
func hb_debug_approach(name: String) -> String:
	var pony := _hb_pony(name)
	var body: Node3D = get_parent().get("player") as Node3D
	var executor := _hb_executor(pony) if pony != null else null
	if executor == null or body == null: return "no pony/executor/player"
	var turn: int = maxi(int(executor.get("_latest_turn")), 0)
	executor.call("submit", [{"id": "t%d-%d-approach" % [turn, Time.get_ticks_msec() % 1000], "type": "approach", "target_id": "player", "distance_m": 1.2}], {"player": body}, turn)
	return "%s approaches" % pony.name

## Where a seated pony's body really is compared with her seat (seat axes: x right, z back).
func hb_debug_pose(name: String) -> String:
	var pony := _hb_pony(name)
	if pony == null: return "no pony"
	var seat: Node3D = null
	for s: Node in get_tree().get_nodes_in_group("pony_seats"):
		if s.has_meta("occupant") and is_same(s.get_meta("occupant"), pony): seat = s as Node3D
	if seat == null: return "not on a seat"
	var inv := Transform3D(seat.global_basis.orthonormalized(), seat.global_position).affine_inverse()
	var out := "%s scale %s; origin in seat space %s; facing %s vs seat facing %s" % [pony.name, pony.get("body_scale"), (inv * pony.global_position).snappedf(0.01),
		(-pony.global_basis.z).normalized().snappedf(0.01), (-seat.global_basis.z).normalized().snappedf(0.01)]
	var skel := pony.find_children("*", "Skeleton3D", true, false)
	if not skel.is_empty():
		var sk := skel[0] as Skeleton3D
		for bone: String in ["pony_hips", "pony_pelvis", "pony_root", "pony_spine1", "pony_head", "pony_tail1"]:
			var i := sk.find_bone(bone)
			if i >= 0: out += "; %s %s" % [bone, (inv * (sk.global_transform * sk.get_bone_global_pose(i)).origin).snappedf(0.01)]
		if out.find("pony_hips") < 0: out += "; bones: " + ", ".join(Array(range(mini(sk.get_bone_count(), 12))).map(func(b): return sk.get_bone_name(b)))
	return out

## Test: the door helper's last resort on a pony standing outside (she is led in, then follows).
func hb_debug_lead(name: String) -> String:
	var pony := _hb_pony(name)
	var room: Node3D = get_tree().get_first_node_in_group("hb_rooms")
	if pony == null or room == null: return "no pony/room"
	var state := {"pony": pony, "helping": true, "since": _hb_clock, "tries": 2}
	_hb_door[pony.get_instance_id()] = state
	_hb_lead_through(pony, room.global_transform * HB_DOOR_OUT, room.global_transform * HB_DOOR_INSIDE, state)
	return "%s led" % pony.name
