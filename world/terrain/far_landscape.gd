class_name FarLandscape
extends Node3D
## Far landscape (Anon 2026-11-30: "the whole map rendered from any height on any machine with good
## performance"). The full Terrain3D world has 2,304 MiB of height and control maps. Most tiers keep a window
## of regions and the clipmap ends a few kilometres out. This layer draws the whole island past that:
## camera-snapped square clipmap rings (one draw per visible ring)
## whose heights and paint come from the 8 m Gaea fields already installed with the terrain
## (world/terrain/gaea/preview_height.f32 and materials.f32, ~16 + 16 MB). It sits a little low,
## so the real ground wins wherever it is loaded.
##
## It also keeps objects as cheap as before: the camera's far plane now reaches the landscape
## distance (Quality.view_distance()), so every GeometryInstance3D outside the landscape gets
## its visibility range capped at the tier's draw_distance, which the far plane used to do.
const DATA := "res://world/terrain/gaea/"
const SHADER := preload("res://world/terrain/far_landscape.gdshader")
const LANDSCAPE_GROUP := "landscape"

var _levels: Array[MeshInstance3D] = []
var _spacing: Array[float] = []
var _ring_reach: Array[float] = []
var _mesh_cut := -1.0
var _clipmap_limit := INF
var painted_fields := false
var _material: ShaderMaterial
var _object_reach := 0.0
var _grid_cells := 0


## Camera far plane: the land and sea reach the whole map on every tier; objects still stop at
## draw_distance through the visibility cap below. Lives here, not in quality.gd, because mod
## packs (ponyville_overhaul) ship their own quality.gd. "far_landscape": false = the old plane.
static func view_distance(quality: Node) -> float:
	if quality == null: return 9000.0
	var draw := float(quality.get_value("draw_distance", 9000.0))
	if not bool(quality.get_value("far_landscape", true)): return draw
	return maxf(draw, float(quality.get_value("landscape_distance", 30000.0)))


func _ready() -> void:
	# These transforms snap on the render frame. Interpolating the rings
	# between old and new cells breaks their alignment on camera cuts.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_to_group(LANDSCAPE_GROUP)
	var quality := get_node_or_null("/root/Quality")
	if quality != null and not bool(quality.get_value("far_landscape", true)):
		queue_free(); return
	if not _build_material():
		queue_free(); return
	_set_grid(quality)
	if quality != null and quality.has_signal("preset_changed"):
		quality.preset_changed.connect(_quality_changed)
	get_tree().node_added.connect(_cap)
	_cap_all.call_deferred()


func _quality_changed(_preset: int) -> void:
	_set_grid(get_node_or_null("/root/Quality"))
	place_rings()
	_cap_all()


## At High align the first four rings with the native clipmap's powers
## of two. From Cloudsdale the peaks 5–7 km away now fall on the same
## 128 m lattice. The outer two rings retain their original density.
## Every half-width stays 1,152 m times its power of two. The 32 m snap
## still divides all larger steps, including the outer 768 and 1,536 m.
func _set_grid(quality: Node) -> void:
	var size := int(quality.get_value("terrain_mesh_size", 32)) if quality != null else 32
	var lods := int(quality.get_value("terrain_mesh_lods", 7)) if quality != null else 7
	var width := 24 if size <= 16 else 48
	if size == 32 and lods == 10: width = 72
	# A preset change updates mesh detail immediately but keeps the
	# existing terrain data. At 1 m spacing Very Low reaches only
	# 1,024 m, even though its 1,600 m region window is loaded.
	# Keep a native snap (two outer cells) and a half-snap of ours
	# on each axis. Compute this even on same-width changes.
	var ground: Node = get_parent().get("terrain") if "terrain" in get_parent() else null
	if ground != null and "vertex_spacing" in ground:
		var step := float(ground.get("vertex_spacing")) * pow(2.0, lods)
		_clipmap_limit = maxf(0., (size - 1) * step - 1152.0 / width)
	if width == _grid_cells: return
	_grid_cells = width
	_placed_for = Vector3.INF
	# The parent chooses its resident window after adding FarLandscape.
	# Create the six nodes now and build the grids at first placement.
	_mesh_cut = -1.0
	for i in 6:
		var cells := mini(width, 48) if i >= 4 else width
		var spacing := (1152.0 / cells) * pow(2.0, i)
		if i == _levels.size():
			var mi := MeshInstance3D.new()
			mi.name = "Ring%d" % i
			mi.material_override = _material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			add_child(mi)
			_levels.append(mi)
			_spacing.append(spacing)
			_ring_reach.append(0.0)
		else:
			_spacing[i] = spacing
		# The centre of the cut can be almost two coarser cells beyond
		# the snapped mesh origin. Keep either far corner until it too
		# falls inside the fragment discard, including custom windows.
		# Allow 25 cm for rounding, less than the per-quad guard below
		# so even the last visible sliver has a nonempty index buffer.
		_ring_reach[i] = ((cells + 2) * spacing - _spacing[0]) * sqrt(2.0) + .25


