extends Node3D
## Cloudsdale as data. The art project models the city and lists where it is
## safe to land, sit, work and go home. This owner checks that list, gives the
## scene to ZoneManager and proves every place against the real colliders.
## With no released manifest and scene nothing is registered at all.
const MANIFEST:="res://world/cloudsdale/manifest.json"
const ZONE:="cloudsdale"
const LAYOUT:=preload("res://world/world_layout.gd")
const SEAT:=preload("res://world/life/seat.gd")
const KIT:=preload("res://world/express/workshop.gd")
const SHIFT:=preload("res://world/cloudsdale/shift.gd")
const HEARSAY:=preload("res://world/cloudsdale/hearsay.gd")
const RAINBOW:=preload("res://world/cloudsdale/rainbow.gd")
const GLOW:=preload("res://world/cloudsdale/glow.gd")
const GROUP:=&"cloudsdale_city"
## Bed, counter, door and seat positions the art lists per building, in the manifest's frame.
const PLACES:="res://world/cloudsdale/places.json"
## One owner per subject. Each file extends Node and has open(city, body); close() is optional.
## A part opens when the zone has loaded and its colliders answer, and goes with the zone.
const PARTS:=["sky","edges","steps","ways","doors","homes","shops","works","life","quay"]
static var _places:Dictionary={}
var parts:Dictionary={}
const KINDS:=["landings","seats","doors","work","home"]
const CLOUD:=1<<18
const SLOPE:=.906
## An arrival this far from the surveyed platform level has a wrong offset.
const LEVEL:=100.
## Places the survey tries in one physics step.
const AT_ONCE:=20
## A bench is a body of a few shapes. More than this is a building, with its walls among them.
const BENCH:=12
static var manifest:=MANIFEST
static var problem:="no manifest"
var data:Dictionary={}
## What ponies and maps say about the way up. It stays while the zone comes and goes.
var hearsay:HEARSAY
## The falls, the arch and the lake below are seen from far away: they stay too.
var rainbow:RAINBOW
var manager:Node
var body:Node3D
var ready_at:Dictionary={}
var refused:Array[String]=[]
## Why each refused place was refused.
var reasons:Dictionary={}
var _rows:Array=[]
var _closed:Array=[]
var shift:SHIFT
var _settle:=-1
var _ahead:=false
## Scripts of parts that a loading thread has: path -> true.
var _reading:Dictionary={}
var _opened_in:=-1
## A new shader is ready to be drawn this long after its code was written, if a worker had the time.
const HEAD_START:=500
## Shader code -> its Shader. The dark lamps and the banks of cloud are drawn with code made from the
## art's and the sky's. The first picture with a new shader waits for its program: 0.4 s in one frame, a
## second after the city stood. So they are written while the zone still goes in, and kept for the next visit.
var shaders:Dictionary={}
## [mesh, shader, its shadow] of the ones no mesh has worn yet, and since when. -1: not looked yet.
var _fresh:Array[Array]=[]
var _since:=-1
## Hidden meshes that wear them, so that the driver prepares them too. They go when the parts are open.
var _unseen:Node3D
var _worn:Dictionary={}

## homes, shops, public and gates as the art lists them. Empty without the file.
static func places()->Dictionary:
	if _places.is_empty() and FileAccess.file_exists(PLACES):
		var raw:Variant=JSON.parse_string(FileAccess.get_file_as_string(PLACES))
		if raw is Dictionary:_places=raw
	return _places

func part(key:String)->Node:
	var found:Variant=parts.get(key)
	return found if is_instance_valid(found) else null

## The art itself. The paths of places.json start here, one level below the node of the zone.
func art()->Node3D:
	var town:Node=body.find_child("TownArt",true,false) if is_instance_valid(body) else null
	return town.get_parent() as Node3D if town!=null else body

static func _script_of(key:String)->String:
	return "res://world/cloudsdale/%s.gd"%key

