extends RefCounted
## Far render LOD for the hybrid mare: one ArrayMesh per identity, every visible surface of the
## Native body, OpenPony head and devkit hair (LOD1) skinned onto the native skeleton alone.
##
## Native body surfaces are copied as exported (same skeleton, same binds). Every OpenPony and
## hair vertex is skinned at the current pose through its own skin binds (those skeletons carry
## a 180° rotation in their binds), then expressed in the bind space of the native bone that
## drives its original bone at runtime, through that bone's current pose, so the bake is exact
## whatever pose the first pony of an identity is in when asked. Link pairs: the neck link
## pairs (mChest→pony_spine3, mNeck→pony_neck2, mHead→pony_head, every face bone→pony_head), the hair link
## pairs (mPelvis→pony_hips, mTail1..6→pony_tail_01..05). The result moves rigidly with the body rig,
## which is what the links do anyway, at one draw per material instead of ~120 passes.
##
## Built once per identity on a worker thread from a live pony (`request`), cached for every
## other pony of that identity; `build_now` is the synchronous path for tools and tests.
##
## Draw calls (dev 2026-09-25: a far pony cost ~89 draws, one per colour region x colour,
## outline and ink-mask passes): every cel-shaded or standard surface is merged into ONE
## surface whose colours come from a small atlas (one 64 px tile per source material, its
## `color` times its texture baked in) and whose two-tone and outline colour/width ride on the
## vertices (far_pony.gdshader + far_pony_outline.gdshader). On desktop the original
## iris triangles can use this same draw, without atlas projection, simplification or hull.
## The double-sided lash cards and unsupported eye materials remain separate in eyes_cache.
## Brows are fully transparent on the far rig (brow_amount = 0) and stay omitted.

const BODY_MESH := "MareBody"
## Surfaces per OpenPony mesh kept at distance ("*" = all). Only the mouth interior is dropped
## (closed mouth). The whole eye stacks, lashes and brows stay: dev 2026-09-18, with the iris
## bases alone "you can literally see their eyes aren't there" at the near/far switch.
const HEAD_KEEP := {"Head": "*", "Ears1": "*", "Eye": "*", "Pupil": "*", "Pupil_001": "*",
	"Eyelashes": "*", "Eyebrows": "*", "Unicorn Horn": "*"}
const BONE_MAP := {"mChest": "pony_spine3", "mNeck": "pony_neck2", "mHead": "pony_head", "mTorso": "pony_spine2",
	"mPelvis": "pony_hips", "mTail1": "pony_tail_01", "mTail2": "pony_tail_02", "mTail3": "pony_tail_03",
	"mTail4": "pony_tail_04", "mTail5": "pony_tail_05", "mTail6": "pony_tail_05"}

static var cache: Dictionary = {}     # identity id -> ArrayMesh
static var shadow_cache: Dictionary = {}  # identity id -> shadows-only ArrayMesh (one surface per weight stride)
static var eyes_cache: Dictionary = {}    # identity id -> ArrayMesh of the eye surfaces (own shaders)
const NEAR_MESH := preload("res://world/characters/hybrid_mare/hybrid_near_mesh.gd")
const PLAYER_VIEW := preload("res://world/player_view.gd")
const LOD := preload("res://world/characters/hybrid_mare/lod/pony_lod.gd")
const SOURCES := preload("res://world/characters/crowd/mesh_source_cache.gd")
const FAR_SHADER := preload("res://world/characters/hybrid_mare/far_pony.gdshader")
const FAR_OUTLINE_SHADER := preload("res://world/characters/hybrid_mare/far_pony_outline.gdshader")
const FAR_IRIS_SHADER := preload("res://world/characters/hybrid_mare/far_iris.gdshader")
const SHOW_IRIS := preload("res://world/characters/openpony/show_eyes/iris.gdshader")
const INK := preload("res://world/post_outline_exclusion.gd")
## The shader combines the stock material equations. Preserve mounted shader
## replacements and any future edits until both versions are in step again.
const IRIS_REVISION := "af844c1230d13862e0014382f80daf577ae70fdb3f6e8edc8c14624e4a24c818"
const BODY_REVISION := "34189bc847a4aa53879b9a73186c2e7b7722b741693599a87f0479bcc85111aa"
const HULL_REVISION := "d294b1828583e84311a0854180132e816198f0cd0d79d2411c2107f73e38bc56"
static var join_hulls := "--separate-far-hulls" not in OS.get_cmdline_user_args() \
		and FAR_OUTLINE_SHADER.code.sha256_text() == HULL_REVISION
const IRIS_SIDE := ["tint_mask", "gaze_uv", "tint_source", "pupil_metric", "nose_sign"]
static var join_irises := "--separate-far-eyes" not in OS.get_cmdline_user_args() \
		and SHOW_IRIS.code.sha256_text() == IRIS_REVISION and FAR_SHADER.code.sha256_text() == BODY_REVISION
const TILE := 64
const TILE_PAD := 4
const ATLAS_COLUMNS := 8
static var _pending: Dictionary = {}  # identity id -> {task, job}
## Process frame of the last main-thread step (gather or assemble). One step per frame (thread
## 43671981 D1): a gather reads every source surface and texture back from the GPU, and several
## identities asking in the same frame after a load stacked into 100-200 ms frames. Callers poll
## every frame while they wait (hybrid_mare.gd _poll_far_mesh, _set_shadow_proxy), so the rest
## simply go next frame. build_now (tools, tests) is not limited.
static var _step_frame := -1
static var _steps_taken := 0
## Main-thread steps allowed per frame. game_loading.gd raises it behind the loading cover, where
## a long frame is not seen, so the identities in view finish before play; 1 in play.
static var steps_per_frame := 1

## Disk cache (CPU pass 2026-12-08). A far mesh is gathered only from a standing pony
## (hybrid_mare.gd _far_mesh_can_gather), so a session that starts at night, with the town asleep,
## built none and every pony drew her full rig (26 draws each instead of a few, 1530 draws for 58
## ponies in the dev's library view). A built far mesh, its shadow caster and its eyes are now saved
## (user://cache/far_mesh, on a worker) and loaded by later sessions before any gather: night starts
## and every reload then show far meshes at once, and the per-identity build (the largest single
## load-time cost) runs once per install instead of once per session. The file name carries a stamp
## of the code and data that shape the bake (DISK_STAMP), so a changed bake never loads an old mesh.
## Rollback: DISK_CACHE = false, or `--far-mesh-disk=off`.
## Keep the full caster for comparisons. The source assets and the far colour bake are shared.
const SHADOW_TRIANGLES := 5000
static var compact_shadows := "--full-pony-shadows" not in OS.get_cmdline_user_args()
const DISK_CACHE := true
const DISK_DIR := "user://cache/far_mesh"
static var _disk_on := DISK_CACHE and "--far-mesh-disk=off" not in OS.get_cmdline_user_args()
static var _disk_stamp := ""
static var _disk_missing: Dictionary = {}   # ids already looked up without a file this session

static func _stamp() -> String:
	if not _disk_stamp.is_empty(): return _disk_stamp
	# The build version, not the base: a patch pack changes the bake under the same base (0.3.3.x on 0.3.2).
	# Invalidate meshes baked with the head rig's spare decal and default artwork.
	var parts := PackedStringArray(["fitted-marks-v2", "iris-coat-v2", LOD.stamp(), "joint-shadow-v5" if compact_shadows else "full-shadow-v2", "hair-index-v1" if NEAR_MESH.compact_hair else "full-hair", preload("res://world/debug/version.gd").build_version(),
		Engine.get_version_info().get("hash", "")])
	# A source run: the bake's own code and shaders (an exported game changes them only with its version).
	for path in ["res://world/characters/hybrid_mare/hybrid_far_mesh.gd", "res://world/characters/hybrid_mare/far_pony.gdshader",
			"res://world/characters/hybrid_mare/far_pony_outline.gdshader", "res://world/characters/hybrid_mare/far_iris.gdshader"]:
		if FileAccess.file_exists(path): parts.append(FileAccess.get_md5(path))
	_disk_stamp = "-".join(parts).sha256_text().substr(0, 12)
	return _disk_stamp

static func _disk_path(id: String, part: String) -> String:
	return DISK_DIR.path_join("%s_%s_%s.res" % [id.sha256_text().substr(0, 20), _stamp(), part])

