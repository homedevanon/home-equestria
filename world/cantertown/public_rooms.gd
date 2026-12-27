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
## A piece of a room that the show look takes away: mesh, box in the room (game axes), its colours, the point where it vanishes.
const CUT:={"donuts":{"part":"Intarsia","box":AABB(Vector3(-.30,2.745,-1.27),Vector3(4.35,.49,.755)),"to":Vector3(1.2,3.30,-.9),
	"inks":[Color(1.,.96,.84),Color(.94,.52,.49),Color(1.,.75,.46)]}}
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
var plant:Mesh
var cuts:Dictionary={}
# Only one hidden interior is assembled ahead of its door. Anyone actually
# arriving in a room can finish it immediately, including on a save restore.
const FIT_BUDGET_US:=1400
var fitting:Dictionary={}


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


## What a room loads: its furniture, its street front and, since the show look (v0.5.1), its dressing.
func _files(key:String)->Array:
	return [".scn","_front.res","_dress.res"] if ResourceLoader.exists(DIR+key+"_dress.res") else [".scn","_front.res"]


## Curtains, sweets, hats, garlands: one painted mesh per room. It has no controls and no collision.
func _dress(key:String,model:Node3D)->void:
	if not ResourceLoader.exists(DIR+key+"_dress.res"):return
	var view:=MeshInstance3D.new()
	view.name="ShowDress"
	view.mesh=_asset(key,"_dress.res") as Mesh
	view.layers=INDOORS.WALL
	view.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	view.visibility_range_end=45.
	model.add_child(view)
	view.set_instance_shader_parameter("daylight_fill",_fill(model))
	_plants(model)
	_cut(key,model)


## Every pot gets the one show plant. The old leaves keep their node (it takes part in the watering), only out of sight.
func _plants(model:Node3D)->void:
	if plant==null:
		if not ResourceLoader.exists(DIR+"plant.res"):return
		plant=load(DIR+"plant.res") as Mesh
	var turn:=0.
	for old:MeshInstance3D in model.find_children("*_plant_Leaves*","MeshInstance3D",true,false):
		var b:=old.get_aabb()
		var wide:=(b.size.x+b.size.z)*.56
		var view:=MeshInstance3D.new()
		view.name="ShowPlant"
		view.mesh=plant
		view.layers=INDOORS.WALL
		view.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
		view.visibility_range_end=45.
		view.transform=Transform3D(Basis(Vector3.UP,turn).scaled(Vector3(wide,b.size.y*1.04,wide)),Vector3(b.get_center().x,b.position.y,b.get_center().z))
		old.layers=0
		old.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		old.add_child(view)
		view.set_instance_shader_parameter("daylight_fill",_fill(model))
		turn+=1.3


## Donut shop: the loose awning under the ceiling goes. Its points fall together, so nothing of it is drawn; once per session.
func _cut(key:String,model:Node3D)->void:
	if not CUT.has(key):return
	var rule:Dictionary=CUT[key]
	var view:=model.find_child(rule.part,true,false) as MeshInstance3D
	if view==null or view.mesh==null:return
	if not cuts.has(key):
		var made:=ArrayMesh.new()
		var box:AABB=rule.box
		for surface:int in view.mesh.get_surface_count():
			var arrays:=view.mesh.surface_get_arrays(surface)
			var points:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
			var inks:PackedColorArray=arrays[Mesh.ARRAY_COLOR]
			for i:int in points.size():
				var p:=points[i]
				if p.y<box.position.y or not box.has_point(p):continue
				for ink:Color in rule.inks:
					if absf(inks[i].r-ink.r)+absf(inks[i].g-ink.g)+absf(inks[i].b-ink.b)<.03:
						points[i]=rule.to
						break
			arrays[Mesh.ARRAY_VERTEX]=points
			made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},view.mesh.surface_get_format(surface)&~Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
			made.surface_set_material(surface,view.mesh.surface_get_material(surface))
		cuts[key]=made
	view.mesh=cuts[key]


func _prepared(key:String)->bool:
	for suffix:String in _files(key):
		var path:=DIR+key+suffix
		if queued.has(path):
			if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:return false
		elif not ResourceLoader.has_cached(path):return false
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


## Only files still on their way count against the limit. A room has three files now, so counting the ready ones
## would keep the third one waiting for ever, and the resident at the door with it.
func _warm(key:String)->void:
	var busy:=0
	for path:String in queued:
		if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:busy+=1
	for suffix:String in _files(key):
		var path:=DIR+key+suffix
		if queued.has(path) or ResourceLoader.has_cached(path) or busy>=LOAD_LIMIT:continue
		if ResourceLoader.load_threaded_request(path)==OK:
			queued[path]=key
			busy+=1


## Daylight that reaches the middle of a room, from its windows and its floor.
func _fill(model:Node3D)->float:
	var desc:Dictionary=model.get_meta("home")
	var size:Array=desc.attrs.workroom.dimensions
	var floor_area:=maxf(1.,(float(size[3])-float(size[0]))*(float(size[5])-float(size[2])))
	var windows:=maxf(0.,float(desc.attrs.get("window_area",0.)))
	return clampf(.035+1.36*windows/floor_area,.035,.48)


