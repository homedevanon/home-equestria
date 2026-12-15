extends RefCounted
## Eyes and muzzles are above the walking surface. Test the full room volume
## used for lighting, including authored upstairs rooms and side rooms.
## Keep a short list near one active emitter. Houses are stationary.
const RANGE := 2.0
var _near: Array[Node3D] = []
var _origin := Vector3.INF
var _count := -1
var _expires := 0

func contains(tree: SceneTree, point: Vector3) -> bool:
	if not point.is_finite(): return false
	var count := tree.get_node_count_in_group(&"house_interiors")
	var frame := Engine.get_physics_frames()
	if count != _count or frame >= _expires or point.distance_squared_to(_origin) >= RANGE*RANGE:
		_count = count
		_origin = point
		_expires = frame + Engine.physics_ticks_per_second
		_near.clear()
		for room: Node3D in tree.get_nodes_in_group(&"house_interiors"):
			if not room.has_method(&"contains"): continue
			if room.has_method(&"_reach_squared"):
				var reach := sqrt(float(room._reach_squared())) + RANGE
				if point.distance_squared_to(room.global_position) > reach*reach: continue
			_near.append(room)
	for room: Node3D in _near:
		if not is_instance_valid(room) or not room.is_inside_tree():
			_count = -1
			continue
		if room.contains(point,true): return true
	return false