## Identity id -> its files on a loader thread. Read in place, the three files (up to a second on a busy
## disk in the players' hitch logs) stopped the frame that first saw her far away.
static var _disk_loading: Dictionary = {}
## The dummy renderer's mesh list is not thread safe (pony_population.gd _spawn): headless reads in place.
static var _disk_threads := DisplayServer.get_name() != "headless"

## Loads a saved far mesh into the session caches; false when there is none (remembered, so a miss
## costs one file check per identity per session) and while a loader thread still reads it
## (`_disk_loading`: request() must not gather then). Taken over at the pace of the builds, one per frame.
static func _load_disk(id: String) -> bool:
	if not _disk_on or _disk_missing.has(id): return false
	if not _disk_loading.has(id):
		var path := _disk_path(id, "far")
		if not FileAccess.file_exists(path):
			_disk_missing[id] = true
			return false
		var paths := [path, _disk_path(id, "shadow"), _disk_path(id, "eyes")]
		if not FileAccess.file_exists(paths[2]): paths[2] = ""
		_disk_loading[id] = paths
		if _disk_threads:
			for part: String in paths:
				if not part.is_empty(): ResourceLoader.load_threaded_request(part, "ArrayMesh", false, ResourceLoader.CACHE_MODE_IGNORE)
			return false
	var files: Array = _disk_loading[id]
	for part: String in files:
		if _disk_threads and not part.is_empty() and ResourceLoader.load_threaded_get_status(part) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return false
	if not _take_step(): return false
	preload("res://world/debug/hitch_monitor.gd").mark("far mesh disk " + id)
	_disk_loading.erase(id)
	var far := _loaded(files[0])
	var shadow := _loaded(files[1])
	var eyes := _loaded(files[2])
	if far == null or shadow == null:
		_disk_missing[id] = true
		return false
	cache[id] = far
	shadow_cache[id] = shadow
	eyes_cache[id] = eyes
	return true

