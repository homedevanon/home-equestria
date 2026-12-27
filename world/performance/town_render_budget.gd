extends Node
## Two cheap draw-call cuts for Horseville (dev 2026-09-25, from the draw-call profile):
## - Small parts stop casting sun shadows: window sashes and reveals, door pieces, props under
##   SMALL_CASTER metres. Every caster is drawn again for each shadow cascade it is in, which
##   was 32-42 % of all draws in town.
## - Fitted cottages use their actual wall openings for occlusion, inside and out.
##   Legacy houses drop the simplified exterior occluder when the camera enters.
## game.gd adds this node under the town once at startup.
##
## Sun and moon shadows, second pass (dev 2026-09-26, tools/profile/shadow_casters.gd at dev's
## snapshot: 1,269 of 3,099 draws were the moon's shadow pass, one draw per caster surface per
## cascade). No lamp in the game casts shadows, so cast_shadow only concerns the sun and moon.
## - No visible shadow, no caster: anything inside a house or the restaurant (walls and roof
##   already shade it), floors, and flat things under FLAT_CASTER tall. Also applied to meshes
##   added later (furniture is placed over several frames).
## - Everything else in town that stands still and is opaque is merged into shadow-only meshes,
##   one per SHADOW_CELL square (two where some casters are double-sided), with continuous LODs.
##   The originals still draw but stop casting. Doors (they swing), trees (wind), alpha-cut
##   cards, MultiMeshes, skinned meshes and anything with a short draw distance keep their own.

const HOUSE := preload("res://world/buildings/house_interior.gd")
const INTERIOR_OCCLUDER := preload("res://world/buildings/interior_occluder.gd")
const TRUE_LEVELS := preload("res://world/performance/true_levels.gd")
const STREAM := preload("res://world/performance/house_stream.gd")
const LOD_LIBRARY := preload("res://world/performance/town_lod_library.gd")
var _library := LOD_LIBRARY.new()
const DRAW_SOURCE := preload("res://world/performance/draw_source.gd")
const SWITCH := preload("res://world/perf/try_switch.gd")
static var _bulk_shadows := DRAW_SOURCE.supported and not SWITCH.off("shadow_append")
## HULLS: Horseville overhaul hook 1/4 (2026-11-22): houses cast from simplified hulls (world/performance/house_shadow_hulls.gd).
const HULLS := preload("res://world/performance/house_shadow_hulls.gd")
var _hulls: RefCounted = HULLS.new()
const SMALL_CASTER := 1.6
## Anything lower than this casts a sliver at most.
const FLAT_CASTER := 0.4
const SHADOW_CELL := 64.0
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const SHADOW_SLICE_US := 3000
## _merge_kinds: this surface keeps its own shadow (shadow-only twin), the others merge.
const KEEP_OWN := -1
## Shadow cells start at the first LOD with at most this share of their full triangles
## (0.4 until the 2026-10-23 GPU pass: 390k shadow triangles at the town hall).
const SHADOW_DETAIL := 0.15
## A cell whose LODs never reach SHADOW_DETAIL starts at its coarsest one if that is at most this.
const SHADOW_DETAIL_FALLBACK := 0.5
## Alpha-cut casters merge per material, so their cells are bigger (fewer, fuller meshes).
const CUT_CELL := 256.0
## Tree shadow cells (2026-12-05 LOD pass): a 256 m cell held the camera, so its LODs never
## dropped (distance 0); 64 m cells let the far ones thin out.
const TREE_SHADOW_CELL := 64.0
## Parts that only exist inside a building, by node name (and everything under them).
const INDOOR := ["HouseInterior", "RestaurantInterior", "PonyBed", "FloorSlab", "FittedFloor", "Baseboard",
	"Skirting", "FloorUnderlay", "InnerThresholdRamp"]
## Shipped town surfaces use the offline levels, including merged kits and
## MultiMesh batches. Changed designs and added mod content retain the
## worker path. LOD0 stays at full detail in both cases.
const VISIBLE_LOD_MIN_TRIANGLES := 600

# Both a mesh's authored LOD check and its vertex read bring every
# stream back from the renderer. Decode that first copy on the CPU.
# Keep immutable inputs already read for shadows until the town's
# first visible-mesh survey ends. Never cache generated player art.
class SourceRead:
	var arrays:Array
	var has_lods:bool
	var valid:=true
	func invalidate()->void:valid=false

const ORDINARY_CHANNELS := STREAM.ORDINARY | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
const READ_BUDGET := 24*1024*1024
var _surface_reader:RefCounted
var _surface_records:={}
var _surface_cost:=0
var _first_survey:=true

static func _authored(raw:Dictionary)->bool:
	var levels:Array=raw.get("lods",[])
	if levels.is_empty():return false
	# The local 4.5 RenderingServer wrapper can append the list to
	# itself. Release the transient list after the presence check.
	levels.clear()
	return true

func _shadow_input(sources:Dictionary,mesh:Mesh,s:int)->Array:
	var shape:=mesh as ArrayMesh
	if _surface_reader==null or not _first_survey or shape==null or not shape.resource_path.begins_with("res://world/"):
		return _surface_arrays(sources,mesh,s)
	if shape.get_script()!=null or shape.get_blend_shape_count()!=0 or (shape.surface_get_format(s)&~ORDINARY_CHANNELS)!=(1<<35):
		return _surface_arrays(sources,mesh,s)
	var slots:Dictionary=sources.get_or_add(mesh,{})
	if slots.has(s):return slots[s]
	var indices:=shape.surface_get_array_index_len(s)
	var vertices:=shape.surface_get_array_len(s)
	if shape.get_surface_count()==1 and (indices if indices>0 else vertices)<3*VISIBLE_LOD_MIN_TRIANGLES:
		return _surface_arrays(sources,mesh,s)
	if _surface_cost+vertices*12+indices*4>READ_BUDGET:return _surface_arrays(sources,mesh,s)
	var raw:=RenderingServer.mesh_get_surface(mesh.get_rid(),s)
	var record:=SourceRead.new()
	record.has_lods=_authored(raw)
	record.arrays=_surface_reader.call("decode",raw)
	if record.arrays.size()!=Mesh.ARRAY_MAX:return _surface_arrays(sources,mesh,s)
	var size:=DRAW_SOURCE.array_bytes(record.arrays)
	if size>0 and _surface_cost+size<=READ_BUDGET:
		mesh.changed.connect(record.invalidate,CONNECT_ONE_SHOT)
		_surface_records[[mesh,s]]=record
		_surface_cost+=size
	slots[s]=record.arrays
	return record.arrays

func _visible_input(mesh:ArrayMesh,s:int)->Array:
	var record:SourceRead=_surface_records.get([mesh,s])
	if record!=null and record.valid:
		# The LOD worker can add an index stream. It owns the outer
		# Array. The packed buffers are copy-on-write.
		return [] if record.has_lods else record.arrays.duplicate()
	statistics.lod_reads += 1
	var raw:=RenderingServer.mesh_get_surface(mesh.get_rid(),s)
	if _authored(raw):return []
	var data:Array=_surface_reader.call("decode",raw)
	if data.size()==Mesh.ARRAY_MAX: return data
	return mesh.surface_get_arrays(s)
## At 1080p and 75 degrees, 25 mm projects to about two pixels at 9 m.
## Scale the smallest generated levels to the viewport's pixel threshold
## when building them. Leave authored levels and shadow workers alone.
const STREET_LOD_EDGE_M := 0.025
## A float custom channel without its format bits is interpreted as packed bytes.
## Array presence and the engine's internal format version come from the new arrays.
const CUSTOM_CHANNELS := ((1 << (Mesh.ARRAY_FORMAT_CUSTOM_BITS * 4)) - 1) << Mesh.ARRAY_FORMAT_CUSTOM_BASE
const SURFACE_FLAGS := CUSTOM_CHANNELS | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
## A house with this shell casts its own shadow. It shades itself, and only the same shape at the same level does that
## rightly: a straight stand-in over a sagging thatch kept the whole roof dark, and the roof turned bright in one step
## where the stand-in ended, 30 m from the player (25 December 2026).
const OWN_SHADOW := "Exterior"
## lod_bias of the merged shadow cells (1.0 = the engine default).
## (0.25 until 25 December 2026, when the levels said they were nearer to the shape than they are.)
const SHADOW_LOD_BIAS := 0.5
## Occluder triangles per house exterior after simplification (the originals are ~11k).
const OCCLUDER_TRIANGLES := 1500

static var _occluders := {}  # exterior mesh -> ArrayOccluder3D, shared by every house of that kind
## A surface read or upload cannot be interrupted. Check the time between
## meshes, with a small cap on outstanding copies even on very fast CPUs.
const LOD_SLICE_US := 850
const LOD_IN_FLIGHT := 6
var _lod_meshes := {} # instance ID -> replacement or null. Scoped to this town.
var _lod_requested := false
var _late_request := false
var _scan_nodes: Array[Node] = []
var _scan_meshes: Array[ArrayMesh] = []
var _scan_users := {}
var _scan_started := 0
var _scan_seen := 0
var _scan_queued := 0
var _scan_triangles := 0
var _batched := false
var _casting := false
var _shadow_holder: Node3D
var _shadow_started := 0
var _building_hulls := false
var _crowns: Array[Crown] = []
var _crown_eye := Vector3.INF

var town: Node3D
var _by_house := {}  # house interior -> its occluder
var _hidden: OccluderInstance3D
var _doors := {}  # house interior -> [[door mesh, its cast_shadow]]
var _door_home: Node
var _tick := 0.0
## Main-thread ownership of worker results, materials and weak shadow targets.
## Every WorkerThreadPool task must be joined, even when already completed.
var _lod_tasks: Dictionary = {}
var _mesh_tasks: Dictionary = {}  # task -> source/users plus a disk packet or fallback worker data
var statistics := {"shadows_trimmed": 0, "occluders": 0, "occluder_triangles": 0,
	"shadow_cells": 0, "merged_casters": 0, "merged_triangles": 0, "late_trimmed": 0,
	"flowerbed_boxes": 0, "batched_props": 0, "prop_batches": 0,
	"lod_peak_us": 0, "lod_slices": 0, "lod_queued": 0, "lod_applied": 0,
	"lod_loaded": 0, "lod_assemblies": 0, "lod_unchanged": 0, "lod_misses": 0, "lod_invalid": 0, "lod_reads": 0, "lod_surveys": 0,
	"shadow_peak_us": 0, "shadow_slices": 0}

const SCENERY := preload("res://world/performance/scenery_ranges.gd")

func setup(town_root: Node3D) -> void:
	STREAM.begin()
	if not SWITCH.off("town_arrays"):
		_surface_reader=STREAM.native_reader()
	town = town_root
	if not SWITCH.off("town_lods"): _library.begin(town)
	# FarmDressing owns the original batches and harvest. Only watch this
	# town's existing and subsequently streamed orchard node.
	town.child_entered_tree.connect(_watch_orchard)
	for child in town.get_children(): _watch_orchard(child)
	statistics.shadows_trimmed = trim_shadows(town)
	_merge_flowerbeds()
	_add_house_occluders()
	_collect_doors()
	get_viewport().use_occlusion_culling = true
	print("[render budget] %d small shadow casters off, %d house occluders (%d triangles)" % [
		statistics.shadows_trimmed, statistics.occluders, statistics.occluder_triangles])
	get_tree().node_added.connect(_on_node_added)
	var quality := get_node_or_null("/root/Quality")
	if quality != null and not quality.preset_changed.is_connected(_on_quality_changed): quality.preset_changed.connect(_on_quality_changed)
	# The window pieces merge on the frame after the houses are ready; merge the shadows after that.
	get_tree().create_timer(1.0).timeout.connect(_merge_shadows.bind(true))
	get_tree().create_timer(1.5).timeout.connect(_request_visible_lods)
	# Late town content (the Overhaul's scenery, meshes other mods swap in) gets its LODs too.
	get_tree().create_timer(12.0).timeout.connect(_request_visible_lods.bind(true))

