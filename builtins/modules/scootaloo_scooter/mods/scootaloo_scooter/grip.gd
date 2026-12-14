extends SkeletonModifier3D
## Scootaloo's front hooves on the scooter's handlebars (user 2026-11-28). Added last under her body
## skeleton while she rides: each frame, after her own pose, each front leg is bent so its hoof tip is
## on its grip (swung from the shoulder, the knee folded to fit; the same leg solve as boombox_dance's
## planted hooves). The grips are points in the scooter's frame, read as the pose is made.
## Skeleton space: she faces -Z, her left is -X.

const LEGS := {
	"L": {"top": "pony_upperArm_L", "knee": "pony_lowerArm_L", "tip": "pony_finger_L", "foot": "pony_hand_L"},
	"R": {"top": "pony_upperArm_R", "knee": "pony_lowerArm_R", "tip": "pony_finger_R", "foot": "pony_hand_R"},
}
const IK_PASSES := 4
const BLEND_RATE := 3.0
## The hoof turned up so its front rests on the bar (degrees about her left-right axis).
const HOOF_TILT := -35.0

var scooter: Node3D                                     # the grips ride with it
var grips := {"L": Vector3.INF, "R": Vector3.INF}       # in the scooter's frame
var target := 1.0
var weight := 0.0
var _legs := {}


func setup(skeleton: Skeleton3D) -> void:
	for side: String in LEGS:
		var ids := {}
		for part: String in LEGS[side]:
			ids[part] = skeleton.find_bone(LEGS[side][part])
		if ids.values().min() >= 0: _legs[side] = ids


func stop() -> void:
	target = 0.0


## Where her shoulders are and how far a front leg reaches, in her own (actor) frame.
func measure(actor: Node3D) -> Dictionary:
	var sk := get_skeleton()
	if sk == null or _legs.is_empty(): return {}
	var to_actor := actor.global_transform.affine_inverse() * sk.global_transform
	var mid := Vector3.ZERO
	var reach := INF
	for side: String in _legs:
		var ids: Dictionary = _legs[side]
		var top := sk.get_bone_global_pose(int(ids.top)).origin
		var knee := sk.get_bone_global_pose(int(ids.knee)).origin
		var tip := sk.get_bone_global_pose(int(ids.tip)).origin
		mid += to_actor * top / float(_legs.size())
		var scale := to_actor.basis.get_scale().x
		reach = minf(reach, ((knee - top).length() + (tip - knee).length()) * scale)
	return {"shoulder": mid, "reach": reach}


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or _legs.is_empty(): return
	weight = move_toward(weight, target, delta * BLEND_RATE)
	if weight <= 0.0 and target <= 0.0:
		queue_free()
		return
	if not is_instance_valid(scooter): return
	var to_sk := sk.global_transform.affine_inverse() * scooter.global_transform
	for side: String in _legs:
		var at: Vector3 = grips.get(side, Vector3.INF)
		if not at.is_finite(): continue
		_reach(sk, _legs[side], to_sk * at, weight)


static func _turn(sk: Skeleton3D, i: int, q: Quaternion) -> void:
	var parent := sk.get_bone_parent(i)
	var pq := sk.get_bone_global_pose(parent).basis.get_rotation_quaternion() if parent >= 0 else Quaternion.IDENTITY
	sk.set_bone_pose_rotation(i, (pq.inverse() * q * pq) * sk.get_bone_pose_rotation(i))


func _reach(sk: Skeleton3D, ids: Dictionary, goal_full: Vector3, w: float) -> void:
	var top := int(ids.top)
	var knee := int(ids.knee)
	var tip := int(ids.tip)
	var goal := sk.get_bone_global_pose(tip).origin.lerp(goal_full, clampf(w, 0.0, 1.0))
	for pass_i in IK_PASSES:
		var top_at := sk.get_bone_global_pose(top).origin
		var knee_at := sk.get_bone_global_pose(knee).origin
		var tip_at := sk.get_bone_global_pose(tip).origin
		var upper := knee_at - top_at
		var lower := tip_at - knee_at
		var want := clampf((goal - top_at).length(), absf(upper.length() - lower.length()) + 0.01, upper.length() + lower.length() - 0.002)
		var normal := upper.cross(lower)
		# A straight leg has no bend to read: a foreleg's knee folds with the hoof going back (+X axis).
		if normal.length() < 0.02 * upper.length() * lower.length(): normal = Vector3.RIGHT
		if normal.length() > 1e-5:
			normal = normal.normalized()
			var now_angle := upper.angle_to(lower)
			var cos_c := (upper.length_squared() + lower.length_squared() - want * want) / (2.0 * upper.length() * lower.length())
			var change := (PI - acos(clampf(cos_c, -1.0, 1.0))) - now_angle
			if absf(change) > 1e-4: _turn(sk, knee, Quaternion(normal, change))
		tip_at = sk.get_bone_global_pose(tip).origin
		var from_dir := (tip_at - top_at).normalized()
		var to_dir := (goal - top_at).normalized()
		if from_dir.length() > 0.0 and to_dir.length() > 0.0 and from_dir.dot(to_dir) < 0.99999:
			_turn(sk, top, Quaternion(from_dir, to_dir))
	# The hoof tipped forward onto the bar.
	_turn(sk, int(ids.foot), Quaternion(Vector3.RIGHT, deg_to_rad(HOOF_TILT) * w))