static func _loaded(path: String) -> ArrayMesh:
	if path.is_empty(): return null
	if not _disk_threads: return ResourceLoader.load(path, "ArrayMesh", ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE: return null
	return ResourceLoader.load_threaded_get(path) as ArrayMesh

## The three meshes of a finished build into the session caches, and onto disk. Saved on the main
## thread: saving reads the surfaces back from the RenderingServer, which a worker may not do safely
## in Godot 4.5. It happens once per identity per install, right after the build it belongs to.
static func _remember(id: String, job: Dictionary) -> void:
	cache[id] = _assemble(job)
	shadow_cache[id] = _assemble_shadow(job)
	eyes_cache[id] = _assemble_eyes(job)
	if not _disk_on: return
	_disk_missing.erase(id)
	DirAccess.make_dir_recursive_absolute(DISK_DIR)
	for part: String in ["far", "shadow", "eyes"]:
		var mesh: ArrayMesh = {"far": cache[id], "shadow": shadow_cache[id], "eyes": eyes_cache[id]}[part]
		if mesh != null and ResourceSaver.save(mesh, _disk_path(id, part)) != OK:
			push_warning("[far mesh] could not save %s (%s)" % [part, id])

static func discard_pending() -> void:
	for pending: Dictionary in _pending.values():
		WorkerThreadPool.wait_for_task_completion(pending.task)
	_pending.clear()
	if _disk_threads:
		for id: String in _disk_loading.keys():
			for part: String in _disk_loading[id]: _loaded(part)
	_disk_loading.clear()


## The shadows-only proxy for `pony`'s identity: the far mesh's surfaces merged into one (two
## when 4- and 8-weight surfaces mix), no materials. Null while the far mesh is being built.
static func shadow_proxy(pony: Node) -> ArrayMesh:
	var id := _id(pony)
	if not shadow_cache.has(id) and request(pony) == null:
		return null
	return shadow_cache.get(id)


## The cached far mesh for `pony`'s identity without gathering; null when not built yet.
static func cached(pony: Node) -> ArrayMesh:
	var id := _id(pony)
	if not cache.has(id): _load_disk(id)
	return cache.get(id)


## The cached far mesh for `pony`'s identity, or null while it is being built (kicks the build).
static func request(pony: Node) -> ArrayMesh:
	var id := _id(pony)
	if cache.has(id) or _load_disk(id):
		return cache[id]
	if _disk_loading.has(id): return null
	if _pending.has(id):
		var pending: Dictionary = _pending[id]
		if WorkerThreadPool.is_task_completed(pending.task) and _take_step():
			WorkerThreadPool.wait_for_task_completion(pending.task)
			_pending.erase(id)
			preload("res://world/debug/hitch_monitor.gd").mark("far mesh assemble " + id)
			_remember(id, pending.job)
			return cache[id]
		return null
	if not _take_step():
		return null
	preload("res://world/debug/hitch_monitor.gd").mark("far mesh gather " + id)
	var job := _gather(pony)
	if job.is_empty():
		return null
	var task := WorkerThreadPool.add_task(_skin_all.bind(job), false, "Far mesh " + id)
	_pending[id] = {"task": task, "job": job}
	return null


## Behind the loading cover (game_loading.gd): assembles worker builds that finished but that no
## pony collected (the one that asked left FAR before it finished), within this frame's steps, so
## they do not cost a frame in play; returns the builds still unassembled.
static func harvest() -> int:
	var left := 0
	for id: String in _pending.keys():
		var pending: Dictionary = _pending[id]
		if not WorkerThreadPool.is_task_completed(pending.task) or not _take_step():
			left += 1
			continue
		WorkerThreadPool.wait_for_task_completion(pending.task)
		_pending.erase(id)
		preload("res://world/debug/hitch_monitor.gd").mark("far mesh assemble " + id)
		_remember(id, pending.job)
	for id: String in _disk_loading.keys():
		if not _load_disk(id) and _disk_loading.has(id): left += 1
	return left


static func _take_step() -> bool:
	var frame := Engine.get_process_frames()
	if frame != _step_frame:
		_step_frame = frame
		_steps_taken = 0
	if _steps_taken >= steps_per_frame:
		return false
	_steps_taken += 1
	return true


## Synchronous build (tools, tests); also fills the cache.
static func build_now(pony: Node) -> ArrayMesh:
	var id := _id(pony)
	if cache.has(id):
		return cache[id]
	var job := _gather(pony)
	if job.is_empty():
		return null
	_skin_all(job)
	_remember(id, job)
	return cache[id]


## The spectator window may use a desktop viewport while the player is in
## stereo. Test the actual player view on the main thread and freeze the result
## on each job. Keep the two mesh sets distinct both in memory and on disk.
static func _desktop_lod(pony: Node) -> bool:
	if not LOD.enabled or pony.has_meta(&"custom_head") or pony.get("reference_face_enabled"):
		return false
	var view := PLAYER_VIEW.viewport(pony)
	return view != null and not view.use_xr


## The eye shader draws outside the ink mask. Keep a distinct cache key
## for views that require that overlay or the independent iris surfaces.
static func _join_allowed() -> bool:
	return join_irises and not INK.enabled


static func _id(pony: Node) -> String:
	var identity: Resource = pony.get("identity")
	# Keep width A/B variants separate: neutral face poses are gathered with the live rig.
	var width: float = pony.get("head_width_factor")
	var base_width: float = pony.get("head_width")
	var detail := ":desktop-lod2" if _desktop_lod(pony) else ""
	if not detail.is_empty() and _join_allowed():
		detail += ":iris-hull" if join_hulls else ":iris-coat"
	return (String(identity.id) if identity != null else "default") + (":reference-face" if pony.get("reference_face_enabled") else "") + ":head-width=" + str(base_width) + ":head-width-factor=" + str(width) + detail + ("|geometry=" + str(pony.get_meta(&"geometry_variant")) if pony.has_meta(&"geometry_variant") and not str(pony.get_meta(&"geometry_variant")).is_empty() else "")


## The meshes the far mesh is made of: [MeshInstance3D, kept surfaces ("*" or indices), Skeleton3D,
## attachment bone (-1 for skinned meshes; accessories such as the hat hang unskinned under a
## BoneAttachment3D and ride that bone rigidly)]. Always the rig meshes: the merged near meshes
## (hybrid_near_mesh.gd) are skipped and the rig meshes they hide count as shown.
static func sources(pony: Node) -> Array[Array]:
	var body: Skeleton3D = pony.get("skeleton")
	var sources: Array[Array] = []
	var model: Node = pony.get("_model")
	if model == null or body == null:
		return sources
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if NEAR_MESH.shown(mi) and not mi.has_meta(NEAR_MESH.META) and mi.mesh != null and mi.skin != null:
			sources.append([mi, "*", body, -1])
	var head: Node = pony.get("head")
	var head_model: Node = pony.get("_head_model")
	if head != null and head_model != null:
		var head_skeleton: Skeleton3D = head.get("skeleton")
		for mi in head_model.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or mi.skin == null or (not HEAD_KEEP.has(String(mi.name)) and not mi.has_meta(&"far_head_accessory")):
				continue
			if not NEAR_MESH.shown(mi):
				continue
			sources.append([mi, HEAD_KEEP.get(String(mi.name), "*"), head_skeleton, -1])
	var hair: Node = pony.get("hair")
	var hair_skeleton: Skeleton3D = pony.get("hair_skeleton")
	var identity: Resource = pony.get("identity")
	if hair != null and hair_skeleton != null and identity != null:
		for mi in hair.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null or mi.has_meta(NEAR_MESH.META):
				continue
			var n := String(mi.name)
			if mi.skin == null:
				var attachment := mi.get_parent() as BoneAttachment3D
				if attachment != null and n in identity.accessories and NEAR_MESH.shown(mi):
					sources.append([mi, "*", hair_skeleton, hair_skeleton.find_bone(attachment.bone_name)])
				continue
			var lod := n.ends_with("LOD1")
			var base := n.trim_suffix("LOD1")
			var is_hair: bool = base == identity.hair_prefix + "DevkitMane" or base == identity.hair_prefix + "DevkitTail"
			var wanted := false
			if is_hair:
				# The decimated copy where the export carries one, else the full mesh.
				var has_lod: bool = hair.find_child(base + "LOD1", true, false) != null
				wanted = lod if has_lod else not lod
			else:
				wanted = n in identity.accessories and NEAR_MESH.shown(mi)
			if wanted:
				sources.append([mi, "*", hair_skeleton, -1])
	return sources


## Main thread: collect surface arrays, per-bind world matrices and target bind indices.
static func _gather(pony: Node) -> Dictionary:
	var identity: Resource = pony.get("identity")
	SOURCES.begin(String(identity.id) if identity != null else "default")
	var body: Skeleton3D = pony.get("skeleton")
	var body_mesh: MeshInstance3D = pony.find_child(BODY_MESH, true, false)
	if body == null or body_mesh == null or body_mesh.skin == null:
		return {}
	var body_skin: Skin = body_mesh.skin
	var target_bind := {}
	for j in body_skin.get_bind_count():
		var name := String(body_skin.get_bind_name(j))
		if name == "":
			name = body.get_bone_name(body_skin.get_bind_bone(j))
		target_bind[name] = j
	var into_body := body.global_transform.affine_inverse()
	# Inverse of the runtime matrix Godot applies per native bind right now: a world position
	# through it lands in that bind's space, exact for the current pose.
	var target_inverse: Array[Transform3D] = []
	var pivots := PackedVector3Array()
	# Gathering runs outside skeleton_updated, after modifier poses have been restored.
	# Match the body frames that actually drove the linked head, not the plain body pose;
	# otherwise head width and filly neck scale would be baked and then applied again.
	var linked_poses: Dictionary = pony.neck_link.source_poses if pony.neck_link != null else {}
	for j in body_skin.get_bind_count():
		var name := String(body_skin.get_bind_name(j))
		var bone := body.find_bone(name) if name != "" else body_skin.get_bind_bone(j)
		var posed: Transform3D = linked_poses.get(bone, body.get_bone_global_pose(bone))
		target_inverse.append((body.global_transform * posed * body_skin.get_bind_pose(j)).affine_inverse())
		pivots.append(body_skin.get_bind_pose(j).affine_inverse().origin)
	var groups := {}  # material -> surface group
	var coat_images := {}  # a painted sheet shared across several face and ear materials
	var order: Array = []
	var head_skeleton: Skeleton3D = pony.head.skeleton
	var face_pose: Array[Transform3D] = pony.eye_motion.neutral_global_poses()
	if pony.get("reference_face") != null:
		face_pose = pony.reference_face.remap_snapshot(face_pose)
	for source in sources(pony):
		var mi: MeshInstance3D = source[0]
		var keep = source[1]
		var skeleton: Skeleton3D = source[2]
		var attachment_bone: int = source[3]
		var skin: Skin = mi.skin
		# World matrix per bind at the current (standing) pose, and the native bind it maps to.
		var matrices: Array[Transform3D] = []
		var remap := PackedInt32Array()
		if skin == null:
			# Rigid accessory: its node transform, all weight on the attachment bone's target.
			matrices.append(mi.global_transform)
			remap.append(_target_for(skeleton, attachment_bone, skeleton == body, target_bind))
		for j in (skin.get_bind_count() if skin != null else 0):
			var name := String(skin.get_bind_name(j))
			var bone := skeleton.find_bone(name) if name != "" else skin.get_bind_bone(j)
			if bone < 0:
				matrices.append(Transform3D.IDENTITY)
				remap.append(target_bind.get("pony_hips", 0))
				continue
			var pose: Transform3D = face_pose[bone] if skeleton == head_skeleton else skeleton.get_bone_global_pose(bone)
			matrices.append(skeleton.global_transform * pose * skin.get_bind_pose(j))
			remap.append(_target_for(skeleton, bone, skeleton == body, target_bind))
		var hair_levels: Array = []
		if NEAR_MESH.compact_hair and skeleton == pony.hair_skeleton and skin != null and mi.mesh is ArrayMesh:
			# The authored LOD1 is already selected above when present. On dense exports
			# without one, e.g. Blue Fast, use each stripe's own imported index buffer.
			var node_name := String(mi.name)
			if node_name.ends_with("DevkitMane") or node_name.ends_with("DevkitTail"):
				var indices := 0
				for i in mi.mesh.get_surface_count(): indices += mi.mesh.surface_get_array_index_len(i)
				if indices >= 22000 * 3: hair_levels = SOURCES.stored(mi.mesh)
		for si in mi.mesh.get_surface_count():
			if keep is Array and not (si in keep):
				continue
			var material := mi.get_active_material(si)
			if material == null:
				continue
			# Far faces use neutral gaze, independent of the first instance's live target.
			if material.has_meta("show_iris"):
				material = material.duplicate()
				var side := 0 if material.get_meta("left_eye") else 1
				var angles: Vector2 = pony.eye_motion.surface_angles(side,Vector2.ZERO)
				(material as ShaderMaterial).set_shader_parameter("gaze_uv",pony.head.show_gaze_uv(angles))
				# This duplicate is rigid on the native head and has no CUSTOM0 pose
				# stream. Keep the portrait and iris art in the neutral UV frame.
				if (material as ShaderMaterial).shader == preload("res://world/characters/openpony/show_eyes/iris.gdshader"):
					(material as ShaderMaterial).set_shader_parameter("baked_eye_uv", true)
			var key := material.get_rid()
			if not groups.has(key):
				var kind := _kind(material)
				groups[key] = {"material": material, "eight": false, "parts": [], "kind": kind,
					"tile": _tile_source(material, coat_images) if kind == "merge" else {}}
				if NEAR_MESH.keep_painted_uv(mi.name, material): groups[key]["keep_uv"] = true
				order.append(key)
			# Shared imported meshes are read back once per session, not once per identity.
			var arrays: Array = SOURCES.arrays(mi.mesh, si)
			if skin == null:
				arrays = arrays.duplicate()  # the bones and weights below must not reach the shared copy
				# Synthesise a single full-weight bind on the accessory's matrix.
				var count: int = arrays[Mesh.ARRAY_VERTEX].size()
				var bones := PackedInt32Array()
				var weights := PackedFloat32Array()
				bones.resize(count * 4)
				weights.resize(count * 4)
				for v in count:
					weights[v * 4] = 1.0
				arrays[Mesh.ARRAY_BONES] = bones
				arrays[Mesh.ARRAY_WEIGHTS] = weights
			if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var eight: bool = skin != null and (mi.mesh.surface_get_format(si) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0
			groups[key].eight = groups[key].eight or eight
			var hair_indices: Array = []
			if si < hair_levels.size() and arrays[Mesh.ARRAY_CUSTOM1] == null:
				for level: Array in NEAR_MESH._lods(hair_levels[si]):
					if level[0] <= 0.030: hair_indices = level
			groups[key].parts.append({"arrays": arrays, "eight": eight, "matrices": matrices, "remap": remap, "hair_indices": hair_indices,
				"fit_source": LOD.fit_source(mi), "copy": skeleton == body and skin != null, "primitive": mi.mesh.surface_get_primitive_type(si)})
			if groups[key].has("keep_uv") and mi == body_mesh and mi.mesh is ArrayMesh:
				var stored := SOURCES.stored(mi.mesh)
				if si < stored.size():
					var levels := NEAR_MESH.painted_lods(mi.name, NEAR_MESH._lods(stored[si]))
					if not levels.is_empty(): groups[key].parts[-1]["painted_level"] = levels[0]
	var shadow := {}
	for stride in [4, 8]:
		shadow[stride] = {"vertices": PackedVector3Array(), "bones": PackedInt32Array(),
			"weights": PackedFloat32Array(), "indices": PackedInt32Array()}
	return {"id": _id(pony), "reduce_geometry": _desktop_lod(pony), "join_hull": join_hulls, "groups": groups, "order": order, "into_body": into_body,
		"target_inverse": target_inverse, "pivots": pivots, "shadow": shadow, "eye_plan": _plan_eyes(groups, order, _desktop_lod(pony) and _join_allowed())}


## Main thread: which eye groups share one far surface ([{members, iris}]); marks brows dropped.
static func _plan_eyes(groups: Dictionary, order: Array, join: bool) -> Array:
	var plan: Array = []
	var irises: Array = []
	for key in order:
		var group: Dictionary = groups[key]
		if group.kind != "eye":
			continue
		var material: Material = group.material
		var shader: Shader = (material as ShaderMaterial).shader if material is ShaderMaterial else null
		var path := shader.resource_path if shader != null else ""
		if "brows" in path:
			group["dropped"] = true
			continue
		if material.has_meta("show_iris") and path.ends_with("show_eyes/iris.gdshader"):
			irises.append(key)
			continue
		var signature := _signature(material, [])
		var joined := false
		for entry: Dictionary in plan:
			if not entry.iris and entry.signature == signature:
				entry.members.append(key)
				joined = true
				break
		if not joined:
			plan.append({"members": [key], "iris": false, "signature": signature})
	if join and irises.size() == 2:
		var first := groups[irises[0]].material as ShaderMaterial
		var second := groups[irises[1]].material as ShaderMaterial
		if first.shader == SHOW_IRIS and second.shader == SHOW_IRIS and first.next_pass == null and first.render_priority == 0 \
				and _signature(first, IRIS_SIDE) == _signature(second, IRIS_SIDE):
			plan.append({"members": irises, "iris": true})
	return plan


## What a material draws with: two with equal signatures render the same. Only shader materials
## compare uniform by uniform (`skip` names left out); anything else only equals itself.
static func _signature(material: Material, skip: Array) -> Array:
	var out: Array = [material.get_class(), material.render_priority, material.next_pass]
	var sm := material as ShaderMaterial
	if sm == null or sm.shader == null:
		out.append(material)
		return out
	out.append(sm.shader)
	for uniform: Dictionary in sm.shader.get_shader_uniform_list():
		var name := String(uniform.name)
		if not (name in skip):
			out.append([name, sm.get_shader_parameter(name)])
	return out


## Which native bind a source bone maps to. Body bones map to themselves; OpenPony/hair bones to
## the link pair of their nearest mapped ancestor (face bones → mHead → pony_head).
static func _target_for(skeleton: Skeleton3D, bone: int, is_body: bool, target_bind: Dictionary) -> int:
	if is_body:
		return target_bind.get(skeleton.get_bone_name(bone), 0)
	var b := bone
	while b >= 0:
		var name := skeleton.get_bone_name(b)
		if BONE_MAP.has(name) and target_bind.has(BONE_MAP[name]):
			return target_bind[BONE_MAP[name]]
		b = skeleton.get_bone_parent(b)
	return target_bind.get("pony_hips", 0)


## Worker only. Use the same bind conversion for both passes. Depth-only
## conversion skips the normal and texture work after any imported hair LOD.
static func _skin_group(group: Dictionary, target_inverse: Array[Transform3D], stride: int,
		reduce_geometry: bool, depth_only := false) -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()
	var eye_colors := PackedColorArray()
	var has_uv := true
	var has_normal := true
	var dense_hair := false
	var reduced := false
	for part in group.parts:
		# Remap before either skinning or atlas projection. The source cache is shared
		# with the close mesh. A missing map keeps the original imported hair LOD.
		var arrays: Array = part.arrays
		var level: Array = part.get("hair_indices", [])
		var compact_coat: bool = reduce_geometry and part.has("painted_level")
		if compact_coat:
			level = part.painted_level
		elif reduce_geometry and not group.has("keep_uv"):
			arrays = arrays.duplicate()
			if LOD.reduce(arrays, 2, [], part.fit_source):
				level = []
				reduced = true
		if not level.is_empty() and arrays[Mesh.ARRAY_NORMAL] != null and arrays[Mesh.ARRAY_TEX_UV] != null:
			NEAR_MESH._decode_lods([level])
			var compact := NEAR_MESH.compact_skin(arrays, {1.0: level[1]}, 1.0, 8 if part.eight else 4)
			if not compact.is_empty():
				arrays = compact.arrays
				if compact_coat: reduced = true
				else: dense_hair = true
		var src_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if not depth_only and group.kind == "eye" and arrays[Mesh.ARRAY_COLOR] is PackedColorArray:
			eye_colors.append_array(arrays[Mesh.ARRAY_COLOR])
		var src_normals: Variant = null if depth_only else arrays[Mesh.ARRAY_NORMAL]
		var src_uvs: Variant = null if depth_only else arrays[Mesh.ARRAY_TEX_UV]
		var src_bones = arrays[Mesh.ARRAY_BONES]
		var src_weights = arrays[Mesh.ARRAY_WEIGHTS]
		var src_indices = arrays[Mesh.ARRAY_INDEX]
		var src_stride: int = 8 if part.eight else 4
		var matrices: Array[Transform3D] = part.matrices
		var remap: PackedInt32Array = part.remap
		var copy: bool = part.copy
		var base := vertices.size()
		var count := src_vertices.size()
		for v in count:
			if copy:
				# Native body: already in these binds' space.
				vertices.append(src_vertices[v])
				if src_normals != null: normals.append(src_normals[v])
				else: has_normal = false
			else:
				var position := Vector3.ZERO
				var normal := Vector3.ZERO
				var total := 0.0
				var dominant := 0
				var dominant_weight := -1.0
				for k in src_stride:
					var w: float = src_weights[v * src_stride + k]
					if w <= 0.0:
						continue
					var m: Transform3D = matrices[int(src_bones[v * src_stride + k])]
					position += (m * src_vertices[v]) * w
					if src_normals != null:
						normal += (m.basis * src_normals[v]) * w
					total += w
					if w > dominant_weight:
						dominant_weight = w; dominant = int(src_bones[v * src_stride + k])
				if total > 0.0 and absf(total - 1.0) > 0.001:
					position /= total
				# Into the dominant target bind's space through that bone's current pose.
				var into: Transform3D = target_inverse[remap[dominant]]
				vertices.append(into * position)
				if src_normals != null:
					normals.append((into.basis * normal).normalized())
				else:
					has_normal = false
			if src_uvs != null:
				uvs.append(src_uvs[v])
			else:
				has_uv = false
			for k in stride:
				if k < src_stride:
					var w: float = src_weights[v * src_stride + k]
					bones.append(remap[int(src_bones[v * src_stride + k])] if w > 0.0 else 0)
					weights.append(w)
				else:
					bones.append(0)
					weights.append(0.0)
		if src_indices != null and src_indices.size() > 0:
			for i in src_indices.size():
				indices.append(int(src_indices[i]) + base)
		else:
			for i in count:
				indices.append(i + base)
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = vertices
	if has_normal:
		out[Mesh.ARRAY_NORMAL] = normals
	if has_uv:
		out[Mesh.ARRAY_TEX_UV] = uvs
	# Authored lash blades and the lid liner use COLOR as a cutout mask.
	if eye_colors.size() == vertices.size(): out[Mesh.ARRAY_COLOR] = eye_colors
	out[Mesh.ARRAY_BONES] = bones
	out[Mesh.ARRAY_WEIGHTS] = weights
	out[Mesh.ARRAY_INDEX] = indices
	return {"arrays": out, "dense_hair": dense_hair, "reduced": reduced}


## A colour reduction can take the caster below SHADOW_TRIANGLES before the
## joint-aware pass. It also loses the imported strand indices used for the
## tip weld. Recreate only the changed groups from the same gathered snapshot,
## with the original material boundaries, bind order and weight stride.
static func _skin_all(job: Dictionary) -> void:
	var target_inverse: Array[Transform3D] = job.target_inverse
	var reduce_geometry: bool = job.get("reduce_geometry", false)
	for key in job.order:
		var group: Dictionary = job.groups[key]
		var stride := 8 if group.eight else 4
		var colour := _skin_group(group, target_inverse, stride, reduce_geometry)
		group["out"] = colour.arrays
		group["vertex_count"] = colour.arrays[Mesh.ARRAY_VERTEX].size()
		# Cutout lash cards and invisible brows do not cast opaque rectangles.
		if compact_shadows and group.kind == "eye" and (group.get("dropped", false) or _is_lashes(group.material)):
			continue
		var depth := _skin_group(group, target_inverse, stride, false, true) if colour.reduced else colour
		var arrays: Array = depth.arrays
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var shadow: Dictionary = job.shadow[stride]
		var offset: int = shadow.vertices.size()
		shadow.vertices.append_array(vertices)
		shadow.bones.append_array(bones)
		shadow.weights.append_array(weights)
		var caster := _hair_shadow_indices(vertices, bones, weights, indices, stride) if depth.dense_hair and compact_shadows else indices
		for i in caster.size():
			shadow.indices.append(caster[i] + offset)
	_merge(job)
	# dev 2026-09-26: "add simplified models for the ponies at far FAR distances ... if i can see
	# them off in the distance and SEE the transition youve failed". Continuous index LODs: the
	# engine picks a simpler index set as the pony gets smaller on screen (about one pixel of
	# error), with no separate model to pop to. Worked out here on the worker thread.
	if job.has("merged") and not job.merged.has("lods"):
		job.merged["lods"] = _lods(job.merged.arrays, job.merged.flags)
	# Append both eye surfaces only after the coat index levels are final.
	_merge_eyes(job)
	for key in job.order:
		var group: Dictionary = job.groups[key]
		if not group.has("out") or group.vertex_count == 0 or group.get("merged", false) or group.get("folded", false) or group.get("dropped", false):
			continue
		# Eyes: only the lash rings (2,464 triangles each side) simplify; the iris cards and brows
		# are small and their shaders draw from the UVs, so they stay whole.
		if (group.kind != "eye" or _is_lashes(group.material)) and not group.has("lods"):
			group["lods"] = _lods(group.out, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if group.eight else 0)
	# One shadow surface instead of two: the four-weight part is padded to eight weights (the
	# extra four are zero), so the shadow copy is one draw per cascade, not two.
	var four: Dictionary = job.shadow[4]
	var eight: Dictionary = job.shadow[8]
	if not four.vertices.is_empty() and not eight.vertices.is_empty():
		var offset: int = eight.vertices.size()
		eight.vertices.append_array(four.vertices)
		for v in four.vertices.size():
			for k in 4:
				eight.bones.append(four.bones[v * 4 + k]); eight.weights.append(four.weights[v * 4 + k])
			for k in 4:
				eight.bones.append(0); eight.weights.append(0.0)
		for i in four.indices: eight.indices.append(i + offset)
		job.shadow[4] = {"vertices": PackedVector3Array(), "bones": PackedInt32Array(),
			"weights": PackedFloat32Array(), "indices": PackedInt32Array()}
	for stride in [4, 8]:
		var shadow: Dictionary = job.shadow[stride]
		if shadow.vertices.is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = shadow.vertices
		arrays[Mesh.ARRAY_BONES] = shadow.bones
		arrays[Mesh.ARRAY_WEIGHTS] = shadow.weights
		arrays[Mesh.ARRAY_INDEX] = shadow.indices
		var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if stride == 8 else 0
		if compact_shadows and shadow.indices.size() > SHADOW_TRIANGLES * 3:
			_shadow_buffer(shadow, arrays, flags, stride, job.pivots)
		else:
			shadow["lods"] = _lods(arrays, flags)


## An open strand can end in a tight ring of points. The importer locks every open edge,
## so those nearly coincident tips alone consumed thousands of shadow vertices. For the
## depth pass only, redirect submillimetre duplicates with identical binding to an existing
## corner of the same material. Do not move a vertex or change a single weight.
static func _hair_shadow_indices(vertices: PackedVector3Array, bones: PackedInt32Array, weights: PackedFloat32Array,
		indices: PackedInt32Array, stride: int) -> PackedInt32Array:
	var cells := {}
	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	for i in vertices.size():
		var cell := Vector3i((vertices[i] * 1000.0).round())
		var prior: int = cells.get(cell, -1)
		if prior < 0 or vertices[i].distance_squared_to(vertices[prior]) >= 0.000001:
			cells[cell] = i
			remap[i] = i
			continue
		remap[i] = prior
		for k in stride:
			if bones[i*stride+k] != bones[prior*stride+k] or weights[i*stride+k] != weights[prior*stride+k]:
				remap[i] = i
				break
	var out := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		var a := remap[indices[i]]
		var b := remap[indices[i+1]]
		var c := remap[indices[i+2]]
		if a != b and a != c and b != c:
			out.append(a)
			out.append(b)
			out.append(c)
	return out if not out.is_empty() else indices


## A depth-only surface has no normal stream. Leaving it empty makes the importer infer a
## triangle normal for each index and then use it as a per-vertex attribute. That gives
## unrelated triangles a say in the silhouette. Supply a constant normal and a temporary
## colour encoding the weighted joint location instead. Keep weight changes at knees, the
## neck and tail bends important to the simplifier. Neither attribute reaches the GPU.
static func _shadow_buffer(shadow: Dictionary, arrays: Array, flags: int, stride: int, pivots: PackedVector3Array) -> void:
	var normals := PackedVector3Array()
	normals.resize(shadow.vertices.size())
	normals.fill(Vector3.UP)
	var joints := PackedColorArray()
	var bones: PackedInt32Array = shadow.bones
	var weights: PackedFloat32Array = shadow.weights
	joints.resize(normals.size())
	for i in normals.size():
		var center := Vector3.ZERO
		for k in range(i * stride, (i + 1) * stride):
			if weights[k] > 0.0:
				center += pivots[bones[k]] * weights[k]
		center *= 0.3
		joints[i] = Color(center.x, center.y, center.z)
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = joints
	var levels := _lods(arrays, flags)
	arrays[Mesh.ARRAY_NORMAL] = null
	arrays[Mesh.ARRAY_COLOR] = null
	shadow["lods"] = levels
	var cut := 0.0
	var count: int = shadow.indices.size()
	for edge: float in levels:
		var n: int = levels[edge].size()
		if n < 3 * 1800 or edge > 0.045: continue
		if (count > SHADOW_TRIANGLES * 3 and n < count) or (count < n and n <= SHADOW_TRIANGLES * 3):
			cut = edge
			count = n
	if cut <= 0.0: return
	var compact := NEAR_MESH.compact_skin(arrays, levels, cut, stride)
	if compact.is_empty(): return
	var packed: Array = compact.arrays
	shadow.vertices = packed[Mesh.ARRAY_VERTEX]
	shadow.bones = packed[Mesh.ARRAY_BONES]
	shadow.weights = packed[Mesh.ARRAY_WEIGHTS]
	shadow.indices = packed[Mesh.ARRAY_INDEX]
	shadow.lods = compact.lods


static func _is_lashes(material: Material) -> bool:
	return material is ShaderMaterial and (material as ShaderMaterial).shader != null \
		and "lashes" in (material as ShaderMaterial).shader.resource_path


## Index LODs for one surface ({lod size: indices}), as Godot's importer makes them for GLBs.
static func _lods(arrays: Array, flags: int) -> Dictionary:
	var out := {}
	if (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() < 3 * 400:
		return out   # small surfaces stay whole
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, null, "", flags)
	importer.generate_lods(60.0, 25.0, [])
	for i in importer.get_surface_lod_count(0):
		out[importer.get_surface_lod_size(0, i)] = importer.get_surface_lod_indices(0, i)
	return out


## Main thread: the shadows-only proxy, one surface per bone-weight stride.
static func _assemble_shadow(job: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.resource_name = "shadow_" + String(job.id)
	for stride in [4, 8]:
		var shadow: Dictionary = job.shadow[stride]
		if shadow.vertices.is_empty():
			continue
		var out: Array = []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = shadow.vertices
		out[Mesh.ARRAY_BONES] = shadow.bones
		out[Mesh.ARRAY_WEIGHTS] = shadow.weights
		out[Mesh.ARRAY_INDEX] = shadow.indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], shadow.get("lods", {}),
			Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if stride == 8 else 0)
	return mesh


## Main thread: ArrayMesh with one surface per material. Materials are shared with the rigs,
## hull pass included, so a far mare keeps the show outline (two passes per surface).
## Potato tier: the merged far mesh (42 k triangles) gets generated LODs, so Godot's
## mesh_lod_threshold draws a fraction of it past a few metres (quality.gd far_mesh_lods).
static func _with_lods(mesh: ArrayMesh) -> ArrayMesh:
	var quality: Node = Engine.get_main_loop().root.get_node_or_null("/root/Quality") if Engine.get_main_loop() is SceneTree else null
	if quality == null or not bool(quality.get_value("far_mesh_lods", false)): return mesh
	var importer := ImporterMesh.new()
	for s in mesh.get_surface_count():
		importer.add_surface(mesh.surface_get_primitive_type(s), mesh.surface_get_arrays(s), [], {}, mesh.surface_get_material(s), mesh.surface_get_name(s), mesh.surface_get_format(s))
	importer.generate_lods(25.0, 60.0, [])
	var out: ArrayMesh = importer.get_mesh()
	out.custom_aabb = mesh.custom_aabb
	return out

static func _assemble(job: Dictionary) -> ArrayMesh:
	var mesh := _assemble_raw(job)
	# The low quality pass would regenerate the entire index buffer, including the paint.
	return mesh if job.has("painted_lods") else _with_lods(mesh)

static func _assemble_raw(job: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.resource_name = "far_" + String(job.id)
	if job.has("merged"):
		var merged: Dictionary = job.merged
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, merged.arrays, [], merged.get("lods", {}), merged.flags)
		mesh.surface_set_material(0, _merged_material(merged))
	for key in job.order:
		var group: Dictionary = job.groups[key]
		if not group.has("out") or group.vertex_count == 0 or group.kind == "eye" or group.get("merged", false):
			continue
		var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if group.eight else 0
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, group.out, [], group.get("lods", {}), flags)
		mesh.surface_set_material(mesh.get_surface_count() - 1, group.material)
	return mesh


