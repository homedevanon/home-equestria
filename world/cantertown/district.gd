extends Node3D
## One district in the persistent world. Geometry, supports and addresses
## remain on the same transform regardless of terrain resolution or camera.
const DIR := "res://world/cantertown/"
const GROUND := preload("res://world/cantertown/ground.gd")
const BENCHES := preload("res://world/cantertown/benches.gd")
const STONE := preload("res://world/cantertown/stone.gd")
const CANAL := preload("res://world/cantertown/canal.gd")
const GARDENS := preload("res://world/cantertown/gardens.gd")
const PINES := preload("res://world/foliage/pine_impostors.gd")
## Awnings, parasols, bunting, planters and stands of the show's Cantertown. Same batches as the gardens; places and solids are baked.
const DRESS := "street_dress.res"
const DRESS_SOLIDS := "res://world/cantertown/street_dress.json"
const LANTERNS := preload("res://world/cantertown/lamps.gd")
const BLOCKS := preload("res://world/cantertown/neighborhood.gd")
const PLACES := preload("res://world/cantertown/landmarks.gd")
const VIEW := preload("res://world/player_view.gd")
const TRY := preload("res://world/perf/try_switch.gd")
## Two views of the whole city as one mesh each, for eyes this many metres outside its edge (tools/cantertown/bake_far.gd).
## Until then every house and public building is its own model: 577,000 triangles for something 170 pixels wide.
const FAR := "far.scn"
const STREET_PAINT := preload("res://world/cantertown/street_paint.gd")
const FAR_FROM := [600.0, 1800.0]
## Come this much nearer before the finer view returns, or an eye on the line would flicker.
const FAR_BACK := 60.0
## The terraces have to be in memory again before they are needed.
const NEARING := 1300.0
const STREETS := 1120.0
var site: Node3D
var shelf: Node3D
var promenade: Node3D
var supports: Node3D
var garden: RefCounted
var dress: RefCounted
var benches: RefCounted
var pines: RefCounted
var homes: Node3D
var places: Node3D
var spring: Node3D
var far: Node3D
var far_edge := AABB()
## 0: the city itself, 1 and 2: its far views.
var far_level := 0
var far_allowed := not TRY.off("canter_far")
var canal: CANAL
var quality: Node
var ground: Node
var requests := {}
var last := Vector3.INF
var tier := -1

func _ready() -> void:
	ground = get_parent()
	quality = get_node_or_null("/root/Quality")
	add_to_group("landscape")
	site = Node3D.new()
	site.name = "SunCourt"
	site.position = GROUND.ORIGIN
	site.rotation.y = GROUND.YAW
	add_child(site)
	if ground.collision_enabled:
		supports = _scene(load(DIR+"supports.scn"))
		# Raised walks and lawns have an upright edge of a few centimetres.
		for body: Node in supports.get_children():
			if body.name in [&"Borders",&"Roadbeds",&"Lawns"]: body.add_to_group(&"street_edges")
		if supports.has_meta("bench_poses"):
			benches = BENCHES.new(site,supports)
		_dress_solids()
	homes = BLOCKS.new()
	homes.install(site,ground.collision_enabled,DisplayServer.get_name()!="headless")
	places = PLACES.new()
	places.install(site,ground.collision_enabled,DisplayServer.get_name()!="headless")
	homes.palace=places.palace
	homes.venues=places.venues
	if DisplayServer.get_name()=="headless":
		set_process(false)
		return
	# Prime existing collision only. The navigation service itself opens
	# on demand, often on the same frame as the first residents.
	if ground.collision_enabled:
		preload("res://world/navigation/walk_grid_keys.gd").prepare_streets(site)
	pines = PINES.new(self,true)
	var camera := VIEW.camera(self)
	if camera: focus(camera.global_position)

## The stands, carts, tables and planters are as solid as the houses, for him and for the ponies' walk grid.
func _dress_solids() -> void:
	if not FileAccess.file_exists(DRESS_SOLIDS): return
	var rows: Variant = JSON.parse_string(FileAccess.get_file_as_string(DRESS_SOLIDS))
	if not rows is Array: return
	var body := StaticBody3D.new()
	body.name = "StreetDress"
	body.collision_mask = 0
	var shapes := {}
	for row: Array in rows:
		var half := Vector3(row[4],row[5],row[6])
		if not shapes.has(half):
			var box := BoxShape3D.new()
			box.size = half*2.0
			shapes[half] = box
		var part := CollisionShape3D.new()
		part.shape = shapes[half]
		part.transform = Transform3D(Basis(Vector3.UP,row[3]),Vector3(row[0],row[1],row[2]))
		body.add_child(part)
	site.add_child(body)

func _scene(data: PackedScene) -> Node3D:
	var node := data.instantiate() as Node3D
	site.add_child(node)
	return node