## The caster size floor: SMALL_CASTER (Ultra), or the quality tier's small_caster (Low..High 3 m, Very Low 5 m).
static func small_caster() -> float:
	var loop := Engine.get_main_loop() as SceneTree
	var quality: Node = loop.root.get_node_or_null("Quality") if loop != null else null
	return float(quality.get_value("small_caster", SMALL_CASTER)) if quality != null else SMALL_CASTER

## A lower tier trims more casters; shadows are never given back until the town is rebuilt.
func _on_quality_changed(_preset: int) -> void:
	if not is_instance_valid(town): return
	statistics.late_trimmed += trim_shadows(town)
	if _batched and not _casting: _merge_shadows.call_deferred(true)

## Stops shadows from every mesh under `root` that is under SMALL_CASTER, flat, or indoors.
static func trim_shadows(root: Node) -> int:
	var count := 0
	var caster_floor := small_caster()
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		if _trim(node as GeometryInstance3D, root, caster_floor): count += 1
	return count

static func _trim(gi: GeometryInstance3D, root: Node, caster_floor: float) -> bool:
	if gi.cast_shadow in [GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY]:
		return false
	# Authored lining walls/ceilings are intentional indoor light blockers.
	# Their owner already disables shadows on paint, floor and trim.
	if bool(gi.get_meta("interior_attachment_surface", false)) and gi.find_parent("AuthoredLining") != null:
		return false
	if _world_size(gi) < caster_floor or _world_height(gi) < FLAT_CASTER or _indoor(gi, root):
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return true
	return false

static func _indoor(node: Node, root: Node) -> bool:
	var at := node
	while at != null and at != root:
		var n := str(at.name)
		for prefix: String in INDOOR:
			if n.begins_with(prefix): return true
		at = at.get_parent()
	return false

static func _world_height(gi: GeometryInstance3D) -> float:
	if not (gi is MeshInstance3D) or (gi as MeshInstance3D).mesh == null: return INF
	return (gi.global_transform * gi.get_aabb()).size.y

## Furniture and other late meshes: the same rules once they have their mesh and place.
func _on_node_added(node: Node) -> void:
	if node is GeometryInstance3D and town != null and town.is_ancestor_of(node):
		_check_late.call_deferred(node)

## Untyped: a mesh freed in the frame it was added (a board's move marks redrawn twice in one
## click) arrives here freed, and a typed argument failed before the validity check could run.
func _check_late(node: Variant) -> void:
	if SCENERY.detail_ranges and is_instance_valid(node) and node is MeshInstance3D and node.is_inside_tree() and is_instance_valid(town):
		SCENERY.prop_range(node, town)
	if is_instance_valid(node) and node.is_inside_tree() and not node.has_meta(BATCHED) and _trim(node as GeometryInstance3D, town, small_caster()):
		statistics.late_trimmed += 1

## Keep original casters live until their hidden replacements are complete.
## Only live town builds yield. Offline render reviews use the same path synchronously.
func _end_shadow_slice() -> void:
	statistics.shadow_peak_us = maxi(statistics.shadow_peak_us, Time.get_ticks_usec() - _shadow_started)
	statistics.shadow_slices += 1

func _shadow_due() -> bool:
	return _shadow_started != 0 and Time.get_ticks_usec() - _shadow_started >= SHADOW_SLICE_US

func _yield_shadows() -> bool:
	_end_shadow_slice()
	if not await SHUTDOWN.frame(self): return false
	_shadow_started = Time.get_ticks_usec()
	return is_instance_valid(town) and town.is_inside_tree() and not town.is_queued_for_deletion()

static func _show_batch(holder: Node3D, originals: Array[MeshInstance3D]) -> void:
	for mi in originals:
		if is_instance_valid(mi): mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.visible = true

## One shadow-only mesh per SHADOW_CELL cell from every static caster left in town: plain opaque
## surfaces as positions only (one or two meshes per cell, one- and double-sided), alpha-cut
## surfaces with their UVs, one mesh per cell and material. LODs come from a worker thread.
func _merge_shadows(incremental := false) -> void:
	if not is_instance_valid(town) or _casting: return
	# With both directional shadows off, keep the regular scene's casters. The
	# first switch to a tier with shadows builds their replacements just once.
	# HouseImpostors waits for this holder before indexing the batched houses,
	# including on tiers where it stays empty.
	if _shadow_holder == null:
		_shadow_holder = Node3D.new()
		_shadow_holder.name = "MergedShadows"
		town.add_child(_shadow_holder)
	var settings := get_node_or_null("/root/Quality")
	if settings != null and not settings.get_value("shadows_enabled", true):
		if not _batched:
			_batched = true
			_batch_props()
		return
	_casting = true
	_building_hulls = true
	if incremental: _shadow_started = Time.get_ticks_usec()
	var started := Time.get_ticks_msec()
	var originals: Array[MeshInstance3D] = []
	_shadow_holder.visible = false
	if not _batched: _shadow_holder.name = "PendingShadows"
	var sources := {}     # read each shared source surface back just once
	var cells := {}       # [cell x, cell z, double, material id or 0] -> {"vertices", "uvs", "indices"}
	var materials := {}   # material id -> the material, for alpha-cut groups
	var own_twins: Array = []   # [mesh instance, surfaces that keep their own shadow]
	for node in town.find_children("*", "MeshInstance3D", true, false):
		if _shadow_due() and not await _yield_shadows(): return
		if not is_instance_valid(node) or not node.is_inside_tree(): continue
		var mi := node as MeshInstance3D
		var kinds := _merge_kinds(mi)
		if kinds.is_empty(): continue
		var double := mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		var centre := (mi.global_transform * mi.get_aabb()).get_center()
		var own: Array[int] = []
		# HULLS hook 2/4: a house exterior's plain opaque surfaces cast through its hull instead
		var hulled: bool = _hulls.take(mi, kinds, town, double, SHADOW_CELL, _occluders.get(mi.mesh))
		for s in kinds.size():
			if typeof(kinds[s]) == TYPE_INT: own.append(s); continue
			if hulled and kinds[s] == null: continue
			var material: Material = kinds[s]
			var id := 0 if material == null else material.get_instance_id()
			if material != null: materials[id] = material
			var cell_size := SHADOW_CELL if id == 0 else CUT_CELL
			var key := [floori(centre.x / cell_size), floori(centre.z / cell_size), double, id]
			if not cells.has(key): cells[key] = {"vertices": PackedVector3Array(), "uvs": PackedVector2Array(), "indices": PackedInt32Array()}
			_append(cells[key], _shadow_input(sources, mi.mesh, s), material != null, mi.global_transform)
		if not own.is_empty(): own_twins.append([mi, own])
		originals.append(mi)
		statistics.merged_casters += 1
	var holder := _shadow_holder
	# Surfaces that cannot merge (blended glass, animated vertices) keep casting through a
	# shadow-only twin of just those surfaces; the rest of their mesh merges. The town hall shell
	# cast its whole 51.6k triangles for one glass surface (2026-10-23 GPU pass).
	for twin_of: Array in own_twins:
		if _shadow_due() and not await _yield_shadows(): return
		if not is_instance_valid(twin_of[0]): continue
		var source: MeshInstance3D = twin_of[0]
		var mesh := ArrayMesh.new()
		for s: int in twin_of[1]:
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _shadow_input(sources, source.mesh, s))
			mesh.surface_set_material(mesh.get_surface_count() - 1, source.get_active_material(s))
		var twin := MeshInstance3D.new()
		twin.name = "OwnShadow_" + str(source.name)
		twin.mesh = mesh
		twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		holder.add_child(twin)
		twin.global_transform = source.global_transform
	sources.clear()
	var one_sided := StandardMaterial3D.new()
	var two_sided := StandardMaterial3D.new(); two_sided.cull_mode = BaseMaterial3D.CULL_DISABLED
	var two_sided_copies := {}
	var quality := get_node_or_null("/root/Quality")
	var compact_opaque: bool = quality != null and quality.preset_name() in ["High", "Ultra"]
	for key in cells:
		if _shadow_due() and not await _yield_shadows(): return
		var cell: Dictionary = cells[key]
		if cell.indices.is_empty(): continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = cell.vertices
		arrays[Mesh.ARRAY_INDEX] = cell.indices
		var material: Material = one_sided
		if key[3] != 0:
			arrays[Mesh.ARRAY_TEX_UV] = cell.uvs
			material = materials[key[3]]
			if key[2]:
				if not two_sided_copies.has(key[3]):
					var copy := material.duplicate()
					if copy is BaseMaterial3D: (copy as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
					two_sided_copies[key[3]] = copy
				material = two_sided_copies[key[3]]
		elif key[2]:
			material = two_sided
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material)
		var shadow := MeshInstance3D.new()
		shadow.name = "Cell_%d_%d%s%s" % [key[0], key[1], "_double" if key[2] else "", "" if key[3] == 0 else "_cut"]
		shadow.mesh = mesh
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		# A shadow needs only the outline (render budget 2026-12-08: merged house shadows were ~1 M
		# shadow-pass triangles facing the town): coarser LODs sooner, as the pony shadow proxy does.
		shadow.lod_bias = SHADOW_LOD_BIAS
		holder.add_child(shadow)
		statistics.shadow_cells += 1
		statistics.merged_triangles += cell.indices.size() / 3
		_queue_lods(arrays, shadow, material, false, compact_opaque and key[3] == 0)
	_hulls.build(holder)   # HULLS hook 3/4: the hull cells
	print("[render budget] house shadow hulls: %s" % _hulls.statistics)
	print("[render budget] shadows: %d casters merged into %d shadow meshes (%d triangles) in %d ms; %d late indoor/flat/small casters off" % [
		statistics.merged_casters, statistics.shadow_cells, statistics.merged_triangles, Time.get_ticks_msec() - started, statistics.late_trimmed])
	_show_batch(holder, originals)
	_building_hulls = false
	cells.clear()
	if incremental and not await _yield_shadows(): return
	if not await _merge_tree_shadows(): return
	if incremental:
		_end_shadow_slice()
		_shadow_started = 0
		print("[render budget] shadow slices: %d, peak %d us" % [statistics.shadow_slices, statistics.shadow_peak_us])
	if not _batched:
		_batched = true
		_batch_props()
	holder.name = "MergedShadows"

## Town tree shadows (2026-10-23 GPU pass: ~80 separate shadow draws for 110 trees): every tree's
## surfaces merge per material into shadow-only meshes per TREE_SHADOW_CELL, and the
## trees themselves stop casting. Leaves keep their wind sway in the shadow: leaves.gdshader works in
## world space already; only the billboard card size needed the tree's scale, which each merged
## vertex carries in UV2.x for a variant of the shader (TREE_SHADOW_CARD).
const TREE_SHADOW_CARD := ["vec3 card_offset = (mat3(MODEL_MATRIX) * facing_local * billboard_size_cm", "vec3 card_offset = (facing_world * UV2.x * billboard_size_cm"]
static var _tree_shadow_shaders := {}

## The five town canopies are independent triangles, not paired cards. Use
## their actual enlarged far leaves in the shadow pass too. Keep the full cell
## until its nearest point is distant, with hysteresis for walking or flying.
class Crown:
	var draw: MeshInstance3D
	var full: ArrayMesh
	var far_mesh: ArrayMesh
	var bounds: AABB
	var distant := false

	func update(eye: Vector3) -> void:
		var closest := eye.clamp(bounds.position, bounds.end)
		var distance := eye.distance_squared_to(closest)
		var want_far := distance > (64.0 * 64.0 if distant else 76.0 * 76.0)
		if want_far == distant or not is_instance_valid(draw): return
		distant = want_far
		draw.mesh = far_mesh if distant else full

