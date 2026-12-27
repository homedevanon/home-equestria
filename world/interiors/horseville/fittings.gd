extends RefCounted
## Restore gameplay to the individual pieces, then batch the static painted
## surfaces with their second UV channel intact. Use the shared kit and souvenir resources.
const ROOMS := preload("res://world/interiors/horseville/room_layout.gd")
const CABINETS := preload("res://world/interiors/horseville/cabinets.gd")
const PAINT := preload("res://world/interiors/horseville/palette.gd")
const LIGHT := preload("res://world/props/lamps/kit_lamp.gd")
const INKWELL := preload("res://world/interiors/horseville/inkwell.res")
const BOOKS := preload("res://world/books/shelf_books.gd")
const SHELVES := {"levels":[[.23,.31],[.56,.30],[.88,.31],[1.21,.19]],"x":[-.48,.48],"front":.20}
const LAMPS := {"table-lamp":"table_lamp","floor-lamp":"cone_lamp","wall-sconce":"wall_sconce",
	"pendant-lamp":"pendant","candle-niche":"candle_niche"}
const ACTIVITY := {"kitchen-island":"cook","compact-kitchen":"cook","bookshelf":"read",
	"fireplace":"fireside","sofa":"sofa","floor-cushion":"window_seat"}

var home: Node3D
var plan: ROOMS
var material: ShaderMaterial
var units: float
var static_parts := {}

# The town furnisher owns the shared seating and cooking services.
var _seat_installer: Callable
var _stove_installer: Callable

func _init(target: Node3D, layout: ROOMS, seats: Callable, stove: Callable) -> void:
	_seat_installer = seats
	_stove_installer = stove
	home = target
	plan = layout
	material = PAINT.of(home)
	units = 1./home.global_basis.x.length()

static func _seat(id: String) -> Dictionary:
	var upper := []
	var pads := []
	var seats := []
	match id:
		"sofa","armchair":
			var half := .856 if id=="sofa" else .393
			pads = [[[0,.21,.025],[2.*half,.42,.68]]]
			upper = [[[0,.643,-.284],[2.*half+.09,.446,.224]]]
			for s: int in [-1,1]:
				upper.append([[s*half,.555,.01],[.228,.28,.67]])
			seats = [[-.42,.42,.11],[.42,.42,.11]] if id=="sofa" else [[0,.42,.11]]
		"chaise-longue":
			pads = [[[0,.23,.044],[1.79,.46,.667]]]
			upper = [[[-.827,.578,.018],[.286,.442,.642]],[[-.584,.55,.01],[.224,.204,.52]]]
			seats = [[-.104,.46,.058],[.50,.46,.058]]
		"wooden-bench":
			pads = [[[0,.244,0],[1.49,.488,.403]]]
			seats = [[-.38,.488,0],[.38,.488,0]]
		"chair","writing-chair":
			pads = [[[0,.232,.014],[.534,.464,.517]]]
			upper = [[[0,.687,-.233],[.514,.456,.083]]]
			seats = [[0,.464,.061]]
		"floor-cushion":
			pads = [[[0,.1,0],[.642,.20,.642]]]
			seats = [[0,.20,0]]
	# Seating._front walks half a depth plus .55 m from the seat marker.
	var depth: float = (ROOMS.models[id].bounds.end.z+ROOMS.LANDING-seats[0][2]-.55)*2.
	return {"seats":seats,"depth":depth,"solid":pads,"upper":upper}

static func _shape(body: StaticBody3D, shape: Shape3D, at: Vector3) -> void:
	var holder := CollisionShape3D.new()
	holder.shape = shape
	holder.position = at
	body.add_child(holder)

