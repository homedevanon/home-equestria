extends RefCounted
## One draw-time skin, assembled only for the NEAR render tier. Keep the
## simulation rigs' bone indices immutable. Capture exactly the modified poses
## visible to skinning, before Skeleton3D restores its unmodified pose.
##
## Sources with different Skin resources can have different inverse binds
## for the same bone. Each used (rig, bone, bind) gets a slot. No nearest-
## ancestor mapping, static face snapshot or rest-pose tail is used here.
const SOURCES := preload("res://world/characters/crowd/mesh_source_cache.gd")
const LOD := preload("res://world/characters/hybrid_mare/lod/pony_lod.gd")
const REDUCE := 1
const SHARED := 2
const LIGHT := 4
static var enabled := LOD.enabled and ClassDB.class_exists(&"PonyNearPalette")
static var light_faces := enabled
static var lod_enabled := "--no-near-lod" not in OS.get_cmdline_user_args() and LOD.stamp() != "full"

## The hybrid's close interactions and XR keep the original three-rig draw
## path. Use a projected-size gate in addition to physical distance. The
## quarter-second distance pass has hysteresis to avoid thrashing at the seam.
static func mode(pony: Node, camera: Camera3D, distance: float, previous: int) -> int:
	if not enabled and not lod_enabled and not light_faces: return 0
	if OS.has_feature("android"): return 0
	if camera == null or not pony.park_hidden_rig_meshes or pony.has_meta(&"custom_head") or pony.reference_face_enabled:
		return 0
	var vp := camera.get_viewport()
	if vp == null or vp.use_xr or camera.projection != Camera3D.PROJECTION_PERSPECTIVE or DisplayServer.get_name() == "headless":
		return 0
	if distance < (6.25 if previous else 7.0) or pony.has_meta(&"affection_active") or pony.is_pinned() or pony.sleeping:
		return 0
	if pony.posture != null and pony.posture.active(): return 0
	if not is_instance_valid(pony.hair_skeleton) or not is_instance_valid(pony.head) or not is_instance_valid(pony.head.skeleton):
		return 0
	var pixels := vp.get_visible_rect().size.x * float(pony.body_scale) / maxf(.001, camera.get_camera_projection().get_lod_multiplier() * distance)
	var result := REDUCE if lod_enabled and pixels <= (160.0 if previous & REDUCE else 145.0) else 0
	if light_faces and pony.head.face_sculpt != null: result |= LIGHT
	if enabled and not vp.use_taa and vp.scaling_3d_mode != Viewport.SCALING_3D_MODE_FSR2:
		# All participating hull widths use the same authored unit. A
		# differently scaled head keeps its independent render space.
		var head: Skeleton3D = pony.head.skeleton
		var body: Skeleton3D = pony.skeleton
		var hair: Skeleton3D = pony.hair_skeleton
		var into_head := head.global_basis.inverse()
		if (into_head * body.global_basis).is_conformal() and (into_head * hair.global_basis).is_conformal() \
				and (into_head * body.global_basis).get_scale().is_equal_approx(Vector3.ONE) \
				and (into_head * hair.global_basis).get_scale().is_equal_approx(Vector3.ONE):
			result |= SHARED
	return result


## Scene-thread snapshot. Only plain values and packed buffers leave gather.
static func bind_source(job: Dictionary, path: NodePath, rig: Skeleton3D, skin: Skin, root: Node) -> bool:
	var path_to_rig := root.get_path_to(rig)
	var key := [path_to_rig, skin.get_instance_id()]
	if not job.tables.has(key):
		var bones := PackedInt32Array()
		var poses: Array[Transform3D] = []
		for i in skin.get_bind_count():
			var name := skin.get_bind_name(i)
			var bone := rig.find_bone(name) if name != &"" else skin.get_bind_bone(i)
			if bone < 0 or bone >= rig.get_bone_count(): return false
			bones.append(bone)
			poses.append(skin.get_bind_pose(i))
		var ids := PackedInt32Array()
		ids.resize(bones.size())
		ids.fill(-1)
		job.tables[key] = {"rig": path_to_rig, "bones": bones, "poses": poses, "ids": ids}
	job.bindings[path] = job.tables[key]
	return true


