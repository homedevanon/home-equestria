extends RefCounted
## Ways round the furniture of the pub's one big room. house_routing.gd asks for the next turn
## through the room's "cottage_paths" meta; its own chest-high test passes under a table top, so a
## pony walked from the wall seats into the arm table and stood there. The stops are clear aisle
## floor, also with the pool and card tables in place.
const GRAPH := preload("res://world/buildings/indoor_route_graph.gd")
const STOPS: Array[Vector3] = [
	Vector3(-6.1,0.,1.),Vector3(-6.,0.,3.6),Vector3(-5.6,0.,5.9),Vector3(-3.8,0.,6.),Vector3(-1.9,0.,5.5),Vector3(-1.9,0.,3.4),Vector3(-1.9,0.,1.),Vector3(-4.6,0.,1.),
	Vector3(-4.6,0.,-1.5),Vector3(-.6,0.,-1.6),Vector3(1.9,0.,-3.4),Vector3(1.9,0.,.4),Vector3(6.3,0.,.5),Vector3(6.3,0.,-3.),Vector3(4.,0.,-4.05),
	Vector3(4.2,0.,1.3),Vector3(4.2,0.,4.8),Vector3(8.7,0.,.9),Vector3(9.,0.,4.9)]
## Above the edge of the low stage, up to an ear.
const FOOT := .24
const HEAD := 1.2
const BODY := .36
const SLIM := .25
const KEEP := 500
var _open := {}
var _recent := {}
var _wide := PhysicsShapeQueryParameters3D.new()
var _slim := PhysicsShapeQueryParameters3D.new()


func _init() -> void:
	for pair: Array in [[_wide,BODY],[_slim,SLIM]]:
		var capsule := CapsuleShape3D.new()
		capsule.radius = pair[1]
		capsule.height = HEAD-FOOT
		pair[0].shape = capsule
		pair[0].collision_mask = 1


func reset() -> void:
	_open.clear()
	_recent.clear()


func _swept(home: Node3D, a: Vector3, b: Vector3, query: PhysicsShapeQueryParameters3D) -> bool:
	var level: float = home.global_position.y+(FOOT+HEAD)*.5
	query.transform.origin = Vector3(a.x,level,a.z)
	query.motion = Vector3(b.x-a.x,0.,b.z-a.z)
	return GRAPH.sweep(home.get_world_3d().direct_space_state,query)


func waypoint(home: Node3D, start: Vector3, goal: Vector3) -> Vector3:
	if not home.is_inside_tree() or not home.contains(goal) or not home.contains(start): return Vector3.INF
	var key := Vector4(snappedf(start.x,.15),snappedf(start.z,.15),snappedf(goal.x,.15),snappedf(goal.z,.15))
	var now := Time.get_ticks_msec()
	if _recent.has(key) and now-int(_recent[key][0])<KEEP: return _recent[key][1]
	if _recent.size()>64: _recent.clear()
	var next := _next(home,start,goal)
	_recent[key] = [now,next]
	return next


func _next(home: Node3D, start: Vector3, goal: Vector3) -> Vector3:
	if _swept(home,start,goal,_wide): return goal
	var points: Array[Vector3] = [start,goal]
	for stop: Vector3 in STOPS: points.append(home.to_global(stop))
	var fixed := func(a: Vector3, b: Vector3) -> bool:
		var i := points.find(a)
		var j := points.find(b)
		if i<2 or j<2:
			# She may be standing close beside a bench, or be on her way to one.
			return _swept(home,a,b,_wide) or _swept(home,a,b,_slim)
		var edge := Vector2i(mini(i,j),maxi(i,j))
		if not _open.has(edge): _open[edge] = _swept(home,a,b,_wide)
		return _open[edge]
	var next: Vector3 = GRAPH.next(points,fixed)
	# No way known: the plain straight walk, as before.
	return Vector3.INF if next.is_equal_approx(start) else next
