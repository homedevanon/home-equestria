extends Node3D
## Both floors are in the original unit-metre frame. Geometry is authored in tools/boutique.
const ARCHITECTURE := preload("res://world/buildings/boutique/architecture.gd")
const KIT := preload("res://world/buildings/golden_oak/furniture_kit.gd")
const PROPS := preload("res://world/buildings/boutique/props.gd")
const LAYOUT := preload("res://world/buildings/boutique/layout.gd")
const REST := preload("res://world/relationships/shared_bed.gd")
const SEAT := preload("res://world/life/seat.gd")
const SALON := preload("res://world/buildings/boutique/atelier/salon.res")
const LANDING := preload("res://world/buildings/boutique/atelier/landing.res")
const CHAISE := preload("res://world/buildings/boutique/atelier/chaise.res")
const CANOPY := preload("res://world/buildings/boutique/atelier/canopy.res")
const MINT := preload("res://world/buildings/boutique/atelier/mint.res")
const CLOCK := preload("res://world/buildings/boutique/atelier/clock.res")
var beds: Dictionary = {}
var stair_path: Array[Vector3] = []

func build(layout: Dictionary) -> void:
	stair_path = ARCHITECTURE.build(self, layout)
	var upper: float = layout.upper_y
	_piece("Atelier", SALON, Vector3.ZERO)
	_piece("BedroomTrim", LANDING, Vector3.UP*upper)
	_bed("rarity", "RarityBed", CANOPY, Vector3(-1.45,upper,2.9), Vector3(1.67,2.22,2.30))
	_bed("sweetie_belle", "SweetieBed", MINT, Vector3(1.6,upper,2.65), Vector3(1.30,1.29,2.0))
	_piece("Clock", CLOCK, Vector3(-.4,upper+.505,2.5), PI)
	for shape: Array in [
		["RarityNightstand", Vector3(.407,.505,.412), -.4, 2.5],
		["SweetieNightstand", Vector3(.585,.521,.446), .49, 2.647],
		["Vanity", Vector3(.72,.682,.47), -2.78, 3.027],
		["ToyChest", Vector3(.76,.431,.53), 2.787, 2.829]]:
		var size:Vector3 = shape[1]
		KIT.box_body(self,shape[0],size,Vector3(shape[2],upper+size.y*.5,shape[3]))
	KIT.box_body(self,"VanityGlass",Vector3(.552,.94,.089),Vector3(-2.78,upper+1.14,3.15))
	KIT.box_body(self,"ChestLid",Vector3(.72,.48,.06),Vector3(2.787,upper+.66,3.059))
	_fittings(layout.radius)
	_lights(upper)

	# Stable approach vertices join the central aisle, stair foot/landing and the bedroom doors.
	var ground: Array[Vector3] = [Vector3(0,0,3.9),Vector3(0,0,2.5),Vector3(0,0,1.2),Vector3(1.5,0,1.1),Vector3(2.1,0,.4),Vector3(1.65,0,-.3),Vector3(.5,0,-1.4),Vector3(-.9,0,-.2),stair_path[0]]
	var loft: Array[Vector3] = [stair_path[-1],Vector3(-2.65,upper,1.45),Vector3(-1.9,upper,1.4),Vector3(-1.55,upper,.35),Vector3(0,upper,.35),Vector3(1.6,upper,.35),Vector3(-1.45,upper,1.25),Vector3(1.6,upper,1.1)]
	set_meta("stair_path",stair_path); set_meta("ground_walk_points",ground); set_meta("loft_walk_points",loft)
	set_meta("review_views",{
		"shop":{"eye":Vector3(.1,1.7,4.05),"target":Vector3(0,1.5,-1.7)},
		"stairs":{"eye":Vector3(-1.3,1.7,1.2),"target":Vector3(2.6,2.1,-2.2)},
		"rarity":{"eye":Vector3(-1.6,upper+1.6,.3),"target":Vector3(-1.55,upper+.9,2.9)},
		"sweetie":{"eye":Vector3(1.6,upper+1.6,.35),"target":Vector3(1.6,upper+.6,2.9)}})

func _piece(label: String, model: Mesh, at: Vector3, yaw := 0.0) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.name = label
	piece.mesh = model
	piece.transform = Transform3D(Basis(Vector3.UP,yaw),at)
	piece.visibility_range_end = 45.
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(piece)
	return piece

