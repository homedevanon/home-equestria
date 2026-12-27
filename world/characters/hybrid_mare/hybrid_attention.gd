extends HybridAttentionNative
## Where the hybrid mare puts her head and eyes when nothing else claims them.
##
## Two layers on top of PonySecondaryMotion's rare random glances:
## - Player attention: when the player is close and roughly in front, she turns her head and
##   eyes to them in sessions (look, hold, look away, look back), closer = more of the time.
## - Idle head life: when resting with nobody to watch, small looks, tilts and nods every few
##   seconds so the head is never parked; occasionally a look at the ground.
## Only `secondary.look_toward` is driven (the native neck joint limits still apply through
## apply_pose), so the OpenPony head follows through HybridNeckLink like any other gaze.
##
## CPU port (2026-12-07, unit pony_face): every member below marked "# native" lives in the
## native base HybridAttentionNative (native/pony_solver/src/pony_face_native.cpp) under the same
## name and default. Its _native_advance() is _script_advance() in C++; a new idle look still runs
## _start_idle_look() here. native_quiet() tells hybrid_mare.gd that nothing is in flight
## (HIDDEN_FACE_SKIP). Rollback: NATIVE_ADVANCE = false.
const NATIVE_ADVANCE := true

## Farther than this the player is scenery; nearer than `close_distance` she nearly never
## looks away.
# var notice_distance := 5.0  # native
# var close_distance := 1.8  # native
# var field_of_view := deg_to_rad(80.0)  # native
## Head-frame pitch/yaw limits (radians); native joint limits clamp again inside the pose.
# var pitch_limits := Vector2(deg_to_rad(-25.0), deg_to_rad(40.0))  # native
# var yaw_limit := deg_to_rad(50.0)  # native

## Outputs for the caller (eyes and expressions).
# var engaged := false  # native
# var interest := 0.0            # 0..1, eased; how much she is "with" the player right now  # native
## Nearer than this to her listen point a target is ignored. A booping finger at her muzzle sets
## it lower (hybrid_mare.gd) so her eyes stay on it.
# var min_distance := 0.05  # native
## A finger coming to her nose (hybrid_mare.gd sets it): her head holds the turn it already had
## and only her eyes follow, so the nose stays where the finger is aimed (dev 2026-10-29).
# var head_hold := false  # native
# var eye_target := Vector3.ZERO # world point for OpenPonyEyeMotion.target_world  # native
# var last_angles := Vector3.ZERO  # native
# var idle_looks := 0            # counter for tests  # native

# var rng := RandomNumberGenerator.new()  # native
# var _session := 0.0   # >0: seconds left in a look; <0: seconds left in a look-away  # native
# var _idle_wait := 2.0  # native
# var _idle_angles := Vector3.ZERO  # native
# var _idle_time := 0.0  # native
# var _idle_duration := 0.0  # native
## Last player-look turn (radians), kept through the close dead zone.
# var _yaw := 0.0  # native
## Horizontal distance from her listen point under which the turn toward him holds still.
const FLAT_DEAD_ZONE := 0.25
# var _holding := false  # native
# var _held_angles := Vector3.ZERO  # native


func _init() -> void:
	# From the global generator: random in game, repeatable in a test that calls seed().
	rng.seed = randi()
	_idle_wait = rng.randf_range(1.5, 4.0)


## `mare` is the locomotion body (for its frame and profile), `target` the player's head
## (camera) or null, `resting` whether she is standing still and quiet.
func advance(delta: float, mare: Node3D, target: Node3D, resting: bool, conversation := false) -> void:
	if NATIVE_ADVANCE:
		_native_advance(delta, mare, target, resting, conversation)
		return
	_script_advance(delta, mare, target, resting, conversation)


