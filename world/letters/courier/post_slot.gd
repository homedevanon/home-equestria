extends RefCounted
## A surveyed mail slot is a public deposit point. It never exposes
## another sender's mail or grants access to anyone's private box.
const GROUP := &"public_letter_slots"
const DISTANCE := 2.4
const REACH := .25


static func install(item:StaticBody3D,slot:Variant)->void:
	if not slot is Array or slot.size()!=3:return
	var place:=Vector3(slot[0],slot[1],slot[2])
	if not place.is_finite():return
	item.set_meta("letter_slot",place)
	item.add_to_group(GROUP)


static func _visible(ui:Node,slot:Node3D,from:Vector3,to:Vector3)->bool:
	var q:=PhysicsRayQueryParameters3D.create(from,to,1|2)
	var except:Array[RID]=[]
	if ui.player_body is CollisionObject3D:except.append(ui.player_body.get_rid())
	q.exclude=except
	q.hit_from_inside=true
	var hit:=slot.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.collider==slot


static func target(ui:Node,side:String)->Node3D:
	if not is_instance_valid(ui) or not ui.is_inside_tree() or not ui.get_tree().has_group(GROUP):return null
	var eye:Camera3D=ui.get("camera")
	if not is_instance_valid(eye) or not eye.is_inside_tree() or not eye.global_transform.is_finite():return null
	if is_instance_valid(ui.player_body) and ui.player_body.get("controls_locked")==true:return null
	var sample:Dictionary={}
	var hand:=Vector3.INF
	if side!="desktop":
		if side not in ["left","right"]:return null
		sample=ui.hand_sample(side)
		if not sample.get("active",false):return null
		var pose:Transform3D=sample.get("pose",Transform3D.IDENTITY)
		hand=sample.get("grip_position",pose.origin)
		if not hand.is_finite() or hand.distance_to(eye.global_position)>1.42:return null
	var found:Node3D
	for slot:Node3D in ui.get_tree().get_nodes_in_group(GROUP):
		if slot.is_queued_for_deletion() or not slot.is_visible_in_tree() or slot.get_world_3d()!=eye.get_world_3d():continue
		var centre:Vector3=slot.to_global(slot.get_meta("letter_slot"))
		if not centre.is_finite() or centre.distance_to(eye.global_position)>DISTANCE:continue
		var local:=slot.to_local(eye.global_position)
		if local.z<float(slot.get_meta("letter_slot").z):continue
		if side=="desktop":
			var along:=slot.global_basis.inverse()*(-eye.global_basis.z)
			if along.z>=-.001:continue
			var letter:Vector3=slot.get_meta("letter_slot")
			var at:=local+along*((letter.z-local.z)/along.z)
			if absf(at.x-letter.x)>.49 or absf(at.y-letter.y)>.151:continue
			centre=slot.to_global(at)
		else:
			var letter:Vector3=slot.get_meta("letter_slot")
			var v:=slot.to_local(hand)-letter
			if v.z<-.057 or (v-Vector3(clampf(v.x,-.422,.422),0.,0.)).length()>REACH:continue
			if not _visible(ui,slot,hand,centre):continue
		if not _visible(ui,slot,eye.global_position,centre):continue
		if found!=null:return null
		found=slot
	return found
