extends "res://world/life/day/day_action.gd"
## A visit is one ordinary DayRunner lease. The long approach, ramp and
## last few steps are separate destinations because the closed street gate
## is a real collider. Crossing relies on the same sensor as the player.
const CITY := preload("res://world/cantertown/city_day.gd")
const MARKET := preload("res://world/mechanics/market/market.gd")
const MAX_STALL := 8.0
const MAX_PENDING := 35.0
## Her turn at a busy door.
const MAX_QUEUE := 90.0
## Where she stops after a visit (metres outward, metres to the side): never on the spot
## in front of the door, which the next visitor has to reach.
const ASIDE := [Vector2(1.2,2.3),Vector2(1.2,-2.3),Vector2(2.6,1.7),Vector2(2.6,-1.7),Vector2(0,2.7),Vector2(0,-2.7),Vector2(3.6,0)]
## Start loading the room this far from its street marker.
const ANNOUNCE := 34.0
const DOORSTEP := 3.4
## Beside the usual place, in the room's own directions.
const BESIDE := [Vector3(.95,0,0),Vector3(-.95,0,0),Vector3(0,0,.95),Vector3(.95,0,.95),Vector3(-.95,0,.95),Vector3(0,0,1.7)]
const FOOD := preload("res://world/food/food_catalog.gd")
const MOUTH := preload("res://world/life/day/pony_snack.gd")
var _holder: Node3D
var _rim := Vector3.ZERO
var _cup := false
var _bite := 0
var key := ""
var venue: Node3D
var rooms: RefCounted
var gate: Node3D
var rack: Node3D
var desk: Node3D
var working := false
var position := Vector3.INF
var street := Vector3.INF
var inside := Vector3.INF
var post := Vector3.INF
var phase := ""
var goal := Vector3.INF
var from := Vector3.INF
var _last := .0
var _retries := 0
var _stuck := Vector3.INF
var _until := .0
var _leaving := false
var _at_desk := false
var _wander := false
var _completed := false
var _attended := false
var purchase := {}

func start(ctx: Dictionary) -> bool:
	if not str(ctx.step.target).begins_with(CITY.PREFIX) or not str(ctx.nav.reserved_by).is_empty(): return false
	key = str(ctx.step.target).trim_prefix(CITY.PREFIX)
	if not CITY.DESKS.has(key) and not CITY.INDOORS.has(key): return false
	working = ctx.step.action == "city_shift"
	if working and not CITY.due(ctx.id, ctx.day, key): return false
	if ctx.step.action == "city_snack" and not key in CITY.EATERIES: return false
	if ctx.step.action not in ["city_visit","city_shift","city_snack"]: return false
	var population: Node = ctx.population
	var region: String = population.residence_region(ctx.id) if population.has_method("residence_region") else str(population.config.assignments.get(ctx.id, ""))
	if region != CITY.REGION or ctx.runner._day_key() != ctx.day: return false
	var town: Node3D = ctx.tree.get_first_node_in_group("civic_buildings")
	if not is_instance_valid(town) or town.get("venues") == null: return false
	rooms = town.venues
	var room: Dictionary = rooms.entries.get(key,{})
	if room.is_empty() or room.doors.is_empty() or not room.doors[0].automatic: return false
	venue = room.place.node
	gate = room.doors[0]
	inside = rooms.arrival(key)
	street = PLACES.resolve(ctx.tree, ctx.step.target)
	if not street.is_finite() or not inside.is_finite() or not is_instance_valid(venue): return false
	var feet: Vector2
	if CITY.INDOORS.has(key):
		var choices: Array = CITY.INDOORS[key]
		feet = choices[posmod(hash("%s:%s" % [ctx.id,ctx.day]), choices.size())]
	else:
		feet = CITY.DESKS[key][3 if working else 2]
	post = venue.to_global(Vector3(feet.x, room.at.y, feet.y))
	if not rooms.contains(key,post) or not rooms.contains(key,inside): return false
	_wander = ctx.nav.wander_enabled
	claim(ctx)
	if ctx.nav.command_owner != "day:" + str(ctx.id): return false
	position = ctx.actor.global_position
	if bool(ctx.step.get("city_paid", false)):
		_completed = true
		_leave(ctx)
	elif rooms.contains(key,position):
		rooms.expect(key,ctx.id)
		_claim_spot(ctx)
		_go(ctx,"counter",post)
	elif _on_ramp(position):
		rooms.expect(key,ctx.id)
		_claim_spot(ctx)
		rooms.entries[key].guests.crossing[ctx.id] = true
		_go(ctx,"counter",post)
	else:
		_go(ctx,"street",street)
	return true

