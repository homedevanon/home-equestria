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
var _opening:Node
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
var _wore_at:=-1
var _trim_draw:=TrimDraw.new()

## The show's street pieces: tents, carts, ribbon gates, flags, rose barrels and curls of cloud. Same batches as Cantertown's
## gardens. Places and solids are baked against the city's own colliders, clear of every way, seat and door.
const DRESS:="res://world/cloudsdale/street_dress.res"
const DRESS_SOLIDS:="res://world/cloudsdale/street_dress.json"
const BATCHES:=preload("res://world/cantertown/gardens.gd")
var _dress:RefCounted
var _dress_asked:=false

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

## Keep the current part on the queue until all of it is ready. Any
## dependent part, guest assignment or arrival waits on settled().
func _open_part(key:String)->bool:
	if _opening!=null:
		if not _opening.advance_open():return false
		_opening=null
		return true
	var path:=_script_of(key)
	if not ResourceLoader.exists(path):return true
	var owner_:Node=_read(path).new()
	owner_.name=key.capitalize()
	add_child(owner_)
	parts[key]=owner_
	if key=="homes" and owner_.has_method("begin_open"):
		_opening=owner_
		owner_.begin_open(self,body)
		return false
	owner_.call("open",self,body)
	return true

## The one Shader for this code.
func shader_of(code:String)->Shader:
	if not shaders.has(code):
		var made:=Shader.new()
		made.code=code
		shaders[code]=made
	return shaders[code]

## One triangle per shader and vertex layout from tools/cloudsdale/bake_warmup.gd.
## The packed city stays on disk until ZoneManager actually requests it.
const WARMUP:="res://world/cloudsdale/city.warmup.res"
func prime_art(rig:Node3D)->void:
	if is_instance_valid(body) or manager._loaded.has(ZONE):return
	# Only the manifest is needed for these two preparations. Surface
	# heights, doors, landmarks and collision still require the real zone.
	# Use the same part owners as _write_ahead, including an in-flight
	# zone request. A missing preparation falls back to the normal open.
	var edges:=_ready_script("edges")
	var ways:=_ready_script("ways")
	if edges!=null:edges.street_samples(self)
	if ways!=null:ways.map_of(self)
	if not ResourceLoader.exists(WARMUP):return
	var bundle:=load(WARMUP) as Resource
	if bundle==null:return
	for row:Array in bundle.get_meta(&"samples",[]):
		var mesh:ArrayMesh=row[0]
		var rows:MultiMesh=row[1]
		var look:=ShaderMaterial.new()
		look.shader=shader_of(row[2])
		var family:bool=row[3]
		_keep_paint(look,rows==null)
		if family:
			var wall:=MeshInstance3D.new()
			wall.mesh=mesh
			wall.material_override=look
			_prime_home(rig,wall)
			_family_walls(wall)
			_prime_surface(rig,wall)
		# Furnished homes remove individual lamps from a shared glow mesh.
		# The first view can meet their transparent range before the opaque
		# one. Warm both here with the original vertex layout.
		if rows==null:
			for code:String in preload("res://world/cloudsdale/lamp_paint.gd").variants(look.shader.code):
				var changed:=ShaderMaterial.new()
				changed.shader=shader_of(code)
				for fade_amount:float in [0.,.3]:
					var piece:=MeshInstance3D.new()
					piece.mesh=mesh
					piece.material_override=changed
					piece.transparency=fade_amount
					_prime_surface(rig,piece)
		for fade:bool in [false,true]:
			var sample:GeometryInstance3D
			if rows==null:
				var leaf:=MeshInstance3D.new()
				leaf.mesh=mesh
				sample=leaf
			else:
				var leaf:=MultiMeshInstance3D.new()
				leaf.multimesh=rows
				sample=leaf
			sample.material_override=look
			if fade:sample.transparency=.3
			_prime_surface(rig,sample)
	if ResourceLoader.exists(FAMILY_ROOF):
		var roof:=_family_roof()
		roof.visibility_range_begin=0.
		roof.transparency=.3
		_prime_surface(rig,roof)

