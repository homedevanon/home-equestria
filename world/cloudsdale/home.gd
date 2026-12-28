extends "res://world/buildings/house_interior.gd"
## A home of Cloudsdale. The art built the house and its lamps, and whoever lives in it has her own
## furniture and paper (rooms.gd). This node tells the game what it asks of every house:
## where the doorway is, what counts as inside, whose bed that is and how to walk from the door to it.
## An empty home is what an empty house is everywhere: its door is not locked, its lamps are dark, and
## a visitor with wings may take the free bed for a night (world/life/night_rest.gd).
const PLANS:=preload("res://world/cloudsdale/room_plans.gd")
const WALK:=preload("res://world/cloudsdale/room_walk.gd")
const ADDRESSES:=preload("res://world/cloudsdale/addresses.gd")
const STAIRS:=preload("res://world/buildings/stair_path_follower.gd")
const BODIES:=preload("res://world/household/surfaces.gd")
const ROOMS:=preload("res://world/cloudsdale/rooms.gd")
## The key of places.json, and the address in the residents' book.
var key:=""
var address:=""
## The design of places.json.
var kind:=""
var plan:Dictionary={}
var site:Node3D
## Only the parents' house has a second floor. awareness_events/thresholds.gd reads both of these.
var loft_y:=0.
var stair_path:Array[Vector3]=[]
var _leaf:Node3D
var _outlines:Array[PackedVector2Array]=[]
var _tops:PackedFloat32Array=[]
var _ground:WALK
var _upper:WALK
var rooms:ROOMS
## Somepony moved in or out since the rooms were furnished.
var moved:=true

func assign(id:String,row:Dictionary,into:Node3D,leaf:Node3D)->void:
	key=id
	address=ADDRESSES.place(id)
	site=into
	_leaf=leaf
	kind=str(row.get("kind",""))
	plan=PLANS.of(kind)
	name="HouseInterior"
	transform=PLANS.frame(kind)
	floor_y=plan.floor
	doorway=plan.door
	approach=plan.front
	door_width=plan.width
	for room:Array in plan.rooms:
		var outline:=PackedVector2Array(room[0])
		var box:=Rect2(outline[0],Vector2.ZERO)
		for p:Vector2 in outline:box=box.expand(p)
		floors.append(box)
		_outlines.append(outline)
		_tops.append(floor_y+float(room[1]))
		_ceiling_y=maxf(_ceiling_y,floor_y+float(room[1]))
	_ground=WALK.new(self,plan)
	if plan.has("loft"):
		loft_y=plan.loft.floor
		_upper=WALK.new(self,plan.loft)
		for p:Vector3 in plan.climb:stair_path.append(p)
		# Her hooves find each tread instead of the smooth slope of a distant walker.
		set_meta("cottage_stairs",true)
	if ADDRESSES.KEPT.has(id):set_meta("reserved_for",ADDRESSES.KEPT[id])
	site.add_child(self)

func _ready()->void:
	furnish_done=true
	_floor_fitted=true
	_furnished=true
	_bed_settled=true
	set_process(false)
	_lay_steps()
	_lay_bed()
	add_to_group("house_interiors")
	add_to_group(ADDRESSES.GROUP)

## The listed floor, bed and step against the real colliders. "" or what is wrong. Asked before the
## home is put up, with the art's own bodies in place.
static func proven(city:Node3D,row:Dictionary,into:Node3D)->String:
	var kind:=str(row.get("kind",""))
	var plan_:=PLANS.of(kind)
	if plan_.is_empty():return "no plan for a house of this kind"
	var frame:=into.global_transform*PLANS.frame(kind)
	var stand:=frame*PLANS.point(plan_,int(plan_.inside))
	var foot:Dictionary=city._down(stand,.4,.4)
	if foot.is_empty() or foot.normal.y<city.SLOPE or absf(foot.position.y-stand.y)>.06:return "no floor behind the door"
	var top:Vector3=frame*(plan_.bed.at+Vector3.UP*float(plan_.bed.top))
	var lie:Dictionary=city._down(top,.4,.4)
	if lie.is_empty() or absf(lie.position.y-top.y)>.12:return "no bed where it is listed"
	if city._down(frame*plan_.front,.8,.8).is_empty():return "no ground in front of the door"
	return ""

