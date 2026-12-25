extends RefCounted
## Candidates come from authored furniture and registered physical ledges.
## Their measured footprint, current support and room are checked again
## at hand height. Nothing else on the surface is ever moved.
const GOODS := preload("res://world/mechanics/gifts/belongings.gd")
const STORE := preload("res://world/inventory/inventory_store.gd")
const VIEW := preload("res://world/companions/observations.gd")
const TX := preload("res://world/companions/transactions.gd")
const POT := preload("res://world/pottery/vase.gd")
const CODE := preload("res://world/pottery/vase_code.gd")
const SIZES := preload("res://world/companions/book_loans.gd")
const KINDS := {"sideboard":"sideboard","dresser":"sideboard","window_sill":"sill","windowsill":"sill",
	"coffee-table":"table","round-cafe-table":"table","writing-desk":"table","dining-table":"table",
	"bedside-table":"table","counter":"counter","table":"table","round":"table","display_shelf":"shelf","sill":"sill"}
var service: Node
var models := {}
var held := {}
var _check_at := 0.

func _init(owner: Node) -> void: service=owner

static func frame(home: Node3D) -> Transform3D:
	return Transform3D(home.global_basis.orthonormalized(),home.global_position)

func belongings(id: String) -> Array:
	var context: Node = service.game.get("world_context")
	if not is_instance_valid(context) or not context.get("state") is Dictionary: return []
	var all: Variant = context.state.get(TX.KEY,{})
	if not all is Dictionary or not all.get(id) is Array: return []
	var vases := []
	for row in all[id]:
		if row is Dictionary and CODE.valid(str(row.get("id",""))): vases.append(row)
	return vases

func entry(id: String, serial: String) -> Dictionary:
	for row: Dictionary in belongings(id):
		if TX.instance(row.id)==serial: return row
	return {}

static func shapes(node:Node3D)->Array:
	if node is CollisionShape3D:return [node]
	return node.find_children("*","CollisionShape3D",true,false)


func _frames(home: Node3D) -> Array:
	var result := []
	for group in ["house_furniture","companion_surfaces"]:
		for part: Node3D in home.get_tree().get_nodes_in_group(group):
			if not is_instance_valid(part) or not part.is_inside_tree() or part.is_queued_for_deletion(): continue
			var tag := str(part.get_meta("furniture",""))
			if not KINDS.has(tag) or part.has_meta("occupied_top") or not part.is_visible_in_tree(): continue
			if not home.is_ancestor_of(part) and (not VIEW.near(home,part,19.) or not home.contains(part.global_position+Vector3.UP*.15)): continue
			result.append({"node":part,"kind":KINDS[tag],"tag":tag})
	for room: Node3D in home.get_tree().get_nodes_in_group("furnished_spaces"):
		if not room.get("rows") is Dictionary or not room.get("items") is Dictionary: continue
		if room.get("addr")!=home.place_id(): continue
		for key in room.rows:
			var kind: String = room.rows[key].get("action","")
			if KINDS.has(kind) and is_instance_valid(room.items.get(key)): result.append({"node":room.items[key],"kind":KINDS[kind],"tag":kind})
	return result

## Only actual dining furniture in this home. A surface can be a good
## place to put a vase without being an appropriate place for food.
## An already stationary cook needs no standing point at the far edge.
func meal_tops(home: Node3D, eye: Vector3, key := "") -> Array:
	var ranked := []
	if not is_instance_valid(home) or not home.has_method("place_id"): return ranked
	var seen := {}
	for part: Dictionary in _frames(home):
		if part.tag not in ["coffee-table","round-cafe-table","dining-table","table","round","sideboard"]: continue
		if part.node.has_meta("occupied_top") or part.node in seen: continue
		seen[part.node] = true
		if part.node.global_position.distance_squared_to(eye)>16.: continue
		for shape: CollisionShape3D in shapes(part.node):
			var s := _shape(home,shape,part.kind)
			if s.is_empty() or minf(s.width,s.depth)<.15 or not key.is_empty() and s.key!=key: continue
			if absf(s.top.y-eye.y)>.54 or not home.contains(s.top): continue
			var distance := eye.distance_to(s.top)
			if distance>1.92+minf(1.5,Vector2(s.width,s.depth).length()*.5): continue
			s.furniture = part.node
			VIEW.rank(ranked,s,distance)
	return ranked