func _on_ramp(at: Vector3) -> bool:
	var local := gate.to_local(at)
	var base := gate.to_local(street)
	return absf(local.x) < .75 and local.z >= -.31 and local.z <= base.z-.7 and absf(local.y) < 2.4

## Two ponies never share one place. The usual places of the room come first, then a
## step to the side of them. Room for a body there is tested on the real furniture.
func _claim_spot(ctx: Dictionary) -> bool:
	var taken: Dictionary = rooms.entries[key].guests.places
	taken.erase(ctx.id)
	var usual: Array[Vector3] = [post]
	if CITY.INDOORS.has(key):
		for feet: Vector2 in CITY.INDOORS[key]: usual.append(venue.to_global(Vector3(feet.x,rooms.entries[key].at.y,feet.y)))
	for at: Vector3 in usual:
		if _open_floor(ctx,at,taken): return _take_spot(ctx,at,taken)
	if working: return false
	for at: Vector3 in usual:
		for step: Vector3 in BESIDE:
			var spot := at + venue.global_basis.orthonormalized()*step
			if rooms.contains(key,spot) and _open_floor(ctx,spot,taken) and _body_fits(at,spot): return _take_spot(ctx,spot,taken)
	return false

func _take_spot(ctx: Dictionary, at: Vector3, taken: Dictionary) -> bool:
	post = at
	taken[ctx.id] = at
	return true

func _open_floor(ctx: Dictionary, at: Vector3, taken: Dictionary) -> bool:
	for id: String in taken:
		if at.distance_squared_to(taken[id]) < .8*.8: return false
	# The attendant's side of the counter stays hers all day.
	if not working and CITY.DESKS.has(key) and CITY.DESKS[key].size() > 3:
		var desk_feet: Vector2 = CITY.DESKS[key][3]
		if at.distance_to(venue.to_global(Vector3(desk_feet.x,rooms.entries[key].at.y,desk_feet.y))) < .9: return false
	for id: String in ctx.population.live:
		var other: Node3D = ctx.population.live[id].get("actor") as Node3D
		if is_instance_valid(other) and other != ctx.actor and other.is_inside_tree() and other.global_position.distance_squared_to(at) < .72*.72: return false
	return true

func _body_fits(from: Vector3, at: Vector3) -> bool:
	var space := venue.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(from+Vector3.UP*.55,at+Vector3.UP*.55,1)
	if not space.intersect_ray(ray).is_empty(): return false
	var body := PhysicsShapeQueryParameters3D.new()
	var form := CapsuleShape3D.new()
	form.radius = .33
	form.height = 1.0
	body.shape = form
	body.transform = Transform3D(Basis.IDENTITY,at+Vector3.UP*.78)
	body.collision_mask = 1
	return space.intersect_shape(body,1).is_empty()

func _go(ctx: Dictionary, stage: String, target: Vector3) -> void:
	phase = stage
	goal = target
	_last = seconds
	from = position
	_retries = 0
	_stuck = Vector3.INF
	_send(ctx)

func _send(ctx: Dictionary) -> void:
	ctx.nav.face_point = Vector3.INF
	ctx.nav.go_to(goal, ctx.nav.Gait.TROT if goal.distance_squared_to(position) > 81. else ctx.nav.Gait.WALK, false)

func _near() -> bool:
	var range_m := .98 if phase == "street" else .57
	return position.distance_squared_to(goal) <= range_m * range_m