## Stands the approach on the street as it really lies.
func settle(city:Node3D)->void:
	var foot:Dictionary=city._down(outside(),.8,.8)
	if not foot.is_empty():approach=to_local(foot.position)

func refresh_population(people:Node)->void:
	if is_instance_valid(people):set_sleepers(people.residents_of(address))

func set_sleepers(ids:Array)->void:
	var now:=ids.duplicate()
	now.sort()
	if now==_sleepers:return
	_sleepers=now
	moved=true

## Her furniture instead of the art's. The same house may get another resident later: then it is
## furnished again. True when there is something to put up (homes.gd does it piece by piece).
func settle_in(who:Array,paint:Shader)->bool:
	moved=false
	var hers:=ROOMS.choice(key,kind,who)
	if hers.is_empty() or (is_instance_valid(rooms) and rooms.key==hers.key):return false
	if is_instance_valid(rooms):
		rooms.near(false)
		remove_child(rooms)
		rooms.queue_free()
	var row:Dictionary=hers.plan
	var spots:Array[Vector2]=[]
	for p:Array in row.points:spots.append(Vector2(p[0],p[1]))
	var narrow:=str(row.bed[3]).begins_with("single")
	plan=plan.merged({"points":spots,"lines":row.lines,"inside":0,"centre":int(row.slots[0]),"slots":row.slots,
		"bed":{"at":Vector3(row.bed[0],floor_y,row.bed[1]),"yaw":rad_to_deg(float(row.bed[2])),"size":Vector2(ROOMS.BEDS[narrow].x,1.94),
		"top":.6,"width":ROOMS.BEDS[narrow].y,"side":Vector2(row.side[0],row.side[1])}},true)
	_ground=WALK.new(self,plan)
	_around_cache.clear()
	var walls:=site.get_node_or_null("Walls")
	for solid:String in ROOMS.design(kind).solids:
		var block:=walls.get_node_or_null(solid) as CollisionShape3D if walls!=null else null
		if block!=null:block.disabled=true
	_lay_bed()
	rooms=ROOMS.new()
	rooms.assign(self,hers,paint)
	add_child(rooms)
	return true

# ---- what the art already did ----

func _furnish_when_ready()->void:pass
func _do_furnish(_gen:int)->void:pass
func _place_bed()->void:pass
func require_welcome_table()->void:set_meta("welcome_table_required",true)

## A pony climbs a step of a tenth of a metre. The stairs up here have higher ones, so a smooth slope
## lies on their noses, as on the stairs of every house. Nobody sees it, everybody walks on it.
func _lay_steps()->void:
	if plan.has("ramp"):
		var row:Dictionary=plan.ramp
		var line:Array=row.line.duplicate()
		line.append(Vector2(line[-1].x,0.))
		var hull:=PackedVector3Array()
		for side:float in [-.5,.5]:
			for p:Vector2 in line:hull.append(Vector3(float(row.x)+side*float(row.width),p.y,p.x))
		_slope("Steps",hull)
	if plan.has("flight"):
		var foot:Vector3=plan.flight.foot
		var head:Vector3=plan.flight.head
		var run:=(head.x-foot.x)/(head.y-foot.y)
		var hull:=PackedVector3Array()
		for side:float in [-.5,.5]:
			var across:=Vector3(0,0,side*float(plan.flight.width))
			for p:Vector3 in [foot,head,head+Vector3.DOWN*.35,foot+Vector3.RIGHT*.35*run]:hull.append(p+across)
		_slope("Flight",hull)

func _slope(label_:String,hull:PackedVector3Array)->void:
	var body:=BODIES.body(self,label_)
	var walls:=site.get_node_or_null("Walls")
	body.set_meta("footstep_surface",walls.get_meta("footstep_surface","stone") if walls!=null else "stone")
	var holder:=CollisionShape3D.new()
	var shape:=ConvexPolygonShape3D.new()
	shape.points=hull
	holder.shape=shape
	body.add_child(holder)

