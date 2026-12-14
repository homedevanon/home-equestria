extends Node3D
## Golden Feather: the flame of Celestia's changeling amulet. Taken from the Queen Chrysalis mod's changeling_flame.gd
## (with the author's permission), the same flame, tinted by tint() (green since 0.6.8, as the original). Its original notes follow.
##
## The changelings' green flame, after the show's. Four parts, all drawn by changeling_flame.gdshader from `progress`
## (0 to 1, the peak at 0.5):
## - a ring of green fire on the ground at her hooves, spreading out past the wall's foot;
## - a wall of flame round her (an open cylinder, tongues all the way round), rising over her and peaking as a tall
##   mass that hides her, then lifting off the ground and tearing into tongues that rise away;
## - inside the wall, a filler, so that the change can't be seen from above either: a lower cylinder, from the ground
##   to under the wall's deepest notch (SKIRT_TOP of its height), so it never shows in a notch, roofed by a cone of
##   flame from there to a point over her (ROOF_CLEAR clear of every bone of hers, ROOF_OVER at least over her head):
##   through the notches the roof shows as flame, green tongues licking up over the inner flame's pale, and from above
##   (the player's mouse look goes to 85.9 degrees down, a headset straight down) it closes over her. (A skirt up to
##   her head with a flat lid over it would show in the notches.)
## With `hold` set it waits at the peak until release(), so a change of body inside it is never seen. It's sized to her
## bounds; at the peak, fit() grows it round the new shape if that's bigger (a filly into a princess), before it shows.
## While it burns, the bodies inside it cast no shadow (the one it rose round, and the new shape fit() is given): a
## shadow would peek out from under it; each mesh's own setting comes back when it's gone.
## Its sound: one of SOUNDS as it rises, at random, never the same twice running, from the flame itself, set up as the
## game's own world sounds are (world/audio/interaction_sounds.gd: the WorldSFX bus, which the indoor muffling rides,
## unit size 0.7, a cue's distance). The clips are cut from the show's own changelings (A Canterlot Wedding, part 2).

signal peak
signal finished
## fit() has grown the flame round a bigger shape.
signal fitted

const SHADER := "flame.gdshader"
## Seconds from the first lick to the last wisp, if nothing holds it.
const SECONDS := 1.1
## The wall reaches this far below the ground, so that on a slope no gap shows under it.
const SINK := 0.25
## The cylinder's top, in the wall's heights: the deepest notch between its tongues comes down to about 0.46 at the peak.
const SKIRT_TOP := 0.44
## The roof's point: every bone of hers this far inside it (metres), and at least this far over the top of her.
const ROOF_CLEAR := 0.12
const ROOF_OVER := 0.15
## The cylinder and the roof this far inside the wall.
const SKIRT_IN := 0.94
## How long fit() takes to grow the flame round a bigger shape (it's held at the peak meanwhile).
const FIT_SECONDS := 0.2
## The change's sound, one at random each time (never the same twice running). Swapping one is this list. Raw WAVs, read
## at run time (AudioStreamWAV.load_from_file), as her model and pictures are: the mod needs nothing imported.
const SOUNDS := ["sounds/flame_a.wav", "sounds/flame_b.wav", "sounds/flame_c.wav", "sounds/flame_d_zing.wav"]
## A sound of its own as it lets go (the reveal), if one is ever chosen: none for now.
const RELEASE_SOUNDS: Array[String] = []
## Its loudness and how far it carries, as the game's world cues have them (footsteps -13 dB to 18 m, a takeoff whoosh
## -16 dB to 40 m, fireworks -8 dB to 90 m).
const SOUND_DB := -10.0
const SOUND_DISTANCE := 40.0
## The game's world sounds' near distance (interaction_sounds.gd _new_voice).
const SOUND_UNIT := 0.7

var hold := false
var progress := 0.0
## fit() is growing the flame.
var fitting := false
## The bodies inside it cast no shadow while it burns. A test hook, never changed in play (false: they keep theirs).
var mute_shadows := true
var _muted_bodies: Array = []
## The meshes it muted, by instance id: [node, its own shadow setting].
var _muted := {}
var _wall: MeshInstance3D
var _ring: MeshInstance3D
var _skirt: MeshInstance3D
var _roof: MeshInstance3D
## The roof's point over the ground (metres): the lowest that keeps her inside it (_roof_point), the highest of every body
## it's been round.
var _point := 0.0
var _materials: Array[ShaderMaterial] = []
## Its size now: x how far out the wall stands at the ground, y how tall it is, z the top of whoever it's round.
var _size := Vector3(0.85, 2.1, 1.5)
var _fit_from := Vector3.ZERO
var _fit_to := Vector3.ZERO
var _fit_clock := -1.0
var _clock := 0.0
var _peaked := false
var _base_dir := ""
var _sound: AudioStreamPlayer3D
var _ending := false
## The last clip played (never twice running). The clips themselves are read for each flame (they're tiny, and a
## static cache of resources is something for the engine to free at exit, which has crashed the game).
static var _last_sound := ""


