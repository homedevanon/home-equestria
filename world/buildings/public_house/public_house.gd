extends "res://world/buildings/authored_home.gd"
## One address, one floor. The front door and seats use the same travel and
## reservation code as a cottage. No residential claim or private bedroom.
const BUILDING := "res://world/buildings/public_house/wayside.scn"
const AREA := Rect2(-10.11,-6.84,20.22,13.68)
const LOT := Vector3(-149.,0.,-121.)
const ENTRY := Vector3(-1.055,0.,6.768)
const HINGE := preload("res://world/buildings/hinged_door.gd")
const SEAT := preload("res://world/life/seat.gd")
const DARTS := preload("res://world/buildings/public_house/darts.gd")
const TAP := preload("res://world/buildings/public_house/draught.gd")
const STAGE := preload("res://world/buildings/public_house/stage.gd")
const WAYS := preload("res://world/buildings/public_house/pub_ways.gd")
const ART := preload("res://world/buildings/show_rooms/room_art.gd")
const GAMES := preload("res://world/buildings/public_house/table_games.gd")
var business_open := true
var chairs: Array[Node3D] = []
var taps: Array[Node3D] = []
var darts: Node3D
var stage: Node3D
## Standing place -> the visitor who has it (pub_visit.gd).
var standing := {}
var host: Node
var art: Node3D
var hands: Array[MeshInstance3D] = []
var illumination: Array[OmniLight3D] = []
var timepiece := -1
var room_lit := false
var _props: Dictionary

static func attach(game: Node, town: Node3D) -> Node3D:
	if town.has_node("PublicHouse"):
		return town.get_node("PublicHouse")
	var land := WorldTerrain.instance
	if land == null or land.terrain == null: return null
	var turn := Basis(Vector3.UP, deg_to_rad(-134.))
	var approach_point := LOT + turn * Vector3(0.,0.,12.58)
	var ground: float = land.height_at(approach_point)
	if not is_finite(ground): return null
	var building := assemble()
	var frame := Transform3D(turn,LOT + Vector3.UP*(ground+.632))
	building.transform = town.global_transform.affine_inverse() * frame
	var room: Node3D = load("res://world/buildings/public_house/public_house.gd").new()
	room.name = "PublicRoom"
	room.host = game
	building.add_child(room)
	town.add_child(building)
	return room


## The authored scene, with its hinge and with every seat body riding on its own bench.
static func assemble() -> Node3D:
	var building: Node3D = (load(BUILDING) as PackedScene).instantiate()
	var door: AnimatableBody3D = building.get_node("FrontDoor")
	door.set_script(HINGE)
	door.set("handle",Vector3(1.876,1.027,-.046))
	door.set("navigation_box",AABB(Vector3(-.06,0.,-.26), Vector3(2.245,2.801,.777)))
	# The hinge sweeps its leaf through the doorway, which only a convex body can do.
	var leaf: CollisionShape3D = door.get_node("Solid")
	var plank := ConvexPolygonShape3D.new()
	var corners := {}
	for point: Vector3 in (leaf.shape as ConcavePolygonShape3D).get_faces(): corners[point] = true
	plank.points = PackedVector3Array(corners.keys())
	plank.margin = .001
	leaf.shape = plank
	leaf.name = "LeafCollision"
	# Walls and roof still block and set the headroom, but the two floors the walk grid keeps in
	# each column are the ground and the veranda, not two layers of thatch.
	building.get_node("ShellBody").set_meta("navigation_ceiling",true)
	for node:Node in building.get_children():
		var key := str(node.name)
		if not key.begins_with("Upper"):continue
		var carrier := building.get_node(key.replace("Upper","Bench"))
		node.owner = null
		node.reparent(carrier,false)
		node.name = "SeatUpper"
	return building


