extends Node
## One provider for nearby fixed controls. Grips always pass the existing offered-target
## commit and held-item ownership checks. The desktop ray stops at the first wall.
const TARGET := 1 << 27
const OWNER := preload("res://player/desktop_action_owner.gd")
const CHECKS := preload("res://world/food/banana_boxes.gd")
const GRIP := .147
const REACH := 2.625
var inventory: Node
var ball := SphereShape3D.new()

static func attach(ui: Node) -> void:
	if ui.has_node("FittingControls"): return
	var hands: Node = load("res://world/household/hands.gd").new()
	hands.name="FittingControls"
	hands.set("inventory",ui)
	ui.add_child(hands)

func _ready() -> void:
	ball.radius=GRIP
	add_to_group("house_controls")
	add_to_group("grab_providers")
	add_to_group("interaction_hint_sources")

static func use_at(tree: SceneTree, who: Node) -> bool:
	var controls:=tree.get_first_node_in_group(&"house_controls")
	if controls==null: return false
	return bool(controls.desktop_use(who))

func _enabled() -> bool:
	return is_instance_valid(inventory) and is_instance_valid(inventory.camera) and not get_tree().paused \
		and get_tree().has_group(&"fixed_controls") and CHECKS.allowed(inventory)

func _offer(item: StaticBody3D, point: Vector3, side: String, distance:float) -> Dictionary:
	if item==null or not item.has_meta("fixture_id"):return {}
	var room:=item.get_parent()
	if room==null or not room.has_method("prompt"):return {}
	var key:=str(item.get_meta("fixture_id"))
	var handle:=str(item.get_meta("handle",""))
	var action:=str(room.prompt(key,point,handle))
	if action.is_empty():return {}
	var label:=("[E] " if side=="desktop" else "Grip · ")+action
	return {"target":item,"room":room,"point":point,"collider":item,"distance":distance,
		"key":key,"handle":handle,"text":label,"outline":room.outline(key) if handle.is_empty() else room.drawers[key][handle].part.node,"visible_pick":true}

func aim() -> Dictionary:
	if not _enabled() or not inventory._desktop or inventory.hand_busy("desktop") or not OWNER.available(inventory):return {}
	return _ray(inventory.camera.global_transform,"desktop")

# Called only by the router when neither hand contact nor an existing
# pointing offer (food, drawings, books, loose objects) took precedence.
func pointed_offer(side:String,sample:Dictionary)->Dictionary:
	if not _enabled() or inventory._desktop or not sample.get("active",false):return {}
	if not sample.get("aim") is Transform3D:return {}
	var result:=_ray(sample.aim,side)
	if result.is_empty():return {}
	result.pointed=true
	result.requires_press=true
	return result

func _ray(pose:Transform3D,side:String)->Dictionary:
	var camera:Camera3D=inventory.camera
	if not pose.is_finite() or pose.basis.z.length_squared()<.01:return {}
	var start:=pose.origin
	var skips:Array[RID]=[]
	if inventory.player_body is CollisionObject3D:skips.append(inventory.player_body.get_rid())
	var q:=PhysicsRayQueryParameters3D.create(start,start-pose.basis.z.normalized()*REACH,3|TARGET,skips)
	var hit:=camera.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider is StaticBody3D or int(hit.collider.collision_layer)&TARGET==0:return {}
	if side!="desktop":
		# A controller near a wall cannot reach a latch on its far side.
		if camera.global_position.distance_to(start)>1.42:return {}
		if not _clear(camera,camera.global_position,hit.position,hit.collider):return {}
	return _offer(hit.collider,hit.position,side,start.distance_to(hit.position))

func interaction_hint() -> Dictionary:
	if not is_instance_valid(inventory) or not inventory._desktop:return {}
	return aim()

func desktop_use(who: Node) -> bool:
	if not is_instance_valid(inventory) or (is_instance_valid(who) and is_instance_valid(inventory.player_body) and inventory.player_body!=who):return false
	var hand:=aim()
	if hand.is_empty():return false
	return bool(hand.room.use_control(hand.key,inventory,"desktop",hand.point,hand.handle))

func _clear(camera: Camera3D, from: Vector3, to: Vector3, piece: StaticBody3D) -> bool:
	if not from.is_finite() or not to.is_finite():return false
	if from.distance_squared_to(to)<.00001:return true
	var skips:Array[RID]=[piece.get_rid()]
	if inventory.player_body is CollisionObject3D:skips.append(inventory.player_body.get_rid())
	var q:=PhysicsRayQueryParameters3D.create(from,to,1,skips)
	q.hit_from_inside=true
	return camera.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if not _enabled() or not sample.get("active",false):return {}
	var pose:Transform3D=sample.get("pose",sample.get("aim",Transform3D.IDENTITY))
	var point:Vector3=sample.get("grip_position",pose.origin)
	if not point.is_finite() or not pose.is_finite() or absf(pose.basis.determinant())<.0001:return {}
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=ball
	query.collision_mask=TARGET
	query.transform=Transform3D(Basis.IDENTITY,point)
	var hit:Dictionary={}
	var best:=GRIP
	var camera:Camera3D=inventory.camera
	for shape:Dictionary in camera.get_world_3d().direct_space_state.intersect_shape(query,12):
		var piece:=shape.collider as StaticBody3D
		if piece==null or not piece.has_meta("fixture_id"):continue
		var id:=piece.shape_find_owner(shape.shape)
		var target:=piece.shape_owner_get_owner(id) as CollisionShape3D
		if target==null or not target.shape is BoxShape3D:continue
		var half:Vector3=target.shape.size*.5
		var closest:=target.to_global(target.to_local(point).clamp(-half,half))
		var gap:=point.distance_to(closest)
		if gap>=best or not _clear(camera,point,closest,piece):continue
		if camera.global_position.distance_to(closest)<3.0 and not _clear(camera,camera.global_position,closest,piece):continue
		var offer:=_offer(piece,closest,side,gap)
		if not offer.is_empty():
			hit=offer
			best=gap
	return hit

func grab_take(side: String, selected: Dictionary, sample: Dictionary) -> bool:
	if not is_instance_valid(selected.get("target")) or not is_instance_valid(selected.get("room")):return false
	var live:=pointed_offer(side,sample) if selected.get("pointed",false) else grab_offer(side,sample)
	if live.get("target")!=selected.target or live.get("handle","")!=selected.get("handle",""):return false
	var ok:=bool(selected.room.use_control(selected.key,inventory,side,live.point,live.handle))
	if ok and inventory.has_method("_haptic"):inventory._haptic(side)
	return ok

