extends RefCounted
## Original Blender room in metres, facing the restaurant entrance on +Z.
## Furnishings use the same kitchen anchors as the workbench. Stools land in
## the aisle to the side. A point facing the table would be underneath it.
const MODEL := preload("res://world/buildings/hayburger/restaurant.scn")
const SEAT := preload("res://world/life/seat.gd")
const ART := preload("res://world/buildings/show_rooms/room_art.gd")
const HALF_WIDTH := 8.25
const FRONT_X := 5.27
const FRONT_HALF := 2.85
const SIDE_Z := 1.76
const SIDE_HALF := 2.78
const SILL := 1.115
const TOP := 2.98
const TABLE_X := [3.782, 6.704]
const TABLE_Z := [1.019, 3.644]


static func furnish(room: Node3D) -> void:
	var model := MODEL.instantiate()
	model.name = "DiningRoom"
	room.add_child(model)
	for part: String in ["Counter", "Hearthwood", "Kitchen", "Lanterns", "Shell", "SideFrames", "StreetWindows", "OutsideTrim", "Sycamore", "Tables"]:
		var view := model.get_node_or_null(part)
		if view != null: ART.grade(view)
	if ResourceLoader.exists(ART.DIR + "hayburger.res"):
		ART.piece(model, "hayburger", Vector3.ZERO, 0., 34., "TableDressing")
		room._collider("HayBale", Vector3(2.02, .25, 4.56), Vector3(.88, .5, .54))
		for side: float in [-1., 1.]: room._collider("PlantPot", Vector3(7.8 * side, .3, 4.72), Vector3(.5, .6, .5))
	# The active building keeps the frames and panes when the room is culled.
	var windows: Node3D = room._group("StreetWindows")
	for name: String in ["StreetWindows", "Glass", "OutsideTrim", "SideFrames"]:
		var part: Node3D = model.get_node(name)
		part.reparent(windows, false)
	# Only this restaurant changes its emission when the last customer leaves.
	var lamps := model.get_node("Tulips") as MeshInstance3D
	var milk := lamps.get_active_material(0).duplicate() as StandardMaterial3D
	lamps.material_override = milk
	milk.emission_enabled = room.lights_enabled
	room._materials["bulb"] = milk
	_structure(room)
	_tables(room)
	_kitchen(room)
	room._print_prices()
	for at: Vector3 in [Vector3(-5.24, 2.61, 2.3), Vector3(5.24, 2.61, 2.3),
			Vector3(0, 2.8, 1.2), Vector3(0, 2.77, -3.08)]:
		var light := OmniLight3D.new()
		light.name = "WarmRoomLight"
		light.position = at
		light.light_color = Color("ffe6bf")
		light.light_energy = .96 if at.z > 0 else 1.15
		light.omni_range = 6.12
		light.omni_attenuation = 1.33
		light.shadow_enabled = false
		light.visible = room.lights_enabled
		light.light_bake_mode = Light3D.BAKE_DISABLED
		room._decoration.add_child(light)


static func _wall(room: Node3D, part: String, at: Vector3, size: Vector3) -> void:
	room._collider(part, at, size)
	room._occluder(at, size)


static func _edge(room: Node3D, side: float, along: bool, lo: float, hi: float, base: float, top: float, glass := false) -> void:
	var centre := (lo + hi) * .5
	var h := (base + top) * .5
	var inset := .061 if glass else .12
	var thick := .046 if glass else .24
	var p := Vector3(centre * side, h, 5 + inset)
	var size := Vector3(hi - lo, top - base, thick)
	if along:
		p = Vector3((HALF_WIDTH + inset) * side, h, centre)
		size = Vector3(thick, top - base, hi - lo)
	if glass:
		room._collider("WindowGlass", p, size)
	else: _wall(room, "Return", p, size)


static func _structure(room: Node3D) -> void:
	_wall(room, "FloorSlab", Vector3(0,-.12,0), Vector3(17,.24,10.48))
	_wall(room, "BackWall", Vector3(0,1.7,-5.12), Vector3(16.5,3.4,.24))
	var ceiling := StaticBody3D.new()
	ceiling.name = "CeilingCollision"
	ceiling.set_meta("navigation_ceiling", true)
	ceiling.collision_mask = 0
	room.add_child(ceiling)
	for part: Array in [["Ceiling",Vector3(0,3.5,0),Vector3(17,.2,10.48)],
			["EntryLintel",Vector3(0,3.08,5.12),Vector3(2.4,.64,.24)]]:
		room._collider(part[0],part[1],part[2],ceiling)
		room._occluder(part[1],part[2])
	for side: float in [-1.,1.]:
		for along: bool in [false,true]:
			var centre := SIDE_Z if along else FRONT_X
			var radius := SIDE_HALF if along else FRONT_HALF
			_edge(room,side,along,-5.24 if along else 1.2,centre-radius,0.,3.4)
			_edge(room,side,along,centre+radius,5.24 if along else HALF_WIDTH,0.,3.4)
			_edge(room,side,along,centre-radius,centre+radius,0.,SILL)
			_edge(room,side,along,centre-radius,centre+radius,TOP,3.4)
			_edge(room,side,along,centre-radius,centre+radius,SILL,TOP,true)


