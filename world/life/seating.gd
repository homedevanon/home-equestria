extends Node
## Benches, picnic tables, stumps and logs ponies can sit on with their normal sit posture.
## Seats are found from the props' own geometry, once, when the town is in the world:
## level surfaces 0.25-0.75 m up become seat slabs, the side with a backrest (or away from a
## table top) sets which way a sitter faces. Props whose collision is one big box get
## seat, back and table boxes instead so a pony can rest on the seat itself.
## Sitting: walk to the floor spot in front, hop up, sit. Any stand request (a new walk,
## a command, the living world) makes her stand on the seat, hop down, and go.
const SEAT_PROPS := ["bench_"]
## Props measured by hand (prop-local metres): seats [x, y, z, face_x, face_z], seat slabs and
## the parts a sitter may overlap (backrest, table top) as [centre, size].
const MANUAL := {
	"lyrasbench_": {"seats": [[0.05, 0.543, -0.6, 1, 0], [0.05, 0.543, 0.6, 1, 0]],
		"slabs": [[Vector3(0, 0.2715, -0.05), Vector3(1.0, 0.543, 2.4)]],
		"upper": [[Vector3(-0.62, 0.99, -0.05), Vector3(0.55, 0.88, 2.5)]]},
	"picnictable_": {"seats": [[-0.8, 0.45, 0.88, 0, -1], [0.8, 0.45, 0.88, 0, -1], [-0.8, 0.45, -0.88, 0, 1], [0.8, 0.45, -0.88, 0, 1]],
		"slabs": [[Vector3(0, 0.225, 0.88), Vector3(3.2, 0.45, 0.5)], [Vector3(0, 0.225, -0.88), Vector3(3.2, 0.45, 0.5)]],
		"upper": [[Vector3(0, 0.7, 0), Vector3(3.25, 0.12, 1.22)], [Vector3(0, 0.33, 0), Vector3(0.3, 0.64, 0.9)]]},
}
const CELL := 0.1
const TABLE_DEPTH := 0.45         # a level top narrower than this is the edge of a backrest
const SPACING := 0.95
const BACK_ROOM := 0.42           # metres forward on the seat per unit of body_scale over 1 (_hop_on)
const BED_REST := preload("res://world/relationships/shared_bed.gd")
const BED_MATTRESS := preload("res://world/life/couch/mattress.gd")
const FIT := preload("res://world/life/couch/seat_fit.gd")
const SHAPE := preload("res://world/characters/locomotion/seat_shape.gd")
const POSTURE := preload("res://world/characters/locomotion/pony_posture.gd")
const EDGES := preload("res://world/cloudsdale/edges.gd")
var seats: Array[Node3D] = []
var _ready_done := false
var _tries := 0
var _users := {}   # actor instance id -> {actor, seat, phase, lie_after}
## Why the last sit() or change_shape() was turned down, in words; "" when it was not.
var refusal := ""

func _ready() -> void:
	add_to_group("pony_seating")
	_scan.call_deferred()

## Wait for the town and its collision, then build every seat once.
func _scan() -> void:
	var towns := get_tree().get_nodes_in_group("town_roots")
	if towns.is_empty():
		_tries += 1
		if _tries < 30: get_tree().create_timer(2.0).timeout.connect(_scan)
		return
	for town: Node in towns:
		for node: Node in town.find_children("*", "Node3D", true, false):
			var name := str(node.name)
			var done := false
			for prefix: String in MANUAL:
				if name.begins_with(prefix): _build_manual(node as Node3D, MANUAL[prefix]); done = true; break
			if done: continue
			for prefix: String in SEAT_PROPS:
				if name.begins_with(prefix): _build(node as Node3D, false); break
	# Seat nodes (world/life/seat.gd) placed before this scan ran.
	for seat: Node in get_tree().get_nodes_in_group("pony_seats"):
		if seat not in seats and bool(seat.get("for_ponies") if seat.get("for_ponies") != null else true): seats.append(seat)
	_ready_done = true
	print("[seating] %d seats" % seats.size())

