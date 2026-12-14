extends SkeletonModifier3D
## The hoof pose on the player's own pony (AnonPony): the last modifier on her body skeleton, after the game's own.
## Mostly rotations of the rig (the crouch lowers its root, a stretch moves a shoulder out), adapted from the game's
## supported rear (world/relationships/affection_pose.gd _rear_pose), without its act-specific motion:
## - the rear: the rig root turned about the line through the two flanks (front up), eased critically damped toward
##   `rear_goal`; each hind leg solved back to the hoof the game planted this frame (so it also holds while she shifts);
##   the neck turned back down by the rear, so the head rises level;
## - the reach: one foreleg (`side`, 0 left, 1 right) brings its hoof tip to `goal` (world) by a two-bone solve of the
##   upper arm and the forearm, the cannon, fetlock and hoof riding the forearm as the game posed them; blended by
##   `reach_weight`; the game's joint limits (pony_joint_limits.gd) after every turn, so an unreachable goal stops short;
## - the other foreleg folded up under the chest while she rears;
## - the posed hoof tips, the head's move (`head_shift`) and the incoming shoulders are kept for the actions and the view,
##   since bone poses read outside the skeleton's update are the ones before the modifiers.
## - the crouch (crouch.gd): the rig root lowered by CROUCH_DROP times `crouch`, each hind leg solved back to its planted
##   hoof as in the rear, each foreleg's upper arm and forearm turned so its hoof tip stays where the game planted it;
## With no reach, no rear and no crouch it writes nothing: the game's own solver plants all four hooves. Nothing is
## allocated per frame but the crouch's few small arrays.

const NECK := [&"pony_neck1", &"pony_neck2", &"pony_head"]
const NECK_SHARE := [0.4, 0.35, 0.25]
## A touch rears no higher than this (radians, 50 degrees; the game's own supported rear allows 65): anything that would
## need more is out of hoof reach, and the prompt says so.
const MAX_REAR := 0.8726646
## Critically damped rise and landing (affection_pose.gd's rear eases at 4/s; a touch is quicker).
const REAR_OMEGA := 5.0
## The forehoof's reach, measured on a pony held still inside the game's joint limits (the same in the body's frame at
## every rear from 0 to 60 degrees): from the upper-arm joint, the hoof tip reaches points REACH_MIN to REACH_MAX away
## (model metres, times her size), no higher above the body's forward line than the table gives for that distance
## [metres, radians], no lower than ELEV_MIN, and no farther out to the side than AZIMUTH_OUT (or AZIMUTH_IN across her
## chest). Kept a little inside what was measured (0.44 m reached), so a touch the prompt offers lands rather than
## stopping short.
const REACH_MIN := 0.34
const REACH_MAX := 0.425
const ELEV_TABLE := [[0.34, 0.349], [0.36, 0.262], [0.40, -0.087], [0.425, -0.40]]
const ELEV_MIN := -1.22
const AZIMUTH_OUT := 0.75
const AZIMUTH_IN := 0.35
## Past the leg's own reach (REACH_MAX) the foreleg stretches, range chosen over anatomy on purpose: the two-bone solve
## straightens the leg toward the goal and whatever is left over moves the shoulder out along it (one stretch, no extra
## joints), so the hoof lands at up to REACH_STRETCH from the upper-arm joint (model metres, times her size;
## hoof_actions.gd holds a touch to about a human's reach from the eyes), no higher above the body's forward line than
## STRETCH_ELEV (radians; higher, she rears).
const REACH_STRETCH := 1.5
const STRETCH_ELEV := 0.35
## Reaching across or out to the side, the shoulder blade turns toward the point by up to this much (radians), inside
## the game's limit for it, so the leg swings to it instead of its upper arm being forced sideways.
const SHOULDER_YAW := 0.45
## The free foreleg while she rears: its carpus led forward and up from where the rear carried it (model metres) and its
## cannon hanging down, as the game's own raised foreleg (pony_hoof_hold.gd raise); fully folded from FOLD_FULL radians.
const FOLD_FORWARD := 0.12
const FOLD_UP := 0.12
const FOLD_FULL := 0.35
## The crouch lowers the body this far (model metres, times her size; hips stand at 0.59), eased (crouch.gd).
const CROUCH_DROP := 0.14