## Round `body`, sized to her: the ring as wide as she is long, the wall a little inside it and a third taller than she
## stands.
func setup(base_dir: String, body: Node3D) -> void:
	var shader: Shader = load(base_dir.path_join(SHADER))
	var seed := randf() * 100.0
	_wall = _part(shader, 0, seed, CylinderMesh.new())
	_ring = _part(shader, 1, seed, PlaneMesh.new())
	_skirt = _part(shader, 2, seed, CylinderMesh.new())
	_roof = _part(shader, 3, seed, CylinderMesh.new())
	_size = _size_of(body)
	_point = _roof_point(body, _size)
	_shape(_size)
	global_position = body.global_position
	_ring.position = Vector3(0.0, 0.04, 0.0)
	_lie_on_ground()
	_base_dir = base_dir
	_mute(body)
	_play(SOUNDS)


## Grows the flame round `body` (the new shape, placed and still hidden) if she's bigger than whoever it rose round, over
## FIT_SECONDS; `fitted` when done. False if she fits already.
func fit(body: Node3D) -> bool:
	_mute(body)
	var size := _size_of(body)
	var target := Vector3(maxf(_size.x, size.x), maxf(_size.y, size.y), maxf(_size.z, size.z))
	_point = maxf(_point, _roof_point(body, target))
	if target.x <= _size.x * 1.01 and target.y <= _size.y * 1.01 and target.z <= _size.z + 0.01:
		_shape(_size)
		return false
	_fit_from = _size
	_fit_to = target
	_fit_clock = 0.0
	fitting = true
	return true


## The flame's colours (linear, as the shader takes them: `flame` for the tongues, `core` for the pale inner flame).
func tint(flame: Vector3, core: Vector3) -> void:
	for material: ShaderMaterial in _materials:
		material.set_shader_parameter("flame", flame)
		material.set_shader_parameter("core", core)


func release() -> void:
	hold = false
	if not RELEASE_SOUNDS.is_empty(): _play(RELEASE_SOUNDS)


## One of `pool` from the flame, not the one played last; set up as the game's world sounds are.
func _play(pool: Array) -> void:
	var choices: Array = pool.filter(func(path: String) -> bool: return path != _last_sound) if pool.size() > 1 else pool
	if choices.is_empty(): return
	var path: String = choices[randi() % choices.size()]
	var stream := _stream(path)
	if stream == null: return
	_last_sound = path
	if _sound == null:
		_sound = AudioStreamPlayer3D.new()
		_sound.name = "Sound"
		_sound.bus = &"WorldSFX" if AudioServer.get_bus_index(&"WorldSFX") >= 0 else (&"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master")
		_sound.unit_size = SOUND_UNIT
		_sound.max_distance = SOUND_DISTANCE
		_sound.volume_db = SOUND_DB
		_sound.attenuation_filter_cutoff_hz = 18000.0
		_sound.position = Vector3(0.0, 1.0, 0.0)
		add_child(_sound)
	_sound.stream = stream
	_sound.play()


func _stream(path: String) -> AudioStream:
	var stream: AudioStreamWAV = AudioStreamWAV.load_from_file(_base_dir.path_join(path))
	if stream == null: push_warning("[golden_feather] can't read the flame's sound %s" % _base_dir.path_join(path))
	return stream


func _process(delta: float) -> void:
	if _materials.is_empty(): return
	_clock += delta
	if _fit_clock >= 0.0:
		_fit_clock += delta
		var k := smoothstep(0.0, 1.0, _fit_clock / FIT_SECONDS)
		_size = _fit_from.lerp(_fit_to, k)
		_shape(_size)
		if k >= 1.0:
			_fit_clock = -1.0
			fitting = false
			fitted.emit()
	if not (hold and _peaked) and not fitting: progress = minf(1.0, progress + delta / SECONDS)
	if not _peaked and progress >= 0.5:
		progress = 0.5
		_peaked = true
		peak.emit()
	for material: ShaderMaterial in _materials:
		material.set_shader_parameter("progress", progress)
		material.set_shader_parameter("clock", _clock)
	_keep_muted()
	if progress >= 1.0 and not _ending:
		_ending = true
		_unmute()
		finished.emit()
		# Burnt out; its sound finishes first. Freed with the world if that goes first.
		if _sound != null and _sound.playing:
			for part: MeshInstance3D in [_wall, _ring, _skirt, _roof]: part.visible = false
			_sound.finished.connect(queue_free)
		else:
			queue_free()