func _build(prop: Node3D, replace: bool) -> void:
	var basis := prop.global_basis.orthonormalized()
	var ax := basis.x; var az := basis.z
	var base_y := prop.global_position.y
	var cells := {}       # Vector2i (world xz / CELL) -> height above base
	var table := {}
	var tall := PackedVector3Array()
	for mi: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.visible: continue
		var xf := mi.global_transform
		var faces := mi.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			var a := xf * faces[i]; var b := xf * faces[i + 1]; var c := xf * faces[i + 2]
			for p in [a, b, c]:
				if p.y - base_y > 0.0: tall.append(p)
			var n := (b - a).cross(c - a)
			if n.length_squared() < 1e-10 or absf(n.normalized().y) < 0.85: continue
			var h := (a.y + b.y + c.y) / 3.0 - base_y
			if h < 0.25 or h > 1.05: continue
			var target := cells if h <= 0.75 else table
			_raster(target, Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z), h)
	# Only a level top as deep as a table is one. The flat top edge of a high backrest also lies over 0.75 m,
	# and the sitter faced it (player issue #30: every town bench was used back to front).
	var table_cells := []
	for component: Array in _components(table):
		if _narrow_side(component, ax, az) >= TABLE_DEPTH: table_cells.append_array(component)
	var added := false
	var bodies: Array = []
	for component: Array in _components(cells):
		# Extent in the prop's own axes.
		var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF); var h := 0.0
		for key: Vector2i in component:
			var w := Vector3((key.x + .5) * CELL, 0, (key.y + .5) * CELL)
			var p := Vector2(w.dot(ax), w.dot(az))
			lo = lo.min(p); hi = hi.max(p); h = maxf(h, cells[key])
		var size := hi - lo + Vector2(CELL, CELL)
		if component.size() * CELL * CELL < 0.12 or minf(size.x, size.y) < 0.25 or maxf(size.x, size.y) < 0.45: continue
		var long_x := size.x >= size.y
		var along := ax if long_x else az
		var across := az if long_x else ax
		var mid2 := (lo + hi) * 0.5
		var centre := ax * mid2.x + az * mid2.y
		centre.y = base_y + h
		var length := maxf(size.x, size.y); var depth := minf(size.x, size.y)
		# Which way to face: toward an adjacent table top, else away from a backrest.
		var facing := 0.0
		for key: Vector2i in table_cells:
			var w := Vector3((key.x + .5) * CELL, 0, (key.y + .5) * CELL) - Vector3(centre.x, 0, centre.z)
			if absf(w.dot(along)) < length * 0.5 and absf(w.dot(across)) < depth * 0.5 + 0.7: facing += signf(w.dot(across))
		if facing == 0.0:
			var back := 0.0
			for p in tall:
				var w := p - centre
				if p.y > centre.y + 0.2 and absf(w.dot(along)) < length * 0.5 and absf(w.dot(across)) < depth * 0.5 + 0.3:
					back += w.dot(across)
			facing = -signf(back) if absf(back) > 0.01 else 1.0
		var forward := (across * signf(facing)).normalized()
		var count := clampi(int(length / SPACING), 1, 4)
		for s in count:
			var offset := (s + 0.5) / count * length - length * 0.5
			var seat := Node3D.new(); seat.name = "Seat%d" % seats.size()
			prop.add_child(seat)
			seat.global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), centre + along * offset)
			seat.set_meta("depth", depth)
			seat.add_to_group("pony_seats")
			seats.append(seat)
		if replace: bodies.append([centre, along, across, length, depth, forward])
	if replace and not bodies.is_empty():
		for body in prop.find_children("Solid", "StaticBody3D", true, false): (body as StaticBody3D).collision_layer = 0
		var solid := StaticBody3D.new(); solid.name = "SeatSolid"; solid.collision_mask = 0
		prop.add_child(solid)
		for b: Array in bodies:
			_box(solid, b[0] - Vector3.UP * 0.04, b[1], b[2], Vector3(b[3], 0.08, b[4]))
			_box(solid, Vector3(b[0].x, (base_y + b[0].y) * 0.5, b[0].z), b[1], b[2], Vector3(b[3] * 0.9, b[0].y - base_y - 0.1, b[4] * 0.6))
		# The rest of the prop (a backrest behind the seat, a table top) stays solid in its own
		# body, which a pony sitting there is allowed to overlap.
		var upper := AABB(); var first := true
		var seat0: Array = bodies[0]
		for p in tall:
			var behind: bool = (p - (seat0[0] as Vector3)).dot(seat0[5] as Vector3) < -float(seat0[4]) * 0.3
			if (p.y - base_y > 0.8 and behind) or (not table_cells.is_empty() and p.y - base_y > 0.66):
				if first: upper = AABB(p, Vector3.ZERO); first = false
				else: upper = upper.expand(p)
		if not first:
			var top := StaticBody3D.new(); top.name = "SeatUpper"; top.collision_mask = 0; prop.add_child(top)
			var shape := BoxShape3D.new(); shape.size = upper.size.max(Vector3(0.05, 0.05, 0.05))
			var col := CollisionShape3D.new(); col.shape = shape; top.add_child(col); col.global_position = upper.get_center()

func _build_manual(prop: Node3D, spec: Dictionary) -> void:
	for body in prop.find_children("Solid", "StaticBody3D", true, false): (body as StaticBody3D).collision_layer = 0
	var solid := StaticBody3D.new(); solid.name = "SeatSolid"; solid.collision_mask = 0; prop.add_child(solid)
	var top := StaticBody3D.new(); top.name = "SeatUpper"; top.collision_mask = 0; prop.add_child(top)
	for part: Array in spec.slabs: _local_box(solid, part[0], part[1])
	for part: Array in spec.upper: _local_box(top, part[0], part[1])
	for s: Array in spec.seats:
		var seat := Node3D.new(); seat.name = "Seat%d" % seats.size(); prop.add_child(seat)
		var at := prop.to_global(Vector3(s[0], s[1], s[2]))
		var forward := prop.global_basis.orthonormalized() * Vector3(s[3], 0, s[4])
		seat.global_transform = Transform3D(Basis.looking_at(forward.normalized(), Vector3.UP), at)
		seat.set_meta("depth", 0.5)
		seat.add_to_group("pony_seats")
		seats.append(seat)

