class_name WorldWater
extends Node3D
## The world's water: one sea plane at the layout's sea level, river ribbons and lake discs
## from world/water/*.json. Inland water shares the ocean's light, foam, and live
## wave slopes. Each water mesh joins the group `navigation_water`
## and carries a collision body on the navigation water layer (bit 16) so the walk grid reads
## depth. Created beside WorldTerrain by ZoneManager.setup.

const TOON_WATER := "res://addons/godotshaders/toon_water.gdshader"
## Rivers, lakes, canals, fountains and the classic sea plane: one look (Anon 2026-11-30: "unify water
## everywhere"). The toon shader above draws nothing since 2026-12-29; mods and checks still name it.
const INLAND_WATER := "res://world/water/inland_water.gdshader"
const RIVERS := "res://world/water/rivers.json"
const LAKES := "res://world/water/lakes.json"
## Water in Horseville's canal trenches, a height grid derived from the terrain
## (tools/terrain_fix/build_canal_water.py).
const CANALS := "res://world/water/horseville_canals.json"
## Which way the canals run and how fast (tools/town_planner/build/bake_flow.py). Optional.
const FLOW := "res://world/water/horseville_flow.json"
const WATER_MASK := 1 << 15
const RIVER_SUPPORT := preload("res://world/water/river_support.gd")
const SEA_SIZE := 26000.0
## Rivers of rivers.json: strength of the current on the level, and what each metre of fall per metre adds (1 at most).
const RIVER_CURRENT := 0.45
const RIVER_FALL := 9.0
## The game and the ocean lab turn this on: the sea is then drawn by WorldOcean (FFT waves, shore
## surf) when Settings "video/ocean" is "fft" and a RenderingDevice exists. Off by default so the
## offline tools (aerial map, town bakes) keep photographing the flat toon sea.
static var use_fft_ocean := false
static var instance: WorldWater
var ocean: Node3D
var _sea: MeshInstance3D
var _zone_river: ShaderMaterial
var _fixture_surfaces := {}
var sea_level := -80.0
var river_audit: Dictionary = {}
## Seasons (W2-SEAS-G): the still water that can freeze over (lake discs, Horseville canals) and every
## toon water material made here, read by res://world/seasons/ice_slabs.gd (walkable ice slabs, the
## ice look's ice_solid uniform, rain ripples). Shader ice_kind: 0 sea, 1 still, 2 river.
const ICE_NONE := 0
const ICE_STILL := 1
const ICE_RIVER := 2
var still_water: Array[MeshInstance3D] = []
var water_materials: Array[ShaderMaterial] = []
## The canals' rivers as surface polylines, each running downstream (horseville_flow.json "streams");
## the soundscape's brook voices glide along them.
var flow_streams: Array[PackedVector3Array] = []


static func ensure(parent: Node) -> WorldWater:
	if is_instance_valid(instance) and instance.is_inside_tree():
		return instance
	var node := WorldWater.new()
	node.name = "WorldWater"
	parent.add_child(node)
	return node


func _ready() -> void:
	instance = self
	var lakes_doc: Variant = _load_json(LAKES)
	if lakes_doc is Dictionary:
		sea_level = float(lakes_doc.get("sea_level", WorldLayout.sea_level()))
	else:
		sea_level = WorldLayout.sea_level()
	_build_sea()
	if lakes_doc is Dictionary:
		for lake in lakes_doc.get("lakes", []):
			_build_lake(lake)
	var rivers_doc: Variant = _load_json(RIVERS)
	if rivers_doc is Dictionary:
		# A streamed terrain window has no heights for distant rivers at
		# boot. The paired survey has already fitted both grids offline.
		# Keep live support checks for custom, unpaired river data.
		var survey := preload("res://world/terrain/stream_ground.gd").survey()
		var fitted := str(survey.rivers_md5) == FileAccess.get_md5(RIVERS)
		var ground := get_tree().get_first_node_in_group("world_terrain") if not fitted else null
		var height_at := Callable(ground, "height_at") if ground != null else Callable()
		for river in rivers_doc.get("rivers", []):
			_build_river(river, fitted, height_at)
	var canals_doc: Variant = _load_json(CANALS)
	if canals_doc is Dictionary:
		_build_canals(canals_doc)


