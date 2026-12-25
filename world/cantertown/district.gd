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
const LANTERNS := preload("res://world/cantertown/lamps.gd")
const BLOCKS := preload("res://world/cantertown/neighborhood.gd")
const PLACES := preload("res://world/cantertown/landmarks.gd")
const VIEW := preload("res://world/player_view.gd")
const TRY := preload("res://world/perf/try_switch.gd")
## Two views of the whole city as one mesh each, for eyes this many metres outside its edge (tools/cantertown/bake_far.gd).
## Until then every house and public building is its own model: 577,000 triangles for something 170 pixels wide.
const FAR := "far.scn"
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
	homes = BLOCKS.new()
	homes.install(site,ground.collision_enabled,DisplayServer.get_name()!="headless")
	places = PLACES.new()
	places.install(site,ground.collision_enabled,DisplayServer.get_name()!="headless")
	homes.palace=places.palace
	homes.venues=places.venues
	if DisplayServer.get_name()=="headless":
		set_process(false)
		return
	pines = PINES.new(self,true)
	var camera := VIEW.camera(self)
	if camera: focus(camera.global_position)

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
	var next_tier := int(quality.preset) if quality else 3
	var limit := 8. if garden else 55.
	if not loaded and tier==next_tier and last.distance_squared_to(eye)<limit*limit: return
	last = eye
	tier = next_tier
	var d := eye.distance_to(GROUND.ORIGIN)
	pines.plan(Vector2(eye.x,eye.z),tier,1.)
	if d<7600. and not far: _request(FAR)
	if d<(7600. if not far or not far_allowed else NEARING+450.) and not shelf: _request("shelf.scn")
	if d<4500. and not spring and ground.terrain.has_meta("gaea_paint"): _request("spring.scn")
	if d<2900. and not garden: _request(GARDENS.LIBRARY)
	if d<1550. and not promenade: _request("promenade.scn")
	var close := promenade!=null and d<STREETS and far_level==0
	if promenade:
		promenade.visible = close
		if d>1920.:
			promenade.queue_free()
			promenade = null
	if shelf: shelf.visible = not close and d<7400. and far_level==0
	if far: far.visible = far_level>0 and d<7400.
	if garden:
		if d>3400.:
			garden.parent.queue_free()
			garden = null
			pines.set_near(0.)
		else: garden.focus(eye,tier)

func _exit_tree() -> void:
	if canal: canal.bind(null)
	# Balance every outstanding threaded request on a world change.
	for file: String in requests: ResourceLoader.load_threaded_get(DIR+file)
	requests.clear()