func _local_box(body: StaticBody3D, centre: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new(); shape.size = size
	var col := CollisionShape3D.new(); col.shape = shape; body.add_child(col); col.position = centre

func _box(parent: Node3D, at: Vector3, along: Vector3, across: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new(); shape.size = size
	var col := CollisionShape3D.new(); col.shape = shape; parent.add_child(col)
	col.global_transform = Transform3D(Basis(along, Vector3.UP, across).orthonormalized(), at)

## The shorter side of a group of cells, in metres along the prop's own axes.
static func _narrow_side(component: Array, ax: Vector3, az: Vector3) -> float:
	var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
	for key: Vector2i in component:
		var w := Vector3((key.x + .5) * CELL, 0, (key.y + .5) * CELL)
		var p := Vector2(w.dot(ax), w.dot(az))
		lo = lo.min(p); hi = hi.max(p)
	return minf(hi.x - lo.x, hi.y - lo.y) + CELL

func _raster(target: Dictionary, a: Vector2, b: Vector2, c: Vector2, h: float) -> void:
	var lo := a.min(b).min(c); var hi := a.max(b).max(c)
	for x in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
		for z in range(floori(lo.y / CELL), floori(hi.y / CELL) + 1):
			var p := Vector2((x + .5) * CELL, (z + .5) * CELL)
			if Geometry2D.point_is_inside_triangle(p, a, b, c) or (hi - lo).length() < CELL * 1.5:
				var key := Vector2i(x, z)
				target[key] = maxf(float(target.get(key, 0.0)), h)

func _components(cells: Dictionary) -> Array:
	var out := []; var seen := {}
	for start: Vector2i in cells:
		if seen.has(start): continue
		var group := []; var stack := [start]; seen[start] = true
		while not stack.is_empty():
			var key: Vector2i = stack.pop_back(); group.append(key)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var next: Vector2i = key + d
				if cells.has(next) and not seen.has(next) and absf(float(cells[next]) - float(cells[key])) < 0.05:
					seen[next] = true; stack.append(next)
		out.append(group)
	return out

## Seat nodes (world/life/seat.gd) add and remove themselves as furniture comes and goes.
func register_seat(seat: Node3D) -> void:
	if seat not in seats: seats.append(seat)

func unregister_seat(seat: Node3D) -> void:
	seats.erase(seat)

## The Hayburger's booths (world/buildings/hayburger/hayburger_interior.gd "Booth_*", board #348):
## one pony seat per bench, on its aisle half, facing the table; she walks to the aisle end of
## the bench ("front" meta, the sit() rest's approach and landing spot), hops along onto it and
## sits with the normal sit posture. Built once per room from the booth's own vinyl cushions and
## tabletop and kept in the room's meta. Only the restaurant's customers use them
## (hayburger_customers.gd _take_booth): they are not in `seats`, so free_seat_near never offers
## a booth seat with an approach under the table.
const BOOTH_ALONG := 0.55        # seat centre from the bench centre, towards the aisle (m)
const BOOTH_BACK := 0.06         # nearer the backrest than the cushion centre (m)
const BOOTH_AISLE := 1.68        # the approach spot from the bench centre, past its aisle end (m)
const BOOTH_CUSHION_TOP := 0.075 # half the vinyl cushion's height
const BOOTH_SEAT_FLOOR := 0.405  # the cushion centre above the floor
func booth_seats(room: Node3D) -> Array:
	if not is_instance_valid(room) or not room.is_inside_tree(): return []
	if room.has_meta("dining_seats"):
		var stools: Array = room.get_meta("dining_seats")
		for stool: Node3D in stools: stool.set_meta("front",_front(stool))
		return stools
	if room.has_meta("pony_booth_seats"):
		var cached: Variant = room.get_meta("pony_booth_seats")
		if cached is Array: return cached
	var made: Array = []
	var centre := room.global_position
	for booth: Node in room.find_children("Booth_*", "Node3D", true, false):
		var top: Node3D = null
		var cushions: Array[Node3D] = []
		for child: Node in booth.get_children():
			if not child is Node3D: continue
			if str(child.name).contains("CreamTabletop"): top = child as Node3D
			elif str(child.name).contains("VinylSeat"): cushions.append(child as Node3D)
		if top == null: continue
		for cushion: Node3D in cushions:
			var at := cushion.global_position
			var forward := top.global_position - at
			forward.y = 0.0
			if forward.length() < 0.05: continue
			forward = forward.normalized()
			var along := forward.cross(Vector3.UP).normalized()
			if along.dot(Vector3(centre.x - at.x, 0.0, centre.z - at.z)) < 0.0: along = -along
			var seat := Node3D.new(); seat.name = "PonyBoothSeat"
			booth.add_child(seat)
			var point := at + along * BOOTH_ALONG - forward * BOOTH_BACK
			point.y = at.y + BOOTH_CUSHION_TOP
			seat.global_transform = Transform3D(Basis.looking_at(forward, Vector3.UP), point)
			seat.set_meta("depth", 0.45)
			var floor_at := at + along * BOOTH_AISLE
			floor_at.y = at.y - BOOTH_SEAT_FLOOR
			seat.set_meta("front", floor_at)
			made.append(seat)
	room.set_meta("pony_booth_seats", made)
	return made

## The free player seat nearest `at` within `radius` (any seat node in group "player_seats",
## or a town bench seat), for Anon.
func player_seat_near(at: Vector3, radius: float, who: Object = null, hit_collider: Object = null) -> Node3D:
	var best: Node3D = null
	var best_d := radius
	# Preserve group-first ties. A distant seat cannot win, so only check
	# membership, occupancy and furniture access for nearby contenders.
	var registered: Array = get_tree().get_nodes_in_group("player_seats")
	for pass_index in 2:
		var candidates: Array = registered if pass_index == 0 else seats
		for seat: Node3D in candidates:
			if not is_instance_valid(seat): continue
			var d := seat.global_position.distance_to(at)
			if not (d < best_d) or (pass_index == 1 and seat in registered): continue
			if not _free(seat, who) or (seat.get("for_player") != null and not seat.for_player): continue
			if player_seat_accessible(seat, who, hit_collider): best = seat; best_d = d
	if best == null and hit_collider != null: best = _bed_seat(hit_collider, who)
	return best

## Any bed is a place to lie down and cuddle (dev 2026-09-28): aiming anywhere on it picks its rest,
## installed on first use (world/relationships/shared_bed.gd). Only the bed that was hit counts.
func _bed_seat(hit_collider: Object, who: Object) -> Node3D:
	var bed: Node3D = BED_MATTRESS.bed_of(hit_collider)
	if bed == null or not bed.has_meta("mattress_top"): return null
	var rest: Node3D = BED_REST.for_bed(bed)
	var seats_here: Variant = rest.get("seats") if rest != null else null
	if not seats_here is Array or (seats_here as Array).is_empty(): return null
	var seat: Variant = (seats_here as Array)[0]
	if not is_instance_valid(seat) or not _free(seat, who) or not player_seat_accessible(seat, who, hit_collider): return null
	return seat as Node3D

## A wall hit must never select nearby furniture on its other side. Both the
## target ray and the seated body need a clear route, not merely a nearby cushion.
func player_seat_accessible(seat: Node3D, who: Object, hit_collider: Object = null) -> bool:
	if not is_instance_valid(seat) or not who is Node3D: return false
	var furniture: Node = _furniture(seat)
	# A whole house of Cloudsdale is one body. It can be aimed at, and its walls still count.
	var in_house: bool = seat.has_meta(&"in_house")
	if hit_collider != null and not (hit_collider is Node and (hit_collider == furniture or furniture.is_ancestor_of(hit_collider))): return false
	var camera: Camera3D = preload("res://world/player_view.gd").camera(who)
	var eye: Vector3 = camera.global_position if is_instance_valid(camera) else who.global_position + Vector3.UP * .78
	if eye.distance_to(seat.global_position) > 3.0: return false
	var excludes: Array[RID] = []
	if who is CollisionObject3D: excludes.append(who.get_rid())
	# Ignore furniture for the entire ray, so its backrest cannot hide a wall
	# between a protruding cushion and the seated destination.
	if furniture is CollisionObject3D and not in_house: excludes.append(furniture.get_rid())
	for part: Node in furniture.find_children("*", "CollisionObject3D", true, false): excludes.append(part.get_rid())
	var body_at: Vector3 = Vector3(eye.x, who.global_position.y + .35, eye.z)
	var space: PhysicsDirectSpaceState3D = seat.get_world_3d().direct_space_state
	for segment: Array in [[eye, seat.global_position + Vector3.UP * .12], [body_at, seat.global_position + Vector3.UP * .35]]:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(segment[0], segment[1], 1)
		query.exclude = excludes
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty(): return false
	return true

## The bench under a seat. The seats of Cloudsdale lie beside theirs (city.gd fit()).
func _furniture(seat: Node3D) -> Node:
	var bench: Variant = seat.get_meta(&"set_in") if seat.has_meta(&"set_in") else null
	return bench if is_instance_valid(bench) else seat.get_parent()

# ------------------------------------------------------------------ using seats
func _free(seat: Node3D, actor: Object) -> bool:
	if seat.has_meta(&"table_booking") and seat.has_method("free_for"):return seat.free_for(actor)
	var who: Variant = (seat.get_meta("occupant") if seat.has_meta("occupant") else null)
	return who == null or not is_instance_valid(who) or who == actor

func free_seat_near(at: Vector3, radius: float, actor: Node3D = null) -> Node3D:
	var best: Node3D = null; var best_d := radius
	for seat in seats:
		if not is_instance_valid(seat) or not _free(seat, actor): continue
		var d := seat.global_position.distance_to(at)
		if d < best_d: best = seat; best_d = d
	return best

## The nearest free seat where she can sit that way; null with the nearest seat's reason.
func _seat_for(wish: String, actor: Node3D, radius: float) -> Node3D:
	var near := []
	for seat in seats:
		if not is_instance_valid(seat) or not seat.is_inside_tree() or not _free(seat, actor): continue
		var d := seat.global_position.distance_to(actor.global_position)
		if d < radius: near.append([d, near.size(), seat])
	near.sort()
	refusal = "No free seat nearby"
	for i in mini(12, near.size()):
		var no := str(FIT.resolve(near[i][2], actor, wish).why)
		if no == "":
			refusal = ""
			return near[i][2]
		if i == 0: refusal = no
	return null

func phase(actor: Node3D) -> String:
	return str(_users.get(actor.get_instance_id(), {}).get("phase", ""))

## The seat she is on (climbing on, sitting down or seated), or null (Horseville overhaul, 2026-11-21: her talk is told
## what she sits or lies on: pony_awareness.gd rest_words).
func seat_of(actor: Node3D) -> Node3D:
	var entry: Dictionary = _users.get(actor.get_instance_id(), {})
	if str(entry.get("phase", "")) not in ["climbing", "sitting_down", "seated"] or not is_instance_valid(entry.get("seat")): return null
	return entry.seat

## Walk to a free seat within `radius` and sit on it. False when there is none. rest.shape asks for
## a way of sitting (seat_fit.gd: perch, side, edge, table): a seat that has no room for it is
## refused here, before she sets out. Without it she picks one that fits the seat.
func sit(actor: Node3D, radius: float, seat: Node3D = null, rest: Dictionary = {}) -> bool:
	if not _ready_done: return false
	refusal = ""
	if seat == null: seat = free_seat_near(actor.global_position, radius, actor) if not rest.has("shape") else _seat_for(str(rest.shape), actor, radius)
	if seat == null or not _free(seat, actor) or _users.has(actor.get_instance_id()): return false
	var couch: Variant = (seat.get_meta("couch") if seat.has_meta("couch") else null)
	if is_instance_valid(couch) and couch.opened and rest.is_empty(): return false
	if rest.has("shape"):
		refusal = str(FIT.resolve(seat, actor, str(rest.shape)).why)
		if refusal != "": return false
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return false
	seat.set_meta("occupant", actor)
	var entry := {"actor": actor, "seat": seat, "phase": "approach", "until": Time.get_ticks_msec() + 60000, "posture": str(rest.get("posture", "sit"))}
	entry.merge(rest, true)
	_users[actor.get_instance_id()] = entry
	actor.set_meta("seating", true)
	if not entry.has("front"): entry.front = _front(seat, actor)
	nav.go_to(entry.front, 1)
	return true

## Where she stands to hop on: in front of the seat, further out for a bigger pony (Horseville overhaul, 2026-11-21: at
## the JRHNBR size, 1.35, Lyra never got near enough to the spot a canon-sized pony uses and gave up on the bench).
func _front(seat: Node3D, actor: Node3D = null) -> Vector3:
	if seat.has_meta("aisle"):
		var landing := seat.get_meta("aisle") as Node3D
		if is_instance_valid(landing): return landing.global_position
	if seat.get_meta("floor_sit", false): return seat.global_position
	var scale := maxf(1.0, float(actor.get("body_scale"))) if actor != null and actor.get("body_scale") != null else 1.0
	var behind := FIT.behind(seat, scale)
	if behind.is_finite(): return behind
	var at := seat.global_position - seat.global_basis.z * (float(seat.get_meta("depth", 0.45)) * 0.5 + 0.55 * scale)
	var hit := seat.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.3, at + Vector3.DOWN * 3.0, EDGES.ground_mask(seat)))
	return hit.position if not hit.is_empty() else Vector3(at.x, seat.global_position.y - 0.45, at.z)

