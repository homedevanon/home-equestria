extends Node
## Far pony impostors (dev 2026-10-23: "impostor ponies from 100m away" ... "80m on very low, 100 on
## low, 120m on medium, 150 on high, 250 on ultra and have an unlimited"; "swapping between a
## midwalk frame and a stand frame"). Past the impostor distance a FAR-tier pony shows one
## camera-facing quad (pony_impostor.gdshader, 2 triangles, 1 draw) instead of her far mesh.
##
## The atlas is baked once per identity, after her far mesh exists (hybrid_far_mesh.gd): a copy of
## her skeleton posed from her own baked "stand" clip and the "walk" clip a quarter in (mid-stride),
## photographed from FRAMES sides in an isolated world, one camera shot per frame, a pony at a time.
## Lit flat from the front so the scene's own light shades the quad, as it shades everything else.
## Distance: Settings "video/pony_impostors" ("preset" = the quality tier's pony_impostor_from;
## 0 = never).
const FRAMES := 8
const CELL := 96
const PITCH := deg_to_rad(-8.0)
const SHADER := preload("res://world/characters/hybrid_mare/pony_impostor.gdshader")
const FAR_MESH := preload("res://world/characters/hybrid_mare/hybrid_far_mesh.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const RT := preload("res://world/perf/render_thread.gd")
const NAME := "PonyImpostors"

## Disk copies of finished atlases, beside the far meshes they were photographed from. In memory only,
## every session photographed every identity again: 32 to 60 frames each, one pony at a time, for the
## first minutes of play and after each new face. A copy is used while the far mesh file, the two
## poses, her size and this script are the ones it was made with. Rollback: DISK_CACHE = false, or
## `--impostor-disk=off`.
const DISK_CACHE := true
static var _disk_on := DISK_CACHE and "--impostor-disk=off" not in OS.get_cmdline_user_args()
static var _script_stamp := ""
static var baked := 0       # photographed this session (labs)
static var from_disk := 0   # taken from disk this session (labs)

static var atlases: Dictionary = {}   # identity id -> {"material": ShaderMaterial, "size": Vector2, "foot": float}
static var _quad: ArrayMesh
var _queue: Array = []                # geometry key and weak actor per waiting request
var _queued: Dictionary = {}          # identity id -> true while queued or baking
var _busy := false

## The node that bakes atlases; created under the tree root on first use.
static func bank(tree: SceneTree) -> Node:
	var found := tree.root.get_node_or_null(NAME)
	if found == null:
		found = (load("res://world/characters/hybrid_mare/pony_impostors.gd") as GDScript).new()
		found.name = NAME
		tree.root.add_child(found)
	return found

## Impostor hand-over distance in metres; 0 when impostors are off ("Unlimited").
## Asked by every far pony; read once a frame.
static func distance() -> float:
	var frame := Engine.get_process_frames()
	if frame != _distance_frame:
		_distance_frame = frame
		_distance = _read_distance()
	return _distance

static var _distance := 0.0
static var _distance_frame := -1

static func _read_distance() -> float:
	var settings: Node = Engine.get_main_loop().root.get_node_or_null("Settings") if Engine.get_main_loop() is SceneTree else null
	var chosen: Variant = settings.get_value("video/pony_impostors") if settings != null else "preset"
	if str(chosen) == "preset" or chosen == null:
		var quality: Node = Engine.get_main_loop().root.get_node_or_null("Quality")
		return float(quality.get_value("pony_impostor_from", 150.0)) if quality != null else 150.0
	return float(chosen)

static func quad() -> ArrayMesh:
	if _quad != null: return _quad
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(-0.5, 0.0), Vector2(0.5, 0.0), Vector2(0.5, 1.0), Vector2(-0.5, 0.0), Vector2(0.5, 1.0), Vector2(-0.5, 1.0)]
	for c: Vector2 in corners:
		st.set_uv(Vector2(c.x + 0.5, 1.0 - c.y)); st.set_normal(Vector3.BACK)
		st.add_vertex(Vector3(c.x, c.y, 0.0))
	_quad = st.commit()
	# The shader turns and places the quad; give culling a box she always fits in.
	_quad.custom_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 5, 6))
	return _quad

## The identity's atlas entry, or {} while it is being baked (queues the bake).
func atlas_for(pony: Node3D) -> Dictionary:
	var id := FAR_MESH._id(pony)
	if atlases.has(id): return atlases[id]
	if not _queued.has(id) and FAR_MESH.cached(pony) != null:
		_queued[id] = true
		_queue.append([id,weakref(pony)])
		if not _busy: _bake_next()
	return {}

