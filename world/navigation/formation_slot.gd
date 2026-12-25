extends RefCounted
## A slot is assigned only to a committed follow, never to a pending
## answer. Share intended standing places for this group of up to four.
## Only a short lease on a doorway, no persistent actor references.
const TAG := &"company_formation"
const GAP := 1.66
const SIDE := 1.37
var action := ""
var index := -1
var lane := 0
var row := 0
var slots := {}
var initial := Vector3.FORWARD
var width := .45
var passage:RefCounted
var can_shortcut:=false
var _still:=0.
var _landing:=Vector3.INF
var walking := false
var verified := false
var _narrow_left := 0.


func assign(group: Dictionary, actor: Node3D, player: Node3D, key: String, slot: int, side: String) -> void:
	action=key
	slots=group
	index=slot
	if is_instance_valid(player):
		var ahead:Vector3=-player.global_basis.z
		ahead.y=0.
		if ahead.length_squared()>.01:initial=ahead.normalized()
	if actor.get("profile")!=null:width=float(actor.profile.radius)
	if side=="loose" and is_instance_valid(player):
		var right:=initial.cross(Vector3.UP)
		side="right" if (actor.global_position-player.global_position).dot(right)>=0 else "left"
	match side:
		"left":lane=-1
		"right":lane=1
		"behind":lane=0
		_:lane=1 if slot%2==0 else -1
	row=0 if lane==0 else slot/2
	# Reassign only the newcomer if her preferred side is already taken.
	# No survivor changes row as a result of somebody else leaving.
	var taken:=[]
	for other in slots:
		if other!=slot and slots[other].lane==lane:taken.append(slots[other].row)
	while row in taken:row+=1
	slots[slot]={"key":key,"lane":lane,"row":row,"width":width,"at":Vector3.INF,"body":weakref(actor)}
	actor.set_meta(TAG,self)


static func current(actor: Variant, owner: String) -> RefCounted:
	if not is_instance_valid(actor) or not actor.has_meta(TAG):return null
	var value:Variant=actor.get_meta(TAG)
	return value if value is RefCounted and value.get("action")==owner else null


func release(actor: Variant) -> void:
	if passage!=null:
		passage.release(actor if is_instance_valid(actor) else null)
		passage=null
	if slots.get(index,{}).get("key")==action:slots.erase(index)
	if is_instance_valid(actor) and actor.has_meta(TAG) and actor.get_meta(TAG)==self:actor.remove_meta(TAG)


func queue(nav:Node,leader:Vector3,destination:Node3D)->Dictionary:
	if passage==null and (destination==null or not destination.has_method("follow_passage")):return {}
	if passage==null:passage=preload("res://world/navigation/public_passage.gd").new()
	return passage.route(nav,leader,destination,slots,index)


## Lower numbered slots have right of way. Rejected alternatives cannot
## displace someone who has already found a supported table-side place.
func room_for(at: Vector3) -> bool:
	if not at.is_finite():return false
	for earlier in slots:
		if earlier>=index:continue
		var spot:Dictionary=slots[earlier]
		var other:Vector3=spot.at
		if not other.is_finite() or absf(at.y-other.y)>.55:continue
		var space:=maxf(1.18,width+float(spot.width)+.19)
		if Vector2(at.x-other.x,at.z-other.z).length()<space:return false
	return true


func publish(at: Vector3) -> void:
	if slots.get(index,{}).get("key")==action:slots[index].at=at


func _supported(nav: Node, at: Vector3, center: Vector3, lateral: bool) -> Vector3:
	var p:Vector3
	if lateral and nav.has_method("command_formation_support"):p=nav.command_formation_support(at,center)
	else:p=nav.command_support(at)
	if (not p.is_finite() or absf(p.y-center.y)>.72) and nav.has_method("command_floor_slot"):
		p=nav.command_floor_slot(at,center)
	# The nearest walkable cell can be on the rails, below a bridge or
	# on a counter. Do not follow a side slot off the player's deck.
	if not room_for(p) or absf(p.y-center.y)>.72:return Vector3.INF
	if Vector2(p.x-center.x,p.z-center.z).length()<1.01:return Vector3.INF
	return p


## A separate, explicit travel choice, never inferred from a sprint or a
## ground order. Keep the existing flight controller and the same slot.
## One attempt per agreement. A refusal leaves the bridge path available.
func shortcut(nav:Node,goal:Vector3,speed:float,dt:float)->bool:
	if not can_shortcut or not verified or passage!=null and passage.busy():return false
	var actor:CharacterBody3D=nav.pony
	var distance:=actor.global_position.distance_to(goal)
	if not goal.is_finite() or distance<11. or distance>95. or speed>.42 or _landing.distance_to(goal)>.44:
		_still=0.
		_landing=goal
		return false
	_still+=dt
	if _still<.64:return false
	if not actor.grounded() or actor.has_meta("seating") or is_instance_valid(actor.moving_support) or nav.house_travel.active():return false
	if not nav.reserved_by.is_empty() or not nav.command_owner==action:return false
	if actor.get("flight")!=null and actor.flight.active():return false
	can_shortcut=false
	var body:Resource=actor.identity
	if body==null or not body.has_wings() or not body.can_fly or not actor.has_method("request_flight"):return false
	if not actor.request_flight(goal,0.,false):return false
	nav.stay()
	nav.reason="Flying to meet the group"
	return true


func project(nav: Node, center: Vector3, heading: Vector3, speed: float, dt: float) -> Vector3:
	var right:=heading.cross(Vector3.UP)
	var lateral:=float(lane)*maxf(SIDE,.78+width)
	var back:=GAP*(row+1) if lane==0 else float(row)*GAP-.4
	var lead:=minf(speed*.34,1.24) if speed>.4 else 0.
	if back>0.:lead=minf(lead,maxf(0.,back-.98))
	var ideal:=center+right*lateral-heading*(back-lead)
	_narrow_left=maxf(0.,_narrow_left-dt)
	var here:=Vector3.INF
	if _narrow_left<=0.:
		here=_supported(nav,ideal,center,lane!=0)
		if here.is_finite() and lane!=0 and (here-center).dot(right)*float(lane)<.86:here=Vector3.INF
		if not here.is_finite() and slots.size()>1:_narrow_left=.5
	if not here.is_finite():
		# One body at a time on narrow ground. A private place in line
		# prevents four identical targets. Let the planner find the path.
		var behind:=GAP*(index+1) if slots.size()>1 else GAP
		here=_supported(nav,center-heading*behind,center,false)
		if not here.is_finite() and behind>GAP:
			here=_supported(nav,center-heading*GAP,center,false)
	verified=here.is_finite()
	if verified:return here
	# The indoor navigator can certify a different spot on this floor
	# even when the outdoor grid cannot find a cell for the ideal slot.
	return ideal if nav.has_method("command_follow_goal") else Vector3.INF
