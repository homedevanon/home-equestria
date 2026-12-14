extends SkeletonModifier3D
## Her header nod (play_ball): a quick snap of the head up and forward as the ball bounces off it,
## then back. Added last under her body skeleton for one nod, then it frees itself.
## Skeleton space: she faces -Z; a turn about +X lifts the nose (as in boombox_dance).

const TIME := 0.45
const PEAK := 0.3                    # share of TIME at the top of the nod
## Degrees the nose lifts at the top, per bone (head first, the neck helping).
const LIFT := {"pony_head": 14.0, "pony_neck2": 8.0, "pony_neck1": 5.0}
const ORDER := ["pony_neck1", "pony_neck2", "pony_head"]

var _bones := {}
var _t := 0.0


func setup(skeleton: Skeleton3D) -> void:
	for name: String in ORDER:
		var i := skeleton.find_bone(name)
		if i >= 0: _bones[name] = i


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	_t += delta
	if sk == null or _bones.is_empty() or _t >= TIME:
		queue_free()
		return
	var x := _t / TIME
	var w := smoothstep(0.0, PEAK, x) if x < PEAK else 1.0 - smoothstep(PEAK, 1.0, x)
	for name: String in ORDER:
		if not _bones.has(name): continue
		_turn(sk, int(_bones[name]), Quaternion(Vector3.RIGHT, deg_to_rad(float(LIFT[name]) * w)))


## Turns bone i by `q` (in skeleton space) around its own joint.
static func _turn(sk: Skeleton3D, i: int, q: Quaternion) -> void:
	var parent := sk.get_bone_parent(i)
	var pq := sk.get_bone_global_pose(parent).basis.get_rotation_quaternion() if parent >= 0 else Quaternion.IDENTITY
	sk.set_bone_pose_rotation(i, (pq.inverse() * q * pq) * sk.get_bone_pose_rotation(i))
