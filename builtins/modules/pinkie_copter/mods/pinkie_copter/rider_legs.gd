extends SkeletonModifier3D
## Keeps the rider's legs on the copter's pedals while he rides, going round with the cranks (the
## pedals counter-rotate, so feet and hooves stay level). copter.gd adds this to the rider's
## skeleton at the start of a ride and frees it at the end.
##
## Human (player/anon_body.gd): it is put just before BodyIK, so the IK reads what it writes in the
## same update. It sets the hip target on the seat and the two foot targets on the pedals under the
## seat. copter.gd also gives the body the seat as its couch_rest_frame (the game's hook for
## untracked torso and foot targets, as couches and knockdowns use it); without that, LegHide
## collapses a seated player's legs to nothing. In room-scale VR the body is the rig's own, its head
## the headset's; copter.gd hands the legs back to the game while his head is off the seat (_vr_legs).
## His hips and feet go where the seat and pedals are drawn this frame, his head and hands where the
## camera is drawn (the game sets them from the camera at the physics tick). BodyIK (valve_body_ik.gd)
## takes its targets into the skeleton's physics transform; on the desktop and in seated VR the copter
## takes his presentation out of the physics interpolation while he rides (copter.gd
## _hold_presentation), so that is where it is drawn. Were the skeleton drawn interpolated, each target
## would first be moved by the difference between where it is drawn and its physics transform
## (`undrawn`, nothing while it is out of the interpolation). The room-scale rig is not interpolated
## (copter.gd _carry_vr moves it every frame).
##
## Pony (world/characters/locomotion/pony_locomotion.gd): it is put after the game's modifiers, on
## her sitting pose. Her sit stands her spine up (pony_sit.gd pitches her back about her hips), which
## leaves the front pedals out of reach, so first her whole skeleton is turned about her hips until
## her spine runs forward over the frame (RIDE_PITCH). Then each leg is solved onto its pedal: the
## game's limb_solver.gd solve first (as pony_locomotion.gd _solve_leg plants a hoof), then a damped
## CCD over every bone from the hoof up to the shoulder or flank, each step held inside her joint
## limits (_reach). Bones only turn, never stretch. Forehooves go on the front pedals, hind hooves
## on the pedals under the seat.

const SOLVER := preload("res://world/characters/locomotion/limb_solver.gd")
## Pony leg name (pony_gait_profile.gd) -> copter pedal node.
const PONY_PEDALS := {"FL": "Front_Pedal_L", "FR": "Front_Pedal_R", "RL": "Middle_Pedal_L", "RR": "Middle_Pedal_R"}
const HUMAN_PEDALS := ["Middle_Pedal_L", "Middle_Pedal_R"]
## anon_body.gd: the rig rests facing +Z, so every yaw target carries this half turn.
const REST_FACING := Basis(Vector3.UP, PI)
## The pedal's tread is this far above its pivot (1 cm thick at the model's own size, copter.gd PONY_SIZE).
const TREAD := 0.008
## Human: the foot target is the ankle (anon_body.gd puts it 0.10 m over the floor for a seated
## foot); with the ball of the foot on the tread, the ankle sits up and back from it.
const ANKLE_UP := 0.085
const ANKLE_BACK := 0.07
## Human hips on the cushion, this far over the seat point.
const HIP_UP := 0.1
## Pony: her spine's pitch above level while she rides, hips to the middle of her shoulders.
const RIDE_PITCH := 0.42
## Pony: her hips this far ahead of the seat point (a little behind it, on the cushion). Her body's
## origin is what sits on the seat, and her sit leaves her hips a third of a metre behind it, in the
## seat back.
const RIDE_AHEAD := -0.08
## Pony: and this much lower, settled onto the cushion; it keeps the far side of each crank's turn
## within her legs' reach.
const RIDE_DROP := 0.03
const FADE := 0.3
## _reach: passes over the leg, and how far each turn goes toward the pedal.
const CCD_STEPS := 10
const CCD_DAMP := 0.6