## Main thread: the eye surfaces (iris, brows, lashes) with their own materials.
static func _assemble_eyes(job: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.resource_name = "far_eyes_" + String(job.id)
	for key in job.order:
		var group: Dictionary = job.groups[key]
		if group.kind != "eye" or not group.has("out") or group.vertex_count == 0 or group.get("folded", false) or group.get("dropped", false):
			continue
		var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if group.eight else 0
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, group.out, [], group.get("lods", {}), flags)
		mesh.surface_set_material(mesh.get_surface_count() - 1, group.material)
	return mesh


## Worker thread. The double-sided lashes only merge with identical materials.
## Their clipping and dynamic uniforms remain on the original material.
static func _merge_eyes(job: Dictionary) -> void:
	for entry: Dictionary in job.get("eye_plan", []):
		var parts: Array = []
		for key in entry.members:
			var group: Dictionary = job.groups[key]
			if group.has("out") and group.vertex_count > 0:
				parts.append(group)
		if parts.size() < 2:
			continue
		if entry.iris:
			if parts.size() == 2 and job.has("merged"):
				_append_irises(job.merged, parts, job.join_hull)
			continue
		# Only surfaces with the same attributes fold together.
		var first: Array = parts[0].out
		var same := true
		for group: Dictionary in parts:
			var arrays: Array = group.out
			if (arrays[Mesh.ARRAY_NORMAL] == null) != (first[Mesh.ARRAY_NORMAL] == null) or (arrays[Mesh.ARRAY_TEX_UV] == null) != (first[Mesh.ARRAY_TEX_UV] == null):
				same = false
		if not same:
			continue
		# Lash rings keep each eye's own index LODs (paired level by level below), so the folded
		# ring simplifies exactly as the two did.
		var part_lods: Array = []
		if _is_lashes(parts[0].material):
			for group: Dictionary in parts:
				part_lods.append(_lods(group.out, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if group.eight else 0))
		var bases: Array = []
		var eight: bool = parts.any(func(g): return g.eight)
		var stride := 8 if eight else 4
		var vertices := PackedVector3Array(); var normals := PackedVector3Array(); var uvs := PackedVector2Array()
		var eye_colors := PackedColorArray()
		var bones := PackedInt32Array(); var weights := PackedFloat32Array()
		var indices := PackedInt32Array()
		for p in parts.size():
			var src: Array = parts[p].out
			var src_stride := 8 if parts[p].eight else 4
			var src_bones: PackedInt32Array = src[Mesh.ARRAY_BONES]
			var src_weights: PackedFloat32Array = src[Mesh.ARRAY_WEIGHTS]
			var src_indices: PackedInt32Array = src[Mesh.ARRAY_INDEX]
			var base := vertices.size()
			bases.append(base)
			var src_vertices: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
			var count := src_vertices.size()
			vertices.append_array(src_vertices)
			if src[Mesh.ARRAY_COLOR] != null: eye_colors.append_array(src[Mesh.ARRAY_COLOR])
			if src[Mesh.ARRAY_NORMAL] != null: normals.append_array(src[Mesh.ARRAY_NORMAL])
			if src[Mesh.ARRAY_TEX_UV] != null: uvs.append_array(src[Mesh.ARRAY_TEX_UV])
			for v in count:
				for k in stride:
					bones.append(src_bones[v * src_stride + k] if k < src_stride else 0)
					weights.append(src_weights[v * src_stride + k] if k < src_stride else 0.0)
			for i in src_indices.size():
				indices.append(src_indices[i] + base)
		var out: Array = []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = vertices
		if first[Mesh.ARRAY_NORMAL] != null: out[Mesh.ARRAY_NORMAL] = normals
		if first[Mesh.ARRAY_TEX_UV] != null: out[Mesh.ARRAY_TEX_UV] = uvs
		if eye_colors.size() == vertices.size(): out[Mesh.ARRAY_COLOR] = eye_colors
		out[Mesh.ARRAY_BONES] = bones
		out[Mesh.ARRAY_WEIGHTS] = weights
		out[Mesh.ARRAY_INDEX] = indices
		var into: Dictionary = parts[0]
		into["out"] = out
		into["vertex_count"] = vertices.size()
		into["eight"] = eight
		if not part_lods.is_empty():
			into["lods"] = _paired_lods(part_lods, bases)
		for p in range(1, parts.size()):
			parts[p]["folded"] = true


