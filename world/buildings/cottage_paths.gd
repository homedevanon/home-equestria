extends RefCounted
## A furnished cottage knows where to turn around its tables. Cache only
## edges between fixed stops. The two moving endpoints always get checked.
const GRAPH := preload("res://world/buildings/indoor_route_graph.gd")
const BODY := .45
const HEIGHT := 1.20
var _turns: Array[Vector3] = []
var _open := {}
var _last_angle := -1.
var _sweep := PhysicsShapeQueryParameters3D.new()
var _height: float
var _line := PackedVector3Array()
var _distance := PackedFloat32Array()
var _main_top := 0.
var _upper_exit := 0
var _space: PhysicsDirectSpaceState3D

func _init(home: Node3D, plan: RefCounted) -> void:
	var capsule := CapsuleShape3D.new()
	capsule.height = HEIGHT
	capsule.radius = BODY
	_sweep.shape = capsule
	_sweep.collision_mask = 1
	# Horizontal clearance, just above the highest sloping floor. Footing
	# under the pony is checked independently by the live walk grid.
	var origin := home.to_global(Vector3.UP*float(home.floor_y))
	_height = origin.y+HEIGHT*.5+.05+maxf(.084,plan.level[-1])
	var axes := home.global_basis.orthonormalized()
	var points: Array[Vector2] = []
	points.assign(plan.hubs)
	points.append(plan.entry)
	if plan.loft!=null:
		points.append_array(plan.loft.bends)
		# Store the walking line once in world space. Never insert an upper
		# point into the ground floor's horizontal visibility graph.
		var route: Array[Vector3] = plan.loft.stair.duplicate()
		_upper_exit = route.size()-1
		_main_top = origin.y+float(plan.loft.height)
		route.append_array(plan.loft.transit.slice(0,-1))
		route.append_array(plan.loft.balcony)
		for step in route:
			var next := origin+axes*step
			_distance.append(0. if _line.is_empty() else _distance[-1]+_line[-1].distance_to(next))
			_line.append(next)
	if plan.turn_in.is_finite(): points.append(plan.turn_in)
	if plan.passage.is_finite():
		points.append(plan.passage)
		points.append(plan.passage-plan.normal*.43)
		points.append(plan.passage+plan.normal*.43)
	for p: Dictionary in plan.pieces:
		if not p.has("walk"): continue
		points.append(p.stand)
		if p.has("via"): points.append(p.walk[1])
	for point in points:
		var duplicate := false
		for q in _turns:
			if Vector2(q.x-point.x,q.z-point.y).length_squared()<.001:
				duplicate = true
				break
		if duplicate: continue
		var y: float = plan.wing_lift_at(point)
		_turns.append(Vector3(point.x,y,point.y))
	for i in _turns.size():
		_turns[i] = origin+axes*_turns[i]

# During one synchronous solve, Dijkstra expands a source in a single run.
# Jolt intersect_shape reads the initial shape pose, never its motion. Reuse
# only that test for this source. Each different motion still gets its cast.
var _jolt: bool = ProjectSettings.get_setting_with_override("physics/3d/physics_engine") == "Jolt Physics"
var _origin := Vector2.INF
var _free := false
var _failed_from := Vector3.INF
var _failed_to := Vector3.INF


# A route's local Dictionary belongs to the caller. Retain it only during
# each synchronous call, including the ordinary furniture fallback. This
# memo only stores directed nonfixed edges. The bilateral fixed table wins.
var _borrowed := false
var _legs := {}
var _revision := 0

func cottage_segment(home: Node3D, start: Vector3, goal: Vector3, journal: Dictionary) -> Vector3:
	var saved := _legs
	var was_borrowed := _borrowed
	_borrowed = true
	_legs = journal
	var answer: Vector3 = home.local_waypoint(start,goal)
	_borrowed = was_borrowed
	_legs = saved
	return answer

func _validate_legs(angle: float) -> void:
	var body := _sweep.shape as CapsuleShape3D
	if body == null:
		_legs.clear()
		_borrowed = false
		return
	var state := [_space, _revision, angle, _height, body, body.radius, body.height, body.margin,
		_sweep.transform.basis, _sweep.margin, _sweep.collision_mask, _sweep.exclude,
		_sweep.collide_with_bodies, _sweep.collide_with_areas]
	if not _legs.has("state") or _legs["state"] != state:
		_legs.clear()
		_legs["state"] = state

