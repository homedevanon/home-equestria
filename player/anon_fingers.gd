extends RefCounted
## Local YXZ offsets in degrees on the supplied humanoid hand rig.
## Each row goes from relaxed to a round grip to a closed fist. The
## hands have different rest axes. The thumb rolls across the index
## and middle knuckles rather than disappearing inside the palm.
const WRAP:=.55
const RIGHT:=[
	# Index
	["IndexProximal",Vector3(-0.1,4.0,3.7),Vector3(0.7,-6.0,-33.6),Vector3(-3.8,-3.5,-61.4)],
	["IndexIntermediate",Vector3(0.0,0.1,-2.9),Vector3(0.8,0.6,-57.6),Vector3(0.2,0.7,-86.4)],
	["IndexDistal",Vector3(0.0,0.0,-1.7),Vector3(-0.2,-0.4,-33.8),Vector3(-0.5,-0.8,-42.0)],
	# Middle
	["MiddleProximal",Vector3(-9.4,-0.7,-2.8),Vector3(-12.3,1.5,-38.1),Vector3(-11.0,1.4,-62.4)],
	["MiddleIntermediate",Vector3(-1.7,-2.6,-14.1),Vector3(-1.8,-0.3,-61.3),Vector3(-1.1,-0.1,-78.9)],
	["MiddleDistal",Vector3(0.2,-2.2,-3.0),Vector3(-0.2,-0.4,-29.8),Vector3(0.0,0.0,-42.8)],
	# Ring
	["RingProximal",Vector3(-7.3,-2.0,-12.2),Vector3(-9.4,1.3,-45.7),Vector3(-9.1,2.0,-72.1)],
	["RingIntermediate",Vector3(-1.1,-1.2,-15.6),Vector3(-1.3,0.0,-63.8),Vector3(-0.9,0.3,-81.5)],
	["RingDistal",Vector3(0.3,-1.2,-5.3),Vector3(-0.1,-0.6,-26.2),Vector3(-0.2,-0.4,-47.8)],
	# Little
	["LittleProximal",Vector3(-20.0,-8.6,-16.0),Vector3(-20.0,-6.5,-50.6),Vector3(-20.0,-5.0,-80.5)],
	["LittleIntermediate",Vector3(-4.0,-3.8,-25.3),Vector3(-6.0,-2.5,-70.0),Vector3(-6.0,-1.1,-98.0)],
	["LittleDistal",Vector3(0.1,-2.4,-11.3),Vector3(-1.1,-3.5,-31.5),Vector3(0.4,0.4,-61.7)],
	# Thumb
	["ThumbMetacarpal",Vector3(-4.6,-5.9,6.9),Vector3(7.8,-20.2,2.4),Vector3(7.1,-19.0,5.3)],
	["ThumbProximal",Vector3(-1.3,0.3,5.1),Vector3(-0.2,-7.1,28.5),Vector3(0.2,-2.4,40.0)],
	["ThumbDistal",Vector3(0.6,3.1,17.5),Vector3(-0.6,3.1,36.7),Vector3(-0.3,1.0,47.5)],
]
const LEFT:=[
	# Index
	["IndexProximal",Vector3(-0.3,-5.0,-0.8),Vector3(-5.6,2.4,-38.9),Vector3(-3.1,0.7,-68.0)],
	["IndexIntermediate",Vector3(0.0,-0.2,2.0),Vector3(-1.0,-0.6,-52.7),Vector3(-0.2,-0.7,-84.4)],
	["IndexDistal",Vector3(0.0,0.1,-1.1),Vector3(0.1,0.3,-33.3),Vector3(0.5,0.8,-42.1)],
	# Middle
	["MiddleProximal",Vector3(-5.1,1.7,-3.2),Vector3(-5.2,2.7,-38.3),Vector3(-4.9,2.9,-63.1)],
	["MiddleIntermediate",Vector3(-0.8,-1.4,-10.6),Vector3(-1.0,0.1,-57.6),Vector3(-0.9,0.3,-76.4)],
	["MiddleDistal",Vector3(0.1,-1.5,-4.1),Vector3(-0.2,-0.6,-31.1),Vector3(-0.3,-0.5,-44.5)],
	# Ring
	["RingProximal",Vector3(9.2,0.1,-8.4),Vector3(11.1,-2.6,-41.9),Vector3(10.8,-3.4,-66.1)],
	["RingIntermediate",Vector3(1.6,1.6,-17.6),Vector3(1.8,-0.1,-65.8),Vector3(1.3,-0.4,-80.0)],
	["RingDistal",Vector3(-0.4,1.6,-7.7),Vector3(0.1,0.8,-28.6),Vector3(0.3,0.6,-49.5)],
	# Little
	["LittleProximal",Vector3(14.8,5.7,-22.1),Vector3(14.8,-0.8,-57.9),Vector3(12.9,-1.6,-79.8)],
	["LittleIntermediate",Vector3(1.2,2.0,-17.2),Vector3(1.4,0.4,-60.4),Vector3(0.8,0.3,-89.3)],
	["LittleDistal",Vector3(-0.2,1.2,-5.3),Vector3(0.1,0.3,-26.3),Vector3(-0.1,-0.1,-53.2)],
	# Thumb
	["ThumbMetacarpal",Vector3(10.3,10.3,7.4),Vector3(-7.0,22.0,4.4),Vector3(-8.1,24.2,10.3)],
	["ThumbProximal",Vector3(1.9,-3.0,3.5),Vector3(0.4,4.8,21.7),Vector3(-0.4,2.1,31.7)],
	["ThumbDistal",Vector3(0.0,-3.6,18.3),Vector3(0.9,-2.2,36.4),Vector3(0.2,0.6,40.3)],
]


