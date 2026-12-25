extends RefCounted
## A checked-out book can rest on a surface without going back on a
## shelf. Its checkout remains the only owner. Placement stores only
## a home-relative pose and a measured surface key beside that checkout.
const BOOK:=preload("res://world/books/book_item.gd")
const QUERY:=preload("res://world/companions/surface_query.gd")
const SHOW:=preload("res://world/companions/displays.gd")
const STORE:=preload("res://world/inventory/inventory_store.gd")
const TX:=preload("res://world/companions/transactions.gd")
const VIEW:=preload("res://world/companions/observations.gd")
var service:Node
var placed:={}
var _next:=0.


func _init(owner:Node)->void:service=owner


func _loan(id:String)->Dictionary:return service.adapters.reading.copies.loan(id)


func _body(id:String)->StaticBody3D:
	return placed[id].get_ref() if placed.has(id) else null


func _clear(id:String)->void:
	var book:=_body(id)
	if is_instance_valid(book):
		book.hide()
		book.collision_layer=0
		book.queue_free()
	placed.erase(id)


func reset()->void:
	for id:String in placed.keys():_clear(id)
	_next=0.


static func _test(s:Dictionary,pose:Transform3D,except:Array[RID]=[])->String:
	var box:=QUERY.book_bounds()
	for candidate:Transform3D in QUERY.footprint(s,box,true):
		if candidate.origin.distance_squared_to(pose.origin)<.000001 and candidate.basis.is_equal_approx(pose.basis):return QUERY.box_clear(s,pose,box,except)
	return "too_narrow"


static func _reachable(pony:Node3D,point:Vector3)->bool:
	var eye:=pony.global_position+Vector3.UP*.9
	if not point.is_finite() or eye.distance_to(point)>QUERY.REACH:return false
	var ray:=PhysicsRayQueryParameters3D.create(eye,point+Vector3.UP*.019,1)
	return pony.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _support(home:Node3D,display:RefCounted,drop:Dictionary)->Dictionary:
	var shape_id:String=drop.get("key","") if drop.get("key") is String else ""
	if shape_id.is_empty() or not is_instance_valid(home):return {}
	for part:Dictionary in display._frames(home):
		for holder:CollisionShape3D in SHOW.shapes(part.node):
			var s:=SHOW._shape(home,holder,part.kind)
			if s.get("key")==shape_id:return s
	return {}


func _restore(id:String,record:Dictionary)->void:
	var home:Node3D=service.home(id)
	var old:=_body(id)
	var spot:Variant=record.get("placed")
	if not spot is Dictionary or not STORE.valid_pose(spot.get("pose")) or not is_instance_valid(home) or not home.has_method("place_id") or home.place_id()!=spot.get("home"):
		_clear(id)
		return
	if not VIEW.near(home,service.player(),50.) and not VIEW.near(home,service.actor(id),19.):
		_clear(id)
		return
	var pose:Transform3D=SHOW.frame(home)*STORE.decode_pose(spot.pose)
	if pose.basis.y.dot(Vector3.UP)<.999 or not home.contains(pose.origin):
		_clear(id)
		return
	var display:RefCounted=service.adapters.keepsakes.display
	if is_instance_valid(old) and not old.is_queued_for_deletion() and old.get_parent()==home and old.get_meta("copy")==record.copy and old.global_transform.is_equal_approx(pose):
		var holder:CollisionShape3D=old.get_meta("book_support").get_ref()
		if is_instance_valid(holder) and holder.is_inside_tree() and not holder.is_queued_for_deletion():
			var s:=SHOW._shape(home,holder,str(old.get_meta("book_kind")))
			if s.get("key")==spot.get("key") and _test(s,pose,[old.get_rid()]).is_empty():return
	_clear(id)
	var top:=_support(home,display,spot)
	if top.is_empty() or not _test(top,pose).is_empty():return
	var body:=StaticBody3D.new()
	body.name="CheckedOutBook"
	body.collision_layer=SHOW.GOODS.ITEM_LAYER
	body.collision_mask=0
	body.set_meta("copy",record.copy)
	body.set_meta("book_support",weakref(top.shape))
	body.set_meta("book_kind",top.kind)
	var model:=BOOK.build(body,record.item,BOOK.SIZE)
	var box:=model.get_aabb()
	model.position=-box.get_center()+Vector3.UP*(box.size.y*.5-.007)
	var collision:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=box.size
	collision.shape=shape
	collision.position=Vector3.UP*(box.size.y*.5-.007)
	body.add_child(collision)
	home.add_child(body)
	body.global_transform=pose
	placed[id]=weakref(body)


func tick(now:float)->void:
	if now<_next:return
	_next=now+1.4
	var ledger:Variant=service.transfers.records.get("book_loans",{})
	if not ledger is Dictionary:return
	for id:String in placed.keys():
		if not ledger.has(id):_clear(id)
	for id:Variant in ledger:
		if not id is String:continue
		var row:=_loan(id)
		if row.has("placed") or placed.has(id):_restore(id,row)