const SEATED_EVERY := 6

func _physics_process(_delta: float) -> void:
	if not _lifted.is_empty() and Engine.get_physics_frames() % 12 == 0: _watch_lifted()
	if _users.is_empty(): return   # no keys() copy on the (usual) empty ticks
	for key in _users.keys():
		var entry: Dictionary = _users[key]
		# Check before typing: assigning a freed pony to a Node3D variable is itself an error
		# (5240 "previously freed instance" errors when a seated pony despawned).
		if not is_instance_valid(entry.actor) or not is_instance_valid(entry.seat) \
				or not entry.actor.is_inside_tree() or not entry.seat.is_inside_tree():
			_cancel_approach(entry)
			continue
		var actor: Node3D = entry.actor
		var seat: Node3D = entry.seat
		var nav: Node = actor.get_node_or_null("Navigator")
		if nav == null:
			_release(entry); continue
		if entry.has("owner") and nav.command_owner != entry.owner:
			if entry.phase in ["approach", "climbing", "sitting_down"]:
				_release(entry); continue
			actor.request_posture("stand")
		match entry.phase:
			"approach":
				var front: Vector3 = entry.front if entry.has("front") else _front(seat)   # get() would cast its ray each step
				var reach := 0.6 * maxf(1.0, float(actor.get("body_scale")) if actor.get("body_scale") != null else 1.0)
				var distance := Vector2(actor.global_position.x - front.x, actor.global_position.z - front.z).length()
				var precise: bool = entry.get("at_table",false) and seat.get_meta("floor_sit",false)
				var near := distance < (.31 if precise else reach) and absf(actor.global_position.y - front.y) < .4
				if precise and not near and not nav._has_target and nav.state==nav.State.ARRIVED and nav.arrival_alternative and Time.get_ticks_msec()<=int(entry.until):
					if entry.has("stepping_aside"):
						var peer:Node=entry.stepping_aside.get_ref()
						if is_instance_valid(peer) and peer.indoor_yield.goal.is_finite() and peer.indoor_yield.requester_ref!=null and peer.indoor_yield.requester_ref.get_ref()==nav:continue
						entry.erase("stepping_aside")
						nav.go_to(front,1)
						continue
					var travel:Variant=nav.get("house_travel")
					if int(entry.get("asks",0))<2 and is_instance_valid(travel) and travel.has_method("ask_for_room"):
						var helper:Node=travel.ask_for_room(nav,front)
						if helper!=null:
							entry.stepping_aside=weakref(helper)
							entry.asks=int(entry.get("asks",0))+1
							continue
				if precise and not near and not nav._has_target and distance<=.49 and int(entry.get("inches",0)) < 2:
					entry.inches=int(entry.get("inches",0))+1
					if nav.has_method("command_contact_approach") and nav.command_contact_approach(front):continue
				if near and actor.posture_status().kind == "stand":
					if seat.get_meta("floor_sit", false):
						nav.stay()
						actor.set_meta("seated", true)
						entry.tries = 0
						entry.phase = "sitting_down"
					else: _hop_on(entry, actor, seat)
				elif not nav._has_target and not near and Time.get_ticks_msec() <= int(entry.until) and nav.state not in [nav.State.UNREACHABLE, nav.State.BLOCKED] \
						and int(entry.get("regoes", 0)) < 3 and entry.has("couch") and is_instance_valid(entry.couch) and entry.couch.has_method("exit_fallback"):
					# Thread fix "beds": a bed's walk loses its target for a tick at a doorway inside the
					# house (house travel's handoff, Golden Oak): ask again instead of giving up. Other seats as before.
					entry.regoes = int(entry.get("regoes", 0)) + 1
					nav.go_to(entry.get("front", _front(seat)), 1)
				elif Time.get_ticks_msec() > int(entry.until) or nav.state in [nav.State.UNREACHABLE, nav.State.BLOCKED] or (not nav._has_target and not near):
					_release(entry)
			"sitting_down":
				if seat.get_meta("floor_sit", false) and actor.has_method("face_direction"):
					actor.face_direction(-seat.global_basis.orthonormalized().z)
					if (-actor.global_basis.orthonormalized().z).dot(-seat.global_basis.orthonormalized().z) < .95: continue
				# Landing on the seat takes a tick or two before she counts as supported.
				if actor.request_posture(entry.posture): _seated(entry, actor)
				else:
					entry.tries = int(entry.tries) + 1
					if entry.tries > 90:
						print("[seating] %s could not sit: %s" % [actor.name, actor.posture_status().refusal])
						_hop_off(entry, actor, seat)
			"seated":
				if actor.get("_held"):
					_lift(entry); continue
				if entry.has("sitting"):
					# She leaves from the crouch she landed in, without standing on the seat first.
					if actor.posture.requested != entry.posture:
						if actor.posture.seat.gathered(FIT.GATHERED): _hop_off(entry, actor, seat)
					elif (Engine.get_physics_frames() + int(key)) % 30 == 0: _shift(entry, actor, seat)
					continue
				# Seated ponies are asked whether someone wants them up every SEATED_EVERY ticks
				# (staggered), not every tick: posture_status() builds a dictionary per seated pony
				# (performance overhaul 2026-11-21: seating 10 -> 57 us a step as a town settled).
				# A request to stand is answered at most 0.1 s later. Rollback: SEATED_EVERY = 1.
				if SEATED_EVERY > 1 and (Engine.get_physics_frames() + int(key)) % SEATED_EVERY != 0: continue
				var status: Dictionary = actor.posture_status()
				if actor.get("_held") or status.requested != entry.posture:
					# Someone wants her up: stand on the seat, then hop down in front of it.
					if actor.get("_held"): _lift(entry)
					elif status.kind == "stand" and status.settled: _hop_off(entry, actor, seat)

