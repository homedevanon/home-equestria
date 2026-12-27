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
const HITCH := preload("res://world/debug/hitch_monitor.gd")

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
		var next_shape:Shape3D=closed.get_meta("roof") if only else closed
		if collision.shape==next_shape:return
		collision.shape=next_shape
		# The guard and its shape node stay in place. A new roof or
		# closed shell therefore has no node_added event of its own.
		if collision.is_inside_tree():
			for service:Node in collision.get_tree().get_nodes_in_group("pony_navigation"):
				if service.has_method("street_shell_changed"):
					service.street_shell_changed(collision.get_parent())

var homes: Array[Address]=[]
var cells: Dictionary={}
var index: Dictionary={}
var sites: Dictionary={}
var facades: RefCounted
var furnished: Dictionary={}
var addresses: Dictionary={}
var visiting: Dictionary={}
## Milliseconds between two questions to a house that could not close. A home with a resident in it was asked in every
## drawn frame, from any distance: 0.4 ms each, all day (measured 2026-12-24: 5 to 7 homes, 1.9 to 3.3 ms a frame).
const ASK_AGAIN:=487
var _ask_at:=0
var _closed_on := -1
## Houses that are being put together, oldest first. A whole one in one frame stood the game still for 85 to 104 ms.
var building:Dictionary={}
const BUILD_US:=1400
const READ_MS:=1500
const PATIENCE_MS:=2500
const DOORSTEP:=1.7
var _eye:=Vector3.INF
var palace:Node3D
var venues:RefCounted
var saved: Dictionary={}
## Rows of a loaded save for addresses that are not in the city now. They are kept and saved again.
const MOST_AWAY := 256
var away: Dictionary={}
var templates: Dictionary={}
var pending: Dictionary={}
var warmed_frame:=-1
var _warming:=""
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
## district.gd shows the whole city as one mesh. The houses stay as they are and wait.
var far:=false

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
	var path:=DIR+key+"_close.scn"
	# A real doorway, teleport or save restore needs its exact floor now.
	# Normal approaches have requested the same design well before entry.
	if key==_warming:
		_warming=""
		var loaded:=ResourceLoader.load_threaded_get(path) as PackedScene
		if loaded:
			templates[key]=loaded
			return
	templates[key]=load(path)

func _warm(near_city:bool)->void:
	if not _warming.is_empty():
		var path:=DIR+_warming+"_close.scn"
		if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:return
		var key:=_warming
		_warming=""
		var model:=ResourceLoader.load_threaded_get(path) as PackedScene
		if near_city and model!=null and pending.has(key):templates[key]=model
		pending.erase(key)
	if not near_city or pending.is_empty() or warmed_frame==Engine.get_process_frames():return
	var next:String=pending.keys()[0]
	if not building.is_empty():
		var first:String=building.values()[0].h.design
		if pending.has(first):next=first
	if ResourceLoader.load_threaded_request(DIR+next+"_close.scn","PackedScene")==OK:
		_warming=next
	else:pending.erase(next)

func _exit_tree()->void:
	if facades:facades._take()
	for job:Dictionary in building.values():
		if job.home!=null and job.home.get_parent()==null:job.home.free()
	building.clear()
	if _warming.is_empty():return
	ResourceLoader.load_threaded_get(DIR+_warming+"_close.scn")
	_warming=""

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

## The whole house now: a jump, a doorstep, a loaded save, a bed. It also completes one that is half built.
func _open(h:Address)->void:
	_begin(h)
	while not _step(building[h.id]):pass

func _begin(h:Address)->void:
	if building.has(h.id):return
	_request(h.design)
	building[h.id]={"h":h,"home":null,"room":null,"since":Time.get_ticks_msec()}

## One part of a house, hidden until its last. True when it stands: from that call on it is furnished.
func _step(job:Dictionary)->bool:
	var h:Address=job.h
	if job.home==null:
		_finish(h.design)
		var fresh:Node3D=templates[h.design].instantiate()
		fresh.transform=h.pose
		fresh.name="Home%d"%get_child_count()
		fresh.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
		fresh.hide()
		job.home=fresh
		return false
	var home:Node3D=job.home
	if job.room==null:
		add_child(home)
		var fittings:=ROOMS.new()
		fittings.name="Fittings"
		home.add_child(fittings)
		if not saved.has(h.id):saved[h.id]={}
		fittings.begin(home,h.id,saved[h.id],ui)
		job.room=fittings
		return false
	var room:Node3D=job.room
	if not room.build():return false
	building.erase(h.id)
	room.bind_inventory(ui)
	room.reveal()
	HITCH.mark("home "+h.design)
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
	if graphics and SCENERY.detail_ranges: _room_ranges(home,room,h)
	if facades:facades.show(h,-1)
	return true