## `body` casts no shadow while the flame burns (kept so each frame: the game builds a pony's merged meshes later).
func _mute(body: Node3D) -> void:
	if not mute_shadows or not is_instance_valid(body) or body in _muted_bodies: return
	_muted_bodies.append(body)
	_keep_muted()


func _keep_muted() -> void:
	for body: Variant in _muted_bodies:
		if not is_instance_valid(body): continue
		for node: Node in (body as Node).find_children("*", "GeometryInstance3D", true, false):
			var shape := node as GeometryInstance3D
			if shape.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: continue
			if not _muted.has(shape.get_instance_id()): _muted[shape.get_instance_id()] = [shape, shape.cast_shadow]
			shape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _unmute() -> void:
	for key: Variant in _muted:
		var row: Array = _muted[key]
		if is_instance_valid(row[0]): (row[0] as GeometryInstance3D).cast_shadow = row[1]
	_muted.clear()
	_muted_bodies.clear()


func _exit_tree() -> void:
	_unmute()


func _part(shader: Shader, which: int, seed: float, mesh: PrimitiveMesh) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("part", which)
	material.set_shader_parameter("seed", seed)
	_materials.append(material)
	var shape := MeshInstance3D.new()
	shape.mesh = mesh
	shape.material_override = material
	shape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shape.extra_cull_margin = 2.0
	add_child(shape)
	return shape


## The four parts for a flame `size.x` round at the ground, `size.y` tall, round somepony whose top is `size.z` up.
func _shape(size: Vector3) -> void:
	var reach := size.x
	var tall := size.y
	var wall := _wall.mesh as CylinderMesh
	wall.top_radius = reach * 0.8
	wall.bottom_radius = reach * (1.0 + 0.2 * SINK / tall)
	wall.height = tall + SINK
	wall.cap_top = false
	wall.cap_bottom = false
	wall.radial_segments = 48
	wall.rings = 4
	_wall.position = Vector3(0.0, (tall - SINK) * 0.5, 0.0)
	(_wall.material_override as ShaderMaterial).set_shader_parameter("sink", SINK / tall)
	(_ring.mesh as PlaneMesh).size = Vector2.ONE * reach * 2.6
	var top_y := tall * SKIRT_TOP
	var skirt := _skirt.mesh as CylinderMesh
	skirt.bottom_radius = _wall_radius(reach, tall, 0.0) * SKIRT_IN
	skirt.top_radius = _wall_radius(reach, tall, top_y) * SKIRT_IN
	skirt.height = top_y
	skirt.cap_top = false
	skirt.cap_bottom = false
	skirt.radial_segments = 48
	skirt.rings = 2
	_skirt.position = Vector3(0.0, top_y * 0.5, 0.0)
	var point := maxf(_point, size.z + ROOF_OVER)
	var roof := _roof.mesh as CylinderMesh
	roof.top_radius = 0.0
	roof.bottom_radius = _wall_radius(reach, tall, top_y) * SKIRT_IN
	roof.height = point - top_y
	roof.cap_top = false
	roof.cap_bottom = false
	roof.radial_segments = 48
	roof.rings = 6
	_roof.position = Vector3(0.0, (top_y + point) * 0.5, 0.0)
	(_skirt.material_override as ShaderMaterial).set_shader_parameter("top_share", SKIRT_TOP)
	var roof_material := _roof.material_override as ShaderMaterial
	roof_material.set_shader_parameter("base_share", SKIRT_TOP)
	roof_material.set_shader_parameter("point_share", point / tall)