static func _box(body: StaticBody3D, at: Vector3, size: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	_shape(body,box,at)

static func _solid(root: Node3D, id: String, bounds: AABB) -> void:
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.collision_layer = 1
	body.collision_mask = 0
	if CABINETS.models.has(id):
		_shape(body,CABINETS.shape(CABINETS.models[id].closed),Vector3.ZERO)
		root.add_child(body)
		return
	match id:
		"bookshelf":
			# Keep hands and book spines free, including the return slots.
			_box(body,Vector3(0,.735,-.181),Vector3(1.04,1.47,.079))
			for side: int in [-1,1]:
				_box(body,Vector3(side*.532,.74,0),Vector3(.107,1.48,.436))
			_box(body,Vector3(0,.115,0),Vector3(.96,.23,.416))
			for row: float in [.56,.88,1.21,1.443]:
				_box(body,Vector3(0,row-.009,0),Vector3(.977,.018,.423))
			_box(body,Vector3(0,1.474,0),Vector3(1.21,.064,.47))
		"coffee-table","round-cafe-table":
			# Arrival checks the collision AND the triangles over the gift
			# rectangle. Use a square within the rim, then support the rim.
			var top: float = ROOMS.TOP[id]
			var rim := CylinderShape3D.new()
			rim.radius = bounds.size.x*.49
			rim.height = .081
			_shape(body,rim,Vector3(0,top-.041,0))
			_box(body,Vector3(0,top-.154,0),Vector3(.587,.308,.587))
			_box(body,Vector3(0,(top-.304)*.5,0),Vector3(.26,top-.304,.26))
		"writing-desk","dining-table":
			var top: float = ROOMS.TOP[id]
			_box(body,Vector3(0,top-.082,0),Vector3(bounds.size.x,.164,bounds.size.z))
			for side: int in [-1,1]:
				for end: int in [-1,1]:
					_box(body,Vector3(side*(bounds.size.x*.5-.119),top*.44,end*(bounds.size.z*.5-.095)),Vector3(.128,top*.88,.134))
			if id=="writing-desk": _box(body,Vector3(0,.93,-.24),Vector3(1.33,.238,.14))
		"bedside-table","dresser":
			_box(body,Vector3(0,bounds.size.y*.5,0),Vector3(bounds.size.x,bounds.size.y,.472 if id=="bedside-table" else .589))
		"baked-pie","lemonade","preserves","yarn-basket",\
		"garden-hat","dried-lavender","apple-board","garden-plate","moon-plate",\
		"letter-bag","artist-palette","paper-kite","reed-pipes","porch-chimes",\
		"cottage-crockery-rack","clock","picture-hills","picture-night","journal","cottage-tea-set",\
		"fruit-dish","posy","planter","fireplace","cradle","pull-snail","vanity","wardrobe","pantry":
			# Reuse the measured surfaces for irregular hollows, rims, leaves
			# and handles instead of blocking a hand with the bounding box.
			if not _shapes.has(id):
				var mesh: Mesh = INKWELL if id=="journal" else ROOMS.models[id].body
				var shape: ConcavePolygonShape3D = mesh.create_trimesh_shape()
				shape.backface_collision = true
				_shapes[id] = shape
			_shape(body,_shapes[id],Vector3.ZERO)
		_:
			_box(body,bounds.get_center(),bounds.size)
	root.add_child(body)

static var _shapes: Dictionary

func _shelf(model: Node3D, p: Dictionary) -> void:
	var anchor := Node3D.new()
	anchor.name = "Books"
	model.add_child(anchor)
	var entropy := RandomNumberGenerator.new()
	var prefix := "%s:%d"%[plan.key,p.index]
	entropy.seed = hash("books:"+prefix)
	var density := float(plan.shelf[1]) if not plan.shelf.is_empty() else (1.6 if plan.interest=="reader" else 1.)
	# Keep the fabric draw in the random stream, even when the ink changes.
	var colours: PackedVector4Array = material.get_shader_parameter("pigments")
	var fabric := colours[int(PAINT.BASE.get_meta("color_slots").cloth)]
	var tone := Color(fabric.x,fabric.y,fabric.z).linear_to_srgb().to_html(false)
	BOOKS.fill(anchor,SHELVES,entropy,prefix,density,{"fabric":tone})

func _activity(p: Dictionary) -> void:
	if not ACTIVITY.has(p.id) or not p.has("stand"): return
	var marker := Marker3D.new()
	var kind: String = ACTIVITY[p.id]
	marker.name = "Spot_%s_%d"%[kind,p.index]
	var towards: float = p.yaw if p.id in ROOMS.SEATS else p.yaw+PI
	marker.transform = Transform3D(Basis(Vector3.UP,towards),ROOMS.xyz(p.stand,p.get("upper",plan.level[p.room]))*units+Vector3.UP*float(home.floor_y))
	marker.set_meta("activity",kind)
	marker.set_meta("furniture",p.id)
	marker.add_to_group("house_activity_spots")
	home.add_child(marker)

static func _range(mesh: MeshInstance3D, shadows: bool) -> void:
	mesh.visibility_range_end = 40.
	mesh.visibility_range_end_margin = 4.
	mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func place(p: Dictionary) -> void:
	var item: Dictionary = ROOMS.models[p.id]
	var model := Node3D.new()
	var cooking: bool = p.id in ROOMS.STOVES
	var seat: bool = p.id in ROOMS.SEATS
	var lamp := LAMPS.has(p.id)
	var rug: bool = p.id.begins_with("rug-") or p.id=="doormat"
	var scale: float = units*p.scale
	var pose := Basis(Vector3.UP,p.yaw).scaled(Vector3.ONE*scale)
	var origin := ROOMS.xyz(p.pos,plan.elevate(p.room,p.lift))*units
	origin.y += float(home.floor_y)
	model.transform = Transform3D(pose,origin)
	model.name = "Furniture_%s_%d"%[plan.counter_key if cooking else p.id,p.index]
	model.add_to_group("house_furniture")
	model.set_meta("furniture",p.id)
	if p.get("welcome_table",false): model.set_meta("welcome_table",true)
	if p.has("decoration"): model.set_meta("occupied_top",true)
	elif ROOMS.TOP.has(p.id): model.set_meta("candle_pin",Vector3(0,ROOMS.TOP[p.id],.023))
	if p.has("support"): model.set_meta("standing_on",p.support)
	var body := MeshInstance3D.new()
	var cabinet := CABINETS.models.has(p.id)
	body.mesh = INKWELL if p.id=="journal" else item.body
	if cabinet: body.mesh = CABINETS.models[p.id].closed
	body.name = "Painted"
	body.material_override = material
	var casts: bool = p.size[p.size.max_axis_index()]>=1.6 and not rug
	_range(body,casts)
	model.add_child(body)
	if item.has("glass"):
		var glow := MeshInstance3D.new()
		glow.name = "Glass"
		glow.mesh = item.glass
		_range(glow,false)
		model.add_child(glow)
	if seat:
		var couch: bool = p.id=="sofa"
		_seat_installer.call(model,_seat(p.id),AABB(),1.,couch)
		if couch:
			model.set_meta("sleep_couch",p.get("sleep_couch",false))
			model.get_node("Seating/Couch").set_meta("layout_sleep_allowed",p.get("sleep_couch",false))
	elif not lamp and not cooking and not rug:
		_solid(model,p.id,item.bounds)
	home.add_child(model)
	if p.id=="wardrobe" and model.has_node("Collision"):
		preload("res://world/customization/thread/station.gd").install(model.get_node("Collision"),plan.key+".wardrobe."+str(p.index),"",model)
	if lamp:
		LIGHT.attach(model,LAMPS[p.id])
	elif cooking:
		_stove_installer.call(model,home,p.id)
	elif p.id=="bookshelf":
		_shelf(model,p)
	elif p.id=="journal":
		_reading_desk(model,plan.key)
	if cabinet:
		CABINETS.attach(model,p.id,"%s|%s|%d" % [plan.key,p.id,p.index],body)
	_activity(p)
	# Arrival, mail and the candle system inspect the table it stands on.
	if not lamp and not cooking and not cabinet and not ROOMS.TOP.has(p.id):
		static_parts.get_or_add(casts,[]).append(body)

## Keep the original kit, desk footprint, feather and inkwell. The stack and
## open journal are now independent loans and leave a real gap when taken.
static func _reading_desk(model: Node3D, key: String) -> void:
	BOOKS.stack(model,Transform3D(Basis(Vector3.UP,PI*.5),Vector3(-.231,0,-.043)),
		key+":desk",3,Vector3(.169,.04,.218))
	BOOKS.stack(model,Transform3D(Basis.IDENTITY,Vector3(.086,0,.033)),
		key+":journal",1,Vector3(.135,.02,.159),true)

func _porch_light() -> void:
	var door: Dictionary = home.get_meta("cottage_plan").door
	if not door.has("sconce"): return
	var xyz: Array = door.sconce
	var pos := Vector3(xyz[0],xyz[1],xyz[2])*plan.ratio
	pos.y += float(home.floor_y)/units
	pos.z += .0041
	var lamp := LIGHT.create("wall_lantern")
	lamp.name = "Furniture_wall-lantern_door"
	lamp.set_meta("furniture","wall-lantern")
	lamp.add_to_group("house_furniture")
	lamp.transform = Transform3D(Basis.from_scale(Vector3.ONE*units),pos*units)
	home.add_child(lamp)
	for mesh: MeshInstance3D in lamp.find_children("*","MeshInstance3D",true,false):
		mesh.visibility_range_end = 70.
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func merge() -> void:
	_porch_light()
	home.set_meta("cottage_paths",preload("res://world/buildings/cottage_paths.gd").new(home,plan))
	# As in WindowBatcher, append the Blender surfaces in the parent frame.
	# SurfaceTool preserves the two UV sets. Seats, books, switches and every
	# physics owner continue to live on their own nodes after batching.
	for casts: bool in static_parts:
		var parts: Array = static_parts[casts]
		if parts.size()<2: continue
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(material)
		for body: MeshInstance3D in parts:
			var anchor := body.get_parent() as Node3D
			preload("res://world/performance/draw_source.gd").append(tool,body.mesh,anchor.transform)
			body.set_meta("merged_into_cottage",true)
			body.hide()
			# The blue outline shows the one piece again while he looks at it (world/ui/interact_outline.gd).
			body.set_meta(&"batched_hidden",true)
		var batch := MeshInstance3D.new()
		batch.name = "Cabinetry" if casts else "Furnishings"
		batch.mesh = preload("res://world/performance/house_stream.gd").finish(tool,material)
		batch.add_to_group("house_furniture")
		_range(batch,casts)
		home.add_child(batch)
