extends AnonMotionNative
## Desktop body animation for the human player (dev 2026-11-03: "proper walking, sitting,
## crouching, et cetera animations to Anon"). Plays the retargeted clips in
## player/animations/anon_motion.res (built by tools/anon/build_anon_motion.gd) as the base
## pose of the accepted rig; anon_body.gd then takes the animated pelvis, feet, knees and resting
## hands as IK targets, so the camera head, actions and held items stay authoritative.
##
## Gaits share one normalised phase aligned on the left heel strike, so walk/jog/sprint and
## crouch-walk blend without the feet crossing. A gait plays at the rate that carries its planted
## foot at the body's speed (clamped to stay natural); the rest of any mismatch is absorbed by
## world foot locking, so a planted foot never slides.
##
## Headset bodies never use this: tracked head and hands own the VR body.
##
## Native port (2026-12-07, unit player_motion): the per-tick state lives in the native base
## AnonMotionNative (native/pony_solver/src/anon_motion_native.cpp) under the names it had here:
## amount, feet_amount, leg_yaw, seated, globals, _phase, _air, _land, _was_airborne, _crouch.
## `globals` hands out a copy; global_at(i) reads one transform. _init hands the bone and clip
## tables over with native_bind(); native_update() is update() + _sample() in C++, and
## native_contact() / native_weights() are contact() / weights() on the native clip weights and
## times (the script's _weights / _times then stay at zero). Rollback: NATIVE_MOTION = false (or
## `--native-anon-motion=off`; `--native-anon-motion=on` turns it on for one run); the script
## bodies _script_update, _script_sample and _script_contact then run on the script tables.
const LIBRARY := preload("res://player/animations/anon_motion.res")
## Model bones the clips animate (fingers stay with the grip code).
const BONES := ["Hips", "Spine", "Chest", "UpperChest", "Neck", "Head",
	"LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes",
	"RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"]
const GAITS := ["walk", "jog", "sprint", "crouch_walk"]
## Shared sampler coordinates for the authored clips. The travel speed is
## mapped onto these coordinates by _stride before either implementation runs.
const WALK_FULL := 1.0
const WALK_TOP := 5.6
const JOG_SPEED := 6.8
const SPRINT_SPEED := 8.0
## Keep the sampler rates synchronized with the native fallback. The
## correction in _stride uses them to advance the same phase clock.
const WALK_MAX_RATE := 2.2
const GAIT_PACE := 0.8
const CROUCH_WALK_FULL := .6
## A gait never plays slower or faster than this fraction of its authored rate.
const MIN_RATE := .7
const MAX_RATE := 2.2
## Weight easing time and the airborne grace before the fall pose.
const BLEND_TIME := .14
## Standing idles play slower than authored: a calm breath, not a beat (dev 2026-11-03).
const IDLE_RATE := .7
const AIR_GRACE := .12
## Strafing turns the legs toward travel at most this far; the head and hands keep the view.
const MAX_LEG_TURN := 0.8727
## A locked foot lets go when the animation lifts it, or when the leg would have to reach
## farther than this (body units) from the animated spot.
const LOCK_SLACK := .3
const LOCK_RELEASE_TIME := .12
const NATIVE_MOTION := true  # rollback switch; true only after parity passes
static var _native_on: bool = (NATIVE_MOTION and not ("--native-anon-motion=off" in OS.get_cmdline_user_args())) \
		or "--native-anon-motion=on" in OS.get_cmdline_user_args()

var skeleton: Skeleton3D
## Native base properties (anon_motion_native.h), same names as the old variables:
## amount: 0..1, how much of the body the animation owns (fades in and out with availability).
## feet_amount: share of the feet that follow the clips rather than anon_body's stepped standing feet.
## leg_yaw: leg turn toward the travel direction (radians, about up). seated.
## globals: model-space globals of BONES after the latest update (rig rest faces +Z, feet at y 0).
## _phase, _air, _land (-1 idle), _was_airborne, _crouch.
var _ids := PackedInt32Array()
var _parent := PackedInt32Array()
var _rest_origin := PackedVector3Array()
var _rest_rotation: Array[Quaternion] = []
var _rest_global_inverse: Array[Basis] = []
var _clips: Dictionary = {}
var _weights: Dictionary = {}
var _times: Dictionary = {}
# Advance a gait at the player's travel rate. The shared native and
# script samplers accept the same phase and clip selection.
var _moving := false
var _step_speed := 0.0
var _stance := .0
var _forward_blend := 0.0
var _stride_blend := 0.0
## A planted clip can briefly lose its IK lock at the reach limit. Keep that
## continuous support distinct from a real heel strike. Desktop only.
var _support_mask := -1
var _drop_y := .0
var _run := .0
var _locks: Array[Dictionary] = [{}, {}]
var _index: Dictionary = {}
## True when native_bind() took this body's tables (the native update runs).
var _native := false

