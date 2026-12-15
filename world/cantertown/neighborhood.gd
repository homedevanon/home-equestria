extends Node3D
## The street furniture, house controls and doors share one address in world
## space. Only the door, effects and furniture nodes are made on approach.
const DIR := "res://world/cantertown/homes/"
const PLAN := "res://world/cantertown/plots.json"
const FRONT := preload("res://world/cantertown/facades.gd")
const ROOMS := preload("res://world/household/room.gd")
const LIGHT_RIG := preload("res://world/cantertown/room_light.gd")
const RESIDENCE := preload("res://world/cantertown/residence.gd")
const ENTER := 3.36
const LEAVE := 5.91
const VIEW := 4370.
const CELL := 32.
const ART := preload("res://world/painting/painting_registry.gd")

class Address:
	var id: String
	var design: String
	var swatch: int
	var pose: Transform3D
	var inverse: Transform3D
	var origin: Vector3
	var half: Vector3
	var closed: ConcavePolygonShape3D
	var collision: CollisionShape3D
	var level := -1
	var lit := true
	var record: Dictionary

	func _init(house: Dictionary) -> void:
		record=house
		id=house.id
		design=house.key
		swatch=int(house.tint)
		var turn:=Basis(Vector3.UP,house.angle)
		pose=Transform3D(turn,Vector3(house.origin[0],house.grade,house.origin[1]))
		origin=Vector3(house.at[0],house.grade+house.top*.5,house.at[1])
		inverse=Transform3D(turn,origin).affine_inverse()
		half=Vector3(house.size[0],house.top,house.size[1])*.5

	func distance_to(at: Vector3) -> float:
		return ((inverse*at).abs()-half).max(Vector3.ZERO).length_squared()

	func install(street: Node3D) -> void:
		closed=load(DIR+design+"_guard.res")
		var wall:=StaticBody3D.new()
		wall.name="Block%d"%street.get_child_count()
		wall.transform=pose
		wall.collision_mask=0
		wall.set_meta("house",id)
		collision=CollisionShape3D.new()
		collision.shape=closed
		wall.add_child(collision)
		street.add_child(wall)

	func roof(only:bool)->void:
		if not collision:return
		collision.shape=closed.get_meta("roof") if only else closed

var homes: Array[Address]=[]
var cells: Dictionary={}
var index: Dictionary={}
var sites: Dictionary={}
var facades: RefCounted
var furnished: Dictionary={}
var addresses: Dictionary={}
var visiting: Dictionary={}
var palace:Node3D
var saved: Dictionary={}
var templates: Dictionary={}
var pending: Dictionary={}
var warmed_frame:=-1
var radius_scale:=1.
var previous:=Vector3.INF
var last_approach:=Vector3.INF
var near: Array=[]
var last_cell:=Vector2i.MAX
var last_quality:=-1
var minute:=-1
var clock:Node
var ui:Node
var solid:=true
var graphics:=true

func install(court:Node3D,physical:bool,visible_city:bool)->void:
	solid=physical
	graphics=visible_city
	name="Homes"
	court.add_child(self)
	clock=get_node_or_null("/root/TimeOfDay")
	if solid:add_to_group("cantertown_homes")
	var catalogue:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(PLAN))
	for p:Dictionary in catalogue.sites:
		sites[p.key]=p
	var stop:=Node3D.new()
	stop.name="Closed"
	add_child(stop)
	for record:Dictionary in catalogue.homes:
		var h:=Address.new(record)
		index[h.id]=h
		homes.append(h)
		var cell:=_cell(h.origin)
		if not cells.has(cell):cells[cell]=[]
		cells[cell].append(h)
		if solid:h.install(stop)
	if graphics:facades=FRONT.new(self,homes)

static func _cell(v:Vector3)->Vector2i:
	return Vector2i(floori(v.x/CELL),floori(v.z/CELL))

func _bind()->void:
	if is_instance_valid(ui) and ui.is_inside_tree():return
	var controls:=get_tree().get_first_node_in_group("house_controls")
	if not controls:return
	ui=controls.inventory
	for room:Node in furnished.values():
		room.bind_inventory(ui)

func _request(key:String)->void:
	if graphics and not templates.has(key):pending[key]=true

func _finish(key:String)->void:
	pending.erase(key)
	if templates.has(key):return
	warmed_frame=Engine.get_process_frames()
	templates[key]=load(DIR+key+"_close.scn")

func _nearby(position_in_town:Vector3)->void:
	var cell:=_cell(position_in_town)
	if cell==last_cell:return
	last_cell=cell
	near=[]
	for x in range(-1,2):
		for z in range(-1,2):
			near.append_array(cells.get(cell+Vector2i(x,z),[]))
	for p:Address in near:
		if p.distance_to(position_in_town)<20.*20.:_request(p.design)

func residence(place: String, population: Node) -> Node3D:
	if not index.has(place): return null
	if not addresses.has(place):
		var house:=RESIDENCE.new()
		addresses[place]=house
		house.assign(self,index[place],population)
	var dwelling:=addresses[place] as Node3D
	if is_instance_valid(population):dwelling.refresh_population(population)
	return dwelling

func prepare_house(h:Address)->void:
	if furnished.has(h.id) or not solid:return
	_open(h)
	last_approach=Vector3.INF
	previous=Vector3.INF
	if facades:facades.flush()