func _exit_tree() -> void:
	if instance == self:
		instance = null


static func _load_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _material(sea: bool, ice_kind := ICE_NONE) -> ShaderMaterial:
	var material := surface(sea, ice_kind)
	if not sea: canal_banks(material)
	bind_surface(material)
	return material


## Streamed districts have their own meshes and water colliders. Register
## just the appearance, including the weather at the time the district loads.
func bind_surface(material: ShaderMaterial) -> void:
	if water_materials.has(material): return
	if not water_materials.is_empty():
		for uniform_name in ["rain_amount", "ice_detail"]:
			var value: Variant = water_materials[0].get_shader_parameter(uniform_name)
			if value != null: material.set_shader_parameter(uniform_name, value)
	water_materials.append(material)
	_bind_inland(material)


static func surface(sea: bool, ice_kind := ICE_NONE) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(INLAND_WATER)
	material.set_shader_parameter("ice_kind", ice_kind)
	if sea:
		# The classic sea: a flat plane with the open sea's colours (world_ocean.gd MOODS) and the same small ripples.
		material.set_shader_parameter("wave_amplitude", 0.0)
		material.set_shader_parameter("foam_width", 0.8)
		material.set_shader_parameter("deep_color", Color(0.05, 0.22, 0.42))
		material.set_shader_parameter("shallow_color", Color(0.14, 0.56, 0.62))
	else:
		material.set_shader_parameter("wave_amplitude", 0.03)
		material.set_shader_parameter("wave_frequency", 0.9)
		material.set_shader_parameter("tile", Vector2(18.0, 18.0))
		material.set_shader_parameter("distortion_speed", 1.2)
		material.set_shader_parameter("water_transparency", 0.75)
		material.set_shader_parameter("water_depth_factor", 0.35)
		material.set_shader_parameter("foam_width", 0.35)
		material.set_shader_parameter("foam_texture", load("res://world/water/ocean/foam.res"))
	return material


## Zone tiles can unload independently of their shader. One material per
## world keeps weather and ocean settings attached across repeated visits.
static func zone_river() -> ShaderMaterial:
	if not is_instance_valid(instance): return surface(false)
	if not instance._zone_river: instance._zone_river = instance._material(false)
	return instance._zone_river


## Share the inland surface and live waves but keep indoor water out of
## the rain and ice collections. Only three materials per loaded world.
static func fixture(kind: int) -> ShaderMaterial:
	var live := is_instance_valid(instance)
	if live and instance._fixture_surfaces.has(kind): return instance._fixture_surfaces[kind]
	var look := fountain()
	look.set_shader_parameter("fixture_kind", kind)
	look.set_shader_parameter("inland_amplitude", .133)
	look.set_shader_parameter("reflection_strength", .42)
	look.set_shader_parameter("glint_strength", .93)
	look.set_shader_parameter("glint_power", 180.)
	look.set_shader_parameter("edge_fade", .024 if kind == 1 else .004)
	look.set_shader_parameter("foam_strength", .085 if kind == 1 else 0.)
	look.set_shader_parameter("foam_width", .046)
	look.set_shader_parameter("basin_depth_scale", 6.2)
	if live:
		instance._fixture_surfaces[kind] = look
		instance._bind_inland(look)
	return look


static func fountain() -> ShaderMaterial:
	var look := surface(false)
	# The rim is only a few centimetres above the water. Keep it still
	# and let the shallow bowl show the same tint as a deeper reach.
	look.set_shader_parameter("wave_amplitude", 0.0)
	look.set_shader_parameter("foam_width", 0.12)
	look.set_shader_parameter("foam_strength", 0.4)
	look.set_shader_parameter("edge_fade", 0.05)
	look.set_shader_parameter("basin_depth_scale", 4.0)
	return look