func _init(target: Skeleton3D) -> void:
	skeleton = target
	var rest_globals: Array[Transform3D] = []
	for bone_name: String in BONES:
		var id := skeleton.find_bone(bone_name)
		_index[bone_name] = _ids.size()
		_ids.append(id)
	for i in _ids.size():
		var id := _ids[i]
		var parent_name := skeleton.get_bone_name(skeleton.get_bone_parent(id)) if id >= 0 and skeleton.get_bone_parent(id) >= 0 else ""
		_parent.append(int(_index.get(parent_name, -1)))
		var rest := skeleton.get_bone_rest(id) if id >= 0 else Transform3D.IDENTITY
		_rest_origin.append(rest.origin)
		_rest_rotation.append(rest.basis.get_rotation_quaternion())
		_rest_global_inverse.append((skeleton.get_bone_global_rest(id).basis if id >= 0 else Basis.IDENTITY).inverse())
		rest_globals.append(skeleton.get_bone_global_rest(id) if id >= 0 else Transform3D.IDENTITY)
	globals = rest_globals
	for clip_name: StringName in LIBRARY.get_animation_list():
		var animation: Animation = LIBRARY.get_animation(clip_name)
		var tracks := PackedInt32Array()
		for bone_name: String in BONES:
			tracks.append(animation.find_track(NodePath("Model/an_new_anon_ARM/Skeleton3D:" + bone_name), Animation.TYPE_ROTATION_3D))
		var contact: PackedByteArray = animation.get_meta("contact", PackedByteArray()) if animation.has_meta("contact") else PackedByteArray()
		_clips[String(clip_name)] = {"animation": animation, "tracks": tracks,
			"hips": animation.find_track(NodePath("Model/an_new_anon_ARM/Skeleton3D:Hips"), Animation.TYPE_POSITION_3D),
			"contact": contact, "contact_fps": float(animation.get_meta("contact_fps", 30.0)) if animation.has_meta("contact_fps") else 30.0,
			"speed": float(animation.get_meta("ground_speed", 1.0)) if animation.has_meta("ground_speed") else 1.0,
			"strike": float(animation.get_meta("left_strike", 0.0)) if animation.has_meta("left_strike") else 0.0}
		_weights[String(clip_name)] = 0.0
		_times[String(clip_name)] = 0.0
	_native = _native_on and native_bind(skeleton, _ids, _parent, _rest_origin, _rest_rotation, _clips)

func valid() -> bool:
	return _ids.find(-1) == -1 and _clips.has("idle")

## state: speed (horizontal m/s, world), move_angle (travel direction from facing, radians,
## positive to the left), on_floor, crouch (0..1), seated (bool), scale (model scale).
## An empty state fades the animation out to the rest pose (couch rests, swimming, knockdown).
func update(delta: float, state: Dictionary) -> void:
	state = _stride(state,clampf(delta,0.,.1))
	if _native:
		native_update(delta, state)
		return
	_script_update(delta, state)

