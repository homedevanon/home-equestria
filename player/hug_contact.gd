extends RefCounted
## A hug never locks the player in place. H selects one visible friend,
## tracked hands have to settle, and an accepted spoken hug is brief.
const OWNER:=preload("res://player/desktop_action_owner.gd")
const REACH:=1.04
const GIVE_SPACE:=.54
const HUG_SECONDS:=4.25
var requested:=false
var active:=false
var _start:=Vector3.INF
var _elapsed:=0.
var _check:=0.
var _hands:Node
var _items:Node
var _from:={}
var _intent:=0.
var _candidate:=0


func reset_gesture()->void:
	_candidate=0
	_intent=0.


func settled(candidate:Node3D,delta:float)->bool:
	if candidate==null:
		reset_gesture()
		return false
	var key:=candidate.get_instance_id()
	if _candidate!=key:
		_intent=0.
		_candidate=key
	_intent+=minf(delta,.05)
	return _intent>=.24


static func _open(host:Node)->bool:
	if not is_instance_valid(host.camera) or not host.camera.is_inside_tree() or not host.camera.global_transform.is_finite():return false
	var body:Node=host.body
	if is_instance_valid(body) and (body.get("controls_locked")==true or body.get("flying")==true or body.get_meta("knocked_down",false)):return false
	var game:=host.get_parent()
	var ui:Node=game.get("inventory") if game!=null else null
	if ui!=null:
		if not OWNER.available(ui,host):return false
		var held:Variant=ui.get("held")
		if held is Dictionary and not held.is_empty():return false
		if str(ui.get("holding_case")) in ["left","right","desktop"]:return false
	return true


static func visible(view:Camera3D,pony:Node3D)->bool:
	if not is_instance_valid(pony) or not pony.is_inside_tree() or not pony.is_visible_in_tree():return false
	if pony.is_held() or pony.has_meta("spa_client") or pony.has_meta("express_passenger"):return false
	var at:Vector3=pony.listen_point()
	var origin:=view.global_position
	var offset:=at-origin
	if not offset.is_finite() or offset.length()>1.51 or offset.slide(Vector3.UP).length()>REACH:return false
	var ray:=PhysicsRayQueryParameters3D.create(origin,at,1|8|(1<<17))
	ray.hit_from_inside=true
	return view.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


static func aimed(host:Node)->Node3D:
	if not _open(host):return null
	var camera:Camera3D=host.camera
	var best:=INF
	var friend:Node3D
	var forward:=-camera.global_basis.z.normalized()
	for item:Variant in host.ponies:
		if not is_instance_valid(item) or not item is Node3D:continue
		var actor:Node3D=item
		if not actor.is_inside_tree() or actor.global_position.distance_squared_to(camera.global_position)>9.:continue
		if not visible(camera,actor):continue
		var offset:Vector3=actor.listen_point()-camera.global_position
		var angle:=forward.dot(offset.normalized())
		if angle<.48:continue
		var score:=offset.length()+(1.-angle)*1.65
		if score<best:
			best=score
			friend=actor
	return friend


func begin(host:Node,pony:Node3D,spoken:bool)->bool:
	if active or not _open(host) or not visible(host.camera,pony) or not pony in host.ponies:return false
	var interaction:=pony.get_node_or_null("Affection")
	if interaction==null or not interaction.kind.is_empty():return false
	if not interaction.begin("hug",host.mouth_world(),spoken) or interaction.kind!="hug":return false
	host._active=interaction
	active=true
	requested=spoken
	_elapsed=0.
	_check=0.
	_start=host.camera.global_position
	if host.controller==null:
		var game:=host.get_parent()
		_items=game.get("inventory")
		if is_instance_valid(_items):
			OWNER.claim(_items,host)
			_hands=_items.get("desktop_presentation")
			if is_instance_valid(_hands) and _hands.has_method("hand_frame"):
				for side:String in ["left","right"]:_from[side]=_hands.hand_frame(side).origin
	return true


func _arms(host:Node,actor:Node3D)->void:
	if not is_instance_valid(_hands) or _from.is_empty() or not _hands.has_method("set_hold_target"):return
	var rig:Skeleton3D=actor.get("skeleton")
	if not is_instance_valid(rig):return
	var at:=rig.find_bone("pony_neck1")
	if at<0:return
	var base:Vector3=rig.global_transform*rig.get_bone_global_pose(at).origin
	var view:Camera3D=host.camera
	var ahead:=(base-view.global_position).slide(Vector3.UP)
	if ahead.length_squared()<.005:return
	var right:=ahead.normalized().cross(Vector3.UP)
	var size:=clampf(float(actor.body_scale),.4,2.)
	var wrap:=smoothstep(.0,.32,_elapsed)
	var squeeze:=.018*sin(clampf((_elapsed-.2)/1.45,0.,1.)*PI)
	for side:String in _from:
		var sign_x:=1. if side=="right" else -1.
		var goal:=base+right*sign_x*size*(.18-squeeze)+Vector3.UP*(.105 if side=="left" else .04)*size
		var palm:Vector3=Vector3(_from[side]).lerp(goal,wrap)
		var facing:=Basis.looking_at((ahead.normalized()-right*sign_x*.68).normalized(),Vector3.UP)
		_hands.set_hold_target(side,Transform3D(facing,palm),"rub")


func update(host:Node,actor:Node3D,dt:float)->bool:
	if not active or not is_instance_valid(actor) or not actor.is_inside_tree():return false
	if not is_instance_valid(host._active) or host._active.kind!="hug":return false
	_elapsed+=dt
	if requested and _elapsed>=HUG_SECONDS:return false
	var eye:Vector3=host.camera.global_position
	if not eye.is_finite() or eye.distance_to(_start)>GIVE_SPACE:return false
	if is_instance_valid(_items) and OWNER.current(_items)!=host:return false
	_check-=dt
	if _check<=0.:
		_check=.15
		if not _open(host) or not visible(host.camera,actor):return false
		var runtime:Node=actor.get_meta("relationship_runtime") if actor.has_meta("relationship_runtime") else null
		if not is_instance_valid(runtime) or runtime.get("bonds")==null:return false
		var id:=str(actor.get_meta("relationship_id",""))
		if runtime.bonds.has_method("welcomes") and not runtime.bonds.welcomes(id,"hug"):return false
	_arms(host,actor)
	return true


func finish(host:Node)->void:
	if not active:return
	if is_instance_valid(_hands) and _hands.has_method("clear_hold_target"):
		for side:String in _from:_hands.clear_hold_target(side)
	_from.clear()
	OWNER.release(_items,host)
	_items=null
	_hands=null
	active=false
	requested=false
	reset_gesture()