## The lowest point over the ground (metres) for the roof of a flame of `size` round `body` that keeps every bone of
## hers ROOF_CLEAR inside it (a bone out past the roof's foot, as a gaze target's helper bone can be, can't be kept in
## by any point and is left out), and the top of her over her highest bone too: her horn's tip and her crown have no
## bones of their own, and a roof only just over her bones would let them through (up to 27 cm at the game's largest
## pony size). At least ROOF_OVER over the top of her, and never over the wall's own top: a bone near the roof's foot
## (a shape's tail) would ask for a spire far over the flame.
func _roof_point(body: Node3D, size: Vector3) -> float:
	var tall := size.y
	var base := tall * SKIRT_TOP
	var reach := _wall_radius(size.x, tall, base) * SKIRT_IN
	var point := size.z + ROOF_OVER
	if not is_instance_valid(body): return minf(point, maxf(tall, size.z + ROOF_OVER))
	var foot := body.global_position
	var highest := Vector3(0.0, -INF, 0.0)
	for node: Node in body.find_children("*", "Skeleton3D", true, false):
		var skeleton := node as Skeleton3D
		for i in skeleton.get_bone_count():
			var at: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(i)).origin - foot
			if at.y > highest.y: highest = at
			if at.y <= base: continue
			var out := Vector2(at.x, at.z).length() + ROOF_CLEAR
			if out >= reach: continue
			point = maxf(point, (reach * at.y - out * base) / (reach - out))
	if size.z > base and highest.y > -INF:
		var over := Vector2(highest.x, highest.z).length() + ROOF_CLEAR
		if over < reach: point = maxf(point, (reach * size.z - over * base) / (reach - over))
	return minf(point, maxf(tall, size.z + ROOF_OVER))


## The wall's radius `y` metres up: it narrows from `reach` at the ground to 0.8 of it at its top.
static func _wall_radius(reach: float, tall: float, y: float) -> float:
	return reach * (1.0 - 0.2 * clampf(y / tall, 0.0, 1.0))


## [how far out the wall stands, how tall the flame is, the top of her] for `body`, from what's drawn of her. The wall
## stands round her root, where the flame is, so it goes out past the side of her farthest from it: a pony's tail
## reaches further back than half her length (half her length would leave her tail tip outside the wall: 11.5 cm at
## the game's default pony size, 45 cm at its largest).
func _size_of(body: Node3D) -> Vector3:
	var box := _bounds(body)
	if box.size == Vector3.ZERO: return Vector3(0.85, 2.1, 1.5)
	var root := body.global_position
	var out := maxf(maxf(root.x - box.position.x, box.end.x - root.x), maxf(root.z - box.position.z, box.end.z - root.z))
	return Vector3(maxf(maxf(box.size.x, box.size.z) * 0.5, out) + 0.15, box.size.y * 1.35 + 0.25, box.end.y - root.y)


## The ring laid on the ground under her as it slopes (rays round her; a house's floor counts), so it neither floats
## over a slope nor sinks into it.
func _lie_on_ground() -> void:
	var world := get_world_3d()
	if world == null: return
	var space := world.direct_space_state
	var reach := _size.x
	var heights: Array[float] = []
	for offset: Vector3 in [Vector3(reach, 0, 0), Vector3(-reach, 0, 0), Vector3(0, 0, reach), Vector3(0, 0, -reach)]:
		var from := global_position + offset + Vector3.UP * 1.5
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 3.0, 1))
		if hit.is_empty(): return
		heights.append(float((hit["position"] as Vector3).y))
	var normal := Vector3(heights[1] - heights[0], 2.0 * reach, heights[3] - heights[2]).normalized()
	# Steeper than about 37 degrees, or a step under her: left level.
	if normal.dot(Vector3.UP) < 0.8: return
	var ground := (heights[0] + heights[1] + heights[2] + heights[3]) * 0.25
	_ring.global_basis = Basis(Quaternion(Vector3.UP, normal))
	_ring.global_position = Vector3(global_position.x, ground, global_position.z) + normal * 0.04


func _bounds(body: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for node: Node in body.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		# Only what's drawn of her: her flight flutter's copies are switched on under hidden hinges, and the game's open
		# wings for her flight (chrysalis_body.gd FLIGHT_WINGS) are shown on no layer. Whether she's drawn herself (the
		# game's crowd can hide a pony a moment; a new shape is hidden till it's placed) is no matter.
		if not _shown_under(mesh, body) or mesh.layers == 0 or mesh.mesh == null: continue
		var part := mesh.global_transform * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


## `node` and everything between it and the skeleton it hangs from (or `top`) switched on: what the skeleton draws when
## she's drawn at all (the game's crowd can hide her whole model a moment; that's no matter to her size).
static func _shown_under(node: Node, top: Node) -> bool:
	var at := node
	while at != null and at != top and not at is Skeleton3D:
		if at is Node3D and not (at as Node3D).visible: return false
		at = at.get_parent()
	return true
