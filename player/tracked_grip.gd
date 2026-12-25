extends RefCounted
## One cache per physical hand. Only the squeeze takes ownership.
## The simulated hand verifies the controller is on this side of the
## scenery. Sleepy hulls stay non-colliding during a handover.
const SUPPORT:=preload("res://player/carry_support.gd")
const CONTACT:=preload("res://world/characters/hybrid_mare/coat_contact.gd")
const REACH:=.105
var _cache:={}
var holds:={}
var _steering:={}


func invalidate()->void:
	_cache.clear()
	_steering.clear()


func drop(side:String)->void:
	holds.erase(side)
	invalidate()


func near(owner:Node,side:String)->Dictionary:
	var palm:Node3D=owner._hands.get(side)
	if not is_instance_valid(palm) or not palm.is_inside_tree() or owner.is_holding(side):return {}
	if palm.get_meta("inventory_busy",false) or palm.get_meta("pony_inspection",false) or palm.has_meta("balloon_control") or is_instance_valid(palm.get("held_object")):return {}
	var tracker:Node3D=owner._controllers.get(side)
	if owner.has_method("_tracked") and not owner.call("_tracked",side):return {}
	if is_instance_valid(tracker) and tracker.has_method("get_has_tracking_data") and not tracker.get_has_tracking_data():return {}
	var at:=tracker.global_position if is_instance_valid(tracker) else palm.global_position
	if not at.is_finite() or not palm.global_position.is_finite() or at.distance_to(palm.global_position)>owner.reach+REACH:return {}
	var frame:=Engine.get_physics_frames()
	var pressed:bool=owner._grip_pressed(side)
	var prior:Dictionary=_cache.get(side,{})
	if not prior.is_empty() and frame-int(prior.frame)<(1 if pressed else 5) and at.distance_to(prior.at)<.012 and palm.global_position.distance_to(prior.palm)<.012 and pressed==prior.down:
		var hit:Dictionary=prior.offer
		if hit.is_empty():return {}
		if is_instance_valid(hit.target) and hit.target.is_inside_tree() and SUPPORT.available(hit.target) and palm.global_position.distance_to(hit.point)<=owner.reach and SUPPORT.clear(hit.target,palm.global_position,hit.point):return hit
	var best:={}
	var dist:=REACH
	var other:="right" if side=="left" else "left"
	var partner:Node=owner.held_pony(other)
	for item:Variant in owner.ponies:
		if not is_instance_valid(item) or not item is Node3D:continue
		var actor:Node3D=item
		if not actor.is_inside_tree() or not actor.is_visible_in_tree() or not actor.has_method("get_grip_transform"):continue
		var size:Variant=actor.get("body_scale")
		var span:=1.95*maxf(.65,float(size) if size!=null else 1.)
		if at.distance_squared_to(actor.global_position)>span*span:continue
		if not actor.has_method("is_held") or not SUPPORT.available(actor) or (actor.is_held() and actor!=partner):continue
		var touch:Node=actor.get("touch_body")
		if not is_instance_valid(touch) or not touch.has_method("entries") or not "_entries" in touch:continue
		if not SUPPORT.clear(actor,palm.global_position,at):continue
		if owner.has_method("_clear_to_controller") and not owner.call("_clear_to_controller",palm,at,actor):continue
		var choice:=CONTACT.palm(touch,at,dist)
		# Tracked and simulated palms can briefly disagree. A controller
		# may wake the coat, but cannot take hold at a distance.
		if choice.is_empty() or palm.global_position.distance_to(choice.point)>owner.reach:continue
		if not SUPPORT.clear(actor,palm.global_position,choice.point):continue
		if actor!=partner and choice.region=="leg" and actor.hoof_hold!=null and not actor.hoof_hold.candidate(at,.09).is_empty():continue
		var near_left:=actor.to_local(choice.point).x<0.
		if actor==partner:
			near_left=owner._grip_of[other]=="right_chest"
			if holds.has(other) and holds[other].current(actor).distance_to(choice.point)<.085:continue
		choice.grip="left_chest" if near_left else "right_chest"
		dist=choice.distance
		best=choice
	_cache[side]={"frame":frame,"down":pressed,"at":at,"palm":palm.global_position,"offer":best}
	return best