## update() in GDScript: the rollback path (NATIVE_MOTION false).
func _script_update(delta: float, state: Dictionary) -> void:
	delta = clampf(delta, 0.0, .1)
	var on := not state.is_empty()
	amount = move_toward(amount, 1.0 if on else 0.0, delta / .2)
	var scale := maxf(float(state.get("scale", 1.0)), .05)
	var speed := float(state.get("speed", 0.0)) / scale
	var on_floor := bool(state.get("on_floor", true))
	var sitting := bool(state.get("seated", false))
	_crouch = move_toward(_crouch, clampf(float(state.get("crouch", 0.0)), 0.0, 1.0), delta / .15)
	_air = 0.0 if on_floor or sitting else _air + delta
	var airborne := _air > AIR_GRACE
	if _was_airborne and not airborne and not sitting: _land = 0.0
	_was_airborne = airborne
	var wanted: Dictionary = {}
	for clip: String in _weights: wanted[clip] = 0.0
	var angle := wrapf(float(state.get("move_angle", 0.0)), -PI, PI)
	var backward := absf(angle) > deg_to_rad(110.0) and speed > .1
	var leg_target := 0.0
	if sitting:
		wanted["sit_idle"] = 1.0
	elif airborne:
		wanted["jump_loop"] = 1.0
	else:
		var stand := _stand_weights(speed)
		var crouched := {"crouch_idle": 1.0 - clampf(speed / CROUCH_WALK_FULL, 0.0, 1.0)}
		crouched["crouch_walk"] = 1.0 - float(crouched.crouch_idle)
		for clip: String in stand: wanted[clip] = float(stand[clip]) * (1.0 - _crouch)
		for clip: String in crouched: wanted[clip] = float(wanted.get(clip, 0.0)) + float(crouched[clip]) * _crouch
		if speed > .1:
			leg_target = clampf(wrapf(angle + PI, -PI, PI) if backward else angle, -MAX_LEG_TURN, MAX_LEG_TURN)
		if _land >= 0.0:
			var land_weight := (1.0 - clampf(speed / 1.5, 0.0, 1.0)) * (1.0 - smoothstep(.55, .85, _land))
			for clip: String in wanted: wanted[clip] = float(wanted[clip]) * (1.0 - land_weight)
			wanted["jump_land"] = land_weight
	seated = move_toward(seated, 1.0 if sitting else 0.0, delta / BLEND_TIME)
	leg_yaw = lerp_angle(leg_yaw, leg_target, 1.0 - exp(-delta / .2))
	var blend := 1.0 - exp(-delta / BLEND_TIME)
	var total := 0.0
	for clip: String in _weights:
		_weights[clip] = lerpf(float(_weights[clip]), float(wanted.get(clip, 0.0)), blend)
		if float(_weights[clip]) < .002: _weights[clip] = 0.0
		total += float(_weights[clip])
	if total > 0.0:
		for clip: String in _weights: _weights[clip] = float(_weights[clip]) / total
	# Shared gait phase: the blended cycle frequency at the rate each gait's planted foot needs.
	var frequency := 0.0
	var gait_weight := 0.0
	for clip: String in GAITS:
		var w := float(_weights.get(clip, 0.0))
		if w <= 0.0 or not _clips.has(clip): continue
		var data: Dictionary = _clips[clip]
		var animation: Animation = data.animation
		var rate := clampf(speed / maxf(float(data.speed), .05), MIN_RATE, WALK_MAX_RATE if clip == "walk" else MAX_RATE) * GAIT_PACE
		frequency += w * rate / animation.length
		gait_weight += w
	if gait_weight > 0.0: _phase = fposmod(_phase + (-1.0 if backward else 1.0) * frequency / gait_weight * delta, 1.0)
	for clip: String in _times:
		if clip in GAITS: continue
		_times[clip] = float(_times[clip]) + delta * (IDLE_RATE if clip == "idle" or clip == "crouch_idle" else 1.0)
	if _land >= 0.0:
		_land += delta
		_times["jump_land"] = .08 + _land
		if _land > 1.0: _land = -1.0
	if not airborne: _times["jump_loop"] = 0.0
	# Planted standing idle keeps anon_body's stepped feet (turning on the spot steps).
	var idle_feet := float(_weights.get("idle", 0.0)) + float(_weights.get("jump_land", 0.0))
	feet_amount = amount * clampf(1.0 - idle_feet, 0.0, 1.0)
	_script_sample(scale)

