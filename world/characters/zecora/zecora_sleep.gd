extends SkeletonModifier3D
## Separate the bracelets from the other foreleg while she curls up or rolls over.
## The live FK and baked paths both finish here, before the head and hair follow.

const LIMITS := preload("res://world/characters/locomotion/pony_joint_limits.gd")
enum Joint { ELBOW_L, ELBOW_R, SHOULDER_L, SHOULDER_R, FLANK_L, FLANK_R, HEAD, NECK,
	TOE_L, TOE_R, HOOF_L, HOOF_R, HIPS, TAIL_BASE, TAIL_BEND, TAIL_END }
const JOINTS := [&"pony_lowerArm_L", &"pony_lowerArm_R", &"pony_shoulder_L",
	&"pony_shoulder_R", &"pony_flank_L", &"pony_flank_R", &"pony_head", &"pony_neck1",
	&"pony_finger_L", &"pony_finger_R", &"pony_hoof_L", &"pony_hoof_R", &"pony_hips",
	&"pony_tail_01", &"pony_tail_02", &"pony_tail_05"]

# Points along the weighted sole rims in left toe space, in mm. A planted toe
# point alone misses the edge of the hoof as it turns onto its side.
const FRONT := [Vector3(-85, -34, 35), Vector3(-64, 45, 1), Vector3(-59, -75, -15),
	Vector3(-63, -9, -21), Vector3(-66, 46, 20), Vector3(-57, -65, -31), Vector3(-50, -78, -16),
	Vector3(-79, -36, 14), Vector3(-75, -55, 14), Vector3(-48, 15, -45)]
const BACK := [Vector3(-78, 73, 24), Vector3(-74, -37, 20), Vector3(-90, 77, -23),
	Vector3(-64, -35, 33), Vector3(-63, 84, 13), Vector3(-91, 16, -1), Vector3(-101, 46, -63),
	Vector3(-66, -44, 23), Vector3(-79, 84, -2), Vector3(-63, -5, 46), Vector3(-92, 59, -8)]

# The curved brush reaches past the end of the spring chain. Its lowest
# silhouette points in the final tail joint's frame, also in mm.
const BRUSH := [Vector3(-86, 142, 23), Vector3(-69, 64, -56), Vector3(-66, 178, 122),
	Vector3(-8, 192, 123), Vector3(-75, 126, -29), Vector3(-86, 159, 67), Vector3(-8, 136, 209),
	Vector3(-55, 153, -11), Vector3(-62, 22, -57), Vector3(-61, 122, -50), Vector3(-71, 82, -51)]
# The merged silhouette is bound to pony_tail_05 on the body skeleton.
const FAR_BRUSH := [Vector3(-103, -59, 79), Vector3(-33, 51, 75), Vector3(-93, -159, 58),
	Vector3(-55, 20, 85), Vector3(-104, -167, 18), Vector3(-31, 73, 48), Vector3(-76, -23, 88),
	Vector3(-112, -126, 64), Vector3(-136, -92, 24), Vector3(-64, 23, 75), Vector3(-81, -14, 84),
	Vector3(-47, 12, 89)]
# X/Z swing in degrees after the six springs settle on the near rig.
const CURL := [Vector2(22.1, -11.96), Vector2(21.63, -2.88), Vector2(18.7, -24.8),
	Vector2(12.88, -23.95), Vector2(4.7, -9.0), Vector2(-2.12, 3.72)]
const SIDE := [Vector2(-0.03, 1.03), Vector2(-0.04, 1.42), Vector2(0.02, 1.68),
	Vector2(0.12, 2.24), Vector2(0.17, 3.07), Vector2(0.09, 4.18)]

var _brush := -1
var _tip := -1
var _pony: Node3D
var _indices := PackedInt32Array()
var _limits := LIMITS.new()


func bind(actor: Node3D) -> void:
	_pony = actor
	name = &"ZecoraSleep"
	var rig: Skeleton3D = actor.skeleton
	rig.add_child(self)
	# Keep later interaction modifiers in control of the finished resting pose.
	var proportions := rig.get_node_or_null(^"FillyProportions")
	if proportions != null: rig.move_child(self, proportions.get_index() + 1)
	for label: StringName in JOINTS:
		var bone := rig.find_bone(label)
		if bone < 0 or rig.get_bone_parent(bone) < 0:
			active = false
			push_error("Missing Zecora sleep joint " + String(label))
			return
		_indices.append(bone)
	if actor.tail_motion != null and actor.hair_skeleton != null:
		_brush = actor.hair_skeleton.find_bone(&"mTail4")
		_tip = actor.hair_skeleton.find_bone(&"mTail6")
		if _brush >= 0 and _tip >= 0:
			actor.tail_motion.modification_processed.connect(_brush_contact)