## The scripts of the parts are read beside the game while the zone loads. Read when each part opened,
## they held those frames for 230 ms in all.
func _read_ahead()->void:
	_ahead=true
	for key:String in PARTS:
		var path:=_script_of(key)
		if ResourceLoader.has_cached(path) or _reading.has(path) or not ResourceLoader.exists(path):continue
		if ResourceLoader.load_threaded_request(path,"Script")==OK:_reading[path]=true

func _read(path:String)->GDScript:
	return (ResourceLoader.load_threaded_get(path) if _reading.erase(path) else load(path)) as GDScript

func _open_part(key:String)->void:
	var path:=_script_of(key)
	if not ResourceLoader.exists(path):return
	var owner_:Node=_read(path).new()
	owner_.name=key.capitalize()
	add_child(owner_)
	parts[key]=owner_
	owner_.call("open",self,body)

## The one Shader for this code.
func shader_of(code:String)->Shader:
	if not shaders.has(code):
		var made:=Shader.new()
		made.code=code
		shaders[code]=made
	return shaders[code]

## The script of a part, once the loading thread has it. Null before.
func _ready_script(key:String)->GDScript:
	var path:=_script_of(key)
	if _reading.has(path) and ResourceLoader.load_threaded_get_status(path)!=ResourceLoader.THREAD_LOAD_LOADED:return null
	return _read(path)

## Asked each step while the pieces of the zone go into the world, until the first home has its lamps.
func _write_ahead(zone:Node)->void:
	var town:=zone.find_child("TownArt",true,false)
	if town==null:return
	var homes:=_ready_script("homes")
	var sky:=_ready_script("sky")
	if homes==null or sky==null:return
	var rows:Array[Array]=homes.LAMP.ahead(town.get_parent(),places().get("homes",{}),shader_of)
	if rows.is_empty():return
	rows.append_array(sky.ahead(get_node_or_null(sky.MOD),shader_of))
	_since=Time.get_ticks_msec()
	# On a second visit the driver has them already.
	for row:Array in rows:
		if not _worn.has(row[1]):_fresh.append(row)

func _wear()->void:
	_unseen=Node3D.new()
	_unseen.name="Unseen"
	_unseen.visible=false
	for row:Array in _fresh:
		var one:=MeshInstance3D.new()
		var mat:=ShaderMaterial.new()
		mat.shader=row[1]
		one.mesh=row[0]
		one.material_override=mat
		one.cast_shadow=row[2]
		_unseen.add_child(one)
		_worn[row[1]]=true
	_fresh.clear()
	add_child(_unseen)

func _close_parts()->void:
	for found:Variant in parts.values():
		if is_instance_valid(found) and found.has_method("close"):found.close()
	parts.clear()

static func of(node:Node)->Node3D:
	if not is_instance_valid(node) or not node.is_inside_tree():return null
	for city:Node in node.get_tree().get_nodes_in_group(GROUP):
		if not city.is_queued_for_deletion():return city as Node3D
	return null

## The whole city comes when somebody is this near its edge, and goes when he is this far from it. The
## town, 1.6 km off, and Canterlot, 1.4 km off, see its distant view. So does the land straight below:
## who is lower than this under the root has no use for its rooms and floors.
const NEAR_BY:=450.
const FAR_OFF:=650.
const BELOW:=400.

## Called by ZoneManager when a world starts.
static func attach(zones:Node)->Node3D:
	var before:=of(zones.container)
	if before!=null:
		before.remove_from_group(GROUP)
		before.queue_free()
	var region:=LAYOUT.region(ZONE)
	if region.has("spawn_height"):
		region.erase("spawn")
		region.erase("spawn_height")
		zones._defs.erase(ZONE)
	var found:=read(manifest)
	if found.is_empty():return null
	var city:Node3D=(load("res://world/cloudsdale/city.gd") as GDScript).new()
	city.name="Cloudsdale"
	city.data=found
	city.manager=zones
	city.add_to_group(GROUP)
	var middle:=LAYOUT.center(ZONE)
	var radius:=float(region.get("radius",450.))
	zones._defs[ZONE]={"id":ZONE,"scene":found.scene,"origin":found.root,"rotation_y":0.,
		"center":Vector2(middle.x,middle.z),"radius":radius,"load_radius":NEAR_BY,
		"unload_radius":FAR_OFF,"load_above":found.root.y-BELOW,"always_loaded":false,"flight_only":true,"finished":true}
	# The map and the place directory read the arrival height from the layout.
	var at:Vector3=found.root+found.landings[found.arrival].pos
	region.spawn=[at.x,at.z]
	region.spawn_height=at.y
	zones.container.add_child(city)
	return city

