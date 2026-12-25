extends RefCounted
## Inspect the inside faces of the real rim. The open floor on the bath
## side must fit each participant independently, in both directions.
const EXIT := preload("res://world/life/couch/exit_space.gd")

## A tail coming down during the sit can pass from the water to the
## floor between two of the solver's ordinary vertical rays. Treat the
## intervening lip as support for the strand crossing it. Only the
## participating pony uses the contact and only until she gets up.
class WaterSurface extends RefCounted:
	var frame: Transform3D
	var extent: Vector2
	var level: float
	var real_floor: Callable
	func contact(tip: Vector3) -> Dictionary:
		var local:=frame*tip
		var gap:=maxf(absf(local.x)-extent.x,absf(local.z)-extent.y)
		if gap>.45:
			return real_floor.call(tip) if real_floor.is_valid() else {}
		var lift:=smoothstep(-.18,0.,gap)*.088
		var drop:=maxf(0.,gap-.08)
		return {"position":Vector3(tip.x,level+lift-drop,tip.z),"normal":Vector3.UP}

static func support_tail(pony: Node3D,tub: Node3D) -> Dictionary:
	var tail: Variant=pony.get("tail_motion")
	if not is_instance_valid(tail) or not "_ray_floor" in tail: return {}
	var water:=WaterSurface.new()
	water.frame=tub.global_transform.affine_inverse()
	water.extent=aperture(tub)*.5
	water.level=tub.global_position.y+.455
	water.real_floor=tail._ray_floor
	var restore: Dictionary={"ref":weakref(tail),"ray":tail._ray_floor,"plane":tail._plane_floor,"water":water}
	tail._ray_floor=water.contact
	tail._plane_floor=water.contact
	tail._wake_now=true
	return restore

static func restore_tail(row: Dictionary) -> void:
	if row.is_empty(): return
	var tail: Node=row.ref.get_ref()
	if tail==null: return
	if tail._ray_floor==row.water.contact: tail._ray_floor=row.ray
	if tail._plane_floor==row.water.contact: tail._plane_floor=row.plane
	tail._wake_now=true

static func aperture(tub: Node3D) -> Vector2:
	var width := INF
	var depth := INF
	var rim := tub.get_node_or_null("Rim")
	if rim==null: return Vector2.ZERO
	var edges := {}
	for piece in rim.get_children():
		if not piece is CollisionShape3D or piece.disabled or not piece.shape is BoxShape3D: continue
		var centre: Vector3=piece.position
		var half: Vector3=piece.shape.size*.5
		if absf(centre.x)>half.x:
			width=minf(width,absf(centre.x)-half.x)
			edges["x%d"%int(signf(centre.x))]=true
		elif absf(centre.z)>half.z:
			depth=minf(depth,absf(centre.z)-half.z)
			edges["z%d"%int(signf(centre.z))]=true
	if edges.size()!=4 or not is_finite(width) or not is_finite(depth): return Vector2.ZERO
	return Vector2(width,depth)*2.

static func size_of(body: Node3D, pony: bool) -> Vector2:
	var col := body.get("_collision") as CollisionShape3D if pony else body.get_node_or_null("Collision") as CollisionShape3D
	if not pony and not is_instance_valid(col): col=body.get_node_or_null("%BodyCollider") as CollisionShape3D
	var scale := 1.
	if pony and body.get("body_scale")!=null: scale=body.body_scale
	var size := Vector2(.29,1.16)*scale if pony else Vector2(.286,1.76)
	if is_instance_valid(col) and col.shape is CapsuleShape3D:
		var factors:=col.global_basis.get_scale().abs()
		size.x=maxf(size.x,col.shape.radius*maxf(factors.x,factors.z))
		size.y=maxf(size.y,col.shape.height*factors.y)
	return size