func _paint(model:Node3D)->void:
	var paint:=INDOORS.paint().duplicate() as ShaderMaterial
	paint.set_shader_parameter("daylight_fill",_fill(model))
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
				_street.set_shader_parameter("trim_relief",.00055)
			mesh.material_override=_street
			mesh.layers=1
		elif mesh.name=="Water":
			mesh.material_override=WorldWater.fixture(1)
			mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mesh.material_override=paint
			if mesh.name=="Sconces":mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _begin(key:String,progressive:bool)->Dictionary:
	var e:Dictionary=entries[key]
	var packed:=_asset(key,".scn") as PackedScene
	if packed==null:return {}
	var facade:Mesh
	if owner.visual:
		facade=_asset(key,"_front.res") as Mesh
		if facade==null:return {}
	var model:=packed.instantiate() as Node3D
	if model==null:return {}
	preload("res://world/debug/hitch_monitor.gd").mark("public room "+key)
	var site:Node3D=e.place.node
	model.hide()
	site.add_child(model)
	model.set_meta("venue",key)
	var card:Dictionary=model.get_meta("home").duplicate()
	var folio:Dictionary=readings.get(key,{})
	card.name=folio.get("name",e.place.info.get("name",key.capitalize()))
	card.readings=folio
	model.set_meta("home",card)
	var controls:=ROOM.new()
	controls.name="PublicFittings"
	model.add_child(controls)
	if owner.visual:_paint(model)
	if owner.visual:_dress(key,model)
	controls.begin(model,"cantertown:"+PREFIX+key,state[key],ui,progressive)
	return {"key":key,"controls":controls,"facade":facade}


func _complete(job:Dictionary)->void:
	var key:String=job.key
	var e:Dictionary=entries[key]
	var controls:ROOM=job.controls
	var model:Node3D=controls.art
	var site:Node3D=e.place.node
	controls.bind_inventory(ui)
	model.add_to_group("public_rooms")
	open[key]=controls
	if e.has("passage"):e.passage.set_active(true)
	for gate:GATE in e.doors:gate.bind(model)
	if owner.visual:
		e.place.interior=job.facade
		e.place.visual.mesh=job.facade
		e.place.visual.show()
		light.add(key,model,model.get_meta("home"),e.box,site)
	controls.reveal()


func furnish(key:String,progressive:=false)->void:
	if open.has(key) or not entries.has(key):return
	var job:Dictionary
	if fitting.get("key","")==key:
		job=fitting
		fitting={}
	else:
		job=_begin(key,progressive)
	if job.is_empty():return
	var controls:ROOM=job.controls
	while not controls.build():pass
	if not progressive:controls.stock_pending(true)
	_complete(job)


func _advance()->void:
	var controls:ROOM=fitting.controls
	var until:=Time.get_ticks_usec()+FIT_BUDGET_US
	while not controls.build():
		if Time.get_ticks_usec()>=until:return
	_complete(fitting)
	fitting={}
	last=Vector3.INF


func _discard_fitting()->void:
	if fitting.is_empty():return
	var controls:ROOM=fitting.controls
	controls.art.queue_free()
	fitting={}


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


## A visitor sensor also covers the approach steps. At its outer end
## a resident is still several metres short of the automatic gate.
## Use the same test as the gate. Someone on the passage or already
## inside always gets the complete room, even on a teleport.
func _at_entry(key:String,e:Dictionary)->bool:
	if not owner.visual:return true
	for actor:Variant in e.guests.inside.values():
		if not is_instance_valid(actor) or not actor.is_inside_tree():continue
		var at:Vector3=actor.global_position
		if _within(at,key):return true
		for gate:GATE in e.doors:
			if gate.automatic and gate._at_door(gate.to_local(at)):return true
	return false


func focus(eye:Vector3,tier:int,inventory:Node=null)->void:
	if entries.is_empty() or not eye.is_finite():return
	var away:=owner.global_position.distance_squared_to(eye)>850.*850.
	if away and far and open.is_empty() and queued.is_empty() and visited.is_empty() and fitting.is_empty():return
	if inventory!=ui:
		ui=inventory
		for room:ROOM in open.values():room.bind_inventory(ui)
	var worked:=not fitting.is_empty()
	if worked:_advance()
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
		var booked:bool=e.guests.awaited(_within.bind(key))
		if open.has(key):
			if not visited.has(key) and not booked and dist>OUTSIDE*OUTSIDE:_retire(key)
			continue
		var arriving:=visited.has(key)
		if dist<=16. or (not owner.visual and dist<=INSIDE*INSIDE) or (arriving and _at_entry(key,e)):
			furnish(key)
		elif fitting.get("key","")==key:
			if arriving:next_check=0
			elif not booked and dist>OUTSIDE*OUTSIDE:_discard_fitting()
		elif arriving or booked or dist<=INSIDE*INSIDE:
			# Do not sleep through the next file becoming ready or a
			# visitor reaching her door while the camera is stationary.
			next_check=0
			if not worked and fitting.is_empty() and _prepared(key):
				fitting=_begin(key,true)
				worked=true
			else:
				# The PackedScene can leave ResourceLoader's weak cache
				# once instantiated. Do not request it again that frame.
				warm[key]=true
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
	_discard_fitting()
	for key:String in open.keys():_retire(key,true)
	for key:String in entries:
		state[key].clear()
		if doc is Dictionary and doc.get(PREFIX+key) is Dictionary:state[key].merge(clean.call(doc[PREFIX+key]))
		for gate:GATE in entries[key].doors:
			gate.restore()
	last=Vector3.INF
	focus(eye,maxi(0,owner.tier),inventory)


func close()->void:
	fitting={}
	for path:String in queued:ResourceLoader.load_threaded_get(path)
	queued.clear()
