extends "res://world/companions/adapter.gd"
## Query the same registered seats the player uses. An offered pair is
## tentative until she reaches it. Occupancy always belongs to Seating.
var _seated := {}
var _held := {}
## id -> {since, pony}: ponies on their way up from a seat (rise).
var _rising := {}
## Seconds a pony gets to climb down by herself before the seat lets go of her.
const RISE := 4.0
var _seat_host: Node
const ADDRESS := preload("res://world/navigation/place_directory.gd")
const CITY:=preload("res://world/navigation/civic_destinations.gd")
static var PUBLIC := CITY.extend({"sugarcube_corner":"landmark:sugarcube_corner","market":"landmark:horseville_market",
	"bookshop":"landmark:bookshop",
	"spa":"landmark:spa_01","hayburger":"landmark:burger_joint_01","town_hall":"landmark:town_hall",
	"library":"house:golden_oak_library","valley_station":"landmark:trainstation_01"})
const HOUSE := preload("res://world/buildings/house_interior.gd")

## Her own home. Only a ride uses it: "fly me to your place" names no public address.
const OWN_HOME := "her_home"

static func address(pony:Node3D,key:String)->Dictionary:
	if not is_instance_valid(pony) or not pony.is_inside_tree():return {}
	if key==OWN_HOME:return _own_home(pony)
	if not PUBLIC.has(key):return {}
	var code: String=PUBLIC[key]
	var place:=ADDRESS.find(pony.get_tree(),code)
	var nav:=pony.get_node_or_null("Navigator")
	if place.is_empty() or nav==null or not is_instance_valid(place.get("node")):return {}
	var point:Vector3=nav.command_location(code)
	if not point.is_finite():return {}
	var goal:={"node":place.node,"place":code,"front":point}
	# An indoor waypoint can be within a few metres through a wall.
	# Keep the very room used by the place directory on this query.
	if place.get("interior_goal",false):
		var room:Node=place.node.get_node_or_null("HouseInterior")
		if not is_instance_valid(room) or not room.has_method("contains"):return {}
		goal.room=room
	elif place.node.has_method("contains") and place.node.contains(point):goal.room=place.node
	return goal


static func _own_home(pony:Node3D)->Dictionary:
	var population:=pony.get_tree().get_first_node_in_group("pony_populations")
	if population==null or not population.has_method("home_house") or pony.get("identity")==null:return {}
	var house:Node3D=population.home_house(str(pony.identity.id))
	if not is_instance_valid(house) or not house.is_inside_tree():return {}
	# A rider is set down outside, at her door. A home in the clouds has its landing there too.
	var door:Vector3=house.outside() if house.has_method("outside") else house.global_position
	return {"node":house,"front":door} if door.is_finite() else {}


static func arrived(goal:Dictionary,actor:Node3D,player:Node3D)->bool:
	if goal.is_empty() or not is_instance_valid(player) or not is_instance_valid(actor):return false
	var front:Vector3=goal.front
	if front.distance_to(actor.global_position)>=4. or front.distance_to(player.global_position)>=4.:return false
	if not goal.has("room"):return true
	var room:Node=goal.room
	var feet:=player
	if player is Camera3D and player.get_parent() is CharacterBody3D:feet=player.get_parent() as Node3D
	return is_instance_valid(room) and room.contains(actor.global_position) and room.contains(feet.global_position)


func _room(id: String, actor: Node3D, where: String) -> Node3D:
	if where=="home": return service.home(id)
	if where=="hayburger":
		var diner: Node = game.get("hayburger")
		return diner.room if is_instance_valid(diner) and is_instance_valid(diner.room) else null
	if where=="sugarcube_corner": where="cafe"
	if where=="here": return HOUSE.at(service.get_tree(),actor.global_position)
	if where=="cafe":
		var nearest: Node3D
		for site in service.get_tree().get_nodes_in_group("companion_cafe"):
			if not site is Node3D or not VIEW.near(site,actor,60.): continue
			if nearest==null or site.global_position.distance_to(actor.global_position)<nearest.global_position.distance_to(actor.global_position): nearest = site
		return nearest
	return null