func _ready()->void:
	hearsay=HEARSAY.new()
	hearsay.name="Hearsay"
	add_child(hearsay)
	rainbow=RAINBOW.new()
	rainbow.name="Rainbow"
	add_child(rainbow)
	rainbow.open(data.root)
	manager.zone_loaded.connect(_on_loaded)
	manager.zone_unloaded.connect(_on_unloaded)
	if manager.is_ready(ZONE):_on_loaded(ZONE)

# ---- the list ----

static func _stop(reason:String)->Dictionary:
	problem=reason
	return {}

static func _point(raw:Variant)->Vector3:
	if not raw is Array or raw.size()!=3:return Vector3.INF
	for n:Variant in raw:
		if not typeof(n) in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(n)):return Vector3.INF
	return Vector3(raw[0],raw[1],raw[2])

static func _number(raw:Variant,fallback:float)->float:
	return float(raw) if typeof(raw) in [TYPE_FLOAT,TYPE_INT] and is_finite(float(raw)) else fallback

static func _entries(raw:Dictionary,key:String)->Array:
	return raw[key] if raw.get(key) is Array and raw[key].size()<=2048 else []

static func read(path:String)->Dictionary:
	problem=""
	if not FileAccess.file_exists(path):return _stop("no manifest")
	var text:=JSON.new()
	if text.parse(FileAccess.get_file_as_string(path))!=OK or not text.data is Dictionary:return _stop("unreadable manifest")
	var raw:Dictionary=text.data
	if _number(raw.get("version"),0.)!=1.:return _stop("unknown manifest version")
	if not raw.get("released") is bool or not raw.released:return _stop("not released")
	if not raw.get("scene") is String or not ResourceLoader.exists(raw.scene):return _stop("no city scene")
	var root:=_point(raw.get("root"))
	if not root.is_finite():return _stop("no root position")
	var city:={"scene":raw.scene,"root":root,"floors":{},"links":{},"approach":[],"jobs":{},"dropped":[],"arrival":""}
	for row:Variant in _entries(raw,"floors"):_add_floor(city,row)
	for kind:String in KINDS:
		city[kind]={}
		for row:Variant in _entries(raw,kind):_add_place(city,kind,row)
	for pair:Variant in _entries(raw,"links"):
		if pair is Array and pair.size()==2:_link(city,str(pair[0]),str(pair[1]))
	for id:String in city.doors:_link(city,city.doors[id].floor,city.doors[id].to)
	for step:Variant in _entries(raw,"approach"):
		var p:=_point(step)
		if p.is_finite():city.approach.append(p)
	if raw.get("jobs") is Dictionary:
		for id:String in raw.jobs:
			var stations:Array=city.work.values().filter(func(w:Dictionary)->bool:return w.job==id)
			var job:=SHIFT.assemble(raw.jobs[id],stations)
			if job.is_empty():city.dropped.append("job "+id+" has no complete line of stations")
			else:city.jobs[id]=job
	for id:String in city.landings:
		var row:Dictionary=city.landings[id]
		# Someone without wings may only be set down where she can walk to a way home.
		row.passenger=not _nearest_home(city,row.floor,row.pos).is_empty()
		if row.passenger and (city.arrival=="" or row.raw.get("arrival")==true and city.landings[city.arrival].raw.get("arrival")!=true):city.arrival=id
	if city.arrival=="":return _stop("no landing has a way home on foot")
	var region:=LAYOUT.region(ZONE)
	var at:Vector3=root+city.landings[city.arrival].pos
	var high:=float(region.get("elevation",at.y))
	if absf(at.y-high)>LEVEL:return _stop("arrival is at %.0f m and the city is surveyed at %.0f m, check for a second vertical offset"%[at.y,high])
	if not LAYOUT.footprint(region).grow(50.).has_point(Vector2(at.x,at.z)):return _stop("arrival is outside the city")
	return city

