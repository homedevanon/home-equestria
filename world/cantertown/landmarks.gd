extends Node3D
## Civic buildings light up in the same dusk as the houses. The outer model
## streams by distance, while stonework and usable seating stay on the survey.
const DIR:="res://world/cantertown/civic/"
const INDEX:=DIR+"index.json"
const SHAPES:=preload("res://world/household/surfaces.gd")
const ROOM := preload("res://world/household/room.gd")
const SLOT:=preload("res://world/life/seat.gd")
const SIGN := preload("res://world/express/workshop.gd")
const TIMEPIECE:=preload("res://world/cantertown/timepiece.gd")
const PALACE:=preload("res://world/cantertown/palace.gd")
var palace:PALACE
const VENUES:=preload("res://world/cantertown/public_rooms.gd")
var venues:=VENUES.new()
const CLOUD_LAYER:=1 << 18
const BANDS:=["silhouette","district","building"]
const TRY:=preload("res://world/perf/try_switch.gd")
## These are not in the far views of the city (tools/cantertown/bake_far.gd): they fly or sail.
const MOVING:=["airliner","airship"]
const SHADE:=preload("res://world/cantertown/shade.tres")

class Place:
	## In the middle distance a building throws the shadow of its far model: a third of the triangles, once per
	## shadow map. Right beside you it throws its own, or the ornaments on its walls would lose theirs.
	static var light_shadows:bool=not TRY.off("canter_shadow")
	var info:Dictionary
	var node:Node3D
	var visual:MeshInstance3D
	var interior:Mesh:
		set(value):
			interior=value
			shade()
	var far:=false
	## The far model, kept in memory: it is what throws the shadow near by.
	var outline:Mesh
	var caster:MeshInstance3D
	var closed:Mesh
	var bound:AABB
	var chairs:Array[StaticBody3D]=[]
	var fittings: ROOM
	var current:=-1
	var wanted:=-1
	var timepiece:TIMEPIECE
	var in_use:=false
	var middle:float
	var close:float
	var scale:float

	func distance(point:Vector3)->float:
		var p:=node.transform.affine_inverse()*point
		# A top-level vehicle keeps its scene parent but has no transform
		# parent. The distance argument is in the district's local space.
		if node.top_level:
			var district:=node.get_parent() as Node3D
			if not is_instance_valid(district):return INF
			p=node.to_local(district.to_global(point))
		return p.distance_squared_to(p.clamp(bound.position,bound.end))
	func asset(level:int)->String:
		if info.id=="airliner":return "res://world/vehicles/sundrop/panorama_"+str(BANDS[level])+".res"
		return DIR+str(info.id)+"_"+str(BANDS[level])+".res"

	func dress(level:int,ready:Mesh=null)->void:
		if level==current:return
		current=level
		if not visual:return
		if timepiece:timepiece.set_active(level>0)
		if level<0:
			closed=null
			if interior:return
			visual.hide()
			visual.mesh=null
			return
		var mesh:=ready if ready!=null else load(asset(level)) as Mesh
		if mesh:
			closed=mesh
			if level==0:outline=mesh
			visual.mesh=interior if interior else mesh
			shade()
			visual.visible=not far
	## An open house keeps its own shadow: the sun has to come in through the windows.
	func shade()->void:
		if not visual:return
		preload("res://world/look/glazing/leadwork.gd").bind(visual)
		var by_outline:bool=light_shadows and current==1 and interior==null and outline!=null
		if by_outline and caster==null:
			caster=MeshInstance3D.new()
			caster.name="Shade"
			caster.mesh=outline
			caster.material_override=SHADE
			caster.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
			caster.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			visual.add_child(caster)
		if caster:caster.visible=by_outline
		visual.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if current<=0 or by_outline else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	func seating(live:bool)->void:
		if chairs.is_empty() or live==in_use:return
		if live:
			for chair in chairs:
				var s:Dictionary=chair.get_meta("chair")
				var count:=int(s.count)
				for j in count:
					var rest:=SLOT.new()
					rest.name="Seat"+str(j)
					rest.depth=s.size[2]
					rest.rotation.y=PI
					rest.position=Vector3(s.size[0]*((j+.5)/count-.5),s.size[1],.018)
					chair.add_child(rest)
			in_use=true
		else:
			for chair in chairs:
				for s in chair.get_children():
					if s is SLOT and not s.free_for():return
			for chair in chairs:
				for s in chair.get_children():
					if s is SLOT:s.free()
			in_use=false

# The furnished platform has no house, keys or resident state. Stage
# instruments and viewing scopes use the same bindings as at home.
var platforms: Array[Place] = []
var structures:Dictionary={}
var lamp_points:=PackedVector3Array()
var last:=Vector3.INF
var tier:=-1
var visual:bool
var solid:bool