var copter: Node3D
## {pedal name: Node3D}, from copter.gd.
var pedals: Dictionary = {}
## The pony (pony_locomotion.gd), or null for the human.
var pony: Node3D
## The human's anon_body.gd, or null for a pony.
var body: Node3D
var _targets: Dictionary = {}
## Head and hand targets: {target name: {given: what the game last set, wrote: what this made of it}}.
var _given: Dictionary = {}
var _roots: PackedInt32Array = []
var _hips := -2
## Debugging: print each leg's solve twice a second (off unless a test turns it on).
var debug := false
var _debug_clock := 0.0
## Her hair tail's springs (hybrid_tail_motion.gd) and whether they had contacts on.
var _tail: Object
var _tail_contacts := true


func _ready() -> void:
	influence = 0.0
	if body != null:
		for key: String in ["HipsTarget", "HeadTarget", "LeftFootTarget", "RightFootTarget", "LeftHandTarget", "RightHandTarget"]:
			_targets[key] = body.find_child(key, true, false)
	if pony != null:
		# Her tail's floor contacts probe the world layer, which the copter's own seat, seat back and
		# mast are on, right under her tail: it was thrown about every frame, even hovering still. Off
		# while she rides, back after.
		for node in pony.find_children("*", "SkeletonModifier3D", true, false):
			var script := node.get_script() as Script
			var springs: Variant = node.get("springs") if script != null and script.resource_path.ends_with("tail_motion.gd") else null
			if springs is Object and "collision_enabled" in (springs as Object):
				_tail = springs as Object
				_tail_contacts = bool(_tail.get("collision_enabled"))
				_tail.set("collision_enabled", false)
				break


func _exit_tree() -> void:
	if is_instance_valid(_tail): _tail.set("collision_enabled", _tail_contacts)


## Eased in as he settles on the seat. At the end of a ride it goes at once (copter.gd): he is
## already standing beside the copter, and easing out would pull his feet back to the pedals.
func _process(delta: float) -> void:
	influence = move_toward(influence, 1.0, delta / FADE)
	_debug_clock += delta


## Where a node is drawn this frame: interpolated, or, out of the physics interpolation (the room-scale
## rig; his presentation while he rides: copter.gd _hold_presentation), where it is. For such a node
## get_global_transform_interpolated() read during the frame gave the last frame's place (in room-scale
## VR his body then ran a frame behind his head).
static func drawn(node: Node3D) -> Transform3D:
	return node.get_global_transform_interpolated() if node.is_physics_interpolated_and_enabled() else node.global_transform


func _process_modification() -> void:
	# Taken out of the world (switched off, picked up) and this freed only at the end of the frame.
	if not is_instance_valid(copter) or not copter.is_inside_tree(): return
	if is_instance_valid(pony): _pony_legs()
	elif is_instance_valid(body): _human_legs()


func _pedal(name: String) -> Vector3:
	var pedal := pedals.get(name) as Node3D
	return drawn(pedal).origin + Vector3.UP * TREAD if is_instance_valid(pedal) else Vector3.INF


# ------------------------------------------------------------------ human

## Targets only (BodyIK reads them next). The skeleton's influence blend works on bones, so the
## ease-in is done here, against what anon_body.gd wrote this update.
func _human_legs() -> void:
	var seat := copter.get("seat") as Node3D
	var hips := _targets.get("HipsTarget") as Node3D
	var head := _targets.get("HeadTarget") as Node3D
	var skeleton := get_skeleton()
	if seat == null or skeleton == null or not is_instance_valid(hips): return
	# From where the skeleton is drawn to where BodyIK solves it (nothing when they agree, as they do with
	# his presentation out of the interpolation while he rides: copter.gd _hold_presentation).
	var undrawn := skeleton.global_transform * drawn(skeleton).affine_inverse()
	# His head and hands: the game sets them from the camera at the physics tick (anon_body.gd), but the
	# camera is drawn interpolated its own way; they go where it is drawn, then by the difference above.
	# The game sets them only once a physics tick: a target still as this left it is taken from what the
	# game last gave, never moved twice.
	var camera := body.get("_camera") as Node3D
	if is_instance_valid(camera):
		var seen := undrawn * drawn(camera) * camera.global_transform.affine_inverse()
		for key: String in ["HeadTarget", "LeftHandTarget", "RightHandTarget"]:
			var target := _targets.get(key) as Node3D
			if not is_instance_valid(target): continue
			var now := target.global_transform
			var last: Dictionary = _given.get(key, {})
			var given: Transform3D = last.given if not last.is_empty() and now.is_equal_approx(last.wrote) else now
			target.global_transform = given.interpolate_with(seen * given, influence)
			_given[key] = {"given": given, "wrote": target.global_transform}
	var frame := drawn(seat)
	var yaw := Basis(Vector3.UP, frame.basis.get_euler().y) * REST_FACING
	var hip := frame.origin + Vector3.UP * HIP_UP
	var up := Vector3.UP
	if is_instance_valid(head) and (head.global_position - undrawn * hip).length() > 0.1: up = (head.global_position - undrawn * hip).normalized()
	hips.global_transform = hips.global_transform.interpolate_with(undrawn * Transform3D(Basis(Quaternion(Vector3.UP, up)) * yaw, hip), influence)
	var back := frame.basis.z.normalized()
	for i in 2:
		var foot := _targets.get(["LeftFootTarget", "RightFootTarget"][i]) as Node3D
		var tread := _pedal(HUMAN_PEDALS[i])
		if not is_instance_valid(foot) or not tread.is_finite(): continue
		foot.global_transform = foot.global_transform.interpolate_with(undrawn * Transform3D(yaw, tread + Vector3.UP * ANKLE_UP + back * ANKLE_BACK), influence)