func _update_crowns(eye: Vector3) -> void:
	if _crowns.is_empty() or not eye.is_finite() or eye.distance_squared_to(_crown_eye) < 4.0: return
	_crown_eye = eye
	for crown in _crowns: crown.update(eye)

static func _tree_group(material: Material) -> Dictionary:
	return {"material":material, "v":PackedVector3Array(), "n":PackedVector3Array(),
		"uv":PackedVector2Array(), "uv2":PackedVector2Array(), "i":PackedInt32Array()}

static func _tree_arrays(group: Dictionary) -> Array:
	var arrays := []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = group.v; arrays[Mesh.ARRAY_NORMAL] = group.n
	arrays[Mesh.ARRAY_TEX_UV] = group.uv; arrays[Mesh.ARRAY_TEX_UV2] = group.uv2; arrays[Mesh.ARRAY_INDEX] = group.i
	return arrays

## Match depth inputs, not Resource identity. Some species use separate
## materials with the same cutout and displacement but different leaf colours.
## An unfamiliar shader, a twig override or a material pass keeps its old path.
const BRANCHES := preload("res://world/foliage/boughs/seasonal_wood.gd")
const CROWN_SHADER := "res://world/terrain/kits/grassy_fields/leaves.gdshader"
const CROWN_DEPTH := preload("res://world/performance/crown_shadow.gdshader")
const CROWN_INPUTS := [&"opacity_mask", &"billboard_size_cm", &"inflate_cm", &"billboard_scale",
	&"cutoff", &"wind_intensity", &"wind_speed", &"wind_direction", &"wind_influence",
	&"wind_directional_strength", &"review_time", &"effects_enabled", &"leaf_overlap",
	&"evergreen", &"blossom_tree"]
static var _reference_shadows := "--reference-town-shadows" in OS.get_cmdline_user_args()

static func _crown_supported(material: Material) -> bool:
	if _reference_shadows or not material is ShaderMaterial or material.next_pass != null: return false
	var value := material as ShaderMaterial
	if value.shader == null or value.shader.resource_path != CROWN_SHADER: return false
	var density: Variant = value.get_shader_parameter(&"twig_density")
	return (density == null or float(density) == 0.0) and value.get_shader_parameter(&"opacity_mask") is Texture2D

static func _same_crown(a: ShaderMaterial, b: ShaderMaterial) -> bool:
	if a == b: return true
	if not _crown_supported(a) or not _crown_supported(b) or a.shader != b.shader: return false
	for key: StringName in CROWN_INPUTS:
		if a.get_shader_parameter(key) != b.get_shader_parameter(key): return false
	return true

## Share a depth material across cells only for the duration of this town.
## The local table is dropped when assembly ends. The meshes keep the materials.
static func _crown_material(source: ShaderMaterial, cache: Dictionary) -> ShaderMaterial:
	var key := []
	for input_name: StringName in CROWN_INPUTS: key.append(source.get_shader_parameter(input_name))
	if cache.has(key): return cache[key]
	var depth := ShaderMaterial.new()
	depth.shader = CROWN_DEPTH
	for i in CROWN_INPUTS.size():
		if key[i] != null: depth.set_shader_parameter(CROWN_INPUTS[i], key[i])
	cache[key] = depth
	return depth

## A distant mesh can carry over 6,000 positions for just 160 triangles.
## Keep the original leaf number for autumn and spring. Leave the source
## untouched, and never remap a shader that reads other vertex attributes.
static func _pack_crown(arrays: Array) -> Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if indices.is_empty() or vertices.size() <= indices.size() * 2: return arrays
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	remap.fill(-1)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var t := PackedVector2Array()
	var scale := PackedVector2Array()
	var mapped := PackedInt32Array()
	mapped.resize(indices.size())
	for at in indices.size():
		var old := indices[at]
		if remap[old] < 0:
			remap[old] = v.size()
			v.append(vertices[old])
			n.append(normals[old])
			t.append(uv[old])
			scale.append(Vector2(uv2[old].x, (old >> 2) + 1))
		mapped[at] = remap[old]
	return _tree_arrays({"v":v, "n":n, "uv":t, "uv2":scale, "i":mapped})

static func _tree_mesh(arrays: Array, material: Material, distant := false, cache := {}) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if _crown_supported(material):
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _pack_crown(arrays) if distant else arrays)
		mesh.surface_set_material(0, _crown_material(material as ShaderMaterial, cache))
	else:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, tree_shadow_only(_tree_shadow_material(material)))
	return mesh

## Pair by the authored sibling name and material, never by slot number
## (some species put the trunk first). A partial cell keeps its old fallback.
static func _append_distant(group: Dictionary, mi: MeshInstance3D, local: Transform3D, sources: Dictionary) -> bool:
	var label := str(mi.name)
	if not label.ends_with("_part0"): return false
	var far_tree := mi.get_parent().get_node_or_null(label.trim_suffix("_part0") + "_far") as MeshInstance3D
	if far_tree == null or far_tree.mesh == null or far_tree.visibility_range_begin <= 0.0: return false
	var near_mat: ShaderMaterial = group.material
	var far_base: Mesh = BRANCHES.source(far_tree)
	for slot in far_base.get_surface_count():
		var mat := (far_tree.get_active_material(slot) if far_tree.mesh == far_base else far_base.surface_get_material(slot)) as ShaderMaterial
		if mat == null or mat.shader != near_mat.shader or mat.get_shader_parameter("opacity_mask") != near_mat.get_shader_parameter("opacity_mask"): continue
		if not group.has("far"): group.far = _tree_group(mat)
		if not _same_crown(group.far.material, mat): return false
		var xf := far_tree.global_transform
		_append_tree(group.far, _surface_arrays(sources, far_base, slot), local * xf, xf.basis.get_scale().x)
		return true
	return false

func _merge_tree_shadows() -> bool:
	var trees := town.get_node_or_null("TownTrees")
	if trees == null: return true
	var holder := Node3D.new(); holder.name = "MergedTreeShadows"; holder.visible = false; town.add_child(holder)
	var originals: Array[MeshInstance3D] = []
	var to_holder := holder.global_transform.affine_inverse()
	var groups := {}
	var sources := {}
	var depth_materials := {}
	for node in trees.find_children("*", "MeshInstance3D", true, false):
		if _shadow_due() and not await _yield_shadows(): return false
		if not is_instance_valid(node) or not node.is_inside_tree(): continue
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: continue
		if mi.visibility_range_begin <= 0.0:
			var xf: Transform3D = to_holder * mi.global_transform
			var tree_scale := mi.global_transform.basis.get_scale().x
			var centre := (mi.global_transform * mi.get_aabb()).get_center()
			var base: Mesh = BRANCHES.source(mi)
			for surface in base.get_surface_count():
				var material := mi.get_active_material(surface) if base == mi.mesh else base.surface_get_material(surface)
				if material == null: continue
				var key := [floori(centre.x / TREE_SHADOW_CELL), floori(centre.z / TREE_SHADOW_CELL), material.get_instance_id()]
				if not groups.has(key): groups[key] = _tree_group(material)
				var group: Dictionary = groups[key]
				_append_tree(group, _surface_arrays(sources, base, surface), xf, tree_scale)
				if _leaf_cards(material) and not BRANCHES.deciduous(mi): group.retain_cards = true
				if _leaf_cards(material) and not group.has("incomplete") and not _append_distant(group, mi, to_holder, sources):
					group.incomplete = true
		originals.append(mi)
	for key: Array in groups:
		if _shadow_due() and not await _yield_shadows(): return false
		var group: Dictionary = groups[key]
		var arrays := _tree_arrays(group)
		var mesh := _tree_mesh(arrays, group.material, false, depth_materials)
		var shadow := MeshInstance3D.new()
		shadow.name = "TreeShadow_%d_%d" % [key[0], key[1]]
		shadow.mesh = mesh
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		holder.add_child(shadow)
		if _leaf_cards(group.material) and not group.has("retain_cards"): BRANCHES.register_cards(shadow)
		if group.has("far") and not group.has("incomplete") and group.far.i.size() < group.i.size():
			var crown := Crown.new()
			crown.draw = shadow
			crown.full = mesh
			crown.bounds = holder.global_transform * mesh.get_aabb()
			crown.far_mesh = _tree_mesh(_tree_arrays(group.far), group.far.material, true, depth_materials)
			crown.far_mesh.custom_aabb = mesh.get_aabb().merge(crown.far_mesh.get_aabb()).grow(2.0)
			_crowns.append(crown)
		else:
			_queue_lods(arrays, shadow, mesh.surface_get_material(0), _leaf_cards(group.material))
	_crown_eye = Vector3.INF
	_show_batch(holder, originals)
	print("[render budget] tree shadows: %d tree meshes into %d shadow meshes, %d paired crowns" % [originals.size(), groups.size(), _crowns.size()])
	return true

static func _append_tree(into: Dictionary, arrays: Array, xf: Transform3D, tree_scale: float) -> void:
	# Release the dictionary's copy before appending. Otherwise copy-on-write
	# clones the whole prefix of each packed buffer for every additional tree.
	var v: PackedVector3Array = into.v; var n: PackedVector3Array = into.n
	var uv: PackedVector2Array = into.uv; var uv2: PackedVector2Array = into.uv2; var index: PackedInt32Array = into.i
	if _bulk_shadows:
		into.v = null; into.n = null; into.uv = null; into.uv2 = null; into.i = null
	var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: Variant = arrays[Mesh.ARRAY_NORMAL]
	var uvs: Variant = arrays[Mesh.ARRAY_TEX_UV]
	var base := v.size()
	v.append_array(xf * source)
	if normals is PackedVector3Array and xf.basis.is_conformal():
		n.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * (normals as PackedVector3Array))
	else:
		for k in source.size():
			n.append((xf.basis * (normals as PackedVector3Array)[k]).normalized() if normals is PackedVector3Array else Vector3.UP)
	if uvs is PackedVector2Array: uv.append_array(uvs)
	else: uv.resize(base + source.size())
	var sizes := PackedVector2Array()
	sizes.resize(source.size())
	sizes.fill(Vector2(tree_scale, 0.0))
	uv2.append_array(sizes)
	var indices: Variant = arrays[Mesh.ARRAY_INDEX]
	if indices is PackedInt32Array and (indices as PackedInt32Array).size() > 0:
		if _bulk_shadows and base == 0: index.append_array(indices)
		else:
			for k: int in (indices as PackedInt32Array): index.append(base + k)
	else:
		for k in source.size(): index.append(base + k)
	into.v = v; into.n = n; into.uv = uv; into.uv2 = uv2; into.i = index

## Leaves need the per-vertex tree scale; any other material (trunks) casts as it is.
## Shadow-only leaf fragment (Anon 2026-11-30: 26 fps at the plaza, ~25 ms GPU in these meshes): the
## merged trees only ever draw into shadow maps, where the leaf's colour, season tint, snow and
## lighting are thrown away; only its cut-out matters. Same cut-out tests as leaves.gdshader.
const TREE_SHADOW_FRAGMENT := """void fragment() {
	float mask = texture(opacity_mask, UV).r;
	vec2 tdx = dFdx(twig_uv);
	vec2 tdy = dFdy(twig_uv);
	if (leaf_kept < 0.5 && twig_card < 0.5) { discard; }
	bool leaf = leaf_kept > 0.5 && mask >= cutoff;
	if (leaf && leaf_amount < 0.999) leaf = vegetation_leaf_patch(UV, card_vary + 0.5) < leaf_amount;
	if (!leaf) {
		if (twig_card < 0.5) { discard; }
		if (vegetation_twig(twig_uv, tdx, tdy, twig_card - 1.0, 0.25).a < 0.5) { discard; }
	}
}
"""
static var _shadow_only_shaders := {}

