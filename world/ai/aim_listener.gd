extends RefCounted
## Who Anon is talking at, from his crosshair (Anon 2026-11-30: "a beam is fired from the player's
## pov/crosshair and picks whatever pony it hits/is closest to ... too often do i speak at a pony and
## somepony far off gets it"). Replaces the old 22 degree / 6.1 m gaze cone.
##
## 1. A ray from the camera through the screen centre: the first pony body it hits is the one.
## 2. Else the pony closest to that beam: the smallest angle off it, after her body's half width is
##    taken off (a beam through her flank counts as dead on), within AIM_TOLERANCE, nearer first on
##    a tie. Walls between them rule her out (awareness.can_hear's clear path).

## Beam length. Earshot still decides who can hear at all (pick_listener).
const AIM_RANGE := 25.0
## Widest miss still called "aimed at her".
const AIM_TOLERANCE := deg_to_rad(25.0)
## A firm aim (the beam hits her, or misses by at most this much) beats the pony he talked with last;
## a looser one does not (in a crowd some pony is always within 25 degrees, and a reply to his partner
## must still reach her, tools/test_addressee.gd).
const FIRM_AIM := deg_to_rad(8.0)

## Whether the last aimed() pick was firm.
static var last_firm := false
## About half a pony's body, from her listen point.
const BODY_HALF_WIDTH := 0.5


## characters: the director's {id: {node, ...}}; awareness: its pony_awareness.gd node.
static func aimed(head: Node3D, characters: Dictionary, awareness: Object) -> String:
	last_firm = false
	if not is_instance_valid(head) or not head.is_inside_tree(): return ""
	var eye: Vector3 = head.global_position
	var forward: Vector3 = -head.global_basis.z.normalized()
	var by_node := {}
	for id: String in characters:
		var node: Variant = characters[id].node
		if node != null and is_instance_valid(node) and node.has_method("listen_point"): by_node[node] = id
	var hit := _ray_hit(head, eye, forward, by_node)
	if hit != "":
		last_firm = true
		return hit
	var best := ""
	var best_angle := AIM_TOLERANCE
	var best_distance := INF
	for node: Variant in by_node:
		var to: Vector3 = (node.listen_point() as Vector3) - eye
		var along := to.dot(forward)
		if along <= 0.05 or to.length() > AIM_RANGE: continue
		var off := maxf((to - forward * along).length() - BODY_HALF_WIDTH, 0.0)
		var angle := atan2(off, along)
		if angle > best_angle or (is_equal_approx(angle, best_angle) and to.length() >= best_distance): continue
		if not awareness.can_hear(node, head, AIM_RANGE): continue
		best = by_node[node]; best_angle = angle; best_distance = to.length()
	last_firm = best != "" and best_angle <= FIRM_AIM
	return best


## The pony whose body the crosshair ray hits first, or "" (nothing, or a wall/ground first).
static func _ray_hit(head: Node3D, eye: Vector3, forward: Vector3, by_node: Dictionary) -> String:
	var world := head.get_world_3d()
	if world == null: return ""
	var query := PhysicsRayQueryParameters3D.create(eye, eye + forward * AIM_RANGE)
	query.collide_with_areas = false
	var exclude: Array[RID] = []
	var up: Node = head
	while up != null:  # not Anon's own body
		if up is CollisionObject3D: exclude.append((up as CollisionObject3D).get_rid())
		up = up.get_parent()
	query.exclude = exclude
	var result := world.direct_space_state.intersect_ray(query)
	if result.is_empty(): return ""
	var node: Node = result.get("collider") as Node
	while node != null:
		if by_node.has(node): return str(by_node[node])
		node = node.get_parent()
	return ""