# ------------------------------------------------------------------ pony

func _pony_legs() -> void:
	var skeleton := get_skeleton()
	var profile: Variant = pony.get("profile")
	var limits: Variant = pony.get("joint_limits")
	if skeleton == null or profile == null or limits == null: return
	var parents: PackedInt32Array = (profile as Object).get("parents")
	var legs: Array = (profile as Object).get("legs")
	var feet: Variant = pony.get("feet")
	var frame := drawn(skeleton)
	if _hips == -2:
		_hips = skeleton.find_bone("pony_hips")
		for bone in skeleton.get_bone_count():
			if skeleton.get_bone_parent(bone) < 0: _roots.append(bone)
	var local: Array[Transform3D] = []
	local.resize(skeleton.get_bone_count())
	for bone in local.size(): local[bone] = skeleton.get_bone_pose(bone)
	var sitting := SOLVER.forward_kinematics(parents, local, frame)
	_lean(skeleton, frame, local, sitting, legs)
	var reach := float((profile as Object).get("hip_height")) * 0.0001
	# The legs are separate chains: one pass of the leaned pose serves all four.
	var fk := SOLVER.forward_kinematics(parents, local, frame)
	for i in legs.size():
		var leg: Dictionary = (legs[i] as Dictionary).duplicate()
		var target := _pedal(str(PONY_PEDALS.get(str(leg.get("name", "")), "")))
		if not target.is_finite(): continue
		if feet is Array and i < (feet as Array).size():
			var sole: Variant = ((feet as Array)[i] as Dictionary).get("dynamic_sole")
			if sole is Vector3: leg.sole = sole
		# The hoof keeps the turn it has on her leg (forcing it level asked her wrist past its
		# limits); the knee keeps its bend direction.
		var sole_basis: Basis = fk[int(leg.leaf)].basis.orthonormalized()
		var line := (fk[int(leg.leaf)].origin - fk[int(leg.root)].origin).normalized()
		var pole := fk[int(leg.middle)].origin - fk[int(leg.root)].origin
		pole -= line * pole.dot(line)
		if pole.length_squared() < 0.0004: pole = frame.basis * Vector3(leg.get("pole", Vector3.BACK))
		var blended := target if influence >= 1.0 else (fk[int(leg.leaf)] * Vector3(leg.sole)).lerp(target, influence)
		var solved: Dictionary = SOLVER.solve(parents, local, frame, leg, blended, sole_basis, pole, reach)
		var chain := _reach(parents, local, fk, frame, leg, blended, limits as RefCounted)
		if debug and _debug_clock >= 0.5:
			var after := SOLVER.forward_kinematics(parents, local, frame)
			var length := 0.0
			for pair: Array in [["root", "proximal"], ["proximal", "middle"], ["middle", "leaf"]]:
				length += fk[int(leg[pair[0]])].origin.distance_to(fk[int(leg[pair[1]])].origin)
			print("[pinkie copter legs] %s %s/%s/%s/%s sole %s | target %.2f from root, chain %.2f + sole %.2f | error solve %.3f, refined %.3f" % [leg.name,
				skeleton.get_bone_name(int(leg.root)), skeleton.get_bone_name(int(leg.proximal)), skeleton.get_bone_name(int(leg.middle)), skeleton.get_bone_name(int(leg.leaf)),
				Vector3(leg.sole).snapped(Vector3.ONE * 0.001), target.distance_to(fk[int(leg.root)].origin), length, Vector3(leg.sole).length(),
				float(solved.get("error", -1.0)), (after[int(leg.leaf)] * Vector3(leg.sole)).distance_to(blended)])
		for bone in chain: skeleton.set_bone_pose(bone, local[bone])
	if _debug_clock >= 0.5: _debug_clock = 0.0