## The material with its fragment cut to TREE_SHADOW_FRAGMENT, or the material itself when its shader
## has no fragment() to replace (then nothing changes).
static func tree_shadow_only(material: Material) -> Material:
	var shader_material := material as ShaderMaterial
	if shader_material == null or shader_material.shader == null: return material
	var original: Shader = shader_material.shader
	if not _shadow_only_shaders.has(original):
		var code := original.code
		var at := code.find("void fragment()")
		if at < 0 or not code.contains("opacity_mask") or not code.contains("vegetation_twig("): return material
		var depth := 0; var end := -1; var opened := false
		for i in range(at, code.length()):
			if code[i] == "{": depth += 1; opened = true
			elif code[i] == "}":
				depth -= 1
				if opened and depth == 0: end = i + 1; break
		if end < 0: return material
		var variant := Shader.new()
		variant.code = code.substr(0, at) + TREE_SHADOW_FRAGMENT + code.substr(end)
		_shadow_only_shaders[original] = variant
	var copy := shader_material.duplicate() as ShaderMaterial
	copy.shader = _shadow_only_shaders[original]
	return copy

static func _tree_shadow_material(material: Material) -> Material:
	var shader_material := material as ShaderMaterial
	if shader_material == null or shader_material.shader == null or not shader_material.shader.code.contains(TREE_SHADOW_CARD[0]):
		return material
	var original: Shader = shader_material.shader
	if not _tree_shadow_shaders.has(original):
		var variant := Shader.new()
		variant.code = original.code.replace(TREE_SHADOW_CARD[0], TREE_SHADOW_CARD[1])
		_tree_shadow_shaders[original] = variant
	var copy := shader_material.duplicate() as ShaderMaterial
	copy.shader = _tree_shadow_shaders[original]
	return copy

func _queue_lods(arrays: Array, shadow: MeshInstance3D, material: Material, cards := false, compact := false) -> int:
	var result: Array[Dictionary] = []
	# Workers own data only. No scene nodes/materials or deferred swap callbacks
	# can survive scene removal or run after the RenderingServer is destroyed.
	var work := _add_card_lods.bind(arrays, result) if cards else _add_lods.bind(arrays, result)
	var buffers := {}
	if compact:
		var double := (material as BaseMaterial3D).cull_mode == BaseMaterial3D.CULL_DISABLED
		work = _add_opaque_lods.bind(arrays, result, buffers, double, not _reference_shadows)
	elif not _reference_shadows and _shadow_holder != null and shadow.get_parent() == _shadow_holder \
			and material is BaseMaterial3D and material.next_pass == null and not cards \
			and arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array and arrays[Mesh.ARRAY_TEX_UV2] == null:
		work = _add_cutout_lods.bind(arrays, result, buffers)
	var task: int = WorkerThreadPool.add_task(work, false, "Shadow cell LODs")
	_lod_tasks[task] = {"arrays":arrays, "buffers":buffers, "result":result, "shadow":weakref(shadow), "material":material, "cards":cards}
	return task

func _poll_lods(deadline := 0) -> void:
	if _lod_tasks.is_empty(): return
	for task: int in _lod_tasks.keys():
		if not WorkerThreadPool.is_task_completed(task):
			continue
		WorkerThreadPool.wait_for_task_completion(task)
		var job: Dictionary = _lod_tasks[task]
		var target: WeakRef = job.shadow
		var shadow: MeshInstance3D = target.get_ref() as MeshInstance3D
		var result: Array[Dictionary] = job.result
		if shadow != null and not job.buffers.is_empty():
			_upload_shadow(shadow, job.buffers, job.material, true)
		elif shadow != null and not result.is_empty():
			_swap_lods(shadow, job.arrays, result[0], job.material, not job.get("cards", false))
		_lod_tasks.erase(task)
		if deadline and Time.get_ticks_usec() >= deadline: return

func _exit_tree() -> void:
	# Runtime stays asynchronous: only teardown waits for unfinished work. Drop
	# completed results here rather than scheduling swaps onto exiting nodes.
	for task: int in _lod_tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_lod_tasks.clear()
	for task: int in _mesh_tasks:
		preload("res://world/perf/patient_wait.gd").job(task)
		LOD_LIBRARY.release(_mesh_tasks[task])
	_mesh_tasks.clear()
	_library.clear()

	_scan_nodes.clear()
	_scan_meshes.clear()
	_scan_users.clear()
	_lod_meshes.clear()
	_surface_records.clear()
	STREAM.clear(true)

func _request_visible_lods(late := false) -> void:
	# No views on the dummy driver. Its mesh storage cannot reliably
	# service background LOD generation while other rigs stream in.
	if DisplayServer.get_name()=="headless":return
	_lod_requested = true
	_late_request = _late_request or late

## The live town takes one bounded slice per frame. A late scan waits for the
## first to finish. Offline render tools can explicitly submit the whole queue.
func _queue_visible_lods(deadline := 0) -> void:
	if not is_instance_valid(town): return
	if _scan_started == 0:
		if not _mesh_tasks.is_empty() or not _library.ready(deadline == 0): return
		_lod_requested = false
		_scan_started = Time.get_ticks_usec()
		_scan_nodes = town.find_children("*", "GeometryInstance3D", true, false)
		_scan_seen = 0
		_scan_queued = 0
		_scan_triangles = 0
	while not _scan_nodes.is_empty():
		if deadline and Time.get_ticks_usec() >= deadline: return
		var node: Variant = _scan_nodes.pop_back()
		if not is_instance_valid(node): continue
		# Merged shadow cells have a dedicated worker. Rebuilding their results
		# with ordinary visible-mesh LODs also destroys the leaf card grouping.
		if node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: continue
		var source := _lod_source(node)
		if source == null: continue
		var id := source.get_instance_id()
		if _lod_meshes.has(id) and _lod_meshes[id] == null: continue
		if not _scan_users.has(id):
			_scan_users[id] = []
			_scan_meshes.append(source)
			_scan_seen += 1
		(_scan_users[id] as Array).append(weakref(node))
	while not _scan_meshes.is_empty():
		if deadline and (_mesh_tasks.size() >= LOD_IN_FLIGHT or Time.get_ticks_usec() >= deadline): return
		var mesh: ArrayMesh = _scan_meshes.pop_back()
		var id := mesh.get_instance_id()
		var users: Array = _scan_users[id]
		_scan_users.erase(id)
		if _lod_meshes.has(id):
			_use_lod_mesh(mesh, _lod_meshes[id], users)
			continue
		_lod_meshes[id] = null
		_submit_mesh(mesh, users)
	# Some homes finish between scans. Keep their CPU inputs until the
	# second one so a saved layout is always checked against actual arrays.
	if (_late_request and not _lod_requested) or statistics.lod_surveys > 0 or _library.empty(): STREAM.clear()
	statistics.lod_surveys += 1
	print("[render budget] visible LODs: %d meshes (%d triangles) queued, %d candidates over %d ms, cumulative loaded=%d unchanged=%d misses=%d invalid=%d reads=%d" % [
		_scan_queued, _scan_triangles, _scan_seen, (Time.get_ticks_usec() - _scan_started) / 1000,
		statistics.lod_loaded, statistics.lod_unchanged, statistics.lod_misses, statistics.lod_invalid, statistics.lod_reads])
	if _surface_reader!=null:
		_first_survey=false
		_surface_records.clear()
	_scan_started = 0

func _submit_mesh(mesh: ArrayMesh, users: Array, retry := false) -> void:
	if mesh.get_blend_shape_count() != 0: return
	# ArrayMesh keeps counts on the CPU. Most town pieces are tiny, so reject
	# them before reading vertex/index buffers back from the GPU.
	var triangles := 0
	for s in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES: return
		var indices := mesh.surface_get_array_index_len(s)
		triangles += (indices if indices > 0 else mesh.surface_get_array_len(s)) / 3
	if triangles < VISIBLE_LOD_MIN_TRIANGLES: return
	var inputs := STREAM.take_inputs(mesh)
	var key := "" if retry else _library.find(town, mesh, users, inputs)
	if key == LOD_LIBRARY.UNCHANGED:
		statistics.lod_unchanged += 1
		return
	# Bake the extra close-up detail once. Use the largest copy of a shared
	# mesh so a tiny instance cannot force full detail on every other user.
	var scale := 0.0
	for ref: WeakRef in users:
		var draw := ref.get_ref() as GeometryInstance3D
		if not is_instance_valid(draw) or not draw.is_inside_tree(): continue
		var axes := draw.global_basis.get_scale().abs()
		scale = maxf(scale, axes[axes.max_axis_index()])
	# Low and Very Low allow 4 and 12 pixels, versus 2 on Medium. The
	# threshold still chooses distant detail as usual, including live changes.
	var viewport := get_viewport()
	var pixels := viewport.mesh_lod_threshold if viewport != null else 2.0
	var factor := clampf(pixels * 0.5, 1.0, 6.0)
	var edge := STREET_LOD_EDGE_M * factor / scale if scale > 0.0 else 0.0
	if key != "" and _library.enqueue(key, mesh, edge, users, _mesh_tasks):
		if not inputs.is_empty(): statistics.lod_assemblies += 1
		return
	statistics.lod_misses += 1
	var committed := STREAM.committed(inputs)
	var surfaces := []
	var flags := PackedInt32Array()
	for s in mesh.get_surface_count():
		var arrays: Array = committed if s == 0 else []
		if arrays.is_empty():
			if _surface_reader != null and mesh.get_script() == null:
				arrays = _visible_input(mesh, s)
			else:
				statistics.lod_reads += 1
				if _authored(RenderingServer.mesh_get_surface(mesh.get_rid(), s)): return
				arrays = mesh.surface_get_arrays(s)
		if arrays.size() < Mesh.ARRAY_MAX: return # No vertex data with the dummy renderer.
		if not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array: return
		surfaces.append(arrays)
		flags.append(mesh.surface_get_format(s) & SURFACE_FLAGS)
	var result: Array[Dictionary] = []
	var task: int = WorkerThreadPool.add_task(_surface_lods.bind(surfaces, result, flags, edge), false, "Town mesh LODs")
	_mesh_tasks[task] = {"source":mesh, "surfaces":surfaces, "flags":flags, "result":result, "users":users}
	_scan_queued += 1
	_scan_triangles += triangles
	statistics.lod_queued += 1

static func _lod_source(node: Node) -> ArrayMesh:
	if node is MeshInstance3D and (node as MeshInstance3D).skin == null: return (node as MeshInstance3D).mesh as ArrayMesh
	if node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null: return (node as MultiMeshInstance3D).multimesh.mesh as ArrayMesh
	return null

## Worker thread: per-surface LOD indices only; the main thread builds the mesh.
static func _surface_lods(surfaces: Array, result: Array[Dictionary], flags: PackedInt32Array, edge: float) -> void:
	var lods := {}
	for s in surfaces.size():
		var importer := ImporterMesh.new()
		var arrays: Array = surfaces[s]
		if arrays[Mesh.ARRAY_INDEX] == null:
			var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			var indices := PackedInt32Array(); indices.resize(count)
			for i in count: indices[i] = i
			arrays = arrays.duplicate(); arrays[Mesh.ARRAY_INDEX] = indices; surfaces[s] = arrays
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, _lod_input(arrays), [], {}, null, "", flags[s])
		if importer.get_surface_count() != 1: return
		importer.generate_lods(60.0, 25.0, [])
		var levels := {}
		for i in importer.get_surface_lod_count(0):
			# A simple clamp would collapse several levels into one abrupt switch.
			# Keep them ordered, then meet the original curve at twice the floor.
			var size := importer.get_surface_lod_size(0, i)
			levels[maxf(size, edge + size * 0.5)] = importer.get_surface_lod_indices(0, i)
		# What the importer calls a few centimetres can be a missing door.
		if not levels.is_empty(): lods[s] = TRUE_LEVELS.honest(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX], levels)
	if not lods.is_empty(): result.append(lods)

