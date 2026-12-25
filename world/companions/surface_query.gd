extends RefCounted
## A physical candidate, not a grant. Discover a table by its real collider
## or a registered ledge. Keep the measurement with the exact surface handle.
const DISPLAY := preload("res://world/companions/displays.gd")
const VIEW := preload("res://world/companions/observations.gd")
const FOOD := preload("res://world/food/food_interaction.gd")
const BOOK:=preload("res://world/books/book_item.gd")
const KINDS := ["any","table","counter","sill","sideboard","shelf"]
const SIZES := {"cup":Vector3(.10,.16,.10),"plate":Vector3(.29,.09,.29),"book":BOOK.SIZE,"small":Vector3(.07,.12,.07)}
const SAMPLE := [Vector3.ZERO,Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]
const REACH := 1.92


static func measure(run: RefCounted, args: Dictionary) -> Dictionary:
	if not args.has("item"):
		if args.get("fit")=="book":return {"bounds":book_bounds(),"rect":true}
		var size: Vector3=SIZES.get(args.get("fit","cup"),Vector3.ZERO)
		return {"bounds":AABB(Vector3(-size.x*.5,0.,-size.z*.5),size)}
	var info: Dictionary = run.view.resolve(args.item)
	if info.is_empty(): return {}
	match info.kind:
		"loan":
			if not run.service.allowed("reading"):return {}
			var cover:RefCounted=run.service.adapters.reading.cover
			if not cover.matches(run,info):return {}
			return {"bounds":book_bounds(),"loan":info.data.copy,"rect":true}
		"vase":
			if not run.service.allowed("keepsakes"): return {}
			var row:Dictionary=run.service.adapters.keepsakes._owned(run,args.item)
			if row.is_empty() or not DISPLAY.TX.valid_art(row.id):return {}
			return {"bounds":DISPLAY.POT.measure(DISPLAY.CODE.shape(row.id)),"item":row.id}
		"food":
			if not FOOD.has(info.data.item): return {}
			var rect := FOOD.item_bounds(info.data.item)
			rect.position.y=0.
			return {"bounds":rect}
		"book","copy":
			return {"bounds":book_bounds(),"rect":true}
	return {}


static func _kind(holder: CollisionShape3D) -> String:
	var node: Node=holder
	for i in 5:
		if node==null:break
		var tag:=str(node.get_meta("furniture",""))
		if DISPLAY.KINDS.has(tag):return DISPLAY.KINDS[tag]
		var action:=str(node.get_meta("action",""))
		if DISPLAY.KINDS.has(action):return DISPLAY.KINDS[action]
		var named:=str(node.name).to_lower()
		if named.contains("tabletop") or named.begins_with("tablebrassrim"): return "table"
		if named.begins_with("countertop"): return "counter"
		if named.begins_with("windowsill"): return "sill"
		node=node.get_parent()
	return ""


## A furnished object can suggest a measurement only if it actually
## exposes a visible collider the existing surface owner can measure.
## No placement, fit, vacancy, reach or borrowing rights are inferred.
static func can_measure(pony:Node3D,fixture:Node3D,kind:String)->bool:
	if kind not in KINDS or kind=="any" or not fixture.is_visible_in_tree():return false
	var checked:=0
	for j in mini(12,fixture.get_child_count()):
		var body:Node=fixture.get_child(j)
		if body is CollisionShape3D:body=fixture
		if not body is StaticBody3D or not body.is_visible_in_tree():continue
		for k in mini(12,body.get_child_count()):
			var holder:=body.get_child(k) as CollisionShape3D
			if holder==null:continue
			if checked>=6:return false
			checked+=1
			if _kind(holder)!=kind:continue
			var s:=DISPLAY._shape(null,holder,kind)
			if s.is_empty() or s.top.y-pony.global_position.y<.25 or s.top.y-pony.global_position.y>1.65:continue
			if visible(pony,s):return true
		if body==fixture:break
	return false


static func _public(pony: Node3D, kind: String, display: RefCounted, places: Array) -> void:
	var probe:=PhysicsShapeQueryParameters3D.new()
	var volume:=BoxShape3D.new()
	volume.size=Vector3(10.,1.6,10.)
	probe.shape=volume
	probe.transform.origin=pony.global_position+Vector3.UP*.94
	probe.collision_mask=1
	var space:=pony.get_world_3d().direct_space_state
	var seen:={}
	for row:Dictionary in space.intersect_shape(probe,96):
		var body:=row.collider as StaticBody3D
		if body==null or not body.is_visible_in_tree():continue
		var holder:=body.shape_owner_get_owner(body.shape_find_owner(row.shape)) as CollisionShape3D
		if not is_instance_valid(holder) or seen.has(holder):continue
		seen[holder]=true
		var label:=_kind(holder)
		if label.is_empty() or (kind!="any" and label!=kind):continue
		var s:=DISPLAY._shape(null,holder,label)
		if s.is_empty() or s.top.y-pony.global_position.y>1.65 or s.top.y-pony.global_position.y<.25:continue
		s.front=display._stand(pony,s)
		if not s.front.is_finite():continue
		VIEW.rank(places,s,pony.global_position.distance_to(s.top))