## Index LODs of folded surfaces from each one's own LODs ({size: indices} per part, offset by
## its vertex base): level n joins every part's level n (its last when it has fewer) at the
## largest of their sizes, so no part drops detail earlier than it did alone.
static func _paired_lods(part_lods: Array, bases: Array) -> Dictionary:
	var levels: Array = []
	var count := 0
	for lods: Dictionary in part_lods:
		if lods.is_empty():
			return {}
		var sizes: Array = lods.keys()
		sizes.sort()
		levels.append(sizes)
		count = maxi(count, sizes.size())
	var out := {}
	for level in count:
		var size := 0.0
		var indices := PackedInt32Array()
		for p in part_lods.size():
			var sizes: Array = levels[p]
			var key: float = sizes[mini(level, sizes.size() - 1)]
			size = maxf(size, key)
			var part: PackedInt32Array = part_lods[p][key]
			var base: int = bases[p]
			for i in part.size():
				indices.append(part[i] + base)
		if not out.has(size):
			out[size] = indices
	return out


## A skinned outline is the same set of vertices offset in the shader.
## Repeat the attributes, then reverse each existing triangle. The original
## index thresholds, primitive order and first corner all stay intact.
static func _with_hull(indices: PackedInt32Array, base: int) -> PackedInt32Array:
	var result := indices.duplicate()
	var j := indices.size()
	result.resize(j * 2)
	for i in range(0, indices.size(), 3):
		result[j] = base + indices[i]
		result[j + 1] = base + indices[i + 2]
		result[j + 2] = base + indices[i + 1]
		j += 3
	return result