func _ready() -> void:
	home_kind = "public_house"
	art = get_parent()
	_props = art.get_meta("props")
	floors.assign([AREA])
	floor_y = 0.
	doorway = Vector3(0,0,ENTRY.z)
	door_width = 2.076
	approach = Vector3(0,0,8.668)
	_ceiling_y = 4.33
	furnish = false
	set_meta("reserved_for","civic:public_house")
	set_meta("inside_stop",Vector3(.073,0,4.061))
	set_meta("cottage_paths",WAYS.new())
	super._ready()
	add_to_group("public_houses")
	art.get_node("FloorBody").set_meta("audio_material","wood")
	var data: Dictionary = art.get_meta("fittings")
	for record: Dictionary in data.seats: _add_place(record)
	for i in 3:
		var tap := TAP.new()
		tap.name = "Pump%d"%i
		tap.position = Vector3(-4.888+1.027*i,1.02,-4.014)
		tap.configure(i,_props["Tap%d"%i])
		add_child(tap)
		taps.append(tap)
	darts = DARTS.new()
	darts.name = "Darts"
	darts.position = Vector3(8.55,1.2,-1.4)
	darts.configure(_props.Dart0,_props.Dart1)
	add_child(darts)
	piece("Board",DARTS.FACE).rotation.y = -PI/2.
	for i in 2:
		hands.append(piece(["Minute","Hour"][i], Vector3(1.284,3.044,-5.912-.025*i)))
	piece("Mic",Vector3(6.571,.177,-4.958))
	stage = STAGE.new()
	stage.name = "OpenStage"
	stage.position = Vector3(6.571,1.3,-4.958)
	add_child(stage)
	GAMES.fit(self,data,_props)
	for i in data.lights.size():
		var xyz: Array = data.lights[i]
		var loc := Vector3(xyz[0],xyz[1],xyz[2])
		_light(loc,Color("ffdaad"),.514,4.368)
	_light(Vector3(1.284,.638,-5.393),Color("ff983e"),.992,3.933)
	_light(Vector3(6.36,3.018,-4.81),Color("ffce93"),.774,4.056)
	_light(Vector3(.0,2.69,8.756),Color("ffbd77"),.68,4.376)
	var timer := Timer.new()
	timer.name = "RoomCheck"
	timer.wait_time = .609
	add_child(timer)
	timer.timeout.connect(_refresh)
	timer.start()
	_refresh()
	for part: String in ["CommonRoom/Fittings", "CommonRoom/Hall", "CommonRoom/SmallGoods", "Fittings", "Hall", "SmallGoods", "Shell", "Trimming", "FrontDoor/OriginalDoorArtwork"]:
		var view := art.get_node_or_null(part) as MeshInstance3D
		if view != null: ART.repaint(view)
	_end_porch_at_wall()
	if ResourceLoader.exists(ART.DIR + "public_house.res"):
		ART.piece(self, "public_house", Vector3.ZERO, 0., 36., "PubDressing")
		ART.block(self, Vector3(-1.85, .46, -6.3), Vector3(.74, .92, .74), 0., "CiderCask")
		ART.block(self, Vector3(-.92, .25, -6.34), Vector3(.72, .5, .56), 0., "LogBasket")


## The two boards of the porch gable ran back through the wall and hung as brown wedges under the room's ceiling.
## They end behind the front wall now; outside nothing changes.
func _end_porch_at_wall() -> void:
	var view := art.get_node_or_null("Street") as MeshInstance3D
	if view == null or not view.mesh is ArrayMesh or view.mesh.has_meta("porch_ends"): return
	var street := view.mesh as ArrayMesh
	street.set_meta("porch_ends", true)
	for s: int in street.get_surface_count():
		var points: PackedVector3Array = street.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		var data := {}
		for i: int in points.size():
			var p := points[i]
			if p.z < .5 or p.z > 6.9 or absf(p.x) > 4.2 or p.y < 4.1: continue
			p.z = 6.92
			if not street.surface_get_format(s) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES:
				street.surface_update_vertex_region(s, i * 12, PackedVector3Array([p]).to_byte_array())
				continue
			if data.is_empty(): data = RenderingServer.mesh_get_surface(street.get_rid(), s)
			var box: AABB = data.aabb
			var bytes: PackedByteArray = (data.vertex_data as PackedByteArray).slice(i * 8, i * 8 + 8)
			bytes.encode_u16(4, clampi(roundi((p.z - box.position.z) / box.size.z * 65535.), 0, 65535))
			street.surface_update_vertex_region(s, i * 8, bytes)


