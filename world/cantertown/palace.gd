extends Node3D
## Rooms, bridges and towers share the survey origin of the four palace
## facades. The structural collision remains in the world at every distance.
const VISITORS:=preload("res://world/cantertown/visitors.gd")
const DIR:="res://world/cantertown/palace/"
const SURFACE:=preload("res://world/household/surfaces.gd")
const ROOM:=preload("res://world/household/room.gd")
const LIGHT:=preload("res://world/cantertown/palace_light.gd")
const INDOORS:=preload("res://world/cantertown/room_light.gd")
const GATE:=preload("res://world/cantertown/palace_gate.gd")
const ENAMEL:=preload("res://world/cantertown/palace_controls.gd")
const PANE:=preload("res://world/cantertown/palace_glass.gdshader")
const SHELLS:=["royal","west_wing","south_wing","north_wing"]
const AXIS:=-6.744
const RADIUS:=234.
const PREFIX:="palace:"
var graphics:bool
var tier:=-1
var stations:Dictionary
var bounds:Dictionary={}
var halls:Dictionary={}
var fittings:Dictionary={}
var panels:Dictionary={}
var exterior:Dictionary={}
var state:Dictionary={}
var automatic:Array[GATE]=[]
var observed:Dictionary={}
var present:Dictionary={}

var trays:Array[Vector3]=[]
var facade:Dictionary
var ui:Node
var lighting:=LIGHT.new()
var mural:ShaderMaterial
var last:=Vector3.INF
var minute:=-1
var clock:Node
var nearby:=false
var next_check:=0
## Rooms he may open next are read on a worker, two at a time, from 19 m (doors open at 5.8). Reading one in the frame
## that opens it stood the game still. A teleport still reads at once. Only the nearest six are kept.
const WARM:=361.
const WARM_LIMIT:=2
const WARM_KEEP:=6
var ready_rooms:={}
var reading:={}
## From 8.9 m a room is put together out of sight, 3 ms a frame, nearest first. The library and one tower room have 7,000
## and 10,000 nodes: 82 and 106 ms in the frame that opened them. It is shown, lit and usable where it always was, 5.8 m.
## BUILD is also where a room he left goes away: a room is never torn down and begun again at one distance.
const BUILD:=79.
const FORGET:=110.
const BUILD_US:=3000
var making:Dictionary[String,ROOM]={}
var ahead:Array[String]=[]
const HITCH:=preload("res://world/debug/hitch_monitor.gd")

func _presence(key:String,active:bool)->void:
	if active:present[key]=true
	else:present.erase(key)
	last=Vector3.INF


func install(places:Dictionary,visual:bool)->void:
	name="Palace"
	position.x=AXIS
	places.royal.node.add_child(self)
	facade=places
	graphics=visual
	clock=get_node_or_null("/root/TimeOfDay")
	var index:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(DIR+"index.json"))
	stations=index.stops
	for key:String in index.rooms:
		var doc:Dictionary=index.rooms[key]
		var hub:=Node3D.new()
		hub.name=key.to_pascal_case()
		add_child(hub)
		halls[key]=hub
		var lo:=ENAMEL.v(doc.lo)
		bounds[key]=AABB(lo,ENAMEL.v(doc.hi)-lo)
		if doc.solid:
			var shell:=SURFACE.body(hub,"Building")
			var shape:=CollisionShape3D.new()
			shape.shape=load(DIR+key+"_solid.res")
			shell.add_child(shape)
		state[key]={}
		panels[key]=[]
		for door:Dictionary in doc.doors:
			var gate:=GATE.new()
			gate.install(hub,door,state[key])
			panels[key].append(gate)
			if gate.automatic:automatic.append(gate)
		if panels[key].any(func(gate:GATE)->bool:return gate.automatic):
			var arrivals:=VISITORS.new()
			for gate:GATE in panels[key]:
				if gate.automatic:observed[gate]=arrivals
			arrivals.install(hub,key,bounds[key],panels[key],_presence)
		if graphics and doc.gates:
			var arch:=MeshInstance3D.new()
			arch.name="Thresholds"
			arch.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
			hub.add_child(arch)
			exterior[key]=arch
		for row:Array in doc.service:
			var pt:=ENAMEL.v(row)
			var rest:=SURFACE.body(hub,"ServiceTray")
			SURFACE.box(rest,pt+Vector3(.0,.011,.104),Vector3(1.447,.101,.414))
			trays.append(pt+Vector3(.0,.37,.213))
	trays.sort_custom(func(a:Vector3,b:Vector3)->bool:return a.y<b.y)