static func _exclude(tub: Node3D, who: Node3D) -> Array[RID]:
	var result: Array[RID]=[]
	if who is CollisionObject3D: result.append(who.get_rid())
	if tub is CollisionObject3D: result.append(tub.get_rid())
	for child: CollisionObject3D in tub.find_children("*","CollisionObject3D",true,false): result.append(child.get_rid())
	return result

static func _clear(who: Node3D, target: Vector3, size: Vector2, exclude: Array[RID], travel := Vector3.ZERO) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius=size.x
	shape.height=maxf(size.x*2.,size.y)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape=shape
	q.collision_mask=EXIT.BLOCKING
	q.transform.origin=target+Vector3.UP*(shape.height*.5+.045)
	q.exclude=exclude
	var space:=who.get_world_3d().direct_space_state
	if not space.intersect_shape(q,1).is_empty(): return false
	if travel.is_zero_approx(): return true
	q.motion=travel
	var sweep:=space.cast_motion(q)
	return sweep.size()==2 and sweep[0]>=.9999

static func open_floor(who: Node3D, tub: Node3D, start: Vector3, size: Vector2, side: float) -> Vector3:
	var space:=who.get_world_3d().direct_space_state
	var ignore:=_exclude(tub,who)
	var bodies: Array[RID]=[]
	if who is CollisionObject3D: bodies.append(who.get_rid())
	var x:=tub.to_local(start).x
	for gap: float in [1.,1.21,.89,1.46]:
		for slide: float in [.13,.32,0.,.5]:
			var test:=tub.to_global(Vector3(x+side*slide,0.,gap))
			var hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(test+Vector3.UP*.24,test-Vector3.UP*.22,1,bodies))
			if hit.is_empty() or hit.normal.y<.93 or absf(hit.position.y-test.y)>.11: continue
			var floor_at: Vector3=hit.position+Vector3.UP*.025
			if not _clear(who,floor_at,size,bodies): continue
			# Clear even the top of the short hop as well as the walk out.
			var high := Vector3(start.x,tub.global_position.y+.425,start.z)
			var end := Vector3(floor_at.x,high.y,floor_at.z)
			if not _clear(who,high,size,ignore,end-high): continue
			if not _clear(who,floor_at,size,ignore,start-floor_at): continue
			return floor_at
	return Vector3.INF

static func pair(tub: Node3D, pony: Node3D, player: Node3D) -> Dictionary:
	if not is_instance_valid(tub) or not is_instance_valid(pony) or not is_instance_valid(player): return {}
	if not tub.is_inside_tree() or tub.get_meta("action","")!="bath" or tub.is_queued_for_deletion(): return {}
	if not tub.global_basis.get_scale().abs().is_equal_approx(Vector3.ONE): return {}
	var inside:=aperture(tub)
	var p:=size_of(pony,true)
	var u:=size_of(player,false)
	var haunch:=p.x*1.13
	var space:=inside.x-haunch-u.x-.046
	if inside.y<2.*maxf(p.x,u.x)+.045 or space<haunch+u.x+.14: return {}
	var side:=1. if tub.to_local(pony.global_position).x>tub.to_local(player.global_position).x else -1.
	for signum: float in [side,-side]:
		var a:=Vector3(signum*(inside.x*.5-haunch-.023),.156,0.)
		var b:=Vector3(-signum*(inside.x*.5-u.x-.023),.176,0.)
		var left:=tub.to_global(a)
		var right:=tub.to_global(b)
		if not _clear(pony,left,p,_exclude(tub,pony)) or not _clear(player,right,u,_exclude(tub,player)): continue
		var first:=open_floor(pony,tub,left,p,signum)
		if not first.is_finite():continue
		var second:=open_floor(player,tub,right,u,-signum)
		if not second.is_finite() or first.distance_to(second)<maxf(.96,u.x+p.x+.26): continue
		return {"guest":a,"player":b,"front":first,"exit":second,"side":signum,"tub":tub.get_instance_id()}
	return {}
