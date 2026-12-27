extends RefCounted
## Travel is a choice of recorded animations, independently of camera range.
## In close range the normal pose layers still own eyes, spine, ears, mouth,
## wings, tail and contact gestures. Only read the gait's hips and four limbs.
const CLIPS := preload("res://world/characters/locomotion/pony_clip_tier.gd")
const LIB := preload("res://world/characters/locomotion/baked_gaits.gd")
const PLANTS := preload("res://world/characters/locomotion/pony_hoof_plants.gd")
var enabled := true
var gait := ""
var phase := 0.0
var rate := 0.0
var _hold := 0.0
var _fade := 0.0
var _previous := ""
var _previous_time := 0.0
var phase_delta := 0.0
var _cycles := {}
var _library: AnimationLibrary
var _resume := ""


class Cycle:
	var clip: Animation
	var speed: float
	var curve: PackedFloat64Array
	var bones := PackedInt32Array()
	var tracks := PackedInt32Array()
	var anchors := PackedInt32Array()
	var positions := PackedInt32Array()

	func _init(lib: AnimationLibrary, key: String, rig: Skeleton3D, profile: Resource) -> void:
		speed = LIB.speed(lib,key)
		clip = lib.get_animation(key)
		curve = PLANTS.stride_map(lib, key)
		var selected := {rig.find_bone("pony_hips"):true}
		# The gallop flexes the spine. Its shoulder and hip sockets move
		# with it. Keep those keyed translations and the four leg rotations.
		for name: String in ["pony_spine1","pony_spine2","pony_spine3","pony_neck1","pony_neck2","pony_head"]:
			selected[rig.find_bone(name)] = true
		for leg: Dictionary in profile.legs:
			for bone: int in leg.chain: selected[bone] = true
		for i in clip.get_track_count():
			var path := clip.track_get_path(i)
			if path.get_subname_count()!=1: continue
			var bone := rig.find_bone(path.get_subname(0))
			if not selected.has(bone): continue
			if clip.track_get_type(i)==Animation.TYPE_ROTATION_3D:
				bones.append(bone)
				tracks.append(i)
			elif clip.track_get_type(i)==Animation.TYPE_POSITION_3D and clip.track_get_key_count(i)>1:
				anchors.append(bone)
				positions.append(i)

	func valid() -> bool:
		return speed>0. and clip.length>0. and not positions.is_empty() and bones.size()>=17

	func step(cursor: float, metres: float) -> float:
		return PLANTS.stride_delta(cursor, metres / (speed * clip.length), curve)

	func sample(pose: Array[Transform3D], cursor: float, weight: float) -> void:
		var seconds := cursor * clip.length
		for i in positions.size():
			var joint := anchors[i]
			pose[joint].origin = pose[joint].origin.lerp(clip.position_track_interpolate(positions[i],seconds),weight)
		for i in bones.size():
			var b := bones[i]
			var q := clip.rotation_track_interpolate(tracks[i],seconds)
			var prior := pose[b].basis
			if weight < 1.0: q=prior.get_rotation_quaternion().slerp(q,weight)
			pose[b].basis = Basis(q).scaled_local(prior.get_scale())


func reset() -> void:
	phase_delta = 0.0
	rate = 0.0
	gait = ""
	_previous = ""
	_resume = ""
	_hold = 0.
	_fade = 0.


func resume(clip: String) -> void:
	reset()
	_resume = clip


func _get_cycle(actor: Node, name: String) -> Cycle:
	if not _cycles.has(name):
		if not _library.has_animation(name): return null
		var cycle := Cycle.new(_library,name,actor.skeleton,actor.profile)
		_cycles[name] = cycle if cycle.valid() else null
	return _cycles[name]


func advance(actor: Node, dt: float, speed: float, wanted: float, backward: bool) -> bool:
	var profile: Resource = actor.profile
	if _library != actor._baked:
		if _library != null: reset()
		_library = actor._baked
		_cycles.clear()
	if gait.is_empty():
		phase = fposmod(actor.phase,1.)
		if not _resume.is_empty():
			if _get_cycle(actor,_resume) == null: return false
			gait = _resume
			_resume = ""
	_hold = maxf(0.,_hold-dt)
	if _hold <= 0.:
		var next := CLIPS.choose_gait(profile,gait,wanted,speed)
		if _get_cycle(actor,next)==null: return false
		if next != gait:
			_previous = gait
			_previous_time = phase
			_fade = profile.gait_blend_seconds if not gait.is_empty() else 0.
			gait = next
			_hold = profile.gait_hold_seconds
	var cycle: Cycle = _cycles[gait]
	# One metre of ground travel is the same at every cadence, including
	# acceleration, braking, and both clips while a gait change fades.
	var metres := speed * dt / float(profile.body_scale) * (-1.0 if backward else 1.0)
	phase_delta = cycle.step(phase, metres)
	rate = speed / (cycle.speed * float(profile.body_scale))
	phase = fposmod(phase + phase_delta, 1.0)
	actor.step_timing.follow_clip(gait, phase, rate, dt, backward)
	if _fade > 0.0:
		var old: Cycle = _cycles[_previous]
		_previous_time = fposmod(_previous_time + old.step(_previous_time, metres), 1.0)
		_fade = maxf(0.0, _fade - dt)
	return true


func sample(profile: Resource, blend: float) -> Array[Transform3D]:
	var pose: Array[Transform3D] = profile.standing.duplicate()
	var cycle: Cycle = _cycles[gait]
	if _fade>0.:
		var old: Cycle = _cycles[_previous]
		var mix := smoothstep(0.,profile.gait_blend_seconds,_fade)
		# Old and new weights sum to the gait weight, including a stop
		# during the crossfade. The remainder is the standing pose.
		var newer := blend*(1.-mix)
		old.sample(pose,_previous_time,blend*mix/maxf(1.-newer,.000001))
		cycle.sample(pose,phase,newer)
	else:
		cycle.sample(pose,phase,blend)
	return pose
