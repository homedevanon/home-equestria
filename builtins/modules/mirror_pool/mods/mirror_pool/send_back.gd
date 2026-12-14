extends Node3D
## A copy sent back into the mirror pool, as Twilight's spell sends them back in Too Many Pinkie Pies
## (S3E3): the magic gathers round her, a flash takes her, and her glow flies on a high arc to wherever it
## is going (the open pool, the pool in the player's hand, or the player himself with it in his
## briefcase) as a neon-pink streak with a fading tail, into a last flash there. The caster's horn lights
## while she casts. The magic is the game's own (magic_aura.gd: its disc, sparkles and sounds); the
## streak is a ribbon drawn facing the camera, blended over what is behind it rather than added to it, so
## it stays pink against a bright daytime sky. Its pink is never brighter than white (the game's AgX tone
## mapping pales anything brighter toward white); only its thin core is, so the game's glow
## (sky_controller.gd: above 1.05) blooms round it.

const AURA := preload("res://world/characters/magic/magic_aura.gd")
const PINK := Color(1.0, 0.18, 0.7)
const CORE := Color(1.0, 0.72, 0.93)
## The glow gathers round her this long before the flash takes her, this big (m, at her size 1).
const GATHER := 0.5
const GLOW := 1.15
## The streak flies at about SPEED, for MIN_FLIGHT to MAX_FLIGHT seconds, rising ARC of the way it goes
## (ARC_MIN to ARC_MAX metres) at the top of its arc.
const SPEED := 16.0
const MIN_FLIGHT := 0.9
const MAX_FLIGHT := 2.6
const ARC := 0.3
const ARC_MIN := 1.2
const ARC_MAX := 14.0
## The tail: where the head was over the last TAIL seconds, WIDTH wide at the head, narrowing to nothing.
## Drawn in layers, outermost first: [width (x WIDTH), colour, strength down its middle, brightness].
const TAIL := 0.9
const WIDTH := 1.0
const LAYERS := [[1.9, PINK, 0.35, 1.0], [1.0, PINK, 0.95, 1.0], [0.32, CORE, 1.0, 1.6]]
## The head's glow and light, and each flash's (its size 1: the one where she goes).
const HEAD_GLOW := 0.38
const HEAD_LIGHT := 4.5
const FLASH_GLOW := 0.55
const FLASH_LIGHT := 9.0
const FLASH_REACH := 6.5

var _to: Callable
var _gone: Callable
var _arrive: Callable
var _quiet := false
var _from := Vector3.ZERO
var _rise := 0.0
var _flight := 1.0
var _t := -1.0
var _last_end := Vector3.ZERO
var _trail: Array[Vector4] = []   # xyz: where the head was, w: when (_clock)
var _clock := 0.0
var _done := false
var _head: Node3D
var _light: OmniLight3D
var _aura: Node3D
var _mesh: ImmediateMesh
var _looks: Array[StandardMaterial3D] = []


## Starts it for `copy` after `delay` seconds: `to` gives where the glow goes (asked each frame, so it
## follows a moving hand), `gone` is called the moment the flash takes her, `arrive` when it gets there.
static func launch(copy: Node3D, to: Callable, caster: Node3D, delay: float, gone: Callable, arrive := Callable(), quiet := false) -> Node3D:
	var tree := copy.get_tree()
	var scene: Node = tree.current_scene if tree.current_scene != null else tree.root
	var effect := (load("res://mods/mirror_pool/send_back.gd") as GDScript).new() as Node3D
	effect.name = "PoolSendBack"
	effect.add_to_group(&"pool_send_backs")
	effect.set("_to", to)
	effect.set("_gone", gone)
	effect.set("_arrive", arrive)
	effect.set("_quiet", quiet)
	scene.add_child(effect)
	effect.call("_begin", copy, caster, delay)
	return effect


func _begin(copy: Node3D, caster: Node3D, delay: float) -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	if delay > 0.0: await get_tree().create_timer(delay).timeout
	if not is_instance_valid(copy) or not copy.is_inside_tree():
		if _gone.is_valid(): _gone.call()
		queue_free()
		return
	if is_instance_valid(caster):
		var horn := caster.find_child("UnicornMagic", true, false)
		if horn != null and horn.has_method("cast"): horn.call("cast", GATHER + 1.5)
	# Round her chest, about her size: sized by her bounds (magic_aura.gd _measure), the disc took in the
	# body's other meshes too and stood metres across.
	var chest := Node3D.new()
	chest.name = "PoolGlow"
	copy.add_child(chest)
	chest.global_position = copy.global_position + Vector3.UP * 0.6 * _scale_of(copy)
	var glow: Node3D = AURA.create(chest, PINK, 1.0, GLOW * _scale_of(copy), _quiet)
	await get_tree().create_timer(GATHER).timeout
	var at := global_position
	if is_instance_valid(copy): at = copy.global_position + Vector3.UP * 0.6 * _scale_of(copy)
	if is_instance_valid(glow): glow.call("release")
	if is_instance_valid(copy): copy.visible = false
	_flash(at, 1.0, true)
	if _gone.is_valid(): _gone.call()
	_fly(at)


func _fly(at: Vector3) -> void:
	_from = at
	_last_end = _end()
	var distance := _from.distance_to(_last_end)
	_flight = clampf(distance / SPEED, MIN_FLIGHT, MAX_FLIGHT)
	_rise = clampf(distance * ARC, ARC_MIN, ARC_MAX)
	_head = Node3D.new()
	_head.name = "Head"
	add_child(_head)
	_head.global_position = _from
	_aura = AURA.create(_head, PINK, 1.0, HEAD_GLOW, true)
	_light = OmniLight3D.new()
	_light.light_color = PINK
	_light.light_energy = HEAD_LIGHT
	_light.omni_range = 5.5
	_light.shadow_enabled = false
	_head.add_child(_light)
	_mesh = ImmediateMesh.new()
	for layer: Array in LAYERS: _looks.append(_ribbon_look(float(layer[3])))
	var ribbon := MeshInstance3D.new()
	ribbon.name = "Ribbon"
	ribbon.mesh = _mesh
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ribbon)
	_t = 0.0