static func bind_hand(skeleton:Skeleton3D,side:String)->Array:
	var joints:=[]
	var index:=0
	for row:Array in (LEFT if side=="left" else RIGHT):
		var bone:=skeleton.find_bone(side.capitalize()+String(row[0]))
		if bone>=0:
			joints.append([bone,row[1],row[2],index<3,row[3]])
		index+=1
	return joints


static func angles(row:Array,grip:float,trigger:float,rest:float,closed:float,spread:float)->Vector3:
	var amount:float=trigger if row[3] else grip
	var t:=clampf(amount*closed/80.,0.,1.)
	var wrap:Vector3=row[2]
	var fist:Vector3=row[4]
	if t>=WRAP:return wrap.lerp(fist,(t-WRAP)/(1.-WRAP))
	var relaxed:Vector3=row[1]
	var flex:=clampf(rest/14.,0.,1.5)
	relaxed*=Vector3(flex,clampf(spread/4.,0.,1.7),flex)
	return relaxed.lerp(wrap,t/WRAP)

## The two metacarpal fans differ slightly from the old T-pose axes.
## Fit only a default tracked marker. Leave authored desktop markers,
## custom offsets, hand origins and the controller itself untouched.
static func controller(rig:Skeleton3D,side:String,marker:Transform3D)->Transform3D:
	var s:=1. if side=="Left" else -1.
	var base:=Basis(Vector3.FORWARD*s,Vector3.LEFT*s,Vector3.UP)
	if not marker.basis.is_equal_approx(base) or not is_instance_valid(rig):return marker
	var points:=PackedVector3Array()
	for bone:String in ["Hand","MiddleProximal","IndexProximal","LittleProximal"]:
		var i:=rig.find_bone(side+bone)
		if i<0:return marker
		points.append(rig.get_bone_global_rest(i).origin)
	var finger:=(points[1]-points[0]).normalized()
	var across:=(points[2]-points[3]).slide(finger).normalized()
	if finger.length_squared()<.99 or across.length_squared()<.99:return marker
	var axes:=Basis(finger.cross(across).normalized(),across,-finger)
	var aligned:=axes.transposed()
	if aligned.get_rotation_quaternion().angle_to(base.get_rotation_quaternion())>.32:return marker
	return Transform3D(aligned,marker.origin)