# Keep showing the current exterior during a level change. Decorative
# detail must never hold up a flight across town, a seat or a collision.
# A job refers to one asset. Only the latest requested band can go live.
const DETAIL_LOADS:=2
var _loading:={}
var _next:={}
## Far models still on their way for a shadow. Until then the building throws its own.
var _outlines:={}

func _outline(place:Place)->void:
	if not Place.light_shadows or place.current!=1 or place.outline!=null:return
	var path:=place.asset(0)
	if not _outlines.has(path) and ResourceLoader.load_threaded_request(path)==OK:_outlines[path]=place

func set_light_shadows(on:bool)->void:
	Place.light_shadows=on
	for place:Place in structures.values():
		_outline(place)
		place.shade()

func _shadows()->void:
	for path:String in _outlines.keys():
		if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:continue
		var place:Place=_outlines[path]
		_outlines.erase(path)
		place.outline=ResourceLoader.load_threaded_get(path) as Mesh
		place.shade()
		return

func _detail(place:Place,level:int,distance:float)->void:
	place.wanted=level
	_next.erase(place)
	if place.current==level:return
	if level<0 or place.current<0:
		place.dress(level)
		_outline(place)
		return
	_next[place]=distance

func _advance()->void:
	if not _outlines.is_empty():_shadows()
	if _loading.is_empty() and _next.is_empty():return
	for path:String in _loading.keys():
		if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:continue
		var value:=ResourceLoader.load_threaded_get(path) as Mesh
		var place:Place=_loading[path]
		_loading.erase(path)
		if value and _next.has(place) and place.wanted>=0 and path==place.asset(place.wanted):
			place.dress(place.wanted,value)
			_outline(place)
			_next.erase(place)
		elif not value and place.wanted>=0 and path==place.asset(place.wanted):
			_next.erase(place)
		# At most one mesh replacement per frame.
		break
	if _loading.size()>=DETAIL_LOADS:return
	var pick:Place
	var best:=INF
	for place:Place in _next:
		if _next[place]>=best or _loading.has(place.asset(place.wanted)):continue
		pick=place
		best=_next[place]
	if not pick:return
	var path:=pick.asset(pick.wanted)
	if ResourceLoader.load_threaded_request(path)==OK:_loading[path]=pick
	else:_next.erase(pick)

func _exit_tree()->void:
	venues.close()
	_next.clear()
	for path in _loading:ResourceLoader.load_threaded_get(path)
	_loading.clear()
	for path in _outlines:ResourceLoader.load_threaded_get(path)
	_outlines.clear()

static func v(a:Array)->Vector3:return Vector3(a[0],a[1],a[2])

func install(anchor:Node3D,physical:bool,exteriors:bool)->void:
	name="Civic"
	anchor.add_child(self)
	physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	solid=physical
	visual=exteriors
	if solid:venues.install(self)
	var district:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(INDEX))
	for id:String in district:
		_place(district[id])
	if solid:
		add_to_group("civic_buildings")
		palace=PALACE.new()
		palace.install(structures,visual)

func _place(o:Dictionary)->void:
	var place:=Place.new()
	structures[o.id]=place
	place.info=o
	var site:=Node3D.new()
	site.transform=Transform3D(Basis(Vector3.UP,o.angle),Vector3(o.at[0],o.grade,o.at[1]))
	site.name=str(o.id).to_pascal_case()
	site.set_meta("civic_address",o.name)
	place.node=site
	add_child(site)
	var ext:=AABB(v(o.bounds[0]),v(o.bounds[1])-v(o.bounds[0]))
	place.scale=clampf(ext.size.length()*.035,.847,2.3)
	place.bound=ext
	place.middle=176.*place.scale
	place.close=39.*place.scale
	# Distance is already measured from the nearest edge of the whole
	# property. The gardens cover up to 307 m, so scaling again was
	# keeping their building detail and full shadows across the district.
	if o.id in ["maze_lawn","garden"]:place.close=33.
	if visual:
		place.visual=MeshInstance3D.new()
		place.visual.name="Exterior"
		place.visual.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
		site.add_child(place.visual)
		if o.extras.has("nameplates"): _signs(place.visual, o.extras.nameplates)
		if o.extras.has("moving"):
			place.timepiece=TIMEPIECE.new()
			place.timepiece.visible=false
			place.timepiece.mount(site,DIR,o)
	if not solid:return
	if o.has("arrival"):
		var waypoint := Node3D.new()
		waypoint.name = "NavigationAnchor"
		waypoint.position = v(o.arrival)
		site.add_child(waypoint)
		waypoint.set_meta("city_place",o.id)
		waypoint.add_to_group("cantertown_arrivals")
		var label: String = {"donuts":"Joe’s Donuts","produce":"The Orchard in Cantertown"}.get(o.id,o.name)
		site.set_meta("ai_id","cantertown_"+str(o.id))
		site.set_meta("ai_label",label)
		site.add_to_group("ai_observable")
	if o.extras.has("fittings"): platforms.append(place)
	var kind:String=o.extras.get("kind","civic")
	var wall:=SHAPES.body(site,"Fabric",CLOUD_LAYER if kind=="cloud" else 1)
	wall.set_meta("canter_kind",kind)
	var shape:=CollisionShape3D.new()
	shape.name="Shell"
	var fabric:=venues.attach(o.id,place)
	shape.shape=load(fabric if not fabric.is_empty() else DIR+str(o.id)+"_solid.res")
	wall.add_child(shape)
	for b:Array in o.guards:
		SHAPES.box(wall,SHAPES.at(b[0]),SHAPES.size(b[1]),b[2])
	for s:Dictionary in o.seats:
		var chair:=SHAPES.body(site,"Place"+str(place.chairs.size()),1,Transform3D(Basis(Vector3.UP,s.turn),v(s.foot)))
		chair.set_meta("chair",s)
		var sz:=v(s.size)
		SHAPES.box(chair,Vector3.UP*(sz.y*.5-.032),Vector3(sz.x,sz.y+.064,sz.z))
		if s.type=="bench":
			var back:=SHAPES.body(chair,"SeatUpper")
			SHAPES.box(back,Vector3(0,sz.y+.28,-sz.z*.5),Vector3(sz.x,.55,.12))
		place.chairs.append(chair)
	for lamp:Array in o.lamps:
		lamp_points.append(site.transform*SHAPES.at(lamp[0]))