func _stand(ctx: Dictionary) -> void:
	ctx.nav.stay()
	phase = "stay"
	_until = seconds + duration(ctx.step.minutes)
	_last = seconds
	_completed = ctx.step.action != "city_snack"

func _mount() -> bool:
	if not CITY.DESKS.has(key) or not rooms.open.has(key): return false
	var market: Node = MARKET.of(venue.get_tree())
	if not is_instance_valid(market): return false
	var id: String = CITY.DESKS[key][0]
	rack = market._live_display(id)
	if not is_instance_valid(rack) or rack.is_queued_for_deletion() or not rack.is_inside_tree(): return false
	if rack.get_parent() != rooms.open[key].art or rack.display_id != id or not rack.has_meta("shop_counter"): return false
	desk = rack.get_meta("shop_counter")
	return is_instance_valid(desk) and desk.is_inside_tree() and desk.get_parent() == rack and desk.primary == id

func _counter_open() -> bool:
	return is_instance_valid(rack) and is_instance_valid(desk) and rack.is_inside_tree() \
		and rooms.open.has(key) and rack.get_parent() == rooms.open[key].art and not rack.is_queued_for_deletion() \
		and desk.get_parent() == rack and rack.display_id == CITY.DESKS[key][0]

func _stop_shift(ctx: Dictionary) -> void:
	if _at_desk and is_instance_valid(desk): desk.sign_out(ctx.actor)
	_at_desk = false

func _leave(ctx: Dictionary) -> void:
	_clear_serving()
	_stop_shift(ctx)
	_leaving = true
	if rooms.contains(key,position) and not rooms.entries[key].guests.cross(ctx.id,false):
		ctx.nav.stay()
		phase = "let in"
		_last = seconds
		return
	_go(ctx,"outside",street)

func _view(ctx: Dictionary) -> void:
	if _at_desk:
		ctx.nav.face_point = desk.facing()
	elif _counter_open():
		ctx.nav.face_point = rack.global_position
	else:
		ctx.nav.face_point = venue.to_global(Vector3(signf(venue.to_local(position).x)*3.,venue.to_local(position).y+.51,-3.6))

## Show the serving identified by the receipt. Never replace another
## holder or shrink the crockery along with the food.
func _raise_serving(actor: Node3D) -> void:
	if purchase.is_empty() or actor.has_node("PonyCarry") or actor.has_node("PonySnack"): return
	var item: String = purchase.item
	var food := FOOD.definition(item)
	if not food.get("consume", false): return
	_holder = MOUTH.hold(actor, FOOD.scene(item), Transform3D.IDENTITY)
	if not is_instance_valid(_holder): return
	var visual: Node3D = _holder._visual
	if not is_instance_valid(visual) or not visual.prepare():
		_clear_serving()
		return
	_cup = bool(food.get("drink", false))
	_rim = visual.mouth_local()
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(-34. if _cup else -8.))
	_holder.offset = Transform3D(tilt,Vector3(0.,-.014,-.056)-tilt*_rim)
	_holder.glide_from(Transform3D(Basis.IDENTITY,Vector3(.05,-.21,-.13)-_rim),.44)

func _finish_serving() -> bool:
	if not is_instance_valid(_holder) or _holder.is_queued_for_deletion():return true
	var time := seconds - _last
	var visual: Node3D = _holder._visual
	if not is_instance_valid(visual):return true
	if time > 1.0 and _bite < 1:
		_bite = 1
		if not _cup:visual.set_bite_stage(1)
	if time > 2.0 and _bite < 2:
		_bite = 2
		if _cup:visual.show_empty()
		else:visual.set_bite_stage(2)
	if time > 3.0 and _bite < 3:
		_bite = 3
		if not _cup:visual.show_empty()
		_holder.glide_to(Transform3D(Basis.IDENTITY,Vector3(.05,-.21,-.13)-_rim),.4)
	return time >= 3.5

func _clear_serving() -> void:
	if is_instance_valid(_holder):_holder.queue_free()
	_holder = null