func _poll_mesh_lods(deadline := 0) -> void:
	if _mesh_tasks.is_empty(): return
	for task: int in _mesh_tasks.keys():
		if not WorkerThreadPool.is_task_completed(task): continue
		WorkerThreadPool.wait_for_task_completion(task)
		var job: Dictionary = _mesh_tasks[task]
		_mesh_tasks.erase(task)
		LOD_LIBRARY.release(job)
		if not is_instance_valid(town): continue
		if job.has("packet"):
			for binding: LOD_LIBRARY.Binding in job.bindings:
				var loaded: ArrayMesh = job.packet.install(binding)
				if loaded == null:
					statistics.lod_invalid += 1
					print("[render budget] LOD fallback ", str(job.packet_id).left(12), " ", job.packet.reason)
					_submit_mesh(binding.source, binding.users, true)
				else:
					statistics.lod_loaded += 1
					_install_lod_mesh(binding.source, loaded, binding.users)
			if deadline and Time.get_ticks_usec() >= deadline: return
			continue
		var source: ArrayMesh = job.source
		var result: Array[Dictionary] = job.result
		if result.is_empty(): continue
		if source.get_surface_count() != job.surfaces.size(): continue
		var mesh := ArrayMesh.new()
		mesh.resource_name = source.resource_name
		for s in (job.surfaces as Array).size():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, job.surfaces[s], [], result[0].get(s, {}), job.flags[s])
			if mesh.get_surface_count() != s + 1: break
			mesh.surface_set_material(s, source.surface_get_material(s))
			mesh.surface_set_name(s, source.surface_get_name(s))
		# Never swap a live model for a partial or empty replacement.
		if mesh.get_surface_count() != source.get_surface_count():
			if deadline and Time.get_ticks_usec() >= deadline: return
			continue
		mesh.custom_aabb = source.custom_aabb
		_install_lod_mesh(source, mesh, job.users)
		if deadline and Time.get_ticks_usec() >= deadline: return

func _install_lod_mesh(source: ArrayMesh, mesh: ArrayMesh, users: Array) -> void:
	_lod_meshes[source.get_instance_id()] = mesh
	_lod_meshes[mesh.get_instance_id()] = null
	_use_lod_mesh(source, mesh, users)
	statistics.lod_applied += 1

static func _use_lod_mesh(source: ArrayMesh, mesh: ArrayMesh, users: Array) -> void:
	for ref: WeakRef in users:
		var node: Object = ref.get_ref()
		if node is MeshInstance3D and (node as MeshInstance3D).mesh == source: (node as MeshInstance3D).mesh = mesh
		elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null and (node as MultiMeshInstance3D).multimesh.mesh == source:
			(node as MultiMeshInstance3D).multimesh.mesh = mesh

## Leaf card material (leaves.gdshader): each card is a quad around one point that the shader
## spreads out facing the camera, so mesh simplification would collapse every card.
static func _leaf_cards(material: Material) -> bool:
	var shader_material := material as ShaderMaterial
	return shader_material != null and shader_material.shader != null and shader_material.shader.code.contains("billboard_size_cm")

## Worker thread: LODs for a leaf card mesh by keeping every 2nd, then every 4th card (a card is
## a triangle pair sharing two corners). Keys are the LOD edge lengths in metres: about 35 m and
## 105 m away at one pixel of error (High). A mesh not made of pairs gets no LODs.
static func _add_card_lods(arrays: Array, result: Array[Dictionary]) -> void:
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var cards := indices.size() / 6
	if cards < 32 or indices.size() % 6 != 0: return
	for c in mini(cards, 64):
		var shared := 0
		for k in 3:
			var corner := indices[c * 6 + 3 + k]
			if corner == indices[c * 6] or corner == indices[c * 6 + 1] or corner == indices[c * 6 + 2]: shared += 1
		if shared < 2: return
	var lods := {}
	for level: Array in [[2, 0.05], [4, 0.15]]:
		var step: int = level[0]
		var kept := PackedInt32Array()
		for c in cards:
			if ((c * 2654435761) >> 13) % step != 0: continue
			for k in 6: kept.append(indices[c * 6 + k])
		lods[level[1]] = kept
	result.append(lods)

## Worker thread: only its result is shared; main reads it after joining the task.
static func _add_lods(arrays: Array, result: Array[Dictionary]) -> void:
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, _lod_input(arrays))
	# Shadow casters only need the silhouette: no normal splits (25 degrees kept every hard edge
	# as a border the simplifier could not cross, 2026-12-05 LOD pass).
	importer.generate_lods(180.0, 180.0, [])
	var lods := {}
	for i in importer.get_surface_lod_count(0):
		lods[importer.get_surface_lod_size(0, i)] = importer.get_surface_lod_indices(0, i)
	result.append(lods)

## ImporterMesh's missing-normal fallback allocates by index count, but then
## reads normals by vertex index. Cut/merged surfaces can retain unused vertices
## (house F windows: 7866 vertices, 468 indices), so that fallback reads past its
## buffer. Supply actual indexed, area-weighted normals on a worker-only copy.
## Keep original positions, indices and UVs exactly: LOD indices still address
## the original full-resolution shadow mesh and visible meshes are never changed.
static func _lod_input(arrays: Array) -> Array:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var existing: Variant = arrays[Mesh.ARRAY_NORMAL]
	if existing is PackedVector3Array and existing.size() == vertices.size():
		return arrays
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normals: PackedVector3Array = PackedVector3Array()
	normals.resize(vertices.size())
	for offset: int in range(0, indices.size(), 3):
		var a: int = indices[offset]
		var b: int = indices[offset + 1]
		var c: int = indices[offset + 2]
		var normal: Vector3 = (vertices[a] - vertices[c]).cross(vertices[a] - vertices[b])
		normals[a] += normal
		normals[b] += normal
		normals[c] += normal
	for index: int in normals.size():
		normals[index] = normals[index].normalized()
	var prepared: Array = arrays.duplicate()
	prepared[Mesh.ARRAY_NORMAL] = normals
	return prepared

