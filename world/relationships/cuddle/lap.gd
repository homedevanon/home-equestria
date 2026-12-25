extends RefCounted
## Sample Anon's two actual posed thighs while he is sitting. Godot
## restores the source skeleton after its update, so cache the result
## in the same phase that records his visible palms. No idle observer.
var left:=Vector3.INF
var right:=Vector3.INF
var support:=Vector3.INF
var where:=Vector3.INF
var miss:=INF
var measured:=0.
var seat:Node3D
var _body:Node3D
var _rig:Skeleton3D
var _ids:=PackedInt32Array()
var _scale:=1.
const SURFACE:=preload("res://world/relationships/posed_shoulder_surface.gd")
var room:=preload("res://world/relationships/cuddle/seated_partner.gd").new()
var _surface:RefCounted
var _visual:Node
var _visitor:WeakRef
var _controller:WeakRef
var _stand:=false
var _along:=.76
var closing:=false
var _choice:Dictionary
const APPROACH:=preload("res://world/relationships/cuddle/bench_approach.gd")
var _approach:=APPROACH.new()
const SETTLE:=preload("res://world/relationships/cuddle/lap_pose.gd")
var movement:=SETTLE.new()
var _time:=0.
var _lost:=0.
var _use:=0.


static func seated(body:Node3D)->bool:
	return is_instance_valid(body) and is_instance_valid(body.get("seat")) and not body.get_meta("couch_sleeping",false) and not body.get_meta("knocked_down",false)


static func avatar(game:Node,body:Node3D)->Node3D:
	var bag:Node=game.get("inventory")
	if is_instance_valid(bag):
		var hands:Node=bag.get("desktop_presentation")
		if is_instance_valid(hands) and is_instance_valid(hands.get("avatar")):return hands.avatar
	var model:=body.find_child("AnonBody",true,false) as Node3D
	return model if model!=null else game.player.find_child("AnonBody",true,false) as Node3D


static func attending(game:Node,p:CharacterBody3D,body:Node3D,bench:bool)->Dictionary:
	if not seated(body) or p.posture_status().requested!="stand":return {}
	var surface:Node3D=body.get("seat")
	if surface.has_meta("lap_guest") and surface.get_meta("lap_guest").get_ref()!=null:return {}
	var visual:=avatar(game,body)
	if not is_instance_valid(visual) or not is_instance_valid(p.get("boop_node")):return {}
	var scale:=clampf(float(visual.model_scale),.35,3.)
	var plan:=APPROACH.plan(p,body,surface,scale,bench)
	if plan.is_empty():return {}
	var q:=PhysicsRayQueryParameters3D.create(p.listen_point(),plan.at+Vector3.UP*.54*p.body_scale,1,[p.get_rid()])
	if body is CollisionObject3D:q.exclude=[p.get_rid(),body.get_rid()]
	if not p.get_world_3d().direct_space_state.intersect_ray(q).is_empty():return {}
	return plan


static func possible(game:Node,p:CharacterBody3D,body:Node3D,bench:=false)->bool:
	return not attending(game,p,body,bench).is_empty()


func step_in(p:CharacterBody3D)->bool:
	closing=_approach.start(p,_choice)
	return closing


func _close_walk()->void:
	_approach.close_walk()
	closing=false


func approaching(session:Node,dt:float)->bool:
	if not seated(_body) or not is_instance_valid(seat) or _body.get("seat")!=seat:return false
	if seat.global_position.distance_to(_choice.frame.origin)>.04:return false
	if _surface!=null:_surface.poll()
	var result:=_approach.tick(session,dt)
	if result<=0:return result==0
	_close_walk()
	session._origin=session.mare.global_position
	return true


func _match(p:CharacterBody3D)->void:
	var side:float=_choice.side if _choice.cheek else 0.
	movement.selection="across" if side==0. else ("left" if side<0. else "right")
	room.cheek=side!=0.
	room.near=side
	# A larger visitor needs a lower brace. Interpolate between
	# two takes with the same foot placements, before contact.
	var tall:float=p.body_scale/_scale-1.
	var low:float=(.44-(seat.global_position.y-p.global_position.y)/_scale)
	movement.brace=clampf(5.65*tall+2.3*low,0.,1.)
	_along=.84 if side==0. else .89


func _on_bench()->bool:
	return false


func bind(game:Node,p:CharacterBody3D,body:Node3D)->bool:
	_choice=attending(game,p,body,_on_bench())
	if _choice.is_empty():return false
	seat=body.get("seat")
	_body=body
	_visual=avatar(game,body)
	_rig=_visual.get("_skeleton")
	if not is_instance_valid(_rig) or _rig.get_bone_count()==0:return false
	for name:String in ["LeftUpperLeg","LeftLowerLeg","RightUpperLeg","RightLowerLeg"]:
		var bone:=_rig.find_bone(name)
		if bone<0:return false
		_ids.append(bone)
	_scale=clampf(float(_visual.model_scale),.35,3.)
	room.scale=_scale
	room.seat=seat
	room.player=body
	room.floor_y=p.global_position.y
	_match(p)
	if not _prepare_contact(p):return false
	_rig.skeleton_updated.connect(_read)
	if "seated_guest" in _visual:_visual.seated_guest=room
	seat.set_meta("lap_guest",weakref(self))
	_visitor=weakref(p)
	_controller=weakref(p.get_meta("cuddle_session"))
	return true