func _windows(home: Node3D) -> Array[Vector3]:
	var locations: Array[Vector3] = []
	for owner: Node in [home,home.get_parent()]:
		for box in owner.get_meta("window_glass_boxes",[]):
			if box is AABB: locations.append(box.get_center())
	for room in home.get_tree().get_nodes_in_group("furnished_spaces"):
		if room.get("addr")!=home.place_id() or not room.get("rows") is Dictionary: continue
		for key in room.rows:
			if room.rows[key].get("action")=="window" and is_instance_valid(room.items.get(key)):
				locations.append(room.items[key].global_position)
	for node in home.find_children("*","Node3D",true,false):
		if node.has_meta("window_centre") and node.get_meta("window_centre") is Vector3:
			locations.append(node.get_parent_node_3d().to_global(node.get_meta("window_centre")))
	return locations

static func _shape(home: Node3D, surface: CollisionShape3D, kind: String) -> Dictionary:
	var body := surface.get_parent() as StaticBody3D
	if not is_instance_valid(body) or surface.disabled or not (body.collision_layer&1): return {}
	var dims: Vector3
	var round_top := false
	if surface.shape is BoxShape3D: dims = surface.shape.size
	elif surface.shape is CylinderShape3D:
		dims = Vector3(2.*surface.shape.radius,surface.shape.height,2.*surface.shape.radius)
		round_top = true
	else: return {}
	var basis := surface.global_basis.orthonormalized()
	if basis.y.dot(Vector3.UP)<.98: return {}
	dims *= surface.global_basis.get_scale().abs()
	var top := surface.global_position+Vector3.UP*dims.y*.5
	var local := frame(home).affine_inverse()*top if home!=null else top
	var key := "%s_%d_%d_%d"%[kind,roundi(local.x*100),roundi(local.y*100),roundi(local.z*100)]
	return {"body":body,"shape":surface,"kind":kind,"key":key,"home":str(home.place_id()) if home!=null else "",
		"top":top,"basis":basis,"width":dims.x,"depth":dims.z,"round":round_top}

func _stand(pony: Node3D, surface: Dictionary) -> Vector3:
	var best := Vector3.INF
	var nearest := INF
	var axes: Basis = surface.basis
	for toward: Vector3 in [axes.z,-axes.z,axes.x,-axes.x]:
		var distance := float(surface.depth if absf(toward.dot(axes.z))>.5 else surface.width)*.5+.65
		var feet: Vector3 = surface.top+toward*distance
		feet.y = pony.global_position.y
		var nav := pony.get_node_or_null("Navigator")
		if nav!=null and nav.has_method("command_target_floor"):
			var floor_at: Vector3 = nav.command_target_floor(feet+Vector3.UP*.2)
			if not floor_at.is_finite() or absf(floor_at.y-feet.y)>.34: continue
			feet.y = floor_at.y
		var d := feet.distance_squared_to(pony.global_position)
		if d<nearest and SIZES.clear_floor(pony,feet):
			best=feet
			nearest=d
	return best