func tools() -> Dictionary:
	return {"seat_members":{"target":"handle"},"find_seats":{"?party":[1,2],"?near":["here","station","home","player","cafe","hayburger"]},
		"find_door":{}, "find_exit":{}, "find_place":{"place":["station","home","cafe"]+PUBLIC.keys()},
		"sit":{"target":"handle"}, "stand":{}, "hold_open":{"target":"handle"}, "release":{"?target":"handle"}}

func results() -> Dictionary: return {"find_exit":"handle","seat_members":"list"}


func exit_near(actor: Node3D) -> Dictionary:
	var tree := actor.get_tree()
	for venue: Node3D in tree.get_nodes_in_group("walk_in_interiors"):
		if not venue.has_method("contains") or not venue.contains(actor.global_position): continue
		if venue.is_in_group("spa_venue"):
			return {"site":venue,"front":venue.marker("SPA_DOOR_OUT").origin}
		if is_instance_valid(venue.get("room")) and venue.room.has_node("EntrySpawn"):
			return {"site":venue,"front":venue.room.get_node("EntrySpawn").global_position}
	var house := HOUSE.at(tree,actor.global_position)
	if house!=null and house.has_method("outside"):
		return {"site":house,"front":house.outside()}
	return {}


func available(_id: String, actor: Node3D, _personal: bool) -> Dictionary:
	var options := tools()
	if exit_near(actor).is_empty(): options.erase("find_exit")
	return options


func predicates() -> Array: return ["seated","door_held"]
func facts(id: String, pony: Node3D) -> Dictionary:
	return {"seated":pony.has_meta("seated"),"door_held":_held.has(id)}

func _host() -> Node:
	if not is_instance_valid(_seat_host): _seat_host = service.get_tree().get_first_node_in_group("pony_seating")
	return _seat_host

func _anchor(id: String, pony: Node3D, where: String) -> Vector3:
	match where:
		"here": return pony.global_position
		"player":
			var who: Node3D = service.player()
			if who != null: return who.global_position
		"home","cafe","hayburger":
			var house := _room(id,pony,where)
			if house != null: return house.center() if house.has_method("center") else house.global_position
		"station":
			var line: Node = game.get("express")
			if line != null:
				var best := Vector3.INF
				for stop: Variant in [line.stops.low,line.stops.high]:
					if is_instance_valid(stop) and pony.global_position.distance_squared_to(stop.global_position) < pony.global_position.distance_squared_to(best): best = stop.global_position
				if best.is_finite(): return best
	for site in service.get_tree().get_nodes_in_group("companion_"+where):
		if site is Node3D and VIEW.near(site,pony,60.): return site.global_position
	return Vector3.INF

func _free(seat: Node3D, pony: Node3D) -> bool:
	if not is_instance_valid(seat) or not seat.is_inside_tree() or seat.is_queued_for_deletion(): return false
	if seat.has_meta("bed") or seat.has_meta("express_seat"): return false
	if seat.has_meta("couch"):
		var couch: Variant = seat.get_meta("couch")
		if is_instance_valid(couch) and couch.get("opened")==true: return false
	return _host()._free(seat,pony)