func _refreshment(ctx: Dictionary) -> void:
	# No unattended offscreen purchase, remote till or credit for a
	# hypothetical snack. The receipt, stock and owner's purse are atomic.
	if ctx.actor.has_node("PonyCarry") or ctx.actor.has_node("PonySnack"): return
	if ctx.step.get("city_paid",false) or not _counter_open() or position.distance_to(post) > .63: return
	if not rooms.contains(key,position) or not rooms.open.has(key): return
	var market: Node = MARKET.of(ctx.tree)
	var id: String = CITY.DESKS[key][0]
	if not is_instance_valid(market) or market._live_display(id) != rack: return
	var contact := rack.global_position + Vector3.UP * .31
	if contact.distance_to(position) > 2.38: return
	var sight := PhysicsRayQueryParameters3D.create(position+Vector3.UP*1.13,contact,1)
	if not venue.get_world_3d().direct_space_state.intersect_ray(sight).is_empty(): return
	var seen: Array = [ctx.id]
	if desk.serving() and desk._clerk_id != ctx.id: seen.append(desk._clerk_id)
	purchase = market.pony_buy(ctx.id,[id],false,seen,desk.title)
	if not purchase.is_empty():
		ctx.step.city_paid = true
		if desk.serving(): desk.greet(position)
		_raise_serving(ctx.actor)

func _linger(ctx: Dictionary) -> String:
	if not rooms.contains(key,position) or position.distance_to(post) > .87: return "failed"
	if CITY.DESKS.has(key) and not _counter_open():
		# Counters are remounted on the next normal stock pass.
		if _at_desk: return "failed"
		if not _mount(): return "running" if seconds-_last < 4. else "failed"
	if working and not _at_desk:
		if float(ctx.runner.clock.hours) < float(CITY.DUTIES[ctx.id][1]):
			_view(ctx)
			return "running"
		if not desk.attend(ctx.actor,ctx.id,post,ctx.day): return "failed"
		_at_desk = true
		_attended = true
	_view(ctx)
	if ctx.step.action == "city_snack":
		if not purchase.is_empty():
			if _finish_serving(): _leave(ctx)
		elif seconds - _last >= 2.5:
			_refreshment(ctx)
			_last = seconds
			_completed = not purchase.is_empty()
			if not _completed: _leave(ctx)
		return "running"
	if not working and seconds >= _until: _leave(ctx)
	return "running"

## A meeting agreed across the counter comes before the rest of the shift. The runner
## never touches a running step, so she has to look at her own card.
func _expected(ctx: Dictionary) -> bool:
	var plans: Variant = ctx.runner.get("cards")
	var card: Variant = (plans as Dictionary).get(ctx.id) if plans is Dictionary else null
	if not card is Dictionary: return false
	var steps: Array = (card as Dictionary).get("steps", [])
	var next := int((card as Dictionary).get("index", 0)) + 1
	return next < steps.size() and (steps[next] as Dictionary).has("appointment_id") \
		and float(steps[next].start) <= float(ctx.runner._card_hours())