func find(home: Node3D, pony: Node3D, args: Dictionary) -> Array:
	var ranked := []
	if not is_instance_valid(home) or not home.has_method("place_id") or not VIEW.near(home,pony,24.): return ranked
	var windows: Array = _windows(home) if args.get("near")=="window" else []
	var stove: Node3D = service.adapters.kitchen._stove(service.controls.resident(pony),pony) if args.get("near")=="kitchen" and service.allowed("kitchen") else null
	for part in _frames(home):
		if args.get("only","any")!="any" and args.only!=part.kind: continue
		for shape: CollisionShape3D in shapes(part.node):
			var s := _shape(home,shape,part.kind)
			if s.is_empty() or minf(s.width,s.depth)<.085: continue
			var height: float = s.top.y-pony.global_position.y
			if height<.25 or height>1.65: continue
			var score := pony.global_position.distance_to(s.top)
			if args.get("near")=="window":
				var proximity := 0. if part.kind=="sill" else INF
				for at: Vector3 in windows: proximity=minf(proximity,at.distance_to(s.top))
				if proximity>3.: continue
				score = proximity*2.+score*.1
			if args.get("near")=="kitchen":
				if stove==null or stove.global_position.distance_to(s.top)>4.: continue
				score = stove.global_position.distance_to(s.top)
			s.front = _stand(pony,s)
			if not s.front.is_finite(): continue
			VIEW.rank(ranked,s,score)
	return ranked

## Use the circular envelope, then sample the centre and rim over the
## actual collider. A nearby wall, plant or plate vetoes the placement.
func check_pose(s: Dictionary, pose: Transform3D, bounds: AABB, exclude: Array[RID]=[]) -> String:
	var radius := maxf(bounds.size.x,bounds.size.z)*.5+.006
	var offset: Vector3 = s.basis.inverse()*(pose.origin-s.top)
	if absf(offset.y)>.03 or absf(offset.x)+radius>s.width*.5 or absf(offset.z)+radius>s.depth*.5: return "too_narrow"
	if s.round and Vector2(offset.x,offset.z).length()+radius>minf(s.width,s.depth)*.5: return "too_narrow"
	var space: PhysicsDirectSpaceState3D = s.body.get_world_3d().direct_space_state
	if not GOODS._clear(space,pose,bounds,exclude): return "occupied"
	for point: Vector3 in [Vector3.ZERO,Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
		var at := pose.origin+point*radius
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*.036,at-Vector3.UP*.044,1,exclude))
		if hit.is_empty() or hit.collider!=s.body or hit.normal.y<.95 or absf(hit.position.y-s.top.y)>.01: return "unsupported"
	return ""

static func _paint_yaw(item: String) -> float:
	var img := TX.ART.read(item)
	if img==null: return 0.
	var direction := Vector2.ZERO
	for x in range(0,img.get_width(),4):
		var hue := Vector2.from_angle((float(x)/img.get_width()-.5)*TAU)
		for y in range(0,img.get_height(),4):
			var tint := img.get_pixel(x,y)
			direction += hue*tint.a*maxf(0.,tint.b-maxf(tint.r,tint.g))
	return direction.angle() if direction.length_squared()>.01 else 0.

func place(id: String, item: String, info: Dictionary, face: String, receipt: String) -> String:
	var home: Node3D = service.home(id)
	var pony: Node3D = service.actor(id)
	if held.get(id)!=item or info.is_empty() or home==null or pony==null: return "target_changed"
	var s := _shape(home,info.node,info.data.kind)
	if s.is_empty() or s.key!=info.data.key or s.home!=info.data.home or not s.top.is_equal_approx(info.data.top): return "target_changed"
	if not TX.valid_art(item): return "missing_glaze"
	var target: Node3D = service.player() if face=="player" else null
	var look: Vector3 = target.global_position if target!=null else home.center()
	var axis: Vector3 = look-s.top
	var basis := Basis(Vector3.UP,atan2(axis.x,axis.z)-(_paint_yaw(item) if face=="blue_in" else 0.))
	var bounds := POT.measure(CODE.shape(item))
	var gap: float = minf(s.width,s.depth)*.24
	var problem := "too_narrow"
	for offset: Vector3 in [Vector3.ZERO,Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
		var pose := Transform3D(basis,s.top+Vector3.UP*.008+s.basis*offset*gap)
		var eye := pony.global_position+Vector3.UP*.9
		if eye.distance_to(pose.origin)>1.92: return "out_of_reach"
		var result := check_pose(s,pose,bounds)
		if not result.is_empty():
			if result!="too_narrow": problem=result
			continue
		var space := pony.get_world_3d().direct_space_state
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye,pose.origin+Vector3.UP*bounds.size.y*.6,1))
		if not hit.is_empty() and hit.collider!=s.body: return "out_of_reach"
		var stage := func(records: Dictionary,state: Dictionary,bag: RefCounted) -> String:
			if TX.owned_count(state,bag,item,records)!=1: return "conflict"
			for row in TX.rows(state,id):
				if not row is Dictionary or row.get("id")!=item: continue
				if not check_pose(s,pose,bounds).is_empty(): return "occupied"
				row.managed_display = true
				row.home = s.home
				row.surface = s.key
				row.pose = STORE.encode_pose(frame(home).affine_inverse()*pose)
				return ""
			return "missing_item"
		return service.transfers.commit(receipt,"place",stage)
	return problem