func _paint(model:Node3D)->void:
	for m:MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		m.layers=INDOORS.WALL
		if m.name=="Tournament":
			if not mural:
				mural=ShaderMaterial.new()
				mural.shader=PANE
				mural.set_shader_parameter("mural",load(DIR+"tournament.res"))
			m.material_override=mural
			m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif m.name=="Water":
			m.material_override=WorldWater.fixture(1)
			m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			m.material_override=INDOORS.paint()
			if m.name=="Sconces":m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _packed(key:String)->PackedScene:
	var path:=DIR+key+".scn"
	if reading.erase(path):return ResourceLoader.load_threaded_get(path) as PackedScene
	var known:=ready_rooms.get(key) as PackedScene
	return known if known!=null else load(path) as PackedScene

func _warm(gaps:Dictionary)->void:
	var wanted:=gaps.keys()
	wanted.sort_custom(func(a:String,b:String)->bool:return gaps[a]<gaps[b])
	wanted.resize(mini(wanted.size(),WARM_KEEP))
	for path:String in reading.keys():
		if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:continue
		var key:String=reading[path]
		reading.erase(path)
		var scene:=ResourceLoader.load_threaded_get(path) as PackedScene
		if scene!=null and wanted.has(key):ready_rooms[key]=scene
	for key:String in ready_rooms.keys():
		if not wanted.has(key):ready_rooms.erase(key)
	for key:String in wanted:
		var path:=DIR+key+".scn"
		if reading.size()>=WARM_LIMIT:return
		if ready_rooms.has(key) or reading.has(path):continue
		if ResourceLoader.load_threaded_request(path,"PackedScene")==OK:reading[path]=key

func _exit_tree()->void:
	for path:String in reading:ResourceLoader.load_threaded_get(path)
	reading.clear()
	ready_rooms.clear()
	making.clear()
	ahead.clear()

func _begin(key:String)->bool:
	var packed:=_packed(key)
	ready_rooms.erase(key)
	if not packed:return false
	var model:=packed.instantiate() as Node3D
	model.hide()
	halls[key].add_child(model)
	if graphics:_paint(model)
	var room:=ROOM.new()
	model.add_child(room)
	room.name="Fittings"
	room.begin(model,"cantertown:"+PREFIX+key,state[key],ui)
	making[key]=room
	return true

## One frame's share of the rooms ahead. A room that is not read yet waits for the worker, never for the disk.
func _build()->void:
	var until:=Time.get_ticks_usec()+BUILD_US
	for key:String in ahead:
		if fittings.has(key):continue
		if not making.has(key):
			if not ready_rooms.has(key):continue
			_begin(key)
			return
		var room:=making[key]
		while not room.nearly():
			room.build()
			if Time.get_ticks_usec()>=until:return

func _forget(key:String)->void:
	var model:=making[key].art
	making.erase(key)
	halls[key].remove_child(model)
	model.queue_free()

func furnish(key:String)->void:
	if fittings.has(key) or not halls.has(key):return
	if not making.has(key) and not _begin(key):return
	var room:=making[key]
	while not room.build():pass
	making.erase(key)
	room.bind_inventory(ui)
	room.reveal()
	HITCH.mark("palace "+key)
	var model:=room.art
	var doc:Dictionary=model.get_meta("home")
	fittings[key]=room
	for door:GATE in panels[key]:
		door.bind(model)
		# When the real entrance replaces the street mesh, its moving
		# leaves still see the lanterns on the outside of the building.
		if door.automatic and exterior.has(key):
			var front:MeshInstance3D=exterior[key]
			if not front.mesh:front.mesh=load(DIR+key+"_gates.res")
			for leaf:MeshInstance3D in door.art:
				leaf.layers=front.layers
				leaf.material_override=front.mesh.surface_get_material(0)
	var controls:=ENAMEL.new()
	controls.install(self,model,doc)
	lighting.add(key,model,doc,bounds[key])
	if exterior.has(key):exterior[key].hide()

func _leave(key:String,force:=false)->void:
	var room:ROOM=fittings[key]
	if not force:
		if room.busy():return
		for chair:Node in room.art.get_node("Enamel").find_children("*","Node3D",true,false):
			if chair.has_meta("occupant") and is_instance_valid(chair.get_meta("occupant")):return
	for door:GATE in panels[key]:
		door.art.clear()
		if not force:door.drive(false,1.,true)
	lighting.remove(key)
	fittings.erase(key)
	room.art.hide()
	halls[key].remove_child(room.art)
	room.art.queue_free()
	if exterior.has(key):exterior[key].show()
	if key=="glass":mural=null