## One construction slice shared by all approaching residents. A player
## already on the doorstep still gets a complete room immediately.
func _build(p:Vector3)->bool:
	var job:Dictionary=building[building.keys()[0]]
	var h:Address=job.h
	if job.home==null and not templates.has(h.design) and Time.get_ticks_msec()-int(job.since)<READ_MS:
		pending[h.design]=true
		return false
	var until:=Time.get_ticks_usec()+BUILD_US
	while not _step(job):
		if Time.get_ticks_usec()>=until:return false
	# Opened for a resident far away: ask it to close in its turn, also when he stands still.
	if h.distance_to(p)>=LEAVE*LEAVE:visiting[h.id]=true
	return true

## A resident at her door: true when the house stands. It is built over the next frames while she waits for the door.
func admit(h:Address)->bool:
	if furnished.has(h.id) or not solid:return true
	if not graphics or (building.has(h.id) and Time.get_ticks_msec()-int(building[h.id].since)>PATIENCE_MS):
		prepare_house(h)
		return true
	_begin(h)
	return false

func _shut(h:Address,force:=false)->bool:
	var room:Node=furnished[h.id]
	var dwelling:Node3D=addresses.get(h.id)
	# The resident first: that costs 4 us, the search of the whole room for a taken seat 400.
	if not force and ((dwelling!=null and dwelling.reserved()) or room.busy()):return false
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
	_eye=p
	var now:=Time.get_ticks_msec()
	var ask:=now>=_ask_at
	if last_approach.distance_squared_to(p)<.343*.343 and (visiting.is_empty() or not ask):return false
	last_approach=p
	var changed:=false
	if ask:_ask_at=now+ASK_AGAIN
	# Retain a loaded house while the player is seated or using an instrument,
	# even when a camera is temporarily elsewhere.
	for id:String in furnished.keys():
		var h:Address=index[id]
		if h.distance_to(p)<LEAVE*LEAVE:
			visiting.erase(id)
			continue
		if not ask and visiting.has(id):continue
		# A whole street can become vacant in one tick. Retire one
		# furnished house per frame and check the others again even if
		# the camera stops. A returning occupant or visitor still wins.
		if graphics and _closed_on == Engine.get_process_frames():
			visiting.erase(id)
			last_approach = Vector3.INF
			continue
		if _shut(h):
			_closed_on = Engine.get_process_frames()
			visiting.erase(id)
			changed=true
		else:visiting[id]=true
	if p.length_squared()>495.*495.:return changed
	_nearby(p)
	for h:Address in near:
		if furnished.has(h.id):continue
		var d:=h.distance_to(p)
		if d<ENTER*ENTER:
			# Crossing town can land between several closed facades.
			# Only an actual doorstep needs synchronous support.
			if graphics and d>DOORSTEP*DOORSTEP:_begin(h)
			else:
				_open(h)
				changed=true
		elif d<17.*17.:_request(h.design)
	return changed

func set_far(on:bool)->void:
	far=on
	previous=Vector3.INF