## The player's pony (forward and size) and the game's joint limits for its limbs.
var body: Node3D
var limits: Object
## Inputs, written by the actions node.
var side := 1
var goal := Vector3.INF
var reach_weight := 0.0
var rear_goal := 0.0
## For tests and debugging: a forced rear (radians), when not negative.
var lab_rear := -1.0
## The crouch, 0 to 1 (crouch.gd eases it), and its depth (the setting "Crouch depth", a factor on CROUCH_DROP).
var crouch := 0.0
var crouch_depth := 1.0
## State.
var rear := 0.0
var _rear_speed := 0.0
## Outputs, written in the skeleton's update (world space; INF until the first active pass).
var posed_tip := PackedVector3Array([Vector3.INF, Vector3.INF])
var head_shift := Transform3D.IDENTITY
var residual := 0.0
## The incoming pose (before this modifier moved anything), for the reach planner: the upper-arm joints, the flank
## hinge and the body's flat forward, world space.
var pre_shoulder := PackedVector3Array([Vector3.INF, Vector3.INF])
var pre_hinge := Vector3.INF
var pre_forward := Vector3.FORWARD
var pre_tip := PackedVector3Array([Vector3.INF, Vector3.INF])
## For tests and debugging: the upper arm's and forearm's local turn from rest (degrees) after the solve.
var lab_angles := PackedFloat32Array([0.0, 0.0])
## For tests and debugging: how far the hind hooves ended from where the game planted them (world metres).
var plant_error := 0.0
## For tests and debugging: how far the shoulder moved out for the last reach (world metres).
var lab_stretch := 0.0
## For tests and debugging: how far the four hooves ended from where the game planted them in the crouch (world metres).
var crouch_error := 0.0
## For tests and debugging: each hoof's miss in the crouch [hind L, hind R, fore L, fore R] and the flank's drop (world
## metres).
var lab_crouch_legs := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var lab_hips_drop := 0.0
var posing := false

var _found := false
var _root := -1
var _flank := PackedInt32Array()
var _femur := PackedInt32Array()
var _lower := PackedInt32Array()
var _tarsal := PackedInt32Array()
var _hoof := PackedInt32Array()
var _shoulder := PackedInt32Array()
var _arm := PackedInt32Array()
var _fore := PackedInt32Array()
var _wrist := PackedInt32Array()
var _finger := PackedInt32Array()
var _neck := PackedInt32Array()
var _plant := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])


func _find(sk: Skeleton3D) -> bool:
	if _found:
		return _root >= 0
	_found = true
	var hips := sk.find_bone("pony_hips")
	if hips < 0:
		return false
	_root = hips
	while sk.get_bone_parent(_root) >= 0:
		_root = sk.get_bone_parent(_root)
	for s: String in ["L", "R"]:
		_flank.append(sk.find_bone("pony_flank_" + s))
		_femur.append(sk.find_bone("pony_femur_" + s))
		_lower.append(sk.find_bone("pony_legLower_" + s))
		_tarsal.append(sk.find_bone("pony_tarsal_" + s))
		_hoof.append(sk.find_bone("pony_hoof_%s_end" % s))
		_shoulder.append(sk.find_bone("pony_shoulder_" + s))
		_arm.append(sk.find_bone("pony_upperArm_" + s))
		_fore.append(sk.find_bone("pony_lowerArm_" + s))
		var wrist := sk.find_bone("pony_wrist_" + s)
		_wrist.append(wrist if wrist >= 0 else sk.find_bone("pony_hand_" + s))
		_finger.append(sk.find_bone("pony_finger_%s_end" % s))
	for bone_name: StringName in NECK:
		_neck.append(sk.find_bone(bone_name))
	for k in 2:
		if _flank[k] < 0 or _femur[k] < 0 or _lower[k] < 0 or _tarsal[k] < 0 or _hoof[k] < 0:
			_root = -1
		if _arm[k] < 0 or _fore[k] < 0 or _wrist[k] < 0 or _finger[k] < 0:
			_root = -1
	return _root >= 0


## The body's size (body_scale), 1 when unknown.
func size() -> float:
	var value: Variant = body.get("body_scale") if is_instance_valid(body) else null
	return float(value) if value is float else 1.0