static func _append_hull(merged: Dictionary, base: int) -> void:
	var arrays: Array = merged.arrays
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR,
			Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		var initial: Variant = arrays[slot]
		arrays[slot].append_array(initial)
	arrays[Mesh.ARRAY_INDEX] = _with_hull(arrays[Mesh.ARRAY_INDEX], base)
	for edge in merged.lods:
		merged.lods[edge] = _with_hull(merged.lods[edge], base)
	merged["integrated_hull"] = true


## Neutral UVs stay in their original frame. The outline reads zero width
## from CUSTOM0 on both eyes. Unknown streams keep the independent draws.
static func _append_irises(merged: Dictionary, parts: Array, join_hull: bool) -> void:
	var stride := 8 if int(merged.flags) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS else 4
	for group: Dictionary in parts:
		var src: Array = group.out
		if src[Mesh.ARRAY_NORMAL] == null or src[Mesh.ARRAY_TEX_UV] == null or (group.eight and stride < 8):
			return
	var arrays: Array = merged.arrays
	var tags := PackedVector2Array()
	var body_count: int = arrays[Mesh.ARRAY_VERTEX].size()
	tags.resize(body_count)
	tags.fill(Vector2.ZERO)
	if join_hull:
		_append_hull(merged, body_count)
		var shell := PackedVector2Array()
		shell.resize(body_count)
		shell.fill(Vector2(3.0, 0.0))
		tags.append_array(shell)
		body_count += shell.size()
	var joints := PackedInt32Array()
	var influences := PackedFloat32Array()
	var indices := PackedInt32Array()
	for side in parts.size():
		var group: Dictionary = parts[side]
		var src: Array = group.out
		var base := tags.size()
		var count: int = group.vertex_count
		var src_stride := 8 if group.eight else 4
		for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
			arrays[slot].append_array(src[slot])
		var bones: PackedInt32Array = src[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = src[Mesh.ARRAY_WEIGHTS]
		for v in count:
			tags.append(Vector2(side + 1, 0))
			for k in stride:
				joints.append(bones[v * src_stride + k] if k < src_stride else 0)
				influences.append(weights[v * src_stride + k] if k < src_stride else 0.0)
		for i: int in src[Mesh.ARRAY_INDEX]: indices.append(base + i)
		group["folded"] = true
	arrays[Mesh.ARRAY_TEX_UV2] = tags
	arrays[Mesh.ARRAY_BONES].append_array(joints)
	arrays[Mesh.ARRAY_WEIGHTS].append_array(influences)
	var colors := PackedColorArray()
	colors.resize(tags.size() - body_count)
	colors.fill(Color.WHITE)
	arrays[Mesh.ARRAY_COLOR].append_array(colors)
	var clear := PackedByteArray()
	clear.resize(colors.size() * 4)
	clear.fill(0)
	for slot in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1]:
		arrays[slot].append_array(clear)
	arrays[Mesh.ARRAY_INDEX].append_array(indices)
	for level in merged.lods:
		merged.lods[level].append_array(indices)
	merged["iris_pair"] = [parts[0].material, parts[1].material]