## advance() in script (the rollback).
func _script_advance(delta: float, mare: Node3D, target: Node3D, resting: bool, conversation := false) -> void:
	if head_hold:
		# Where her head is now, not where it was still turning to: that target could be a
		# glance away, and easing to it moved the nose 12 cm under the finger (lab 2026-10-29).
		if not _holding: _held_angles = mare.secondary.gaze_angles
		_holding = true
		if target != null and is_instance_valid(target): eye_target = target.global_position
		engaged = true
		interest = move_toward(interest, 1.0, delta / 0.6)
		mare.secondary.look_toward(_held_angles, 0.4)
		return
	_holding = false
	var visible := false
	var angles := Vector3.ZERO
	var closeness := 0.0
	if target != null and is_instance_valid(target):
		var hip: float = float(mare.get("profile").hip_height) if mare.get("profile") != null else 0.6
		var head_height: Vector3 = mare.global_position + Vector3.UP * hip * 1.4
		if mare.has_method("listen_point"): head_height = mare.listen_point()
		var to_target: Vector3 = target.global_position - head_height
		var distance := to_target.length()
		if is_finite(distance) and (conversation or distance < notice_distance) and distance > min_distance:
			var local: Vector3 = mare.global_basis.inverse() * to_target
			var yaw := atan2(-local.x, -local.z)
			var seen := absf(yaw) < field_of_view
			# Keep the close hold. Past her shoulder, release the neck before atan2 changes
			# sign. Latching the old side until the opposite 50° mark asked for a 100° reversal.
			var flat := Vector2(local.x, local.z).length()
			var reach := 1.0
			if flat < FLAT_DEAD_ZONE:
				yaw = _yaw
			elif absf(yaw) > PI * .5:
				reach = 1.0 - smoothstep(PI * .5, deg_to_rad(165.0), absf(yaw))
			_yaw = clampf(yaw, -yaw_limit, yaw_limit) * reach
			if conversation or seen:
				var pitch := atan2(local.y, flat)
				angles = Vector3(clampf(pitch, pitch_limits.x, pitch_limits.y) * reach, _yaw, 0.0)
				visible = true
				closeness = 1.0 - smoothstep(close_distance, notice_distance, distance)
				eye_target = target.global_position
	# Sessions: a look lasts longer and the breaks get shorter the closer the player is.
	if visible and conversation:
		# Speaking is an explicit fixation; random sessions must never interrupt it.
		# Anatomical limits still clamp the neck while the body turns toward the listener.
		_session = 0.5
	elif visible:
		if _session == 0.0:
			_session = rng.randf_range(3.0, 7.0) + closeness * 6.0
		elif _session > 0.0:
			_session = maxf(_session - delta, 0.0)
			if _session == 0.0:
				# Look away for a moment; when the player is right there, only briefly.
				_session = -(rng.randf_range(1.5, 4.0) * lerpf(1.0, 0.25, closeness))
				_start_idle_look(true)
		else:
			_session = minf(_session + delta, 0.0)
	else:
		_session = 0.0
	# The secondary spring keeps its last target between random looks. Release a lost
	# fixation once so an ordinary passer-by can disappear behind her without a stuck turn.
	if engaged and not visible:
		mare.secondary.look_toward(Vector3.ZERO, 0.4)
	engaged = visible and _session > 0.0
	interest = move_toward(interest, 1.0 if engaged else 0.0, delta / 0.6)
	if engaged:
		last_angles = angles
		# Refresh every tick: look_toward is a timed override, this keeps it live and lets the
		# navigator's own rare glances coexist (they only run when this is not refreshing).
		mare.secondary.look_toward(angles, 0.4)
		return
	if not resting:
		return
	# Idle head life.
	if _idle_time > 0.0:
		_idle_time -= delta
		mare.secondary.look_toward(_idle_angles, 0.4)
		return
	_idle_wait -= delta
	if _idle_wait <= 0.0:
		_start_idle_look(false)


func _start_idle_look(brief: bool) -> void:
	var roll := rng.randf_range(-1.0, 1.0)
	var pick := rng.randf()
	if pick < 0.15:
		# A look at the ground in front of her.
		_idle_angles = Vector3(deg_to_rad(rng.randf_range(-35.0, -22.0)), deg_to_rad(rng.randf_range(-12.0, 12.0)), 0.0)
	elif pick < 0.45:
		# A curious tilt: mostly roll, a little pitch.
		_idle_angles = Vector3(deg_to_rad(rng.randf_range(-6.0, 8.0)), deg_to_rad(rng.randf_range(-10.0, 10.0)), deg_to_rad(9.0) * signf(roll))
	elif pick < 0.7:
		# Small nod / lift.
		_idle_angles = Vector3(deg_to_rad(rng.randf_range(-14.0, 10.0)), deg_to_rad(rng.randf_range(-6.0, 6.0)), 0.0)
	else:
		# A look to one side.
		_idle_angles = Vector3(deg_to_rad(rng.randf_range(-8.0, 6.0)), deg_to_rad(rng.randf_range(14.0, 32.0)) * signf(roll), deg_to_rad(roll * 3.0))
	_idle_duration = rng.randf_range(1.2, 2.8) if not brief else rng.randf_range(0.8, 1.6)
	_idle_time = _idle_duration
	_idle_wait = rng.randf_range(2.5, 6.5)
	idle_looks += 1
