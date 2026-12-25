extends RefCounted
## An author can choose the return route or walk up explicitly. The
## final offer still belongs to the ordinary navigator and hand owner.
## A short approach finishes a return to the agreed meeting point. It
## cannot track someone through town or cross a wall on their behalf.
const A:=preload("res://world/companions/adapter.gd")
const VIEW:=preload("res://world/companions/observations.gd")
const SALE:=preload("res://world/companions/display_purchase.gd")
const FIX:=preload("res://world/companions/fixtures.gd")
const REACH:=1.65
const NEARBY:=6.
const MOVED:=1.1


static func _stationary(viewer:Node3D,anchor:Vector3)->bool:
	if not is_instance_valid(viewer) or not viewer.is_inside_tree() or not anchor.is_finite():return false
	var gap:=viewer.global_position-anchor
	return Vector2(gap.x,gap.z).length_squared()<=MOVED*MOVED


static func _turn(run:RefCounted,op:Dictionary,viewer:Node3D)->Dictionary:
	var reach:=VIEW.player_reach(run.actor,viewer,REACH)
	if reach!="":return A.fail(reach)
	# The journey can already have left her with the normal rest timer.
	# Borrow just the gaze in that case. Neither replace nor renew that
	# timer, and never overwrite whoever moves her next.
	var nav:Node=run.actor.get_node_or_null("Navigator")
	if nav==null:return A.fail("unreachable")
	if nav.command_owner=="rest_after_command":
		op.focus_owner=nav.command_owner
	else:
		if not FIX.take(run.actor,viewer,op.key):return A.fail("busy")
		op.focus_owner=op.key
	if not FIX.work_at(run.actor,viewer,op.focus_owner):return A.fail("superseded")
	op.ready=run.service.now+.55
	return A.pending()


static func start(run:RefCounted,op:Dictionary)->Dictionary:
	var problem:=SALE.check_args(run,op)
	if problem!="":return A.fail(problem)
	if not run.spent and not run.order.get("collect",false):return A.fail("not_purchased")
	if run.order.get("delivered",false):return A.fail("already_done")
	var service:Node=run.service
	var viewer:Node3D=service.player()
	var reach:=VIEW.player_reach(run.actor,viewer,NEARBY)
	if reach!="":return A.fail(reach)
	op.hand_over=true
	op.where=viewer.global_position
	op.deadline=service.now+16.
	var gap:Vector3=run.actor.global_position-viewer.global_position
	if Vector2(gap.x,gap.z).length_squared()<=REACH*REACH:return _turn(run,op,viewer)
	if not run.spent or not _stationary(viewer,run.order.meeting):return A.fail("out_of_reach")
	if not service.allowed("company") or not service.allowed("perception"):return A.fail("permission_revoked")
	if not service.adapters.perception.visible_anchor(run.actor,viewer):return A.fail("out_of_sight")
	var token:String=run.view.issue("player",viewer,{})
	if token.is_empty():return A.fail("limit")
	op.walk={"key":op.key+"_walk","args":{"target":token},"tool":"approach"}
	run._debug("Handoff","Approaching the waiting player")
	var status:Dictionary=service.company.start(run,op.walk)
	if status.status!="ok":return status
	op.erase("walk")
	return _turn(run,op,viewer)


static func poll(run:RefCounted,op:Dictionary)->Dictionary:
	if not SALE.permitted(run):return A.fail("permission_revoked")
	var service:Node=run.service
	var viewer:Node3D=service.player()
	if not _stationary(viewer,op.where):return A.fail("out_of_reach")
	if op.has("walk"):
		if not service.allowed("company") or not service.allowed("perception"):return A.fail("permission_revoked")
		if not _stationary(viewer,run.order.meeting):return A.fail("out_of_reach")
		var status:Dictionary=service.company.poll(run,op.walk)
		if status.status!="ok":return status
		op.erase("walk")
		return _turn(run,op,viewer)
	if not FIX.work_at(run.actor,viewer,op.focus_owner):return A.fail("superseded")
	if service.now<op.ready:return A.pending()
	var issue:=SALE.deliver(run,op,REACH)
	release(run,op)
	return A.ok(true,"handed_over") if issue=="" else A.fail(issue)

static func release(run:RefCounted,op:Dictionary)->void:
	if not op.has("focus_owner"):return
	var owner:String=op.focus_owner
	op.erase("focus_owner")
	if owner==op.key:
		FIX.release(run.actor,owner)
		return
	if not is_instance_valid(run.actor):return
	FIX.clear_focus(run.actor,owner)
	var nav:Node=run.actor.get_node_or_null("Navigator")
	if nav!=null and nav.command_owner==owner and "face_point" in nav:nav.face_point=Vector3.INF