func tick(ctx: Dictionary, delta: float) -> String:
	if not is_instance_valid(venue) or not venue.is_inside_tree() or not is_instance_valid(gate): return "failed"
	if not rooms.entries.has(key) or rooms.entries[key].place.node != venue: return "failed"
	if ctx.population.live.get(ctx.id,{}).get("actor") != ctx.actor or ctx.nav.command_owner != "day:" + str(ctx.id): return "failed"
	seconds += delta
	position = ctx.actor.global_position
	if not _leaving and (ctx.runner._day_key() != ctx.day or ctx.runner._card_hours() >= ctx.step.until or _expected(ctx)):
		if not rooms.contains(key,position): return "failed"
		_leave(ctx)
	if phase == "stay": return _linger(ctx)
	var guests: Area3D = rooms.entries[key].guests
	if phase == "let in":
		# Somepony is on her way through. She will not turn round on the ramp.
		if seconds-_last > MAX_QUEUE: guests.crossing.clear()
		if guests.cross(ctx.id,false): _go(ctx,"outside",street)
		return "running"
	if phase == "street" and position.distance_squared_to(street) < ANNOUNCE*ANNOUNCE:
		rooms.expect(key,ctx.id)
		# Wait beside the way out, not on it.
		if guests.opposed(ctx.id) and position.distance_squared_to(street) < DOORSTEP*DOORSTEP:
			ctx.nav.stay()
			phase = "let out"
			_last = seconds
	if phase == "let out":
		if guests.opposed(ctx.id): return "running" if seconds-_last < MAX_QUEUE else "failed"
		_go(ctx,"street",street)
	if phase == "counter" and guests.crossing.has(ctx.id) and rooms.contains(key,position) and gate.to_local(position).z < -1.25:
		guests.crossing.erase(ctx.id)
	if _near() and not ctx.nav.house_travel.active():
		match phase:
			"street":
				if not rooms.expect(key,ctx.id) or not _claim_spot(ctx) or not guests.cross(ctx.id,true):
					# The door has no walking line until the room behind it is there. A full
					# shop has no place to stand.
					return "running" if seconds-_last < MAX_PENDING else _step_aside(ctx)
				_go(ctx,"counter",post)
			"counter":
				if not rooms.contains(key,position): return "failed"
				_stand(ctx)
			"outside":
				if rooms.contains(key,position): return "failed"
				guests.crossing.erase(ctx.id)
				return _step_aside(ctx)
			"aside": return _ended()
		return "running"
	if phase == "aside" and seconds-_last > 3.0: return _ended()
	var nav: Node = ctx.nav
	if position.distance_squared_to(from) > .25:
		from = position
		_last = seconds
	# The first walk over a street that nobody has used yet waits for the ground.
	# Asking again would cancel that very request and join the back of the queue.
	if nav.has_method("route_pending") and nav.route_pending() and seconds-_last < MAX_PENDING: return "running"
	if seconds-_last > MAX_STALL or nav.state in [nav.State.UNREACHABLE,nav.State.BLOCKED] or (not nav._has_target and seconds-_last > 1.5):
		# A stop at one corner and a stop three streets later are separate troubles.
		if position.distance_squared_to(_stuck) > 36.: _retries = 0
		_stuck = position
		_retries += 1
		if _retries > 2: return "failed"
		_last = seconds
		_send(ctx)
	return "running"

func _ended() -> String:
	return "made" if _completed and (not working or _attended) else "failed"

## A few steps from the door, on level open ground beside it. Without such a place the visit
## simply ends where she is.
func _step_aside(ctx: Dictionary) -> String:
	_leaving = true
	var outward := street-gate.global_position
	outward.y = 0.
	if outward.length_squared() < .01: return _ended()
	outward = outward.normalized()
	var across := outward.cross(Vector3.UP)
	var space := venue.get_world_3d().direct_space_state
	var first := posmod(hash(ctx.id),ASIDE.size())
	for i in ASIDE.size():
		var step: Vector2 = ASIDE[(first+i)%ASIDE.size()]
		var at := street+outward*step.x+across*step.y
		var floor_at := space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*1.2,at-Vector3.UP*.8,1))
		if floor_at.is_empty() or floor_at.normal.y < .94 or absf(floor_at.position.y-street.y) > .3: continue
		if not _body_fits(street,floor_at.position) or not _open_floor(ctx,floor_at.position,{}): continue
		_go(ctx,"aside",floor_at.position)
		return "running"
	return _ended()

func release(ctx: Dictionary) -> void:
	_clear_serving()
	_stop_shift(ctx)
	if rooms != null and not key.is_empty(): rooms.dismiss(key,ctx.id,ctx.actor if is_instance_valid(ctx.get("actor")) else null)
	if is_instance_valid(ctx.get("nav")) and str(ctx.nav.command_owner) == "day:" + str(ctx.id):
		ctx.nav.wander_enabled = _wander
	super.release(ctx)