## Worker only. Never write into a cached source, including a part shared
## between the imported full mane and the LOD1 variant.
static func prepare(job: Dictionary) -> bool:
	var shared: bool = (int(job.mode) & SHARED) != 0
	var reduce_geometry: bool = (int(job.mode) & REDUCE) != 0
	var prepared := {}
	var slots := {}
	var total := 0
	for group: Dictionary in job.groups:
		for variant: Dictionary in group.variants.values():
			for out: Dictionary in variant.outputs:
				for i in out.parts.size():
					var part: Dictionary = out.parts[i]
					var source: Array = out.entries[i]
					if prepared.has(source):
						part.merge(prepared[source], true)
						continue
					var arrays: Array = part.arrays.duplicate()
					var blend: Array = part.blend.duplicate()
					var update := {"arrays": arrays, "blend": blend}
					if reduce_geometry and not part.get("keep_uv", false) and LOD.reduce(arrays, 1, blend, job.fitted.get(source[0], PackedVector3Array())):
						update.merge({"normals": {}, "blend_normals": [], "lods": []})
						job.reduced += 1
					if shared:
						var table: Dictionary = job.bindings[source[0]]
						var remap: PackedInt32Array = table.ids
						# This is the only packed stream remapped in place. It may
						# still belong to the unmodified source when reduction skipped.
						var indices: PackedInt32Array = arrays[Mesh.ARRAY_BONES].duplicate()
						var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
						if indices.size() != weights.size() or indices.is_empty(): return false
						for k in indices.size():
							if weights[k] == 0.0:
								indices[k] = 0
								continue
							var j := indices[k]
							if j < 0 or j >= remap.size(): return false
							if remap[j] < 0:
								var key := [table.rig, table.bones[j], table.poses[j]]
								if not slots.has(key):
									slots[key] = total
									var rig: Dictionary = job.rigs.get(table.rig, {"bones": PackedInt32Array(), "poses": [], "slots": PackedInt32Array(), "source": []})
									rig.bones.append(table.bones[j])
									rig.poses.append(table.poses[j])
									rig.slots.append(total)
									rig.source.append([source[0], j])
									job.rigs[table.rig] = rig
									total += 1
								remap[j] = slots[key]
							indices[k] = remap[j]
						table.ids = remap
						arrays[Mesh.ARRAY_BONES] = indices
					part.merge(update, true)
					prepared[source] = update
	for wing: Dictionary in job.wings:
		if not LOD.reduce(wing.arrays, 1): wing.clear()
	job.slot_count = total
	if job.mode == REDUCE and job.reduced == 0: return false
	return not shared or total > 0