## Every bone from the leaf (the hoof's segment; the sole hangs off it) up to the leg's root, turned
## in turn to carry the sole toward `target` (CCD), each turn damped and then held inside her joint
## limits. The analytic solve before it moves only root, middle and leaf, so her carpus (or pastern)
## stayed straight and a pedal coming up close was out of reach. `globals` is this frame's forward
## pass; the chain's entries are kept current. Returns the chain, root first.
func _reach(parents: PackedInt32Array, local: Array[Transform3D], globals: Array[Transform3D], frame: Transform3D,
		leg: Dictionary, target: Vector3, limits: RefCounted) -> PackedInt32Array:
	var chain := PackedInt32Array()
	var bone := int(leg.leaf)
	while bone >= 0:
		chain.insert(0, bone)
		if bone == int(leg.root): break
		bone = parents[bone]
	_chain_pass(parents, local, globals, frame, chain, 0)
	var sole := Vector3(leg.sole)
	var leaf := int(leg.leaf)
	for step in CCD_STEPS:
		for k in range(chain.size() - 1, -1, -1):
			var at := globals[leaf] * sole
			if at.distance_to(target) < 0.004: return chain
			var pivot := globals[chain[k]].origin
			SOLVER.rotate_world(local, globals, parents, frame, chain[k], Quaternion.IDENTITY.slerp(SOLVER.alignment(at - pivot, target - pivot), CCD_DAMP))
			local[chain[k]].basis = limits.call("constrain", chain[k], local[chain[k]].basis)
			_chain_pass(parents, local, globals, frame, chain, k)
	return chain


## World transforms down the chain from index `from` (each bone's parent is the one before it).
func _chain_pass(parents: PackedInt32Array, local: Array[Transform3D], globals: Array[Transform3D], frame: Transform3D,
		chain: PackedInt32Array, from: int) -> void:
	for k in range(from, chain.size()):
		var parent := parents[chain[k]]
		globals[chain[k]] = (frame if parent < 0 else globals[parent]) * local[chain[k]]


## Her whole skeleton turned about her hips, in the copter's upright plane, until her spine (hips to
## the middle of her shoulders) has RIDE_PITCH, and slid until her hips are over the seat (RIDE_AHEAD,
## RIDE_DROP); eased in with the modifier's influence.
func _lean(skeleton: Skeleton3D, frame: Transform3D, local: Array[Transform3D], sitting: Array[Transform3D], legs: Array) -> void:
	if _hips < 0 or _roots.is_empty(): return
	var shoulders := Vector3.ZERO
	var count := 0
	for leg: Dictionary in legs:
		if str(leg.get("name", "")) in ["FL", "FR"]:
			shoulders += sitting[int(leg.root)].origin
			count += 1
	if count == 0: return
	shoulders /= count
	var hips := sitting[_hips].origin
	var axes := drawn(copter).basis.orthonormalized()
	var spine := shoulders - hips
	var pitch := atan2(spine.dot(Vector3.UP), spine.dot(-axes.z))
	var turn := Basis(axes.x, (RIDE_PITCH - pitch) * influence)
	var seat_at: Vector3 = drawn(copter.get("seat") as Node3D).origin
	var ahead := ((seat_at - hips).dot(-axes.z) + RIDE_AHEAD) * influence
	var slide := -axes.z * ahead + Vector3.DOWN * RIDE_DROP * influence
	var about := Transform3D(Basis.IDENTITY, slide) * Transform3D(turn, hips - turn * hips)
	for bone in _roots:
		local[bone] = frame.affine_inverse() * (about * (frame * local[bone]))
		skeleton.set_bone_pose(bone, local[bone])
