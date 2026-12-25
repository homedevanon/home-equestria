extends RefCounted
## One physical checkout per borrower. The shelf is the source of truth
## even if a player or the sorting favour moves a copy during the walk.
const LIB := preload("res://world/books/book_library.gd")
const SHELF := preload("res://world/books/shelf_books.gd")
const AIM := preload("res://world/books/shelf_aim.gd")
const GLOW := preload("res://world/ui/interact_outline.gd")
const VIEW := preload("res://world/companions/observations.gd")
const TX := preload("res://world/companions/transactions.gd")
var service: Node
var pins := {}

func _init(owner: Node) -> void: service = owner

func loan(id: String) -> Dictionary:
	var row: Variant = service.transfers.records.get("book_loans",{}).get(id)
	if not row is Dictionary or row.get("holder")!=id or not row.get("item") is String: return {}
	if LIB.id_of(row.item)<0 or not row.get("copy") is String or not row.get("shelf") is String: return {}
	return row

func _access(id: String, slot: Node3D) -> bool:
	# Public stock and this reader's own address. Knowing where a library
	# stands doesn't reveal the contents of other residents' homes.
	if str(slot.get_meta("shelf_key","")).begins_with("golden_oak:"): return true
	var home: Node3D = service.home(id)
	return is_instance_valid(home) and (home.is_ancestor_of(slot) or home.has_method("contains") and home.contains(slot.global_position))

static func listed(slot: Node3D, item: String) -> bool:
	if not is_instance_valid(slot) or slot.is_queued_for_deletion() or not slot.is_inside_tree(): return false
	if not slot.visible or not slot.is_in_group("shelf_books") or not slot.is_in_group("shelf_slots"): return false
	if slot.has_meta("book_stack") and AIM.stack_slot(slot.get_parent(),false)!=slot: return false
	var key := str(slot.get_meta("shelf_key",""))
	return not key.is_empty() and slot.get_meta("item_id","")==item and LIB.shelf_item(key,str(slot.get_meta("shelf_initial",item)))==item

func find(id: String, pony: Node3D, item: String) -> Node3D:
	var nearest: Node3D
	var closest := INF
	if LIB.id_of(item)<0 or LIB.is_scroll(item): return null
	for slot: Node3D in service.get_tree().get_nodes_in_group(SHELF.edition_group(item)):
		if not listed(slot,item) or not _access(id,slot): continue
		var distance := pony.global_position.distance_squared_to(slot.global_position)
		if distance>=closest: continue
		var front := stance(slot,pony)
		if not front.is_finite() or not AIM._visible(slot,front+Vector3.UP*.86,AIM._face(slot)): continue
		nearest = slot
		closest = distance
	return nearest

## A clear line to the spine does not imply room for a body. Try
## several positions along the case, using the reader's real clearance.
static func clear_floor(pony: Node3D, at: Vector3) -> bool:
	var body: Variant = pony.get("profile")
	var shape := CylinderShape3D.new()
	shape.radius = float(body.radius) if body!=null else .31
	shape.height = float(body.clearance) if body!=null else 1.1
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform.origin = at+Vector3.UP*(shape.height*.5+.075)
	query.collision_mask = 1
	if pony is CollisionObject3D: query.exclude = [pony.get_rid()]
	return pony.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func stance(slot: Node3D, pony: Node3D) -> Vector3:
	var spine := AIM._face(slot)
	var normal := -slot.global_basis.x.normalized()
	var shelf := slot.get_parent() as Node3D
	var level := shelf.global_position.y
	if slot.has_meta("book_stack"):
		normal = pony.global_position-spine
		normal.y = 0.
		normal = normal.normalized()
		level = pony.global_position.y
	var axis := normal.cross(Vector3.UP)
	for depth: float in [.88,1.24,.68]:
		for offset: float in [0.,.44,-.44,.77,-.77]:
			var at := spine+normal*depth+axis*offset
			at.y = level
			var eye := at+Vector3.UP*.86
			if eye.distance_to(spine)>=1.8 or not clear_floor(pony,at) or not AIM._visible(slot,eye,spine): continue
			return at
	return Vector3.INF

func target(id: String, pony: Node3D, slot: Node3D, item: String, view: RefCounted) -> String:
	var front := stance(slot,pony)
	if not front.is_finite(): return ""
	var data := {"item":item,"front":front,"at":slot.global_position,"shelf":str(slot.get_meta("shelf_key","")),"generation":int(slot.get_meta("shelf_generation",0))}
	var handle: String = view.issue("copy",slot,data)
	if not handle.is_empty(): mark(id,slot,data)
	return handle