## Which foreleg and how much rear bring a hoof tip to `point` (world), from the last incoming pose:
## {"side", "rear"} or {"why": "far" | "high" | "near" | "side"} when no rear up to MAX_REAR reaches it.
## The leg on the point's side of her midline is tried first.
func plan(point: Vector3) -> Dictionary:
	if not pre_hinge.is_finite() or not pre_shoulder[0].is_finite() or not point.is_finite():
		return {"why": "far"}
	var right := pre_forward.cross(Vector3.UP).normalized()
	var mid := (pre_shoulder[0] + pre_shoulder[1]) * 0.5
	var first := 1 if (point - mid).dot(right) >= 0.0 else 0
	var best := {}
	var why := "far"
	for k in [first, 1 - first]:
		var found := _rear_for(k, point)
		if found.has("rear"):
			if best.is_empty() or float(found.rear) < float(best.rear) - 0.05:
				best = {"side": k, "rear": float(found.rear)}
		elif why == "far":
			why = str(found.why)
	return best if not best.is_empty() else {"why": why}


## How much rear foreleg `k` needs for `point`: {"rear"} or {"why"} (as plan()).
func rear_for(k: int, point: Vector3) -> Dictionary:
	if not pre_hinge.is_finite() or not pre_shoulder[0].is_finite() or not point.is_finite():
		return {"why": "far"}
	return _rear_for(clampi(k, 0, 1), point)


func _rear_for(k: int, point: Vector3) -> Dictionary:
	# The least rear that reaches: 5-degree steps up to MAX_REAR, then halved between the last miss and the first hit.
	var step := deg_to_rad(5.0)
	var angle := 0.0
	var miss := -1.0
	while angle <= MAX_REAR + 1e-4:
		if _reach_why(k, point, angle) == "":
			if miss < 0.0: return {"rear": angle}
			var lo := miss
			var hi := angle
			for i in 8:
				var mid := (lo + hi) * 0.5
				if _reach_why(k, point, mid) == "": hi = mid
				else: lo = mid
			return {"rear": hi}
		miss = angle
		angle += step
	if point.y > _highest(k): return {"why": "high"}
	var why := _reach_why(k, point, 0.0)
	return {"why": "far" if why == "high" else why}


## "" when foreleg `k`'s hoof reaches `point` (world) with the body reared by `angle`, else why not.
func _reach_why(k: int, point: Vector3, angle: float) -> String:
	var s := size()
	var axis := pre_forward.cross(Vector3.UP).normalized()
	var turn := Basis(axis, angle)
	var d := point - (pre_hinge + turn * (pre_shoulder[k] - pre_hinge))
	var length := d.length() / s
	if length > REACH_STRETCH: return "far"
	if length < REACH_MIN: return "near"
	var ahead := d.dot(turn * pre_forward)
	var out := d.dot(axis) * (1.0 if k == 1 else -1.0)
	if ahead <= 0.0: return "side"
	var azimuth := atan2(out, ahead)
	if azimuth > AZIMUTH_OUT or azimuth < -AZIMUTH_IN: return "side"
	var elevation := atan2(d.dot(turn * Vector3.UP), Vector2(ahead, out).length())
	if elevation < ELEV_MIN: return "near"
	if elevation > (_elev_max(length) if length <= REACH_MAX else STRETCH_ELEV): return "high"
	return ""


## The table's highest elevation for a reach of `length` (model metres), linear between rows.
static func _elev_max(length: float) -> float:
	var rows: Array = ELEV_TABLE
	if length <= float(rows[0][0]): return float(rows[0][1])
	for i in range(1, rows.size()):
		if length <= float(rows[i][0]):
			var a: Array = rows[i - 1]
			var b: Array = rows[i]
			return lerpf(float(a[1]), float(b[1]), (length - float(a[0])) / (float(b[0]) - float(a[0])))
	return float(rows[rows.size() - 1][1])


## The highest a hoof tip of foreleg `k` gets at MAX_REAR (world height).
func _highest(k: int) -> float:
	var axis := pre_forward.cross(Vector3.UP).normalized()
	var turn := Basis(axis, MAX_REAR)
	var shoulder := pre_hinge + turn * (pre_shoulder[k] - pre_hinge)
	var best := shoulder.y
	for row: Array in ELEV_TABLE:
		best = maxf(best, shoulder.y + float(row[0]) * size() * sin(float(row[1]) + MAX_REAR))
	return best