static func _add_floor(city:Dictionary,row:Variant)->void:
	if not row is Dictionary or not row.get("id") is String or row.id=="" or city.floors.has(row.id):
		city.dropped.append("floor without its own id")
		return
	var outline:=PackedVector2Array()
	for p:Variant in _entries(row,"outline"):
		if p is Array and p.size()==2:outline.append(Vector2(_number(p[0],INF),_number(p[1],INF)))
	var low:=_number(row.get("low"),INF)
	var high:=_number(row.get("high"),low)
	var sound:=outline.size()>=3 and is_finite(low) and high>=low
	for p:Vector2 in outline:sound=sound and p.is_finite()
	if not sound:
		city.dropped.append("floor "+row.id)
		return
	city.floors[row.id]={"id":row.id,"outline":outline,"low":low,"high":high}
	city.links[row.id]=[]

static func _add_place(city:Dictionary,kind:String,row:Variant)->void:
	var id:=str(row.get("id","")) if row is Dictionary else ""
	var at:=_point(row.get("pos")) if row is Dictionary else Vector3.INF
	var level:=str(row.get("floor","")) if row is Dictionary else ""
	if id=="" or city[kind].has(id) or not at.is_finite() or not city.floors.has(level) or not _inside(city.floors[level],at,.12 if kind!="seats" else 1.4):
		city.dropped.append(kind+" "+id)
		return
	city[kind][id]={"id":id,"floor":level,"pos":at,"yaw":deg_to_rad(_number(row.get("yaw"),0.)),"raw":row,
		"to":str(row.get("to","")),"job":str(row.get("job",""))}

static func _link(city:Dictionary,a:String,b:String)->void:
	if a==b or not city.links.has(a) or not city.links.has(b):return
	if not b in city.links[a]:city.links[a].append(b)
	if not a in city.links[b]:city.links[b].append(a)

static func _inside(level:Dictionary,p:Vector3,slack:float)->bool:
	return p.y>=level.low-slack and p.y<=level.high+slack and Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),level.outline)

static func _reach(city:Dictionary,from:String)->Array:
	var seen:=[from] if city.links.has(from) else []
	var i:=0
	while i<seen.size():
		for next:String in city.links[seen[i]]:
			if not next in seen:seen.append(next)
		i+=1
	return seen

static func _nearest_home(city:Dictionary,from:String,near:Vector3)->Dictionary:
	var levels:=_reach(city,from)
	var best:Dictionary={}
	var gap:=INF
	for row:Dictionary in city.home.values():
		if not row.floor in levels:continue
		var d:float=row.pos.distance_squared_to(near)
		if d<gap:
			gap=d
			best=row
	return best

# ---- questions other systems ask ----

func world(row:Dictionary)->Transform3D:
	return Transform3D(Basis(Vector3.UP,row.yaw),data.root+row.pos)

## The storey someone stands on. A place below the clouds is on none of them,
## however close it looks on a map.
func floor_at(at:Vector3)->String:
	var p:Vector3=at-data.root
	var best:=""
	var gap:=.9
	for level:Dictionary in data.floors.values():
		if not Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),level.outline):continue
		var d:=maxf(maxf(level.low-p.y,p.y-level.high),.0)
		if d<gap:
			gap=d
			best=level.id
	return best

func on_foot(from:Vector3,to:Vector3)->bool:
	var a:=floor_at(from)
	return a!="" and floor_at(to) in _reach(data,a)