## Taken up from her seat. Let go again right over it she comes to stand on top of it, where no
## route starts: she hops down in front of it, as when she gets up by herself.
var _lifted := {}   # actor instance id -> {actor, seat, since}
func _lift(entry: Dictionary) -> void:
	if not entry.has("couch") and not entry.seat.get_meta("floor_sit", false):
		_lifted[entry.actor.get_instance_id()] = {"actor": entry.actor, "seat": entry.seat, "since": 0}
	_release(entry)

func _watch_lifted() -> void:
	for key in _lifted.keys():
		var row: Dictionary = _lifted[key]
		if not is_instance_valid(row.actor) or not is_instance_valid(row.seat) or not row.actor.is_inside_tree() or not row.seat.is_inside_tree() or _users.has(key):
			_lifted.erase(key); continue
		var actor: Node3D = row.actor
		var seat: Node3D = row.seat
		if actor.get("_held") or (actor.get("flight") != null and actor.flight.active()):
			row.since = 0; continue
		var off := actor.global_position - seat.global_position
		if Vector2(off.x, off.z).length() > 1.1 or absf(off.y) > 1.2:
			_lifted.erase(key); continue
		if not actor.is_on_floor() or actor.motion_paused: continue
		if row.since == 0: row.since = Time.get_ticks_msec(); continue
		if Time.get_ticks_msec() - int(row.since) < 700: continue
		_lifted.erase(key)
		# Beside it on the floor she needs no help.
		if off.y < -.15 or not _free(seat, actor): continue
		var entry := {"actor": actor, "seat": seat, "phase": "seated", "until": 0, "posture": "sit"}
		seat.set_meta("occupant", actor)
		_users[key] = entry
		actor.set_meta("seating", true)
		actor.set_meta("seated", true)
		_hop_off(entry, actor, seat)