func locate(run:RefCounted)->String:
	var loan:=_loan(run.id)
	if loan.is_empty() or BOOK.LIBRARY.is_scroll(loan.item):return ""
	var node:Node3D=run.actor
	var data:={"copy":loan.copy,"item":loan.item,"placed":loan.has("placed")}
	if data.placed:
		_restore(run.id,loan)
		var body:=_body(run.id)
		if not is_instance_valid(body):return ""
		var home:Node3D=service.home(run.id)
		var shape:CollisionShape3D=body.get_meta("book_support").get_ref()
		var top:=SHOW._shape(home,shape,str(body.get_meta("book_kind")))
		if top.is_empty() or not QUERY.visible(run.actor,top):return ""
		var front:Vector3=service.adapters.keepsakes.display._stand(run.actor,top)
		if not front.is_finite():return ""
		data.front=front
		data.at=body.global_position
		node=body
	return run.view.issue("loan",node,data)


func matches(run:RefCounted,info:Dictionary)->bool:
	if info.is_empty() or info.get("kind")!="loan":return false
	var loan:=_loan(run.id)
	if loan.get("copy")!=info.data.copy or loan.get("item")!=info.data.item or loan.has("placed")!=info.data.placed:return false
	return info.node==_body(run.id) and info.node.global_position.is_equal_approx(info.data.at) if info.data.placed else info.node==run.actor


func _remember(run:RefCounted)->void:
	if not service.allowed("perception"):return
	var copy:=_loan(run.id)
	if copy.is_empty():return
	var set_down:=copy.has("placed")
	# This is the outcome of the pony's own transfer, including when
	# the cover subsequently passes behind the edge of the table.
	var info:={"kind":"loan","node":run.actor,"data":{"copy":copy.copy}}
	var report:={"kind":"book","owner":"library" if str(copy.shelf).begins_with("golden_oak:") else "home",
		"borrowed":true,"held":not set_down,"state":"placed" if set_down else "carried"}
	service.adapters.perception.journal.record(run,info,report)


func put(run:RefCounted,op:Dictionary)->String:
	if not service.allowed("keepsakes"):return "unavailable"
	var item:Dictionary=run.view.resolve(op.args.item,"loan")
	if not matches(run,item) or item.data.placed:return "missing_copy"
	var target:Dictionary=run.view.resolve(op.args.target,"surface")
	if target.is_empty() or target.data.get("loan")!=item.data.copy:return "target_changed"
	if service.adapters.reading.readers.sessions.has(run.id):return "busy"
	var home:Node3D=service.home(run.id)
	if not is_instance_valid(home) or not home.contains(run.actor.global_position+Vector3.UP*.09):return "away"
	var s:=SHOW._shape(home,target.node,target.data.kind)
	if s.is_empty() or s.key!=target.data.key or s.home!=target.data.home or not s.top.is_equal_approx(target.data.top):return "target_changed"
	if not QUERY.visible(run.actor,s):return "out_of_sight"
	var box:=QUERY.book_bounds()
	var issue:="too_narrow"
	for pose:Transform3D in QUERY.footprint(s,box,true):
		if not _reachable(run.actor,pose.origin):
			if issue!="occupied":issue="out_of_reach"
			continue
		var why:=QUERY.box_clear(s,pose,box)
		if why!="":
			if issue!="occupied":issue=why
			continue
		var stage:=func(records:Dictionary,_context:Dictionary,_bag:RefCounted)->String:
			var row:Dictionary=records.get("book_loans",{}).get(run.id,{})
			if row.get("copy")!=item.data.copy or row.has("placed") or not matches(run,item):return "target_changed"
			if _test(s,pose)!="":return "occupied"
			row.placed={"key":s.key,"home":s.home,"pose":STORE.encode_pose(SHOW.frame(home).affine_inverse()*pose)}
			return ""
		var status:String=service.transfers.commit(TX.key(),"put_copy",stage)
		if status=="":
			_restore(run.id,_loan(run.id))
			_remember(run)
		return status
	if service.allowed("perception"):service.adapters.perception.finding(run,target)
	return issue


func take(run:RefCounted,op:Dictionary)->String:
	if not service.allowed("keepsakes"):return "unavailable"
	var token:Dictionary=run.view.resolve(op.args.item,"loan")
	if not matches(run,token) or not token.data.placed:return "missing_copy"
	if not _reachable(run.actor,token.data.at):return "out_of_reach"
	var stage:=func(records:Dictionary,_context:Dictionary,_bag:RefCounted)->String:
		var row:Dictionary=records.get("book_loans",{}).get(run.id,{})
		if row.get("copy")!=token.data.copy or not row.has("placed") or not matches(run,token):return "target_changed"
		row.erase("placed")
		return ""
	var status:String=service.transfers.commit(TX.key(),"take_copy",stage)
	if status=="":
		_clear(run.id)
		_remember(run)
	return status
