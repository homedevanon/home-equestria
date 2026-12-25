extends RefCounted
## A public shop has no house travel graph. Use its physical latch
## and the same admission queue as a house, one grouped follower at
## a time. The walk grid still owns every part of the approach.
var _room:WeakRef
var _door:WeakRef
var _entering:=false
var _previous:=Vector3.INF
var _through:=false
var _elapsed:=0
var _best:=INF
var _defer:=0
var _approach:=Vector3.INF
var _aligned:=false
var _tried:=false
var _retry:=0


func busy()->bool:
	return _door!=null


func release(pony:Node3D)->void:
	if _door!=null and is_instance_valid(pony):
		var latch:Node3D=_door.get_ref()
		if latch!=null:latch.release_passage(pony)
		if pony.has_meta(&"group_passage"):pony.remove_meta(&"group_passage")
	_door=null
	_room=null
	_previous=Vector3.INF
	_through=false
	_approach=Vector3.INF
	_aligned=false
	_tried=false


# Give a friend already at the front a chance to claim the latch
# first, regardless of node order. The grace period is bounded even
# if the other actor becomes busy before their next command tick.
func _ahead(pony:Node3D,venue:Node3D,at:Vector3,enters:bool,slots:Dictionary,index:int)->bool:
	var gap:=pony.global_position.distance_to(at)
	for i:int in slots:
		if i==index or not slots[i].has("body"):continue
		var peer:Node3D=slots[i].body.get_ref()
		if not is_instance_valid(peer) or not peer.is_inside_tree() or peer.has_meta(&"group_passage"):continue
		if venue.contains(peer.global_position)==enters:continue
		var other:=peer.global_position.distance_to(at)
		if other<gap-.1 or (absf(other-gap)<=.1 and i<index):return true
	return false


func _begin(actor:Node3D,venue:Node3D,leader:Vector3,now:int,slots:Dictionary,index:int)->void:
	if venue==null or not venue.has_method("follow_passage") or now<_retry:return
	var enters:bool=venue.contains(leader)
	if enters==venue.contains(actor.global_position):return
	var frame:Dictionary=venue.follow_passage()
	if frame.is_empty() or actor.global_position.distance_to(frame.sill)>10.5:return
	var at:Vector3=frame.sill
	var out:Vector3=frame.out
	if absf((leader-at).dot(out))<.42:return
	if enters and not frame.open:return
	if _defer==0:_defer=now+780
	if now<_defer and _ahead(actor,venue,at,enters,slots,index):return
	_room=weakref(venue)
	_door=weakref(frame.latch)
	_entering=enters
	_previous=actor.global_position
	_best=_previous.distance_to(at)
	_defer=0
	_elapsed=now
	actor.set_meta(&"group_passage",true)


func route(nav:Node,leader:Vector3,destination:Node3D,slots:Dictionary,index:int)->Dictionary:
	var actor:CharacterBody3D=nav.pony
	var here:=actor.global_position
	var now:=Time.get_ticks_msec()
	if now<_retry:return {"at":Vector3.INF}
	if _room==null:
		_begin(actor,destination,leader,now,slots,index)
		if _room==null and now<_defer:return {"at":Vector3.INF}
	if _room==null:return {}
	var venue:Node3D=_room.get_ref()
	var latch:Node3D=_door.get_ref()
	if venue==null or latch==null or not venue.is_inside_tree() or not latch.is_inside_tree():
		release(actor)
		return {}
	var data:Dictionary=venue.follow_passage()
	if data.is_empty() or data.latch!=latch or (_entering and not data.open):
		release(actor)
		return {}
	var origin:Vector3=data.sill
	var forward:Vector3=-data.out if _entering else data.out
	var distance:float=(here-origin).dot(forward)
	# A reversal is a new trip, never a completed crossing. A wide
	# detour around the back wall must not be mistaken for entry.
	if venue.contains(leader)!=_entering or here.distance_to(origin)>12.:
		release(actor)
		return {}
	if here.distance_to(origin)<_best-.22:
		_best=here.distance_to(origin)
		_elapsed=now
	var old:=(_previous-origin).dot(forward)
	if old<=0. and distance>0. and here.distance_to(_previous)<2.:
		var hit:=_previous.lerp(here,-old/(distance-old))-origin
		_through=absf(hit.dot(forward.cross(Vector3.UP)))<float(data.half_width) and absf(hit.y)<.48
	_previous=here
	if _through and distance>1.35:
		release(actor)
		return {}
	var outer:Vector3=origin+data.out*2.35
	var inner:Vector3=origin-data.out*1.5
	var ticket:Dictionary=latch.queue_passage(actor,_entering,outer,inner,venue)
	if ticket.is_empty():
		release(actor)
		return {}
	if not ticket.admitted and not _through:
		_elapsed=now
		# Hold well clear if already beside the aisle. Travelling to a
		# different waiting point across the aisle creates another jam.
		var lateral:=(here-origin).dot(forward.cross(Vector3.UP))
		var wait:Vector3=ticket.wait
		if _entering and distance< -4.3:
			# Walk to the ticket's holding point on the same side of
			# the line. Never run across the path of the current owner.
			if wait.is_finite() and lateral*(wait-origin).dot(forward.cross(Vector3.UP))>=-.08 and wait.distance_to(here)<6.2:
				return {"at":wait}
			return {"at":Vector3.INF}
		if distance< -2.95 or absf(lateral)>1.13:return {"at":Vector3.INF}
		if not wait.is_finite() or here.distance_to(wait)<.45:return {"at":Vector3.INF}
		if wait.distance_to(here)>3.2:return {"at":Vector3.INF}
		return {"at":wait}
	if now-_elapsed>4900:
		release(actor)
		_retry=now+950
		return {"at":Vector3.INF}
	if here.distance_to(origin)<4.8:latch.request_passage(actor)
	# A diagonal through the jamb can be a perfectly good long path and
	# still leave too little turning room beside a stopped friend. Move
	# to a real landing before aiming at the far side in that case.
	if not _entering and not _through and distance<-.41 and distance> -6.5 and not _aligned:
		var sideways:=forward.cross(Vector3.UP)
		var offset:float=(here-origin).dot(sideways)
		if absf(offset)<.64 and distance> -2.1:
			_aligned=true
		elif not _tried and absf(offset)>.75:
			_tried=true
			var sign_x:=signf(offset)
			var anchor:=origin-forward*1.14
			for width:float in [.4,0.,-.42]:
				var spot:=anchor+sideways*sign_x*width
				var aim:Vector3=nav._indoor_follow_support(venue,spot,origin.y)
				if aim.is_finite() and venue.contains(aim):
					_approach=aim
					break
		if _approach.is_finite() and not _aligned:
			if here.distance_to(_approach)>.79:return {"at":_approach}
			_aligned=true
	# Aim just off centre on the actor's side, within the opening,
	# for a clear path past a friend who agreed to stay inside.
	var side:=forward.cross(Vector3.UP)
	var clear:=origin+forward*(2.65 if _entering else 3.22)
	if not _entering:clear+=side*clampf((here-origin).dot(side)*.45,-.39,.39)
	var floor_at:Vector3=nav.command_target_floor(clear+Vector3.UP*.32)
	if not floor_at.is_finite() or absf(floor_at.y-origin.y)>.54:return {"at":Vector3.INF}
	return {"at":floor_at}