func _bake_next() -> void:
	_busy = true
	while not _queue.is_empty():
		var queued: Array = _queue.pop_front()
		var id: String = queued[0]
		var pony: Node3D = queued[1].get_ref()
		if not is_instance_valid(pony) or not pony.is_inside_tree() or FAR_MESH._id(pony)!=id:
			_queued.erase(id)
			continue
		var made_of := _made_of(pony, id)
		# The first identity of a session is always photographed: that builds the studio and its
		# pipelines behind the loading cover (game_loading.gd counts on it), not at the first new face in play.
		var entry := {}
		if not atlases.is_empty(): entry = await _read_disk(id, made_of)
		if entry.is_empty() and is_inside_tree() and is_instance_valid(pony) and pony.is_inside_tree():
			entry = await _bake(pony, _disk_path(id) if not made_of.is_empty() else "", made_of)
		# A cancelled frame resumes inside tree_exiting. The parent can still
		# report true after its studio camera has already left the tree.
		if SHUTDOWN.active or not is_inside_tree() or (not _rig.is_empty() and (not is_instance_valid(_rig.camera) or not _rig.camera.is_inside_tree())):
			_queue.clear()
			_queued.clear()
			_busy = false
			return
		if not entry.is_empty(): atlases[id] = entry
		_queued.erase(id)
	_busy = false

static func _disk_path(id: String) -> String:
	if _script_stamp.is_empty():
		_script_stamp = FileAccess.get_md5("res://world/characters/hybrid_mare/pony_impostors.gd").substr(0, 8)
		if _script_stamp.is_empty(): _script_stamp = "game"   # an exported game changes it with its version, in the far stamp
	return FAR_MESH._disk_path(id, "atlas_" + _script_stamp).get_basename() + ".bin"

## The two poses that are photographed, as a sum: a new bake of the clips makes new pictures.
static var _pose_sums := {}   # library instance -> sum
static func _pose_sum(library: AnimationLibrary) -> String:
	var known := library.get_instance_id()
	if _pose_sums.has(known): return _pose_sums[known]
	var sum := HashingContext.new()
	sum.start(HashingContext.HASH_MD5)
	for p: Array in [["stand", 0.0], ["walk" if library.has_animation("walk") else "stand", 0.25]]:
		var clip := library.get_animation(p[0])
		var time: float = clip.length * float(p[1])
		for track in clip.get_track_count():
			var value: Variant = null
			match clip.track_get_type(track):
				Animation.TYPE_ROTATION_3D: value = clip.rotation_track_interpolate(track, time)
				Animation.TYPE_POSITION_3D: value = clip.position_track_interpolate(track, time)
				Animation.TYPE_SCALE_3D: value = clip.scale_track_interpolate(track, time)
			sum.update(var_to_bytes([String(clip.track_get_path(track)), value]))
	_pose_sums[known] = sum.finish().hex_encode().substr(0, 12)
	return _pose_sums[known]

## What this identity's pictures are made of: her far mesh file, those two poses and her size.
## "" = keep no copy.
static func _made_of(pony: Node3D, id: String) -> String:
	if not _disk_on: return ""
	var far := FAR_MESH._disk_path(id, "far")
	var library: AnimationLibrary = pony.get("_baked")
	var skeleton: Skeleton3D = pony.get("skeleton")
	if library == null or skeleton == null or not library.has_animation("stand") or not FileAccess.file_exists(far): return ""
	var size: Vector3 = (pony.global_transform.affine_inverse() * skeleton.global_transform).basis.get_scale().snappedf(0.01)
	return "%d:%d:%s:%s" % [FileAccess.get_modified_time(far), FileAccess.get_size(far), _pose_sum(library), size]

## The saved atlas, read and unpacked on a worker; {} when there is none that fits.
func _read_disk(id: String, made_of: String) -> Dictionary:
	if made_of.is_empty() or not FileAccess.file_exists(_disk_path(id)): return {}
	var box := {}
	var task := WorkerThreadPool.add_task(_unpack.bind(_disk_path(id), made_of, box), false, "Impostor atlas read")
	while not WorkerThreadPool.is_task_completed(task):
		if not await SHUTDOWN.frame(self): break
	WorkerThreadPool.wait_for_task_completion(task)
	if not box.has("image") or SHUTDOWN.active or not is_inside_tree(): return {}
	from_disk += 1
	return _entry(box.image, box.side, box.foot)

