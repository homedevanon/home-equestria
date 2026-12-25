extends RefCounted
## The can's original handle travels with its borrower. The station owns
## the object during the whole action, including the transient handoff.
const CONTACT:=preload("res://world/companions/prop_contact.gd")
const GRIP:=Vector3(0,.342,0)
const TIP:=Vector3(.365,.226,0)
const CARRY:=Basis(Vector3(0,0,-1),Vector3.UP,Vector3.RIGHT)
const SETTLE:=.44
var yard:Node3D
var contact:=CONTACT.new()
var active:=false
var placing:=false
var weight:=0.
var tilt:=0.
var pitch:=.68
var bed:Node3D
var target:=Vector3.INF
var stream_at:=Vector3.INF
var grip_error:=0.
var stream_gap:=0.


func _init(owner:Node3D)->void:yard=owner


func lift(actor:Node3D)->bool:
	if active:return contact.body.get_ref()==actor
	if not contact.attach(actor) or not contact.anchor().is_finite():return false
	if contact.anchor().distance_to(yard.can.to_global(GRIP))>1.52:return false
	placing=false
	active=true
	weight=0.
	tilt=0.
	target=Vector3.INF
	grip_error=0.
	stream_gap=0.
	yard.set_process(true)
	return true


func lower()->void:placing=true


func reset()->void:
	active=false
	weight=0.
	tilt=0.
	placing=false
	target=Vector3.INF
	stream_at=Vector3.INF
	yard.set_process(false)
	if is_instance_valid(yard.can):yard.can.transform=Transform3D(Basis.IDENTITY,yard.HOME)
	if is_instance_valid(yard.shower):
		yard.shower.hide()
		yard.shower.transform=Transform3D.IDENTITY


func step(delta:float)->void:
	if not active:return
	var basis:=Basis(Vector3.RIGHT,-pitch*tilt)*CARRY
	var pose:=contact.frame(GRIP,basis)
	if not pose.origin.is_finite():
		reset()
		return
	weight=move_toward(weight,0. if placing else 1.,delta/SETTLE)
	if not yard.can.is_inside_tree():return
	var stand:Transform3D=yard.pump.global_transform*Transform3D(Basis.IDENTITY,yard.HOME)
	var u:=smoothstep(0.,1.,weight)
	var current:=stand.interpolate_with(pose,u)
	current.origin+=Vector3.UP*.105*sin(PI*u)
	yard.can.global_transform=current
	if weight>=1.:
		grip_error=maxf(grip_error,yard.can.to_global(GRIP).distance_to(contact.anchor()))
	if weight<=0. and placing:
		reset()
		return
	if not target.is_finite() or not yard.shower.visible:return
	var tip:Vector3=yard.can.to_global(TIP)
	target=landing(tip)
	if not reaches(tip,target):
		yard.shower.hide()
		return
	var fall:=target-tip
	if fall.length()<.025:return
	var asset:AABB=yard.shower.mesh.get_aabb()
	var y:Vector3=-fall.normalized()
	var x:=y.cross(Vector3.FORWARD)
	if x.length_squared()<.0001:x=y.cross(Vector3.RIGHT)
	x=x.normalized()
	var shape:=Basis(x,y*fall.length()/maxf(.001,asset.size.y),x.cross(y).normalized())
	var top:=asset.get_center()+Vector3.UP*asset.size.y*.5
	yard.shower.global_transform=Transform3D(shape,tip-shape*top)
	stream_at=tip
	stream_gap=maxf(stream_gap,tip.distance_to(yard.shower.to_global(top)))


## Aim inside the actual planter rim. A stream too far away cannot
## bend to meet a target. Reject that contact even if the walk finished.
func landing(tip:Vector3)->Vector3:
	if not is_instance_valid(bed):return Vector3.INF
	var local:=bed.to_local(tip)
	return bed.to_global(Vector3(clampf(local.x,-.26,.26),.29,clampf(local.z,-.25,.25)))


static func reaches(tip:Vector3,point:Vector3)->bool:
	if not point.is_finite():return false
	var fall:=tip.y-point.y
	var gap:=Vector2(tip.x-point.x,tip.z-point.z)
	return fall>.025 and gap.length()<=minf(.18,fall*.9)


func ready_to_water(index:int)->bool:
	if not active or placing or bed!=yard.boxes[index] or not yard.shower.visible:return false
	var tip:Vector3=yard.can.to_global(TIP)
	return reaches(tip,landing(tip))


func pour(index:int,who:String)->Tween:
	bed=yard.boxes[index]
	target=bed.to_global(Vector3(0,.29,0))
	# Find a pouring angle that keeps the spout over the soil and above
	# the rim for this grip. Actual reach is checked again at contact.
	# A lower muzzle or a slightly raised bed needs a shallower
	# tilt. The can still pivots about the lip and the stream must
	# reach soil at the pour itself, including any intervening turn.
	pitch=.25
	for angle:float in [.83,.74,.66,.57,.50,.445,.39,.33,.285,.25]:
		var candidate:=contact.frame(GRIP,Basis(Vector3.RIGHT,-angle)*CARRY)
		if not candidate.origin.is_finite():break
		var tip:=candidate*TIP
		var hit:=landing(tip)
		var deviation:=Vector2(tip.x-hit.x,tip.z-hit.z).length()
		# Allow for motion of the real head between choosing the angle
		# and tipping the can. Recheck the actual jet before spending.
		if not reaches(tip,hit) or deviation+.06>minf(.18,(tip.y-hit.y)*.9):continue
		pitch=angle
		break
	var movement:Tween=yard.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	movement.tween_property(self,"tilt",1.,.51)
	movement.tween_callback(_start_stream)
	movement.tween_callback(yard.SOUND.play_at.bind(yard,"splash",target))
	movement.tween_interval(.37)
	movement.tween_callback(yard._water.bind(index,who))
	movement.tween_interval(.46)
	movement.tween_callback(yard.shower.hide)
	movement.tween_property(self,"tilt",0.,.48)
	return movement


func _start_stream()->void:
	yard.shower.show()
	step(0.)