func way_home(from:Vector3)->Dictionary:
	var row:=_nearest_home(data,floor_at(from),from-data.root)
	return {} if row.is_empty() else {"id":row.id,"at":world(row).origin,"kind":str(row.raw.get("kind",""))}

## Where a carried passenger is set down: the declared arrival. Once the city
## is here only decks that passed the contact test count, and the first proven
## one takes over from an arrival that failed.
func arrival()->Dictionary:
	var order:Array=[data.arrival]
	order.append_array(data.landings.keys())
	for id:String in order:
		var row:Dictionary=data.landings[id]
		if not row.passenger or body!=null and _settle<0 and not ready_at.has(id):continue
		return {"front":ready_at.get(id,world(row).origin),"node":self,"id":id}
	return {}

## A flown approach. Clear lanes belong to the art, the last leg to the carrier.
func lane()->Array[Vector3]:
	var result:Array[Vector3]=[]
	for p:Vector3 in data.approach:result.append(data.root+p)
	return result

## The floor is here, every place on it has been tried and every part is open.
func settled()->bool:
	return body!=null and _settle<0 and _closed.is_empty()

## A balloon moored on the pad is a visitor. It never makes the harbour unfit to land on.
func craft()->Array[RID]:
	var rids:Array[RID]=[]
	for ship:Node in get_tree().get_nodes_in_group(&"hot_air_balloons"):
		if ship is CollisionObject3D:rids.append((ship as CollisionObject3D).get_rid())
		for solid:Node in ship.find_children("*","CollisionObject3D",true,false):rids.append((solid as CollisionObject3D).get_rid())
	return rids

# ---- contact with the real city ----

## The deck under a place, or INF. The lowland height map is never asked: it
## answers for ground hundreds of metres below.
func deck(at:Vector3,radius:float,mask:=1,past:Array[RID]=[])->Vector3:
	if body==null or not at.is_finite():return Vector3.INF
	var space:=get_world_3d().direct_space_state
	var foot:=Vector3.INF
	for i in 9:
		var step:=Vector3.ZERO if i==0 else Vector3.FORWARD.rotated(Vector3.UP,(i-1)*PI*.25)*radius
		var p:=at+step
		var hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*1.2,p+Vector3.DOWN*1.2,mask,past))
		if hit.is_empty() or hit.normal.y<SLOPE or not body.is_ancestor_of(hit.collider):return Vector3.INF
		if i==0:foot=hit.position
		elif absf(hit.position.y-foot.y)>.12+radius*.14:return Vector3.INF
	return foot

func _clear(foot:Vector3,radius:float,past:Array[RID]=[])->bool:
	var room:=CylinderShape3D.new()
	room.radius=radius
	room.height=2.2
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=room
	query.transform.origin=foot+Vector3.UP*(1.5+radius*.14)
	query.collision_mask=1|CLOUD
	query.exclude=past
	return get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func _on_loaded(id:String)->void:
	if id!=ZONE:return
	body=manager._loaded[ZONE]
	_settle=3

func _on_unloaded(id:String)->void:
	if id!=ZONE:return
	_close_parts()
	body=null
	_ahead=false
	_since=-1
	_fresh.clear()
	_settle=-1
	_rows.clear()
	_closed.clear()
	ready_at.clear()
	if shift!=null:shift.close()
	shift=null
	remove_from_group("fixed_controls")
	for child:Node in get_children():
		if child!=hearsay and child!=rainbow:child.queue_free()

func _physics_process(delta:float)->void:
	if not _fresh.is_empty() and Time.get_ticks_msec()-_since>=HEAD_START:_wear()
	if body==null:
		if not is_instance_valid(manager):return
		if not _ahead:
			var loading:Variant=manager.get("_pending")
			if loading is Dictionary and loading.has(ZONE):_read_ahead()
			return
		var going_in:Variant=manager.get("_loaded")
		if _since<0 and going_in is Dictionary and going_in.has(ZONE):_write_ahead(going_in[ZONE])
		return
	if _settle>=0:
		# Colliders answer a query only after the physics server has stepped.
		_settle=maxi(_settle-1,0)
		if _settle==0:_survey()
		return
	# One in each drawn frame: a slow frame is followed by several steps, and they would all open one.
	if not _closed.is_empty() and _opened_in!=Engine.get_process_frames():
		_opened_in=Engine.get_process_frames()
		_open_part(_closed.pop_front())
		if _closed.is_empty():
			_fit_guests()
			_fresh.clear()
			if is_instance_valid(_unseen):_unseen.queue_free()
	if shift==null:return
	shift.tick(delta,_hour(),shift.place(preload("res://world/player_view.gd").camera(self)))