## Only streamed terrain has one fixed discard centre for all views.
## The full map and the Quest probe use each render camera separately.
## Never rebuild for camera motion or a page arrival.
func _build_grids(cut: float) -> void:
	if cut == _mesh_cut: return
	_mesh_cut = cut
	var shapes := {}
	for i in _levels.size():
		var cells := mini(_grid_cells, 48) if i >= 4 else _grid_cells
		var hole := 0 if i == 0 else cells / 2 - 2
		var s := _spacing[i]
		if cut < _ring_reach[i] and cut > hole * s:
			_levels[i].mesh = _ring_mesh(cells, hole, (cut - .5) / s, 1.0 - _spacing[0] / s)
			continue
		var key := Vector2i(cells, hole)
		if not shapes.has(key): shapes[key] = _ring_mesh(cells, hole)
		_levels[i].mesh = shapes[key]


## Reach of the real terrain around the camera: the tier's region window, or (whole world
## resident) a safe part of the Terrain3D clipmap.
func bind_pines(material: ShaderMaterial) -> void:
	# The height field already contains the survey stamp. Reuse its texture,
	# including on windowed tiers. No second continent-sized GPU upload.
	if not _material: return
	material.set_shader_parameter("ground_height",_material.get_shader_parameter("far_height"))
	material.set_shader_parameter("height_origin",_material.get_shader_parameter("far_origin"))
	material.set_shader_parameter("height_cell",_material.get_shader_parameter("far_cell"))
	material.set_shader_parameter("height_ready",true)

func _inner_radius() -> float:
	var quality := get_node_or_null("/root/Quality")
	var window := float(quality.get_value("terrain_window_m", 0.0)) if quality != null else 0.0
	# Development and streaming tests can request a smaller resident window.
	# Use the loaded window, otherwise a tier configured for the whole world
	# cuts away distant ground even where the real terrain is absent.
	if "window_m" in get_parent(): window = float(get_parent().get("window_m"))
	if window > 0.0: return minf(window * 0.85, _clipmap_limit)
	# Whole world resident: the clipmap's reach, mesh_size * 2^lods (1 m spacing), about 3.5 km at
	# 7 LODs, 28 km at 10 (High, Ultra: the real ground covers the island, Anon 2026-11-30).
	var size := float(quality.get_value("terrain_mesh_size", 32)) if quality != null else 32.0
	var lods := int(quality.get_value("terrain_mesh_lods", 7)) if quality != null else 7
	return size * pow(2.0, lods) * 0.85


## Camera cell on the finest ring (x, z) and inner radius (y) that the rings were last placed for.
var _placed_for := Vector3.INF

func _process(_delta: float) -> void:
	place_rings()