## The soft shore of every river, lake and canal.
static func canal_banks(look: ShaderMaterial) -> void:
	look.set_shader_parameter("foam_width", 0.4)
	look.set_shader_parameter("foam_edge_softness", 1.0)
	look.set_shader_parameter("foam_strength", 0.85)
	look.set_shader_parameter("edge_fade", 0.25)


func _add_water(mesh: Mesh, name: String, sea: bool, xform := Transform3D.IDENTITY, ice_kind := ICE_NONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.transform = xform
	mi.material_override = _material(sea, ice_kind)
	if ice_kind == ICE_STILL: still_water.append(mi)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group("navigation_water")
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = name + "Depth"
	body.collision_layer = WATER_MASK
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = mesh.create_trimesh_shape()
	body.add_child(shape)
	mi.add_child(body)
	return mi


func _build_sea() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(SEA_SIZE, SEA_SIZE)
	plane.subdivide_width = 64
	plane.subdivide_depth = 64
	var centre := Vector3(500.0, sea_level, -500.0)
	_sea = _add_water(plane, "Sea", true, Transform3D(Basis.IDENTITY, centre))
	var settings := get_node_or_null("/root/Settings")
	if settings != null and not settings.changed.is_connected(_on_setting_changed):
		settings.changed.connect(_on_setting_changed)
	var quality := get_node_or_null("/root/Quality")
	if quality != null and not quality.preset_changed.is_connected(_on_quality_changed):
		quality.preset_changed.connect(_on_quality_changed)
	_apply_ocean_setting()


## The sea's look: FFT ocean or the classic toon plane. The plane keeps its collision either way.
func _apply_ocean_setting() -> void:
	var settings := get_node_or_null("/root/Settings")
	var quality := get_node_or_null("/root/Quality")
	# Settings "Ocean": Follow preset (quality.gd ocean, classic on Very Low), or forced fft / classic.
	var choice := str(settings.get_value("video/ocean")) if settings != null else "preset"
	if choice == "preset": choice = str(quality.get_value("ocean", "fft")) if quality != null else "fft"
	var wanted: bool = use_fft_ocean and preload("res://world/water/ocean/ocean_fft.gd").available() and choice == "fft"
	# A tier change with a different cascade count rebuilds the FFT ocean.
	if wanted and is_instance_valid(ocean) and quality != null and ocean.fft != null and ocean.fft.cascades != mini(int(quality.get_value("ocean_cascades", 4)), 3 if preload("res://world/player_view.gd").viewport(self).use_xr else 4):
		ocean.queue_free(); ocean = null
	if wanted and not is_instance_valid(ocean):
		ocean = preload("res://world/water/ocean/world_ocean.gd").new()
		ocean.name = "Ocean"
		ocean.setup(sea_level)
		add_child(ocean)
	elif not wanted and is_instance_valid(ocean):
		ocean.queue_free()
		ocean = null
	if is_instance_valid(_sea): _sea.visible = not wanted
	for item: ShaderMaterial in water_materials: _bind_inland(item)
	for item: ShaderMaterial in _fixture_surfaces.values(): _bind_inland(item)


## The live FFT ocean's slopes and foam texture for an inland material (none: flat, same colours).
func _bind_inland(material: ShaderMaterial) -> void:
	if material.shader == null or material.shader.resource_path != INLAND_WATER: return
	var live: bool = is_instance_valid(ocean) and not ocean.is_queued_for_deletion() and ocean.material != null
	material.set_shader_parameter("has_fft", live)
	if not live:
		material.set_shader_parameter("foam_texture", load("res://world/water/ocean/foam.res"))
		return
	for param in ["ocean_derivatives", "cascade_size", "cascade_count", "foam_texture"]:
		material.set_shader_parameter(param, ocean.material.get_shader_parameter(param))


func _on_setting_changed(key: String) -> void:
	if key == "video/ocean": _apply_ocean_setting()


func _on_quality_changed(_preset: int) -> void:
	_apply_ocean_setting()


func _build_lake(lake: Dictionary) -> void:
	var c: Array = lake.center
	var disc := CylinderMesh.new()
	disc.top_radius = float(lake.radius)
	disc.bottom_radius = float(lake.radius)
	disc.height = 0.02
	disc.radial_segments = 48
	disc.rings = 1
	_add_water(disc, "Lake_" + String(lake.id), false, Transform3D(Basis.IDENTITY, Vector3(float(c[0]), float(c[1]), float(c[2]))), ICE_STILL)


## A ribbon along the river's surface polyline (points carry the surface height).
func _build_river(river: Dictionary, fitted := false, height_at := Callable()) -> void:
	var points: Array = river.points
	if points.size() < 2:
		return
	var half := float(river.get("width", 16.0)) * 0.5
	var strips: Array = [points]
	if fitted:
		river_audit[river.id] = {"accepted_segments": points.size()-1, "unsupported_segments": 0, "fitted": true}
	elif height_at.is_valid():
		var result := RIVER_SUPPORT.sections(points, half, height_at)
		strips = result.strips
		river_audit[river.id] = {"accepted_segments": result.accepted, "unsupported_segments": result.rejected}
		if result.rejected > 0:
			print("[water] ", river.id, ": ", result.rejected, " unsupported generated segments excluded; ", result.accepted, " supported segments retained")
	for i in strips.size():
		var serial: Array = []
		for p in strips[i]: serial.append([p.x, p.y, p.z] if p is Vector3 else p)
		var widths: Array = river.get("widths", []) if fitted else []
		_build_ribbon(serial, half, "River_%s_%d" % [river.id, i], widths)


func _build_ribbon(points: Array, half: float, name: String, widths: Array = []) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := points.size()
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	# UV2 is the way the water runs (world xz), from the higher end to the lower one. The surface itself is unchanged.
	var current := PackedVector2Array()
	var down := 1.0 if float(points[0][1]) >= float(points[n - 1][1]) else -1.0
	for i in n:
		var p := Vector3(float(points[i][0]), float(points[i][1]), float(points[i][2]))
		var prev := p if i == 0 else Vector3(float(points[i - 1][0]), float(points[i - 1][1]), float(points[i - 1][2]))
		var next := p if i == n - 1 else Vector3(float(points[i + 1][0]), float(points[i + 1][1]), float(points[i + 1][2]))
		var dir := Vector3(next.x - prev.x, 0.0, next.z - prev.z).normalized()
		var span := .5 * float(widths[i]) if widths.size() == n else half
		var side := Vector3(-dir.z, 0.0, dir.x) * span
		left.append(p + side)
		right.append(p - side)
		var fall := absf(next.y - prev.y) / maxf(Vector2(next.x - prev.x, next.z - prev.z).length(), 0.01)
		current.append(Vector2(dir.x, dir.z) * down * minf(RIVER_CURRENT + fall * RIVER_FALL, 1.0))
	for i in n - 1:
		var uv0 := float(i) / float(n - 1)
		var uv1 := float(i + 1) / float(n - 1)
		st.set_uv(Vector2(0.0, uv0)); st.set_uv2(current[i]); st.add_vertex(left[i])
		st.set_uv(Vector2(1.0, uv0)); st.set_uv2(current[i]); st.add_vertex(right[i])
		st.set_uv(Vector2(1.0, uv1)); st.set_uv2(current[i + 1]); st.add_vertex(right[i + 1])
		st.set_uv(Vector2(0.0, uv0)); st.set_uv2(current[i]); st.add_vertex(left[i])
		st.set_uv(Vector2(1.0, uv1)); st.set_uv2(current[i + 1]); st.add_vertex(right[i + 1])
		st.set_uv(Vector2(0.0, uv1)); st.set_uv2(current[i + 1]); st.add_vertex(left[i + 1])
	st.generate_normals()
	var ribbon := _add_water(st.commit(), name, false, Transform3D.IDENTITY, ICE_RIVER)
	(ribbon.material_override as ShaderMaterial).set_shader_parameter("flow_enabled", 3.0)


## A surface over a height grid (NaN = dry), meshed every `STRIDE` samples. Triangles need
## all three corners wet; the grid already reaches a few metres under the banks.
func _build_canals(doc: Dictionary) -> void:
	const STRIDE := 2
	var w := int(doc.width)
	var d := int(doc.depth)
	var cell := float(doc.cell)
	var heights := Marshalls.base64_to_raw(String(doc.heights)).to_float32_array()
	if heights.size() != w * d:
		push_warning("[water] canal grid size mismatch; canals skipped")
		return
	var ox := float(doc.origin[0])
	var oz := float(doc.origin[1])
	var cols := (w - 1) / STRIDE + 1
	var rows := (d - 1) / STRIDE + 1
	var index := PackedInt32Array()
	index.resize(cols * rows)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	for r in rows:
		for c in cols:
			var y := heights[r * STRIDE * w + c * STRIDE]
			if is_nan(y):
				index[r * cols + c] = -1
				continue
			index[r * cols + c] = verts.size()
			verts.append(Vector3(ox + c * STRIDE * cell, y, oz + r * STRIDE * cell))
			uvs.append(Vector2(float(c * STRIDE) / float(w), float(r * STRIDE) / float(d)))
	var tris := PackedInt32Array()
	for r in rows - 1:
		for c in cols - 1:
			var a := index[r * cols + c]
			var b := index[r * cols + c + 1]
			var e := index[(r + 1) * cols + c]
			var f := index[(r + 1) * cols + c + 1]
			if a >= 0 and b >= 0 and f >= 0: tris.append_array([a, b, f])
			if a >= 0 and f >= 0 and e >= 0: tris.append_array([a, f, e])
			elif a < 0 and b >= 0 and f >= 0 and e >= 0: tris.append_array([b, f, e])
			if a >= 0 and b >= 0 and e >= 0 and f < 0: tris.append_array([a, b, e])
	if tris.is_empty():
		return
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = tris
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var canals := _add_water(mesh, "HorsevilleCanals", false, Transform3D.IDENTITY, ICE_STILL)
	# Use the common ocean light, depth and live FFT slopes. Keep a soft bank
	# and the town's downstream motion on top of the shared surface.
	var look := canals.material_override as ShaderMaterial
	canal_banks(look)
	print("[water] Horseville canals: ", tris.size() / 3, " triangles")
	_apply_flow(look)


## The canals' current (world/water/horseville_flow.json, tools/town_planner/build/bake_flow.py): the
## shader's flow map, and the rivers' downstream polylines for the soundscape (`flow_streams`).
## Without the file the canals stay as still as before.
func _apply_flow(material: ShaderMaterial) -> void:
	var doc: Variant = _load_json(FLOW)
	if material == null or not doc is Dictionary: return
	var w := int(doc.get("width", 0))
	var d := int(doc.get("depth", 0))
	var cell := float(doc.get("cell", 2.0))
	var bytes := Marshalls.base64_to_raw(String(doc.get("rgba", "")))
	if w <= 0 or d <= 0 or bytes.size() != w * d * 4:
		push_warning("[water] flow map size mismatch; the canals stay still")
		return
	var image := Image.create_from_data(w, d, false, Image.FORMAT_RGBA8, bytes)
	var origin: Array = doc.get("origin", [0.0, 0.0])
	material.set_shader_parameter("flow_map", ImageTexture.create_from_image(image))
	material.set_shader_parameter("flow_rect", Vector4(float(origin[0]), float(origin[1]), cell * float(w), cell * float(d)))
	material.set_shader_parameter("flow_enabled", 1.0)
	for line: Variant in doc.get("streams", []):
		var points := PackedVector3Array()
		for p: Variant in line:
			points.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
		if points.size() >= 2: flow_streams.append(points)
	print("[water] Horseville flow: %dx%d map, %d streams" % [w, d, flow_streams.size()])
