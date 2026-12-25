extends RefCounted
## A short trip to a work surface in the same furnished room. Residence
## already knows its bed and stair lanes. Other goals may have a table
## in the way. Search once at the start of a leg, never in the motor tick.
const GRAPH := preload("res://world/buildings/indoor_route_graph.gd")
const STEP := .55
var _space: PhysicsDirectSpaceState3D
var _query := PhysicsShapeQueryParameters3D.new()
var _lift: Vector3
var _tested := {}

func _clear(a: Vector3, b: Vector3) -> bool:
	var key := [a,b]
	if _tested.has(key): return _tested[key]
	_query.transform.origin = a+_lift
	_query.motion = b-a
	var free := GRAPH.sweep(_space,_query)
	if free:
		var gaps := ceili(a.distance_to(b)/.48)
		for i in range(1,gaps):
			var at := a.lerp(b,float(i)/gaps)
			var hit := _space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*.15,at-Vector3.UP*.12,1))
			if hit.is_empty() or hit.normal.y<.92:
				free=false
				break
	_tested[key]=free
	return free

func build(home: Node3D, pony: CharacterBody3D, goal: Vector3) -> PackedVector3Array:
	var origin := pony.global_position
	var path := PackedVector3Array()
	if absf(origin.y-goal.y)>.18 or origin.distance_to(goal)>11. or not home.contains(goal): return path
	_space=pony.get_world_3d().direct_space_state
	var shape := CylinderShape3D.new()
	shape.radius=pony.profile.radius
	shape.height=pony.profile.clearance
	_query.shape=shape
	_query.exclude=[pony.get_rid()]
	_query.collision_mask=1
	_query.margin=.005
	_lift=Vector3.UP*(shape.height*.5+.06)
	if _clear(origin,goal): return path
	var a := home.to_local(origin)
	var b := home.to_local(goal)
	var centre := (a+b)*.5
	var extents := (b-a).abs()*.5+Vector3(2.6,0.,2.6)
	var grid := AStarGrid2D.new()
	var w := ceili(extents.x/STEP)
	var d := ceili(extents.z/STEP)
	grid.region = Rect2i(-w,-d,2*w+1,2*d+1)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var start := Vector2i.ZERO
	var end := Vector2i.ZERO
	var points := {}
	var start_distance := STEP*STEP*3.
	var end_distance := start_distance
	for x in range(-w,w+1):
		for z in range(-d,d+1):
			var cell := Vector2i(x,z)
			grid.set_point_solid(cell,true)
			var pos := Vector3(centre.x+float(x)*STEP,b.y,centre.z+float(z)*STEP)
			if pos.distance_to(Geometry3D.get_closest_point_to_segment(pos,a,b))>2.9: continue
			var at := home.to_global(pos)
			if not home.contains(at): continue
			_query.transform.origin = at+_lift
			_query.motion = Vector3.ZERO
			if not _space.intersect_shape(_query,1).is_empty(): continue
			var support:=_space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*.12,at-Vector3.UP*.14,1))
			if support.is_empty() or support.normal.y<.92: continue
			points[cell]=support.position
			grid.set_point_solid(cell,false)
			if at.distance_squared_to(origin)<start_distance:
				start_distance=at.distance_squared_to(origin)
				start=cell
			if at.distance_squared_to(goal)<end_distance:
				end_distance=at.distance_squared_to(goal)
				end=cell
	if not points.has(start) or not points.has(end): return path
	var cells := grid.get_id_path(start,end)
	if cells.is_empty(): return path
	# The grid only suggests corners. Sweep the full body and check the
	# floor along every leg before handing these points to HouseTravel.
	var route := PackedVector3Array([origin])
	for cell: Vector2i in cells: route.append(points[cell])
	route.append(goal)
	path.append(origin)
	var cursor := 0
	while cursor<route.size()-1:
		var next := route.size()-1
		while next>cursor and not _clear(route[cursor],route[next]): next-=1
		if next==cursor or path.size()>=9: return PackedVector3Array()
		path.append(route[next])
		cursor=next
	return path
