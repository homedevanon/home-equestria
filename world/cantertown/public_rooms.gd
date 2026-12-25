extends RefCounted
## Public addresses share the house fittings and palace entrance controllers.
## Only the surveyed shell, street marker and actual door collision stay in
## the world at every distance. Keep busy fittings alive across the boundary.
const VISITORS:=preload("res://world/cantertown/visitors.gd")
const DIR:="res://world/cantertown/venues/"
const PREFIX:="venue:"
const GATE:=preload("res://world/cantertown/palace_gate.gd")
const ROOM:=preload("res://world/household/room.gd")
const INDOORS:=preload("res://world/cantertown/room_light.gd")
const LIGHT:=preload("res://world/cantertown/palace_light.gd")
const GLASS:=preload("res://world/cantertown/shop_glass.gdshader")
const INSIDE:=9.5
const OUTSIDE:=15.5
const AHEAD:=27.
const LOAD_LIMIT:=2
var visited:Dictionary={}
var plans:Dictionary={}
var readings:Dictionary={}
var entries:Dictionary={}
var state:Dictionary={}
var open:Dictionary={}
var queued:Dictionary={}
var owner:Node3D
var ui:Node
var last:=Vector3.INF
var minute:=-1
var clock:Node
var glass:ShaderMaterial
var _street:ShaderMaterial
var far:=true
var next_check:=0
var light:=LIGHT.new()


func install(city:Node3D)->void:
	owner=city
	clock=city.get_node_or_null("/root/TimeOfDay")
	var index:=DIR+"index.json"
	if not FileAccess.file_exists(index):return
	var rows:Variant=JSON.parse_string(FileAccess.get_file_as_string(index))
	if rows is Dictionary:plans=rows
	if FileAccess.file_exists(DIR+"reading.json"):
		var texts:Variant=JSON.parse_string(FileAccess.get_file_as_string(DIR+"reading.json"))
		if texts is Dictionary:readings=texts


func attach(key:String,place:RefCounted)->String:
	var spec:Dictionary=plans.get(key,{})
	if spec.is_empty() or spec.get("stone","")!=place.info.get("stone_revision",""):return ""
	for end:String in [".scn","_front.res","_solid.res"]:
		if not ResourceLoader.exists(DIR+key+end):return ""
	var saved:Dictionary={}
	state[key]=saved
	var b:Array=spec.bounds
	var local:=AABB(Vector3(b[0],b[1],b[2]),Vector3(b[3]-b[0],b[4]-b[1],b[5]-b[2]))
	var doors:Array[GATE]=[]
	for row:Dictionary in spec.doors:
		var door:=GATE.new()
		door.install(place.node,row,saved)
		doors.append(door)
	var point:Array=spec.arrival
	entries[key]={"place":place,"doors":doors,"box":local,"at":Vector3(point[0],point[1],point[2])}
	const DAY := preload("res://world/cantertown/city_day.gd")
	if (DAY.DESKS.has(key) or DAY.INDOORS.has(key)) and not doors.is_empty() and doors[0].automatic and place.node.has_node("NavigationAnchor"):
		var passage := preload("res://world/cantertown/public_access.gd").new()
		passage.install(place.node,key,entries[key])
		entries[key].passage=passage
	var visitors:=VISITORS.new()
	entries[key].guests=visitors
	visitors.install(place.node,key,local,doors,_presence)
	place.node.set_meta("public_room",key)
	return DIR+key+"_solid.res"


func _presence(key:String,active:bool)->void:
	if active:visited[key]=true
	else:visited.erase(key)
	last=Vector3.INF


## Keep a room for a resident whose day takes her there. The scene loads in
## the background. Returns true once she can use the door.
func expect(key:String,id:String)->bool:
	if not entries.has(key):return false
	entries[key].guests.bookings[id]=null
	return open.has(key)


