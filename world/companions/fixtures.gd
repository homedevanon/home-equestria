extends RefCounted
## Real controls expose their own groups. No town-wide furniture search in
## a hint tick. A doorway or a floor between participants defeats reach.
const SIZES := preload("res://world/companions/book_loans.gd")
const VIEW := preload("res://world/companions/observations.gd")

static func near(pony: Node3D, kinds: Array, radius := 4.) -> Node3D:
	if not is_instance_valid(pony) or not pony.is_inside_tree(): return null
	var best: Node3D
	var distance := radius*radius
	for kind: String in kinds:
		for spot: Node3D in pony.get_tree().get_nodes_in_group("household_"+kind):
			if not spot.is_visible_in_tree() or spot.is_queued_for_deletion(): continue
			if absf(spot.global_position.y-pony.global_position.y)>1.7: continue
			var d := pony.global_position.distance_squared_to(spot.global_position)
			if d<distance:
				best = spot
				distance = d
	return best

static func usable(pony: Node3D, spot: Node3D, radius := 2.15, eye := false) -> bool:
	if not VIEW.near(pony,spot,radius) or spot.is_queued_for_deletion(): return false
	var start := pony.global_position if eye else pony.global_position+Vector3.UP*.83
	var target := spot.global_position+Vector3.UP*.73
	var query := PhysicsRayQueryParameters3D.create(start,target,1)
	if pony is CollisionObject3D: query.exclude = [pony.get_rid()]
	var hit := spot.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider==spot or spot.is_ancestor_of(hit.collider)

static func stance(pony: Node3D, spot: Node3D, side := 0.) -> Vector3:
	var axes := spot.global_basis.orthonormalized()
	var space := spot.get_world_3d().direct_space_state
	var best := Vector3.INF
	var shortest := INF
	var offsets := [0.,.58,-.58,.93,-.93]
	if side!=0.: offsets.push_front(side)
	var gaps := [1.04,1.36,.81,1.62]
	if spot.get_meta("action","")=="harp": gaps.append_array([-1.,-1.34,-.79])
	for offset: float in offsets:
		for gap: float in gaps:
			var goal := spot.global_position+axes.z*gap+axes.x*offset
			var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(goal+Vector3.UP*.37,goal-Vector3.UP*.38,1))
			if floor_hit.is_empty() or floor_hit.normal.y<.92: continue
			goal.y = floor_hit.position.y
			var d := pony.global_position.distance_squared_to(goal)+absf(offset-side)
			if d>=shortest or not SIZES.clear_floor(pony,goal): continue
			var hit := spot.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(goal+Vector3.UP*.82,spot.global_position+Vector3.UP*.77,1))
			if not hit.is_empty() and hit.collider!=spot and not spot.is_ancestor_of(hit.collider): continue
			shortest = d
			best = goal
	return best

static func face(pony: Node3D, spot: Node3D, owner: String) -> bool:
	var nav := pony.get_node_or_null("Navigator")
	if nav==null or nav.command_owner!=owner: return false
	var aim := spot.global_position+Vector3.UP*.77
	if "face_point" in nav: nav.face_point=aim
	if pony.has_method("face_direction"): pony.face_direction(aim-pony.global_position)
	return true

static func work_at(pony: Node3D, item: Node3D, key: String) -> bool:
	if not is_instance_valid(item): return false
	var nav := pony.get_node_or_null("Navigator")
	if nav==null or nav.command_owner!=key:return false
	if "face_point" in nav: nav.face_point=item.global_position
	if pony.has_method("face_direction"): pony.face_direction(item.global_position-pony.global_position)
	if pony.has_method("set_action_gaze") and pony.get("action_gaze_target")!=item:
		pony.set_action_gaze(item)
		pony.set_meta("companion_focus",{"key":key,"item":weakref(item)})
	return true

static func clear_focus(pony: Node3D,key: String) -> void:
	if not is_instance_valid(pony) or not pony.has_meta("companion_focus"):return
	var focus: Dictionary=pony.get_meta("companion_focus")
	if focus.key!=key:return
	pony.remove_meta("companion_focus")
	if pony.get("action_gaze_target")==focus.item.get_ref():pony.set_action_gaze(null)

static func take(pony: Node3D, spot: Node3D, owner: String) -> bool:
	var nav := pony.get_node_or_null("Navigator")
	if nav==null or pony.has_meta("seating") or pony.has_meta("express_passenger"): return false
	var previous := str(nav.command_owner)
	if not previous.is_empty() and previous!=owner and previous!="rest_after_command" and not previous.begins_with("life:") and not previous.begins_with("day:"): return false
	nav.command_owner = owner
	if nav.command_owner!=owner: return false
	nav.stay()
	return face(pony,spot,owner)

static func release(pony: Node3D, owner: String) -> void:
	clear_focus(pony,owner)
	if not is_instance_valid(pony): return
	var nav := pony.get_node_or_null("Navigator")
	if nav==null or nav.command_owner!=owner: return
	nav.command_owner = ""
	if "face_point" in nav: nav.face_point = Vector3.INF