func _facades()->void:
	# Closed doors in the street pass sit in the same jamb as live leaves.
	# The two distant city meshes already include a closed silhouette.
	for key:String in exterior:
		var arch:MeshInstance3D=exterior[key]
		var show_leaf:bool=nearby and not fittings.has(key) and facade[_shell(key)].current==2
		if show_leaf and not arch.mesh:arch.mesh=load(DIR+key+"_gates.res")
		if not nearby and arch.mesh:arch.mesh=null
		arch.visible=show_leaf

static func _shell(key:String)->String:
	match key.get_slice("_",0):
		"vesper":return "north_wing"
		"keep":return "south_wing"
		"night","stair","garden":return "west_wing"
	return "royal"

func focus(eye:Vector3,quality:int,inventory:Node=null)->void:
	var p:=to_local(eye)
	var active:=p.length_squared()<=RADIUS*RADIUS
	if not active and not nearby and fittings.is_empty() and present.is_empty() and reading.is_empty():return
	if graphics and not ahead.is_empty():_build()
	var now:=Time.get_ticks_msec()
	if inventory!=ui:
		ui=inventory
		for room:ROOM in fittings.values():room.bind_inventory(ui)
	if active or not present.is_empty():
		var dt:=get_process_delta_time()
		for gate:GATE in automatic:gate.approach(eye,dt,observed[gate].inside)
		var m:=int(clock.day)*1440+int(clock.hours*60) if clock else 0
		if m!=minute:
			minute=m
			for room:ROOM in fittings.values():room.clock_tick()
		lighting.focus(p,quality)
	if active==nearby and tier==quality and p.distance_squared_to(last)<.43 and now<next_check:return
	nearby=active
	tier=quality
	last=p
	next_check=now+601
	var soon:={}
	var close:={}
	for key:String in bounds:
		var box:AABB=bounds[key]
		var diff:=p-p.clamp(box.position,box.end)
		var offset:=diff.length_squared()+diff.y*diff.y*3.16
		if present.has(key) or nearby and offset<34.:
			furnish(key)
		elif fittings.has(key):
			if not nearby or offset>BUILD:_leave(key)
		else:
			if making.has(key) and (not nearby or offset>FORGET):_forget(key)
			# Without a picture nothing is made ahead: that renderer cannot make a mesh while a worker reads one.
			if not graphics or not nearby:continue
			if offset<WARM and not making.has(key):soon[key]=offset
			if offset<BUILD:close[key]=offset
	ahead.assign(close.keys())
	ahead.sort_custom(func(a:String,b:String)->bool:return close[a]<close[b])
	if not soon.is_empty() or not reading.is_empty() or not ready_rooms.is_empty():_warm(soon)
	if graphics:
		_facades()
		lighting.focus(p,quality)

func landing(wing:String,id:String,body:CharacterBody3D)->Vector3:
	if not stations.has(wing) or not stations[wing].has(id):return Vector3.INF
	var entry:Dictionary=stations[wing][id]
	furnish(entry.room)
	if not fittings.has(entry.room):return Vector3.INF
	var feet:=to_global(ENAMEL.v(entry.landing))+Vector3.UP*.046
	var shape:=CapsuleShape3D.new()
	shape.radius=.276
	shape.height=1.713
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=shape
	q.transform=Transform3D(Basis.IDENTITY,feet+Vector3.UP*.87)
	q.exclude=[body.get_rid()]
	q.collision_mask=0x7fffffff & ~SURFACE.TOUCH
	for hit:Dictionary in get_world_3d().direct_space_state.intersect_shape(q,32):
		if hit.collider is CharacterBody3D or (int(hit.collider.collision_layer)&1)!=0:return Vector3.INF
	return feet

func hoist(upstairs:bool)->Vector3:
	return to_global(trays[1 if upstairs else 0]) if trays.size()==2 else Vector3.INF

func snapshot(rows:Dictionary)->void:
	for key:String in state:
		if not state[key].is_empty():rows[PREFIX+key]=state[key].duplicate(true)

func restore(doc:Variant,at:Vector3,inventory:Node,clean:Callable)->void:
	for key:String in fittings.keys():_leave(key,true)
	for key:String in making.keys():_forget(key)
	ahead.clear()
	for key:String in state:
		state[key].clear()
		if doc is Dictionary and doc.get(PREFIX+key) is Dictionary:
			state[key].merge(clean.call(doc[PREFIX+key]))
		for gate:GATE in panels[key]:
			gate.restore()
	last=Vector3.INF
	focus(at,maxi(0,tier),inventory)

