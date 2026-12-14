extends Node3D
## World-space flight paint. The caller owns the threshold and one-shot latch.
## All times use the simulation clock, including during slow motion.
const FORMS := preload("res://world/characters/locomotion/sky_streak/folds.res")
const STRIPES := preload("res://world/characters/locomotion/sky_streak/ribbon.gdshader")
const PRESSURE := preload("res://world/characters/locomotion/sky_streak/compression.gdshader")
const WAVE := preload("res://world/characters/locomotion/sky_streak/wave.gdshader")
const GLINT := preload("res://world/characters/locomotion/sky_streak/glint.gdshader")
const CRACK := preload("res://world/characters/locomotion/sky_streak/break.res")
const VIEW := preload("res://world/player_view.gd")
const SAMPLES := 96
const LIFE := 1.35
const BOOM_SECONDS := 2.10
const BOOM_RADIUS := 78.
const MAX_FRONTS := 2
const GAP := .14

class Front extends RefCounted:
	var origin: Vector3
	var basis: Basis
	var started: float
	var size: float
	var wave: MeshInstance3D
	var sparkle: MeshInstance3D

# Fixed history ring. In _travel, the sign marks a break before this point.
var _samples := PackedVector4Array()
var _directions := PackedVector3Array()
var _travel := PackedFloat32Array()
var _speeds := PackedFloat32Array()
var _path := PackedVector4Array()
var _across := PackedVector4Array()
var _count := 0
var _first := 0
var _now := 0.
var _scale := 1.
var _last_feed := -INF
var _head_since := -INF
var _last_burst := -INF
var _emitting := false
var _first_side := Vector3.ZERO
var _trail: MeshInstance3D
var _cone: MeshInstance3D
var _booms: Array[Front] = []

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_samples.resize(SAMPLES)
	_directions.resize(SAMPLES)
	_travel.resize(SAMPLES)
	_speeds.resize(SAMPLES)
	_path.resize(SAMPLES)
	_across.resize(SAMPLES)
	_trail = _form(0,STRIPES)

func _form(slot: int, shader: Shader) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = FORMS.get_item_name(slot)
	instance.mesh = FORMS.get_item_mesh(slot)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var paint := ShaderMaterial.new()
	paint.shader = shader
	instance.material_override = paint
	instance.hide()
	add_child(instance)
	return instance

static func _axis(v: Vector3) -> Basis:
	var d := v.normalized() if v.length_squared() > .01 else Vector3.FORWARD
	return Basis.looking_at(-d,Vector3.UP if absf(d.y) < .98 else Vector3.RIGHT)

func feed(at: Vector3, velocity: Vector3, emitting: bool, body_scale: float) -> void:
	if not at.is_finite() or not velocity.is_finite() or not is_finite(body_scale): return
	_scale = clampf(body_scale,.05,10.)
	var speed := velocity.length()
	if not emitting or speed < .1:
		_emitting = false
		if _cone != null: _cone.hide()
		return
	var cut := not _emitting or _count == 0 or _now-_last_feed > GAP
	var arc := .001
	var replace := false
	if not cut:
		var previous := (_first+_count-1)%SAMPLES
		var sample := _samples[previous]
		var moved := at.distance_to(Vector3(sample.x,sample.y,sample.z))
		cut = moved > maxf(9.*_scale, speed*(_now-sample.w+.025)*1.72)
		arc = absf(_travel[previous])+moved
		# When rendering outpaces physics only replace the live end. Keep
		# the full trail duration at high refresh and avoid zero-length spans.
		replace = not cut and _count >= 2 and _travel[previous] > 0. and (_now-_head_since < 1./64. or moved < .012*_scale)
	if replace:
		_count -= 1
	else:
		_head_since = _now
	if _count == SAMPLES:
		_first = (_first+1)%SAMPLES
		_count -= 1
	var index := (_first+_count)%SAMPLES
	_samples[index] = Vector4(at.x,at.y,at.z,_now)
	_directions[index] = velocity/speed
	_travel[index] = -.001 if cut else arc
	_speeds[index] = speed
	_count += 1
	_emitting = true
	_last_feed = _now
	var load_factor := smoothstep(184.,340.,speed)
	if load_factor > .001 and _now-_last_burst > .85:
		if _cone == null: _cone = _form(1,PRESSURE)
		_cone.transform = Transform3D(_axis(velocity).scaled(Vector3.ONE*_scale),at)
		_cone.material_override.set_shader_parameter("squeeze",load_factor)
		_cone.material_override.set_shader_parameter("phase",_now)
		_cone.show()
	elif _cone != null: _cone.hide()