# A frozen sleeper has a single skin refresh when the live hair replaces the
# distant mesh. Start its springs at rest in this pose, clear the old
# interpolation sample and leave the regular sleep clock parked.
func resume_hair() -> void:
	var motion: SkeletonModifier3D = _pony.tail_motion
	if motion == null or _pony.posture._sleep_style not in ["head_down", "side"]: return
	var springs: RefCounted = motion.springs
	var angles := SIDE if _pony.posture._sleep_style == "side" else CURL
	if springs == null or springs.bones.size() != angles.size(): return
	motion.reset_history()
	motion._settled = false
	motion._to = []
	springs.reset()
	springs._last_anchor = Vector3.INF
	for i in angles.size():
		var bend: Vector2 = angles[i] * (PI / 180.0)
		springs.angles[i] = Vector3(bend.x, 0.0, bend.y).limit_length(springs.angle_limits[i])


func _process_modification() -> void:
	var rest: RefCounted = _pony.posture
	if rest == null or not rest.active(): return
	# The actor's current lying envelope is distinct from the native walking table.
	_limits.joints = _pony.joint_limits.joints
	if rest.kind == "lie_down" and rest._sleep_blend > 0.0 and rest._sleep_style in ["head_down", "side"]:
		_settle(rest)
	# The shadow proxy uses the same body binds. Keep them ready when the
	# camera crosses its distance threshold after a sleeper has frozen.
	if _pony.sim_tier == _pony.SimTier.FAR or _pony._shadow_proxy or rest._sleep_blend >= 1.0:
		_far_tail(rest)


func _settle(rest: RefCounted) -> void:
	var t := smoothstep(0.0, 1.0, float(rest._sleep_blend))
	var arc := 4.0 * t * (1.0 - t)
	# A cuddle can start halfway through lying down. Ease into the held
	# roll if the entry finishes before the sleep blend, and out on waking.
	var fold := 0.0
	var rise := 0.0
	if rest.phase in ["enter", "reverse"]:
		fold = arc * (1.0 - smoothstep(0.84, 1.0, float(rest.progress)))
	elif rest.phase == "exit":
		rise = arc * smoothstep(0.0, 0.1, float(rest.source_time))
	var roll := arc - fold - rise
	if rest._sleep_style == "head_down":
		# Lower arms first, then shoulders. The chin rests over the parted hooves.
		_turn(Joint.ELBOW_L, Vector3(5.8, 3.0, 5.4) * t)
		_turn(Joint.ELBOW_R, Vector3(2.0, 0.0, 0.0) * t)
		_turn(Joint.SHOULDER_L, Vector3(1.5, 7.0, 0.0) * t
			+ Vector3(1.0, 3.0, -6.0) * fold + Vector3(1.5, 0.0, 0.0) * rise
			+ Vector3(0.0, 1.25, 0.0) * roll)
		_turn(Joint.SHOULDER_R, Vector3(5.0, -18.0, 2.0) * t
			+ Vector3(1.0, -3.0, 5.0) * fold + Vector3(0.0, -2.0, 2.0) * rise)
	else:
		# The upper leg passes above the lower one during the roll.
		var left := Vector3(0.0, 2.8, -8.3) * t + Vector3(2.0, 8.0, -5.0) * arc
		var reach := Vector3(11.0, 4.0, -3.0).lerp(Vector3(0.0, -4.0, -12.0), t)
		var right := Vector3(0.0, -25.0, -1.2) * t + reach * arc
		_turn(Joint.SHOULDER_L, left
			+ Vector3(0.0, 4.0, -5.0) * fold + Vector3(4.0, -3.0, -3.0) * rise + Vector3(0.0, 2.0, -2.0) * roll)
		_turn(Joint.SHOULDER_R, right + Vector3(8.0, -4.0, 2.0) * fold + Vector3(0.0, -2.0, 0.0) * roll)
		_turn(Joint.FLANK_L, Vector3(0.0, 10.0, -12.55) * t + Vector3(-2.0, -5.0, 0.0) * rise)
		_turn(Joint.FLANK_R, Vector3(0.0, 10.0, -1.95) * t)
		# Roll the head back over its neck to give the lower earring room.
		_turn(Joint.HEAD, Vector3(0.0, 0.0, -9.8) * t)
		_turn(Joint.NECK, Vector3(0.0, -0.5, 9.0) * t)
	if arc > 0.0: _support(arc, rest._sleep_style == "side")


func _support(arc: float, side: bool) -> void:
	var rig := get_skeleton()
	var lowest := 0.0
	for i in 4:
		var foot := _indices[Joint.TOE_L + i]
		var point := _sole(rig.get_bone_global_pose(foot), i)
		# Draw in the lower limbs during the swing without extending their reach.
		if side and point < -0.06 and i != 2:
			var bend := minf(-point - 0.06, 0.09) * 100.0 * arc
			_turn(Joint.SHOULDER_L + i, Vector3(0.0, 0.0, -bend))
			point = _sole(rig.get_bone_global_pose(foot), i)
		lowest = minf(lowest, point)
	# Like the native sleep rise, use the visual pelvis for the rest of the lift.
	# Leave the collision capsule, bed compression and support plane unchanged.
	var lift := minf(-lowest, 0.19 * smoothstep(0.0, 0.15, arc))
	if lift > 0.0:
		var hips := _indices[Joint.HIPS]
		rig.set_bone_pose_position(hips, rig.get_bone_pose_position(hips) + Vector3.UP * lift)