func place_rings() -> void:
	if _levels.is_empty(): return
	var camera := get_viewport().get_camera_3d()
	if camera == null: return
	var at := camera.global_position
	if not at.is_finite(): return
	var inner := _inner_radius()
	# Every ring's step is a multiple of the finest one's. While the camera stays in its cell and the
	# real ground reaches as far as before, all six rings are where they belong.
	var step := _spacing[0] * 2.0
	var cell := Vector3(floorf(at.x / step), inner, floorf(at.z / step))
	# Terrain3D's resident pages follow the simulation pose. The displayed
	# camera can still be interpolating from a distant departure. Centre
	# the cut on the same world coordinates as the pages and ring meshes.
	var windowed := "window_m" in get_parent() and float(get_parent().get("window_m")) > 0.0
	# Keep the mobile diagnostic's stock camera-relative cutoff.
	if preload("res://world/performance/quest_profile.gd").trial(&"far_probe"): windowed = false
	var cut := inner if windowed else 0.0
	if cell == _placed_for and cut == _mesh_cut: return
	_placed_for = cell
	_build_grids(cut)
	_material.set_shader_parameter("inner_radius", inner)
	# Bound drift by half a snap diagonal. At the 96 m Very Low step,
	# using the entry point instead could outrun the 15% overlap.
	var middle := Vector3((cell.x + .5) * step, (cell.z + .5) * step, 1.0)
	_material.set_shader_parameter("window_origin", middle if windowed else Vector3.ZERO)
	for i in _levels.size():
		var s := _spacing[i]; var snap := s * 2.0
		# A ring wholly inside the real terrain's reach is not drawn at all.
		_levels[i].visible = _ring_reach[i] > inner
		_levels[i].global_transform = Transform3D(Basis.from_scale(Vector3(s, 1.0, s)), Vector3(floorf(at.x / snap) * snap, 0.0, floorf(at.z / snap) * snap))


func _build_material() -> bool:
	if not FileAccess.file_exists(DATA + "manifest.json") or not FileAccess.file_exists(DATA + "preview_height.f32"): return false
	var config: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA + "manifest.json"))
	var w := int(config.w); var h := int(config.h)
	var heights := FileAccess.get_file_as_bytes(DATA + "preview_height.f32")
	if heights.size() != w * h * 4: return false
	var altitude := Image.create_from_data(w, h, false, Image.FORMAT_RF, heights)
	preload("res://world/terrain/stream_ground.gd").horizon(altitude, "height")
	preload("res://world/cantertown/ground.gd").horizon(altitude,config)
	preload("res://world/terrain/shoreline.gd").published(altitude, "horizon")
	var height_tex := ImageTexture.create_from_image(altitude)
	var paint := preload("res://world/terrain/gaea_material.gd").paint_texture(config)
	if paint == null: return false
	var bank: Resource = load(DATA + "surfaces.res")
	# The snow the near ground wears (baked with the terrain), so far peaks match close ones.
	var snow := FileAccess.get_file_as_bytes(DATA + "far_snow.u8") if FileAccess.file_exists(DATA + "far_snow.u8") else PackedByteArray()
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter("painted_fields", painted_fields)
	preload("res://world/terrain/highlands/surfaces.gd").bind(_material)
	preload("res://world/cantertown/stone.gd").bind(_material)
	_material.set_shader_parameter("far_height", height_tex)
	_material.set_shader_parameter("far_paint", paint)
	_material.set_shader_parameter("far_origin", Vector2(config.bounds[0], config.bounds[1]))
	_material.set_shader_parameter("far_samples", Vector2(w, h))
	_material.set_shader_parameter("far_cell", float(config.cell))
	if snow.size() == w * h:
		_material.set_shader_parameter("far_snow", ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_L8, snow)))
		_material.set_shader_parameter("has_snow_map", true)
	if bank != null and bank.get("means") != null and bank.means.size() >= 10:
		_material.set_shader_parameter("mean_grass_a", bank.means[0])
		_material.set_shader_parameter("mean_grass_b", bank.means[1])
		_material.set_shader_parameter("mean_bank", bank.means[4])
		_material.set_shader_parameter("mean_rock", bank.means[9])
	# The town's grass on the whole island (grass_palette.json "everywhere"): the far land takes
	# that grass's mean colour and the same variety tint as the near ground.
	var palette: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://world/terrain/grass_palette.json"))
	if palette is Dictionary and bool(palette.get("everywhere", false)) and palette.has("far_grass_linear"):
		var means: Dictionary = palette.far_grass_linear
		var a: Array = means.get("grass", [0.25, 0.56, 0.03]); var b: Array = means.get("grass_light", a)
		_material.set_shader_parameter("mean_grass_a", Vector3(a[0], a[1], a[2]))
		_material.set_shader_parameter("mean_grass_b", Vector3(b[0], b[1], b[2]))
		_material.set_shader_parameter("grass_tint", Vector3.ONE)
		_material.set_shader_parameter("grass_variety", true)
	return true


