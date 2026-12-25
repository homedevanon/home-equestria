extends RefCounted
## Directional limits for the six-link hind chain on the hybrid rig.
## Use on newly keyed or interactively adjusted supported poses. The
## travel clips and the ragdoll have their own calibrations. Nothing
## here runs a foot solver, changes a bone length or queries physics.
##
## The rig spreads stifle and hock flexion across several short links.
## Independent hinge limits admitted several combinations that turned
## the cannon back against the thigh while the foot was loaded. Couple
## them in the rig's measured flexion frames. These are animation
## envelopes in degrees, not biological measurements.
const JOINTS:=["flank","femur","tibia","legLower","tarsal","hoof"]
# Flexion min/max, axial turn, inside and outside swing. Side-relative.
const ARC:=[
	[-9.,34.,10.,-5.,17.],
	[-44.,27.,7.,-6.,11.],
	[-12.,19.,5.,-5.,6.],
	[-2.,62.,4.,-6.,6.],
	[-42.,5.,3.,-3.,3.],
	[-39.,8.,6.,-5.,6.],
]
var _limits:RefCounted
var _indices:=PackedInt32Array()
var _bends:=PackedFloat32Array()
var last_correction:=0.


func bind(limits:RefCounted)->bool:
	_indices.clear()
	_limits=limits
	for side:String in ["_L","_R"]:
		for key:String in JOINTS:
			var i:int=limits.names.get("pony_"+key+side,-1)
			if i<0 or absf(limits.joints[i].axis.x)<.6:
				_indices.clear()
				return false
			_indices.append(i)
	_bends.resize(JOINTS.size())
	return true


## Project progressively from the croup down. A retracted thigh has
## less extension left at the stifle. A deeper stifle fold brings the
## hock with it. The pastern and toe cannot turn back through the shin.
static func coupled(slot:int,bend:float,prior:PackedFloat32Array)->float:
	var low:float=ARC[slot][0]
	var high:float=ARC[slot][1]
	match slot:
		1:low=maxf(low,-29.-prior[0])
		2:low=maxf(low,-32.-prior[0]-prior[1])
		3:
			low=maxf(low,maxf(-.72*prior[1]-7.,-prior[2]-2.))
			high=minf(high,78.-prior[2])
		4:
			var angle:=prior[0]+prior[1]+prior[2]+prior[3]
			low=maxf(low,maxf(-10.-prior[3],-31.-angle))
		5:
			var fold:=prior[3]+prior[4]
			low=maxf(low,maxf(-32.-fold,-52.-prior[0]-prior[1]-prior[2]-fold))
	return clampf(bend,low,high)


func apply(rig:Skeleton3D)->void:
	last_correction=0.
	if _indices.is_empty():return
	for side in 2:
		var sign_x:float=-1. if side==0 else 1.
		for j in JOINTS.size():
			var i:=_indices[side*JOINTS.size()+j]
			var joint:Dictionary=_limits.joints[i]
			var parent:Basis=joint.parent
			var rest:Basis=joint.rest
			var axis:Vector3=joint.axis
			var basis:=Basis(rig.get_bone_pose_rotation(i))
			var rotation:Quaternion=(parent*basis*rest.inverse()*parent.inverse()).orthonormalized().get_rotation_quaternion()
			var split:Dictionary=_limits._split(rotation,axis)
			var swing:Quaternion=split.swing
			var a:=swing.get_angle()
			var v:=swing.get_axis()*rad_to_deg(a) if a>.0001 else Vector3.ZERO
			# Express swing in the two directions perpendicular to the
			# actual hinge. A calf cannot swivel like a ball socket.
			var twist:=v.y-v.x*axis.y/axis.x
			var across:=(v.z-v.x*axis.z/axis.x)*sign_x
			var cap:float=ARC[j][2]
			var turned:=clampf(twist,-cap,cap)
			var spread:=clampf(across,ARC[j][3],ARC[j][4])
			var before:=rad_to_deg(split.angle)
			var bend:=clampf(coupled(j,before,_bends),rad_to_deg(joint.lower),rad_to_deg(joint.upper))
			_bends[j]=bend
			var correction:=maxf(absf(bend-before),maxf(absf(twist-turned),absf(spread-across)))
			last_correction=maxf(last_correction,correction)
			if correction<.001:continue
			var offset:=Vector3(0.,turned,spread*sign_x).slide(axis)
			var arc:=Quaternion.IDENTITY
			if offset.length_squared()>.000001:arc=Quaternion(offset.normalized(),minf(joint.swing,deg_to_rad(offset.length())))
			var q:=arc*Quaternion(axis,deg_to_rad(bend))
			var fixed:Basis=parent.inverse()*Basis(q)*parent*rest
			rig.set_bone_pose_rotation(i,fixed.orthonormalized().get_rotation_quaternion())
