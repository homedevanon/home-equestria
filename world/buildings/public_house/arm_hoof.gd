extends RefCounted
## The foreleg of a pony who sits and has somepony's hand round her hoof. pony_hoof_hold.gd lifts
## the hoof of a standing mare; this takes the same lease on that limb while she keeps her seat, and
## answers two places at once: the hoof to `hoof`, her knee down on `pad`. Every joint stays inside
## the limits she sits with. What she cannot reach she does not reach (see `miss`).
const FK := preload("res://world/characters/locomotion/limb_solver.gd")
const CHAIN: Array[String] = ["pony_hand_","pony_wrist_","pony_lowerArm_","pony_upperArm_","pony_shoulder_","pony_spine3","pony_spine2"]
const PACE := 4.
const EASE := .45
var pony: Node3D
var hoof := Vector3.ZERO
var pad := Vector3.ZERO
var miss := INF
var weight := 0.
var leaving := false
var _hold: RefCounted
var _lease := -1
var _bones: Array[int] = []
var _tip := -1
var _knee := -1
var _last := {}


## False when she has no such leg, is held, or somepony has a hoof of hers already.
func take(actor: Node3D, side := "R") -> bool:
	if not is_instance_valid(actor) or actor.get("hoof_hold")==null or actor.get("_held")==true or not actor.get_meta("seated",false): return false
	var hold: RefCounted = actor.hoof_hold
	if hold.leg_index>=0 or actor.profile.legs.size()!=4: return false
	var bones: Array[int] = []
	for key: String in CHAIN:
		var bone: int = actor.skeleton.find_bone(key+side if key.ends_with("_") else key)
		if bone<0: return false
		bones.append(bone)
	for i: int in 4:
		var leg: Dictionary = actor.profile.legs[i]
		if str(leg.name)!="F"+side: continue
		pony = actor
		_hold = hold
		_bones = bones
		_tip = leg.end
		_knee = bones[1]
		_last.clear()
		weight = 0.
		leaving = false
		hold.reset()
		hold.serial += 1
		_lease = hold.serial
		hold.bone = leg.leaf
		hold.anchor = Vector3(leg.sole)
		hold.leg_index = i
		hold.gesture_left = 1.
		hold.target = hold.grip().origin
		hold.softened = hold.target
		actor.set_sim_tier(actor.SimTier.HERO)
		return true
	return false


func held() -> bool:
	return is_instance_valid(pony) and _hold!=null and _hold.serial==_lease and _hold.leg_index>=0 and _hold.release_weight==0. \
		and pony.get("_held")!=true and pony.get_meta("seated",false)


func let_go() -> void: leaving = true


## At once, without a last movement: somepony has taken her up, or she is gone.
func drop() -> void:
	if is_instance_valid(pony) and _hold!=null and _hold.serial==_lease: _hold.reset()
	_lease = -1
	weight = 0.


func tip() -> Vector3: return _place(_tip)
func knee() -> Vector3: return _place(_knee)
func _place(bone: int) -> Vector3:
	if not is_instance_valid(pony) or pony.corrected_pose.size()!=pony.profile.parents.size(): return Vector3.INF
	return FK.forward_kinematics(pony.profile.parents,pony.corrected_pose,_frame())[bone].origin

func _frame() -> Transform3D: return pony.global_transform*pony.pivot.transform*pony._model_frame


## After her own tick, once a physics step. False when it is over.
func tick(delta: float) -> bool:
	if not held():
		drop()
		return false
	weight = move_toward(weight,0. if leaving else 1.,delta/EASE)
	if leaving and weight<=0.:
		drop()
		return false
	_hold.gesture_left = 1.
	_hold.target = _hold.grip().origin
	var base: Array[Transform3D] = pony.corrected_pose
	if base.size()!=pony.profile.parents.size() or pony.modifier==null: return true
	var parents: PackedInt32Array = pony.profile.parents
	var frame := _frame()
	var pose: Array[Transform3D] = base.duplicate()
	for bone: int in _bones:
		# A little back towards how she sits each time, or she works herself into a corner.
		if _last.has(bone): pose[bone] = _last[bone].interpolate_with(base[bone],.12)
	for n in (10 if not _last.is_empty() else 30):
		for bone: int in _bones.slice(2): _pull(pose,parents,frame,bone,_knee,pad,.5)
		for bone: int in _bones.slice(0,3): _pull(pose,parents,frame,bone,_tip,hoof,.6)
	for bone: int in _bones:
		if _last.has(bone):
			var turn: float = _last[bone].basis.get_rotation_quaternion().angle_to(pose[bone].basis.get_rotation_quaternion())
			if turn>PACE*delta: pose[bone] = _last[bone].interpolate_with(pose[bone],PACE*delta/turn)
		_last[bone] = pose[bone]
	miss = FK.forward_kinematics(parents,pose,frame)[_tip].origin.distance_to(hoof)
	var share := smoothstep(0.,1.,weight)
	var out: Array[Transform3D] = base.duplicate()
	for bone: int in _bones:
		out[bone] = base[bone].interpolate_with(pose[bone],share)
		out[bone].basis = pony.joint_limits.constrain(bone,out[bone].basis)
	pony.corrected_pose = out
	pony.modifier.prepared = out
	return true


func _pull(pose: Array[Transform3D], parents: PackedInt32Array, frame: Transform3D, bone: int, end: int, goal: Vector3, share: float) -> void:
	var at := FK._chain_kinematics(parents,pose,frame,_tip)
	var from: Vector3 = at[bone].origin
	FK.rotate_world(pose,at,parents,frame,bone,Quaternion.IDENTITY.slerp(FK.alignment(at[end].origin-from,goal-from),share))
	pose[bone].basis = pony.joint_limits.constrain(bone,pose[bone].basis)
