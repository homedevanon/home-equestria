extends RefCounted
## A standing friend's short reply to an offered index finger. One
## forehoof follows its own normal joint limits. Neither body is led.
const DEADLINE:=1.28
const TIP_GAP:=.022
const HAND_RANGE:=.095
var side:=""
var start:=Vector3.INF
var goal:=Vector3.INF
var point:=Vector3.INF
var time:=0.
var age:=0.
var reached:=false
var _lift_from:=Vector3.INF
var _lift_age:=0.
var _steady:=0.
var _last_tip:=Vector3.INF
var _contact:=0.
var serial:=-1
var foot:=-1
var owner:WeakRef
var _permitted_until:=0.
var _basis:=Basis.IDENTITY

static func willing(p:Node3D)->bool:
	if not is_instance_valid(p) or not p.is_inside_tree() or p.is_queued_for_deletion():return false
	if not p.has_meta("relationship_runtime") or not p.has_meta("relationship_id"):return false
	var rel:Node=p.get_meta("relationship_runtime")
	if not is_instance_valid(rel):return false
	var bonds:Node=rel.get("bonds")
	if not is_instance_valid(bonds) or not bonds.has_method("rest_closeness"):return false
	return str(bonds.rest_closeness(str(p.get_meta("relationship_id")))) in ["beside","shoulder","snuggle"]

static func free_now(p:Node3D)->bool:
	if not is_instance_valid(p) or not p.is_inside_tree() or p.is_queued_for_deletion():return false
	if p.get("sim_tier")!=0 or p.get("_far")==true or p.get("_held")==true or p.get("sleeping")==true or p.get("motion_paused")==true:return false
	if p.get("hoof_hold")==null or not p.has_method("grounded") or not p.grounded():return false
	if p.get("posture")!=null and p.posture.active():return false
	if p.has_meta("spa_client") or p.has_meta("affection_active") or p.has_meta("cuddle_active") or p.has_meta("seating"):return false
	if p.has_meta("balloon_passenger") or p.has_meta("express_passenger") or p.has_meta("flight_passenger"):return false
	if p.velocity.length()>.15 or p.get("flight")!=null and p.flight.active():return false
	var nav:=p.get_node_or_null("Navigator")
	return nav==null or (nav.get("_has_target")!=true and nav.get("waiting_for_door")!=true)

func start_for(p:Node3D,hand:String,tip:Vector3,nose:Vector3)->bool:
	if not tip.is_finite() or not nose.is_finite() or tip.distance_to(nose)>.055:return false
	if not free_now(p) or p.hoof_hold.leg_index>=0 or not willing(p):return false
	var scale:float=p.body_scale
	var local:=p.to_local(tip)
	if local.z>-.10*scale:return false
	owner=weakref(p)
	start=p.global_position
	_basis=p.global_basis.orthonormalized()
	side=hand
	point=tip
	# His right is her left while facing each other. Keep the target
	# below her chin and to the side, out of the line of her snout.
	var across:float=1. if hand=="left" else -1.
	goal=start+_basis*Vector3(.115*across,.575,-.45)*scale
	return true

func _clear(p:Node3D,from:Vector3,to:Vector3)->bool:
	if not from.is_finite() or not to.is_finite():return false
	if from.distance_squared_to(to)<.000001:return true
	return p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,1,[p.get_rid()])).is_empty()

func _reach(p:Node3D,tip:Vector3)->bool:
	var limb:RefCounted=p.hoof_hold
	if limb.leg_index>=0:return false
	var fk:Array=limb.globals()
	if fk.is_empty():return false
	var left:bool=(p.to_local(tip).x<0.)
	for i in p.profile.legs.size():
		var leg:Dictionary=p.profile.legs[i]
		if str(leg.name)!=("FL" if left else "FR"):continue
		var at:Vector3=fk[leg.end].origin
		var elbow:Vector3=fk[leg.root].origin
		if elbow.distance_to(tip)>.53*float(p.body_scale) or not _clear(p,elbow,tip):return false
		var pick:={"leg":i,"bone":leg.leaf,"anchor":fk[leg.leaf].affine_inverse()*at}
		if not limb.begin(pick,at,false):return false
		_lift_from=at
		serial=limb.serial
		foot=i
		limb.gesture_left=DEADLINE
		return true
	return false

func _owns(p:Node3D)->bool:
	var arm:RefCounted=p.hoof_hold
	return arm!=null and arm.leg_index==foot and arm.serial==serial and arm.active() and arm.gesture_left>0.

func stop()->void:
	var p:Node3D=owner.get_ref()
	if foot>=0 and is_instance_valid(p) and p.is_inside_tree() and _owns(p):p.hoof_hold.release()
	foot=-1

## Called only while the original physical input is renewed. No
## consequence from a missing, distant or obstructed fingertip.
func update(tip:Vector3,delta:float)->bool:
	var p:Node3D=owner.get_ref()
	time+=delta
	age=0.
	if time>DEADLINE or not tip.is_finite() or not free_now(p):return false
	if p.global_position.distance_to(start)>.07 or p.global_basis.z.normalized().dot(_basis.z)<.97:return false
	if time>=_permitted_until:
		if not willing(p):return false
		_permitted_until=time+.09
	var s:float=p.body_scale
	if foot<0:
		if side=="desktop" and time<.29:return true
		if tip.distance_to(point)<.075*s or point.distance_to(tip)>.45*s:return time<.56
		if side!="desktop":
			# Wait until the withdrawing hand settles. The reply
			# is to the offered finger, never a chase after it.
			var local:Vector3=p.to_local(tip)/s
			if local.y<.28 or local.y>.69 or local.z>-.24 or local.z<-.53 or absf(local.x)>.31:
				_steady=0.
				return time<.56
			_steady=_steady+delta if _last_tip.is_finite() and _last_tip.distance_to(tip)<.28*delta else 0.
			_last_tip=tip
			if _steady<.067:return time<.56
			goal=tip
		if tip.distance_to(goal)>HAND_RANGE*s:return time<.56
		if not willing(p) or not _reach(p,tip):return false
		point=tip
		return true
	if not _owns(p) or tip.distance_to(point)>.075*s:return false
	var arm:RefCounted=p.hoof_hold
	var hoof:Vector3=arm.grip().origin
	if not _clear(p,hoof,tip):return false
	_lift_age+=delta
	var blend:=smoothstep(.0,.64,_lift_age)
	var aim:=_lift_from.lerp(tip,blend)
	# Fold the foreleg before extending it. Drive the existing joint
	# solver with an eased target. Its length and rate limits still apply.
	aim.y+=sin(blend*PI)*.075*s
	if not arm.gesture_point(serial,aim):return false
	if hoof.distance_to(tip)<=TIP_GAP:
		_contact+=delta
		if _contact>=.052 and willing(p):
			reached=true
			return false
	else:_contact=0.
	return true