func valid(slot: Node3D, data: Dictionary) -> bool:
	return listed(slot,data.item) and slot.get_meta("shelf_key","")==data.shelf and int(slot.get_meta("shelf_generation",0))==data.generation and slot.global_position.is_equal_approx(data.at)

func _map(id: String, values: Array[Dictionary]) -> void:
	if not is_instance_valid(service) or not service.is_inside_tree() or not service.is_node_ready(): return
	for map: Node in service.get_tree().get_nodes_in_group("world_map_views"):
		if map.has_method("set_activity_markers"): map.set_activity_markers("reading_"+id,values)

func mark(id: String, slot: Node3D, data: Dictionary) -> void:
	clear(id)
	var title := str(LIB.book(data.item).get("title","Book")).left(48)
	var at := slot.global_position
	pins[id] = {"ref":weakref(slot),"data":data,"glow":false,"until":service.now+600.}
	_map(id,[{"id":"activity:reading_"+id,"name":"Book · "+title,"kind":"library","position":Vector2(at.x,at.z),"activity":"reading"}])
	service.hint.emit(id,"Shelf marked · "+title.left(26))
	_light(pins[id],slot)

func _light(pin: Dictionary, slot: Node3D) -> void:
	var visible := slot.is_visible_in_tree() and VIEW.near(slot,service.player(),5.)
	if visible==pin.glow: return
	pin.glow = visible
	GLOW.set_target(slot,.74 if visible else 0.)

func clear(id: String) -> void:
	var pin: Dictionary = pins.get(id,{})
	if pin.is_empty(): return
	pins.erase(id)
	_map(id,[])
	var slot: Node3D = pin.ref.get_ref()
	if slot!=null and pin.glow:
		for other: Dictionary in pins.values():
			if other.ref.get_ref()==slot and other.glow: return
		GLOW.set_target(slot,0.)

func tick(now: float) -> void:
	for id in pins.keys():
		var pin: Dictionary = pins[id]
		var slot: Node3D = pin.ref.get_ref()
		if now>pin.until or not valid(slot,pin.data) or not _access(id,slot):
			clear(id)
			continue
		_light(pin,slot)

func reachable(pony: Node3D, slot: Node3D) -> bool:
	var eye := pony.global_position+Vector3.UP*.86
	var front := AIM._face(slot)
	return eye.distance_to(front)<1.8 and AIM._visible(slot,eye,front)

func empty_slot(id: String, pony: Node3D) -> Node3D:
	var slot: Node3D = AIM.near(service.get_tree(),pony.global_position+Vector3.UP*.86,true,1.8).get("slot")
	return slot if slot!=null and _access(id,slot) and SHELF.current(slot,true) else null

func checkout(id: String, pony: Node3D, info: Dictionary, receipt: String) -> String:
	if info.is_empty() or not valid(info.node,info.data) or not SHELF.current(info.node,false): return "missing_copy"
	if not _access(id,info.node) or not reachable(pony,info.node): return "out_of_reach"
	var key: String = info.data.shelf
	var item: String = info.data.item
	var assign := func(records: Dictionary,_ctx: Dictionary,_bag: RefCounted) -> String:
		if not records.has("book_loans"): records.book_loans = {}
		if records.book_loans.has(id): return "no_space"
		records.book_loans[id] = {"copy":receipt,"holder":id,"shelf":key,"item":item}
		return ""
	var take := func(shelves: Dictionary) -> String:
		if not valid(info.node,info.data) or not SHELF.current(info.node,false) or (shelves.get(key) is bool and shelves[key]): return "missing_copy"
		shelves[key] = true
		return ""
	var error: String = service.transfers.commit(receipt,"checkout",assign,take)
	if error.is_empty():
		for who in pins.keys():
			if pins[who].ref.get_ref()==info.node: clear(who)
		SHELF.remove_copy(info.node)
	return error

func shelve(id: String, pony: Node3D, receipt: String) -> String:
	var held := loan(id)
	if held.has("lender"):return "return_to_lender"
	if held.is_empty() or held.has("placed"): return "missing_copy"
	var slot := empty_slot(id,pony)
	if slot==null or not reachable(pony,slot): return "no_space"
	var key := str(slot.get_meta("shelf_key",""))
	var release := func(records: Dictionary,_ctx: Dictionary,_bag: RefCounted) -> String:
		if records.get("book_loans",{}).get(id,{})!=held: return "target_changed"
		records.book_loans.erase(id)
		return ""
	var place := func(shelves: Dictionary) -> String:
		if not SHELF.current(slot,true): return "occupied"
		shelves[key] = held.item
		return ""
	var error: String = service.transfers.commit(receipt,"return_copy",release,place)
	if error.is_empty(): SHELF.place_copy(slot,held.item)
	return error
