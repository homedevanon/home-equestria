extends RefCounted
## Full upright capsule, real floor and a stored pre-seat fallback. Never leave collision off.
## Ponies (layer 2) do not count: the player's body never collides with them (hybrid_mare.gd
## contact rules), and a pony asleep beside you in a shared bed blocked every exit, leaving you
## stuck lying down (dev 2026-10-22).
const BLOCKING := 1 | 2048
const CLOUD := 1 << 18

## Half the benches of Cloudsdale have a cloud street in front of them.
static func _ground(body: CharacterBody3D) -> int:
	return 1 | (body.collision_mask & CLOUD) if body.get_tree().get_first_node_in_group(&"cloudsdale_city") != null else 1

static func clear_floor(body: CharacterBody3D, at: Vector3, height: float, radius: float) -> Vector3:
	var space := body.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.45, at + Vector3.DOWN * 1.2, _ground(body), [body.get_rid()])
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < 0.85: return Vector3.INF
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = maxf(height, radius * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = BLOCKING | _ground(body)
	query.exclude = [body.get_rid()]
	query.transform = Transform3D(Basis.IDENTITY, hit.position + Vector3.UP * (height * 0.5 + 0.04))
	if not space.intersect_shape(query, 1).is_empty(): return Vector3.INF
	return hit.position + Vector3.UP * 0.04

## Prefer a clear place beside a mattress even if a distant or seated
## pony has no active physics body. The original wall-safe exit remains
## available if a crowd surrounds all sides. A sleeper cannot trap you.
static func _bed_exit(body:CharacterBody3D,seat:Node3D,height:float,radius:float,excludes:Array[RID])->Vector3:
	if not seat.get_parent().has_meta("mattress_top") or not seat.has_meta("couch"):return Vector3.INF
	var bed:Node3D=seat.get_meta("couch")
	if not is_instance_valid(bed) or not bed.has_method("assign_lane") or seat!=bed.seats[0]:return Vector3.INF
	var origin:Vector3=bed._frame.origin
	var residents:=bed.get_tree().get_nodes_in_group("ai_characters")
	var people:=[]
	for node:Node3D in residents:
		if not is_instance_valid(node) or node==body or not node.is_inside_tree():continue
		if node.global_position.distance_squared_to(origin)>16. or absf(node.global_position.y-origin.y)>1.:continue
		var size:float=node.body_scale if node.get("body_scale")!=null else 1.
		people.append([node.global_position,radius+.40*size])
	var first:=float(bed._side)*-1.
	var edge:float=bed._half.x+maxf(.5,radius+.18)
	var places:Array[Vector3]=[bed.approach(seat)]
	for side:float in [first,-first]:
		for z:float in [.82,-.32,.22]:
			places.append(bed._frame*Vector3(side*edge,.022,z*bed._half.z))
	for x:float in [first*.54,0.,-first*.54]:
		places.append(bed._frame*Vector3(x,.022,bed._half.z+maxf(.48,radius+.17)))
	for spot:Vector3 in places:
		var busy:=false
		for row:Array in people:
			if (spot-Vector3(row[0])).slide(Vector3.UP).length_squared()<row[1]*row[1]:
				busy=true
				break
		if busy:continue
		var at:=clear_floor(body,spot,height,radius)
		if at.is_finite() and absf(at.y-origin.y)<.25 and reachable(body,seat.global_position,at,height,radius,excludes):return at
	return Vector3.INF


## On an ordinary dismount her head lifts first. The emergency key
## and tracking-driven exit keep their immediate escape behaviour.
static func part(seat:Node3D,force:bool)->bool:
	if not is_instance_valid(seat) or not seat.has_meta("lap_guest"):return false
	var visit:RefCounted=seat.get_meta("lap_guest").get_ref()
	return visit!=null and visit.request_up(force)


static func _beside_guest(body:CharacterBody3D,seat:Node3D,height:float,radius:float,excludes:Array[RID])->Vector3:
	if not seat.has_meta("lap_guest"):return Vector3.INF
	var visit:RefCounted=seat.get_meta("lap_guest").get_ref()
	if visit==null:return Vector3.INF
	var actor:CharacterBody3D=visit.visitor()
	if not is_instance_valid(actor) or not actor.is_inside_tree():return Vector3.INF
	var xf:=seat.global_transform.orthonormalized()
	var avoid:Vector3=xf.affine_inverse()*actor.global_position
	var first:float=1. if avoid.x<0. else -1.
	for step:float in [.79,1.05]:
		for hand:float in [first,-first]:
			for distance:float in [.64,.94,1.23]:
				var local:=Vector3(step*hand,0.,-distance)
				if not visit.clear_exit(xf*local,radius):continue
				var floor_at:=clear_floor(body,xf*local,height,radius)
				if floor_at.is_finite() and absf(floor_at.y-visit.room.floor_y)<.22 and reachable(body,xf.origin,floor_at,height,radius,excludes):
					return floor_at
	return Vector3.INF


static func find_exit(body: CharacterBody3D, seat: Node3D, fallback: Vector3, height: float, radius: float) -> Vector3:
	var source := seat.global_position if is_instance_valid(seat) else body.global_position
	var excludes: Array[RID] = [body.get_rid()]
	# The player climbs off their own furniture. Walls and other furniture still block.
	var furniture: Node = seat.get_parent() if is_instance_valid(seat) else null
	# A seat of Cloudsdale hangs on the city, beside the bench it belongs to (city.gd fit()).
	if furniture != null and seat.has_meta(&"set_in"):
		furniture = null if seat.has_meta(&"in_house") else seat.get_meta(&"set_in")
	# In a tight room he steps over the things of that same room as well (rooms.gd of Cloudsdale).
	var around: Node = seat.get_meta(&"step_over") as Node if is_instance_valid(seat) and seat.has_meta(&"step_over") else null
	for owner: Node in [body, furniture, around]:
		if owner == null: continue
		if owner is CollisionObject3D and owner != body: excludes.append(owner.get_rid())
		for part: Node in owner.find_children("*", "CollisionObject3D", true, false): excludes.append(part.get_rid())
	if is_instance_valid(seat):
		var guest_exit:=_beside_guest(body,seat,height,radius,excludes)
		if guest_exit.is_finite():return guest_exit
		var bed_exit:=_bed_exit(body,seat,height,radius,excludes)
		if bed_exit.is_finite():return bed_exit
		# Face-to-face stools look across the table. Its flat top passes
		# the ordinary floor ray, so leave sideways into the actual aisle.
		if seat.has_meta("aisle"):
			var landing:=seat.get_meta("aisle") as Node3D
			if is_instance_valid(landing) and landing.is_inside_tree():
				var aisle:=landing.global_position
				var side:=seat.global_basis.z.normalized()
				var towards:=(aisle-source).slide(Vector3.UP).normalized()
				for place:Vector3 in [aisle,aisle+side*.38,aisle+towards*.42,aisle-side*.38,fallback]:
					if not place.is_finite():continue
					var at:=clear_floor(body,place,height,radius)
					if not at.is_finite() or absf(at.y-aisle.y)>.18:continue
					if reachable(body,source,at,height,radius,excludes):return at
				return Vector3.INF
		if seat.has_meta("bathing_exit"):
			var at := clear_floor(body,seat.get_meta("bathing_exit"),height,radius)
			if at.is_finite() and reachable(body,source,at,height,radius,excludes): return at
		var couch: Variant = (seat.get_meta("couch") if seat.has_meta("couch") else null)
		var ahead := seat.global_position - seat.global_basis.z.normalized() * (float(seat.get_meta("depth", 0.45)) * 0.5 + 0.55)
		if is_instance_valid(couch) and couch.opened: ahead = couch.approach(seat)
		for offset in [Vector3.ZERO, seat.global_basis.x.normalized() * 0.75, -seat.global_basis.x.normalized() * 0.75]:
			var floor_at := clear_floor(body, ahead + offset, height, radius)
			if floor_at.is_finite() and reachable(body, source, floor_at, height, radius, excludes): return floor_at
	# Also works when streamed furniture has already been freed.
	var old := clear_floor(body, fallback, height, radius)
	if old.is_finite() and reachable(body, source, old, height, radius, excludes): return old
	for distance in [0.75, 1.5, 2.25]:
		for direction in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
			var near := clear_floor(body, fallback + direction * distance, height, radius)
			if near.is_finite() and reachable(body, source, near, height, radius, excludes): return near
	# Standing on the mattress is preferable to crossing a wall. If even that is
	# blocked, keep the existing rest and let the caller retry after space clears.
	var here := clear_floor(body, source, height, radius)
	return here if here.is_finite() and reachable(body, source, here, height, radius, excludes) else Vector3.INF

static func reachable(body: CharacterBody3D, source: Vector3, destination: Vector3, height: float, radius: float, excludes: Array[RID]) -> bool:
	var space := body.get_world_3d().direct_space_state
	var centre := destination + Vector3.UP * (height * .5 + .04)
	var start := Vector3(source.x, centre.y, source.z)
	# A sweep ignores initial overlaps. This ray also rejects a thin wall already
	# touching the starting capsule, rather than allowing a jump through it.
	var ray := PhysicsRayQueryParameters3D.create(start, centre, BLOCKING, excludes)
	ray.hit_from_inside = true
	if not start.is_equal_approx(centre) and not space.intersect_ray(ray).is_empty(): return false
	var shape := CapsuleShape3D.new(); shape.radius = radius; shape.height = maxf(height, radius * 2.0)
	var query := PhysicsShapeQueryParameters3D.new(); query.shape = shape; query.collision_mask = ray.collision_mask; query.exclude = excludes
	query.transform = Transform3D(Basis.IDENTITY, start); query.motion = centre - start
	var travel := space.cast_motion(query)
	return travel.size() == 2 and travel[0] >= 1.0