## Main thread. The shared iris parameters still come from the live material.
## Projection into the head frame is unnecessary on already-baked eyes.
static func _bind_irises(material: ShaderMaterial, a: ShaderMaterial, b: ShaderMaterial) -> void:
	for uniform: Dictionary in a.shader.get_shader_uniform_list():
		var name := String(uniform.name)
		if name in ["eye_rest_from_pose", "iris_projection", "baked_eye_uv"]: continue
		var value: Variant = a.get_shader_parameter(name)
		if value != null: material.set_shader_parameter(name, value)
	for name: String in IRIS_SIDE:
		var value: Variant = b.get_shader_parameter(name)
		if value != null: material.set_shader_parameter(name + "_b", value)


## "eye": iris/brows/lashes (procedural shaders, kept apart); "merge": cel-shaded or standard
## surfaces baked into the atlas; "other": anything else, kept as its own surface.
static func _kind(material: Material) -> String:
	if material.has_meta("show_iris"): return "eye"
	if material is ShaderMaterial:
		var shader: Shader = (material as ShaderMaterial).shader
		var path := shader.resource_path if shader != null else ""
		if path.ends_with("iris.gdshader") or "brows" in path or "lashes" in path: return "eye"
		if "cel-shader" in path: return "merge"
		return "other"
	if material is BaseMaterial3D: return "merge"
	return "other"


static func _param(material: ShaderMaterial, name: String, fallback: Variant) -> Variant:
	var value: Variant = material.get_shader_parameter(name)
	if value == null and material.shader != null:
		value = RenderingServer.shader_get_parameter_default(material.shader.get_rid(), name)
	return fallback if value == null else value


## Main thread: what one source material looks like, for its atlas tile and vertex attributes.
static func _tile_source(material: Material, coat_images := {}) -> Dictionary:
	var info := {"color": Color.WHITE, "image": null, "shade": Color(0, 0, 0, 0), "alpha": false, "palette": [],
		"line": Color.BLACK, "line_shade": Color(0, 0, 0, 0), "width": 0.0, "eye_socket_mask": false,
		"specular": Color(0.3, 0.3, 0.3, 0.5), "fresnel": Color(0.2, 0.2, 0.2, 0.3)}
	if material is ShaderMaterial:
		var sm := material as ShaderMaterial
		info.color = _param(sm, "color", Color.WHITE)
		info.shade = _param(sm, "shadow_color", Color(0, 0, 0, 0))
		info.specular = _param(sm, "specular", info.specular)
		info.fresnel = _param(sm, "fresnel", info.fresnel)
		var texture: Variant = sm.get_shader_parameter("base_texture")
		if texture is Texture2D and sm.has_meta(&"far_coat"):
			if not coat_images.has(texture): coat_images[texture] = SOURCES.image(texture)
			info.image = coat_images[texture]
			# Only the unmodulated surfaces can share a tile. Lip and nostril tints bake separately.
			if info.image != null and info.color == Color.WHITE: info["far_coat"] = true
		elif texture is Texture2D:
			info.image = SOURCES.image(texture)
		info.alpha = sm.shader != null and "cutout" in sm.shader.resource_path
		if bool(_param(sm, "replace_texture_palette", false)):
			info.palette = [_param(sm, "texture_palette_source_a", Color.BLACK), _param(sm, "texture_palette_source_b", Color.WHITE),
				_param(sm, "texture_palette_a", Color.BLACK), _param(sm, "texture_palette_b", Color.WHITE)]
		var hull := sm.next_pass as ShaderMaterial
		if hull != null and hull.shader != null and hull.shader.resource_path.ends_with("cel-outline-lit.gdshader"):
			info.line = _param(hull, "color", Color.BLACK)
			info.line_shade = _param(hull, "shadow_color", Color(0, 0, 0, 0))
			info.width = float(_param(hull, "outline_width", 0.0035))
			info.eye_socket_mask = bool(_param(hull, "native_eye_socket_mask", false))
	elif material is BaseMaterial3D:
		var bm := material as BaseMaterial3D
		info.color = bm.albedo_color
		if bm.albedo_texture != null: info.image = SOURCES.image(bm.albedo_texture)
		info.alpha = bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
	return info