static func _unpack(path: String, made_of: String, box: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return
	var saved: Variant = file.get_var()
	if not saved is Dictionary or saved.get("made_of") != made_of or not saved.get("pixels") is PackedByteArray: return
	var bytes := CELL * FRAMES * CELL * 2 * 4
	var pixels: PackedByteArray = (saved.pixels as PackedByteArray).decompress(bytes, FileAccess.COMPRESSION_ZSTD)
	if pixels.size() != bytes or not saved.get("side") is float or not saved.get("foot") is float: return
	var image := Image.create_from_data(CELL * FRAMES, CELL * 2, false, Image.FORMAT_RGBA8, pixels)
	image.generate_mipmaps()
	box.side = saved.side
	box.foot = saved.foot
	box.image = image

## Worker: the shots on one sheet with clean edges and mipmaps, and its copy on disk.
static func _compose(shots: Array, side: float, foot: float, path: String, made_of: String, box: Dictionary) -> void:
	var image := Image.create(CELL * FRAMES, CELL * 2, false, Image.FORMAT_RGBA8)
	var whole := true
	for entry: Array in shots:
		var shot: Image = entry[1]
		if shot == null or shot.is_empty():
			whole = false
			continue
		shot.convert(Image.FORMAT_RGBA8)
		image.blit_rect(shot, Rect2i(Vector2i.ZERO, Vector2i(CELL, CELL)), entry[0])
	image.fix_alpha_edges()
	# Only a sheet with all its shots is worth keeping for the next session.
	if whole and not path.is_empty():
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
		if file != null:
			file.store_var({"made_of": made_of, "side": side, "foot": foot, "pixels": image.get_data().compress(FileAccess.COMPRESSION_ZSTD)})
			var written := file.get_error() == OK
			file.close()
			if written: DirAccess.rename_absolute(path + ".tmp", path)
	image.generate_mipmaps()
	box.image = image

static func _entry(image: Image, side: float, foot: float) -> Dictionary:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("atlas", ImageTexture.create_from_image(image))
	material.set_shader_parameter("frames", float(FRAMES))
	# The camera frames a side x side square around the box centre; the quad matches it.
	material.set_shader_parameter("size", Vector2(side, side))
	material.set_shader_parameter("foot", foot)
	return {"material": material, "size": Vector2(side, side), "foot": foot}

func _bake(pony: Node3D, disk_path := "", made_of := "") -> Dictionary:
	var mesh: ArrayMesh = FAR_MESH.cached(pony)
	var source: Skeleton3D = pony.get("skeleton")
	var model: Node3D = pony.get("_model")
	var library: AnimationLibrary = pony.get("_baked")
	if mesh == null or source == null or model == null or library == null: return {}
	var body: MeshInstance3D = model.find_child("MareBody", true, false)
	if body == null or not library.has_animation("stand"): return {}
	var hitch_label := "impostor bake " + FAR_MESH._id(pony)
	var studio := _studio()
	var viewport: SubViewport = studio.viewport
	var world: Node3D = studio.world
	var light: DirectionalLight3D = studio.light
	var camera: Camera3D = studio.camera
	var skeleton := Skeleton3D.new()
	for bone in source.get_bone_count():
		skeleton.add_bone(source.get_bone_name(bone))
	for bone in source.get_bone_count():
		skeleton.set_bone_parent(bone, source.get_bone_parent(bone))
		skeleton.set_bone_rest(bone, source.get_bone_rest(bone))
	world.add_child(skeleton)
	var view := MeshInstance3D.new()
	view.mesh = mesh; view.skin = body.skin
	skeleton.add_child(view); view.skeleton = view.get_path_to(skeleton)
	var eyes_mesh: ArrayMesh = FAR_MESH.eyes_cache.get(FAR_MESH._id(pony))
	if eyes_mesh != null and eyes_mesh.get_surface_count() > 0:
		var eyes := MeshInstance3D.new(); eyes.mesh = eyes_mesh; eyes.skin = body.skin
		skeleton.add_child(eyes); eyes.skeleton = eyes.get_path_to(skeleton)
		eyes.set_instance_shader_parameter("brow_amount", 0.0)
	# The skeleton's place under her model: its frame relative to her root.
	skeleton.transform = pony.global_transform.affine_inverse() * source.global_transform
	var poses := [["stand", 0.0], ["walk" if library.has_animation("walk") else "stand", 0.25]]
	var bounds := AABB()
	# Frame both poses with one box so the stand and stride frames line up.
	for p: Array in poses:
		_pose(skeleton, library.get_animation(p[0]), float(p[1]))
		var box := skeleton.transform * _posed_bounds(skeleton, mesh)
		bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	var height := bounds.size.y * 1.08
	var width := maxf(bounds.size.x, bounds.size.z) * 1.08
	var side := maxf(height, width)
	camera.size = side
	var centre := bounds.get_center()
	# Shots read back asynchronously (thread 43671981 D1): a synchronous get_image() waits for the
	# GPU to finish every frame in flight, and 16 of them per identity were the ~10 s of 70-200 ms
	# frames after loading (tools/profile/play_bench.gd --post-load). Each shot's pixels arrive a
	# few frames later into `shots`; get_image() remains the fallback where async readback is not
	# available (no RenderingDevice, unexpected format).
	var shots: Array = []        # per shot: [cell, Image or null]; Image null until it arrives
	var outstanding: Array = [0] # async readbacks still in flight (shared with the callbacks)
	for row in poses.size():
		_pose(skeleton, library.get_animation(poses[row][0]), float(poses[row][1]))
		for k in FRAMES:
			var angle := TAU * k / FRAMES
			var direction := Vector3(-sin(angle), 0.0, -cos(angle))
			var eye := centre + direction * 20.0 + Vector3.UP * 20.0 * tan(-PITCH)
			camera.look_at_from_position(eye, centre, Vector3.UP)
			light.global_transform = camera.global_transform
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			preload("res://world/debug/hitch_monitor.gd").mark(hitch_label)
			# Read back a frame later: the shot from this frame's update is not always ready.
			if not await SHUTDOWN.rendered_frame(self) or not await SHUTDOWN.rendered_frame(self) \
					or not is_instance_valid(viewport):
				_clear_set(skeleton)
				return {}
			var entry := [Vector2i(k * CELL, row * CELL), null]
			shots.append(entry)
			if not _read_async(viewport, entry, outstanding):
				entry[1] = viewport.get_texture().get_image()
	# The copy for each request runs before the next shot renders over the target; the data comes
	# back once that frame has finished on the GPU (frame queue size frames later).
	var waited := 0
	while outstanding[0] > 0 and waited < 30:
		if not await SHUTDOWN.rendered_frame(self):
			_clear_set(skeleton)
			return {}
		waited += 1
	_clear_set(skeleton)
	var foot := centre.y - side * 0.5
	# Edges, mipmaps and packing are 6 ms of picture work: off the main thread.
	var box := {}
	# A shot that never came back may still arrive: the worker gets its own list.
	var sheet := shots.map(func(entry: Array) -> Array: return entry.duplicate())
	var task := WorkerThreadPool.add_task(_compose.bind(sheet, side, foot, disk_path, made_of, box), false, "Impostor atlas")
	while not WorkerThreadPool.is_task_completed(task):
		if not await SHUTDOWN.frame(self): break
	WorkerThreadPool.wait_for_task_completion(task)
	if not box.has("image") or SHUTDOWN.active or not is_inside_tree(): return {}
	baked += 1
	return _entry(box.image, side, foot)

## The bake studio: an isolated world with its clear background, flat front light and orthographic
## camera, built on the first bake and kept (idle: UPDATE_DISABLED renders nothing). Building a
## SubViewport with its own World3D, environment and 4x MSAA targets for every identity was main-
## thread work in the 72-245 ms bake frames of the Nov 4-7 player logs (W1-PERF-HITCH 2026-11-08).
var _rig: Dictionary = {}

func _studio() -> Dictionary:
	if not _rig.is_empty() and is_instance_valid(_rig.get("viewport")): return _rig
	var viewport := SubViewport.new()
	viewport.name = "BakeStudio"
	viewport.size = Vector2i(CELL, CELL)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# Posed and aimed from a coroutine between rendered frames, never on the physics tick: nothing
	# here may interpolate (M-INP-06: every boot logged "Interpolated Camera3D triggered from
	# outside physics process" for this camera). Children inherit the mode.
	viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var world := Node3D.new(); viewport.add_child(world)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new(); we.environment = environment; world.add_child(we)
	var light := DirectionalLight3D.new(); light.light_energy = 0.7; world.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	world.add_child(camera)
	add_child(viewport)
	_rig = {"viewport": viewport, "world": world, "light": light, "camera": camera}
	return _rig

## Takes one identity's posed skeleton (and her meshes) out of the studio.
func _clear_set(skeleton: Skeleton3D) -> void:
	if not is_instance_valid(skeleton): return
	if skeleton.get_parent() != null: skeleton.get_parent().remove_child(skeleton)
	skeleton.queue_free()

## Identities waiting for or in a bake (game_loading.gd waits for these behind the cover).
func pending() -> int:
	return _queue.size() + (1 if _busy else 0)

## The device can still own the last request when GDScript has shut down.
## A bound node method stores an ObjectID and simple data. A lambda kept the
## script itself alive until the driver discarded that request on exit.
static func _read_async(viewport: SubViewport, entry: Array, outstanding: Array) -> bool:
	if not viewport.is_inside_tree(): return false
	var receiver := bank(viewport.get_tree())
	var rid := viewport.get_texture().get_rid()
	if RT.active():
		if not RT.readback_ok(viewport): return false
		outstanding[0] = int(outstanding[0]) + 1
		RenderingServer.call_on_render_thread(Callable(receiver, &"_read_on_render_thread").bind(rid, entry, outstanding))
		return true
	if not receiver._submit_read(rid, entry, outstanding, false): return false
	outstanding[0] = int(outstanding[0]) + 1
	return true


func _read_on_render_thread(rid: RID, entry: Array, outstanding: Array) -> void:
	if not _submit_read(rid, entry, outstanding, true):
		call_deferred(&"_store_shot", null, entry, outstanding)


func _submit_read(rid: RID, entry: Array, outstanding: Array, threaded: bool) -> bool:
	var device := RenderingServer.get_rendering_device()
	if device == null or not device.has_method("texture_get_data_async"): return false
	var texture := RenderingServer.texture_get_rd_texture(rid)
	if not texture.is_valid() or not device.texture_is_valid(texture): return false
	var format: RDTextureFormat = device.texture_get_format(texture)
	if format == null or format.format not in [RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM, RenderingDevice.DATA_FORMAT_R8G8B8A8_SRGB]: return false
	var receive := Callable(self, &"_receive_shot").bind(format.width, format.height, entry, outstanding, threaded)
	return device.texture_get_data_async(texture, 0, receive) == OK


func _receive_shot(data: PackedByteArray, w: int, h: int, entry: Array, outstanding: Array, threaded: bool) -> void:
	var image: Image
	if data.size() == w * h * 4:
		image = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)
	if threaded:
		call_deferred(&"_store_shot", image, entry, outstanding)
	else:
		_store_shot(image, entry, outstanding)


