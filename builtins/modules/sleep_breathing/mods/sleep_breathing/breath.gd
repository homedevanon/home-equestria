extends SkeletonModifier3D
## Sleep Breathing: the breath of one sleeping pony, laid over the pose the game gives her.
##
## A skeleton modifier's changes last for one pass only, so nothing is ever written into her real
## pose: switching this off (or the mod) leaves her exactly as the game posed her.
## main.gd decides who breathes and sets `amount`; this only turns a few joints by a degree or two
## and swells her belly and rump a little.

## Seconds for one breath, in and out.
const SECONDS := 4.2
## Degrees her chest lifts at the top of a breath.
const CHEST := 1.4
## Her back half, each as a share of the chest lift: how far her hips rock against her chest, and how
## far each hind leg is pushed out from her body as her sides fill.
const HIPS := 1.2
const HIND_LEGS := 1.3
## How much her belly and her rump swell at the top of a breath (0.03 is 3%).
const BELLY := 0.035
const RUMP := 0.03

const ALWAYS := 0
## Not while she lies on her side: that leg is the one underneath, against the ground.
const NOT_ON_SIDE := 1
## Joint, the model axis it turns about, how far (in chest lifts), and when.
const PARTS := [
	["pony_spine2", Vector3.RIGHT, 1.0, ALWAYS], ["pony_spine3", Vector3.RIGHT, 1.0, ALWAYS],
	["pony_hips", Vector3.RIGHT, -HIPS, ALWAYS], ["pony_spine1", Vector3.RIGHT, HIPS, ALWAYS],
	["pony_flank_L", Vector3.BACK, -HIND_LEGS, ALWAYS], ["pony_flank_R", Vector3.BACK, HIND_LEGS * 0.5, NOT_ON_SIDE]]
## Joints that swell, and by how much. Their child joints are shrunk back, so only the part of her
## body that hangs on the joint itself grows; legs, chest, neck and head keep their size.
const SWELLS := [["pony_hips", RUMP], ["pony_spine1", BELLY]]

var pony: Node
## 0 to 1, eased by main.gd: how much of the breath shows (fades in and out).
var amount := 0.0
## Where in the breath she is, 0 to 1, so ponies do not breathe in unison.
var offset := 0.0

var _bones: Array[int] = []
var _frames: Array[Basis] = []
var _axes: Array[Vector3] = []
var _gains: Array[float] = []
var _whens: Array[int] = []
## Her neck is turned back by exactly what her chest turned, so her head keeps its angle.
var _neck := -1
var _swell_bones: Array[int] = []
var _swell_sizes: Array[float] = []
var _swell_children: Array[PackedInt32Array] = []


## Finds her joints. False when this skeleton is not a pony's.
func bind(skeleton: Skeleton3D) -> bool:
	_bones.clear()
	_frames.clear()
	_axes.clear()
	_gains.clear()
	_whens.clear()
	_swell_bones.clear()
	_swell_sizes.clear()
	_swell_children.clear()
	for part: Array in PARTS:
		var bone := skeleton.find_bone(str(part[0]))
		if bone < 0:
			return false
		var parent := skeleton.get_bone_parent(bone)
		_bones.append(bone)
		_frames.append(skeleton.get_bone_global_rest(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY)
		_axes.append(part[1] as Vector3)
		_gains.append(float(part[2]))
		_whens.append(int(part[3]))
	for swell: Array in SWELLS:
		var bone := skeleton.find_bone(str(swell[0]))
		if bone < 0 or float(swell[1]) <= 0.0:
			continue
		_swell_bones.append(bone)
		_swell_sizes.append(float(swell[1]))
		_swell_children.append(skeleton.get_bone_children(bone))
	_neck = skeleton.find_bone("pony_neck1")
	offset = fposmod(float(skeleton.get_instance_id()) * 0.61803398875, 1.0)
	return true


func _process_modification_with_delta(_delta: float) -> void:
	if amount <= 0.0 or _bones.is_empty() or not is_instance_valid(pony):
		return
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	# Only as far as she has settled into her sleeping pose, so it grows as she lies down.
	var settled := 1.0
	var on_side := false
	var posture: Variant = pony.get("posture")
	if posture != null:
		settled = smoothstep(0.0, 1.0, float(posture.get("_sleep_blend"))) * float(posture.get("progress"))
		on_side = str(posture.get("_sleep_style")) == "side"
	var breath := amount * settled * (0.5 - 0.5 * cos(TAU * (Time.get_ticks_msec() / 1000.0 / SECONDS + offset)))
	if breath <= 0.0001:
		return
	var angle := deg_to_rad(CHEST) * breath
	var neck_before := skeleton.get_bone_global_pose(_neck).basis.orthonormalized() if _neck >= 0 else Basis.IDENTITY
	for i in _bones.size():
		if on_side and _whens[i] == NOT_ON_SIDE:
			continue
		var bone := _bones[i]
		var frame := _frames[i]
		var pose := skeleton.get_bone_pose(bone)
		pose.basis = frame.inverse() * Basis(_axes[i], angle * _gains[i]) * frame * pose.basis
		skeleton.set_bone_pose(bone, pose)
	if _neck >= 0:
		var neck_after := skeleton.get_bone_global_pose(_neck).basis.orthonormalized()
		skeleton.set_bone_pose_rotation(_neck, skeleton.get_bone_pose_rotation(_neck) * (neck_after.inverse() * neck_before).get_rotation_quaternion())
	for i in _swell_bones.size():
		var size := 1.0 + _swell_sizes[i] * breath
		skeleton.set_bone_pose_scale(_swell_bones[i], skeleton.get_bone_pose_scale(_swell_bones[i]) * size)
		for child in _swell_children[i]:
			skeleton.set_bone_pose_scale(child, skeleton.get_bone_pose_scale(child) / size)