static func visible(pony: Node3D, s: Dictionary) -> bool:
	var eye:Vector3=pony.listen_point() if pony.has_method("listen_point") else pony.global_position+Vector3.UP*.9
	if eye.distance_squared_to(s.top)>100.:return false
	var hit:=pony.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye,s.top+Vector3.UP*.065,1))
	return hit.is_empty() or hit.collider==s.body and hit.position.distance_to(s.top)<.12


static func book_bounds()->AABB:
	var size:AABB=BOOK.BINDING.get_item_mesh(0).get_aabb()
	return AABB(Vector3(-size.size.x*.5,0.,-size.size.z*.5),size.size)


## A rectangular volume may be turned through a quarter turn on a
## narrow ledge. Measure exactly the poses the placement will attempt.
static func footprint(s:Dictionary,box:AABB,rect:bool)->Array:
	var poses:=[]
	var gap:float=minf(s.width,s.depth)*.24
	for orientation:int in (2 if rect else 1):
		var basis:Basis=s.basis*Basis(Vector3.UP,PI*.5*orientation)
		var half_w:float=box.size.x*.5 if orientation==0 else box.size.z*.5
		var half_d:float=box.size.z*.5 if orientation==0 else box.size.x*.5
		if not rect:
			half_w=maxf(half_w,half_d)
			half_d=half_w
		for dir:Vector3 in SAMPLE:
			var edge:=Vector2(absf(dir.x*gap)+half_w+.006,absf(dir.z*gap)+half_d+.006)
			if edge.x>s.width*.5 or edge.y>s.depth*.5:continue
			if rect and s.round and edge.length()>minf(s.width,s.depth)*.5:continue
			poses.append(Transform3D(basis,s.top+Vector3.UP*.008+s.basis*dir*gap))
	return poses


static func box_clear(s:Dictionary,pose:Transform3D,box:AABB,except:Array[RID]=[])->String:
	var space:PhysicsDirectSpaceState3D=s.body.get_world_3d().direct_space_state
	if not DISPLAY.GOODS._clear(space,pose,box,except):return "occupied"
	for x:float in [-.5,.5]:
		for z:float in [-.5,.5]:
			var p:=pose*Vector3(box.size.x*x,0.,box.size.z*z)
			var hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*.03,p-Vector3.UP*.045,1,except))
			if hit.get("collider")!=s.body or hit.normal.y<.98 or absf(hit.position.y-s.top.y)>.009:return "unsupported"
	return ""


static func fit(pony: Node3D, display: RefCounted, s: Dictionary, box: AABB, rect:=false) -> Dictionary:
	var poses:=footprint(s,box,rect)
	var height:float=s.top.y-pony.global_position.y
	var report:={"kind":"surface","type":s.kind,"width":s.width,"depth":s.depth,"height":height,
		"distance":pony.global_position.distance_to(s.top),"visible":true,"supported":true,
		"fits":not poses.is_empty(),"usable":false,"free":false,"occupied":false,"reachable":false}
	var relative:Vector3=s.top-pony.global_position
	var lateral:=relative.dot(pony.global_basis.x.normalized())
	report.side="left" if lateral<-.35 else "right" if lateral>.35 else "ahead" if relative.dot(pony.global_basis.z)<0. else "behind"
	if not report.fits: return report
	var space:=pony.get_world_3d().direct_space_state
	for pose:Transform3D in poses:
		var why:String=box_clear(s,pose,box) if rect else display.check_pose(s,pose,box)
		if not why.is_empty():
			if why=="occupied": report.occupied=true
			continue
		report.free=true
		report.occupied=false
		# Can reach this spot from a real adjacent standing position, even
		# when the pony still needs to walk there.
		var eye:Vector3=s.front+Vector3.UP*.9
		if eye.distance_to(pose.origin)>REACH:continue
		var wall:=space.intersect_ray(PhysicsRayQueryParameters3D.create(eye,pose.origin+Vector3.UP*box.size.y*.6,1))
		if wall.is_empty() or wall.collider==s.body:
			report.reachable=true
			report.usable=true
			break
	return report


