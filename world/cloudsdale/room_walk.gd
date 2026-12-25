extends RefCounted
## The way across one listed room (room_plans.gd): straight where her own body fits through, else by
## the listed points. Which points see each other is known beforehand, so a question costs a few
## sweeps however many points there are. Walls, furniture and an open door count as they stand now.
const HALF:=.34
const TIGHT:=.22
const TALL:=1.45
## Low enough to feel a stool, high enough to pass a doorstep and the first tread of a stair.
const LIFT:=.86
## A place at a table or a bed lies closer to it than a body in the open.
const SLACK:=.3
const KEEP_MS:=2000
## A walk asks for the same corner many times on her way to it.
const ANSWER_MS:=220
var home:Node3D
var points:=PackedVector3Array()
var _next:Array[PackedInt32Array]=[]
var _goals:Dictionary={}
var _answers:Dictionary={}
var _shape:=CapsuleShape3D.new()
var _query:=PhysicsShapeQueryParameters3D.new()

func _init(owner_:Node3D,plan:Dictionary)->void:
	home=owner_
	for p:Vector2 in plan.points:
		points.append(Vector3(p.x,float(plan.floor),p.y))
		_next.append(PackedInt32Array())
	for pair:Array in plan.lines:
		_next[pair[0]].append(pair[1])
		_next[pair[1]].append(pair[0])
	_shape.height=TALL
	_query.shape=_shape
	_query.collision_mask=1

## Everything here is in the frame of the room, only the sweep is in the world.
func clear(a:Vector3,b:Vector3)->bool:
	if absf(a.y-b.y)>.7:return false
	var from:=home.to_global(a)
	var way:=home.to_global(Vector3(b.x,a.y,b.z))-from
	var length:=way.length()
	if length<.02:return true
	var space:=home.get_world_3d().direct_space_state
	_query.transform=Transform3D(Basis.IDENTITY,from+Vector3.UP*LIFT)
	for radius:float in [HALF,TIGHT]:
		_shape.radius=radius
		_query.motion=Vector3.ZERO
		# She may already stand against a table. Then only what lies ahead counts.
		if not space.intersect_shape(_query,1).is_empty():continue
		_query.motion=way
		var part:=space.cast_motion(_query)
		return part.size()==2 and length*(1.-part[0])<=SLACK
	return false

## Metres from every point to the goal, by the listed lines.
func _metres(goal:Vector3)->PackedFloat32Array:
	var key:=goal.snapped(Vector3.ONE*.05)
	var known:Dictionary=_goals.get(key,{})
	var now:=Time.get_ticks_msec()
	if not known.is_empty() and now<int(known.until):return known.far
	var far:=PackedFloat32Array()
	far.resize(points.size())
	far.fill(INF)
	var open:Array[int]=[]
	for i:int in points.size():
		if not clear(points[i],goal):continue
		far[i]=points[i].distance_to(goal)
		open.append(i)
	while not open.is_empty():
		var best:=0
		for i:int in open.size():
			if far[open[i]]<far[open[best]]:best=i
		var at:int=open.pop_at(best)
		for other:int in _next[at]:
			var d:=far[at]+points[at].distance_to(points[other])
			if d>=far[other]-.001:continue
			far[other]=d
			if not other in open:open.append(other)
	if _goals.size()>24:_goals.clear()
	_goals[key]={"far":far,"until":now+KEEP_MS}
	return far

func next(from:Vector3,to:Vector3)->Vector3:
	if not from.is_finite() or not to.is_finite():return to
	var a:=home.to_local(from)
	var b:=home.to_local(to)
	var question:=[a.snapped(Vector3.ONE*.08),b.snapped(Vector3.ONE*.05)]
	var said:Array=_answers.get(question,[])
	var now:=Time.get_ticks_msec()
	if not said.is_empty() and now<int(said[1]):return home.to_global(said[0]) if (said[0] as Vector3).is_finite() else to
	var corner:=_corner(a,b)
	if _answers.size()>64:_answers.clear()
	_answers[question]=[corner,now+ANSWER_MS]
	return home.to_global(corner) if corner.is_finite() else to

## The next listed point on the way, or INF for straight on.
func _corner(a:Vector3,b:Vector3)->Vector3:
	if clear(a,b):return Vector3.INF
	var far:=_metres(b)
	var order:Array[Vector2]=[]
	for i:int in points.size():
		var gap:=Vector2(points[i].x-a.x,points[i].z-a.z).length()
		# Standing on a point, the next one on the way is wanted.
		if gap>.12 and is_finite(far[i]):order.append(Vector2(gap+far[i],i))
	if order.is_empty():return Vector3.INF
	order.sort()
	for row:Vector2 in order:
		var p:=points[int(row.y)]
		if clear(a,p):return p
	# Pressed into a corner: the nearest listed point, and her own body feels the way there.
	var near:=points[int(order[0].y)]
	for row:Vector2 in order:
		var p:=points[int(row.y)]
		if p.distance_squared_to(a)<near.distance_squared_to(a):near=p
	return near
