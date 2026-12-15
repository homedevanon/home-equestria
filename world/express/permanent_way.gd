extends RefCounted
## Authored ribbons and instance transforms. Keep the small distance pass
## visible until the detailed section has finished loading, even on a teleport.
const PATH := "res://world/express/way/"
const ENAMEL := preload("res://world/express/enamel.gdshader")
const GRADE := preload("res://world/express/easement.gd")
const REACH := [208., 315., 486., 725., 964.]
const DETAIL := [58., 69., 83., 105., 149.]
const TIMBERS := [142.,191.,266.,368.,440.]
var parent: Node3D
var paint: ShaderMaterial
var models: Dictionary
var rows: Array[Dictionary] = []
var pending := {}
var near_count := 0
var last := Vector3.INF
var tier := -1

func _init(owner: Node3D) -> void:
	parent = Node3D.new()
	parent.name = "PermanentWay"
	parent.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	owner.add_child(parent)
	paint = ShaderMaterial.new()
	paint.shader = ENAMEL
	models = load(PATH+"fittings.res").get_meta("source")
	var accepted := 0 if GRADE.valley()=="orchard" else 1
	for spec: Dictionary in load(PATH+"route.res").get_meta("sections"):
		if spec.variant != 2 and spec.variant != accepted: continue
		var row := {"spec":spec, "path":PATH+spec.id+".res", "site":null, "detail":null, "wants":false}
		rows.append(row)

func _visual(root: Node3D, key: String, mesh: Resource, shadow := false) -> GeometryInstance3D:
	var node: GeometryInstance3D
	if mesh is MultiMesh:
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mesh
		node = inst
	else:
		var piece := MeshInstance3D.new()
		piece.mesh = mesh
		node = piece
	node.material_override = paint
	node.name = key
	if not shadow: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(node)
	return node

static func batch(source: Mesh, placements: Array) -> MultiMesh:
	var group := MultiMesh.new()
	group.transform_format = MultiMesh.TRANSFORM_3D
	group.mesh = source
	group.instance_count = placements.size()
	var bounds := AABB()
	for i in placements.size():
		var pose: Transform3D = placements[i]
		group.set_instance_transform(i,pose)
		var at := pose * source.get_aabb()
		bounds = at if i==0 else bounds.merge(at)
	group.custom_aabb = bounds.grow(.05)
	return group


func _install(row: Dictionary) -> void:
	var site := Node3D.new()
	site.name = row.spec.id
	site.position = row.spec.at
	row.site = site
	row.ribbon = _visual(site, "Rail", row.spec.rail)
	row.wood = _visual(site, "Sleepers", batch(models.plain,row.spec.ties))
	if row.spec.has("crossing"): _visual(site, "Crossing", batch(models.crossing,row.spec.crossing))
	parent.add_child(site)

func _detail(row: Dictionary, block: Resource) -> void:
	var node := Node3D.new()
	node.name = "Full"
	_visual(node, "Rail", block.get_meta("rail"), tier >= 3)
	var placements: Dictionary = block.get_meta("placements")
	for key: String in placements:
		if tier <= 1 and key in ["clips","chair","plates"]: continue
		var poses: Array = placements[key]
		var group := batch(models[key], poses)
		_visual(node, key, group, tier >= 3 and key.begins_with("sleeper"))
	row.detail = node
	row.site.add_child(node)
	row.ribbon.hide()
	row.wood.hide()
	near_count += 1

func _retire(row: Dictionary) -> void:
	if row.detail != null:
		row.detail.hide()
		row.detail.queue_free()
		row.detail = null
		near_count -= 1

func collect() -> void:
	if pending.is_empty(): return
	for path: String in pending.keys():
		if ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		var row: Dictionary = pending[path]
		pending.erase(path)
		var block := ResourceLoader.load_threaded_get(path)
		if block and row.wants and row.detail == null and row.site != null:
			_detail(row,block)

func focus(eye: Vector3, preset: int) -> void:
	if not eye.is_finite() or DisplayServer.get_name()=="headless": return
	collect()
	if tier==preset and last.distance_squared_to(eye)<100.: return
	var changed := tier!=preset
	last = eye
	tier = clampi(preset,0,4)
	for row: Dictionary in rows:
		var gap := eye.distance_to(row.spec.at)
		var reach := float(REACH[tier])
		if gap>reach+80.:
			row.wants = false
			if row.site!=null:
				_retire(row)
				row.site.hide()
				row.site.queue_free()
				row.site = null
			continue
		if row.site==null:
			if gap>reach: continue
			_install(row)
		if changed: _retire(row)
		row.wants = gap <= float(DETAIL[tier])+(31. if row.detail != null else 0.)
		if not row.wants: _retire(row)
		if row.detail==null:
			row.ribbon.show()
			row.wood.visible = gap<=float(TIMBERS[tier])
		if row.wants and row.detail==null and not pending.has(row.path):
			if ResourceLoader.load_threaded_request(row.path)==OK: pending[row.path]=row


## A queued draw can still be in the loading pool during quit-to-title.
## Every successful request gets exactly one matching retrieval.
func close() -> void:
	for path:String in pending:
		ResourceLoader.load_threaded_get(path)
	pending.clear()