func _seated(entry: Dictionary, actor: Node3D) -> void:
	if actor.get("posture") != null:
		# No drifting into a lie-down on a bench.
		entry.lie_after = actor.posture.lie_after_seconds
		actor.posture.lie_after_seconds = 1e9
	entry.phase = "seated"
	preload("res://world/audio/interaction_sounds.gd").play_at(actor, "prop_rest")

## Set straight down on her seat's rest (Anon carried her to a bed and laid her beside him there,
## shared_bed.gd place_guest): no walk and no hop, she lies down where she was put. False when she is
## not this seat's approaching user.
func seat_at_rest(actor: Node3D) -> bool:
	var entry: Dictionary = _users.get(actor.get_instance_id(), {})
	if entry.is_empty() or str(entry.phase) != "approach" or not is_instance_valid(entry.seat): return false
	var seat: Node3D = entry.seat
	var rest: Transform3D = entry.get("rest", Transform3D(seat.global_basis.orthonormalized(), seat.global_position + Vector3.UP * 0.02))
	actor.get_node("Navigator").stay()
	actor.set_meta("seated", true)
	actor.motion_paused = false
	actor.reset_motion(rest)
	entry.tries = 0
	entry.phase = "sitting_down"
	return true

## Hop onto her seat from where she stands now, her walk to its front having stalled close by
## (shared_bed.gd _hop_when_stalled; the seat's hop_clear still decides). True once she climbs.
func hop_from_here(actor: Node3D) -> bool:
	var entry: Dictionary = _users.get(actor.get_instance_id(), {})
	if entry.is_empty() or str(entry.phase) != "approach" or not is_instance_valid(entry.seat): return false
	if actor.posture_status().kind != "stand": return false
	entry.front = actor.global_position
	_hop_on(entry, actor, entry.seat)
	return str(entry.phase) == "climbing"