func clear(serial: String) -> void:
	var ref: WeakRef = models.get(serial)
	models.erase(serial)
	if ref!=null:
		var body: Node = ref.get_ref()
		if body!=null:
			body.hide()
			body.collision_layer = 0
			body.queue_free()

func _sync(owner: String, home: Node3D, row: Dictionary) -> void:
	var serial := TX.instance(row.id)
	var old: Node3D = models[serial].get_ref() if models.has(serial) else null
	var saved: bool = home!=null and home.has_method("place_id") and home.place_id()==row.get("home") and STORE.valid_pose(row.get("pose")) and row.get("surface") is String
	if old!=null and saved and old.get_parent()==home and old.get_meta("item_id","")==row.id and held.get(owner)!=row.id:
		# A stream or a mod may move just the support without unloading
		# the house. An existing display is never evidence of support.
		var ref: WeakRef = old.get_meta("vase_support")
		var shape: CollisionShape3D = ref.get_ref()
		if is_instance_valid(shape) and shape.is_inside_tree() and not shape.is_queued_for_deletion() and not old.is_queued_for_deletion():
			var surface := _shape(home,shape,str(old.get_meta("vase_kind")))
			var pose: Transform3D = frame(home)*STORE.decode_pose(row.pose)
			if surface.get("key")==row.surface and old.global_transform.is_equal_approx(pose) and check_pose(surface,pose,POT.measure(CODE.shape(row.id)),[old.get_rid()]).is_empty(): return
	clear(serial)
	if not saved or held.get(owner)==row.id or not VIEW.near(home,service.player(),55.) or not TX.valid_art(row.id): return
	var pose: Transform3D = frame(home)*STORE.decode_pose(row.pose)
	for part in _frames(home):
		for shape in shapes(part.node):
			var surface := _shape(home,shape,part.kind)
			if surface.get("key")!=row.surface or not check_pose(surface,pose,POT.measure(CODE.shape(row.id))).is_empty(): continue
			var body := GOODS._display(row.id,pose)
			if body==null: return
			body.set_meta("vase_support",weakref(shape))
			body.set_meta("vase_kind",part.kind)
			body.set_meta("belonging_owner",owner)
			body.set_meta("belonging_key","%s:%d"%[owner,int(row.n)])
			home.add_child(body)
			models[serial] = weakref(body)
			return

func sync(now: float, force := false) -> void:
	if now<_check_at and not force: return
	_check_at=now+1.5
	var context: Node = service.game.get("world_context")
	if context==null or not context.get("state") is Dictionary or not context.state.get(TX.KEY) is Dictionary: return
	var existing := {}
	for id in context.state[TX.KEY]:
		for row: Dictionary in belongings(id):
			if not row.get("managed_display",false): continue
			existing[TX.instance(row.id)]=true
			_sync(id,service.home(id),row)
	for serial in models.keys():
		if not existing.has(serial): clear(serial)

func reset() -> void:
	_check_at=0.
	for serial in models.keys(): clear(serial)
	held.clear()