func _headroom(seat: Node3D) -> bool:
	# Some furnished lots slope through the cushions. A seat can be
	# registered and empty while the sitting space is inside the hillside.
	var at := seat.global_position
	var query := PhysicsRayQueryParameters3D.create(at+Vector3.UP*1.15,at+Vector3.UP*.12,1)
	var furniture := seat.get_parent()
	var excludes: Array[RID] = []
	if furniture is CollisionObject3D: excludes.append(furniture.get_rid())
	for part: Node in furniture.find_children("*","CollisionObject3D",true,false):
		excludes.append(part.get_rid())
	query.exclude = excludes
	return seat.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _seats(run: RefCounted, args: Dictionary) -> Dictionary:
	var host := _host()
	if host == null: return fail("unavailable")
	var where: String = args.get("near","here")
	var centre := _anchor(run.id,run.actor,where)
	if not centre.is_finite(): return fail("unknown_place")
	if centre.distance_to(run.actor.global_position) > 48.: return fail("out_of_sight")
	var room := _room(run.id,run.actor,where)
	var candidates := []
	for seat in host.seats:
		if not is_instance_valid(seat) or not seat.is_inside_tree(): continue
		var d: float = seat.global_position.distance_squared_to(centre)
		if d > (625. if where == "station" else 225.) or absf(seat.global_position.y-centre.y)>2.2: continue
		# In authored interiors furniture may be a sibling of the address.
		if room != null and not room.is_ancestor_of(seat):
			if not room.has_method("contains") or not room.contains(seat.global_position): continue
		if _free(seat,run.actor) and _headroom(seat): candidates.append(seat)
	var ranked := []
	var paired := {}
	for seat: Node3D in candidates:
		if paired.has(seat): continue
		var other: Node3D
		if args.get("party",1) == 2:
			var shortest := 2.2
			for nearby: Node3D in candidates:
				if nearby == seat or paired.has(nearby) or nearby.get("for_player")==false: continue
				# Two stools back-to-back at different tables can be closer than
				# the person across from you. Never advertise them as a pair.
				if seat.has_meta("aisle") or nearby.has_meta("aisle"):
					if seat.get_parent()!=nearby.get_parent(): continue
				var gap := seat.global_position.distance_to(nearby.global_position)
				if gap < .48 or gap >= shortest: continue
				# A low floor place and a chair share the same support floor
				# even though the chair cushion is half a metre higher.
				if seat.get_meta("floor_sit",false) or nearby.get_meta("floor_sit",false):
					if absf(seat.global_position.y-nearby.global_position.y) > .75: continue
				elif absf(seat.global_position.y-nearby.global_position.y) > .42: continue
				if seat.get_parent() != nearby.get_parent() and not _clear(seat,nearby): continue
				other = nearby
				shortest = gap
			if other == null: continue
			paired[other] = true
			paired[seat] = true
		var rank := centre.distance_to(seat.global_position)
		if other!=null: rank += seat.global_position.distance_to(other.global_position)*.25
		if where=="station" and is_instance_valid(game.get("express")):
			var line: Node = game.express
			if not (is_instance_valid(line.stops.low) and line.stops.low.is_ancestor_of(seat)) and not (is_instance_valid(line.stops.high) and line.stops.high.is_ancestor_of(seat)):
				rank += 25.
		VIEW.rank(ranked,{"node":seat,"other":other},rank)
	var choices := []
	for entry in ranked:
		var seat: Node3D = entry.node
		var data := {"front":_host()._front(seat), "at":seat.global_position, "any":true}
		if entry.other != null:
			data.other = weakref(entry.other)
			data.other_at = entry.other.global_position
		var handle: String = run.view.issue("seat",seat,data)
		if not handle.is_empty(): choices.append(handle)
	if not run.observing and not choices.is_empty() and args.get("party",1)==2 and run.origin in ["request","repair"]:
		if not service.paired(run.id) and not service.join(run.id,"together"): return fail("busy")
	return ok(choices,"found") if not choices.is_empty() else fail("no_seats")

## A pair refers to two specific seats. Enumerating it never searches
## for substitutes or reserves either place. Both members keep the same
## partner and must pass the ordinary occupancy checks on approach.
func _members(run:RefCounted,token:String)->Dictionary:
	var info:Dictionary=run.view.resolve(token,"seat")
	var host:=_host()
	if info.is_empty() or host==null or not info.data.has("other"):return fail("target_changed")
	var first:Node3D=info.node
	var other:Node3D=info.data.other.get_ref()
	if first==other or not is_instance_valid(other) or not other.is_inside_tree() or other.is_queued_for_deletion():return fail("target_changed")
	if first not in host.seats or other not in host.seats:return fail("target_changed")
	if not first.global_position.is_equal_approx(info.data.at) or not other.global_position.is_equal_approx(info.data.other_at):return fail("target_changed")
	var second:String=info.data.get("partner","")
	if second.is_empty():
		var data:={"front":host._front(other),"at":info.data.other_at,"other":weakref(first),"other_at":info.data.at,"partner":token}
		second=run.view.issue("seat",other,data)
		if second.is_empty():return fail("limit")
		info.data.partner=second
	elif run.view.resolve(second,"seat").get("node")!=other:return fail("target_changed")
	return ok([token,second],"members")