## Worker thread: bake every "merge" group into one surface and the atlas image.
static func _merge(job: Dictionary) -> void:
	var tiles: Array = []
	var coats := {}
	for key in job.order:
		var group: Dictionary = job.groups[key]
		if group.kind == "merge" and group.has("out") and group.vertex_count > 0:
			tiles.append(group)
			if group.tile.get("far_coat", false): coats[group.tile.image] = null
	if tiles.is_empty():
		return
	var rows := ceili(float(tiles.size()) / ATLAS_COLUMNS)
	# The normal 56 usable pixels lose narrow stripes. Give each painted coat one
	# full-width tile, shared by both sides of the face, snout and ears.
	var width := TILE * ATLAS_COLUMNS
	var atlas := Image.create(width, TILE * rows + width * coats.size(), false, Image.FORMAT_RGBA8)
	var size := Vector2(atlas.get_width(), atlas.get_height())
	var eight: bool = tiles.any(func(g): return g.eight)
	var stride := 8 if eight else 4
	var vertices := PackedVector3Array(); var normals := PackedVector3Array(); var uvs := PackedVector2Array()
	var bones := PackedInt32Array(); var weights := PackedFloat32Array(); var indices := PackedInt32Array()
	var colors := PackedColorArray(); var line := PackedByteArray(); var line_tone := PackedByteArray()
	var painted := PackedInt32Array()
	var ordinary := PackedInt32Array()
	var alpha := false
	var first: Dictionary = tiles[0].tile
	for t in tiles.size():
		var group: Dictionary = tiles[t]
		var info: Dictionary = group.tile
		alpha = alpha or bool(info.alpha)
		var cell := Vector2i(t % ATLAS_COLUMNS, t / ATLAS_COLUMNS) * TILE
		var inner := float(TILE - 2 * TILE_PAD)
		if info.get("far_coat", false):
			if coats[info.image] == null:
				var start := Vector2i(0, rows * TILE)
				coats[info.image] = start
				atlas.blit_rect(_tile_image(info, width), Rect2i(0, 0, width, width), start)
				rows += ATLAS_COLUMNS
			cell = coats[info.image]
			inner = float(width - 2 * TILE_PAD)
		else:
			atlas.blit_rect(_tile_image(info), Rect2i(0, 0, TILE, TILE), cell)
		var fill := (info.color as Color).srgb_to_linear()
		var shade := (info.shade as Color).srgb_to_linear()
		var tone := Color(_ratio(shade.r, fill.r), _ratio(shade.g, fill.g), _ratio(shade.b, fill.b), (info.shade as Color).a)
		var line_fill := (info.line as Color).srgb_to_linear()
		var line_shade := (info.line_shade as Color).srgb_to_linear()
		var src: Array = group.out
		var src_vertices: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var src_normals: Variant = src[Mesh.ARRAY_NORMAL]
		var src_uvs: Variant = src[Mesh.ARRAY_TEX_UV]
		var src_bones: PackedInt32Array = src[Mesh.ARRAY_BONES]
		var src_weights: PackedFloat32Array = src[Mesh.ARRAY_WEIGHTS]
		var src_stride := 8 if group.eight else 4
		var base := vertices.size()
		for v in src_vertices.size():
			vertices.append(src_vertices[v])
			normals.append(src_normals[v] if src_normals != null else Vector3.UP)
			var uv: Vector2 = (src_uvs[v] as Vector2).clamp(Vector2.ZERO, Vector2.ONE) if src_uvs != null else Vector2(0.5, 0.5)
			uvs.append((Vector2(cell) + Vector2(TILE_PAD, TILE_PAD) + uv * inner) / size)
			for k in stride:
				bones.append(src_bones[v * src_stride + k] if k < src_stride else 0)
				weights.append(src_weights[v * src_stride + k] if k < src_stride else 0.0)
			colors.append(tone)
			# Atlas UVs lose the native socket region. Bake its zero hull width
			# before remapping; keep the authored eyelash rim in the eye mesh.
			var socket := bool(info.eye_socket_mask) and uv.x >= .480 and uv.x <= .610 and uv.y >= .690 and uv.y <= .820
			line.append_array([_byte(line_fill.r), _byte(line_fill.g), _byte(line_fill.b), 0 if socket else _byte(float(info.width) / 0.01)])
			line_tone.append_array([_byte(_ratio(line_shade.r, line_fill.r)), _byte(_ratio(line_shade.g, line_fill.g)),
				_byte(_ratio(line_shade.b, line_fill.b)), _byte((info.line_shade as Color).a)])
		var src_indices: PackedInt32Array = src[Mesh.ARRAY_INDEX]
		var first_index := indices.size()
		for i in src_indices.size():
			indices.append(src_indices[i] + base)
		if not coats.is_empty():
			if group.has("keep_uv"): painted.append_array(indices.slice(first_index))
			else: ordinary.append_array(indices.slice(first_index))
		group["merged"] = true
	atlas.generate_mipmaps()
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = vertices
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_TEX_UV] = uvs
	out[Mesh.ARRAY_COLOR] = colors
	out[Mesh.ARRAY_CUSTOM0] = line
	out[Mesh.ARRAY_CUSTOM1] = line_tone
	out[Mesh.ARRAY_BONES] = bones
	out[Mesh.ARRAY_WEIGHTS] = weights
	out[Mesh.ARRAY_INDEX] = indices
	var flags: int = (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	if eight: flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
	job["merged"] = {"arrays": out, "flags": flags, "atlas": atlas, "alpha": alpha,
		"specular": first.specular, "fresnel": first.fresnel}
	if not painted.is_empty():
		# Keep the painted triangles intact at every distance. All other parts
		# keep the generated index levels and still draw in this same surface.
		var source := out.duplicate()
		source[Mesh.ARRAY_INDEX] = ordinary
		var lods := _lods(source, flags)
		for edge in lods:
			var level: PackedInt32Array = lods[edge]
			level.append_array(painted)
			lods[edge] = level
		job.merged["lods"] = lods
		job["painted_lods"] = true


## shade / fill per channel, halved into 0..1 (the shaders double it back).
static func _ratio(shade: float, fill: float) -> float:
	return clampf(shade / maxf(fill, 0.0001), 0.0, 2.0) * 0.5


static func _byte(value: float) -> int:
	return clampi(roundi(value * 255.0), 0, 255)


## One atlas tile: the source texture shrunk to the tile (edge pixels repeated into the padding
## so mipmaps do not bleed), times the material colour, as a linear product stored in sRGB.
static func _tile_image(info: Dictionary, side := TILE) -> Image:
	var inner := side - 2 * TILE_PAD
	var source: Image = null
	if info.image != null:
		source = (info.image as Image).duplicate()
		if source.is_compressed(): source.decompress()
		source.convert(Image.FORMAT_RGBA8)
		source.clear_mipmaps()
		while source.get_width() >= inner * 2 and source.get_height() >= inner * 2:
			source.shrink_x2()
		source.resize(inner, inner, Image.INTERPOLATE_BILINEAR)
	if side != TILE:
		# Painted coats already contain their final colour. Only pad the borders in script.
		var sheet := Image.create(side, side, false, Image.FORMAT_RGBA8)
		sheet.blit_rect(source, Rect2i(0, 0, inner, inner), Vector2i(TILE_PAD, TILE_PAD))
		for i in side:
			var at := clampi(i - TILE_PAD, 0, inner - 1)
			for p in TILE_PAD:
				sheet.set_pixel(i, p, source.get_pixel(at, 0))
				sheet.set_pixel(i, side - 1 - p, source.get_pixel(at, inner - 1))
				sheet.set_pixel(p, i, source.get_pixel(0, at))
				sheet.set_pixel(side - 1 - p, i, source.get_pixel(inner - 1, at))
		return sheet
	var color := (info.color as Color).srgb_to_linear()
	var palette: Array = info.palette
	var tile := Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	for y in TILE:
		for x in TILE:
			var texel := source.get_pixel(clampi(x - TILE_PAD, 0, inner - 1), clampi(y - TILE_PAD, 0, inner - 1)) if source != null else Color.WHITE
			var rgb := Color(texel.r, texel.g, texel.b).srgb_to_linear()
			if not palette.is_empty():
				var a := (palette[0] as Color).srgb_to_linear(); var b := (palette[1] as Color).srgb_to_linear()
				var axis := Vector3(b.r - a.r, b.g - a.g, b.b - a.b)
				var blend := clampf(Vector3(rgb.r - a.r, rgb.g - a.g, rgb.b - a.b).dot(axis) / maxf(axis.dot(axis), 0.000001), 0.0, 1.0)
				rgb = (palette[2] as Color).srgb_to_linear().lerp((palette[3] as Color).srgb_to_linear(), blend)
			var out := Color(rgb.r * color.r, rgb.g * color.g, rgb.b * color.b).linear_to_srgb()
			out.a = texel.a * color.a
			tile.set_pixel(x, y, out)
	return tile


## Main thread: the merged surface's material, outline hull chained as next_pass.
static func _merged_material(merged: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = FAR_IRIS_SHADER if merged.has("iris_pair") else FAR_SHADER
	if merged.has("iris_pair"): _bind_irises(material, merged.iris_pair[0], merged.iris_pair[1])
	material.set_shader_parameter("atlas", ImageTexture.create_from_image(merged.atlas))
	material.set_shader_parameter("alpha_test", merged.alpha)
	material.set_shader_parameter("specular", merged.specular)
	material.set_shader_parameter("fresnel", merged.fresnel)
	if merged.has("integrated_hull"): return material
	var hull := ShaderMaterial.new()
	hull.shader = FAR_OUTLINE_SHADER
	hull.set_shader_parameter("specular", merged.specular)
	hull.set_shader_parameter("fresnel", merged.fresnel)
	material.next_pass = hull
	return material