## Another way of sitting on the seat she is on, without getting up. False with `refusal` set.
func change_shape(actor: Node3D, wish: String) -> bool:
	var entry: Dictionary = _users.get(actor.get_instance_id(), {})
	refusal = "She is not sitting on a seat"
	if str(entry.get("phase", "")) != "seated" or not is_instance_valid(entry.seat): return false
	# A restaurant booth, a couch and a meal keep the plain sit.
	refusal = "There is only one way to sit here"
	if not entry.has("sitting"): return false
	var found := FIT.resolve(entry.seat, actor, wish)
	refusal = str(found.why)
	if refusal != "": return false
	refusal = actor.posture.seat.take(found.shape)
	if refusal == "": entry.shift_at = Time.get_ticks_msec() + int(SHIFT_SECONDS.y * 2000.0)   # asked for: she keeps it a while
	return refusal == ""

## How she sits, for her own words about herself; "" for the plain sit.
func manner(actor: Node3D) -> String:
	var entry: Dictionary = _users.get(actor.get_instance_id(), {})
	if str(entry.get("phase", "")) != "seated" or actor.get("posture") == null: return ""
	match str(actor.posture.seat.shape):
		"side_l", "side_r": return "leaning on one hip with your hind legs to the side"
		"edge": return "with your forelegs hanging over the front of it"
		"table39", "table31": return "with your chin and forelegs resting on the table"
	return ""

## Nobody sits still for long: every minute or so she shifts to another way that fits this seat.
const SHIFT_SECONDS := Vector2(45.0, 110.0)
func _shift(entry: Dictionary, actor: Node3D, seat: Node3D) -> void:
	var now := Time.get_ticks_msec()
	if not entry.has("shift_at") or now < int(entry.shift_at):
		if not entry.has("shift_at"): entry.shift_at = now + int(randf_range(SHIFT_SECONDS.x, SHIFT_SECONDS.y) * 1000.0)
		return
	entry.shift_at = now + int(randf_range(SHIFT_SECONDS.x, SHIFT_SECONDS.y) * 1000.0)
	var open := FIT.shapes(seat, actor)
	open.erase(str(actor.posture.seat.shape))
	if not open.is_empty(): actor.posture.seat.take(open.pick_random())

## How she sits on an ordinary seat: as asked, or her own pick of what fits. A caller with its own
## rest (couch, bed, washroom) or a meal at a table keeps the plain sit.
func _settle_shape(entry: Dictionary, actor: Node3D, seat: Node3D) -> void:
	if entry.has("couch") or entry.has("rest") or entry.posture != "sit" or seat.get_meta("floor_sit", false): return
	var shape := ""
	if entry.has("shape"):
		shape = FIT.resolve(seat, actor, str(entry.shape)).shape
		if shape != "": entry.shift_at = Time.get_ticks_msec() + int(SHIFT_SECONDS.y * 2000.0)
	if shape == "" and not entry.get("at_table", false): shape = FIT.pick(seat, actor, seats)
	if shape == "": return
	entry.sitting = shape
	entry.rest = FIT.rest(seat, actor)

func _hop_on(entry: Dictionary, actor: Node3D, seat: Node3D) -> void:
	if entry.has("couch"):
		if not is_instance_valid(entry.couch): _release(entry); return
		if not entry.couch.hop_clear(actor, actor.global_position, entry.rest.origin): return
	_settle_shape(entry, actor, seat)
	entry.phase = "climbing"
	actor.set_meta("seated", true)
	actor.get_node("Navigator").stay()
	actor.motion_paused = true
	var start := actor.global_position
	var start_rotation := actor.global_basis.get_rotation_quaternion()
	var rest: Transform3D = entry.get("rest", Transform3D(seat.global_basis.orthonormalized(), seat.global_position + Vector3.UP * 0.02))
	# A bigger pony sits further forward: her back and rump reach further behind her hips (2026-11-22 play test: Lyra at
	# JRHNBR, 1.35, sat with her back in the bench's backrest; fine at canon size). Couches give their own rest.
	if not entry.has("rest") and not seat.get_meta("floor_sit", false):
		var grown := maxf(0.0, (float(actor.get("body_scale")) if actor.get("body_scale") != null else 1.0) - 1.0)
		rest.origin += -seat.global_basis.orthonormalized().z * grown * BACK_ROOM
	for upper in _furniture(seat).find_children("SeatUpper", "StaticBody3D", false, false): actor.add_collision_exception_with(upper)
	# The actor, contacts and ownership transitions all use physics ticks.
	# Avoid advancing a whole hop at once after a slow rendered frame.
	var gather: RefCounted = null
	if entry.has("sitting"):
		POSTURE.of(actor)
		gather = SHAPE.Hop.new(actor, entry.sitting, FIT.GATHERED, true)
	else: gather = SHAPE.across(actor)
	entry.hop = gather
	var tween := create_tween().bind_node(actor).set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	entry.tween = tween
	tween.tween_method(func(t: float):
		if gather != null: gather.pose(t)
		actor.global_position = start.lerp(rest.origin, t) + Vector3.UP * sin(PI * t) * 0.3 * actor.body_scale
		# Up first and over the lip after, so no hoof drags through the seat's front.
		if entry.has("sitting"): actor.global_position.y += (rest.origin.y - start.y) * t * (1.0 - t)
		# Rotations only: a scaled seat (or pony) basis cannot be slerped.
		actor.global_basis = Basis(start_rotation.slerp(rest.basis.get_rotation_quaternion(), t)), 0.0, 1.0, 0.5)
	tween.tween_callback(func():
		actor.motion_paused = false
		# Only a fitted pony seat has a folded pose to keep. Spike sits here too, without one.
		var folded: Array[Transform3D] = []
		if entry.has("sitting"): folded.assign(actor.corrected_pose)
		actor.reset_motion(rest)
		entry.tries = 0
		entry.phase = "sitting_down"
		if not entry.has("sitting"):
			if gather != null: gather.end()
			return
		actor.corrected_pose = folded
		if actor.posture.land(entry.sitting, FIT.GATHERED): _seated(entry, actor)
		else: entry.erase("sitting")
		gather.end())

