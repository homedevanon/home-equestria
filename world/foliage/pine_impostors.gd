extends RefCounted
## Share the atlas across wild stands and the hand-placed mountain groves.
## Upload 512 m clusters only on entry. A camera turn changes no CPU data.
const SHADER := preload("res://world/foliage/pine_impostor.gdshader")
const CELL := 512.
const SPAN := [1600.,2800.,3000.,4200.,5400.]
static var atlas: Texture2DArray
var clusters := {}
var bounds := {}
var density_counts := {}
var active := {}
var parent: Node3D
var material: ShaderMaterial
var plane: QuadMesh
var last := Vector2.INF
var tier := -1
var density := -1.
var city := false

func _init(owner: Node3D, mountain := false) -> void:
	city = mountain
	var source := "res://world/cantertown/" if city else "res://world/foliage/"
	var bank: Resource = load(source+"pine_stands.res")
	clusters = bank.get_meta("clusters")
	bounds = bank.get_meta("bounds",{})
	density_counts = bank.get_meta("density_counts",{})
	if atlas == null:
		var data: Resource = load("res://world/foliage/pine_views.res")
		var images: Array[Image] = []
		images.assign(data.get_meta("views"))
		atlas = Texture2DArray.new()
		var err := atlas.create_from_images(images)
		assert(err==OK and images.size()==16)
	material = ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("profiles",atlas)
	var land := owner.get_parent().get_node_or_null("FarLandscape")
	if land and land.has_method("bind_pines"): land.bind_pines(material)
	plane = QuadMesh.new()
	plane.size = Vector2.ONE
	parent = Node3D.new()
	parent.name = "CanterPines" if city else "PineHorizon"
	parent.add_to_group("landscape")
	parent.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	owner.add_child(parent)

func set_near(distance: float) -> void:
	material.set_shader_parameter("city_near",distance)

func _limits(cell: Vector2i, draw: MultiMeshInstance3D, reach: float) -> void:
	# Godot measures from the AABB centre in 3D. Include the furthest
	# possible root and stereo slack. The shader still owns each fade.
	if bounds.has(cell):
		var box: AABB = bounds[cell]
		draw.visibility_range_end = reach+box.size.length()*.5+2.
	if density_counts.has(cell):
		var counts: Vector4i = density_counts[cell]
		# Round up for intermediate densities. The shader clips any excess.
		draw.multimesh.visible_instance_count = counts[clampi(ceili(density*4.)-1,0,3)]

func plan(point: Vector2, quality: int, scale: float) -> void:
	quality = clampi(quality,0,SPAN.size()-1)
	if scale<=0.:
		parent.visible = false
		return
	parent.visible = true
	var changed := tier!=quality or density!=scale
	if not changed and point.distance_squared_to(last)<128.*128.: return
	last = point
	tier = quality
	density = scale
	var reach: float = SPAN[quality]
	var settings := parent.get_node_or_null("/root/Quality")
	var tile := float(settings.get_value("terrain_mesh_size",32)) if settings else 32.
	material.set_shader_parameter("mesh_cells",tile)
	if changed:
		material.set_shader_parameter("reach",reach)
		material.set_shader_parameter("density",scale)
		for cell: Vector2i in active: _limits(cell,active[cell],reach)
	# Half diagonal plus a travel margin. Frustum culling remains per patch.
	var distance := reach+CELL*.71+160.
	for cell: Vector2i in clusters:
		var d := point.distance_squared_to((Vector2(cell)+Vector2(.5,.5))*CELL)
		if d>distance*distance:
			if active.has(cell) and d>pow(distance+CELL*.5,2):
				active[cell].queue_free()
				active.erase(cell)
			continue
		if active.has(cell): continue
		var transforms: PackedFloat32Array = clusters[cell]
		var group := MultiMesh.new()
		group.transform_format = MultiMesh.TRANSFORM_3D
		group.use_custom_data = true
		group.mesh = plane
		if bounds.has(cell): group.custom_aabb = bounds[cell]
		group.instance_count = transforms.size()>>4
		group.buffer = transforms
		var draw := MultiMeshInstance3D.new()
		draw.multimesh = group
		draw.material_override = material
		draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		draw.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		draw.extra_cull_margin = 25.
		_limits(cell,draw,reach)
		parent.add_child(draw)
		active[cell] = draw
