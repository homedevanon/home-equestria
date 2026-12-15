extends Node3D
## The distant shell travels light. Bring the interior, couplings and
## collision into the scene together before a visitor can reach the train.
const ROUTE := preload("res://world/express/diagram.gd")
const SHOP := preload("res://world/express/workshop.gd")
const GEAR := preload("res://world/express/running_gear.gd")
const ROOM := preload("res://world/express/fittings.gd")

var spec:Dictionary
var kit:SHOP
var low:MeshInstance3D
var room:ROOM
var wheels:GEAR
var index:int
var length:float
var center:float
var pivot:float
var door_at:float
var flags:Dictionary
var train_id:int

func build(art:SHOP, number:int, unit:int, saved:Dictionary) -> void:
	kit=art
	if number==1 and unit<2:
		kit=SHOP.new(["engine","tender"][unit],.53)
		kit.surface.set_shader_parameter("nightjar",true)
	index=unit
	train_id=number
	flags=saved
	spec=kit.spec
	name=spec.car.key
	low=kit.mount(self,"Passing",1200.,false)
	center=spec.car.center
	length=spec.car.length
	pivot=spec.car.axles
	door_at=-float(spec.car.door) if spec.car.door!=null else INF

func prepare(host:Node,chassis:SHOP,preset:int,ui:Node) -> void:
	if room:return
	room=ROOM.new()
	room.build(self,kit,host,train_id,index,flags,ui)
	room.shadows(preset)
	wheels=GEAR.new()
	wheels.fit(self,index,pivot,chassis,preset<=1)
	low.hide()

func release() -> void:
	if not room:return
	low.show()
	for node:Node in [room,wheels.root]:
		remove_child(node)
		node.queue_free()
	room=null
	wheels=null

func follow(road:ROUTE,d:float,total:float,door:float,eye:Vector3) -> void:
	global_transform=road.pose(d+center,pivot)
	if not room:return
	var gap:=global_position.distance_squared_to(eye)
	room.activate(gap<14.*14.)
	room.door(door)
	wheels.travel(road,d+center,total,true)

func contains(world:Vector3,margin:=.0) -> bool:
	var feet:=to_local(world)
	var near_end:=absf(feet.z)<=length*.5+.016+margin
	if not near_end or (index==0 and feet.z<1.191-margin):return false
	return feet.y>WAY_FOOT and feet.y<3.814 and absf(feet.x)<float(spec.car.width)*.5+.016+margin

const WAY_FOOT := ROUTE.FLOOR-.291

func throat(world:Vector3) -> bool:
	if not is_finite(door_at):return false
	var v:=to_local(world)
	return absf(v.z-door_at)<1.052 and v.x>1.265 and v.x<2.256 and v.y>.849 and v.y<3.291

func platform(offset:float) -> Vector3:
	return to_global(Vector3(offset,ROUTE.FLOOR+.043,door_at))

func free_spot() -> Vector3:
	# A point in the continuous centre aisle, clear of seats and cupboards.
	var z:=clampf(door_at,-length*.5+.995,length*.5-.814) if is_finite(door_at) else (3.586 if index==0 else .0)
	return to_global(Vector3(.094,ROUTE.FLOOR+.063,z))