## Homes derive their furnished shader from the unaltered wall paint.
## Run that same transformation on the one-triangle house sample. The
## city owns the shared Shader, the cover owns only two temporary draws.
func _prime_home(rig:Node3D,wall:MeshInstance3D)->void:
	var site:=Node3D.new()
	wall.name="Body"
	site.add_child(wall)
	var homes:=_ready_script("homes")
	var code:String=homes.ROOMS.code_of(site) if homes!=null else ""
	site.remove_child(wall)
	site.free()
	if not code.is_empty():
		var sample:=MeshInstance3D.new()
		sample.mesh=wall.mesh
		var paper:=ShaderMaterial.new()
		paper.shader=shader_of(code)
		sample.material_override=paper
		_prime_surface(rig,sample)
	var outline:=GLOW.twin(wall.mesh)
	outline.visible=true
	_prime_surface(rig,outline)

static func _prime_surface(rig:Node3D,sample:GeometryInstance3D)->void:
	sample.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	var box:=sample.get_aabb()
	var factor:=.008/maxf(.01,box.get_longest_axis_size())
	sample.scale=Vector3.ONE*factor
	sample.position=Vector3(0,0,-1.2)-box.get_center()*factor
	rig.add_child(sample)

## The script of a part, once the loading thread has it. Null before.
func _ready_script(key:String)->GDScript:
	var path:=_script_of(key)
	if _reading.has(path) and ResourceLoader.load_threaded_get_status(path)!=ResourceLoader.THREAD_LOAD_LOADED:return null
	return _read(path)

## The art's paint takes the show's flat light, as the houses of Horseville and Cantertown do (world/look/show_light.gdshaderinc,
## v0.5.1). Before anything copies its code. Each shader once, however often the city comes and goes.
const SHOW_LIGHT:="\n#include \"res://world/look/show_light.gdshaderinc\"\n"
## FinishedZone first attaches the empty TownArt containers. Warm the
## lamps when their first windows exist, then finish all art on zone_loaded.
## Keep shaders alone between visits. Dropping their last mesh while Vulkan
## is still compiling pipelines would otherwise join those jobs mid-frame.
var _warm_zone:=0
func _show_light(zone:Node,complete:=false)->void:
	if not complete:
		if _warm_zone==zone.get_instance_id():return
		_warm_zone=zone.get_instance_id()
	var seen:Dictionary={}
	for node:Node in zone.find_children("*","GeometryInstance3D",true,false):
		_keep_paint(node.material_override as ShaderMaterial,node is MeshInstance3D)
		_keep_paint(node.material_overlay as ShaderMaterial,false)
		var mesh:Mesh
		if node is MeshInstance3D:
			mesh=node.mesh
			for i:int in node.get_surface_override_material_count():
				_keep_paint(node.get_surface_override_material(i) as ShaderMaterial,true)
		elif node is MultiMeshInstance3D and node.multimesh!=null:mesh=node.multimesh.mesh
		if mesh==null or seen.has(mesh):continue
		seen[mesh]=true
		for i:int in mesh.get_surface_count():
			_keep_paint(mesh.surface_get_material(i) as ShaderMaterial,node is MeshInstance3D)
	if complete:_family_house(zone)

func _keep_paint(look:ShaderMaterial,light:bool)->void:
	if look==null or look.shader==null:return
	var code:=look.shader.code
	if not shaders.has(code):shaders[code]=look.shader
	if light and code.contains("shader_type spatial") and not code.contains("unshaded") and not code.contains("void light(") and not code.contains("show_light"):
		look.shader=shader_of(code+SHOW_LIGHT)
	elif shaders[code]!=look.shader:look.shader=shaders[code]

