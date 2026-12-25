extends RefCounted
## One reversible surveyed corridor in world metres. Time and the two
## docking poses determine the entire trip. Keep the deck level for XR.
const DURATION:=237.
# Two shipped landscapes use different grade, farm and rail positions.
# Never land on a plot just because the other layout has a field there.
const VALLEY:=preload("res://world/express/easement.gd")
const STOP:=Vector3(-175.,-1.15,-333.)
const NORTH_FIELD:=Vector3(-124.,2.585,-390.)
const TIMES:=[0.,8.,20.,32.,56.,86.,132.,155.,178.,195.,212.,226.,DURATION]
const POINTS:=[Vector3.ZERO,Vector3(141.,838.,-2801.),Vector3(65.,852.,-2830.),
	Vector3(-30.,870.,-2795.),Vector3(-167.,800.,-2472.),Vector3(-231.,629.,-1940.),
	Vector3(-163.,379.,-1112.),Vector3(-126.,220.,-722.),Vector3(-123.,116.,-373.),
	Vector3(-181.,67.,-233.),Vector3(-254.,40.,-270.),Vector3(-211.,12.,-324.),STOP]
# Unwrapped yaw angles. The airship backs away before turning. On the
# way up it climbs over the river in reverse before facing the summit.
const DOWN:=[-.06991,.052,1.30,2.292,2.89,3.17,3.24,3.18,2.88,1.99,.36,-.366,.0]
const UP:=[-.06991,-.32,-1.85,-.91,-.276,.032,.102,.04,-.26,-1.151,-2.78,-1.62,.0]
const VIEWS:=[32.,86.,155.,195.]

var high:Transform3D
var low:Transform3D
var points:=PackedVector3Array()
var tangents:=PackedVector3Array()


static func meadow()->Vector3:
	return NORTH_FIELD if VALLEY.valley()=="mill" else STOP


func _init(upper:Transform3D,lower:Transform3D)->void:
	high=upper
	low=lower
	points=PackedVector3Array(POINTS)
	points[0]=upper.origin
	points[-1]=lower.origin
	if lower.origin.is_equal_approx(NORTH_FIELD):
		points[-3]=Vector3(-258.,51.,-337.)
		points[-2]=Vector3(-161.,15.,-389.)
	tangents.resize(points.size())
	for i in range(1,points.size()-1):
		tangents[i]=(points[i+1]-points[i-1])/(TIMES[i+1]-TIMES[i-1])


func pose(time:float,dock:int)->Transform3D:
	var t:=time if dock==1 else DURATION-time
	if t<=.0:return high
	if t>=DURATION:return low
	var i:=0
	while i+2<TIMES.size() and t>TIMES[i+1]:i+=1
	var span:float=TIMES[i+1]-TIMES[i]
	var u:float=(t-TIMES[i])/span
	var mix:=u*u*(3.-2.*u)
	var p:=points[i]+(points[i+1]-points[i])*mix
	p+=tangents[i]*(span*u*(1.-u)*(1.-u))-tangents[i+1]*(span*u*u*(1.-u))
	var turns:=DOWN if dock==1 else UP
	var yaw:=lerpf(turns[i],turns[i+1],mix)
	return Transform3D(Basis(Vector3.UP,yaw),p)


static func next(time:float,dock:int)->float:
	var soon:=DURATION
	for mark:float in VIEWS:
		var target:=mark if dock==1 else DURATION-mark
		if target>time+4.:soon=minf(soon,target)
	return soon
