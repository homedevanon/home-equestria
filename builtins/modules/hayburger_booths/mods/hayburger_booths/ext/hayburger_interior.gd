extends "res://world/buildings/hayburger/hayburger_interior.gd"
## Hayburger Booths: the room's four built-in booths are replaced by the user's Blender booths
## (user 2026-12-02): a long booth (6 seats) in each entrance-side spot and two single booths
## (2 seats each) with a 1 m gap in each back spot, centred where the old booth stood.
##
## Each bench gets its own collision, measured from the bench mesh: a seat block up to the
## SitSpot height and the backrest ("SeatUpper", which a seated pony may overlap). Every SitSpot
## empty in the model becomes a real seat (world/life/seat.gd) for ponies and for Anon (E),
## facing the table. Seats are ordered from the bench's open end (towards the middle aisle) to
## the wall; ponies get on and off at that end (ext/seating.gd), sliding along to deeper seats.
## Everything is kept in room coordinates: the runtime moves the room into the building after
## build(), so world positions are worked out when they are used.

const HB_LONG := preload("res://mods/hayburger_booths/models/long_booth.glb")
const HB_SINGLE := preload("res://mods/hayburger_booths/models/single_booth.glb")
const HB_SEAT := preload("res://world/life/seat.gd")
const HB_OLD_X := 4.05          # the old booths' centres (room x, both sides)
const HB_FRONT_Z := 3.75        # entrance-side spot
const HB_REAR_Z := 1.55         # back spot
const HB_SINGLE_WIDTH := 1.23
const HB_GAP := 1.0             # between the two single booths (user 2026-12-02)
const HB_FRONT_REACH := 0.5     # the floor spot a pony gets on from, past the bench's open end (m)
const HB_BACK_ABOVE := 0.25     # mesh above the seat by this much is backrest (m)


func _build_booths() -> void:
	var benches: Array = []
	var step := (HB_SINGLE_WIDTH + HB_GAP) * 0.5
	for side: float in [-1.0, 1.0]:
		var label := "Left" if side < 0 else "Right"
		# The right-hand long booth turns round so its condiments sit on the wall side, like the old ones.
		_hb_booth(HB_LONG, "Long_" + label, Vector3(side * HB_OLD_X, 0, HB_FRONT_Z), side > 0, benches)
		_hb_booth(HB_SINGLE, "Single_%s_Aisle" % label, Vector3(side * (HB_OLD_X - step), 0, HB_REAR_Z), false, benches)
		_hb_booth(HB_SINGLE, "Single_%s_Wall" % label, Vector3(side * (HB_OLD_X + step), 0, HB_REAR_Z), false, benches)
	set_meta("hb_benches", benches)
	add_to_group("hb_rooms")
	var count := 0
	for bench: Node in benches: count += (bench.get_meta("hb_seats") as Array).size()
	print("[hayburger_booths] %d booths, %d benches, %d seats" % [_dining.get_child_count(), benches.size(), count])


func _hb_booth(scene: PackedScene, label: String, at: Vector3, turn: bool, benches: Array) -> void:
	var booth := Node3D.new()
	booth.name = "HBBooth_" + label
	_dining.add_child(booth)
	var model: Node3D = scene.instantiate()
	model.name = "Model"
	model.position = at
	if turn: model.rotation.y = PI
	booth.add_child(model)
	var to_room := global_transform.affine_inverse()
	# The table: only its pedestal is solid, as before (heads and hooves go under the top).
	_hb_body(booth, "TablePedestal", at + Vector3(0, 0.36, 0), Vector3(0.2, 0.72, 0.2))
	var spots: Array[Vector3] = []
	for node: Node in model.find_children("SitSpot*", "Node3D", true, false):
		spots.append((to_room * (node as Node3D).global_transform).origin)
	var out := -signf(at.x) if absf(at.x) > 0.01 else 1.0     # towards the middle aisle (room x 0)
	var n := 0
	for mesh: Node in model.find_children("Bench*", "MeshInstance3D", true, false):
		var mi := mesh as MeshInstance3D
		if mi.mesh == null: continue
		var xf := to_room * mi.global_transform
		var faces := mi.mesh.get_faces()
		if faces.is_empty(): continue
		var box := AABB(xf * faces[0], Vector3.ZERO)
		for p: Vector3 in faces: box = box.expand(xf * p)
		var mine: Array[Vector3] = []
		for spot: Vector3 in spots:
			if spot.z > box.position.z - 0.05 and spot.z < box.end.z + 0.05 and spot.x > box.position.x - 0.05 and spot.x < box.end.x + 0.05: mine.append(spot)
		if mine.is_empty(): continue
		var top := 0.0
		for spot: Vector3 in mine: top += spot.y
		top /= mine.size()
		var back_lo := INF
		var back_hi := -INF
		for p: Vector3 in faces:
			var q := xf * p
			if q.y > top + HB_BACK_ABOVE: back_lo = minf(back_lo, q.z); back_hi = maxf(back_hi, q.z)
		var toward := signf(at.z - box.get_center().z)        # +1: the table is at +z of this bench
		var bench := Node3D.new()
		bench.name = "Bench%d" % n
		n += 1
		booth.add_child(bench)
		var seat_lo := box.position.z
		var seat_hi := box.end.z
		if back_lo < back_hi:
			if toward > 0: seat_lo = back_hi
			else: seat_hi = back_lo
			_hb_body(bench, "SeatUpper", Vector3(box.get_center().x, box.end.y * 0.5, (back_lo + back_hi) * 0.5),
				Vector3(box.size.x, box.end.y, back_hi - back_lo))
		_hb_body(bench, "BenchSeat", Vector3(box.get_center().x, top * 0.5, (seat_lo + seat_hi) * 0.5),
			Vector3(box.size.x, top, maxf(seat_hi - seat_lo, 0.1)))
		var end_x := box.end.x if out > 0 else box.position.x
		mine.sort_custom(func(a: Vector3, b: Vector3) -> bool: return absf(a.x - end_x) < absf(b.x - end_x))
		var seats: Array = []
		for i in mine.size():
			var spot: Vector3 = mine[i]
			var seat: Node3D = HB_SEAT.new()
			seat.name = "Seat%d" % i
			seat.transform = Transform3D(Basis.looking_at(Vector3(0, 0, toward), Vector3.UP), spot)
			seat.set_meta("hb_room", self)
			seat.set_meta("hb_bench", bench)
			seat.set_meta("front_local", Vector3(end_x + out * HB_FRONT_REACH, 0.0, spot.z))
			# Deeper seats: on at the open end's seat, then along past each seat on the way.
			if i > 0: seat.set_meta("scoot_local", mine.slice(0, i))
			bench.add_child(seat)
			seats.append(seat)
		bench.set_meta("hb_seats", seats)
		bench.set_meta("hb_booth", booth)
		benches.append(bench)


func _hb_body(parent: Node3D, node_name: String, centre: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = centre
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)