## Shared choice for the ordinary swap and the opaque worker. No changes to
## the selected base level, distance keys or upper bound on retained detail.
static func _shadow_levels(arrays: Array, lods: Dictionary, shift := true) -> Dictionary:
	# A shadow needs only the caster's silhouette (dev 2026-10-23 triangle pass): start from the
	# first generated LOD at or below SHADOW_DETAIL of the full triangles and keep the coarser
	# ones for distance. A cell whose LODs never get that low keeps its full mesh.
	var full: int = (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
	var sizes: Array = lods.keys()
	sizes.sort_custom(func(a, b) -> bool: return (lods[a] as PackedInt32Array).size() > (lods[b] as PackedInt32Array).size())
	# 2026-12-05 LOD pass: 50 town cells never got to SHADOW_DETAIL (their coarsest LOD stops at
	# 25-35 %) and kept their full mesh; such a cell now starts at its coarsest LOD when that is at
	# most SHADOW_DETAIL_FALLBACK. Leaf card shadows (thinned cards) always start full.
	var start_at := full * SHADOW_DETAIL
	if shift and not sizes.is_empty() and (lods[sizes[-1]] as PackedInt32Array).size() > start_at \
			and (lods[sizes[-1]] as PackedInt32Array).size() <= full * SHADOW_DETAIL_FALLBACK:
		start_at = (lods[sizes[-1]] as PackedInt32Array).size()
	for size in sizes:
		var indices: PackedInt32Array = lods[size]
		if not shift or indices.size() > start_at: continue
		arrays = arrays.duplicate()
		arrays[Mesh.ARRAY_INDEX] = indices
		var coarser := {}
		for other in lods:
			if (lods[other] as PackedInt32Array).size() < indices.size(): coarser[other] = lods[other]
		lods = coarser
		break
	return {"arrays":arrays, "lods":lods}

## Use the ordinary simplifier and level choice before packing. Neither
## cutout UVs nor opaque positions are altered for simplification.
static func _add_cutout_lods(arrays: Array, result: Array[Dictionary], buffers: Dictionary) -> void:
	_add_lods(arrays, result)
	var level := _shadow_levels(arrays, result[0])
	buffers.merge(preload("res://world/performance/opaque_shadow.gd").compact_cutout(level.arrays, level.lods))

static func _add_opaque_lods(arrays: Array, result: Array[Dictionary], buffers: Dictionary, double: bool, weld := false) -> void:
	_add_lods(arrays, result)
	if not weld and result[0].is_empty(): return
	var level := _shadow_levels(arrays, result[0])
	var count := (level.arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
	if not weld and count == (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size(): return
	var may_simplify: bool = level.lods.is_empty() and count >= 3 * VISIBLE_LOD_MIN_TRIANGLES
	buffers.merge(preload("res://world/performance/opaque_shadow.gd").compact(
		level.arrays, level.lods, double, may_simplify, weld))

static func _upload_shadow(shadow: MeshInstance3D, level: Dictionary, material: Material, compact: bool) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, level.arrays, [], level.lods)
	mesh.surface_set_material(0, material)
	# Culling and LOD distances still use the original cell, including the
	# extrema whose last triangle might have disappeared during simplification.
	if compact: mesh.custom_aabb = shadow.mesh.get_aabb()
	shadow.mesh = mesh

static func _swap_lods(shadow: MeshInstance3D, arrays: Array, lods: Dictionary, material: Material, shift := true) -> void:
	if not is_instance_valid(shadow) or lods.is_empty(): return
	var level := _shadow_levels(arrays, lods, shift)
	_upload_shadow(shadow, level, material, false)
	var full := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
	if (level.arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() == full:
		var smallest := full
		for indices: PackedInt32Array in lods.values(): smallest = mini(smallest, indices.size())
		print("[render budget] shadow LOD: %s keeps full detail (%d triangles, smallest LOD %d)" % [shadow.name, full / 3, smallest / 3])


## Per surface of a static, unskinned, casting, visible mesh: null for a plain opaque surface, the
## material for an alpha-cut one (its shadow needs the texture). Empty when the mesh keeps its own
## shadow: doors swing, trees sway, and a draw distance shorter than any shadow distance (the
## quality presets go up to 200 m) would leave a shadow with nothing casting it.
func _merge_kinds(mi: MeshInstance3D) -> Array:
	if mi.mesh == null or mi.skin != null or not mi.is_visible_in_tree(): return []
	if not (mi.cast_shadow in [GeometryInstance3D.SHADOW_CASTING_SETTING_ON, GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED]): return []
	if mi.visibility_range_end > 0.0 and mi.visibility_range_end < 210.0: return []
	if mi.visibility_range_begin > 0.0: return []
	if str(mi.name) == OWN_SHADOW: return []
	var at: Node = mi.get_parent()
	# The casement batch leans in the vertex shader and changes when a leaf
	# opens. Baking its unshifted frames would leave a closed shadow behind.
	if mi.name == &"MergedFrames" and mi.has_meta(&"shut") and at != null and at.name == &"Casements": return []
	if mi.name == &"Frame" and at is AnimatableBody3D:
		var latch := at.get_parent()
		if latch != null and latch.is_in_group(&"cottage_casements"): return []
	while at != null and at != town:
		if at is CharacterBody3D or str(at.name).contains("Door") or str(at.name) == "TownTrees": return []
		# Merged shadows stand still: the floating Cloudominium keeps its own (cloud_drift.gd).
		if at.has_meta("floating"): return []
		var script: Script = at.get_script()
		if script != null and script.resource_path.contains("door"): return []
		at = at.get_parent()
	var out := []
	for s in mi.mesh.get_surface_count():
		if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES: return []
		var material := mi.get_active_material(s)
		match _shadow_kind(material):
			0: out.append(KEEP_OWN)
			1: out.append(null)
			2: out.append(material)
	# Nothing mergeable: the mesh keeps its own shadow as before.
	if out.all(func(k: Variant) -> bool: return typeof(k) == TYPE_INT): return []
	return out

## 1: its shadow is just its geometry. 2: alpha-cut, the shadow needs the material and UVs.
## 0: can't be merged (blended transparency, billboards, moving vertices).
static func _shadow_kind(material: Material) -> int:
	if material == null: return 1
	if material is BaseMaterial3D:
		var base := material as BaseMaterial3D
		if base.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED: return 0
		match base.transparency:
			BaseMaterial3D.TRANSPARENCY_DISABLED: return 1
			BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
				# Many imported props are marked alpha-cut with a texture that has no alpha at all.
				return 2 if base.albedo_color.a < 0.999 or _has_alpha(base.albedo_texture) else 1
		return 0
	if material is ShaderMaterial:
		var shader := (material as ShaderMaterial).shader
		if shader == null: return 1
		var code := shader.code
		if code.contains("void vertex") and code.contains("TIME"): return 0
		# The cel shader variants say what they do in their defines (addons/cel-shader).
		if code.contains("#define USE_ALPHA"):
			if code.contains("#define USE_ALPHA 1"): return 0
			if not code.contains("#define USE_ALPHA_CUTOFF 1"): return 1
			var shader_material := material as ShaderMaterial
			var tint: Variant = shader_material.get_shader_parameter("color")
			var texture: Variant = shader_material.get_shader_parameter("base_texture")
			if tint is Color and (tint as Color).a < 0.999: return 2
			return 2 if texture == null or _has_alpha(texture as Texture2D) else 1
		if code.contains("ALPHA") or code.contains("discard"): return 0
		return 1
	return 0

## Whether a texture has any transparent texel (cached per texture). Unknown counts as yes.
static var _texture_alpha := {}
static func _has_alpha(texture: Texture2D) -> bool:
	if texture == null: return false
	var id := texture.get_instance_id()
	if _texture_alpha.has(id): return _texture_alpha[id]
	var result := true
	var image := texture.get_image()
	if image != null:
		match image.get_format():
			Image.FORMAT_DXT1, Image.FORMAT_ETC, Image.FORMAT_ETC2_RGB8, Image.FORMAT_BPTC_RGBF, Image.FORMAT_BPTC_RGBFU, \
			Image.FORMAT_RGB8, Image.FORMAT_L8, Image.FORMAT_RGTC_R, Image.FORMAT_RGTC_RG:
				result = false
			_:
				var copy := image
				if copy.is_compressed():
					copy = image.duplicate(); copy.decompress()
				result = copy.is_compressed() or copy.detect_alpha() != Image.ALPHA_NONE
	_texture_alpha[id] = result
	return result

## Positions (and UVs for alpha-cut groups) and indices of one surface of `mi`, in world space.
static func _surface_arrays(sources: Dictionary, mesh: Mesh, surface: int) -> Array:
	if not sources.has(mesh): sources[mesh] = {}
	var slots: Dictionary = sources[mesh]
	if not slots.has(surface): slots[surface] = mesh.surface_get_arrays(surface)
	return slots[surface]

static func _append(cell: Dictionary, arrays: Array, with_uv: bool, xform: Transform3D) -> void:
	var vertices: PackedVector3Array = cell.vertices
	var uvs: PackedVector2Array = cell.uvs
	var indices: PackedInt32Array = cell.indices
	# The locals own the growing buffers until this synchronous append finishes.
	if _bulk_shadows:
		cell.vertices = null; cell.uvs = null; cell.indices = null
	var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var base := vertices.size()
	vertices.append_array(xform * source)
	if with_uv:
		var source_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		if source_uv.size() == source.size(): uvs.append_array(source_uv)
		else:
			for i in source.size(): uvs.append(Vector2.ZERO)
	if arrays[Mesh.ARRAY_INDEX] != null and (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
		if _bulk_shadows and base == 0: indices.append_array(arrays[Mesh.ARRAY_INDEX])
		else:
			for i in (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array): indices.append(base + i)
	else:
		for i in source.size(): indices.append(base + i)
	cell.vertices = vertices
	cell.uvs = uvs
	cell.indices = indices

static func _world_size(gi: GeometryInstance3D) -> float:
	var local := AABB()
	var scale := gi.global_basis.get_scale()
	if gi is MultiMeshInstance3D:
		var mm := (gi as MultiMeshInstance3D).multimesh
		if mm == null or mm.mesh == null or mm.instance_count == 0: return INF
		local = mm.mesh.get_aabb()
		scale *= mm.get_instance_transform(0).basis.get_scale()
	elif gi is MeshInstance3D:
		if (gi as MeshInstance3D).mesh == null: return INF
		local = (gi as MeshInstance3D).mesh.get_aabb()
	else:
		return INF
	var size := local.size * scale
	return maxf(size.x, maxf(size.y, size.z))

const FLOWERBED := "res://world/props/horseville/flowerbed.scn"
## Flowerbed boxes (soil and four boards per bed, 19 beds: 95 draws of 12-triangle boxes) become
## one mesh per material for the whole town. Only boxes the trim above left without a shadow
## merge; a board on a slope that still casts keeps its own node for the shadow merge.
func _merge_flowerbeds() -> void:
	var props := town.get_node_or_null("OutdoorProps")
	if props == null: return
	var groups := {}  # [material, layers] -> merged arrays
	var sources := {}  # BoxMesh -> its CPU arrays (append_from would read each back from the GPU)
	var to_town := town.global_transform.affine_inverse()
	for bed in props.get_children():
		if bed.scene_file_path != FLOWERBED: continue
		for child in bed.get_children():
			var box := child as MeshInstance3D
			if box == null or not (box.mesh is BoxMesh) or not box.is_visible_in_tree() or box.material_overlay != null: continue
			if box.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or box.visibility_range_end > 0.0: continue
			var key := [box.material_override, box.layers]
			if not groups.has(key):
				groups[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "t": PackedFloat32Array(), "uv": PackedVector2Array(), "i": PackedInt32Array()}
			if not sources.has(box.mesh): sources[box.mesh] = (box.mesh as BoxMesh).get_mesh_arrays()
			_append_arrays(groups[key], sources[box.mesh], to_town * box.global_transform)
			box.visible = false
			statistics.flowerbed_boxes += 1
	for key: Array in groups:
		var part: Dictionary = groups[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = part.v; arrays[Mesh.ARRAY_NORMAL] = part.n; arrays[Mesh.ARRAY_TANGENT] = part.t
		arrays[Mesh.ARRAY_TEX_UV] = part.uv; arrays[Mesh.ARRAY_INDEX] = part.i
		var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var merged := MeshInstance3D.new(); merged.name = "MergedFlowerbeds%d" % town.get_child_count()
		merged.mesh = mesh
		merged.material_override = key[0]; merged.layers = key[1]
		merged.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		town.add_child(merged)

## A primitive's arrays moved by `xf` onto `into` ({v, n, t, uv, i}), normals and tangents turned.
static func _append_arrays(into: Dictionary, src: Array, xf: Transform3D) -> void:
	var v: PackedVector3Array = into.v; var n: PackedVector3Array = into.n; var t: PackedFloat32Array = into.t
	var uv: PackedVector2Array = into.uv; var index: PackedInt32Array = into.i
	var base := v.size()
	var normal_basis := xf.basis.inverse().transposed()
	for p: Vector3 in src[Mesh.ARRAY_VERTEX]: v.append(xf * p)
	for q: Vector3 in src[Mesh.ARRAY_NORMAL]: n.append((normal_basis * q).normalized())
	var tangents: PackedFloat32Array = src[Mesh.ARRAY_TANGENT]
	for k in range(0, tangents.size(), 4):
		var d := (xf.basis * Vector3(tangents[k], tangents[k + 1], tangents[k + 2])).normalized()
		t.append(d.x); t.append(d.y); t.append(d.z); t.append(tangents[k + 3])
	uv.append_array(src[Mesh.ARRAY_TEX_UV])
	for k: int in src[Mesh.ARRAY_INDEX]: index.append(base + k)
	into.v = v; into.n = n; into.t = t; into.uv = uv; into.i = index

const BATCH_CELL := 64.0
const BATCHED := &"render_budget_batch"
## RNL prefab folders (world/props/rnl/<folder>/prefab.scn) that are plain repeated scenery.
const BATCH_KINDS := ["haybale", "hay_pile", "haypile", "banner", "barrel", "crate", "soda_case", "applesack_pile", "plantpot", "boulder"]
## dev 2026-10-20 perf pass: these repeat too (38 street lamps, 11 apple buckets, 7 picnic tables,
## 8 benches, 4 farm sheds; ~30 instance draws of 2-3 surfaces each saved town-wide). A lamp's
## light is a sibling node and the seats are measured by hand (seating.gd MANUAL), so neither
## reads these meshes. Empty this list to roll back.
const BATCH_KINDS_MORE := ["lamppost", "applebucket", "picnictable", "lyrasbench", "appleacres_shed"]
const DAISY := "res://world/props/horseville/daisy.scn"
## Repeated RNL props (hay bales, hay piles, banners, crates, barrels…, ~200 nodes, a draw per
## surface each) become one MultiMesh per mesh and BATCH_CELL cell with the same mesh, shadow,
## layer and fade settings. Each batch's draw distance grows by its reach (a batch fades by its
## centre), so no prop goes sooner than before. Nodes, colliders and labels stay; only each
## prop's own mesh drawing is switched off. Runs after the shadow merge so its casting holds.
func _batch_props() -> void:
	var meshes: Array[Node] = []
	# The flowerbeds' daisies repeat too (57 single draws, 2026-10-23 GPU pass).
	for part: String in ["RNLScenery", "OutdoorProps"]:
		var scenery := town.get_node_or_null(part)
		if scenery != null: meshes.append_array(scenery.find_children("*", "MeshInstance3D", true, false))
	if meshes.is_empty(): return
	var groups := {}
	for node in meshes:
		var mi := node as MeshInstance3D
		if SCENERY.detail_ranges: SCENERY.prop_range(mi, town)
		if not _batchable(mi): continue
		var centre := (mi.global_transform * mi.get_aabb()).get_center()
		var key := [mi.mesh, mi.cast_shadow, mi.layers, mi.gi_mode, mi.lod_bias, mi.visibility_range_end,
			mi.visibility_range_end_margin, mi.visibility_range_fade_mode, floori(centre.x / BATCH_CELL), floori(centre.z / BATCH_CELL)]
		if not groups.has(key): groups[key] = []
		(groups[key] as Array).append(mi)
	var holder := Node3D.new(); holder.name = "BatchedProps"; town.add_child(holder)
	var to_holder := holder.global_transform.affine_inverse()
	for key: Array in groups:
		var list: Array = groups[key]
		if list.size() < 2: continue
		var first: MeshInstance3D = list[0]
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = first.mesh
		mm.instance_count = list.size()
		# Visibility ranges use the instance node's origin, not the MultiMesh's
		# remote geometry. Centre the node on its geometry in holder coordinates.
		var bounds := AABB()
		for i in list.size():
			var xf: Transform3D = to_holder * (list[i] as MeshInstance3D).global_transform
			var instance_bounds: AABB = xf * first.mesh.get_aabb()
			bounds = instance_bounds if i == 0 else bounds.merge(instance_bounds)
		var batch_origin := bounds.get_center()
		# One upload (MultiMesh.buffer rows, as set_instance_transform writes them): a first
		# set_instance_transform copies the new GPU buffer back to the CPU, a stall per batch.
		var data := PackedFloat32Array(); data.resize(list.size() * 12)
		for i in list.size():
			var xf: Transform3D = to_holder * (list[i] as MeshInstance3D).global_transform
			xf.origin -= batch_origin
			var b := xf.basis; var o := xf.origin; var k := i * 12
			data[k] = b.x.x; data[k + 1] = b.y.x; data[k + 2] = b.z.x; data[k + 3] = o.x
			data[k + 4] = b.x.y; data[k + 5] = b.y.y; data[k + 6] = b.z.y; data[k + 7] = o.y
			data[k + 8] = b.x.z; data[k + 9] = b.y.z; data[k + 10] = b.z.z; data[k + 11] = o.z
		mm.buffer = data
		mm.custom_aabb = AABB(bounds.position - batch_origin, bounds.size)
		var centre := holder.global_transform * batch_origin
		var reach := 0.0
		for mi: MeshInstance3D in list:
			reach = maxf(reach, (mi.global_transform * mi.get_aabb()).get_center().distance_to(centre))
		var batch := MultiMeshInstance3D.new(); batch.name = "Batch_%d" % statistics.prop_batches
		batch.position = batch_origin
		batch.multimesh = mm
		# Its shadow setting is already the trimmed one of the props it draws.
		batch.set_meta(BATCHED, true)
		batch.cast_shadow = first.cast_shadow; batch.layers = first.layers
		batch.gi_mode = first.gi_mode; batch.lod_bias = first.lod_bias
		if first.visibility_range_end > 0.0: batch.visibility_range_end = first.visibility_range_end + reach
		batch.visibility_range_end_margin = first.visibility_range_end_margin
		batch.visibility_range_fade_mode = first.visibility_range_fade_mode
		holder.add_child(batch)
		for mi: MeshInstance3D in list: mi.visible = false
		statistics.prop_batches += 1
		statistics.batched_props += list.size()
	print("[render budget] %d flowerbed boxes merged; %d repeated props drawn as %d batches" % [
		statistics.flowerbed_boxes, statistics.batched_props, statistics.prop_batches])
	_batch_background_houses()
	_merge_stone()


## Background houses (render budget 2026-12-08). Horseville Overhaul's 140 background houses each draw
## an 8-surface "Exterior" (~9.3 k triangles, 4 LODs) and a "DoorBacking0", at every distance (range
## 0-15000): about 9 draws per house, 1,900 draws and ~4 M triangles facing the town from the plaza. The
## same few house meshes repeat, so each (mesh, materials) group per BG_BATCH_CELL cell becomes one
## MultiMesh: one draw per surface per batch, the house's own transform (lean included) per
## instance, the mesh's LODs by the batch's distance. Colliders and nodes stay; only their drawing
## moves. Houses with their own material overrides batch only with identical ones.
## Rollback: BG_BATCH = false, or `--bg-batch=off`.
const BG_BATCH := true
# A single 96 m group could cross the eye and multiple shadow
# cascades. Keep LOD selection local even on the crowded side of town.
const BG_BATCH_CELL := 32.0
## A visibility range end at or past this counts as "drawn at every distance" (the draw distance).
const BG_DRAWN_EVERYWHERE := 5000.0
func _batch_background_houses() -> void:
	if not BG_BATCH or "--bg-batch=off" in OS.get_cmdline_user_args(): return
	var houses := town.get_node_or_null("BackgroundHouses")
	if houses == null: return
	var groups := {}
	for node in houses.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.skin != null or mi.material_overlay != null or not mi.is_visible_in_tree() or mi.transparency > 0.0: continue
		if mi.get_child_count() > 0: continue
		# A house with its own detail switch (Exterior 0-250 m / DistantExterior 250 m+) keeps it: a
		# batch measures its range from its centre, and both versions would draw near the switch.
		if mi.visibility_range_begin > 0.0 or (mi.visibility_range_end > 0.0 and mi.visibility_range_end < BG_DRAWN_EVERYWHERE): continue
		# The closed A–H houses carry five authored index levels. Resolve at
		# roughly two pixels on High, even in a shared cell. Leave doorways,
		# enterable homes and custom scenes on their original schedule.
		if mi.name == &"Exterior" and mi.mesh.resource_path.begins_with("res://world/interiors/horseville/scenery/house_"):
			mi.lod_bias = minf(mi.lod_bias, .51)
		var overrides := []
		for si in mi.get_surface_override_material_count(): overrides.append(mi.get_surface_override_material(si))
		var centre := (mi.global_transform * mi.get_aabb()).get_center()
		var key := [mi.mesh, mi.material_override, overrides, mi.cast_shadow, mi.layers, mi.gi_mode, mi.lod_bias,
			mi.visibility_range_begin, mi.visibility_range_end, mi.visibility_range_end_margin, mi.visibility_range_fade_mode,
			floori(centre.x / BG_BATCH_CELL), floori(centre.z / BG_BATCH_CELL)]
		if not groups.has(key): groups[key] = []
		(groups[key] as Array).append(mi)
	var holder := Node3D.new(); holder.name = "BatchedBackgroundHouses"; town.add_child(holder)
	var before: int = statistics.prop_batches
	var houses_batched := 0
	for key: Array in groups:
		var list: Array = groups[key]
		if list.size() < 2: continue
		_make_batch(list, holder)
		# Better Clouds supplies a near twin for old hull-only batches.
		# Here the batch inherits the actual shell cast, even up close.
		for house: MeshInstance3D in list:
			if house.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				house.set_meta(&"background_shadow_batched", true)
				house.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		houses_batched += list.size()
	print("[render budget] background houses: %d meshes drawn as %d batches" % [houses_batched, statistics.prop_batches - before])


## One MultiMesh for `list` (same mesh and settings) under `holder`; the props stop drawing themselves.
func _make_batch(list: Array, holder: Node3D) -> void:
	var to_holder := holder.global_transform.affine_inverse()
	var first: MeshInstance3D = list[0]
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = first.mesh
	mm.instance_count = list.size()
	var bounds := AABB()
	for i in list.size():
		var xf: Transform3D = to_holder * (list[i] as MeshInstance3D).global_transform
		var instance_bounds: AABB = xf * first.mesh.get_aabb()
		bounds = instance_bounds if i == 0 else bounds.merge(instance_bounds)
	var batch_origin := bounds.get_center()
	var data := PackedFloat32Array(); data.resize(list.size() * 12)
	for i in list.size():
		var xf: Transform3D = to_holder * (list[i] as MeshInstance3D).global_transform
		xf.origin -= batch_origin
		var b := xf.basis; var o := xf.origin; var k := i * 12
		data[k] = b.x.x; data[k + 1] = b.y.x; data[k + 2] = b.z.x; data[k + 3] = o.x
		data[k + 4] = b.x.y; data[k + 5] = b.y.y; data[k + 6] = b.z.y; data[k + 7] = o.y
		data[k + 8] = b.x.z; data[k + 9] = b.y.z; data[k + 10] = b.z.z; data[k + 11] = o.z
	mm.buffer = data
	mm.custom_aabb = AABB(bounds.position - batch_origin, bounds.size)
	var centre := holder.global_transform * batch_origin
	var reach := 0.0
	for mi: MeshInstance3D in list:
		reach = maxf(reach, (mi.global_transform * mi.get_aabb()).get_center().distance_to(centre))
	var batch := MultiMeshInstance3D.new(); batch.name = "Batch_%d" % statistics.prop_batches
	batch.position = batch_origin
	batch.multimesh = mm
	batch.set_meta(BATCHED, true)
	batch.cast_shadow = first.cast_shadow; batch.layers = first.layers
	batch.gi_mode = first.gi_mode; batch.lod_bias = first.lod_bias
	batch.material_override = first.material_override
	if first.visibility_range_end > 0.0: batch.visibility_range_end = first.visibility_range_end + reach
	if first.visibility_range_begin > 0.0: batch.visibility_range_begin = maxf(0.0, first.visibility_range_begin - reach)
	batch.visibility_range_end_margin = first.visibility_range_end_margin
	batch.visibility_range_fade_mode = first.visibility_range_fade_mode
	holder.add_child(batch)
	if first.get_surface_override_material_count() > 0 and (first.get_surface_override_material(0) != null or first.get_surface_override_material_count() > 1):
		# MultiMeshInstance3D has no surface overrides: give the batch a mesh copy carrying them.
		var copy: ArrayMesh = first.mesh.duplicate()
		for si in mini(first.get_surface_override_material_count(), copy.get_surface_count()):
			var m: Material = first.get_surface_override_material(si)
			if m != null: copy.surface_set_material(si, m)
		mm.mesh = copy
	for mi: MeshInstance3D in list: mi.visible = false
	statistics.prop_batches += 1
	statistics.batched_props += list.size()

func _batchable(mi: MeshInstance3D) -> bool:
	if mi.mesh == null or mi.skin != null or mi.material_override != null or mi.material_overlay != null: return false
	if mi.get_child_count() > 0 or not mi.is_visible_in_tree() or mi.visibility_range_begin > 0.0 or mi.transparency > 0.0: return false
	for s in mi.get_surface_override_material_count():
		if mi.get_surface_override_material(s) != null: return false
	if mi.mesh.resource_path.begins_with(DAISY): return true
	var prefab := mi.get_parent()
	var path := prefab.scene_file_path if prefab != null else ""
	if not path.begins_with("res://world/props/rnl/"): return false
	var folder := path.get_base_dir().get_file()
	for kind: String in BATCH_KINDS + BATCH_KINDS_MORE:
		if kind in folder: return true
	return false

## dev 2026-10-20 perf pass: the flagstone foundations under the houses (41), the fitted stair
## approaches (18) and the scenery buildings' foundation boxes and door ramps were ~100 separate
## draws of a few dozen triangles each, all with one of stone_dressing.gd's two shared materials.
## That shader maps the stone in world space from position and normal only, so one mesh per
## material, render setting and STONE_CELL square draws the same pixels in a few draws. Nodes and
## colliders stay (walk_grid_service.gd still reads each foundation's own mesh); only each piece's
## drawing is switched off, as for the batched props. Mirrored or unevenly scaled pieces keep their
## own draw. A merged mesh's draw distance grows by its reach, so no piece goes sooner than before.
## false = off (rollback).
const MERGE_STONE := true
const STONE_CELL := 256.0

func _merge_stone() -> void:
	if not MERGE_STONE or not is_instance_valid(town) or not town.has_meta("stone_dressing"): return
	var dressing: Variant = town.get_meta("stone_dressing")
	if not dressing is Dictionary: return
	var stone_materials: Array = (dressing as Dictionary).values()
	var pieces: Array[MeshInstance3D] = []
	for child: Node in town.get_children():
		if child is MeshInstance3D and str(child.name).begins_with("Foundation_"): pieces.append(child as MeshInstance3D)
	var approaches := town.get_node_or_null("TerrainStairApproaches")
	if approaches != null:
		for node: Node in approaches.find_children("StoneRamp", "MeshInstance3D", true, false): pieces.append(node as MeshInstance3D)
	# Scenery extras (tools/rnl_scenery/build.gd extras): "<id>_foundation" boxes, "<id>_ramp" wedges.
	var scenery := town.get_node_or_null("RNLScenery")
	if scenery != null:
		for node: Node in scenery.find_children("*", "MeshInstance3D", true, false):
			var label := str(node.name)
			if label.ends_with("_foundation") or label.ends_with("_ramp"): pieces.append(node as MeshInstance3D)
	var holder := Node3D.new(); holder.name = "MergedStone"; town.add_child(holder)
	var to_holder := holder.global_transform.affine_inverse()
	var groups := {}
	for mi: MeshInstance3D in pieces:
		if not _stone_mergeable(mi, stone_materials): continue
		var xf: Transform3D = to_holder * mi.global_transform
		if not _uniform(xf.basis): continue
		var surfaces := _stone_surfaces(mi.mesh)
		if surfaces.is_empty(): continue
		var centre := (xf * mi.get_aabb()).get_center()
		var key := [mi.material_override, mi.cast_shadow, mi.layers, mi.gi_mode, mi.visibility_range_end,
			mi.visibility_range_end_margin, mi.visibility_range_fade_mode, floori(centre.x / STONE_CELL), floori(centre.z / STONE_CELL)]
		if not groups.has(key): groups[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "i": PackedInt32Array(), "pieces": []}
		_append_stone(groups[key], surfaces, xf)
		(groups[key].pieces as Array).append(mi)
	var merged_pieces := 0
	var meshes := 0
	for key: Array in groups:
		var part: Dictionary = groups[key]
		var list: Array = part.pieces
		if list.size() < 2: continue
		var vertices: PackedVector3Array = part.v
		var bounds := AABB(vertices[0], Vector3.ZERO)
		for p: Vector3 in vertices: bounds = bounds.expand(p)
		var origin := bounds.get_center()
		for k: int in vertices.size(): vertices[k] -= origin
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices; arrays[Mesh.ARRAY_NORMAL] = part.n; arrays[Mesh.ARRAY_INDEX] = part.i
		var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var first: MeshInstance3D = list[0]
		var merged := MeshInstance3D.new(); merged.name = "Stone_%d" % meshes
		merged.position = origin
		merged.mesh = mesh
		merged.material_override = first.material_override
		merged.cast_shadow = first.cast_shadow; merged.layers = first.layers; merged.gi_mode = first.gi_mode
		merged.set_meta(BATCHED, true)
		if first.visibility_range_end > 0.0:
			# Ranges are measured from a node's origin: cover every piece's own origin.
			var at := holder.global_transform * origin
			var reach := 0.0
			for mi: MeshInstance3D in list: reach = maxf(reach, mi.global_position.distance_to(at))
			merged.visibility_range_end = first.visibility_range_end + reach
		merged.visibility_range_end_margin = first.visibility_range_end_margin
		merged.visibility_range_fade_mode = first.visibility_range_fade_mode
		holder.add_child(merged)
		for mi: MeshInstance3D in list: mi.visible = false
		merged_pieces += list.size()
		meshes += 1
	statistics["stone_pieces"] = merged_pieces
	statistics["stone_meshes"] = meshes
	print("[render budget] %d stone foundations and ramps drawn as %d meshes" % [merged_pieces, meshes])

func _stone_mergeable(mi: MeshInstance3D, stone_materials: Array) -> bool:
	if mi.mesh == null or mi.skin != null or mi.material_overlay != null or mi.transparency > 0.0: return false
	if not mi.is_visible_in_tree() or mi.visibility_range_begin > 0.0 or mi.has_meta(BATCHED): return false
	return stone_materials.has(mi.material_override)

## Rotation and one positive scale only: then the baked normal is the direction the stone shader
## computes from MODEL_MATRIX * NORMAL, and the triangles keep their facing.
static func _uniform(basis: Basis) -> bool:
	var size := basis.x.length()
	if size <= 0.0 or basis.determinant() <= 0.0: return false
	var tolerance := size * 0.001
	return absf(basis.y.length() - size) < tolerance and absf(basis.z.length() - size) < tolerance \
		and absf(basis.x.dot(basis.y)) < tolerance * size and absf(basis.y.dot(basis.z)) < tolerance * size \
		and absf(basis.z.dot(basis.x)) < tolerance * size

## Each triangle surface's arrays with positions and matching normals, or [] if any surface lacks them.
static func _stone_surfaces(mesh: Mesh) -> Array:
	var out := []
	for s in mesh.get_surface_count():
		if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES: return []
		# A primitive's CPU arrays (surface_get_arrays would read each back from the GPU).
		var arrays: Array = (mesh as PrimitiveMesh).get_mesh_arrays() if mesh is PrimitiveMesh else mesh.surface_get_arrays(s)
		if arrays.size() != Mesh.ARRAY_MAX or not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array or not arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array: return []
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		if vertices.is_empty() or normals.size() != vertices.size(): return []
		out.append(arrays)
	return out

static func _append_stone(into: Dictionary, surfaces: Array, xf: Transform3D) -> void:
	var v: PackedVector3Array = into.v; var n: PackedVector3Array = into.n; var index: PackedInt32Array = into.i
	for arrays: Array in surfaces:
		var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var base := v.size()
		v.append_array(xf * source)
		for q: Vector3 in normals: n.append((xf.basis * q).normalized())
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]
		if indices is PackedInt32Array and (indices as PackedInt32Array).size() > 0:
			for k: int in (indices as PackedInt32Array): index.append(base + k)
		else:
			for k: int in source.size(): index.append(base + k)
	into.v = v; into.n = n; into.i = index

func _add_house_occluders() -> void:
	for plot in town.get_children():
		if not str(plot.name).begins_with("plot_"): continue
		var exterior := plot.find_child("Exterior", true, false) as MeshInstance3D
		if exterior == null or exterior.mesh == null: continue
		# The fitted collision wall already accounts for the lean of this plot,
		# every opening, and the thickness of each reveal. The appearance mesh's
		# coarsest LOD can bridge a window or an entire doorway.
		var cottage := plot.has_meta(&"horseville_cottage")
		var wall := plot.get_node_or_null("Structure/Physics_Walls") as CollisionShape3D if cottage else null
		var occluder := _wall_occluder(wall) if cottage else _occluder_for(exterior.mesh)
		if occluder == null: continue
		var instance := OccluderInstance3D.new()
		instance.name = "HouseOccluder"
		instance.occluder = occluder
		if cottage: instance.transform = exterior.global_transform.affine_inverse() * wall.global_transform
		exterior.add_child(instance)
		statistics.occluders += 1
		statistics.occluder_triangles += occluder.indices.size() / 3
		# The same fitted wall works from both sides. No camera-dependent swap.
		if cottage: continue
		for home in plot.find_children("*", "", true, false):
			if home.is_in_group("house_interiors"): _by_house[home] = instance

## Keep the authored holes even for windows high up a gable. A replacement
## cottage without the expected wall shape is safer with no occlusion proxy.
static func _wall_occluder(wall: CollisionShape3D) -> ArrayOccluder3D:
	if wall == null or not wall.shape is ConcavePolygonShape3D: return null
	var faces := (wall.shape as ConcavePolygonShape3D).get_faces()
	if faces.is_empty(): return null
	var occluder := ArrayOccluder3D.new()
	occluder.set_arrays(faces, PackedInt32Array(range(faces.size())))
	return occluder


## The exterior's opaque surfaces, each reduced to its coarsest generated LOD that still has at
## least a share of OCCLUDER_TRIANGLES, as one occluder.
static func _occluder_for(mesh: Mesh) -> ArrayOccluder3D:
	if _occluders.has(mesh): return _occluders[mesh]
	var total := 0
	for s in mesh.get_surface_count(): total += maxi(mesh.surface_get_array_index_len(s), mesh.surface_get_array_len(s)) / 3
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for s in mesh.get_surface_count():
		var material := mesh.surface_get_material(s)
		if material is BaseMaterial3D and (material as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			continue
		var arrays := mesh.surface_get_arrays(s)
		var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var source_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(source.size()))
		var target := maxi(OCCLUDER_TRIANGLES * source_indices.size() / 3 / maxi(total, 1), 12)
		var chosen := source_indices
		var slim := []
		slim.resize(Mesh.ARRAY_MAX)
		slim[Mesh.ARRAY_VERTEX] = source
		if arrays[Mesh.ARRAY_NORMAL] != null: slim[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
		slim[Mesh.ARRAY_INDEX] = source_indices
		var importer := ImporterMesh.new()
		importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, slim)
		importer.generate_lods(60.0, 25.0, [])
		for lod in importer.get_surface_lod_count(0):
			var candidate := importer.get_surface_lod_indices(0, lod)
			chosen = candidate
			if candidate.size() / 3 <= target: break
		var base := vertices.size()
		vertices.append_array(source)
		for i in chosen: indices.append(i + base)
	if indices.is_empty():
		_occluders[mesh] = null
		return null
	var occluder := ArrayOccluder3D.new()
	occluder.set_arrays(vertices, indices)
	_occluders[mesh] = occluder
	return occluder

## A shut door sits in its wall, whose shadow already covers it outside; its own shadow only shows
## as the lit door shape on the floor inside. So doors cast only for the house the camera is in.
func _collect_doors() -> void:
	for plot in town.get_children():
		if not str(plot.name).begins_with("plot_"): continue
		var home: Node = null
		for node in plot.find_children("*", "", true, false):
			if node.is_in_group("house_interiors"): home = node; break
		if home == null: continue
		var parts := []
		for door in plot.find_children("*", "AnimatableBody3D", true, false):
			var script: Script = door.get_script()
			if script == null or not script.resource_path.contains("door"): continue
			for mesh in door.find_children("*", "GeometryInstance3D", true, false):
				var gi := mesh as GeometryInstance3D
				if gi.cast_shadow in [GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY]: continue
				parts.append([gi, gi.cast_shadow])
				gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if not parts.is_empty(): _doors[home] = parts

func _set_door_shadows(home: Node, on: bool) -> void:
	for part: Array in _doors.get(home, []):
		if is_instance_valid(part[0]):
			(part[0] as GeometryInstance3D).cast_shadow = part[1] if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _process(delta: float) -> void:
	var scan := _shadow_started == 0 and (_lod_requested or _scan_started != 0)
	if scan or not _lod_tasks.is_empty() or not _mesh_tasks.is_empty():
		var started := Time.get_ticks_usec()
		var deadline := started + LOD_SLICE_US
		_poll_lods(deadline)
		if Time.get_ticks_usec() < deadline: _poll_mesh_lods(deadline)
		if scan and Time.get_ticks_usec() < deadline:
			_queue_visible_lods(deadline)
		statistics.lod_peak_us = maxi(statistics.lod_peak_us, Time.get_ticks_usec() - started)
		statistics.lod_slices += 1
	_tick -= delta
	if _tick > 0.0: return
	_tick = 0.25
	var camera := preload("res://world/player_view.gd").camera(self)
	if camera == null: return
	# The Overhaul updates its cells after the home lookup. Until all cells
	# exist only room visibility can change.
	if _building_hulls:
		_update_room(HOUSE.at(get_tree(), camera.global_position))
		return
	_update_crowns(camera.global_position)
	var home := HOUSE.at(get_tree(), camera.global_position)
	_hulls.update(camera.global_position, home)   # HULLS hook 4/4: houses near the camera (and the one it is in) cast in full
	_update_room(home)

func _update_room(home: Node) -> void:
	if home != _door_home:
		_set_door_shadows(_door_home, false)
		_set_door_shadows(home, true)
		_door_home = home
		# Lane card 2026-11-21: occluder walls just outside the room's own walls while the camera is
		# inside it (world/buildings/interior_occluder.gd, off unless its ENABLED is true).
		INTERIOR_OCCLUDER.show_for(home)
	var inside: OccluderInstance3D = _by_house.get(home)
	if inside == _hidden: return
	if is_instance_valid(_hidden): _hidden.visible = true
	_hidden = inside
	if is_instance_valid(_hidden): _hidden.visible = false

func _watch_orchard(node: Node) -> void:
	if not node.has_signal(&"orchard_ready") or not node is Node3D: return
	var script := node.get_script() as Script
	if script == null or script.resource_path != "res://world/props/horseville/farm_dressing.gd": return
	if DisplayServer.get_name()=="headless" or get_viewport().use_xr or RenderingServer.get_current_rendering_method()!="forward_plus": return
	_attach_orchard.call_deferred(node)

func _attach_orchard(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.get_parent()!=town or node.has_node("OrchardHorizon"): return
	var horizon := preload("res://world/foliage/orchard_horizon.gd").new()
	horizon.name = "OrchardHorizon"
	node.add_child(horizon)
