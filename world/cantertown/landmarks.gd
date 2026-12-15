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
const CLOUD_LAYER:=1 << 18
const BANDS:=["silhouette","district","building"]

class Place:
	var info:Dictionary
	var node:Node3D
	var visual:MeshInstance3D
	var bound:AABB
	var chairs:Array[StaticBody3D]=[]
	var fittings: ROOM
	var current:=-1
	var timepiece:TIMEPIECE
	var in_use:=false
	var middle:float
	var close:float
	var scale:float

	func distance(point:Vector3)->float:
		var p:=node.transform.affine_inverse()*point
		return p.distance_squared_to(p.clamp(bound.position,bound.end))
	func dress(level:int)->void:
		if level==current:return
		current=level
		if not visual:return
		if timepiece:timepiece.set_active(level>0)
		if level<0:
			visual.hide()
			visual.mesh=null
			return
		var path:=DIR+str(info.id)+"_"+str(BANDS[level])+".res"
		var mesh:=load(path) as Mesh
		if mesh:
			visual.mesh=mesh
			visual.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if level==0 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			visual.show()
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

static func v(a:Array)->Vector3:return Vector3(a[0],a[1],a[2])

func install(anchor:Node3D,physical:bool,exteriors:bool)->void:
	name="Civic"
	anchor.add_child(self)
	physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	solid=physical
	visual=exteriors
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
	shape.shape=load(DIR+str(o.id)+"_solid.res")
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


func _instruments(p: Vector3, inventory: Node) -> void:
	for place: Place in platforms:
		var close := place.distance(p)<1600.
		if is_instance_valid(place.fittings):
			if not close and not place.fittings.busy():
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

func focus(eye: Vector3, quality: int, inventory: Node = null) -> void:
	var p:=to_local(eye)
	if solid: _instruments(p,inventory)
	var sq:=p.length_squared()
	if quality==tier and last.distance_squared_to(p)<(8. if sq<800.*800. else 340.):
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
		var level:=2 if d<place.close else 1 if d<place.middle else 0
		if distance>6600.*6600.:level=-1
		place.dress(level)
	if palace:palace.focus(eye,quality,inventory)