func _clear(a: Vector3,b: Vector3) -> bool:
	var key := Vector4(a.x,a.z,b.x,b.z)
	if _open.has(key): return _open[key]
	# The direct check immediately before GRAPH.next already failed.
	if a==_failed_from and b==_failed_to: return false
	_sweep.transform.origin = Vector3(a.x,_height,a.z)
	_sweep.motion = Vector3(b.x-a.x,0.,b.z-a.z)
	var fixed := a in _turns and b in _turns
	if _borrowed and not fixed and _legs.has(key): return _legs[key]
	var ok := false
	if _jolt:
		var origin := Vector2(a.x,a.z)
		if origin!=_origin:
			_origin = origin
			_free = _space.intersect_shape(_sweep,1).is_empty()
		if _free:
			var sweep := _space.cast_motion(_sweep)
			ok = sweep.size()==2 and sweep[0]>=.9999
	else:
		ok = GRAPH.sweep(_space,_sweep)
	if fixed:
		_open[key] = ok
		_open[Vector4(b.x,b.z,a.x,a.z)] = ok
	elif _borrowed:
		_legs[key] = ok
	return ok

func reset() -> void:
	_revision += 1
	_open.clear()

# Progress along the three-dimensional line also distinguishes the two
# floors directly above one another. Keep the turns on both landings.
func _progress(at: Vector3) -> float:
	var gap := INF
	var along := 0.
	for i in range(1,_line.size()):
		var p := Geometry3D.get_closest_point_to_segment(at,_line[i-1],_line[i])
		var ds := p.distance_squared_to(at)
		if ds<gap:
			gap = ds
			along = _distance[i-1]+p.distance_to(_line[i-1])
	if at.y<_line[0].y+.88 and (gap>.36*.36 or along<.08 and gap>.15*.15): return -1.
	# The second bed can be over the middle of the first flight. Approach
	# it from the landing even if the nearest tread is just below it.
	if at.y>=_main_top-.15 and (gap>.29*.29 or along<_distance[_upper_exit]-.94):
		return _distance[-1]+1. if _line[-1].y<=_main_top+.12 else _distance[_upper_exit+1]
	return along

func _upstairs(start: Vector3, goal: Vector3) -> Vector3:
	var a := _progress(start)
	var b := _progress(goal)
	if a<0.: return _ground(start,goal if b<0. else _line[0])
	if b>a:
		for i in _line.size():
			if _distance[i]>a+.135 and _distance[i]<b+.015: return _line[i]
	else:
		for i in range(_line.size()-1,-1,-1):
			if _distance[i]<a-.135 and _distance[i]>b-.015: return _line[i]
	return _ground(start,goal) if b<0. else goal

func launch(start: Vector3, goal: Vector3) -> Vector3:
	if _line.is_empty(): return Vector3.INF
	if start.y<_main_top-.75 and goal.y>=_main_top-.35: return _line[0]
	if start.y>=_main_top-.35 and goal.y<_main_top-.75: return _line[_upper_exit]
	return Vector3.INF

func flight(takeoff: Vector3) -> PackedVector3Array:
	var result := _line.slice(0,_upper_exit+1)
	if takeoff==_line[_upper_exit]: result.reverse()
	# Ease off the floor and pass the lip before putting hooves down.
	for i in result.size():
		result[i] += Vector3.UP*(.19 if i==0 or i==result.size()-1 else .30)
	return result

func waypoint(home: Node3D, start: Vector3, goal: Vector3) -> Vector3:
	var door: Node3D = home.door()
	var angle := door.rotation.y if door!=null else 0.
	if not is_equal_approx(angle,_last_angle):
		_open.clear()
		_last_angle = angle
	_space = home.get_world_3d().direct_space_state
	if _borrowed: _validate_legs(angle)
	# Stay aligned until the whole body has cleared the first newel, even
	# when the leading hooves are already on the ground floor.
	if not _line.is_empty() and (maxf(start.y,goal.y)>_line[0].y+.20 or start.distance_squared_to(_line[1])<.62*.62):
		return _upstairs(start,goal)
	return _ground(start,goal)

func _ground(start: Vector3, goal: Vector3) -> Vector3:
	_origin = Vector2.INF
	_failed_from = Vector3.INF
	if _clear(start,goal): return goal
	_failed_from = start
	_failed_to = goal
	var points: Array[Vector3] = [start,goal]
	for via in _turns:
		if via.distance_squared_to(start)>.0004 and via.distance_squared_to(goal)>.0004:
			points.append(via)
	var next := GRAPH.next(points,_clear)
	return next if next!=start else Vector3.INF