func _open(h:Address)->void:
	_finish(h.design)
	var home:Node3D=templates[h.design].instantiate()
	home.transform=h.pose
	home.name="Home%d"%get_child_count()
	home.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(home)
	var room:=ROOMS.new()
	room.name="Fittings"
	home.add_child(room)
	if not saved.has(h.id):saved[h.id]={}
	room.setup(home,h.id,saved[h.id],ui)
	var swatch:Color=FRONT.COLORS[h.swatch]
	for draw:MeshInstance3D in home.get_children().filter(func(n:Node)->bool:return n is MeshInstance3D):
		if draw.name=="Outside":draw.set_instance_shader_parameter("paint",swatch)
	for k:String in room.rows:
		var o:Dictionary=room.rows[k]
		if o.action in ["door","window","shutter"] and (o.get("exterior",false) or o.action!="door"):
			for p:Dictionary in room.parts[k]:
				if p.kind!="pane":p.node.set_instance_shader_parameter("paint",swatch)
	h.roof(true)
	furnished[h.id]=room
	if solid:
		var dwelling:=residence(h.id,get_tree().get_first_node_in_group("pony_populations"))
		dwelling.attach_room(room)
		if graphics:LIGHT_RIG.new().install(home,room,dwelling)
	if facades:facades.show(h,-1)

func _shut(h:Address,force:=false)->bool:
	var room:Node=furnished[h.id]
	var dwelling:Node3D=addresses.get(h.id)
	if not force and (room.busy() or (dwelling!=null and dwelling.reserved())):return false
	if dwelling!=null:dwelling.detach_room()
	furnished.erase(h.id)
	h.roof(false)
	var light_on:bool=room.light_groups.is_empty()
	for lights:Array in room.light_groups.values():
		for id:String in lights:
			if room.active(id):light_on=true
	h.lit=light_on
	if light_on:room.state.erase("#dark")
	else:room.state["#dark"]=true
	room.art.free()
	if saved[h.id].is_empty():saved.erase(h.id)
	return true

func _tick()->void:
	if furnished.is_empty() or not clock:return
	var m:=int(clock.hours*60)+int(clock.day)*1440
	if m==minute:return
	minute=m
	for room:Node in furnished.values():room.clock_tick()

func _approach(p: Vector3) -> bool:
	_bind()
	_tick()
	if last_approach.distance_squared_to(p)<.343*.343 and visiting.is_empty():return false
	last_approach=p
	var changed:=false
	# Retain a loaded house while the player is seated or using an instrument,
	# even when a camera is temporarily elsewhere.
	for id:String in furnished.keys():
		var h:Address=index[id]
		if h.distance_to(p)<LEAVE*LEAVE:
			visiting.erase(id)
			continue
		if _shut(h):
			visiting.erase(id)
			changed=true
		else:visiting[id]=true
	if p.length_squared()>495.*495.:return changed
	_nearby(p)
	for h:Address in near:
		if furnished.has(h.id):continue
		var d:=h.distance_to(p)
		if d<ENTER*ENTER:
			_open(h)
			changed=true
		elif d<17.*17.:_request(h.design)
	return changed

func focus(eye:Vector3,quality:=3)->void:
	var p:=to_local(eye)
	var d:=p.length_squared()
	var enter:=solid and (d<495.*495. or not furnished.is_empty())
	var dirty:=false
	if enter:dirty=_approach(p)
	if not graphics:return
	# A scene with hundreds of embedded mesh resources needs the main
	# rendering thread. Prepare one nearby design at a time between moves.
	if not pending.is_empty() and d<605.*605. and warmed_frame!=Engine.get_process_frames():
		_finish(pending.keys()[0])
	if d>900.*900.:
		pending.clear()
		templates.clear()
	if d>VIEW*VIEW:
		if facades.visible:
			facades.display(false)
			previous=Vector3.INF
		return
	if not facades.visible:facades.display(true)
	var step:=1.5 if d<570.*570. else 22. if d<825.*825. else 117.
	if not dirty and previous.distance_squared_to(p)<step*step and last_quality==quality:return
	radius_scale=[.438,.624,.787,1.,1.17][clampi(quality,0,4)]
	previous=p
	last_quality=quality
	var mid:=19.*radius_scale
	var street:=104.*radius_scale
	for h:Address in homes:
		if furnished.has(h.id):continue
		var sq:=h.distance_to(p)
		if sq<mid*mid:facades.show(h,2)
		elif sq<street*street:facades.show(h,1)
		else:facades.show(h,0)
	facades.flush()

func snapshot()->Dictionary:
	var rows:={}
	for id:String in saved:
		var row:Dictionary=saved[id]
		if row.is_empty():continue
		rows[id]=row.duplicate(true)
	if palace:palace.snapshot(rows)
	return rows

static func _read_row(row:Dictionary)->Dictionary:
	# No scene paths or node references come from a checkpoint.
	var clean:={}
	for k:Variant in row:
		if not k is String or k.length()>100 or clean.size()>=780:continue
		var v:Variant=row[k]
		if v is bool:clean[k]=v
		elif (v is int or v is float) and is_finite(float(v)) and absf(float(v))<100000000:
			clean[k]=int(v)
		elif v is String and v.length()<=180:
			if k.begins_with("sheet/") and ART.valid_art_id(v):clean[k]=v
			if k.begins_with("@") and ART.is_art(v):clean[k]=v
	return clean

func restore(doc:Variant,at:Vector3,inventory:Node=null)->void:
	for id:String in furnished.keys():_shut(index[id],true)
	visiting.clear()
	saved.clear()
	if inventory:ui=inventory
	for h:Address in homes:
		h.lit=true
		if doc is Dictionary and doc.get(h.id) is Dictionary:
			var clean:=_read_row(doc[h.id])
			h.lit=not bool(clean.get("#dark",false))
			if not clean.is_empty():saved[h.id]=clean
		if facades and h.level>=0:facades.show(h,-1)
	previous=Vector3.INF
	last_approach=Vector3.INF
	focus(at,last_quality if last_quality>=0 else 3)
	if palace:palace.restore(doc,at,ui,_read_row)
