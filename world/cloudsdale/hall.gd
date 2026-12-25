extends "res://world/buildings/house_interior.gd"
## The rotunda of the Weather Factory with the mixing room behind it. Its gate has two leaves, and the
## streets end at the portico. HouseTravel takes a pony through as through any door. It is no home:
## it stands in no address book, has no bed and no pin of its own on the map.
const PLANS:=preload("res://world/cloudsdale/room_plans.gd")
const WALK:=preload("res://world/cloudsdale/room_walk.gd")
var plan:Dictionary=PLANS.FACTORY
var _leaf:Node3D
var _outlines:Array[PackedVector2Array]=[]
var _tops:PackedFloat32Array=[]
var _ground:WALK

func assign(art:Node3D,leaf:Node3D)->void:
	_leaf=leaf
	name="FactoryHall"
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
	_ceiling_y=_tops[0]
	_ground=WALK.new(self,plan)
	art.add_child(self)

func _ready()->void:
	furnish=false
	furnish_done=true
	_floor_fitted=true
	_furnished=true
	_bed_settled=true
	set_process(false)
	add_to_group("public_passages")

func _place_bed()->void:pass
func _furnish_when_ready()->void:pass
func require_welcome_table()->void:pass
func ensure_bed(_id:String="")->Node3D:return null
func place_id()->String:return "landmark:cloudsdale_weather_factory_hall"
func label()->String:return "Cloudsdale Weather Factory"
func door()->Node:return _leaf if is_instance_valid(_leaf) else null
func inside()->Vector3:return to_global(PLANS.point(plan,int(plan.inside)))
func center()->Vector3:return to_global(PLANS.point(plan,int(plan.centre)))
func fits(profile:Resource)->bool:return door_width>profile.radius*2.+.08 and float(plan.height)>profile.clearance+.1

func slots()->Array[Vector3]:
	var points:Array[Vector3]=[]
	for i:int in plan.slots:points.append(to_global(PLANS.point(plan,i)))
	return points

func contains(at:Vector3,_lighting:bool=false)->bool:
	if not at.is_finite():return false
	var p:=to_local(at)
	if p.y<floor_y-.15:return false
	for i:int in _outlines.size():
		if p.y<=_tops[i] and Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),_outlines[i]):return true
	return false

func local_waypoint(from:Vector3,to:Vector3)->Vector3:
	return _ground.next(from,to)