## The original clip table selects a leisurely walk up to 5.6 m/s.
## That takes a stride almost four metres long at normal desktop pace.
## Use the jog for running speeds and correct the cadence on the common
## phase clock. Never scale the player's actual motion or camera here.
func _stride(state:Dictionary,delta:float)->Dictionary:
	var scale:=maxf(float(state.get("scale",1.)),.05)
	var speed:=float(state.get("speed",.0))/scale
	_moving=state.get("on_floor",true) and not state.get("seated",false) and not state.is_empty() and speed>.1 and float(state.get("crouch",.0))<.25
	_step_speed=speed if _moving else .0
	_run=move_toward(_run,smoothstep(2.5,4.2,_step_speed),delta/.16)
	_stance=move_toward(_stance,1. if _moving else .0,delta/.13)
	if not _moving or speed<.75:return state
	var pick:=speed
	if speed>2.2:
		pick=lerpf(2.2,WALK_TOP,smoothstep(2.2,2.65,speed)) if speed<2.65 else lerpf(WALK_TOP,JOG_SPEED,smoothstep(2.65,4.1,speed))
		if speed>5.7:pick=lerpf(JOG_SPEED,SPRINT_SPEED,smoothstep(5.7,7.7,speed))
	var table:=_stand_weights(pick)
	var adjust:=.0
	for gait:String in table:
		var w:=float(table[gait])
		if gait=="idle" or w==0. or not _clips.has(gait):continue
		var row:Dictionary=_clips[gait]
		var duration:float=row.animation.length
		var authored:=maxf(float(row.speed),.05)
		var source:=clampf(pick/authored,MIN_RATE,WALK_MAX_RATE if gait=="walk" else MAX_RATE)*GAIT_PACE
		# Fit travel to the recorded stride while retaining its take-off and
		# landing timing at the faster desktop movement speeds.
		var max_rate := 2.18 if gait == "walk" else (1.41 if gait == "jog" else 1.49)
		var rate := clampf(speed / authored, 0.56, max_rate)
		adjust+=w*(rate-source)/duration
	var back:=absf(wrapf(float(state.get("move_angle",0.0)),-PI,PI))>deg_to_rad(110.)
	_phase=fposmod(_phase+(-adjust if back else adjust)*delta,1.)
	if is_equal_approx(speed,pick):return state
	var retimed:=state.duplicate()
	retimed.speed=pick*scale
	return retimed


## Desktop free movement only. Preserve lateral steps, airborne/seat poses,
## authored lengths and the shared clip clock used by both samplers.
func desktop_stride(state: Dictionary, delta: float) -> void:
	_support_mask = 0
	var speed := float(state.get("speed", 0.0)) / maxf(0.05, float(state.get("scale", 1.0)))
	var angle := absf(wrapf(float(state.get("move_angle", 0.0)), -PI, PI))
	var walking := bool(state.get("on_floor", false)) and not bool(state.get("seated", false))
	var pace := smoothstep(0.12, 1.0, speed) if walking else 0.0
	var crouch := clampf(float(state.get("crouch", 0.0)), 0.0, 1.0)
	var ease := 1.0 - exp(-clampf(delta, 0.0, 0.1) * 14.0)
	_forward_blend = lerpf(_forward_blend, pace * (1.0 - smoothstep(0.42, 1.1, angle)) * (1.0 - crouch), ease)
	_stride_blend = lerpf(_stride_blend, pace * (1.0 - crouch), ease)
	if not walking:
		_forward_blend = 0.0


## Pose the spine and clavicles from the motion library before solving for
## the eye and wrists. Local rotation is relative to the animated parent.
## No new rest translations, no limb scale, and no headset pose changes.
const STRIDE_BONES := ["Spine", "Chest", "UpperChest", "Neck", "LeftShoulder", "RightShoulder"]

func apply_stride(ik: SkeletonModifier3D, frame: Transform3D, scale: float, free_arms: bool) -> void:
	ik.stride_pose.clear()
	var weight := _stride_blend * amount
	if weight < 0.001: return
	for key: String in STRIDE_BONES:
		var i: int = _index[key]
		var basis := global_at(_parent[i]).basis.inverse() * global_at(i).basis
		var rest: Quaternion = _rest_rotation[i]
		ik.stride_pose[_ids[i]] = rest.slerp(basis.orthonormalized().get_rotation_quaternion(), weight)
	if free_arms:
		ik.knee_hints["left_elbow"] = supported_point("LeftLowerArm", frame, scale)
		ik.knee_hints["right_elbow"] = supported_point("RightLowerArm", frame, scale)


func stride_nod() -> float:
	var head: int = _index["Head"]
	var axis := (global_at(head).basis * _rest_global_inverse[head]).z
	return -asin(clampf(axis.y, -1.0, 1.0)) * 0.42 * _stride_blend * amount