func rainboom(at: Vector3, velocity: Vector3) -> void:
	if not at.is_finite() or not velocity.is_finite() or _now-_last_burst < .08: return
	_last_burst = _now
	if _cone != null: _cone.hide()
	if _booms.size() == MAX_FRONTS: _release(_booms.pop_front())
	var front := Front.new()
	front.origin = at
	front.basis = _axis(velocity)
	front.started = _now
	front.size = _scale
	front.wave = _form(2,WAVE)
	front.sparkle = _form(3,GLINT)
	_booms.append(front)
	var boom := AudioStreamPlayer3D.new()
	boom.stream = CRACK
	boom.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	boom.unit_size = 95.
	boom.max_distance = 4000.
	boom.volume_db = -3.
	boom.max_db = -1.
	add_child(boom)
	boom.global_position = at
	boom.finished.connect(boom.queue_free)
	boom.play()

func _process(delta: float) -> void:
	_now += delta
	if _now-_last_feed > GAP:
		_emitting = false
		if _cone != null: _cone.hide()
	while _count > 0 and _now-_samples[_first].w > LIFE:
		_first = (_first+1)%SAMPLES
		_count -= 1
	var cam := VIEW.camera(self)
	var eye := cam.global_position if cam != null else Vector3.ZERO
	_trail.visible = _count >= 2
	if _trail.visible: _draw_trail(eye)
	for i in range(_booms.size()-1,-1,-1):
		var burst := _booms[i]
		var phase := (_now-burst.started)/BOOM_SECONDS
		if phase >= 1.:
			_release(burst)
			_booms.remove_at(i)
			continue
		var reach := lerpf(.86,BOOM_RADIUS,1.-pow(1.-phase,3.25))*burst.size
		burst.wave.transform = Transform3D(burst.basis.scaled(Vector3.ONE*reach),burst.origin)
		burst.wave.material_override.set_shader_parameter("phase",phase)
		burst.wave.show()
		# A small in-world glint. Avoid putting it through a nearby headset.
		burst.sparkle.visible = phase < .62 and eye.distance_squared_to(burst.origin) > 9.*burst.size*burst.size
		if burst.sparkle.visible:
			var axis := cam.global_basis.orthonormalized() if cam != null else Basis.IDENTITY
			var spread := minf(reach*.78,15.*burst.size)
			burst.sparkle.transform = Transform3D(axis.scaled(Vector3.ONE*spread),burst.origin)
			burst.sparkle.material_override.set_shader_parameter("phase",phase)
	if _count == 0 and _booms.is_empty() and not _emitting: queue_free()

func _release(front: Front) -> void:
	front.wave.queue_free()
	front.sparkle.queue_free()

static func _side(tangent: Vector3, sight: Vector3, last: Vector3) -> Vector3:
	var side := sight.cross(tangent)
	if side.length_squared() < .0001:
		side = last.slide(tangent)
		if side.length_squared() < .0001:
			side = (Vector3.UP if absf(tangent.y)<.9 else Vector3.RIGHT).slide(tangent)
	if (last != Vector3.ZERO and side.dot(last)<0.) or (last == Vector3.ZERO and side.y<0.): side = -side
	return side.normalized()

func _draw_trail(eye: Vector3) -> void:
	var last := _first_side
	var bounds := AABB()
	var boost := 1.-smoothstep(.10,1.34,_now-_last_burst)
	var margin := 0.
	for i in _count:
		var index := (_first+i)%SAMPLES
		var pt := _samples[index]
		var p := Vector3(pt.x,pt.y,pt.z)
		var age := clampf((_now-pt.w)/LIFE,0.,1.)
		var travel := _travel[index]
		if i > 0 and travel < 0.: last = Vector3.ZERO
		last = _side(_directions[index],eye-p,last)
		if i == 0: _first_side = last
		var fast := smoothstep(28.,300.,_speeds[index])
		var width := (.72+.96*fast+.92*boost)*_scale
		# Give a distant crossing some angular width without growing the
		# near tail into a curtain. Central 68 percent holds the six bands.
		width = maxf(width,minf(width*2.85,eye.distance_to(p)*.013))
		var half_span := width*.736*(1.-.8*smoothstep(.32,1.,age)) * (.54 + .46*smoothstep(0.,.049,age))
		margin = maxf(margin,half_span)
		_path[i] = Vector4(p.x,p.y,p.z,age)
		_across[i] = Vector4(last.x*half_span,last.y*half_span,last.z*half_span,travel)
		bounds = AABB(p,Vector3.ZERO) if i == 0 else bounds.expand(p)
	_trail.custom_aabb = bounds.grow(margin+.01)
	_trail.material_override.set_shader_parameter("path",_path)
	_trail.material_override.set_shader_parameter("across",_across)
	_trail.material_override.set_shader_parameter("count",_count)
	_trail.material_override.set_shader_parameter("shine",boost)
