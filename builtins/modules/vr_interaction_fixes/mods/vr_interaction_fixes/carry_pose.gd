extends RefCounted
## All persistent positions are in tracking-origin or torso space. Moving the
## rig (flight, locomotion or a snap turn) carries the whole pose in one step.
const CRADLE_REST := Vector3(0, -0.38, -0.40)
const UPRIGHT_REST := Vector3(0, -0.37, -0.70)
const HAND_SPACING := 0.38
const LEFT_SUPPORT := ["pony_spine1", "pony_neck1"]
const RIGHT_SUPPORT := ["pony_tibia_L", "pony_tibia_R", "pony_legLower_L", "pony_legLower_R"]

var bridal := false
var eye_anchor := Vector3.INF
var heading := 0.0
var offset := Vector3.ZERO
var aim_yaw := 0.0
var supports := {}

static func flat_yaw(basis: Basis) -> float:
	return atan2(-basis.x.z, basis.x.x)

func target(camera: Node3D, primary: String, hands: Dictionary, delta: float, chest: Vector3, separate: bool) -> Vector3:
	var origin := camera.get_parent_node_3d()
	var rig := Transform3D.IDENTITY
	if origin != null: rig = Transform3D(Basis(Vector3.UP, flat_yaw(origin.global_basis)), origin.global_position)
	var inverse := rig.affine_inverse()
	var head := inverse * camera.global_position
	var view := inverse.basis * camera.global_basis
	var head_yaw := flat_yaw(view) if Vector2(view.x.x, view.x.z).length_squared() > 0.16 else heading
	var first := not eye_anchor.is_finite()
	if first:
		eye_anchor = head
		heading = head_yaw
	# Allow a real lean inside this radius. Once you physically walk farther,
	# the torso follows. Pitching the headset never pitches the cradle.
	var lean := head - eye_anchor
	var flat := Vector2(lean.x, lean.z).limit_length(0.19)
	eye_anchor = head - Vector3(flat.x, clampf(lean.y, -0.16, 0.16), flat.y)
	var turn := angle_difference(heading, head_yaw)
	var follow := signf(turn) * maxf(absf(turn) - deg_to_rad(50.0), 0.0)
	if hands.has("left") and hands.has("right"):
		var across: Vector3 = inverse.basis * (hands.right - hands.left)
		if Vector2(across.x, across.z).length() > 0.18:
			var hands_turn := angle_difference(heading, atan2(-across.z, across.x))
			# Where head and hands agree, the player turned their shoulders.
			# A glance with steady hands or an extended arm alone has no vote.
			if absf(angle_difference(head_yaw, heading + hands_turn)) < PI * 0.5:
				follow = signf(turn) * clampf(signf(turn) * hands_turn, 0.0, absf(turn))
	heading += follow * (1.0 - exp(-delta / 0.12))
	var torso := rig * Transform3D(Basis(Vector3.UP, heading), eye_anchor)
	aim_yaw = flat_yaw(torso.basis) + (PI * 0.5 if bridal else PI)
	var local := torso.affine_inverse()
	var center: Vector3 = local * hands[primary]
	var half_span := HAND_SPACING * 0.5 if primary == "right" else -HAND_SPACING * 0.5
	center.x -= half_span
	supports.clear()
	supports[primary] = true
	var other := "left" if primary == "right" else "right"
	if hands.has(other):
		var second: Vector3 = local * hands[other]
		second.x += half_span
		var gap := center.distance_to(second)
		# Bringing the other hand alongside adds its input gradually. Reaching
		# away gives it back to normal tracking without moving the carry abruptly.
		var weight := 1.0 - smoothstep(0.18, 0.34, gap)
		center = center.lerp(second, 0.5 * weight)
		if weight > 0.0: supports[other] = true
	var forward := center.z + 0.24
	# At hip height the wrist may be behind the torso. It should not push an
	# upright pony's muzzle into the headset. Bring her closer by lifting first.
	var rest := CRADLE_REST if bridal else UPRIGHT_REST
	if separate: rest.x += signf(half_span) * 0.32
	var inward := 0.21 if bridal else 0.15 * smoothstep(-0.48, -0.25, center.y)
	var wanted := rest + Vector3(clampf(center.x * 0.55, -0.15, 0.15),
		clampf((center.y + 0.32) * 1.45, 0.0, 0.88),
		clampf(signf(forward) * maxf(absf(forward) - 0.045, 0.0) * 1.25, -0.37, inward))
	if first: offset = local * chest
	# A small dead zone in the hand adjustment absorbs tracking tremor.
	var motion := wanted - offset
	offset += (motion - motion.limit_length(0.008)) * (1.0 - exp(-delta / 0.075))
	return torso * offset

static func palm_position(actor: Node3D, side: String) -> Vector3:
	var skeleton: Skeleton3D = actor.get("skeleton")
	var point := Vector3.ZERO
	var count := 0
	if is_instance_valid(skeleton):
		for name: String in (LEFT_SUPPORT if side == "left" else RIGHT_SUPPORT):
			var bone := skeleton.find_bone(name)
			if bone >= 0:
				point += skeleton.get_bone_global_pose(bone).origin
				count += 1
	if count == 0: return actor.get_grip_transform("chest").origin
	var size := float(actor.body_scale)
	var pivot: Node3D = actor.get("pivot")
	var under := pivot.global_basis.y.normalized() * 0.10 if side == "left" and is_instance_valid(pivot) else Vector3.DOWN * 0.06
	return skeleton.to_global(point / count) + under * size