func supported_point(key: String, frame: Transform3D, scale: float) -> Vector3:
	var p := point(key, frame, scale)
	p.y -= _drop_y * _stance
	return p - frame.basis.x * (global_at(0).origin.x * 0.58 * _forward_blend * scale)

func _stand_weights(speed: float) -> Dictionary:
	if speed < WALK_FULL: return {"idle": 1.0 - speed / WALK_FULL, "walk": speed / WALK_FULL}
	if speed < WALK_TOP: return {"walk": 1.0}
	if speed < JOG_SPEED:
		var t := (speed - WALK_TOP) / (JOG_SPEED - WALK_TOP)
		return {"walk": 1.0 - t, "jog": t}
	var u := clampf((speed - JOG_SPEED) / (SPRINT_SPEED - JOG_SPEED), 0.0, 1.0)
	return {"jog": 1.0 - u, "sprint": u}

func _clip_time(clip: String) -> float:
	var data: Dictionary = _clips[clip]
	var animation: Animation = data.animation
	if clip in GAITS: return fposmod(float(data.strike) + _phase * animation.length, animation.length)
	var t := float(_times.get(clip, 0.0))
	return fposmod(t, animation.length) if animation.loop_mode != Animation.LOOP_NONE else clampf(t, 0.0, animation.length)

## Blended contact of one foot (0 left, 1 right) under the current weights.
func contact(foot: int) -> float:
	return native_contact(foot) if _native else _script_contact(foot)

func _script_contact(foot: int) -> float:
	var value := 0.0
	for clip: String in _weights:
		var w := float(_weights[clip])
		if w <= 0.0: continue
		var data: Dictionary = _clips[clip]
		var flags: PackedByteArray = data.contact
		if flags.is_empty():
			value += w
			continue
		var frame := clampi(int(round(_clip_time(clip) * float(data.contact_fps))), 0, flags.size() - 1)
		if flags[frame] & (1 << foot): value += w
	return value

func _script_sample(scale: float) -> void:
	var count := _ids.size()
	var out: Array[Transform3D] = globals
	var rotations: Array[Quaternion] = []
	rotations.assign(_rest_rotation)
	var hips := _rest_origin[0]
	var accumulated := 0.0
	for clip: String in _weights:
		var w := float(_weights[clip])
		if w <= 0.0: continue
		var data: Dictionary = _clips[clip]
		var animation: Animation = data.animation
		var tracks: PackedInt32Array = data.tracks
		var t := _clip_time(clip)
		accumulated += w
		var share := w / accumulated
		for i in count:
			if tracks[i] < 0: continue
			var q: Quaternion = animation.rotation_track_interpolate(tracks[i], t)
			rotations[i] = q if share >= 1.0 else rotations[i].slerp(q, share)
		if int(data.hips) >= 0:
			var p: Vector3 = animation.position_track_interpolate(int(data.hips), t)
			hips = p if share >= 1.0 else hips.lerp(p, share)
	for i in count:
		var q := _rest_rotation[i].slerp(rotations[i], amount) if amount < 1.0 else rotations[i]
		var origin := _rest_origin[0].lerp(hips, amount) if i == 0 else _rest_origin[i]
		skeleton.set_bone_pose_rotation(_ids[i], q)
		if i == 0: skeleton.set_bone_pose_position(_ids[0], origin)
		var local := Transform3D(Basis(q), origin)
		out[i] = out[_parent[i]] * local if _parent[i] >= 0 else local
	globals = out

## Return every animated bone to its rest pose (the body leaves animation entirely).
func reset_pose() -> void:
	for i in _ids.size():
		skeleton.set_bone_pose_rotation(_ids[i], _rest_rotation[i])
		if i == 0: skeleton.set_bone_pose_position(_ids[0], _rest_origin[0])
	amount = 0.0
	feet_amount = 0.0
	_stance=0.
	_stride_blend=0.0
	_forward_blend=0.0
	_run=0.
	_drop_y=0.
	for lock: Dictionary in _locks: lock.clear()

## World transform of an animated bone as an IK target: the target's basis composes with the
## bone's global rest in valve_body_ik.gd, so the rest is divided out here.
func target(bone_name: String, frame: Transform3D, scale: float) -> Transform3D:
	var i := int(_index.get(bone_name, -1))
	if i < 0: return Transform3D.IDENTITY
	var g := global_at(i)
	if bone_name == "Hips" and _forward_blend > 0.001:
		# Retain weight transfer while keeping the belt near the travel line.
		g.origin.x *= 1.0 - 0.58 * _forward_blend
	return Transform3D(frame.basis * g.basis * _rest_global_inverse[i], frame.origin + frame.basis * (g.origin * scale))