func _process(delta: float) -> void:
	_clock += delta
	if _t >= 0.0:
		_t += delta
		var end := _end()
		var u := clampf(_t / _flight, 0.0, 1.0)
		var s := 1.0 - (1.0 - u) * (1.0 - u)   # fast away, slowing as it comes in
		# A quadratic arc whose top is _rise above the middle of the way, the end followed as it moves.
		var control := (_from + end) * 0.5 + Vector3.UP * _rise * 2.0
		var at := _from.lerp(control, s).lerp(control.lerp(end, s), s)
		# A little curl about the way it goes, gone by the end.
		var along := (end - _from).normalized() if _from.distance_to(end) > 0.01 else Vector3.FORWARD
		var side := along.cross(Vector3.UP).normalized() if absf(along.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
		at += (side * sin(s * TAU * 1.5) + Vector3.UP * cos(s * TAU * 1.5) * 0.5) * 0.18 * (1.0 - s)
		_head.global_position = at
		_trail.append(Vector4(at.x, at.y, at.z, _clock))
		if u >= 1.0: _arrived(end)
	while not _trail.is_empty() and _clock - _trail[0].w > TAIL: _trail.pop_front()
	if _mesh != null: _draw()
	if _done and _trail.is_empty(): queue_free()


func _arrived(at: Vector3) -> void:
	_t = -1.0
	_done = true
	if is_instance_valid(_aura): _aura.call("release")
	if is_instance_valid(_head): _head.queue_free()
	_flash(at, 0.8, _quiet)
	if _arrive.is_valid(): _arrive.call(at)


## Where it is going now; where it last was going, if that is gone.
func _end() -> Vector3:
	if _to.is_valid():
		var at: Variant = _to.call()
		if at is Vector3 and (at as Vector3).is_finite(): _last_end = at
	return _last_end


## A burst of the magic there: its disc and sparkles (with its sound unless `quiet`) and a pink light,
## fading.
func _flash(at: Vector3, size: float, quiet: bool) -> void:
	var holder := Node3D.new()
	holder.name = "Flash"
	add_child(holder)
	holder.global_position = at
	var burst: Node3D = AURA.create(holder, PINK, 1.0, FLASH_GLOW * size, quiet)
	var light := OmniLight3D.new()
	light.light_color = PINK
	light.light_energy = FLASH_LIGHT * size
	light.omni_range = FLASH_REACH * size
	light.shadow_enabled = false
	holder.add_child(light)
	var fade := holder.create_tween()
	fade.tween_property(light, "light_energy", 0.0, 0.6).set_ease(Tween.EASE_OUT)
	fade.tween_callback(func() -> void: if is_instance_valid(burst): burst.call("release"))


## The tail as a ribbon facing the camera, in LAYERS: a wide faint pink haze, a pink glow and a thin
## white-hot core, each brightest down its middle, all narrowing and fading to nothing along the tail.
## Each layer is a surface of its own, with its own brightness (_ribbon_look).
func _draw() -> void:
	_mesh.clear_surfaces()
	var camera := get_viewport().get_camera_3d()
	if _trail.size() < 2 or camera == null: return
	var eye := camera.global_position
	for n in LAYERS.size():
		var width: float = float(LAYERS[n][0]) * WIDTH
		var colour: Color = LAYERS[n][1]
		var strength: float = LAYERS[n][2]
		var points := PackedVector3Array()
		var colours := PackedColorArray()
		for i in _trail.size() - 1:
			var a := Vector3(_trail[i].x, _trail[i].y, _trail[i].z)
			var b := Vector3(_trail[i + 1].x, _trail[i + 1].y, _trail[i + 1].z)
			var fade_a := 1.0 - clampf((_clock - _trail[i].w) / TAIL, 0.0, 1.0)
			var fade_b := 1.0 - clampf((_clock - _trail[i + 1].w) / TAIL, 0.0, 1.0)
			var across := (b - a).cross(eye - (a + b) * 0.5)
			if across.length() < 0.0001: continue
			across = across.normalized()
			var wa := across * width * 0.5 * fade_a
			var wb := across * width * 0.5 * fade_b
			var middle_a := Color(colour, strength * fade_a * fade_a)
			var middle_b := Color(colour, strength * fade_b * fade_b)
			var edge := Color(colour, 0.0)
			for half: float in [1.0, -1.0]:
				points.append_array([a, a + wa * half, b + wb * half, a, b + wb * half, b])
				colours.append_array([middle_a, edge, edge, middle_a, edge, middle_b])
		if points.is_empty(): continue
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _looks[n])
		for i in points.size():
			_mesh.surface_set_color(colours[i])
			_mesh.surface_add_vertex(points[i])
		_mesh.surface_end()


## Unshaded, blended over what is behind, its colour times `brightness`: above 1 it is brighter than white
## and the game's glow blooms round it.
static func _ribbon_look(brightness: float) -> StandardMaterial3D:
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.vertex_color_use_as_albedo = true
	look.albedo_color = Color(brightness, brightness, brightness, 1.0)
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	look.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	look.disable_fog = true
	look.render_priority = 100
	return look


static func _scale_of(body: Node3D) -> float:
	return float(body.get("body_scale")) if body.get("body_scale") != null else 1.0