func _ease_rear(delta: float) -> void:
	if lab_rear >= 0.0:
		rear = lab_rear
		_rear_speed = 0.0
		return
	var target := clampf(rear_goal, 0.0, MAX_REAR)
	var decay := exp(-REAR_OMEGA * delta)
	var change := rear - target
	var temp := (_rear_speed + REAR_OMEGA * change) * delta
	_rear_speed = (_rear_speed - REAR_OMEGA * temp) * decay
	rear = target + (change + temp) * decay
	if rear < 0.0005 and target < 0.0005:
		rear = 0.0
		_rear_speed = 0.0


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or not is_instance_valid(body) or not _find(sk):
		return
	_ease_rear(delta)
	var to_world := sk.global_transform
	var to_sk := to_world.affine_inverse()
	var forward := -body.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 1e-6 else Vector3.FORWARD
	pre_forward = forward
	for k in 2:
		pre_shoulder[k] = to_world * sk.get_bone_global_pose(_arm[k]).origin
		pre_tip[k] = to_world * sk.get_bone_global_pose(_finger[k]).origin
	var hinge := (sk.get_bone_global_pose(_flank[0]).origin + sk.get_bone_global_pose(_flank[1]).origin) * 0.5
	pre_hinge = to_world * hinge
	var w := clampf(reach_weight, 0.0, 1.0)
	w = w * w * (3.0 - 2.0 * w)
	var reaching := w > 0.0005 and goal.is_finite()
	var squat := smoothstep(0.0, 1.0, clampf(crouch, 0.0, 1.0))
	posing = rear > 0.0005 or reaching or squat > 0.0005
	if not posing:
		head_shift = Transform3D.IDENTITY
		posed_tip[0] = pre_tip[0]
		posed_tip[1] = pre_tip[1]
		residual = 0.0
		return
	var axis := (to_sk.basis * forward.cross(Vector3.UP)).normalized()
	var up_sk := (to_sk.basis * Vector3.UP).normalized()
	var fwd_sk := (to_sk.basis * forward).normalized()
	var head_before := sk.get_bone_global_pose(_neck[2]) if _neck[2] >= 0 else Transform3D.IDENTITY
	var turn := Basis(axis, rear)
	if squat > 0.0005:
		# The plain squat: all four hooves and the hocks' turn as the game left them, the body lowered, the legs bent back.
		var hocks: Array[Basis] = [sk.get_bone_global_pose(_tarsal[0]).basis, sk.get_bone_global_pose(_tarsal[1]).basis]
		var hind_tip := PackedVector3Array()
		var fore_tip := PackedVector3Array()
		for k in 2:
			hind_tip.append(sk.get_bone_global_pose(_hoof[k]).origin - sk.get_bone_global_pose(_tarsal[k]).origin)
			_plant[k] = sk.get_bone_global_pose(_hoof[k]).origin
			fore_tip.append(sk.get_bone_global_pose(_finger[k]).origin)
		var hips_before := to_world * sk.get_bone_global_pose(_flank[0]).origin
		var low := sk.get_bone_global_pose(_root)
		low.origin -= to_sk.basis * (Vector3.UP * CROUCH_DROP * crouch_depth * size() * squat)
		sk.set_bone_global_pose(_root, low)
		# A plain bend, outside the game's joint limits (they come from its gait clips, which never squat: held to them,
		# the hind hooves slide about 24 cm).
		for k in 2:
			_leg(sk, k, _plant[k] - hind_tip[k], hocks[k], false)
			_two_bone(sk, _arm[k], _fore[k], _finger[k], fore_tip[k], false)
		crouch_error = 0.0
		var scale := to_world.basis.get_scale().x
		for k in 2:
			lab_crouch_legs[k] = (sk.get_bone_global_pose(_hoof[k]).origin - _plant[k]).length() * scale
			lab_crouch_legs[2 + k] = (sk.get_bone_global_pose(_finger[k]).origin - fore_tip[k]).length() * scale
			crouch_error = maxf(crouch_error, maxf(lab_crouch_legs[k], lab_crouch_legs[2 + k]))
		lab_hips_drop = (hips_before - (to_world * sk.get_bone_global_pose(_flank[0]).origin)).y
		# The rear below starts from the crouched body.
		hinge = (sk.get_bone_global_pose(_flank[0]).origin + sk.get_bone_global_pose(_flank[1]).origin) * 0.5
	if rear > 0.0005:
		# The hind hooves and the hocks' turn as the game left them this frame, before anything moves.
		var hock_l := sk.get_bone_global_pose(_tarsal[0])
		var hock_r := sk.get_bone_global_pose(_tarsal[1])
		_plant[0] = sk.get_bone_global_pose(_hoof[0]).origin
		_plant[1] = sk.get_bone_global_pose(_hoof[1]).origin
		var tip_l := _plant[0] - hock_l.origin
		var tip_r := _plant[1] - hock_r.origin
		var root_pose := sk.get_bone_global_pose(_root)
		root_pose.origin = hinge + turn * (root_pose.origin - hinge)
		root_pose.basis = turn * root_pose.basis
		sk.set_bone_global_pose(_root, root_pose)
		# As the game's own rear: each hip turned back first (inside its limit), the leg then solved for the rest.
		for k in 2:
			_turn_about(sk, _flank[k], axis, -rear)
			_limit(sk, _flank[k])
		_leg(sk, 0, _plant[0] - tip_l, hock_l.basis)
		_leg(sk, 1, _plant[1] - tip_r, hock_r.basis)
		plant_error = 0.0
		for k in 2:
			plant_error = maxf(plant_error, (to_world * sk.get_bone_global_pose(_hoof[k]).origin).distance_to(to_world * _plant[k]))
		for k in _neck.size():
			if _neck[k] >= 0:
				_turn_about(sk, _neck[k], axis, -rear * float(NECK_SHARE[k]))
		var fold := smoothstep(0.0, FOLD_FULL, rear)
		if fold > 0.001:
			var fwd_r := turn * fwd_sk
			var up_r := turn * up_sk
			for k in 2:
				if reaching and k == side:
					continue
				var carpus := sk.get_bone_global_pose(_wrist[k]).origin
				_arm_to(sk, k, carpus + fwd_r * FOLD_FORWARD + up_r * FOLD_UP, -up_sk, fold)
	if reaching:
		var k := clampi(side, 0, 1)
		var tip_now := sk.get_bone_global_pose(_finger[k]).origin
		var aim := tip_now.lerp(to_sk * goal, w)
		if _shoulder[k] >= 0:
			var up_r := turn * up_sk
			var d := aim - sk.get_bone_global_pose(_arm[k]).origin
			var flat := d - up_r * d.dot(up_r)
			if flat.length_squared() > 1e-4:
				var yaw := (turn * fwd_sk).signed_angle_to(flat, up_r)
				_turn_about(sk, _shoulder[k], up_r, clampf(yaw, -SHOULDER_YAW, SHOULDER_YAW))
				_limit(sk, _shoulder[k])
		# Twice: after the joint limits stop the first pass short, the second starts from where the leg really is.
		_two_bone(sk, _arm[k], _fore[k], _finger[k], aim)
		_two_bone(sk, _arm[k], _fore[k], _finger[k], aim)
		# The stretch: what the leg could not reach, the shoulder moves out along (the leg comes with it).
		var short := aim - sk.get_bone_global_pose(_finger[k]).origin
		if short.length_squared() > 1e-8:
			var mover: int = _shoulder[k] if _shoulder[k] >= 0 else _arm[k]
			var moved := sk.get_bone_global_pose(mover)
			moved.origin += short
			sk.set_bone_global_pose(mover, moved)
		lab_stretch = short.length() * to_world.basis.get_scale().x
		lab_angles[0] = rad_to_deg(sk.get_bone_pose_rotation(_arm[k]).angle_to(sk.get_bone_rest(_arm[k]).basis.get_rotation_quaternion()))
		lab_angles[1] = rad_to_deg(sk.get_bone_pose_rotation(_fore[k]).angle_to(sk.get_bone_rest(_fore[k]).basis.get_rotation_quaternion()))
	for k in 2:
		posed_tip[k] = to_world * sk.get_bone_global_pose(_finger[k]).origin
	residual = posed_tip[clampi(side, 0, 1)].distance_to(goal) if reaching else 0.0
	if _neck[2] >= 0:
		var head_after := sk.get_bone_global_pose(_neck[2])
		head_shift = to_world * (head_after * head_before.affine_inverse()) * to_sk
	else:
		head_shift = Transform3D.IDENTITY


