extends Node3D
## One physical train, identified for its whole circuit. At the exchange
## only its operating diagram changes. Nothing is turned or reparented.
const PATH := preload("res://world/express/diagram.gd")
const KIT := preload("res://world/express/workshop.gd")
const CAR := preload("res://world/express/carriage.gd")
const JOINT := preload("res://world/express/gangway.gd")
const COACHES := ["engine","tender","day0","day1","sleeper","buffet"]
const DRAW := [162.,245.,388.,610.,884.]

var host:Node
var id:int
var road:PATH
var cars:Array[CAR]=[]
var joins:Array[JOINT]=[]
var drive:KIT
var close:=false
var active:=false
var tier:=-1
var wheels:=.0
var chain:=.0
var seconds:=-PATH.LAYOVER
var speed:=.0
var door:=.0
var last_eye:=Vector3.INF
var cabin_flags:Dictionary
var last_moved:=-INF
var last_open:=-1.
var ui:Node

func build(owner_node:Node, number:int, line:PATH, kits:Dictionary, state:Dictionary, inventory:Node) -> void:
	host=owner_node
	id=number
	ui=inventory
	road=line
	cabin_flags=state
	name="Starling" if number==0 else "Nightjar"
	drive=kits.chassis
	for i in COACHES.size():
		var car:=CAR.new()
		car.build(kits[COACHES[i]],id,i,cabin_flags.get_or_add(COACHES[i],{}))
		add_child(car)
		cars.append(car)
		if i>0:
			var connection:=JOINT.new()
			connection.name="Bellows"+str(i)
			add_child(connection)
			connection.build(cars[i-1],car,i-1,kits.links)
			joins.append(connection)
	hide()

static func stock() -> Dictionary:
	var groups:Dictionary={}
	for label:String in COACHES+["links","chassis"]:
		groups[label]=KIT.new(label,.53 if label in COACHES else .0)
	return groups

func _mount(preset:int) -> void:
	preload("res://world/debug/hitch_monitor.gd").mark("train cars")
	for car in cars:car.prepare(host,drive,preset,ui)
	for bridge in joins:bridge.prepare()
	close=true

func _stow() -> void:
	if is_instance_valid(host) and "visits" in host:
		if host.party.which==id:host.party.at_stop()
		host.visits.stow(id)
	for bridge in joins:bridge.release()
	for car in cars:car.release()
	close=false

func assign(line:PATH) -> void:
	if road==line:return
	wheels=fposmod(wheels+road.length,TAU*99999.)
	road=line
	last_moved=-INF

func seek(instant:float,rate:float,opening:float,eye:Vector3,preset:int,pin:=false,jump:=false) -> void:
	seconds=instant
	speed=road.speed(seconds)*rate
	chain=road.distance(seconds)
	door=opening
	var sightline:=eye.distance_to(road.point(chain+8.))
	if not pin and sightline>float(DRAW[preset])+float(32 if active else 0):
		if active:
			if close:_stow()
			hide()
			active=false
		return
	var approaching:=not active
	if approaching:
		show()
		active=true
	var near:=pin or sightline<(74. if close else 58.)
	var change:=close!=near
	if change:
		if near:_mount(preset)
		else:_stow()
	if tier!=preset:
		tier=preset
		for car in cars:
			if car.room: car.room.shadows(preset)
	if not jump and not approaching and not change and is_equal_approx(last_moved,chain) \
			and is_equal_approx(last_open,door) and last_eye.distance_squared_to(eye)<1.:
		return
	last_moved=chain
	last_open=door
	last_eye=eye
	for car in cars:car.follow(road,chain,wheels+chain,door,eye)
	for bridge in joins:bridge.follow(close)
	var reset:=jump or approaching or change
	if close:
		for car in cars:
			if reset or car.global_position.distance_squared_to(eye)<16.*16.:
				car.room.sync_physics()
		for bridge in joins:bridge.surface.force_update_transform()
	if reset:reset_physics_interpolation()

## Moving floor, compartment, and personal space. The actual floor height
## excludes someone walking under a bridge and the hillside beyond it.
func aboard(feet:Vector3,seat:Node3D=null) -> Node3D:
	if not close:return null
	if is_instance_valid(seat):
		for car in cars:
			if car.is_ancestor_of(seat):return car
	for car in cars:
		if car.contains(feet):return car
	for bridge in joins:
		if bridge.contains(feet):return bridge
	return null

func in_door(feet:Vector3) -> bool:
	if not close:return false
	for car in cars:
		if car.throat(feet):return true
	return false

func nearest_door(point:Vector3) -> CAR:
	var chosen:CAR
	var best:=INF
	for i in range(PATH.FIRST_COACH,PATH.LAST_COACH+1):
		var car:=cars[i]
		var gap:=car.platform(1.74).distance_squared_to(point)
		if gap<best:
			chosen=car
			best=gap
	return chosen


func dashboard(wanted:float,slow:bool,brake:bool,bell:float,call:float,clock:float,status:String,button:String,finish:String) -> void:
	if not close:return
	cars[0].room.cab(speed,wanted,slow,brake,bell,call,clock)
	var line:=KIT.station(road.up)
	for car in cars:
		if car.room.ticket:car.room.display(line,status,button,finish)