func _hop_off(entry: Dictionary, actor: Node3D, seat: Node3D) -> void:
	if seat.get_meta("floor_sit", false):
		_release(entry); return
	if entry.has("couch") and is_instance_valid(entry.couch):
		var floor_at: Vector3 = preload("res://world/life/couch/exit_space.gd").find_exit(actor, seat, entry.front, actor.profile.clearance, actor.profile.radius)
		# Thread fix "beds": where her 0.45 m x size route footprint finds no floor beside a bed (from
		# x1.7) find_exit fell back to the mattress itself and she hopped in place, standing on the
		# bed for good; the bed measures again with her real capsule (shared_bed.gd exit_size).
		# Other furniture, and every floor spot found before, as before.
		if entry.couch.has_method("exit_size") and (not floor_at.is_finite() or bool(entry.couch.call("exit_on_bed", floor_at))):
			var size: Vector2 = entry.couch.exit_size(actor)
			floor_at = preload("res://world/life/couch/exit_space.gd").find_exit(actor, seat, entry.front, size.y, size.x)
			# Still none (a princess at Hoers): the floor she came up from, or the bed's side marker.
			if (not floor_at.is_finite() or bool(entry.couch.call("exit_on_bed", floor_at))) and entry.couch.has_method("exit_fallback"):
				var fallback: Vector3 = entry.couch.exit_fallback(actor)
				if fallback.is_finite(): floor_at = fallback
		var clear: bool = floor_at.is_finite() and entry.couch.hop_clear(actor, actor.global_position, floor_at)
		# A bed: a measured exit whose hop is blocked (furniture between) is not the only way down.
		if not clear and entry.couch.has_method("exit_fallback"):
			var way_down: Vector3 = entry.couch.exit_fallback(actor)
			if way_down.is_finite() and entry.couch.hop_clear(actor, actor.global_position, way_down):
				floor_at = way_down; clear = true
		if not clear: return
		entry.front = floor_at
	entry.phase = "leaving"
	var unfold: RefCounted = SHAPE.Hop.new(actor, entry.sitting, FIT.GATHERED, false) if entry.has("sitting") else SHAPE.across(actor)
	entry.hop = unfold
	actor.motion_paused = true
	var start := actor.global_position
	var land: Vector3 = entry.get("front", _front(seat))
	# The actor, contacts and ownership transitions all use physics ticks.
	# Avoid advancing a whole hop at once after a slow rendered frame.
	var tween := create_tween().bind_node(actor).set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	entry.tween = tween
	tween.tween_method(func(t: float):
		if unfold != null: unfold.pose(t)
		actor.global_position = start.lerp(land, t) + Vector3.UP * (sin(PI * t) * 0.25 * actor.body_scale + (maxf(0.0, start.y - land.y) * t * (1.0 - t) if entry.has("sitting") else 0.0)), 0.0, 1.0, 0.45)
	tween.tween_callback(func():
		actor.motion_paused = false
		actor.reset_motion(Transform3D(actor.global_basis, land + Vector3.UP * 0.02))
		_release(entry))

func _release(entry: Dictionary) -> void:
	var actor: Variant = entry.actor
	var seat: Variant = entry.seat
	var tween: Variant = entry.get("tween")
	if tween != null and tween.is_valid(): tween.kill()
	if entry.get("hop") != null: entry.hop.end()
	if is_instance_valid(seat) and (seat.get_meta("occupant") if seat.has_meta("occupant") else null) == actor: seat.remove_meta("occupant")
	if is_instance_valid(actor):
		actor.remove_meta("seating")
		actor.remove_meta("seated")
		actor.motion_paused = false
		if entry.get("posture", "sit") == "lie_down": actor.sleeping = false
		if actor.is_inside_tree() and is_instance_valid(seat) and seat.get_parent() != null:
			for upper in _furniture(seat).find_children("SeatUpper", "StaticBody3D", false, false): actor.remove_collision_exception_with(upper)
		if entry.has("lie_after") and actor.get("posture") != null: actor.posture.lie_after_seconds = entry.lie_after
		# At shutdown a freed seat can outlive its room, and a detached
		# actor has no valid global pose. Only recover during play.
		if actor.is_inside_tree() and (not is_instance_valid(seat) or entry.phase == "climbing"):
			actor.request_posture("stand")
			if entry.has("front") and not actor.get("_held"):
				actor.reset_motion(Transform3D(actor.global_basis, entry.front))
	# A freed actor cannot supply its instance ID.
	for key in _users.keys():
		if is_same(_users[key], entry): _users.erase(key); break

## Disappearing actors and room teardown cancel travel. Extensions
## observing _release must not diagnose a path failure from a detached
## transform. Keep the original climb and seat phases for their cleanup.
func _cancel_approach(entry: Dictionary) -> void:
	if entry.get("phase") == "approach": entry.phase = "cancelled"
	_release(entry)


func _exit_tree() -> void:
	for entry in _users.values(): _cancel_approach(entry)
