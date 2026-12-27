extends Node
## The homes of Cloudsdale. Each listed house whose floor, bed and door are really there becomes an
## indoor place like every house of the game (home.gd), with its lamps in the hands of the household
## (lamp.gd). The residents' addresses stay in the population's own book (addresses.gd), so they
## survive the unloaded city. Each home is furnished for whoever lives in it, one piece after another
## (rooms.gd). Beside the homes this opens the Weather Factory to walkers (hall.gd) and moves the clock on
## the parents' wall.
const HOME:=preload("res://world/cloudsdale/home.gd")
const HALL:=preload("res://world/cloudsdale/hall.gd")
const LAMP:=preload("res://world/cloudsdale/lamp.gd")
const ROOMS:=preload("res://world/cloudsdale/rooms.gd")
const TICK:=1.
## Furniture for one frame, in microseconds.
const BUDGET:=1800
## Metres from the middle of a home at which its rooms are drawn behind the windows, and behind an open
## door. Further off, and in the houses around the one she is in, there is nothing of them in a frame.
const NEAR:=Vector2(8.5,16.)
const SLACK:=1.5
const GLANCE:=.2
const STREET:=preload("res://world/street_lamps.gd")
var _indoor_body:MeshInstance3D
var city:Node3D
## Id of places.json -> home.gd
var homes:Dictionary={}
var hall:Node3D
## Id -> why it stayed a front door only.
var refused:Dictionary={}
## [hand, where it points at twelve, true for the long one]
var _hands:Array[Array]=[]
var _wait:=.0
## Rooms that still get furniture, the nearest first.
var _moving:Array[Node3D]=[]
var _paint:Shader
var _glance:=0.

var _pending:Array[Node3D]=[]
var _shared:={}

## Direct callers can still request complete homes synchronously.
func open(owner_:Node3D,zone:Node3D)->void:
	begin_open(owner_,zone)
	while not advance_open():pass

## Register and verify every address together. In particular a household
## assignment must see all the homes (including the empty ones).
func begin_open(owner_:Node3D,_body:Node3D)->void:
	set_process(false)
	city=owner_
	var scene:Node3D=city.art()
	var doors:Node=city.part("doors")
	if doors==null:return
	var rows:Dictionary=city.places().get("homes",{})
	var code:=_code(scene,rows)
	if code!="":_paint=city.shader_of(code)
	for id:String in rows:
		var site:=scene.get_node_or_null(str(rows[id].get("node",""))) as Node3D
		var leaf:Node3D=doors.front(id)
		var reason:="no door" if site==null or leaf==null else HOME.proven(city,rows[id],site)
		if reason!="":
			refused[id]=reason
			continue
		var home:=HOME.new()
		home.assign(id,rows[id],site,leaf)
		home.settle(city)
		homes[id]=home
		_find_hands(site)
	_open_hall(scene,doors)
	if not refused.is_empty():push_warning("[cloudsdale] homes left shut: "+", ".join(refused.keys().map(func(id:String)->String:return "%s (%s)"%[id,refused[id]])))
	var people:=get_tree().get_first_node_in_group("pony_populations")
	if people!=null and people.has_method("_assign_houses") and people.get("config")!=null:
		people._assign_houses()
		for home:Node3D in homes.values():home.refresh_population(people)
	_pending.assign(homes.values())
	var camera:=preload("res://world/player_view.gd").camera(self)
	if camera!=null:
		var at:=camera.global_position
		_pending.sort_custom(func(a:Node3D,b:Node3D)->bool:return a.global_position.distance_squared_to(at)<b.global_position.distance_squared_to(at))

## Reuse the room budget and the same lamp shape/material cache. Finish
## one complete home before yielding. No deferred calls outlive the zone.
func advance_open()->bool:
	var deadline:=Time.get_ticks_usec()+BUDGET
	while not _pending.is_empty():
		var home:Node3D=_pending.pop_front()
		LAMP.hang(home,home.site,_shared,city.shader_of,ROOMS.design(home.kind).get("lamp",[]) if _paint!=null else [])
		_furnish(home)
		if Time.get_ticks_usec()>=deadline and not _pending.is_empty():return false
	_shared.clear()
	var eye:=preload("res://world/player_view.gd").camera(self)
	if eye!=null:_moving.sort_custom(func(a:Node3D,b:Node3D)->bool:return a.global_position.distance_squared_to(eye.global_position)<b.global_position.distance_squared_to(eye.global_position))
	set_process(not _hands.is_empty() or homes.values().any(func(home:Node3D)->bool:return is_instance_valid(home.rooms)))
	return true

func close()->void:
	_pending.clear()
	_shared.clear()
	_room_lighting(null)
	for home:Variant in homes.values():
		if not is_instance_valid(home):continue
		home.remove_from_group("house_interiors")
		home.remove_from_group(HOME.ADDRESSES.GROUP)
	homes.clear()
	_moving.clear()
	if is_instance_valid(hall):hall.remove_from_group("public_passages")
	hall=null
	_hands.clear()
	set_process(false)