func _clear(a: Node3D, b: Node3D) -> bool:
	# Test the sight line between seated heads rather than through a
	# tabletop. The two approaches still require their own reachable floor.
	var y := maxf(a.global_position.y,b.global_position.y)+.55
	var query := PhysicsRayQueryParameters3D.create(Vector3(a.global_position.x,y,a.global_position.z),Vector3(b.global_position.x,y,b.global_position.z),1)
	return a.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

## Tentative claims coordinate companions. Player and other seating
## systems still own actual occupancy, even while the pony is walking.
func available_pair(info: Dictionary, pony: Node3D, op: Dictionary) -> String:
	if info.is_empty() or _host()==null: return "target_changed"
	var seat: Node3D = info.node
	if not seat.global_position.is_equal_approx(info.data.at): return "target_changed"
	if not _free(seat,pony): return "occupied"
	var keys := ["seat_%d"%seat.get_instance_id()]
	if info.data.has("other"):
		var other: Node3D = info.data.other.get_ref()
		if not _free(other,pony) or other.get("for_player")==false: return "occupied"
		if not other.global_position.is_equal_approx(info.data.other_at): return "target_changed"
		keys.append("seat_%d"%other.get_instance_id())
	if not service.claim(keys,op.resident,op.key,3.): return "occupied"
	return ""

func _sit(run: RefCounted, op: Dictionary) -> Dictionary:
	var info: Dictionary = run.view.resolve(op.args.target,"seat")
	if info.is_empty(): return fail("target_changed")
	var seat: Node3D = info.node
	var pony: Node3D = run.actor
	var other: Node3D = info.data.other.get_ref() if info.data.has("other") else null
	if not seat.global_position.is_equal_approx(info.data.at): return fail("target_changed")
	if not _free(seat,pony) or (info.data.has("other") and (not _free(other,pony) or other.get("for_player")==false)): return _next_seat(run,op,info)
	if not _headroom(seat) or (other!=null and not _headroom(other)): return fail("too_narrow")
	if other!=null and not other.global_position.is_equal_approx(info.data.other_at): return fail("target_changed")
	var reach := 9. if op.has("swapped") else 3.
	if not VIEW.near(pony,seat,reach): return fail("out_of_reach")
	var slots := ["seat_%d"%seat.get_instance_id()]
	if other != null: slots.append("seat_%d"%other.get_instance_id())
	if not service.claim(slots,run.id,op.key,20.): return fail("occupied")
	var nav := pony.get_node_or_null("Navigator")
	if nav == null or not _host().phase(pony).is_empty(): return fail("busy")
	var owner := str(nav.command_owner)
	nav.command_owner = op.key
	if nav.command_owner != op.key: return fail("busy")
	if not _host().sit(pony,reach,seat,{"owner":op.key,"front":info.data.front}):
		if nav.command_owner == op.key: nav.command_owner = owner
		return fail("occupied")
	_seated[run.id] = {"key":op.key,"seat":weakref(seat),"actor":weakref(pony),"until":service.now+300.}
	op.deadline = service.now+19.
	return pending()

## Somebody was quicker. Any other free seat of the same kind in this room does,
## as long as her own program says nothing about a taken seat and she did not
## choose this one for a reason (occupied before, or a named side).
func _next_seat(run: RefCounted, op: Dictionary, info: Dictionary) -> Dictionary:
	if op.get("caught",false) or op.has("swapped") or not run.one_shot or not info.data.get("any",false): return fail("occupied")
	var home := _room(run.id,run.actor,"home")
	var near := "home" if home != null and home.is_ancestor_of(info.node) else "here"
	var found := _seats(run,{"party":2 if info.data.has("other") else 1,"near":near})
	for handle: String in found.get("value",[]):
		var other: Dictionary = run.view.resolve(handle,"seat")
		if other.is_empty() or other.node == info.node or not VIEW.near(run.actor,other.node,9.): continue
		op.swapped = true
		op.args = op.args.duplicate()
		op.args.target = handle
		return _sit(run,op)
	return fail("occupied")

func owns_seat(id: String) -> bool: return _seated.has(id)