## A square grid of 2*cells x 2*cells quads (1 unit apart, centred), less a centred hole of
## 2*hole x 2*hole quads where the next finer ring lies (half the side, less two cells per side, so the
## rings' different snapping never opens a gap).
static func _ring_mesh(cells: int, hole: int, cut := 0.0, drift := 0.0) -> ArrayMesh:
	var side := cells * 2
	var verts := PackedVector3Array(); var indices := PackedInt32Array()
	for z in side + 1:
		for x in side + 1:
			verts.append(Vector3(x - cells, 0.0, z - cells))
	# In ring cells the shader's centre lies at (1, 1) +/- drift
	# on each axis, for every possible snap of the finer grid.
	# A whole quad is safe only if its farthest corner stays strictly
	# inside for every such centre. Retain the crossing quads and the
	# original per-fragment test at the edge, plus 0.5 m of slack.
	var extent2 := PackedFloat64Array()
	if cut > 0.0:
		for k in side:
			var d := absf(k - cells - .5) + .5 + drift
			extent2.append(d * d)
	for z in side:
		for x in side:
			var cx := x - cells; var cz := z - cells
			if hole > 0 and cx >= -hole and cx < hole and cz >= -hole and cz < hole: continue
			if cut > 0.0 and extent2[x] + extent2[z] < cut * cut: continue
			var a := z * (side + 1) + x
			# Clockwise seen from above: Godot's front faces (the other winding drew the far land
			# only from below, "hollow" from the air, Anon 2026-11-30).
			indices.append_array([a, a + 1, a + side + 1, a + 1, a + side + 2, a + side + 1])
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts; arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Heights come from the shader: the box must hold the whole island's relief.
	mesh.custom_aabb = AABB(Vector3(-cells, -600.0, -cells), Vector3(side, 3600.0, side))
	return mesh


func _cap_all() -> void:
	var quality := get_node_or_null("/root/Quality")
	_object_reach = float(quality.get_value("draw_distance", 9000.0)) if quality != null else 9000.0
	for node in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		_cap(node)


## The far plane used to stop every object at draw_distance; the visibility range does it now.
func _cap(node: Node) -> void:
	if _object_reach <= 0.0 or not node is GeometryInstance3D: return
	for up in _ancestors(node):
		if up.is_in_group(LANDSCAPE_GROUP) or up is WorldOcean: return
	var g := node as GeometryInstance3D
	if not g.has_meta("far_cap_own_end"): g.set_meta("far_cap_own_end", g.visibility_range_end)
	var own := float(g.get_meta("far_cap_own_end"))
	g.visibility_range_end = minf(own, _object_reach) if own > 0.0 else _object_reach


static func _ancestors(node: Node) -> Array[Node]:
	var out: Array[Node] = []
	var n := node
	while n != null:
		out.append(n); n = n.get_parent()
	return out