func piece(key: String, point: Vector3, owner: Node3D = null) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = _props[key]
	m.name = key
	m.position = point
	m.visibility_range_end = 36.
	m.visibility_range_end_margin = 3.
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(owner if owner!=null else self).add_child(m)
	return m


func _light(at: Vector3, colour: Color, energy: float, reach: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = colour
	lamp.light_energy = energy
	lamp.omni_range = reach
	lamp.omni_attenuation = 1.04
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 19.
	lamp.distance_fade_length = 7.
	lamp.shadow_enabled = false
	lamp.visible = false
	add_child(lamp)
	illumination.append(lamp)


func _refresh() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera==null or not camera.is_inside_tree():return
	var close := global_position.distance_squared_to(camera.global_position)<43.*43.
	if room_lit != close:
		room_lit = close
		for lamp: OmniLight3D in illumination: lamp.visible = close
	if not close: return
	var clock := get_tree().get_first_node_in_group("pony_companions")
	if not is_instance_valid(clock): return
	var mark := int(float(clock.hour())*60.)
	if mark == timepiece:return
	timepiece = mark
	hands[0].rotation.z = -TAU * (mark % 60)/60.
	hands[1].rotation.z = -TAU * (mark % 720)/720.


func _add_place(record: Dictionary) -> void:
	var n := int(record.carrier)
	var box := art.get_node("Bench%dBody"%n) as StaticBody3D
	var seat := SEAT.new()
	seat.name = "Seat%d"%chairs.size()
	seat.depth = record.depth
	seat.position = Vector3(record.pos[0],record.pos[1],record.pos[2])
	seat.rotation.y = deg_to_rad(record.angle)
	seat.set_meta("pub_group",record.role)
	seat.set_meta("table_id","pub_%s_%d"%[record.role,int(record.station)])
	var entry := Marker3D.new()
	entry.name = "Aisle%d"%chairs.size()
	var target := Vector3(seat.position.x,0.,seat.position.z)
	match record.role:
		"bar": target.z += 1.057
		"quiet":target.x = -6.281
		"arm":target.x += 1.015
		_:target += seat.transform.basis.x*1.01
	entry.position = target
	box.add_child(entry)
	seat.set_meta("aisle",entry)
	box.add_child(seat)
	chairs.append(seat)


func label() -> String:return "Horseville Public House"
func place_id() -> String:return "house:pub"
func center() -> Vector3:return to_global(Vector3(.016,0.,.624))
func slots() -> Array[Vector3]:
	var points: Array[Vector3] = []
	# Out of the aisles (pub_ways.gd), or whoever stands there stops everypony else.
	for pos: Vector3 in [Vector3(-1.2,0,-4.),Vector3(3.,0,5.9),Vector3(-9.2,0,-.2),Vector3(5.6,0,5.9),Vector3(9.3,0,5.8)]:
		points.append(to_global(pos))
	return points


func contains(at: Vector3, lighting := false) -> bool:
	var q := to_local(at)
	return q.y>=-.093 and q.y<=(_ceiling_y if lighting else 2.73) and AREA.has_point(Vector2(q.x,q.z)) and q.z < doorway.z+.03


func fits(profile: Resource) -> bool:
	return door_width > profile.radius*2.+.12 and profile.clearance+.087<2.213


func ensure_bed(_id: String = "") -> Node3D:
	return null
