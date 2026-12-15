extends RefCounted
## The visual benches are instanced. Give each the same solid slab, back
## and Seat nodes used by the game's chairs. A hit belongs to one bench.
const SEAT := preload("res://world/life/seat.gd")
const WAKE := 64.0
const RELEASE := 98.0
var parent: Node3D
var benches: Array[StaticBody3D] = []
var active := {}
var last := Vector3.INF
var depth: float
var top: float

func _init(site: Node3D, supports: Node3D) -> void:
	parent = Node3D.new()
	parent.name = "Benches"
	site.add_child(parent)
	var poses: PackedFloat32Array = supports.get_meta("bench_poses")
	top = supports.get_meta("bench_height")
	depth = supports.get_meta("bench_depth")
	var width: float = supports.get_meta("bench_width")
	var slab := BoxShape3D.new()
	slab.size = Vector3(width,top+.075,depth)
	var back := BoxShape3D.new()
	back.size = Vector3(width,.51,.14)
	for i in range(0,poses.size(),7):
		var bench := StaticBody3D.new()
		bench.name = "Bench%d" % benches.size()
		bench.collision_mask = 0
		bench.transform = Transform3D(Basis(Vector3.UP,poses[i+3]),Vector3(poses[i],poses[i+1],poses[i+2]))
		_box(bench,slab,Vector3(0,top-slab.size.y*.5,0))
		var upper := StaticBody3D.new()
		upper.name = "SeatUpper"
		upper.collision_mask = 0
		_box(upper,back,Vector3(0,top+.255,-.31))
		bench.add_child(upper)
		parent.add_child(bench)
		benches.append(bench)

static func _box(owner: Node3D, shape: BoxShape3D, center: Vector3) -> void:
	var piece := CollisionShape3D.new()
	piece.shape = shape
	piece.position = center
	owner.add_child(piece)

## Keep all solids for navigation. Only nearby seats participate in the
## player's interaction queries. A sitter keeps both slots through travel.
func focus(eye: Vector3) -> void:
	var local := parent.to_local(eye)
	if local.distance_squared_to(last)<64.: return
	last = local
	if local.length_squared()>540.*540. and active.is_empty(): return
	for bench in benches:
		var d := local.distance_squared_to(bench.position)
		if d < WAKE*WAKE and not active.has(bench):
			var slots := []
			for side in [-1.,1.]:
				var seat := SEAT.new()
				seat.name = "Left" if side<0. else "Right"
				seat.depth = depth
				# The kit's slats face +Z. Seat faces -Z.
				seat.rotation.y = PI
				seat.position = Vector3(.445*side,top,.025)
				bench.add_child(seat)
				slots.append(seat)
			active[bench] = slots
		elif d > RELEASE*RELEASE and active.has(bench):
			var slots: Array = active[bench]
			if not slots[0].free_for() or not slots[1].free_for(): continue
			for seat: Node in slots:
				bench.remove_child(seat)
				seat.queue_free()
			active.erase(bench)