## The bed as the game knows beds (world/life/bed_fit.gd, world/relationships/shared_bed.gd): the
## headboard at -Z, the foot at +Z, its own body with the drawn mattress on top. The listed block of
## the art stood a little higher and belonged to the whole house.
func _lay_bed()->void:
	var row:Dictionary=plan.bed
	var size:Vector2=row["size"]
	var top:=float(row.top)
	if is_instance_valid(bed):
		var old:=bed.get_node_or_null("Solid")
		if old!=null:
			bed.remove_child(old)
			old.queue_free()
	else:
		bed=Node3D.new()
		bed.name="Bed"
	bed.transform=Transform3D(Basis(Vector3.UP,deg_to_rad(float(row.yaw))),row.at)
	bed.set_meta("house",self)
	bed.set_meta("mattress_top",top)
	bed.set_meta("bed_size",Vector3(float(row.get("width",size.x)),1.1,2.1 if row.has("width") else size.y))
	bed.set_meta("side_local",bed.transform.affine_inverse()*Vector3(row.side.x,row.at.y,row.side.y))
	if bed.get_parent()==null:add_child(bed)
	var solid:=BODIES.body(bed,"Solid")
	if row.has("width"):
		# The painted beds of the town (world/interiors/horseville/bed_fitting.gd).
		BODIES.box(solid,Vector3(0,.3,.066),Vector3(size.x,.6,size.y))
		BODIES.box(solid,Vector3(0,.5335,-.979),Vector3(size.x,1.067,.123))
		return
	BODIES.box(solid,Vector3.UP*top*.5,Vector3(size.x,top,size.y))
	var block:=site.get_node_or_null("Walls/"+str(row.solid)) as CollisionShape3D
	if block!=null:block.disabled=true

func ensure_bed(_id:String="")->Node3D:
	return bed if is_instance_valid(bed) else null

func bed_rest(id:String="")->Transform3D:
	if not bed_shared(id):return super(id)
	# Two in one bed lie as far apart as this mattress allows.
	var size:Vector3=bed.get_meta("bed_size")
	var lane:=minf(.48,size.x*.24)*(-1. if _sleepers.find(id)%2==0 else 1.)
	return Transform3D(Basis.looking_at(-bed.global_basis.z,Vector3.UP),bed.to_global(Vector3(lane,float(plan.bed.top),.15)))

# ---- where it is ----

func place_id()->String:return address
func label()->String:return ADDRESSES.label(key)
func door()->Node:return _leaf if is_instance_valid(_leaf) else null

func contains(at:Vector3,_lighting:bool=false)->bool:
	if not at.is_finite():return false
	var p:=to_local(at)
	if p.y<floor_y-.15:return false
	for i:int in _outlines.size():
		if p.y<=_tops[i] and Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),_outlines[i]):return true
	return false

func inside()->Vector3:return to_global(PLANS.point(plan,int(plan.inside)))
func center()->Vector3:return to_global(PLANS.point(plan,int(plan.centre)))

func slots()->Array[Vector3]:
	var points:Array[Vector3]=[]
	for i:int in plan.slots:points.append(to_global(PLANS.point(plan,i)))
	return points

## Her shoulders pass, as at the doors of Horseville. These doors are 1.2 metres wide and more.
func fits(profile:Resource)->bool:
	return door_width>profile.radius*1.4+.06 and float(plan.height)>profile.clearance+.1

## On the steps or under the porch, between the street and the door.
func on_passage(at:Vector3)->bool:
	if not plan.has("ramp") or not at.is_finite():return false
	var p:=to_local(at)
	var row:Dictionary=plan.ramp
	return absf(p.x-float(row.x))<float(row.width)*.5-.1 and p.z>doorway.z+.02 and p.z<minf(approach.z-.5,row.line[0].x+.1) \
		and p.y>approach.y-.3 and p.y<floor_y+.35

## No shop and no queue for a table. The door asks who goes first.
func request_visit(pony:Node3D)->bool:
	return is_instance_valid(pony) and is_inside_tree()

## Whoever may come in stands where any guest of a house stands.
func visit_point(_pony:Node3D)->Vector3:return center()

# ---- walking in it ----

func _level(from:Vector3,to:Vector3)->Vector3:
	return (_upper if _upper!=null and to_local(from).y>loft_y-.6 else _ground).next(from,to)

func local_waypoint(from:Vector3,to:Vector3)->Vector3:
	if stair_path.is_empty():return _ground.next(from,to)
	return STAIRS.waypoint(self,from,to,stair_path,loft_y,floor_y,.24,_level)

func departure_waypoint(_pony:Node3D,at:Vector3,to:Vector3,_memo:Variant=null)->Vector3:
	return local_waypoint(at,to)