## Get her off any seat, whoever put her there: this program, a meal, the day's plan. A walk she agreed to
## goes before a seat. She climbs down by herself. A seat she can't leave (a table, a wall or the guest
## beside her in the way) lets go after RISE seconds and she stands on the free floor next to it.
## "up": on her feet. "rising": ask again. "held": the train, a carrier or a sleeper keeps her.
func rise(id: String, pony: Node3D) -> String:
	if not pony.has_meta("seating"):
		_rising.erase(id)
		return "up"
	if pony.has_meta("express_passenger") or pony.get("_held")==true or pony.get("sleeping")==true: return "held"
	if owns_seat(id): stand(id,pony)
	var host := _host()
	var entry: Dictionary = host._users.get(pony.get_instance_id(),{}) if host!=null else {}
	if entry.is_empty():
		# The seat is gone or already let go. Only its marks are left on her.
		for mark in ["seating","seated"]:
			if pony.has_meta(mark): pony.remove_meta(mark)
		return rise(id,pony)
	var nav := pony.get_node_or_null("Navigator")
	if nav!=null and entry.has("owner") and nav.command_owner==entry.owner: nav.command_owner = ""
	if entry.phase=="approach":
		if nav!=null: nav.stay()
		host._release(entry)
		return rise(id,pony)
	var row: Dictionary = _rising.get(id,{})
	if row.is_empty() or row.pony.get_ref()!=pony or service.now<row.since:
		row = {"since":service.now,"pony":weakref(pony)}
		_rising[id] = row
	if entry.phase!="leaving": pony.request_posture("stand")
	if service.now-row.since<RISE: return "rising"
	var floor_at := _beside_seat(entry,pony)
	host._release(entry)
	if pony.has_method("reset_motion"): pony.reset_motion(Transform3D(pony.global_basis,floor_at+Vector3.UP*.02))
	else: pony.global_position = floor_at
	pony.request_posture("stand")
	service.quietly(id,"seat","set_down")
	return rise(id,pony)


## The nearest floor by her seat with room for her: in front first, then around it, then further out.
func _beside_seat(entry: Dictionary, pony: Node3D) -> Vector3:
	var seat: Node3D = entry.seat
	var front: Vector3 = _host()._front(seat,pony)
	var away := front-seat.global_position
	away.y = 0.
	if away.length()<.3: away = -seat.global_basis.orthonormalized().z*.8
	var size := maxf(1.,float(pony.get("body_scale"))) if pony.get("body_scale")!=null else 1.
	var body := CapsuleShape3D.new()
	body.radius = .3*size
	body.height = .9*size
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = body
	if pony is CollisionObject3D:
		room.exclude = [pony.get_rid()]
		room.collision_mask = pony.collision_mask
	var space := seat.get_world_3d().direct_space_state
	for reach: float in [1.,1.6,2.4]:
		for turn: float in [0.,.6,-.6,1.2,-1.2,1.9,-1.9,PI]:
			var at := seat.global_position+away.rotated(Vector3.UP,turn)*reach
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(at.x,front.y+.5,at.z),Vector3(at.x,front.y-.6,at.z),room.collision_mask,room.exclude))
			# Without a floor under the test point only the seat's own front is known ground.
			if hit.is_empty() and not (reach==1. and turn==0.): continue
			var foot: Vector3 = hit.position if not hit.is_empty() else front
			room.transform = Transform3D(Basis.IDENTITY,foot+Vector3.UP*(body.height*.5+.08))
			if space.intersect_shape(room,1).is_empty(): return foot
	return front

func stand(id: String, pony: Node3D) -> void:
	var row: Dictionary = _seated.get(id,{})
	if row.is_empty(): return
	_seated.erase(id)
	if pony == null or pony != row.actor.get_ref(): return
	var nav := pony.get_node_or_null("Navigator")
	if nav == null or nav.command_owner != row.key: return
	nav.command_owner = ""
	if _host() != null:
		var entry: Dictionary = _host()._users.get(pony.get_instance_id(),{})
		if entry.get("owner") == row.key:
			if entry.phase == "approach":
				nav.stay()
				_host()._release(entry)
			else: pony.request_posture("stand")