func _sole(toe: Transform3D, index: int) -> float:
	var up := toe.basis.transposed() * Vector3.UP
	if index % 2 == 1: up.z = -up.z
	var bottom := INF
	for rim: Vector3 in (FRONT if index < 2 else BACK):
		bottom = minf(bottom, up.dot(rim))
	return toe.origin.y + bottom * 0.001


func _turn(index: int, degrees: Vector3) -> void:
	var angles := degrees * (PI / 180.0)
	_rotate(index, Basis(Vector3.BACK, angles.z) * Basis(Vector3.RIGHT, angles.x) * Basis(Vector3.UP, angles.y))


func _rotate(index: int, turn: Basis) -> void:
	var rig := get_skeleton()
	var bone := _indices[index]
	var parent := rig.get_bone_global_pose(rig.get_bone_parent(bone)).basis.orthonormalized()
	var target := parent.transposed() * turn * parent * Basis(rig.get_bone_pose_rotation(bone))
	var bounded := _limits.constrain(bone, target)
	rig.set_bone_pose_rotation(bone, bounded.orthonormalized().get_rotation_quaternion())


# Native springs land the chain. Only the tuft outside that chain needs a last
# swing, after spring integration and before the skin samples this frame.
func _brush_contact() -> void:
	var rest: RefCounted = _pony.posture
	if rest == null or rest.kind != "lie_down" or not rest.active(): return
	if rest._sleep_blend <= 0.0 or rest._sleep_blend >= 1.0: return
	if rest._sleep_style not in ["head_down", "side"]: return
	var hair: Skeleton3D = _pony.hair_skeleton
	var body: Skeleton3D = _pony.skeleton
	var frame := body.global_transform.affine_inverse() * hair.global_transform
	var tip := frame * hair.get_bone_global_pose(_tip)
	var low := Vector3.ZERO
	for point: Vector3 in BRUSH:
		var sample := tip * (point * 0.001)
		if sample.y < low.y: low = sample
	if low.y >= 0.0: return
	var pivot := frame * hair.get_bone_global_pose(_brush).origin
	var lever := low - pivot
	var axis := lever.cross(Vector3.UP)
	if axis.length_squared() < 0.000001: return
	var target := asin(clampf((0.003 - pivot.y) / lever.length(), -1.0, 1.0))
	var turn := clampf(target - atan2(lever.y, axis.length()), 0.0, deg_to_rad(14.0))
	var parent := frame * hair.get_bone_global_pose(hair.get_bone_parent(_brush))
	var local := parent.basis.orthonormalized().transposed() * axis.normalized()
	var rotated := Quaternion(local.normalized(), turn) * hair.get_bone_pose_rotation(_brush)
	var neutral := hair.get_bone_rest(_brush).basis.orthonormalized().get_rotation_quaternion()
	var limit := deg_to_rad(float(_pony.identity.tail_bend_limits_deg[3]))
	var angle := neutral.angle_to(rotated)
	if angle > limit: rotated = neutral.slerp(rotated, limit / angle)
	hair.set_bone_pose_rotation(_brush, rotated.normalized())


# FAR parks the spring rig. Find the least bend in the two body joints that
# keeps the merged brush above the support plane as the hips tip and descend.
func _far_tail(rest: RefCounted) -> void:
	var rig := get_skeleton()
	var base := rig.get_bone_global_pose(_indices[Joint.TAIL_BASE]).origin
	var bend := rig.get_bone_global_pose(_indices[Joint.TAIL_BEND]).origin
	var tip := rig.get_bone_global_pose(_indices[Joint.TAIL_END])
	var side := smoothstep(0.75, 1.0, float(rest._sleep_blend)) if rest._sleep_style == "side" else 0.0
	var first := Vector3(-59.0, 0.0, 2.5) if rest.kind == "sit" else Vector3(-41.0, 14.0, -41.0)
	var second := Vector3(-74.0, -7.0, 2.0) if rest.kind == "sit" else Vector3(-24.0, 18.0, -27.0)
	var limits: Array = _pony.identity.tail_bend_limits_deg
	var a := deg_to_rad(minf(first.length(), limits[0]))
	var b := deg_to_rad(minf(second.length(), limits[1]))
	var lower := -0.12 * side
	var upper := 1.0
	for step in 8:
		var amount := lower if step == 0 else (lower + upper) * 0.5
		var root := Basis(first.normalized(), a * amount)
		var next := Basis(second.normalized(), b * amount)
		var end := base + root * (bend - base + next * (tip.origin - bend))
		var up := (root * next * tip.basis).transposed() * Vector3.UP
		var bottom := INF
		for point: Vector3 in FAR_BRUSH: bottom = minf(bottom, up.dot(point))
		if end.y + bottom * 0.001 < 0.004:
			lower = amount
		else:
			upper = amount
			if step == 0: break
	if upper == 0.0 and side == 0.0: return
	_rotate(Joint.TAIL_BEND, Basis(second.normalized(), b * upper))
	_rotate(Joint.TAIL_BASE, Basis(Vector3.UP, deg_to_rad(2.0) * side) * Basis(first.normalized(), a * upper))