func house(id:String)->Node3D:
	var found:Variant=homes.get(id)
	return found if is_instance_valid(found) else null

# ---- furniture ----

## The code of a house with a room in it. "" when the art paints in a way this was not written for.
func _code(scene:Node3D,rows:Dictionary)->String:
	for row:Dictionary in rows.values():
		if ROOMS.design(str(row.get("kind",""))).is_empty():continue
		var site:=scene.get_node_or_null(str(row.get("node",""))) as Node3D
		if site!=null:return ROOMS.code_of(site)
	return ""

func _furnish(home:Node3D)->void:
	if _paint==null or not home.settle_in(home._sleepers,_paint):return
	_moving.append(home.rooms)
	if ROOMS.design(home.kind).get("seats",false):return
	# The seats of the list stood for the art's couches and stools.
	for id:String in city.data.seats:
		if not id.begins_with(home.key+"_seat"):continue
		var seat:Node=city.seat_of(id)
		if seat!=null:
			var bench:=seat.get_parent()
			city.remove_child(bench)
			bench.queue_free()

## Pieces for as long as the frame has time. A room is ready when its seats are proven.
func _move_in()->void:
	var began:=Time.get_ticks_usec()
	while not _moving.is_empty() and Time.get_ticks_usec()-began<BUDGET:
		var room:Variant=_moving[0]
		if is_instance_valid(room) and not room.is_queued_for_deletion() and not room.build(city):
			# Its colliders answer in a moment. Meanwhile the next home.
			if room.built():_moving.append(_moving.pop_front())
			if _moving.all(func(r:Variant)->bool:return is_instance_valid(r) and r.built()):return
			continue
		if is_instance_valid(room) and not room.refused.is_empty():push_warning("[cloudsdale] %s: %s"%[room.key,", ".join(room.refused)])
		_moving.pop_front()

## The rooms near the camera are drawn, the others are not. Behind her back a house is furnished again
## when its resident changed.
func _show_rooms()->void:
	var eye:=preload("res://world/player_view.gd").camera(self)
	if eye==null:return
	var at:=eye.global_position
	var receiver:MeshInstance3D
	var in_one:=homes.values().any(func(h:Variant)->bool:return is_instance_valid(h) and h.center().distance_squared_to(at)<100. and h.contains(at))
	for home:Variant in homes.values():
		if not is_instance_valid(home) or not is_instance_valid(home.rooms):continue
		if home.moved and not home.rooms.visible:_furnish(home)
		var far:float=home.center().distance_to(at)-(SLACK if home.rooms.visible else 0.)
		var open_:bool=home.door()!=null and home.door().opening_angle()>.05
		var inside:bool=in_one and home.contains(at)
		if inside:receiver=ROOMS.body_of(home.site)
		home.rooms.near(inside if in_one else far<(NEAR.y if open_ else NEAR.x))
	_room_lighting(receiver)

## Both sides of the wall share one draw. Use the existing indoor layer
## only while the eye is in the room. Leave custom receiver masks alone.
func _room_lighting(body:MeshInstance3D)->void:
	if body==_indoor_body:return
	if is_instance_valid(_indoor_body) and _indoor_body.layers==(1<<16):
		STREET.room_layer(_indoor_body,false)
	_indoor_body=null
	if body!=null and body.layers==1 and STREET.room_layer(body):_indoor_body=body

func _open_hall(scene:Node3D,doors:Node)->void:
	var art:=scene.get_node_or_null("WeatherArt") as Node3D
	var pair:Array=doors.gate("weather-gate-0")
	if art==null or pair.is_empty():
		refused["weather factory"]="no gate"
		return
	var room:=HALL.new()
	for p:Vector3 in [HOME.PLANS.point(room.plan,int(room.plan.inside)),room.plan.front]:
		var at:=art.global_transform*p
		var foot:Dictionary=city._down(at,.4,.4)
		if foot.is_empty() or absf(foot.position.y-at.y)>.15:
			refused["weather factory"]="no floor at the gate"
			room.free()
			return
	room.assign(art,pair[0])
	hall=room

# ---- the clock on the wall ----

func _find_hands(site:Node3D)->void:
	for node:Node in site.get_children():
		if not node is AnimatableBody3D or str(node.get_meta("kind",""))!="clock_hand":continue
		(node as AnimatableBody3D).sync_to_physics=false
		_hands.append([node,node.get_meta("rest",(node as Node3D).transform),str(node.name).contains("minute")])

func _process(delta:float)->void:
	if not _moving.is_empty():_move_in()
	_glance-=delta
	if _glance<=0.:
		_glance=GLANCE
		_show_rooms()
	_wait-=delta
	if _wait>0.:return
	_wait=TICK
	var hour:float=city._hour()
	for row:Array in _hands:
		if not is_instance_valid(row[0]):continue
		var turn:=fposmod(hour,1.) if row[2] else fposmod(hour,12.)/12.
		(row[0] as Node3D).transform=(row[1] as Transform3D)*Transform3D(Basis(Vector3.BACK,-TAU*turn),Vector3.ZERO)