static func _round(body: StaticBody3D, title: String, at: Vector3, radius: float, height: float) -> void:
	var holder := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	holder.name = title
	holder.shape = shape
	# Room depth is contracted to the surveyed doorway. Preserve the centre
	# transform but keep round shapes in metres, just like the turned mesh.
	# Jolt cannot apply an elliptical transform to a compound cylinder.
	body.position = Vector3(at.x, 0, at.z)
	body.set_disable_scale(true)
	holder.position = Vector3.UP * at.y
	body.add_child(holder)


static func _tables(room: Node3D) -> void:
	var seats := []
	var benches := []
	# Preserve the built-in extension's opposite-seat selection when mounted.
	# It needs one seat per stool, without a virtual slide through another guest.
	var paired := room.has_method("_hb_booth")
	for side: float in [-1.,1.]:
		for x: float in TABLE_X:
			for z: float in TABLE_Z:
				var table := Node3D.new()
				table.name = "RoundTable%d" % (seats.size() / 2 + 1)
				room._dining.add_child(table)
				var top := StaticBody3D.new()
				top.name = "SeatUpper"
				top.collision_mask = 0
				# Finish each body before it enters Jolt. Otherwise the
				# inherited building scale reaches the shape for one update.
				_round(top, "TableTop", Vector3(x*side,.781,z), .64, .132)
				_round(top, "Pedestal", Vector3(x*side,.357,z), .133, .714)
				table.add_child(top)
				for sign_x: float in [-1.,1.]:
					var u := x*side + sign_x*.832
					var support := StaticBody3D.new()
					support.name = "Stool%d" % seats.size()
					support.collision_mask = 0
					_round(support,"Barrel",Vector3(u,.2275,z),.263,.455)
					table.add_child(support)
					var seat := SEAT.new()
					seat.name = "Seat%d" % seats.size()
					seat.depth = .46
					seat.transform = Transform3D(Basis.looking_at(Vector3.LEFT*sign_x,Vector3.UP),Vector3(u,.455,z))
					var aisle := Vector3(u,0,z+(.91 if z<2 else -.91))
					var landing := Marker3D.new()
					landing.name = "Aisle%d" % seats.size()
					landing.position = aisle
					table.add_child(landing)
					seat.set_meta("aisle",landing)
					if paired:
						seat.set_meta("hb_room",room)
						seat.set_meta("hb_bench",support)
						seat.set_meta("front_local",aisle)
						support.set_meta("hb_seats",[seat])
						support.set_meta("hb_booth",table)
						benches.append(support)
					table.add_child(seat)
					seats.append(seat)
	room.set_meta("dining_seats",seats)
	if paired:
		room.set_meta("hb_benches",benches)
		room.add_to_group("hb_rooms")


static func _kitchen(room: Node3D) -> void:
	room._collider("ServiceCounter",Vector3(-1.22,.52625,-1.4),Vector3(9.34,1.0525,.956))
	room._collider("SelfServiceStand",Vector3(-2.1,.51,4.329),Vector3(.88,1.02,.855))
	room._collider("SelfServiceFrame",Vector3(-2.1,1.39,4.45),Vector3(.91,.696,.159))
	for x: float in [-4.55,-2.22,.12,2.46]:
		var height := 1.105 if x < -4 else (1.061 if x<0 else 1.035)
		room._collider("Worktop",Vector3(x,height*.5,-4.43),Vector3(2.3,height,1.08))
		if x>0:
			room._collider("Cupboard",Vector3(x,2.346,-4.716),Vector3(2.25,.846,.54))
	for s: float in [-1.,1.]:
		room._collider("ProduceShelf",Vector3(s*7.027,.92,-1.4),Vector3(2.44,1.84,.81))
		room._collider("Store",Vector3(s*7.017,1.19,-4.66),Vector3(2.13,2.38,.54))
	room._collider("Pantry",Vector3(5.37,1.09,-4.43),Vector3(1.14,2.18,.849))