func _prepare_contact(p:CharacterBody3D)->bool:
	_surface=SURFACE.new()
	if not _surface.bind(_visual,p,["LeftUpperLeg","RightUpperLeg","LeftLowerLeg","RightLowerLeg"],true):
		_surface.finish()
		return false
	return true


func _read()->void:
	left=Vector3.INF
	right=Vector3.INF
	if not is_instance_valid(_rig) or not _rig.is_inside_tree():return
	var world:=_rig.global_transform
	for i in [0,2]:
		var hip:Vector3=world*_rig.get_bone_global_pose(_ids[i]).origin
		var knee:Vector3=world*_rig.get_bone_global_pose(_ids[i+1]).origin
		if not hip.is_finite() or not knee.is_finite():continue
		if absf(knee.y-hip.y)>.22*_scale:continue
		var at:=hip.lerp(knee,_along)+Vector3.UP*.077*_scale
		if i==0:left=at
		else:right=at


func visitor()->CharacterBody3D:
	return _visitor.get_ref() if _visitor!=null else null


func clear_exit(point:Vector3,radius:float)->bool:
	var guest:=visitor()
	return is_instance_valid(guest) and (guest.global_position-point).slide(Vector3.UP).length()>=radius+.38*guest.body_scale


func request_up(forced:bool)->bool:
	var active:Node=_controller.get_ref() if _controller!=null else null
	if not is_instance_valid(active):return false
	if active.enabled:active.end()
	_stand=not forced and movement.at>.72
	return _stand


func rise(dt:float)->bool:
	var active:=movement.advance(dt,false)
	if movement.at<.75:room.amount=move_toward(room.amount,0.,dt/.52)
	if _stand and movement.at<=.72:
		_stand=false
		if seated(_body) and _body.get("seat")==seat:_body.stand_up()
	return active


func pose(p:CharacterBody3D,sk:Skeleton3D)->void:
	if movement.at>0.:movement.pose(p,sk)


func _cloth(session:Node)->bool:
	var p:CharacterBody3D=session.mare
	var sample:Dictionary=_surface.contact()
	if sample.is_empty() or not sample.head.is_finite() or not sample.shoulder.is_finite():return false
	# The query returns two points on the drawn cloth and skin, plus a
	# signed penetration. The leg centres only decide which pose fits.
	support=sample.shoulder
	where=sample.head
	miss=where.distance_to(support)
	var size:float=p.body_scale
	if not session.visible(p.boop_node.skull_world(),support):return false
	if movement.at>.76:
		movement.adjust((support.y-where.y)/size)
	return is_finite(miss)


func next(session:Node,dt:float)->bool:
	if not seated(_body) or not is_instance_valid(seat) or _body.get("seat")!=seat:return false
	if not is_instance_valid(_rig) or not _rig.is_inside_tree():return false
	var p:CharacterBody3D=session.mare
	if p._blend>.02 or p.actual_speed>.038:return true
	movement.advance(dt,true)
	room.amount=move_toward(room.amount,1.,dt/.66)
	_time+=dt
	if _surface!=null:_surface.poll()
	_use-=dt
	if _use>0.:return true
	_use=.05
	if not left.is_finite() or not right.is_finite():return _time<1.
	if not is_instance_valid(p.boop_node) or not is_instance_valid(p.boop_node.head_skeleton):return false
	var aim:=left.lerp(right,.5)
	if room.cheek:aim=left if room.near<0. else right
	var to:Vector3=p.global_transform.affine_inverse()*aim/p.body_scale
	movement.align(to.x+(room.near*.027 if room.cheek else 0.))
	if movement.at<.59:return true
	var hand:Dictionary=session.solvers[0].targets.get("head",{})
	if hand.get("held",false):return true
	if not _cloth(session):return false
	if movement.at>=1. and miss<.008*p.body_scale:
		measured+=.05
		_lost=0.
	else:
		measured=0.
		if movement.at>=1.:_lost+=.05
	return _lost<1.25


func release()->void:
	_close_walk()
	if _surface!=null:_surface.finish()
	_surface=null
	if is_instance_valid(_visual) and "seated_guest" in _visual and _visual.seated_guest==room:_visual.seated_guest=null
	if is_instance_valid(seat) and seat.has_meta("lap_guest") and seat.get_meta("lap_guest").get_ref()==self:seat.remove_meta("lap_guest")
	if is_instance_valid(_rig) and _rig.skeleton_updated.is_connected(_read):_rig.skeleton_updated.disconnect(_read)
	_rig=null
	_body=null
	seat=null