func _door(run: RefCounted) -> Dictionary:
	var nearby := []
	var room := HOUSE.at(service.get_tree(),run.actor.global_position)
	for door in service.get_tree().get_nodes_in_group("house_doors"):
		if not door is Node3D or not door.has_method("request_passage") or not VIEW.near(door,run.actor,14.): continue
		var gap: float = door.global_position.distance_to(run.actor.global_position)
		if room!=null and room.has_method("door") and room.door()==door: gap = 0.
		VIEW.rank(nearby,{"door":door},gap)
	for threshold in service.get_tree().get_nodes_in_group("companion_thresholds"):
		if threshold is Node3D and VIEW.near(threshold,run.actor,24.):
			VIEW.rank(nearby,{"door":threshold},threshold.global_position.distance_to(run.actor.global_position))
	if nearby.is_empty(): return fail("no_door")
	var door: Node3D = nearby[0].door
	if door.is_in_group("companion_thresholds"):
		return ok(run.view.issue("threshold",door,{"front":door.global_position}))
	return ok(door_target(run,door,room))


## Stand beside the aperture, not behind its hinge. Outside a shop with
## steps the grid ends at the street. Include the supported last leg of
## the approach, on the caller's side, with the ordinary doorway motor.
func door_target(run:RefCounted,door:Node3D,room:Node3D)->String:
	var frame := door.get_parent_node_3d().global_basis.orthonormalized()
	var side := signf((run.actor.global_position-door.global_position).dot(frame.z))
	var front := door.global_position - frame.x*float(door.swing_direction)*.48 + frame.z*side*.68
	if room!=null and room.has_method("door") and room.door()==door:
		var entry: Vector3 = room.inside()
		var outside: Vector3 = room.outside()
		var axis := outside-entry
		axis.y = 0.
		if axis.length_squared()>.01:
			frame = Basis.looking_at(axis.normalized(),Vector3.UP)
			front = entry.lerp(door.global_position,.45)
			front.y = entry.y
	var info:={"front":front,"normal":frame.z}
	if room==null:
		var nav:Node=run.actor.get_node_or_null("Navigator")
		if is_instance_valid(nav) and nav.has_method("command_target_floor"):
			for shop:Node3D in service.get_tree().get_nodes_in_group("house_interiors"):
				if not shop.has_method("on_passage") or shop.door()!=door or not shop.fits(run.actor.profile):continue
				var road:Vector3=shop.outside()
				var opening:Vector3=shop.to_global(shop.doorway)
				var outward:=opening.direction_to(Vector3(road.x,opening.y,road.z))
				if outward.length_squared()<.8:continue
				var across:=outward.cross(Vector3.UP)
				var guest:Node3D=service.player()
				var sign_x:=signf((run.actor.global_position-opening).dot(across))
				if is_instance_valid(guest):
					var offset:float=(guest.global_position-opening).dot(across)
					if absf(offset)>.23:sign_x=-signf(offset)
				var shift:=across*(.47*sign_x)
				var target:=opening+outward*.92+shift
				var actual:Vector3=nav.command_target_floor(target+Vector3.UP*.35)
				if actual.is_finite() and shop.on_passage(actual):
					info.front=actual
					info.ramp=weakref(shop)
					info.base=road
				break
	return run.view.issue("door",door,info)

## A change of side alone is ambiguous. Measure the aperture in the closed
## leaf frame and sample the player's swept crossing, including a skipped frame.
static func portal(door: Node3D) -> Dictionary:
	var collision := door.get_node_or_null("LeafCollision") as CollisionShape3D
	if collision==null or collision.shape==null or door.get_parent_node_3d()==null: return {}
	var aabb := collision.transform * collision.shape.get_debug_mesh().get_aabb()
	var rest := door.get_parent_node_3d().global_transform * Transform3D(Basis.from_scale(door.scale),door.position)
	var origin := rest * aabb.get_center()
	var right := rest.basis.x
	var up := rest.basis.y
	if aabb.size.x<.1 or aabb.size.y<.5: return {}
	return {"origin":origin,"n":rest.basis.z.normalized(),"right":right.normalized(),"up":up.normalized(),
		"width":right.length()*aabb.size.x,"height":up.length()*aabb.size.y}


static func sample_crossing(row: Dictionary, at: Vector3) -> void:
	var prior: Vector3 = row.previous
	row.previous = at
	var a: float = (prior-row.origin).dot(row.n)*row.side
	var b: float = (at-row.origin).dot(row.n)*row.side
	if b > .06: row.inside = false
	if not row.opened or prior.distance_squared_to(at)>16.:
		row.inside = false
		return
	if a>=0.0 and b<0.0:
		var hit: Vector3 = prior.lerp(at, a / (a-b)) - row.origin
		row.inside = absf(hit.dot(row.right))<=row.width*.5 and absf(hit.dot(row.up))<=row.height*.5
	if row.inside and b<-.65: row.crossed=true