## The open-wing owner toggles the original two folded nodes independently.
## Keep its exact nodes, skins, materials, visibility and animation authority.
## Change only their per-instance mesh resource after the far/shadow gather.
static func gather_wing(job: Dictionary, pony: Node, mi: MeshInstance3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	if mesh == null or mesh.get_surface_count() != 1 or mesh.get_blend_shape_count() != 0: return
	var format := mesh.surface_get_format(0)
	if (format & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES) or mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES: return
	var arrays := SOURCES.arrays(mesh, 0)
	if arrays.size() != Mesh.ARRAY_MAX or not arrays[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array: return
	job.wings.append({"source": mesh, "path": pony.get_path_to(mi), "arrays": arrays.duplicate(),
		"flags": format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS})


static func build_wings(job: Dictionary) -> Array:
	var result := []
	for wing: Dictionary in job.wings:
		if wing.is_empty(): continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, wing.arrays, [], {}, wing.flags)
		if mesh.get_surface_count() != 1: continue
		mesh.surface_set_material(0, wing.source.surface_get_material(0))
		result.append({"source": wing.source, "path": wing.path, "mesh": mesh})
	return result


static func apply_wings(pony: Node, batch: Dictionary) -> void:
	if not pony._shadow_proxy or batch.wings.is_empty() or not batch.folded.is_empty(): return
	for wing: Dictionary in batch.wings:
		var mi := pony.get_node_or_null(wing.path) as MeshInstance3D
		if mi == null or mi.mesh != wing.source: continue
		var material := mi.get_surface_override_material(0)
		mi.mesh = wing.mesh
		mi.set_surface_override_material(0, material)
		batch.folded.append([mi, wing])
		batch.reduced += 1


static func restore_wings(batch: Dictionary) -> void:
	for pair: Array in batch.folded:
		var mi: MeshInstance3D = pair[0]
		if not is_instance_valid(mi) or mi.mesh != pair[1].mesh: continue
		var material := mi.get_surface_override_material(0)
		mi.mesh = pair[1].source
		mi.set_surface_override_material(0, material)


## The portrait cut is actor-specific. The other portrait pairs are never
## driven on this actor. Any non-empty expression restores the entire full
## mesh in update_face(). Restrict this to the four exact authored assets.
static func light_channels(group: Dictionary, portrait: String) -> void:
	if group.variants.size() != 1: return
	var names: PackedStringArray = group.blend_names
	var ids := PackedInt32Array()
	var selected := PackedStringArray()
	var channels := 0
	for i in names.size():
		var label := names[i]
		if label == "Lid clearance" or label.begins_with("blink_follow_"):
			channels += 1
		elif portrait.is_empty() or label not in ["cut_" + portrait + "_L", "cut_" + portrait + "_R", "fan_" + portrait + "_L", "fan_" + portrait + "_R"]:
			continue
		ids.append(i)
		selected.append(label)
	if ids.size() >= names.size(): return
	group.merge({"light_ids": ids, "light_names": selected, "light_expressions": channels, "portrait": portrait})


static func light_variant(group: Dictionary) -> void:
	var full: Dictionary = group.variants.full
	var outputs := []
	for source: Dictionary in full.outputs:
		var out := source.duplicate()
		var shapes := []
		var normals := []
		for i: int in group.light_ids:
			shapes.append(source.blend[i])
			if not source.blend_bytes.is_empty(): normals.append(source.blend_bytes[i])
		out.blend = shapes
		out.blend_bytes = normals
		outputs.append(out)
	group.variants["light"] = {"outputs": outputs, "sources": full.sources, "counts": full.counts}


var _palette := RID()
var _owner: Skeleton3D
var _streams: Array = []
var _native_streams: Array[RefCounted] = []


## All streams use the same path. A missing extension or rejected table
## keeps the exact script upload, including its first visible frame.
func _prepare_native(slot_count: int) -> void:
	if not enabled: return
	for data: Array in _streams:
		var stream := ClassDB.instantiate(&"PonyNearPalette") as RefCounted
		var rig: Skeleton3D = data[0]
		if stream == null or not stream.configure(rig.get_bone_count(), slot_count, data[1], data[2], data[3]):
			_native_streams.clear()
			return
		_native_streams.append(stream)


func start(pony: Node, plan: Dictionary) -> bool:
	_owner = pony.head.skeleton
	if not is_instance_valid(_owner) or int(plan.slot_count) == 0: return false
	for path: NodePath in plan.rigs:
		var rig := pony.get_node_or_null(path) as Skeleton3D
		if rig == null or not rig.is_inside_tree(): return false
		var row: Dictionary = plan.rigs[path]
		var bones: PackedInt32Array = row.bones
		if bones.is_empty(): return false
		var count := rig.get_bone_count()
		for bone in bones:
			if bone < 0 or bone >= count: return false
		_streams.append([rig, bones, row.poses, row.slots, row.source])
	_palette = RenderingServer.skeleton_create()
	if not _palette.is_valid(): return false
	RenderingServer.skeleton_allocate_data(_palette, plan.slot_count)
	_prepare_native(plan.slot_count)
	for i in _streams.size():
		var rig: Skeleton3D = _streams[i][0]
		rig.skeleton_updated.connect(_upload.bind(i))
		_upload(i)
	_seed_live_pose(pony, plan)
	return true


## A tier swap can happen between two physics steps. At that point the
## Skeleton3D nodes have restored their plain poses. Use the current skin
## matrices of the still-visible sources for the very first draw, including
## the posed eyelids, neck width and sprung tail. Later updates read the
## same matrices from the modified Skeleton3D before it restores the pose.
func _seed_live_pose(pony: Node, plan: Dictionary) -> void:
	var refs := {}
	for path: NodePath in plan.sources:
		var mi := pony.get_node_or_null(path) as MeshInstance3D
		if mi == null or not mi.is_visible_in_tree() or mi.skin != plan.sources[path]: continue
		var ref := mi.get_skin_reference()
		if ref == null: continue
		var rid := ref.get_skeleton()
		if rid.is_valid() and RenderingServer.skeleton_get_bone_count(rid) == mi.skin.get_bind_count():
			refs[mi.skin] = rid
	for data: Array in _streams:
		var rig: Skeleton3D = data[0]
		var into_owner := _owner.global_transform.affine_inverse() * rig.global_transform if rig != _owner else Transform3D.IDENTITY
		var slots: PackedInt32Array = data[3]
		for i in slots.size():
			var item: Array = data[4][i]
			var rid: RID = refs.get(plan.sources[item[0]], RID())
			if not rid.is_valid(): continue
			var pose := RenderingServer.skeleton_bone_get_transform(rid, item[1])
			if pose.is_finite() and not is_zero_approx(pose.basis.determinant()):
				RenderingServer.skeleton_bone_set_transform(_palette, slots[i], into_owner * pose)
		data.resize(4)


func attach(mi: MeshInstance3D) -> void:
	RenderingServer.instance_attach_skeleton(mi.get_instance(), _palette)


func _upload(index: int) -> void:
	var data: Array = _streams[index]
	var rig: Skeleton3D = data[0]
	if not is_instance_valid(_owner) or not _owner.is_inside_tree() or not rig.is_inside_tree(): return
	if not _native_streams.is_empty() and _native_streams[index].upload(_owner, rig, _palette): return
	var bones: PackedInt32Array = data[1]
	var poses: Array = data[2]
	var slots: PackedInt32Array = data[3]
	if rig == _owner:
		for i in bones.size():
			RenderingServer.skeleton_bone_set_transform(_palette, slots[i], rig.get_bone_global_pose(bones[i]) * poses[i])
	else:
		var into_owner := _owner.global_transform.affine_inverse() * rig.global_transform
		for i in bones.size():
			RenderingServer.skeleton_bone_set_transform(_palette, slots[i], into_owner * rig.get_bone_global_pose(bones[i]) * poses[i])


func stop() -> void:
	if not _palette.is_valid(): return
	for i in _streams.size():
		var rig: Skeleton3D = _streams[i][0]
		if is_instance_valid(rig) and rig.skeleton_updated.is_connected(_upload.bind(i)):
			rig.skeleton_updated.disconnect(_upload.bind(i))
	_native_streams.clear()
	_streams.clear()
	_owner = null
	RenderingServer.free_rid(_palette)
	_palette = RID()