## The house of Flustershy's parents. Its roof is only drawn as soft cloud, which grows too thin from far away to hide the
## slab under it: from there on a light mesh of the same cloud lies on it. Its outer walls take the pale blue of the others.
const FAMILY_ROOF:="res://world/cloudsdale/family_roof_leaf_roof.res"
# At 40 m even the full cloud bank exposes the flat ceiling. Keep
# the painted roof over the house until the eye reaches the eaves,
# and leave the loft clear of its lower surface.
const FAMILY_ROOF_FROM:=18.
const FAMILY_WALLS:="""	vec2 from_middle=(mat2(vec2(.9455,.3256),vec2(.3256,-.9455))*(house_at.xz-vec2(105.25,25.617)))/vec2(6.9,4.9);
	float outer=step(1.,max(abs(from_middle.x),abs(from_middle.y)))*smoothstep(-.05,.15,dot(house_out.xz,house_at.xz-vec2(105.25,25.617)));
	base=mix(base,mix(base,vec3(.60,.80,.96),.46)*1.06,outer);
"""
func _family_house(zone:Node)->void:
	var house:=zone.find_child("ShyHome",true,false) as Node3D
	if house==null or house.has_node(^"FarRoof"):return
	if ResourceLoader.exists(FAMILY_ROOF):
		house.add_child(_family_roof())
	_family_walls(house.get_node_or_null(^"Body") as MeshInstance3D)

func _family_roof()->MultiMeshInstance3D:
	# Forward+ fades by the node origin but culls at the AABB centre.
	# This mesh was painted in city space, 112 m from its origin. Give
	# the draw a centred pivot without moving a single roof vertex.
	var surface:=load(FAMILY_ROOF) as Mesh
	for i in surface.get_surface_count():
		_keep_paint(surface.surface_get_material(i) as ShaderMaterial,false)
	var centre:=surface.get_aabb().get_center()
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.mesh=surface
	batch.instance_count=1
	batch.set_instance_transform(0,Transform3D(Basis.IDENTITY,-centre))
	var roof:=MultiMeshInstance3D.new()
	roof.name="FarRoof"
	roof.multimesh=batch
	roof.position=centre
	roof.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	roof.visibility_range_begin=FAMILY_ROOF_FROM
	roof.visibility_range_begin_margin=6.
	if RenderingServer.get_current_rendering_method()=="forward_plus":
		roof.visibility_range_begin_margin=8.
		roof.visibility_range_fade_mode=GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return roof

func _family_walls(body_:MeshInstance3D)->void:
	var paint:=body_.get_active_material(0) as ShaderMaterial if body_!=null else null
	if paint==null or paint.shader==null:return
	var code:=paint.shader.code
	if code.count("varying flat float weight;")!=1 or code.count(" ALBEDO=min(base,vec3(1.));")!=1 or code.count("void vertex(){")!=1:return
	code=code.replace("varying flat float weight;","varying flat float weight;\nvarying vec3 house_at;\nvarying vec3 house_out;")
	code=code.replace("void vertex(){","void vertex(){\n house_at=VERTEX;house_out=NORMAL;")
	code=code.replace(" ALBEDO=min(base,vec3(1.));",FAMILY_WALLS+" ALBEDO=min(base,vec3(1.));")
	var walls:=paint.duplicate() as ShaderMaterial
	walls.shader=shader_of(code)
	body_.material_override=walls

## Asked each step while the pieces of the zone go into the world, until the first home has its lamps.
func _write_ahead(zone:Node)->void:
	var town:=zone.find_child("TownArt",true,false)
	if town==null or town.find_child("Panes",true,false)==null:return
	_show_light(zone)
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
	if not is_instance_valid(_unseen) or _unseen.is_queued_for_deletion():
		_unseen=Node3D.new()
		_unseen.name="Unseen"
		_unseen.visible=false
		add_child(_unseen)
	var row:Array=_fresh.pop_front()
	var one:=MeshInstance3D.new()
	var mat:=ShaderMaterial.new()
	mat.shader=row[1]
	one.mesh=row[0]
	one.material_override=mat
	one.cast_shadow=row[2]
	_unseen.add_child(one)
	_worn[row[1]]=true

func _close_parts()->void:
	_opening=null
	for found:Variant in parts.values():
		if is_instance_valid(found) and found.has_method("close"):found.close()
	parts.clear()

static func of(node:Node)->Node3D:
	if not is_instance_valid(node) or not node.is_inside_tree():return null
	for city:Node in node.get_tree().get_nodes_in_group(GROUP):
		if not city.is_queued_for_deletion():return city as Node3D
	return null