func _request(file: String) -> void:
	if requests.has(file): return
	var path := DIR+file
	var err := ResourceLoader.load_threaded_request(path)
	if err==OK: requests[file]=true
	else: push_error("Cannot stream "+path)

## Which view the eye gets. Buildings stay loaded behind a far view, so coming back reads nothing.
func _look(eye: Vector3) -> void:
	var p := site.to_local(eye)
	var edge := p.distance_to(p.clamp(far_edge.position, far_edge.end))
	var level := 0
	if far_allowed:
		for i in FAR_FROM.size():
			if edge > FAR_FROM[i] - (FAR_BACK if far_level > i else 0.0): level = i + 1
	# Never a gap: the ground of the city first. The streets only show from STREETS on.
	if level == 0 and shelf == null and (promenade == null or eye.distance_to(GROUND.ORIGIN) >= STREETS):
		_request("shelf.scn")
		level = maxi(far_level, 1) if far_allowed else 0
	if level == far_level: return
	far_level = level
	far.get_node("Middle").visible = level == 1
	far.get_node("Horizon").visible = level == 2
	homes.set_far(level > 0)
	places.set_far(level > 0)
	last = Vector3.INF

func _collect() -> bool:
	var updated := false
	for file: String in requests.keys():
		var path := DIR+file
		if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		var data := ResourceLoader.load_threaded_get(path)
		requests.erase(file)
		if not data:
			push_error("Missing Cantertown resource "+path)
			continue
		match file:
			"shelf.scn", "promenade.scn", FAR:
				var surface := _scene(data)
				if not canal: canal = CANAL.new()
				canal.bind(WorldWater.instance)
				canal.apply(surface)
				STREET_PAINT.apply(surface)
				if file == "shelf.scn": shelf = surface
				elif file == FAR:
					far = surface
					far.visible = false
					far_edge = (far.get_node("Middle") as MeshInstance3D).mesh.get_aabb()
				else: promenade = surface
			GARDENS.LIBRARY:
				garden = GARDENS.new(site,data)
				var evening := LANTERNS.new()
				evening.setup(garden.parent,data)
				evening.bulbs.append_array(places.lamp_points)
				pines.set_near(GARDENS.PINE_END)
			DRESS:
				dress = GARDENS.new(site,data)
				dress.parent.name = "StreetPieces"
			"spring.scn":
				var material := ShaderMaterial.new()
				material.shader = preload("res://world/cantertown/spring.gdshader")
				if not STONE.bind(material): continue
				spring = _scene(data)
				var bank := spring.get_child(0) as MeshInstance3D
				bank.material_override = material
				ground.terrain.material.set_shader_param("ct_spring_visible",true)
		updated = true
	return updated

func _process(_delta: float) -> void:
	var camera := VIEW.camera(self)
	if camera: focus(camera.global_position)

func focus(eye: Vector3) -> void:
	if benches: benches.focus(eye)
	var grade:=int(quality.preset) if quality else 3
	if far: _look(eye)
	homes.focus(eye,grade)
	places.focus(eye,grade,homes.ui)
	if not pines: return
	if canal and canal.water != WorldWater.instance: canal.bind(WorldWater.instance)
	var loaded := _collect() if not requests.is_empty() else false
	# Let the street furniture sample the eye between the larger terrain
	# steps. Gardens keeps its own cheap movement gates for each pass.
	if garden: garden.focus(eye,grade)
	if dress: dress.focus(eye,grade)
	var limit := 8. if garden else 55.
	if not loaded and tier==grade and last.distance_squared_to(eye)<limit*limit: return
	last = eye
	tier = grade
	var d := eye.distance_to(GROUND.ORIGIN)
	pines.plan(Vector2(eye.x,eye.z),tier,1.)
	if d<7600. and not far: _request(FAR)
	if d<(7600. if not far or not far_allowed else NEARING+450.) and not shelf: _request("shelf.scn")
	if d<4500. and not spring and ground.terrain.has_meta("gaea_paint"): _request("spring.scn")
	if d<2900. and not garden: _request(GARDENS.LIBRARY)
	if d<1400. and garden and not dress: _request(DRESS)
	if d<1550. and not promenade: _request("promenade.scn")
	var close := promenade!=null and d<STREETS and far_level==0
	if promenade:
		promenade.visible = close
		if d>1920.:
			promenade.queue_free()
			promenade = null
	if shelf: shelf.visible = not close and d<7400. and far_level==0
	if far: far.visible = far_level>0 and d<7400.
	if garden and d>3400.:
		garden.parent.queue_free()
		garden = null
		pines.set_near(0.)
		if dress:
			dress.parent.queue_free()
			dress = null

func _exit_tree() -> void:
	if canal: canal.bind(null)
	# Balance every outstanding threaded request on a world change.
	for file: String in requests: ResourceLoader.load_threaded_get(DIR+file)
	requests.clear()