## Every place of the list against the real colliders, a few in each step: the landings first, then
## the seats and work places. The parts open after the last one, one in each step.
func _survey()->void:
	if _rows.is_empty():
		refused.clear()
		reasons.clear()
		for row:Dictionary in data.landings.values():
			var radius:=clampf(_number(row.raw.get("radius"),2.2),1.6,12.)
			var foot:=deck(world(row).origin,radius,1,craft())
			if not foot.is_finite():_refuse("landing "+row.id,"no level deck of its size")
			elif not _clear(foot,radius,craft()):_refuse("landing "+row.id,"something stands on it")
			else:ready_at[row.id]=foot
		_rows=data.seats.values()
		_rows.append_array(data.work.values().filter(func(w:Dictionary)->bool:return data.jobs.has(w.job)))
	for i in mini(AT_ONCE,_rows.size()):
		var row:Dictionary=_rows.pop_front()
		if is_same(data.seats.get(row.id),row):_try_seat(row)
		else:_try_work(row)
	if not _rows.is_empty():return
	_settle=-1
	if not data.jobs.is_empty():add_to_group("fixed_controls")
	for id:String in data.jobs:
		# A line with a missing step can never finish a batch.
		if data.jobs[id].steps.any(func(step:Array)->bool:return step.all(func(w:Dictionary)->bool:return w.id in refused)):_refuse("job "+id,"a station is missing")
	if not refused.is_empty():push_warning("[cloudsdale] refused: "+", ".join(refused.map(func(id:String)->String:return "%s (%s)"%[id,reasons[id]])))
	if not data.dropped.is_empty():push_warning("[cloudsdale] unusable rows in the list: "+", ".join(data.dropped))
	_closed=PARTS.duplicate()

func _refuse(id:String,reason:String)->void:
	refused.append(id)
	reasons[id]=reason

func _down(at:Vector3,up:float,low:float,mask:=1|CLOUD)->Dictionary:
	var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*up,at+Vector3.DOWN*low,mask))
	return hit if not hit.is_empty() and body.is_ancestor_of(hit.collider) else {}

func _try_seat(row:Dictionary)->void:
	var seat:=SEAT.new()
	seat.name="Seat_"+str(row.id).validate_node_name()
	seat.depth=clampf(_number(row.raw.get("depth"),.45),.3,1.2)
	seat.for_ponies=row.raw.get("ponies")!=false
	seat.for_player=row.raw.get("player")!=false
	seat.transform=global_transform.affine_inverse()*world(row)
	# Known to nobody until it is proven.
	var reason:=fit(seat)
	if reason!="":
		_refuse(row.id,reason)
		seat.free()
		return
	# With its own bench beside it, which is what lights up (world/ui/interaction_hints.gd asks the seat's parent).
	var bench:=Node3D.new()
	bench.name="Bench_"+str(row.id).validate_node_name()
	add_child(bench)
	bench.add_child(seat)
	var drawn:Variant=GLOW.piece("seats",str(row.id))
	if drawn is Array:bench.add_child(GLOW.twin(drawn[0],seat.transform*(drawn[1] as Transform3D)))

## A seat of the list while it stands, or null.
func seat_of(id:String)->Node3D:
	var name_:=id.validate_node_name()
	return get_node_or_null("Bench_%s/Seat_%s"%[name_,name_]) as Node3D

