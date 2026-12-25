extends RefCounted
## Stand on the usable side of an object. This is a local, bounded search
## around its authored mark. Navigation still owns the walk. No physics
## or path queries are made while the actor is idle or travelling.
const TURNS := [0., 36., -36., 66., -66., 85., -85.]
const HEIGHT := .7
const END_GAP := .10

static func clear(actor:Node3D, feet:Vector3, contact:Vector3) -> bool:
	if not feet.is_finite() or not contact.is_finite():return false
	var from:=feet+Vector3.UP*HEIGHT
	if from.distance_to(contact)<=END_GAP:return false
	# End just outside the physical handle. A wall on the way, including
	# one that appeared during the walk, blocks the action.
	var ray:=PhysicsRayQueryParameters3D.create(from,contact.move_toward(from,END_GAP),1)
	if actor is CollisionObject3D:ray.exclude=[actor.get_rid()]
	ray.hit_from_inside=true
	return actor.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

static func choose(nav:Node,actor:Node3D,centre:Vector3,preferred:Vector3,contact:Vector3,used:Array[Vector3])->Vector3:
	if not preferred.is_finite() or not centre.is_finite() or not contact.is_finite():return Vector3.INF
	var offset:=preferred-centre
	offset.y=0.
	if offset.length()<.1 or not nav.has_method("command_floor_slot"):return Vector3.INF
	for scale:float in [1.,1.32]:
		for degrees:float in TURNS:
			var p:=centre+offset.rotated(Vector3.UP,deg_to_rad(degrees))*scale
			p.y=preferred.y
			var at:Vector3=nav.command_floor_slot(p,preferred)
			if not at.is_finite() or absf(at.y-preferred.y)>.35 or at.distance_to(p)>.45:continue
			var side:=at-centre
			side.y=0.
			if side.dot(offset)<-.01 or side.length()<offset.length()*.7 or side.length()>offset.length()*1.5:continue
			var fresh:=true
			for other:Vector3 in used:
				if other.distance_to(at)<.48:fresh=false;break
			if fresh and clear(actor,at,contact):return at
	return Vector3.INF


## A public interaction may have a service area instead of a single
## point. Only retry an occupied stop in the same room on the same
## floor. The original task still checks its own precise reach.
static func open_edge(pony:CharacterBody3D, nav:Node, room:Node3D, goal:Vector3, radius:float, used:Array[Vector3])->Vector3:
	if not is_instance_valid(room) or not is_instance_valid(pony) or not is_instance_valid(nav):return Vector3.INF
	var here:=pony.global_position
	if not here.is_finite() or not goal.is_finite() or radius<.35 or radius>2.:return Vector3.INF
	if not room.contains(here) or not room.contains(goal) or absf(here.y-goal.y)>.20 or here.distance_to(goal)>3.2:return Vector3.INF
	if nav.house_travel.active() or nav.route_pending() or nav._has_target:return Vector3.INF
	var from:=(here-goal).slide(Vector3.UP).normalized()
	var space:=pony.get_world_3d().direct_space_state
	for angle:float in [0.,36.,-36.,72.,-72.,108.,-108.,144.,-144.,180.]:
		var at:=goal+from.rotated(Vector3.UP,deg_to_rad(angle))*(radius-minf(radius*.62,float(nav.arrival_distance)+.08))
		if not room.contains(at) or at.distance_to(here)<.3:continue
		var repeated:=false
		for previous:Vector3 in used:
			if at.distance_to(previous)<.37:repeated=true;break
		if repeated or not nav.house_travel.controller_clear(pony,at):continue
		var supported:Vector3=preload("res://world/navigation/roster_placement.gd").support(space,at,pony.profile,room,[pony.get_rid()])
		if not supported.is_finite() or absf(supported.y-goal.y)>.12 or supported.distance_to(goal)>=radius:continue
		if not room.contains(supported) or not clear(pony,supported,goal+Vector3.UP*.78):continue
		return supported
	return Vector3.INF