## The visit is over. A pony who is still inside keeps the way out.
func dismiss(key:String,id:String,actor:Node3D)->void:
	if not entries.has(key):return
	var bookings:Dictionary=entries[key].guests.bookings
	entries[key].guests.places.erase(id)
	entries[key].guests.crossing.erase(id)
	if is_instance_valid(actor) and actor.is_inside_tree() and _within(actor.global_position,key):bookings[id]=weakref(actor)
	else:bookings.erase(id)


func _within(at:Vector3,key:String)->bool:
	var e:Dictionary=entries[key]
	return contains(key,at) or (e.has("passage") and e.passage.on_passage(at))


func _prepared(key:String)->bool:
	for suffix:String in [".scn","_front.res"]:
		var path:=DIR+key+suffix
		if ResourceLoader.has_cached(path):continue
		if not queued.has(path) or ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:return false
	return true


func contains(key:String,at:Vector3)->bool:
	if not at.is_finite() or not entries.has(key):return false
	var e:Dictionary=entries[key]
	var local:Vector3=e.place.node.to_local(at)
	var box:AABB=e.box
	return box.grow(.034).has_point(local)


func arrival(key:String)->Vector3:
	if not entries.has(key):return Vector3.INF
	var e:Dictionary=entries[key]
	return e.place.node.to_global(e.at)


func _asset(key:String,suffix:String)->Resource:
	var path:=DIR+key+suffix
	if queued.erase(path):return ResourceLoader.load_threaded_get(path)
	return load(path)


func _warm(key:String)->void:
	for suffix:String in [".scn","_front.res"]:
		var path:=DIR+key+suffix
		if queued.has(path) or ResourceLoader.has_cached(path) or queued.size()>=LOAD_LIMIT:continue
		if ResourceLoader.load_threaded_request(path)==OK:queued[path]=key


func _paint(model:Node3D)->void:
	var desc:Dictionary=model.get_meta("home")
	var size:Array=desc.attrs.workroom.dimensions
	var floor_area:=maxf(1.,(float(size[3])-float(size[0]))*(float(size[5])-float(size[2])))
	var windows:=maxf(0.,float(desc.attrs.get("window_area",0.)))
	var paint:=INDOORS.paint().duplicate() as ShaderMaterial
	paint.set_shader_parameter("daylight_fill",clampf(.035+1.36*windows/floor_area,.035,.48))
	for mesh:MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		mesh.layers=INDOORS.WALL
		if mesh.name=="Crystal":
			if glass==null:
				glass=ShaderMaterial.new()
				glass.shader=GLASS
			mesh.material_override=glass
			mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mesh.name=="StreetRim" or mesh.name.begins_with("Portal_"):
			if not _street:
				_street=ShaderMaterial.new()
				_street.shader=preload("res://world/cantertown/house.gdshader")
			mesh.material_override=_street
			mesh.layers=1
		elif mesh.name=="Water":
			mesh.material_override=WorldWater.fixture(1)
			mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mesh.material_override=paint
			if mesh.name=="Sconces":mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func furnish(key:String,progressive:=false)->void:
	if open.has(key) or not entries.has(key):return
	var e:Dictionary=entries[key]
	var packed:=_asset(key,".scn") as PackedScene
	if packed==null:return
	var facade:Mesh
	if owner.visual:
		facade=_asset(key,"_front.res") as Mesh
		if facade==null:return
	var model:=packed.instantiate() as Node3D
	if model==null:return
	preload("res://world/debug/hitch_monitor.gd").mark("public room "+key)
	var site:Node3D=e.place.node
	site.add_child(model)
	model.set_meta("venue",key)
	var card:Dictionary=model.get_meta("home").duplicate()
	var folio:Dictionary=readings.get(key,{})
	card.name=folio.get("name",e.place.info.get("name",key.capitalize()))
	card.readings=folio
	model.set_meta("home",card)
	model.add_to_group("public_rooms")
	var controls:=ROOM.new()
	controls.name="PublicFittings"
	model.add_child(controls)
	if owner.visual:_paint(model)
	controls.setup(model,"cantertown:"+PREFIX+key,state[key],ui,progressive)
	open[key]=controls
	if e.has("passage"):e.passage.set_active(true)
	for gate:GATE in e.doors:gate.bind(model)
	if owner.visual:
		e.place.interior=facade
		e.place.visual.mesh=facade
		e.place.visual.show()
		light.add(key,model,model.get_meta("home"),e.box,site)