## Fit the town name to the permanent enamel panels, including player edits.
func _signs(parent: Node3D, specs: Array) -> void:
	var plates: Array[Label3D] = []
	for spec: Dictionary in specs:
		var a: Array = spec.at
		var line := SIGN.label(parent, "", Vector3(a[0], a[2], -a[1]), spec.width, spec.height,
			"fff5db", true, spec.turn)
		line.name = "CitySign" + str(parent.get_child_count())
		line.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		line.set_meta("suffix", " Station" if spec.station else "")
		plates.append(line)
	_station_name("", plates)
	var names := get_node_or_null("/root/Names")
	if names: names.connect("changed", _station_name.bind(plates))


func _station_name(key: String, plates: Array[Label3D]) -> void:
	if not key.is_empty() and key != "cantertown": return
	var town := SIGN.station(true)
	for line: Label3D in plates:
		SIGN.set_copy(line, town + str(line.get_meta("suffix")))


## When a platform in use may be asked again whether it is free: the question searches all its nodes (0.4 ms).
var _ask_at := 0

func _instruments(p: Vector3, inventory: Node) -> void:
	var now := Time.get_ticks_msec()
	var ask := now >= _ask_at
	if ask: _ask_at = now + 487
	for place: Place in platforms:
		var close := place.distance(p)<1600.
		if is_instance_valid(place.fittings):
			if not close and ask and not place.fittings.busy():
				place.fittings.art.queue_free()
				place.fittings = null
			else:
				place.fittings.bind_inventory(inventory)
			continue
		if not close: continue
		var source := load(DIR + str(place.info.extras.fittings) + "_fit.scn") as PackedScene
		if not source: continue
		var deck := source.instantiate()
		place.node.add_child(deck)
		var room := ROOM.new()
		room.name = "Fittings"
		deck.add_child(room)
		room.setup(deck, "cantertown:" + str(place.info.id), {}, inventory)
		place.fittings = room

## district.gd shows the whole city as one mesh. The buildings stay loaded behind it.
func set_far(on:bool)->void:
	for place:Place in structures.values():
		if place.info.id in MOVING:continue
		place.far=on
		if place.visual and place.current>=0:place.visual.visible=not on

func focus(eye: Vector3, quality: int, inventory: Node = null) -> void:
	var p:=to_local(eye)
	if solid:
		_instruments(p,inventory)
		venues.focus(eye,quality,inventory)
	var sq:=p.length_squared()
	if quality==tier and last.distance_squared_to(p)<(8. if sq<800.*800. else 340.):
		_advance()
		if palace:palace.focus(eye,quality,inventory)
		return
	tier=quality
	last=p
	var range_scale:float=[.442,.648,.794,1.,1.26][clampi(tier,0,4)]
	for place:Place in structures.values():
		var distance:=place.distance(p)
		place.seating(distance<7618.)
		if not visual:continue
		var d:=sqrt(distance)/range_scale
		var door:=place.close
		if place.current==2:door+=3.
		var level:=2 if d<door else 1 if d<place.middle else 0
		if distance>6600.*6600.:level=-1
		_detail(place,level,distance)
	_advance()
	if palace:palace.focus(eye,quality,inventory)