## One hind leg: femur and lower leg bring the hock to `hock_goal` (skeleton space), the knee kept on its side; the hock
## then keeps `hock_basis`, its turn from before the rear, so the hoof lands where it was planted.
func _leg(sk: Skeleton3D, k: int, hock_goal: Vector3, hock_basis: Basis, limited := true) -> void:
	_two_bone(sk, _femur[k], _lower[k], _tarsal[k], hock_goal, limited)
	var hock := sk.get_bone_global_pose(_tarsal[k])
	hock.basis = hock_basis
	sk.set_bone_global_pose(_tarsal[k], hock)


## One foreleg folded: upper arm and forearm bring the carpus toward `carpus_goal` (blended by `w`), the cannon turned
## toward `hang` (skeleton space).
func _arm_to(sk: Skeleton3D, k: int, carpus_goal: Vector3, hang: Vector3, w: float) -> void:
	var carpus := sk.get_bone_global_pose(_wrist[k]).origin
	_two_bone(sk, _arm[k], _fore[k], _wrist[k], carpus.lerp(carpus_goal, w))
	var at := sk.get_bone_global_pose(_wrist[k]).origin
	var now := sk.get_bone_global_pose(_finger[k]).origin - at
	if now.length_squared() > 1e-8:
		_turn_global(sk, _wrist[k], now.normalized(), now.normalized().slerp(hang.normalized(), w))