func _hold(run: RefCounted, op: Dictionary) -> Dictionary:
	var info: Dictionary = run.view.resolve(op.args.target,"door")
	if info.is_empty(): return fail("target_changed")
	var door: Node3D = info.node
	var player: Node3D = service.player()
	if not VIEW.near(door,run.actor,2.35) or not VIEW.near(door,player,12.): return fail("out_of_reach")
	# A shop's latch opens only from the inside after closing time.
	if door.get("locked")==true and not door.entrance.is_inside(run.actor.global_position): return fail("door_locked")
	if _held.has(run.id) or is_instance_valid(door.get("holder")): return fail("busy")
	var aperture := portal(door)
	if aperture.is_empty(): return fail("unavailable")
	var key := "door_%d" % door.get_instance_id()
	var lease: String = op.key+"_door"
	if not service.claim([key],run.id,lease,10.): return fail("busy")
	var from: float = aperture.n.dot(player.global_position-aperture.origin)
	aperture.merge({"ref":weakref(door),"player":weakref(player),"actor":weakref(run.actor),"hinge":door.global_position,
		"side":signf(from) if absf(from)>.08 else 1.0,"until":service.now+60.,"key":lease,"claim":key,
		"opened":false,"previous":player.global_position,"inside":false,"crossed":false})
	_held[run.id] = aperture
	op.deadline = service.now+9.
	return pending()

func supporting_door(id: String) -> bool:
	return _held.has(id)


func holding(id:String,info:Dictionary)->bool:
	if not _held.has(id) or info.is_empty() or info.get("kind")!="door":return false
	var row:Dictionary=_held[id]
	return row.ref.get_ref()==info.node and row.player.get_ref()==service.player()


func crossed(id: String) -> Dictionary:
	if not _held.has(id): return fail("target_changed")
	var row: Dictionary = _held[id]
	var p: Node3D = service.player()
	if row.player.get_ref()!=p or not VIEW.near(p,row.ref.get_ref(),12.): return fail("withdrawn")
	sample_crossing(row,p.global_position)
	return ok() if row.crossed else pending()

func _release_door(id: String) -> void:
	if not _held.has(id): return
	var row: Dictionary = _held[id]
	_held.erase(id)
	var door: Node = row.ref.get_ref()
	var pony: Node = row.actor.get_ref()
	if door != null and pony != null: door.release_passage(pony)
	service.give_up(row.key)

func start(run: RefCounted, op: Dictionary) -> Dictionary:
	match op.tool:
		"find_door": return _door(run)
		"find_exit":
			var exit := exit_near(run.actor)
			if exit.is_empty() or not exit.front.is_finite(): return fail("unknown_place")
			return ok(run.view.issue("exit",exit.site,{"front":exit.front,"at":exit.site.global_position}))
		"find_seats": return _seats(run,op.args)
		"seat_members": return _members(run,op.args.target)
		"find_place":
			# Named public goals must resolve by exact identity. Never substitute
			# an unrelated nearby building when a venue is unloaded or missing.
			if PUBLIC.has(op.args.place):
				var site:=address(run.actor,op.args.place)
				if site.is_empty():return fail("unknown_place")
				return ok(run.view.issue("place",site.node,{"front":site.front,"place":site.place}))
			var at := _anchor(run.id,run.actor,op.args.place)
			if not at.is_finite(): return fail("unknown_place")
			var nav: Node = run.actor.get_node_or_null("Navigator")
			if nav == null: return fail("unavailable")
			var best := ""
			var dist := 32.
			for key in nav.command_places():
				var point: Vector3 = nav.command_location(key)
				var d := at.distance_to(point)
				if d < dist:
					best = key
					dist = d
			if best.is_empty(): return fail("unknown_place")
			return ok(run.view.issue("place",game,{"front":at,"place":best}))
		"sit": return _sit(run,op)
		"stand":
			if not owns_seat(run.id):
				if run.actor.has_meta("seating"):return fail("busy") if rise(run.id,run.actor)=="held" else pending()
				# The floor does not have a seat lease. Its animation
				# still belongs to the actor, and can take several ticks.
				if not run.actor.has_method("posture_status"):return fail("unavailable")
				var pose:Dictionary=run.actor.posture_status()
				if pose.kind=="stand" and pose.settled and pose.requested=="stand":return ok()
				if not service.allowed("company"):return fail("permission_revoked")
				op.floor_pose=true
				return service.company.start(run,op)
			stand(run.id,run.actor)
			return pending() if run.actor.has_meta("seating") else ok()
		"hold_open": return _hold(run,op)
		"release":
			if op.args.has("target"):
				var ref:Dictionary=run.view.resolve(op.args.target)
				if ref.get("kind")=="instrument":
					if not service.allowed("music"):return fail("permission_revoked")
					if not service.adapters.music.has_method("confirm_release"):return fail("unavailable")
					return service.adapters.music.confirm_release(run,ref,op.args.target)
				if not holding(run.id,ref):return fail("target_changed")
			_release_door(run.id)
			return ok()
	return fail("unavailable")