static func query(run: RefCounted, args: Dictionary, all: bool) -> Dictionary:
	var service:Node=run.service
	if not service.allowed("keepsakes"):return {"reason":"unavailable"}
	var measure_row:=measure(run,args)
	if measure_row.is_empty():return {"reason":"missing_item"}
	var display:RefCounted=service.adapters.keepsakes.display
	var pony:Node3D=run.actor
	var home:Node3D=service.home(run.id)
	if not is_instance_valid(home) or not home.has_method("place_id") or not home.contains(pony.global_position+Vector3.UP*.09):home=null
	var kind:String=args.get("kind","any")
	var near:String=args.get("near","here")
	var places: Array=[]
	if home!=null: places=display.find(home,pony,{"near":near,"only":kind})
	elif not measure_row.has("item") and near=="here":_public(pony,kind,display,places)
	var tags: Array=[]
	var failure:="no_space"
	var rejected:={}
	var reason:=""
	for s:Dictionary in places:
		if not visible(pony,s): continue
		var report:=fit(pony,display,s,measure_row.bounds,measure_row.get("rect",false))
		if not all and not report.usable:
			if rejected.is_empty() and args.get("mode")=="measure":
				rejected=s
				reason="occupied" if report.occupied else "too_narrow" if not report.fits else "no_space"
			if report.occupied:failure="occupied"
			elif not report.fits and failure!="occupied":failure="too_narrow"
			continue
		var data:={"kind":s.kind,"key":s.key,"top":s.top,"home":s.home,"front":s.front,"item":measure_row.get("item",""),"bounds":measure_row.bounds}
		if measure_row.has("loan"):data.loan=measure_row.loan
		if measure_row.get("rect",false):data.rect=true
		var tag:String=run.view.issue("surface",s.shape,data)
		if tag.is_empty():break
		tags.append(tag)
		if not all:break
	if tags.is_empty() and not rejected.is_empty():
		# A negative measurement carries no stance. Walking over works one
		# out again. It is never a seat or permission to place something.
		var data:={"kind":rejected.kind,"key":rejected.key,"top":rejected.top,"home":rejected.home,"item":measure_row.get("item",""),"bounds":measure_row.bounds,"reason":reason}
		if measure_row.has("loan"):data.loan=measure_row.loan
		if measure_row.get("rect",false):data.rect=true
		var tag:String=run.view.issue("measurement",rejected.shape,data)
		if tag.is_empty():return {"reason":"limit"}
		return {"handles":[tag],"reason":reason}
	return {"handles":tags,"reason":"found" if not tags.is_empty() else failure}


static func stance(run:RefCounted,info:Dictionary)->Vector3:
	if not run.service.allowed("keepsakes") or not info.data.has("top") or not info.node is CollisionShape3D:return Vector3.INF
	var home:Node3D=run.service.home(run.id) if not str(info.data.get("home","")).is_empty() else null
	var s:=DISPLAY._shape(home,info.node,info.data.kind)
	if s.is_empty() or s.key!=info.data.key or not s.top.is_equal_approx(info.data.top) or not visible(run.actor,s):return Vector3.INF
	return run.service.adapters.keepsakes.display._stand(run.actor,s)


static func inspect(run: RefCounted, info: Dictionary) -> Dictionary:
	if not run.service.allowed("keepsakes") or not info.data.has("top") or not info.node is CollisionShape3D:return {}
	var home:Node3D=run.service.home(run.id) if not str(info.data.get("home","")).is_empty() else null
	if home!=null and not home.contains(run.actor.global_position+Vector3.UP*.09):return {}
	var s:=DISPLAY._shape(home,info.node,info.data.kind)
	if s.is_empty() or s.key!=info.data.key or s.home!=info.data.home or not s.top.is_equal_approx(info.data.top) or not visible(run.actor,s):return {}
	var box:AABB=info.data.get("bounds",AABB(Vector3(-.05,0.,-.05),SIZES.cup))
	if info.data.has("loan"):
		if not run.service.allowed("reading") or run.service.adapters.reading.copies.loan(run.id).get("copy")!=info.data.loan:return {}
		box=book_bounds()
	var item:String=info.data.get("item","")
	if not item.is_empty():
		if not DISPLAY.TX.valid_art(item):return {}
		box=DISPLAY.POT.measure(DISPLAY.CODE.shape(item))
	var display:RefCounted=run.service.adapters.keepsakes.display
	s.front=display._stand(run.actor,s)
	if not s.front.is_finite():return {}
	return fit(run.actor,display,s,box,info.data.get("rect",false))