func _bed(id: String, label: String, model: Mesh, at: Vector3, size: Vector3) -> void:
	var bed := _piece(label,model,at,PI)
	# Exclude the valances and carved foot end from the usable sleeping area.
	var top := PROPS.mattress_top(bed)
	bed.set_meta("size",size)
	bed.set_meta("bed_size",size)
	bed.set_meta("mattress_top",top)
	bed.set_meta("side_local",Vector3(0,0,size.z*.5+.5))
	bed.set_meta("sleeper_id",id)
	bed.set_meta("house",self)
	KIT.box_body(bed,"MattressSupport",Vector3(size.x*.95,top-.04,size.z*.97),Vector3(0,(top-.04)*.5,0))
	beds[id]=bed
	REST.for_bed(bed)

func _fittings(radius: float) -> void:
	# Stand feet and their inclined wings follow the three frames. Leave the floor rug flat.
	for i: int in [-1,0,1]:
		var wing := i!=0
		var mirror := KIT.box_body(self,"MirrorStand",Vector3(.71 if wing else .96,1.64 if wing else 2.,.186),
			Vector3(-2.16+i*.801,.82 if wing else 1.,-1.317 if wing else -1.589))
		mirror.rotation.y = deg_to_rad(-32.*i)
	KIT.box_body(self,"WorkTable",Vector3(1.65,.766,.65),Vector3(.2,.383,-2.61))
	KIT.box_body(self,"SpoolRack",Vector3(1.525,.744,.198),Vector3(.2,1.138,-2.812))
	var form := KIT.box_body(self,"PedestalSolid",Vector3(.49,1.5,.68),Vector3(1.8,.75,-1.55))
	form.rotation.y = deg_to_rad(-34.)
	var chaise := _piece("BoutiqueChaise",CHAISE,_wall_spot(radius,270.,CHAISE.get_aabb()),PI*.5)
	KIT.box_body(chaise,"SeatSupport",Vector3(1.65,.391,.66),Vector3(0,.1955,0))
	var seat := SEAT.new()
	seat.position = Vector3(0,.421,0)
	seat.rotation.y = PI
	seat.depth = .45
	chaise.add_child(seat)
	preload("res://world/buildings/boutique/shelves.gd").install(self)
	for shelf: Node3D in get_node("BoutiqueShelves").get_children():
		var degrees := 315. if shelf.name==&"OutfitShelves" else 45.
		shelf.position = _wall_spot(radius,degrees,shelf.get_node("ShelfVisual").mesh.get_aabb())
		shelf.rotation.y = deg_to_rad(degrees)+PI

func _wall_spot(radius: float, degrees: float, box: AABB) -> Vector3:
	# Fit the back corners inside the curved skirting on either town layout.
	var half_width := maxf(-box.position.x,box.end.x)
	var angle := deg_to_rad(degrees)
	var reach := sqrt(pow(radius-.04,2)-half_width*half_width)+box.position.z
	return Vector3(sin(angle),0,cos(angle))*reach

func _lights(upper: float) -> void:
	for at: Vector3 in [Vector3(0,3.04,.4),Vector3(-.685,upper+1.94,.77),Vector3(.685,upper+1.94,.77)]:
		var light := OmniLight3D.new()
		light.position = at
		light.light_color = Color("ffeddb")
		light.light_energy = .43
		light.omni_range = 5.2 if at.y<upper else 3.1
		light.shadow_enabled = false
		light.distance_fade_enabled = true
		light.distance_fade_begin = 25
		light.distance_fade_length = 10
		add_child(light)

func ensure_bed(id:String="")->Node3D:
	return beds.get("sweetie_belle" if id.to_lower().contains("sweetie") else "rarity") as Node3D
func bed_side(id:String="")->Vector3:
	var bed:=ensure_bed(id)
	return bed.to_global(bed.get_meta("side_local"))
func bed_rest(id:String="")->Transform3D:
	var bed:=ensure_bed(id);var top:float=bed.get_meta("mattress_top")
	return Transform3D(Basis.looking_at(-bed.global_basis.z,Vector3.UP),bed.to_global(Vector3(0,top,.15)))
func on_mattress(point:Vector3,id:String="")->bool:
	var bed:=ensure_bed(id);var at:=bed.to_local(point);var size:Vector3=bed.get_meta("bed_size");var top:float=bed.get_meta("mattress_top")
	return absf(at.y-top)<=.4 and absf(at.x)<size.x*.5+.12 and absf(at.z)<size.z*.5+.12