## The whole city comes when somebody is this near its edge, and goes when he is this far from it. The
## town, 1.6 km off, and Cantertown, 1.4 km off, see its distant view. So does the land straight below:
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
	_show_light(body,true)
	_dress_solids()
	if not _dress_asked and ResourceLoader.exists(DRESS):_dress_asked=ResourceLoader.load_threaded_request(DRESS)==OK
	_settle=3

func _on_unloaded(id:String)->void:
	if id!=ZONE:return
	_close_parts()
	_dress=null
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

## They stand before the survey and the ways look at the city, so both know them.
func _dress_solids()->void:
	if not FileAccess.file_exists(DRESS_SOLIDS):return
	var rows:Variant=JSON.parse_string(FileAccess.get_file_as_string(DRESS_SOLIDS))
	if not rows is Array:return
	var stand:=StaticBody3D.new()
	stand.name="StreetDress"
	stand.collision_mask=0
	var shapes:={}
	for row:Array in rows:
		var half:=Vector3(row[4],row[5],row[6])
		if not shapes.has(half):
			var box:=BoxShape3D.new()
			box.size=half*2.
			shapes[half]=box
		var piece:=CollisionShape3D.new()
		piece.shape=shapes[half]
		piece.transform=Transform3D(Basis(Vector3.UP,row[3]),Vector3(row[0],row[1],row[2]))
		stand.add_child(piece)
	body.add_child(stand)

func _process(_delta:float)->void:
	if body==null:return
	if _dress==null:
		if not _dress_asked or ResourceLoader.load_threaded_get_status(DRESS)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:return
		_dress_asked=false
		var kit:=ResourceLoader.load_threaded_get(DRESS) as MeshLibrary
		if kit==null:return
		_dress=BATCHES.new(body,kit)
	# The batches gate work by distance. A second timer can leave the
	# wrong street on screen for a quarter second after a camera cut.
	var eye:=preload("res://world/player_view.gd").camera(self)
	if eye==null:return
	var quality:=get_node_or_null("/root/Quality")
	_dress.focus(eye.global_position,int(quality.preset) if quality!=null else 3)

func _exit_tree()->void:
	# A return to the title screen can interrupt prefetch before the
	# parts had a chance to claim their scripts via _read().
	for path:String in _reading:ResourceLoader.load_threaded_get(path)
	_reading.clear()
	if _dress_asked:ResourceLoader.load_threaded_get(DRESS)
	_dress_asked=false

func _physics_process(delta:float)->void:
	if not _fresh.is_empty() and Time.get_ticks_msec()-_since>=HEAD_START and _wore_at!=Engine.get_process_frames():
		_wore_at=Engine.get_process_frames()
		_wear()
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
		if not _open_part(_closed.front()):return
		_closed.pop_front()
		if _closed.is_empty():
			_fit_guests()
			_trim_draw.prepare(art(),part("sky"))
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
	# At the corner of a cloud street the aisle can be past the end of
	# the backrest. Check the full foot support on these last approaches.
	var corner:=ways_off.size()
	ways_off.append(Vector3(-1.1,0,1.))
	ways_off.append(Vector3(1.1,0,1.))
	for i in ways_off.size():
		var foot:=_down(at*ways_off[i],.4,1.2)
		if foot.is_empty() or foot.normal.y<SLOPE or foot.position.y>at.origin.y-.2 or not _room(foot.position):continue
		if i>=corner and not deck(foot.position,.3,1|CLOUD).is_finite():continue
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