func point(bone_name: String, frame: Transform3D, scale: float) -> Vector3:
	var i := int(_index.get(bone_name, -1))
	return frame.origin + frame.basis * (global_at(i).origin * scale) if i >= 0 else frame.origin

## Model-space pelvis position of the seated clip (for anchoring the hips on a seat).
func seated_hips() -> Vector3:
	var data: Dictionary = _clips.get("sit_idle", {})
	if data.is_empty() or int(data.hips) < 0: return _rest_origin[0]
	var animation: Animation = data.animation
	return animation.position_track_interpolate(int(data.hips), 0.0)

## Animated foot target, held where it landed while the clip says it is planted. The part of the
## foot on the ground (heel/ankle while flat, the ball once the heel lifts) is kept still by
## cancelling its horizontal world motion, so the clip's own heel-to-toe roll still plays.
func foot_target(foot: int, frame: Transform3D, scale: float, delta: float) -> Transform3D:
	var animated := target("LeftFoot" if foot == 0 else "RightFoot", frame, scale)
	var ball := point("LeftToes" if foot == 0 else "RightToes", frame, scale)
	if _forward_blend > 0.001:
		# Narrow only the excess stride width before acquiring a world lock.
		# Translate ankle and toe together so rolling and release stay coherent.
		var across := (animated.origin - frame.origin).dot(frame.basis.x)
		var trim := minf(0.038 * scale, maxf(0.0, absf(across) - 0.056 * scale) * 0.54)
		var inward := frame.basis.x * signf(across) * trim * _forward_blend
		animated.origin -= inward
		ball -= inward
	var heel:=animated.basis*Vector3(.0,-.118,-.043)
	var front:=target("LeftToes" if foot==0 else "RightToes",frame,scale).basis*Vector3(.0,-.021,.062)
	var heel_y:=animated.origin.y+heel.y*scale
	var sole_y:=minf(ball.y-.024*scale,ball.y+front.y*scale)
	var toe_pivot:=sole_y<heel_y-.022*scale
	var lock: Dictionary = _locks[foot]
	if _stance==.0:
		lock.erase("lift")
		lock.erase("off")
	var planted := contact(foot) >= .5 and seated < .5 and _air <= AIR_GRACE and feet_amount > .5
	if _support_mask >= 0 and planted: _support_mask |= 1 << foot
	# Fit either the heel or the ball to the floor. Release with the
	# existing airborne swing and leave the clip in charge in a seat.
	if _stance>0.:
		var dz:=frame.origin.y-minf(heel_y,sole_y)
		var arrival:=fposmod(_phase-.5*foot,1.)
		var before:=smoothstep(.82,.996,arrival) if arrival>.68 and _run>.0 else .0
		var hit:=clampf(dz,-.14*scale,.08*scale) if planted else maxf(.0,dz)
		if planted:
			lock.lift=hit
		else:
			var old:float=lock.get("lift",.0)
			hit=maxf(dz,move_toward(old,0.,delta*1.7*scale))
			hit=lerpf(hit,clampf(dz,-.113*scale,.08*scale),before*_run)
			lock.lift=hit
		animated.origin.y+=hit*_stance
		ball.y+=hit*_stance
	# The heel comes up, then the toes leave the ground. On a long
	# stride the trailing leg may reach full extension a frame or two
	# before the clip would have lifted. Push off at that point. Do not
	# drop a planted foot back down until the next actual landing.
	if not planted:lock.erase("off")
	elif lock.has("off"):planted=false
	var shift := Vector3.ZERO
	if lock.has("ankle"): shift = lock["shift"]
	elif lock.has("shift"): shift = Vector3(lock["shift"]) * (1.0 - smoothstep(0.0, 1.0, float(lock.get("release", 0.0)) / (.092 if _moving else LOCK_RELEASE_TIME)))
	if planted and lock.has("ankle"):
		var moved: Vector3 = ball - Vector3(lock["ball"]) if toe_pivot else animated.origin - Vector3(lock["ankle"])
		moved.y = 0.0
		shift -= moved
		if shift.length() > LOCK_SLACK * scale: planted = false
		if _moving and _drop(foot,frame,scale,animated.origin+shift) > _range_drop(frame,scale):
			# Keep the last attainable offset instead of adding the
			# motion that would overextend the knee.
			planted=false
		if not planted and _moving:lock["off"]=true
	if planted:
		lock["shift"] = shift
		lock.erase("release")
		lock["ankle"] = animated.origin
		lock["ball"] = ball
		return Transform3D(animated.basis, animated.origin + shift)
	if lock.has("off") and lock.has("shift"):
		var d:=_drop(foot,frame,scale,animated.origin+Vector3(lock.shift))
		if d>.0: animated.origin.y+=minf(d,.055*scale)
	lock.erase("ankle")
	lock.erase("ball")
	if lock.has("shift"):
		# Let go: ease the held offset back onto the clip.
		lock["release"] = float(lock.get("release", 0.0)) + delta
		var t := smoothstep(0.0, 1.0, float(lock["release"]) / (.092 if _moving else LOCK_RELEASE_TIME))
		if t >= 1.0:
			lock.clear()
			return animated
		return Transform3D(animated.basis, animated.origin + Vector3(lock["shift"]) * (1.0 - t))
	return animated

