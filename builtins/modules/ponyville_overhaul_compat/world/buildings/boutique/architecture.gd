extends RefCounted
## Reference palette and forms: lilac hall, mulberry velvet, cream diamonds, gold trim,
## a wide curved stair and two separate rooms upstairs. Native geometry; no baked room image.
const PAPER := preload("res://world/interiors/special_wallpaper.gd")
const BUILD := preload("res://world/buildings/cloudominium/architecture_mesh.gd")
const STAIR := preload("res://world/buildings/cloudominium/architecture_stair.gd")
const KIT := preload("res://world/buildings/golden_oak/furniture_kit.gd")
const APPROACH := preload("res://world/buildings/boutique/atelier/approach.scn")
const COLOURS := {"wall":"9980ae","floor":"a182ad","ceiling":"ece0ef","column":"c9b5df","iron":"785687","gold":"eac064","cream":"f5e8dc","plum":"a5457d","pink":"d587ba","blue":"9ed4e6"}
static func builder() -> BUILD:
	var mesh:=BUILD.new()
	for key:String in COLOURS:mesh.use_material(key, PAPER.boutique() if key == "wall" else KIT.material(COLOURS[key]))
	return mesh
static func build(parent:Node3D,layout:Dictionary)->Array[Vector3]:
	var mesh:=builder();var r:float=layout.radius;var upper:float=layout.upper_y;var ceiling:float=layout.ceiling_y
	# Continuous floor discs, with the upper stair opening cut from its annular band.
	for level:float in [0.0,upper,ceiling]:
		for segment in 144:
			var a:=TAU*segment/144;var b:=TAU*(segment+1)/144;var middle:float=(a+b)*.5
			var hole:=level==upper and rad_to_deg(middle)>165 and rad_to_deg(middle)<293
			var outer:=3.10 if hole else r
			var material:="ceiling" if level==ceiling else "floor"
			mesh.tri(material,Vector3(0,level,0),STAIR.polar(outer,a,level),STAIR.polar(outer,b,level),Vector3.DOWN if level==ceiling else Vector3.UP)
			if level==upper:
				mesh.tri("ceiling",Vector3(0,level-.14,0),STAIR.polar(outer,a,level-.14),STAIR.polar(outer,b,level-.14),Vector3.DOWN)
	# Segmented curved lining leaves the measured front door and six existing windows open.
	for segment in 144:
		var a:=TAU*segment/144;var b:=TAU*(segment+1)/144;var angle:float=rad_to_deg((a+b)*.5)
		var door:=angle<11 or angle>349
		var window:=false
		for center:float in [45,90,135,225,270,315]:
			if absf(angle-center)<15:window=true
		var levels:Array[float]=[0.0,.7,3.6,4.05,ceiling]
		for n in levels.size()-1:
			var bottom:float=levels[n];var top:float=levels[n+1]
			if door and bottom<3.6:continue
			if window and bottom>=.7 and top<=4.05:continue
			mesh.quad("wall",STAIR.polar(r,a,bottom),STAIR.polar(r,b,bottom),STAIR.polar(r,b,top),STAIR.polar(r,a,top),-STAIR.outward((a+b)*.5))
		for y:float in [.13,.95,3.73,ceiling-.16]:
			if door and y<3.6:continue
			if window and y>.7 and y<4.05:continue
			mesh.quad("gold" if y>3.6 else "plum",STAIR.polar(r-.015,a,y),STAIR.polar(r-.015,b,y),STAIR.polar(r-.015,b,y+.07),STAIR.polar(r-.015,a,y+.07),-STAIR.outward((a+b)*.5))
	preload("res://world/buildings/boutique/window_reveals.gd").build(mesh,r,layout.window_glass)
	# The circular lining lies inside the original leaf plane. Close that depth around
	# the existing doorway, overlapping its measured wood edges without moving the hinge.
	var jamb_x := sin(deg_to_rad(10))*r
	var jamb_z := cos(deg_to_rad(10))*r
	for side: float in [-1,1]:
		mesh.quad("cream",Vector3(side*jamb_x,0,jamb_z),Vector3(side*.81,-.13,4.99),Vector3(side*.81,3.50,4.99),Vector3(side*jamb_x,3.6,jamb_z),Vector3(-side,0,0))
	mesh.quad("cream",Vector3(-jamb_x,3.6,jamb_z),Vector3(jamb_x,3.6,jamb_z),Vector3(.81,3.50,4.99),Vector3(-.81,3.50,4.99),Vector3.DOWN)
	# Overhaul's street sits 0.187 m above the original approach pin. Its
	# shallower sill supplies the surface height at the same doorway XZ.
	var threshold := APPROACH.instantiate()
	parent.add_child(threshold)
	if threshold.has_meta("high_street_y"):
		layout.door_approach.y = float(threshold.get_meta("high_street_y"))
	var structure:=mesh.commit(parent,"BoutiqueStructure")
	for surface: int in mesh.baked_keys.size():
		if mesh.baked_keys[surface] == "wall": structure.set_surface_override_material(surface, PAPER.boutique(true))
	var body:=StaticBody3D.new();body.name="MeasuredRoomCollision";parent.add_child(body)
	var collision:=CollisionShape3D.new();var shape:=structure.mesh.create_trimesh_shape();shape.backface_collision=true;collision.shape=shape;body.add_child(collision)
	var stairs:=builder();var built:Dictionary=STAIR.build(parent,stairs,layout);stairs.commit(parent,"CurvedLavenderStair")
	# The Atelier meshes carry the trim, divider, posts and curtain fabric in room space.
	KIT.box_body(parent,"BedroomPartition",Vector3(.15,2.28,3.61),Vector3(0,upper+1.14,2.818))
	for x: float in [-1.65,1.65]:
		for side: float in [-.88,.88]:
			KIT.box_body(parent,"BedroomDoorPost",Vector3(.15,1.96,.15),Vector3(x+side,upper+.98,.92))
	KIT.box_body(parent,"ChangingCurtain",Vector3(1.44,2.28,.107),Vector3(-2.16,1.14,-2.25))

	var path:Array[Vector3]=[];path.assign(built.path)
	parent.set_meta("stair_path",path)
	return path