## Forward+ combines repeated ordinary meshes across owners, but never two MultiMeshes.
## Keep long rows as authored. Short rows of the same mesh can share one draw across
## many different streets while the renderer still culls each row independently.
class TrimDraw:
	const SOURCE:="res://world/cloudsdale/city.scn::"
	const MAX_COUNT:=6
	const SLICE:=32

	func prepare(root:Node3D,sky:Node)->void:
		if root==null or sky==null or not root.is_inside_tree() or DisplayServer.get_name()=="headless":return
		if RenderingServer.get_current_rendering_method()!="forward_plus":return
		if (int(Engine.get_version_info().hex)>>8)!=0x0405:return
		if preload("res://world/perf/try_switch.gd").off("city_rows"):return
		var trim:=root.get_node_or_null("TownArt/Trim")
		if trim==null or trim.get_script()!=null:return
		# Let the shadow manifest validate the original casters and hand off to
		# their baked shadows first. A refused handoff keeps the original flags.
		var tree:=root.get_tree()
		while sky.get("_shadow_asked")==true:
			await tree.process_frame
			if not is_instance_valid(sky) or not is_instance_valid(trim) or not trim.is_inside_tree():return
		var rows:=trim.find_children("*","MultiMeshInstance3D",true,false)
		var materials:={}
		var slab:Array=[]
		for item:Node in rows:
			if not is_instance_valid(item):continue
			var row:=item as MultiMeshInstance3D
			if row.get_parent()==null or row.get_parent().get_parent()!=trim:continue
			if row.name not in [&"Row paint",&"Row glow",&"Row crown"]:continue
			if row.get_parent().get_script()!=null or not _plain(row):continue
			var batch:=row.multimesh
			if not materials.has(batch.mesh):materials[batch.mesh]=_shared(batch.mesh)
			if not materials[batch.mesh]:continue
			slab.append([row.get_instance_id(),batch,batch.instance_count])
			if slab.size()<SLICE:continue
			RenderingServer.call_on_render_thread(_request.bind(slab,self))
			slab=[]
			await tree.process_frame
			if not is_instance_valid(trim) or not trim.is_inside_tree():return
		if not slab.is_empty():RenderingServer.call_on_render_thread(_request.bind(slab,self))

	func _plain(row:MultiMeshInstance3D)->bool:
		var batch:=row.multimesh
		if batch==null or batch.mesh==null or batch.get_script()!=null:return false
		if batch.instance_count<1 or batch.instance_count>MAX_COUNT:return false
		if batch.visible_instance_count!=-1 and batch.visible_instance_count!=batch.instance_count:return false
		if batch.transform_format!=MultiMesh.TRANSFORM_3D or batch.use_colors or batch.use_custom_data:return false
		if not batch.resource_path.begins_with(SOURCE) or row.get_base()!=batch.get_rid():return false
		if batch.custom_aabb!=AABB() or row.custom_aabb!=AABB() or not row.visibility_parent.is_empty():return false
		if row.material_override!=null or row.material_overlay!=null or row.transparency!=0.:return false
		return row.get_child_count(true)==0 and row.get_script()==null and row.global_basis.is_equal_approx(Basis.IDENTITY)

	func _shared(mesh:Mesh)->bool:
		if not mesh is ArrayMesh or mesh.get_surface_count()!=1 or (mesh as ArrayMesh).get_blend_shape_count()!=0:return false
		var mat:=mesh.surface_get_material(0) as ShaderMaterial
		if mat==null or mat.shader==null or mat.next_pass!=null:return false
		var code:=mat.shader.code
		for token:String in ["INSTANCE_ID","INSTANCE_CUSTOM","NODE_POSITION","instance uniform","ALPHA =","ALPHA="]:
			if code.contains(token):return false
		return true

	# Reading batch.buffer directly would stall all in-flight GPU frames for each
	# tiny row. Keep the resource alive until its asynchronous copy is delivered.
	# Only the main thread resolves the node ID or changes the scene.
	func _request(slab:Array,hold:RefCounted)->void:
		var device:=RenderingServer.get_rendering_device()
		if device==null:return
		for entry:Array in slab:
			var batch:MultiMesh=entry[1]
			var buffer:=RenderingServer.multimesh_get_buffer_rd_rid(batch.get_rid())
			if buffer.is_valid():
				device.buffer_get_data_async(buffer,_receive.bind(entry,hold),0,48*int(entry[2]))

	func _receive(data:PackedByteArray,entry:Array,hold:RefCounted)->void:
		call_deferred(&"_install",data,entry,hold)

	func _install(data:PackedByteArray,entry:Array,_hold:RefCounted)->void:
		var row:=instance_from_id(entry[0]) as MultiMeshInstance3D
		if row==null or not row.is_inside_tree() or row.is_queued_for_deletion():return
		if row.multimesh!=entry[1] or not _plain(row):return
		var batch:=row.multimesh
		if batch.instance_count!=entry[2] or data.size()!=48*batch.instance_count:return
		var numbers:=data.to_float32_array()
		var mesh_box:=batch.mesh.get_aabb()
		var box:=AABB()
		var poses:Array[Transform3D]=[]
		for n:int in range(0,numbers.size(),12):
			var pose:=Transform3D(Vector3(numbers[n],numbers[n+4],numbers[n+8]),
				Vector3(numbers[n+1],numbers[n+5],numbers[n+9]),
				Vector3(numbers[n+2],numbers[n+6],numbers[n+10]),
				Vector3(numbers[n+3],numbers[n+7],numbers[n+11]))
			if not pose.is_finite() or pose.basis.determinant()<=0.:return
			# MultiMesh uses the parent's normal transform. Do not switch a
			# non-uniformly scaled piece to a different normal transform.
			var scale:=pose.basis.get_scale()
			if scale[scale.min_axis_index()]<.9*scale[scale.max_axis_index()]:return
			var piece:=pose*mesh_box
			box=piece if poses.is_empty() else box.merge(piece)
			poses.append(pose)
		# Either every item in this row can keep its original world box, or the
		# entire MultiMesh stays in place. Do all checks before changing the tree.
		var bounds:Array[AABB]=[]
		if poses.size()>1:
			for pose:Transform3D in poses:
				var local:=_local_box(pose,mesh_box,box,poses)
				if local==AABB():return
				bounds.append(local)
		for i:int in poses.size():
			var pose:=poses[i]
			var leaf:=MeshInstance3D.new()
			leaf.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
			leaf.mesh=batch.mesh
			leaf.transform=pose
			leaf.layers=row.layers
			leaf.cast_shadow=row.cast_shadow
			leaf.gi_mode=row.gi_mode
			leaf.extra_cull_margin=row.extra_cull_margin
			leaf.visibility_range_begin=row.visibility_range_begin
			leaf.visibility_range_end=row.visibility_range_end
			if row.has_meta(&"far_cap_own_end"):leaf.set_meta(&"far_cap_own_end",row.get_meta(&"far_cap_own_end"))
			leaf.visibility_range_begin_margin=row.visibility_range_begin_margin
			leaf.visibility_range_end_margin=row.visibility_range_end_margin
			leaf.visibility_range_fade_mode=row.visibility_range_fade_mode
			if not bounds.is_empty():leaf.custom_aabb=bounds[i]
			var size:=pose.basis.get_scale()
			leaf.lod_bias=row.lod_bias/size[size.max_axis_index()]
			row.add_child(leaf,false,Node.INTERNAL_MODE_BACK)
		# Retain the original node, resource, path, transforms and visibility
		# hierarchy. Only its duplicate renderer base leaves the scenario.
		row.set_base(RID())

	# AABB projection maps half-extents by abs(basis). Solving that map
	# directly avoids projecting a rotated world box into local axes and back,
	# which can nearly double the projected extent. Always enclose the mesh.
	func _local_box(pose:Transform3D,piece:AABB,world:AABB,poses:Array[Transform3D])->AABB:
		var back:=pose.affine_inverse()
		var middle:=back*world.get_center()
		var extent:=(piece.get_center()-middle).abs()+piece.size*.5
		var axes:=Basis(pose.basis.x.abs(),pose.basis.y.abs(),pose.basis.z.abs())
		if absf(axes.determinant())>.001*pose.basis.determinant():
			extent=extent.max(axes.inverse()*(world.size*.5))
		else:
			# At 45 degrees two projected axes can coincide. Rebuild the
			# enclosure from the individual pieces in this coordinate system.
			for other:Transform3D in poses:
				var local:=(back*other)*piece
				extent=extent.max((local.get_center()-middle).abs()+local.size*.5)
		if not middle.is_finite() or not extent.is_finite():return AABB()
		var candidate:=AABB(middle-extent,extent*2.)
		var projected:=pose*candidate
		if projected.position.distance_to(world.position)>.001 or projected.end.distance_to(world.end)>.001:
			return AABB()
		return candidate