func _store_shot(image: Image, entry: Array, outstanding: Array) -> void:
	entry[1] = image
	outstanding[0] = int(outstanding[0]) - 1


## Bone poses from one baked clip at `fraction` of its length (rotation/position/scale tracks
## addressed "<path>:<bone>").
static func _pose(skeleton: Skeleton3D, clip: Animation, fraction: float) -> void:
	if clip == null: return
	skeleton.reset_bone_poses()
	var time := clip.length * fraction
	for track in clip.get_track_count():
		var bone := skeleton.find_bone(String(clip.track_get_path(track).get_concatenated_subnames()))
		if bone < 0: continue
		match clip.track_get_type(track):
			Animation.TYPE_ROTATION_3D: skeleton.set_bone_pose_rotation(bone, clip.rotation_track_interpolate(track, time))
			Animation.TYPE_POSITION_3D: skeleton.set_bone_pose_position(bone, clip.position_track_interpolate(track, time))
			Animation.TYPE_SCALE_3D: skeleton.set_bone_pose_scale(bone, clip.scale_track_interpolate(track, time))
	skeleton.force_update_all_bone_transforms()

## The mesh's bind-space box carried through every bone's pose (cheap, generous).
static func _posed_bounds(skeleton: Skeleton3D, mesh: Mesh) -> AABB:
	var box := AABB()
	var first := true
	for bone in skeleton.get_bone_count():
		var at := skeleton.get_bone_global_pose(bone).origin
		if first: box = AABB(at, Vector3.ZERO); first = false
		else: box = box.expand(at)
	var bind := mesh.get_aabb()
	# Bones run through the middle of the body; widen by the mesh's own half thickness.
	return box.grow(minf(bind.size.x, bind.size.y) * 0.18)