func focus(eye:Vector3,quality:=3)->void:
	var p:=to_local(eye)
	var d:=p.length_squared()
	var enter:=solid and (d<495.*495. or not furnished.is_empty())
	if not enter:_eye=Vector3.INF
	var dirty:=false
	if enter:dirty=_approach(p)
	if not graphics:return
	if not building.is_empty() and _build(p):dirty=true
	# Only resource decoding leaves the main thread. Room instances,
	# physics, the ink on the door and the address always stay here.
	if not pending.is_empty() or not _warming.is_empty(): _warm(d<605.*605. or not building.is_empty())
	if d>900.*900. and building.is_empty():
		pending.clear()
		templates.clear()
	# The low city is visible from the neighbouring towns. Read ahead
	# there too, including for a direct train or map arrival.
	if d<=VIEW*VIEW or not building.is_empty():facades.read_ahead()
	if d>VIEW*VIEW or far:
		if facades.visible:
			facades.display(false)
			previous=Vector3.INF
		return
	if not facades.visible:facades.display(true)
	var step:=1.5 if d<570.*570. else 22. if d<825.*825. else 117.
	if not dirty and previous.distance_squared_to(p)<step*step and last_quality==quality:return
	radius_scale=[.438,.624,.787,1.,1.17][clampi(quality,0,4)]
	previous=p
	var retain:=last_quality==quality
	last_quality=quality
	# The walk mesh carries door and window trim still clearly visible
	# across the street. Only shift the exterior bands. Entry and room
	# lifetime continue to use the doorway distances above.
	var mid:=maxf(28.,38.*radius_scale)
	var street:=104.*radius_scale
	for h:Address in homes:
		if furnished.has(h.id):continue
		var sq:=h.distance_to(p)
		var walk_end:=mid+(2.5 if retain and h.level==2 else 0.)
		var street_end:=street+(4. if retain and h.level==1 else 0.)
		if sq<walk_end*walk_end:facades.show(h,2)
		elif sq<street_end*street_end:facades.show(h,1)
		else:facades.show(h,0)
	facades.flush()

func snapshot()->Dictionary:
	var rows:={}
	for id:String in saved:
		var row:Dictionary=saved[id]
		if row.is_empty():continue
		rows[id]=row.duplicate(true)
	if palace:palace.snapshot(rows)
	if venues:venues.snapshot(rows)
	rows.merge(away.duplicate(true))
	return rows

func _here(id:String)->bool:
	if index.has(id):return true
	for part:Variant in [palace,venues]:
		if part!=null and id.begins_with(part.PREFIX) and part.state.has(id.trim_prefix(part.PREFIX)):return true
	return false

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

## Half-built houses of a world that goes away.
func _drop()->void:
	for job:Dictionary in building.values():
		if job.home!=null:job.home.free()
	building.clear()

func restore(doc:Variant,at:Vector3,inventory:Node=null)->void:
	_drop()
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
	away.clear()
	if doc is Dictionary:
		for id:Variant in doc:
			if away.size()>=MOST_AWAY or not id is String or id.length()>126 or not doc[id] is Dictionary or _here(id):continue
			var row:=_read_row(doc[id])
			if not row.is_empty():away[id]=row
	previous=Vector3.INF
	last_approach=Vector3.INF
	focus(at,last_quality if last_quality>=0 else 3)
	if palace:palace.restore(doc,at,ui,_read_row)
	if venues:venues.restore(doc,at,ui,_read_row)

const SCENERY := preload("res://world/performance/scenery_ranges.gd")
const GLASS := preload("res://world/cantertown/leadlight.gdshader")

## Residents may keep a distant house furnished while using it. A range
## limits both the main view and the sun's shadow cascades. It does not
## close the room, change the simulation, or disable its local light rig.
static func _room_ranges(home:Node3D, room:Node3D, h:Address)->void:
	# Cover the whole address from any seat, even in the largest design.
	var end:=maxf(20.,h.half.length()*2.+3.)
	for piece:GeometryInstance3D in home.find_children("*","GeometryInstance3D",true,false):
		if piece.name==&"Outside":continue
		var mesh:=piece as MeshInstance3D
		if mesh and mesh.mesh and mesh.mesh.get_surface_count()>0:
			var material:=mesh.get_active_material(0) as ShaderMaterial
			if material and material.shader==GLASS:
				# Keep the lit panes on the street long past the furniture.
				SCENERY.detail(piece,144.)
				continue
		if piece.name==&"Leadlight":
			SCENERY.detail(piece,144.)
			continue
		if room.is_ancestor_of(piece):
			var parent:=piece.get_parent()
			while parent!=null and parent!=room and not parent.has_meta("fixture_id"):
				parent=parent.get_parent()
			if parent!=null and parent.has_meta("fixture_id"):
				var id:String=parent.get_meta("fixture_id")
				var item:Dictionary=room.rows.get(id,{})
				if item.get("exterior",false) or item.get("action","") in ["window","shutter","lamp"]:continue
		elif piece.name!=&"Cabinetry" and (piece.layers & LIGHT_RIG.WALL)==0:
			continue
		SCENERY.detail(piece,end)