func poll(run: RefCounted, op: Dictionary) -> Dictionary:
	if op.get("floor_pose",false):
		if not service.allowed("company"):return fail("permission_revoked")
		return service.company.poll(run,op)
	if op.tool == "stand":
		var up := rise(run.id,run.actor)
		return ok() if up=="up" else fail("busy") if up=="held" else pending()
	if op.tool == "hold_open":
		if not _held.has(run.id): return fail("target_changed")
		return ok() if _held[run.id].opened else pending()
	if op.tool == "sit":
		if not _seated.has(run.id) or _host() == null: return fail("occupied")
		var seat: Node3D = _seated[run.id].seat.get_ref()
		if seat == null or not seat.has_meta("occupant") or seat.get_meta("occupant") != run.actor: return fail("occupied")
		var info: Dictionary = run.view.resolve(op.args.target,"seat")
		if info.is_empty() or not seat.global_position.is_equal_approx(info.data.at): return fail("target_changed")
		if info.data.has("other"):
			var other: Node3D = info.data.other.get_ref()
			if not _free(other,run.actor): return fail("occupied")
			if not other.global_position.is_equal_approx(info.data.other_at): return fail("target_changed")
		var phase: String = _host().phase(run.actor)
		if phase.is_empty(): return fail("unreachable")
		if phase == "seated":
			var pose: Dictionary = run.actor.posture_status()
			if pose.requested!="sit": return fail("superseded")
			if pose.kind=="sit" and pose.settled: return ok(op.args.target,"seated")
	return pending()

func cancel(run: RefCounted, op: Dictionary) -> void:
	if op.get("floor_pose",false):service.company.cancel(run,op)
	if op.tool == "sit" and _seated.get(run.id,{}).get("key") == op.key: stand(run.id,run.actor)
	if op.tool == "hold_open": _release_door(run.id)

func settled(run: RefCounted, result: String) -> void:
	_release_door(run.id)
	if result != "done": stand(run.id,run.actor)

func release(id: String, pony: Node3D, reason: String) -> void:
	_release_door(id)
	# A new activity can begin on the bench. Its next movement will
	# explicitly stand up before taking control of the navigator.
	if reason!="superseded" or not service.paired(id): stand(id,pony)

func tick(now: float) -> void:
	for id in _held.keys():
		var row: Dictionary = _held[id]
		var door: Node3D = row.ref.get_ref()
		var pony: Node3D = row.actor.get_ref()
		if row.player.get_ref()!=service.player() or now > row.until or not VIEW.near(door,pony,2.6) or not VIEW.near(door,service.player(),12.) or is_instance_valid(door.get("holder")):
			_release_door(id)
		elif not door.global_position.is_equal_approx(row.hinge) or not service.claim([row.claim],id,row.key,10.):
			_release_door(id)
		else:
			row.opened = door.request_passage(pony)
			sample_crossing(row,service.player().global_position)
	for id in _seated.keys():
		var row: Dictionary = _seated[id]
		var pony: Node3D = row.actor.get_ref()
		if pony == null or not pony.has_meta("seating") or now > float(row.get("until",INF)): stand(id,pony)