## Ties a seat to the bench it lies on and finds where its sitter gets up. "" or what is wrong.
## Metas on the seat: set_in, the body it belongs to. in_house, when that body is a building.
## aisle, a marker on the floor, when a table or a wall stands right in front of it.
func fit(seat:Node3D)->String:
	var at:=(seat.global_transform if seat.is_inside_tree() else global_transform*seat.transform).orthonormalized()
	var hit:=_down(at.origin,.12,.12)
	if hit.is_empty():return "no cushion at its height"
	var ahead:=float(seat.get("depth"))*.5+.55
	var out:=Vector3.INF
	# Straight ahead first, then past a table, beside the seat and behind it.
	var ways_off:Array[Vector3]=[Vector3(0,0,-ahead),Vector3(.75,0,-ahead),Vector3(-.75,0,-ahead),Vector3(.8,0,0),Vector3(-.8,0,0),
		Vector3(0,0,.85),Vector3(.6,0,.6),Vector3(-.6,0,.6),Vector3(1.15,0,0),Vector3(-1.15,0,0)]
	for i in ways_off.size():
		var foot:=_down(at*ways_off[i],.4,1.2)
		if foot.is_empty() or foot.normal.y<SLOPE or foot.position.y>at.origin.y-.2 or not _room(foot.position):continue
		out=foot.position
		if i>0:
			var marker:=Marker3D.new()
			marker.name="Aisle"
			seat.add_child(marker)
			marker.position=at.affine_inverse()*out
			seat.set_meta(&"aisle",marker)
		break
	if not out.is_finite():return "nowhere to stand up"
	seat.set_meta(&"set_in",hit.collider)
	if (hit.collider as CollisionObject3D).get_shape_owners().size()>BENCH:seat.set_meta(&"in_house",true)
	return ""

func _room(foot:Vector3)->bool:
	var stand:=CylinderShape3D.new()
	stand.radius=.3
	stand.height=1.45
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=stand
	query.transform.origin=foot+Vector3.UP*1.
	query.collision_mask=1|CLOUD
	return get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func _try_work(row:Dictionary)->void:
	var spot:=world(row)
	var foot:=_down(spot.origin,.3,.3)
	if foot.is_empty() or not _room(foot.position):
		_refuse(row.id,"no floor to stand on" if foot.is_empty() else "no room to stand")
		return
	var size:=_point(row.raw.get("size"))
	KIT.target(self,row.id,spot*Vector3(0,_number(row.raw.get("reach"),1.),-.6),size.abs() if size.is_finite() else Vector3(.8,.8,.5)).rotation.y=row.yaw

## Benches a part has put out itself, such as the stadium's, get the same.
func _fit_guests()->void:
	for owner_:Variant in parts.values():
		if not is_instance_valid(owner_):continue
		for seat:Node in owner_.get_children():
			if seat is Node3D and seat.is_in_group("player_seats") and not seat.has_meta(&"set_in"):fit(seat)

# ---- the weather shift ----

func _hour()->float:
	var clock:=get_node_or_null("/root/TimeOfDay")
	return float(clock.hours) if clock else 12.

func prompt(key:String,_point:Vector3,_handle:="")->String:
	var row:Dictionary=data.work.get(key,{})
	if row.is_empty() or not data.jobs.has(row.job) or "job "+str(row.job) in refused:return ""
	if shift==null or shift.over:
		var job:Dictionary=data.jobs[row.job]
		if row.id!=job.steps[0][0].id:return ""
		return "Start the shift · "+job.title if SHIFT.hours_open(job,_hour()) else ""
	return shift.prompt(key)

func outline(key:String)->Node:
	var works:=part("works")
	return works.outline(key) if works!=null else null

func use_control(key:String,_inventory:Node,_side:String,_point:Vector3,_handle:="")->bool:
	if prompt(key,Vector3.ZERO).is_empty():return false
	if shift==null or shift.over:
		shift=SHIFT.new()
		return shift.begin(data.jobs[data.work[key].job],"player",_hour(),data.root)
	return shift.use(key,"player")
