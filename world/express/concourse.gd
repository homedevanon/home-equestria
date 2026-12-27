extends Node3D
## Refit the original station, preserving its art, name, town parent and
## inventory-bearing props. The closed building keeps a fitted wall.
const KIT := preload("res://world/express/workshop.gd")
const GRADE := preload("res://world/express/easement.gd")
const STOP := "RNLScenery/West/Station"
const FLOOR := 1.12
const PAINT := preload("res://world/look/show_paint.gdshader")
# The dark wooden edge and the lighter boards share a plane in both
# halves of the platform. Give the trim up to 1 mm of relief. The roof,
# glass, station signs and rolling stock keep their original surfaces.
const BOARD_EDGE := """
	if (VERTEX.y <= %f && COLOR.r > COLOR.g && COLOR.g > COLOR.b) {
		VERTEX += NORMAL * clamp((.5 - COLOR.g) * .004, -.001, .001);
	}
"""
var names: Array[Label3D]=[]
var entry:Node3D

static func attach(town: Node) -> Node3D:
	var cluster:=town.get_node_or_null(STOP) as Node3D
	if cluster==null or GRADE.valley()=="unknown": return null
	var station:=cluster.get_node_or_null("trainstation_01") as Node3D
	if station==null: return null
	if cluster.has_node("Platform"):return cluster.get_node("Platform")
	var refit: Node3D=load("res://world/express/concourse.gd").new()
	refit.name="Platform"
	cluster.add_child(refit)
	refit.global_transform=station.global_transform.orthonormalized()
	refit.build(cluster,station)
	return refit

## Only the two station materials need this vertex pass. Avoid reading
## either mesh back from the GPU or changing the shared town paint.
static func _board_edge(part: MeshInstance3D, source: Shader) -> void:
	if part == null or part.mesh == null or part.mesh.get_surface_count() == 0: return
	var original := part.get_active_material(0) as ShaderMaterial
	if original == null or original.shader != source: return
	var code := source.code
	var step := BOARD_EDGE % (FLOOR + .001)
	var entry := "void vertex() {"
	if source == PAINT and not code.contains("void vertex"):
		code += "\n" + entry + step + "}\n"
	elif source == KIT.ENAMEL and code.contains(entry):
		code = code.replace(entry, entry + step)
	else: return
	var shader := Shader.new()
	shader.code = code
	var own := original.duplicate() as ShaderMaterial
	own.shader = shader
	if part.material_override != null: part.material_override = own
	else: part.set_surface_override_material(0, own)

func build(cluster: Node3D, station: Node3D) -> void:
	var art:=KIT.new("platform")
	var closed := station.get_node_or_null("Solid") as StaticBody3D
	if closed:
		for shape: CollisionShape3D in closed.find_children("*","CollisionShape3D",true,false):
			if shape.shape is BoxShape3D and shape.shape.size.y>6.7:
				shape.disabled=true
	_board_edge(station.get_node_or_null("Mesh1") as MeshInstance3D, PAINT)
	for key: String in art.parts:
		var piece := art.mount(self,key,370. if key in ["Deck","Frame"] else 188.,key not in ["Frame","Stops"])
		if key == "Deck": _board_edge(piece, KIT.ENAMEL)
	var structure:=KIT.FURNITURE.shell(self,art.spec)
	structure.set_meta("audio_material","wood")
	preload("res://world/buildings/house_nav_ceiling.gd").above(self, to_global(Vector3.UP*FLOOR).y)
	var count:=0
	for line: Array in art.spec.benches:
		KIT.bench(self,"Waiting"+str(count),Vector3(line[0],FLOOR,-line[1]),.0,.558,2.911,.608,3,true)
		count+=1
	# The inset bench is part of Mesh1. Its seat is 66 cm above this apron.
	KIT.bench(self,"Sheltered",Vector3(.247,FLOOR,-1.688),0.,.66,3.017,.733,3,true)
	for j in 2:
		var cargo:=cluster.get_node_or_null(["barrel_small_01","crate_small_01"][j]) as Node3D
		if cargo:
			var point:Array=art.spec.cargo[j]
			var where:=Vector3(point[0],FLOOR,-point[1])
			var low:=10.
			for vis: MeshInstance3D in cargo.find_children("*","MeshInstance3D",true,false):
				var frame:=global_transform.affine_inverse()*vis.global_transform
				low=minf(low,(frame*vis.get_aabb()).position.y)
			if low<9.:where.y+=to_local(cargo.global_position).y-low
			cargo.global_position=to_global(where)
		var sign_at: Array=art.spec.stations[j]
		for side in [-1.,1.]:
			var at := Vector3(sign_at[0],3.245,-sign_at[1]+side*.132)
			names.append(KIT.label(self,KIT.station(false),at,2.758,.423,"fff4c1",true,PI if side<0. else .0))
	# Both layouts use the street by the outside cabinet. The station
	# centre is inside the closed ticket office.
	entry=station.get_node_or_null("NavigationAnchor")
	if not entry:
		entry=Node3D.new()
		entry.name="NavigationAnchor"
		station.add_child(entry)
	var height:= -.274 if GRADE.valley()=="mill" else -.122
	entry.global_position=to_global(Vector3(-12.043,height,3.454))
	entry.add_to_group("express_village_entry")
	# The blue ticket-office door is part of the fixed station mesh. A
	# meeting point outside it is useful, but it has no passage to open.
	var threshold := Marker3D.new()
	threshold.name = "OfficeThreshold"
	threshold.position = Vector3(-2.42,FLOOR,-2.69)
	add_child(threshold)
	threshold.add_to_group("companion_thresholds")
	var registry:=get_node_or_null("/root/Names")
	if registry:registry.changed.connect(_rename)
	_rename("")

func _rename(_key: String) -> void:
	var village:=KIT.station(false)
	for plaque in names:KIT.set_copy(plaque,village)
	entry.set_meta("station_name",village+" Station")
	entry.get_parent().set_meta("ai_label",village+" train station")