func _belt()->float:
	return .928-.024*cos(TAU*(_phase*2.0-.24))


func _range_drop(frame:Transform3D,scale:float)->float:
	var hips:=point("Hips",frame,scale)
	var height:=.027*scale
	# During a run the height for the next support is known before
	# touchdown. Release on the toe when even that height is too high.
	return lerpf(height,maxf(.0,hips.y-frame.origin.y-(_belt()-.004)*scale),_run)


func _drop(k:int,frame:Transform3D,scale:float,target_point:Vector3)->float:
	var side:="Left" if k==0 else "Right"
	var height:=point(side+"UpperLeg",frame,scale)-target_point
	var reach:=(_rest_origin[_index[side+"LowerLeg"]].length()+_rest_origin[_index[side+"Foot"]].length()-.003)*scale
	var h2:=reach*reach-height.x*height.x-height.z*height.z
	return maxf(.0,height.y-sqrt(maxf(.0,h2)))


## Both leg targets must be reachable *before* the spine tries to
## meet the head. Lower the belt just far enough to bend the knees.
## Neither the camera nor a held object receives the translation.
func pelvis_drop(frame:Transform3D,scale:float,left:Vector3,right:Vector3)->float:
	if _stance<=0. or feet_amount<.5:return 0.
	var need:=maxf(_drop(0,frame,scale,left) if foot_locked(0) else .0,_drop(1,frame,scale,right) if foot_locked(1) else .0)
	var hips:=point("Hips",frame,scale)
	# Preserve the weight shift of the walk. Running has a short flight
	# between supports. Drop the belt over the landing and spring up off
	# the toes on a continuous curve rather than copying the much slower
	# authored rise over a few frames. Head and camera stay independent.
	var height:=_belt()
	var carry:=hips.y-frame.origin.y-height*scale
	var demand:=minf(.029*scale,need)
	demand=lerpf(demand,maxf(carry,minf(need,_range_drop(frame,scale))),_run)
	_drop_y=lerpf(maxf(demand,_drop_y-.010*scale),demand,_run)
	return _drop_y*_stance


## Foot locks are expressed in world metres. Move them with the floor
## before testing the next animation sample against the old ankle.
func carry_locks(before: Vector3, after: Vector3, turn: Basis, reset: bool) -> void:
	for lock: Dictionary in _locks:
		if reset:
			lock.clear()
			continue
		if lock.has("ankle"):
			lock.ankle = after + turn * (Vector3(lock.ankle) - before)
			lock.ball = after + turn * (Vector3(lock.ball) - before)
		if lock.has("shift"): lock.shift = turn * Vector3(lock.shift)


## Even with zero blend, an offset from the last stride may still be easing out.
func has_foot_offsets() -> bool:
	return not _locks[0].is_empty() or not _locks[1].is_empty()


## A foot is held in place this tick.
func foot_locked(foot: int) -> bool:
	return _locks[foot].has("ankle")

func weights() -> Dictionary:
	return native_weights() if _native else _weights.duplicate()