func take(owner:Node,side:String,actor:Node3D,grip:String)->void:
	var hit:=near(owner,side)
	if hit.is_empty() or hit.target!=actor or hit.grip!=grip:return
	var hold:=SUPPORT.new()
	if hold.take(hit,side):
		holds[side]=hold
		invalidate()


func mark(owner:Node,side:String)->Vector3:
	var actor:Node3D=owner.held_pony(side)
	if not is_instance_valid(actor):return Vector3.INF
	if holds.has(side):return holds[side].current(actor)
	return actor.get_grip_transform(owner._grip_of[side]).origin


func _hand(owner:Node,side:String)->Vector3:
	return owner._carried[side]


func steer(owner:Node,side:String,head:Vector3,dt:float)->bool:
	var actor:Node3D=owner.held_pony(side)
	if not is_instance_valid(actor):return false
	var other:="right" if side=="left" else "left"
	var dual:bool=owner.held_pony(other)==actor
	if not holds.has(side) and (not dual or not holds.has(other)):return false
	var primary:RefCounted=holds.get(side,holds.get(other))
	if actor.carry.cradle_goal or actor.carry.cradle>.02:
		_steering.erase(actor.get_instance_id())
		return false
	# Let a dedicated assisted wheel pose keep its original offsets.
	if "_menu_holds" in owner and (owner._menu_holds.has(side) or (dual and owner._menu_holds.has(other))):
		_steering.erase(actor.get_instance_id())
		return false
	var first:=mark(owner,side)
	var a:=_hand(owner,side)
	var shift:=a-first
	var yaw:=float(owner._pony_yaws[side])+angle_difference(owner._hand_yaw0[side],owner._hand_yaw(side))
	var roll:=0.
	if dual:
		var second:=mark(owner,other)
		var b:=_hand(owner,other)
		shift=(shift+(b-second))*.5
		var old:=(second-first).slide(Vector3.UP)
		var now:=(b-a).slide(Vector3.UP)
		yaw=actor.rotation.y
		# Compare the current contact pair to the hands. The two
		# contacts need not be symmetric or on the same bone.
		if old.is_finite() and now.is_finite() and old.length()>.12 and now.length()>.12:
			yaw+=clampf(old.signed_angle_to(now,Vector3.UP),-5.*dt,5.*dt)
		roll=clampf(((b.y-a.y)-(second.y-first.y))*.5,-.028,.028)
	shift=primary.safe(actor,shift,dt)
	if primary.release or not is_finite(yaw) or not is_finite(roll):
		# Lack of tracking, an unloaded patch or an impossible pull
		# cannot become a throw. Release once until the fist opens.
		for key:String in ([side,other] if dual else [side]):
			owner._throw_samples[key].clear()
			owner._throw_previous.erase(key)
		owner.let_go(actor)
		return true
	var targets:={}
	var active:=[side,other] if dual else [side]
	for key:String in active:
		var label:String=owner._grip_of[key]
		var begin:Vector3=actor.get_grip_transform(label).origin
		targets[label]=begin+shift+Vector3.UP*(roll if key==other else -roll)
	var action:={"frame":Engine.get_physics_frames(),"targets":targets,"heading":yaw,"head":head}
	_steering[actor.get_instance_id()]=action
	apply(actor)
	return true


## Reapply only the just-computed physical targets when a bundled
## upright assist runs after the base motor. Never step the grip twice.
func apply(actor:Node3D)->void:
	if not is_instance_valid(actor) or not actor.has_method("is_held") or not actor.is_held():return
	var action:Dictionary=_steering.get(actor.get_instance_id(),{})
	if action.is_empty() or action.frame!=Engine.get_physics_frames():return
	for grip:String in action.targets:
		if action.targets.size()==1:actor.update_grab(action.targets[grip],action.head)
		else:actor.update_hand_grab(grip,action.targets[grip],action.head)
	actor.set_hold_yaw(action.heading)
