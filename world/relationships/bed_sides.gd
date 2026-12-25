extends RefCounted
## A side change never exchanges the two character transforms. The
## companion gets down at the foot. Only when there is space can the
## player slide across. She boards the empty side using Seating.
const EXIT:=preload("res://world/life/couch/exit_space.gd")
const FIT:=preload("res://world/life/bed_fit.gd")
const TIMEOUT:=21.
var landing:=Vector3.INF
var lane:=0.
var side:=0.
var waiting:=false
var _deadline:=TIMEOUT
var _person:CharacterBody3D
var _pillow:Node
var _bed:Node3D
var _from:=0.
var _manual:=false
var _steady:=0.


static func rest(who:Node)->Node:
	if not is_instance_valid(who) or not who.get_meta("couch_sleeping",false):return null
	var body:Node=who.get("_couch_rest")
	if not is_instance_valid(body) or body._finished or body._waking or body.amount<.99:return null
	if not is_instance_valid(body.camera) or who.get("seat")!=body.seat:return null
	return body


static func is_free(guest:Node3D)->bool:
	if guest.get("sleeping")==true or guest.get("_held")==true or guest.has_meta("shared_nap_on_top"):return false
	if guest.get_meta("cuddle_active",false):
		var session:=guest.get_node_or_null("CuddleSession")
		if not is_instance_valid(session) or not session.grips.is_empty() or not session.invitation.is_empty():return false
		if not is_instance_valid(session.support) or not guest.has_node("SharedNapCompany"):return false
	return true


static func aboard(bed:Node3D,guest:Node3D,who:Node)->bool:
	var pillow:=rest(who)
	if pillow==null or pillow.couch!=bed or not bed.can_open():return false
	if who.get_meta("shared_rest_sleeping",false) or who.has_meta("sleep_picking"):return false
	var state:Dictionary=bed._guest
	if state.get("actor")!=guest or state.get("state")!="resting" or not state.get("willing",false):return false
	if not is_instance_valid(guest) or not is_free(guest) or not bed._willing(guest):return false
	var nav:=guest.get_node_or_null("Navigator")
	if nav==null or nav.command_owner!=state.token or not nav.reserved_by.is_empty():return false
	var pose:Dictionary=guest.posture_status()
	return pose.requested=="lie_down" and pose.settled and bed.partner(bed.seats[1])==who


func _foot(bed:Node3D,actor:CharacterBody3D,at:Vector3)->Vector3:
	var size:Vector2=bed.exit_size(actor)
	var spot:=EXIT.clear_floor(actor,at,size.y,size.x)
	if not spot.is_finite() or bed.exit_on_bed(spot) or absf(spot.y-bed._frame.origin.y)>.24:return Vector3.INF
	if not bed.hop_clear(actor,actor.global_position,spot):return Vector3.INF
	return spot


func plan(bed:Node3D,actor:CharacterBody3D,who:CharacterBody3D)->bool:
	if bed._changing!=null or not aboard(bed,actor,who) or is_instance_valid(bed._sleeper):return false
	var pose:=rest(who)
	var inverse:Transform3D=bed._frame.affine_inverse()
	var eye:Vector3=inverse*pose.camera.global_position
	var partner:Vector3=inverse*actor.global_position
	var size:float=actor.body_scale
	var gap:float=bed._beside(size)
	# A narrow bunk or two bodies too wide for both lanes must stay put.
	if gap+.19*bed._anon+.32*size>bed._half.x*2.-.05:return false
	if absf(eye.x-partner.x)<.12 or not bed.shift_contains(bed.seats[0],pose.camera.global_position):return false
	side=-signf(partner.x-eye.x)
	lane=-side*gap*.5
	_from=eye.x
	if absf(lane-_from)<.2:return false
	var next:Vector3=bed._frame*Vector3(lane+side*gap,0.,bed._head_z()+.55)
	next.y=bed._top_at(next)+.02
	var xf:=Transform3D(Basis.looking_at(-bed._frame.basis.z,Vector3.UP),next)
	var fitted:=FIT.fit_actor(bed._bed,xf,actor)
	if not fitted.origin.is_finite() or absf((inverse*fitted.origin).x-lane)<gap*.8:return false
	for x:float in [0.,-.23,.23]:
		var foot:Vector3=bed._frame*Vector3(x,0.,bed._half.z+.565)
		var out:=_foot(bed,actor,foot)
		if not out.is_finite() or not bed.hop_clear(actor,out,fitted.origin):continue
		landing=out
		break
	if not landing.is_finite():return false
	_bed=bed._bed
	_person=who
	_pillow=pose
	_manual=not pose._desktop
	return true


func begin(bed:Node3D)->void:
	bed._changing=self
	bed._mare_front=landing
	bed._fallback_front=landing
	bed._leave()


## Let the regular departure finish. Never interfere with a new command.
func tick(bed:Node3D,actor:CharacterBody3D,seating:Node,phase:String,dt:float)->bool:
	_deadline-=dt
	if _deadline<=0. or not is_instance_valid(_bed) or _bed!=bed._bed or not is_instance_valid(_pillow) or rest(_person)!=_pillow:return false
	if _person.has_meta("sleep_picking") or _person.get_meta("shared_rest_sleeping",false):return false
	if not bed._willing(actor) or is_instance_valid(bed._sleeper) or not is_instance_valid(seating):return false
	if phase!="":return true
	if actor.global_position.distance_to(landing)>.54 or actor.motion_paused or not actor.grounded():return false
	if _person.get("controls_locked")==true:return _person.get_meta("chat_typing",false)
	waiting=true
	var here:Vector3=bed._frame.affine_inverse()*_pillow.camera.global_position
	if absf(here.x-_from)>.065 and signf(here.x-_from)!=signf(lane-_from):return false
	var left:=lane-here.x
	if absf(left)>.033 and signf(left)==signf(lane-_from):
		_steady=0.
		if not _manual:
			# Only this explicit request moves an untracked viewpoint.
			# Side input immediately gives control back to the player.
			var amount:=clampf(left*9.,-1.,1.)
			if not _pillow.shift(Vector2(-amount,0.),dt,true):return false
		return true
	_steady+=dt
	if _steady<.18:return true
	var floor_at:=_foot(bed,actor,landing)
	if not floor_at.is_finite() or not bed.seats[1].free_for(actor):return false
	bed.assign_lane(here.x,side)
	bed._lay_mare(actor.body_scale,actor)
	var next:Transform3D=bed.pony_transform(bed.seats[1],actor)
	if not bed.hop_clear(actor,actor.global_position,next.origin):return false
	var job:={"posture":"lie_down","owner":bed._guest.token,"front":floor_at,"rest":next,"couch":bed}
	if not seating.sit(actor,8.,bed.seats[1],job):return false
	bed._mare_front=floor_at
	actor.set_meta("bed_fit_bed",_bed)
	bed._guest.state="joining"
	bed._guest.clock=0.
	bed._guest.still=0.
	bed._changing=null
	return true