## Two bones (upper, lower) turned so the end joint reaches `target` (or as near as their lengths and limits allow), the
## middle joint staying on the side it bends to now. Skeleton space.
func _two_bone(sk: Skeleton3D, upper: int, lower: int, end: int, target: Vector3, limited := true) -> void:
	var a := sk.get_bone_global_pose(upper).origin
	var b := sk.get_bone_global_pose(lower).origin
	var c := sk.get_bone_global_pose(end).origin
	var l1 := a.distance_to(b)
	var l2 := b.distance_to(c)
	var to_goal := target - a
	if l1 < 1e-5 or l2 < 1e-5 or to_goal.length_squared() < 1e-10:
		return
	var u := to_goal.normalized()
	var d := clampf(to_goal.length(), absf(l1 - l2) + 1e-4, l1 + l2 - 1e-4)
	var bend := (b - a) - u * (b - a).dot(u)
	if bend.length_squared() < 1e-10:
		bend = (c - b) - u * (c - b).dot(u)
	if bend.length_squared() < 1e-10:
		return
	bend = bend.normalized()
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var knee := a + (u * cos_a + bend * sqrt(maxf(0.0, 1.0 - cos_a * cos_a))) * l1
	_turn_global(sk, upper, (b - a).normalized(), (knee - a).normalized(), limited)
	var b2 := sk.get_bone_global_pose(lower).origin
	var c2 := sk.get_bone_global_pose(end).origin
	if (c2 - b2).length_squared() > 1e-10:
		_turn_global(sk, lower, (c2 - b2).normalized(), (target - b2).normalized(), limited)


## `bone` turned (skeleton space, about its own origin) so `from` points along `to`, then held in the game's limits.
func _turn_global(sk: Skeleton3D, bone: int, from: Vector3, to: Vector3, limited := true) -> void:
	if from.dot(to) > 0.999999 or from.dot(to) < -0.999:
		return
	var pose := sk.get_bone_global_pose(bone)
	pose.basis = Basis(Quaternion(from, to)) * pose.basis
	sk.set_bone_global_pose(bone, pose)
	if limited: _limit(sk, bone)


## The game's joint limit for `bone` (its limbs; other bones pass), as its own poses keep them.
func _limit(sk: Skeleton3D, bone: int) -> void:
	if limits == null or not limits.has_method("constrain"):
		return
	var held: Basis = limits.call("constrain", bone, Basis(sk.get_bone_pose_rotation(bone)))
	sk.set_bone_pose_rotation(bone, held.get_rotation_quaternion())


func _turn_about(sk: Skeleton3D, bone: int, axis: Vector3, angle: float) -> void:
	if absf(angle) < 1e-5:
		return
	var pose := sk.get_bone_global_pose(bone)
	pose.basis = Basis(axis, angle) * pose.basis
	sk.set_bone_global_pose(bone, pose)