func _retire(key:String,force:=false)->void:
	if not open.has(key):return
	var room:ROOM=open[key]
	if not force and room.busy():return
	var e:Dictionary=entries[key]
	for gate:GATE in e.doors:
		if not force and gate.automatic and gate.opened and not gate.drive(false,1.,true):return
	for gate:GATE in e.doors:gate.art.clear()
	light.remove(key)
	open.erase(key)
	if e.has("passage"):e.passage.set_active(false)
	if owner.visual:
		e.place.interior=null
		e.place.visual.mesh=e.place.closed
		e.place.visual.visible=e.place.closed!=null
	var model:Node3D=room.art
	model.hide()
	model.get_parent().remove_child(model)
	model.queue_free()


func _operate(eye:Vector3,tier:int)->void:
	var now:=int(clock.day)*1440+int(clock.hours*60.) if clock else 0
	var allocated:=false
	for key:String in open:
		var room:ROOM=open[key]
		var e:Dictionary=entries[key]
		if room.has_pending_books():
			var bound:AABB=e.box
			var near_point:Vector3=e.place.node.to_local(eye)
			var close:=visited.has(key) or bound.grow(2.48).has_point(near_point)
			if close or not allocated:allocated=room.stock_pending(close)
		if minute!=now:room.clock_tick()
		for gate:GATE in e.doors:
			if gate.automatic:gate.approach(eye,owner.get_process_delta_time(),e.guests.inside)
	minute=now
	if owner.visual:
		light.focus(eye,tier)


func focus(eye:Vector3,tier:int,inventory:Node=null)->void:
	if entries.is_empty() or not eye.is_finite():return
	var away:=owner.global_position.distance_squared_to(eye)>850.*850.
	if away and far and open.is_empty() and queued.is_empty() and visited.is_empty():return
	if inventory!=ui:
		ui=inventory
		for room:ROOM in open.values():room.bind_inventory(ui)
	if not open.is_empty():_operate(eye,tier)
	var now:=Time.get_ticks_msec()
	if away==far and last.distance_squared_to(eye)<.36 and now<next_check:return
	far=away
	last=eye
	next_check=now+461
	var warm:Dictionary={}
	for key:String in entries:
		var e:Dictionary=entries[key]
		var p:Vector3=e.place.node.to_local(eye)
		var box:AABB=e.box
		var delta:=p-p.clamp(box.position,box.end)
		var dist:=delta.length_squared()+delta.y*delta.y*3.
		if visited.has(key):furnish(key)
		elif e.guests.awaited(_within.bind(key)):
			if not open.has(key):
				if _prepared(key):furnish(key,true)
				else:warm[key]=true
		elif open.has(key):
			if dist>OUTSIDE*OUTSIDE:_retire(key)
		elif dist<=INSIDE*INSIDE:
			furnish(key,dist>16.)
		elif dist<AHEAD*AHEAD and owner.visual:warm[key]=true
	for path:String in queued.keys():
		if warm.has(queued[path]) or ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:continue
		ResourceLoader.load_threaded_get(path)
		queued.erase(path)
	for key:String in warm:_warm(key)


func snapshot(rows:Dictionary)->void:
	for key:String in state:
		if not state[key].is_empty():rows[PREFIX+key]=state[key].duplicate(true)


func restore(doc:Variant,eye:Vector3,inventory:Node,clean:Callable)->void:
	for key:String in open.keys():_retire(key,true)
	for key:String in entries:
		state[key].clear()
		if doc is Dictionary and doc.get(PREFIX+key) is Dictionary:state[key].merge(clean.call(doc[PREFIX+key]))
		for gate:GATE in entries[key].doors:
			gate.restore()
	last=Vector3.INF
	focus(eye,maxi(0,owner.tier),inventory)


func close()->void:
	for path:String in queued:ResourceLoader.load_threaded_get(path)
	queued.clear()
