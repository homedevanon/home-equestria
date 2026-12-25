extends RefCounted
## Desktop hands: quick slots, stash and swap, placing, the look target with its forgiving cone, and mouse picks.
## Split out of briefcase_inventory.gd (2026-10-13); the host keeps forwards for every name reachable
## from elsewhere, so callers did not change. `host` is the owning briefcase_inventory node; shared state stays there.

const SFX := preload("res://world/audio/interaction_sounds.gd")
const ITEM_FOLEY := preload("res://world/audio/props_catalogue.gd")
const FURNISHING := preload("res://world/housing/home_furnishing.gd")
const COOKING := preload("res://world/cooking/cooking_input.gd")
const BANANAS := preload("res://world/food/banana_boxes.gd")
const NEAR := preload("res://world/inventory/near_things.gd")
## The view missed: the takeable thing nearest the aim within FORGIVE_DEGREES and FORGIVE_REACH,
## in plain sight (dev 2026-10-01: picking up "shouldnt be reliant on literally facing the thing
## and looking at it"). Shelf books still need the exact aim: they stand packed together.
const FORGIVE_DEGREES := 35.0
const FORGIVE_REACH := 2.5

const BOOK_HOLD := preload("res://world/books/book_hold.gd")

var host: Node3D
var _reading_helper_owned := false


func _init(owner_node: Node3D) -> void:
	host = owner_node


## Keys 1-5 select the quick slots; the rest of the briefcase is taken from the open case.
## Selecting an empty slot frees the hand.
func _quick_slot(slot: int) -> void:
	host._desktop_eating = false
	host._select_slot("desktop", slot, host.camera.global_transform)


## Desktop E on a thing in view: it goes straight into the briefcase (dev 2026-09-30: "picking up
## a thing with e should put it in my inventory"). What was in hand stays in hand: a hotbar item
## is put back in hand afterwards. With no room in the bag, the thing stays in hand.
func stash_take(book_to_hand := false) -> bool:
	var look:=desktop_look_target()
	if look.is_empty() or not is_instance_valid(look.get("target")): return false
	if host.held.has("desktop") and look.target==host.held.desktop: return false
	if host.has_meta("desktop_activity_owner") and is_instance_valid(host.get_meta("desktop_activity_owner")): return false
	if host.holding_case=="desktop": return false
	var reselect:=-1
	if host.held.has("desktop"):
		if host._book_open(host.held.desktop): return false
		if host.equipped_only("desktop"): reselect=int(host._selected_slots.desktop)
		if not host._store_held("desktop"): return false
	if host.hand_busy("desktop") or not _desktop_look_pick(look):
		if reselect>=0:host._select_slot("desktop",reselect,host.camera.global_transform)
		return false
	# Regular E takes a fiction book straight to the hand. Shift+E keeps
	# the quick-stash behaviour and restores the previous quick slot.
	if book_to_hand and host.held.has("desktop") and host.held.desktop.get_node_or_null("BookItem") != null: return true
	# Wardrobe purchases unlock directly and leave nothing in the hand to stow.
	if host.held.has("desktop") and not host._store_held("desktop"):
		if host.hotbar!=null:host.hotbar.set_message("No room in the briefcase: it stays in your hand.")
		return true
	if reselect>=0:host._select_slot("desktop",reselect,host.camera.global_transform)
	return true


## Desktop: holding one thing and looking at another to take, E puts the held one in the bag
## first (dev 2026-09-30: the pickup must be "WAY more functional"; before this, E did nothing
## until the hand was emptied with a number key).
func can_swap_take(look: Dictionary) -> bool:
	if not host._desktop or not host.held.has("desktop") or host.holding_case=="desktop": return false
	if look.is_empty() or not is_instance_valid(look.get("target")) or look.target==host.held.desktop: return false
	if host.has_meta("desktop_activity_owner") and is_instance_valid(host.get_meta("desktop_activity_owner")): return false
	return not host._book_open(host.held.desktop)


func swap_take() -> bool:
	var look:=desktop_look_target()
	if not can_swap_take(look) or not host._store_held("desktop"): return false
	return _desktop_look_pick(look)


## E on a dropped item in view picks it up.
func _desktop_look_pick(look: Dictionary = {})->bool:
	if host.hand_busy("desktop"):return false
	if look.is_empty():look=desktop_look_target()
	if not is_instance_valid(look.get("target")):return false
	if str(look.get("kind","")) == "banana_box":
		return BANANAS.take(host,"desktop",look.target,host.camera.global_transform,look.point)
	# Commit the actual offered item. A fresh nearest query could take another loose
	# item beside it, disagreeing with the blue outline.
	return host._take_pick("desktop",look,host.camera.global_transform)


## Shift+Q places on the visible support under the aim. Item accounting commits
## before its pose changes; a blocked/full/failed write keeps the item in hand.
func desktop_place_offer() -> Dictionary:
	if not host.held.has("desktop") or not is_instance_valid(host.camera):return {}
	var item:RigidBody3D=host.held.desktop
	if FURNISHING.eligible(item):
		var furnishing_offer: Dictionary = FURNISHING.offer(host, "desktop")
		if not furnishing_offer.is_empty(): return furnishing_offer
	var excluded:Array[RID]=[item.get_rid()]
	if host.player_body is CollisionObject3D:excluded.append(host.player_body.get_rid())
	var ray:=PhysicsRayQueryParameters3D.create(host.camera.global_position,host.camera.global_position-host.camera.global_basis.z*2.5,1,excluded)
	var hit:Dictionary=host.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or Vector3(hit.normal).y < .75:return {}
	var collision:CollisionShape3D
	for child:Node in item.get_children():
		if child is CollisionShape3D and child.shape != null and not child.disabled:
			collision=child;break
	if collision==null:return {}
	var basis:Basis=Basis(Vector3.UP,host.camera.global_basis.get_euler().y)
	var bounds:AABB=Transform3D(basis,Vector3.ZERO)*collision.transform*collision.shape.get_debug_mesh().get_aabb()
	var pose:=Transform3D(basis,Vector3(hit.position)+Vector3.UP*(-bounds.position.y+.008))
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=collision.shape;query.transform=pose*collision.transform
	query.collision_mask=1;query.exclude=excluded
	if not host.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty():return {}
	return {"target":hit.collider,"point":hit.position,"normal":hit.normal,"pose":pose}


func desktop_place() -> bool:
	if not host.held.has("desktop"):return false
	if not COOKING.offer(host,"desktop").is_empty():
		COOKING.activate(host,"desktop");return true
	if host._shelve_held("desktop"):return true
	if FURNISHING.place(host, "desktop"): return true
	var offer:=desktop_place_offer()
	if offer.is_empty():return false
	var item:RigidBody3D=host.held.desktop
	var token:=str(item.get_meta("token",""))
	if not host.inventory.set_dropped(token,offer.pose):host._error();return true
	if host._book_open(item):item.get_node("BookItem").close_book()
	item.global_transform=offer.pose
	host._unglow(item);item.freeze=false;item.linear_velocity=Vector3.ZERO;item.angular_velocity=Vector3.ZERO
	host._settle(item)
	SFX.play_event(item,"prop_place",{"material":ITEM_FOLEY.material_for_item(str(item.get_meta("item_id","")))})
	for key:String in ["hold_offset","hold_blend","hold_from"]:
		if item.has_meta(key):item.remove_meta(key)
	host.held.erase("desktop");host._track.erase("desktop");host._eat_time.erase("desktop");host._claim("desktop",false);host._refresh_holding()
	return true


func _present_desktop_item(item:Node3D) -> void:
	if not is_instance_valid(host.desktop_presentation) or not host.desktop_presentation.has_method("set_hold_target"):return
	# The close-up owns the pointer. Let the arms rest until the case closes.
	if host.case!=null and host.case.visible:
		_clear_desktop_item_pose();return
	var kind:="read" if host._book_open(item) else "eat" if host._desktop_eating else "hold"
	var grip:Transform3D=item.global_transform
	if host._book_open(item):
		# Both hands behind the lower outer corners, palms on the back boards, never over the
		# printed pages (dev 2026-10-15). The left hand is an explicit target, not the helper.
		var scroll: bool = item.get_node("BookItem").get("is_scroll")==true
		host.desktop_presentation.set_hold_target("right",BOOK_HOLD.reader_hand(grip,"right",scroll),kind)
		host.desktop_presentation.set_hold_target("left",BOOK_HOLD.reader_hand(grip,"left",scroll),kind)
		host._desktop_pose_owned=true;_reading_helper_owned=true
		return
	if _reading_helper_owned:host.desktop_presentation.clear_hold_target("left");_reading_helper_owned=false
	if item.get_node_or_null("BookItem") != null:
		host.desktop_presentation.set_hold_target("right",BOOK_HOLD.cover_hand(grip,item.get_node("BookItem").get("is_scroll")==true),"hold")
		host._desktop_pose_owned=true
		return
	# An equipped tool may animate its visible handle relative to the
	# held body. This input only moves the hand that already owns it.
	grip=grip*host.hold_local(str(item.get_meta("item_id",""))).affine_inverse()
	if item.has_meta("held_tool_grip"):
		var sampled:Variant=item.get_meta("held_tool_grip")
		if sampled is Transform3D and sampled.is_finite() and absf(sampled.basis.determinant())>.01 and sampled.origin.distance_squared_to(host.camera.global_position)<3.75:
			grip=sampled.orthonormalized()
	host.desktop_presentation.set_hold_target("right",grip,kind)
	host._desktop_pose_owned=true


func _clear_desktop_item_pose() -> void:
	if host._desktop_pose_owned and is_instance_valid(host.desktop_presentation):host.desktop_presentation.clear_hold_target("right")
	if _reading_helper_owned and is_instance_valid(host.desktop_presentation):host.desktop_presentation.clear_hold_target("left")
	host._desktop_pose_owned=false;_reading_helper_owned=false


func item_presentation() -> Dictionary:
	var item:Node3D=host.held.get("desktop")
	if not is_instance_valid(item):return {}
	var reading:bool=host._book_open(item)
	return {"action":"read" if reading else "eat" if host._desktop_eating else "hold","target":item,"point":item.global_position,"held":item,"helper":reading,"progress":float(item.get_meta("food_raise",0.0))}


## What E would pick up: {"target", "kind": "book"|"food"|"loose"} or {}. Shared by the pickup
## and the blue highlight (world/ui/interaction_hints.gd), so what glows is what E takes.
func desktop_look_target()->Dictionary:
	if host.camera==null:return {}
	var origin: Vector3 = host.camera.global_position
	# What is in hand sits in front of the camera: look past it (it hid everything from E).
	var in_hand:Array[RID]=[]
	for item:Variant in host.held.values():
		if is_instance_valid(item) and item is CollisionObject3D:in_hand.append((item as CollisionObject3D).get_rid())
	var query:=PhysicsRayQueryParameters3D.create(origin,origin-host.camera.global_basis.z*2.5,1|8|(1<<17),in_hand)
	var hit:=host.get_world_3d().direct_space_state.intersect_ray(query)
	# Orchard fruit is owned by its activity provider, never a briefcase loan.
	# It still occludes generic pickup/stash selection so E cannot take a hidden item.
	if not hit.is_empty() and hit.collider.has_meta("harvest_apple"):return {}
	# Select the visible spine, including gaps of a few mm between neighbours.
	# A closer loose item always wins.
	if hit.is_empty() or hit.collider.has_meta("shelf_book") or not (hit.collider.collision_layer & (8 | 1 << 17)):
		var chosen := preload("res://world/books/shelf_aim.gd").aim(host.get_tree(), origin, -host.camera.global_basis.z, false)
		if not chosen.is_empty(): return {"target":chosen.slot, "kind":"book"}

	if not hit.is_empty() and BANANAS.allowed(host):
		var banana_box := BANANAS.root_for(hit.collider)
		if banana_box != null:
			# Dispense just outside the visible crate surface, on the already checked eye ray.
			return {"target":banana_box,"kind":"banana_box","point":hit.position + (origin - hit.position).normalized() * .08}
	if not hit.is_empty() and hit.collider.is_in_group("world_food"):return {"target":hit.collider,"kind":"food"}
	if not hit.is_empty() and hit.collider.is_in_group("shop_items"):return {"target":hit.collider,"kind":"shop"}
	# An owned garment remains a visible sample. Never buy the adjacent
	# garment through it when a second click arrives.
	if not hit.is_empty() and hit.collider.has_meta("shop_display"):return {}
	if hit.is_empty() or hit.collider not in host.loose.values() or hit.collider in host.held.values():
		return _forgiving_look(origin,-host.camera.global_basis.z,in_hand)
	return {"target":hit.collider,"kind":"loose"}


## Allow for slender products without turning a miss on a bare price card
## into an order for a different item. Normal pickups keep the wide cone.
static func _near_product(item:Node3D,origin:Vector3,forward:Vector3)->bool:
	for child:Node in item.get_children():
		if not child is CollisionShape3D or child.disabled or not child.shape is BoxShape3D:continue
		var local:Transform3D=child.global_transform.affine_inverse()
		var half:Vector3=child.shape.size*.5+Vector3.ONE*.024
		if AABB(-half,half*2.).intersects_segment(local*origin,local*(origin+forward*FORGIVE_REACH))!=null:return true
	return false


func _forgiving_look(origin:Vector3,forward:Vector3,in_hand:Array[RID])->Dictionary:
	# Visit each live group in pickup priority order. Most of the town is
	# outside the cone. Avoid allocating a [node, kind] pair per item.
	var tree := host.get_tree()
	var groups := [NEAR.of(tree, &"world_food", origin), NEAR.of(tree, &"shop_items", origin), host.loose.values()]
	const KINDS := ["food", "shop", "loose"]
	var held: Array = host.held.values()
	var best:={};var best_score:=INF
	var space:=host.get_world_3d().direct_space_state
	for i in groups.size():
		for item: Variant in groups[i]:
			if i == 2 and (not is_instance_valid(item) or item in held): continue
			var node := item as Node3D
			if node == null or not node.is_inside_tree(): continue
			var to:=node.global_position-origin
			var distance:=to.length()
			if distance>FORGIVE_REACH or distance<.05 or not node.is_visible_in_tree():continue
			var angle:=rad_to_deg(forward.angle_to(to))
			if angle>FORGIVE_DEGREES or node.is_queued_for_deletion():continue
			if i==1 or (i==0 and node.get_meta("food_for_sale",false)):
				if not _near_product(node,origin,forward):continue
			var score:=angle+distance*4.
			if score>=best_score:continue
			var skip:=in_hand.duplicate()
			if node is CollisionObject3D:skip.append((node as CollisionObject3D).get_rid())
			var sight:=space.intersect_ray(PhysicsRayQueryParameters3D.create(origin,node.global_position,1,skip))
			if not sight.is_empty():continue
			best={"target":node,"kind":KINDS[i]};best_score=score
	return best


func _mouse_panel(pixel: Vector2) -> Vector3:
	if not host.case.visible or host.case.amount<.95:return Vector3.INF
	if host._desktop:
		var local: Vector2 = host.case.desktop_pixel(pixel)
		return Vector3(local.x,local.y,0) if Rect2(Vector2.ZERO,host.case.ui.SIZE).has_point(local) else Vector3.INF
	return host.case.ray_point(host.camera.project_ray_origin(pixel),host.camera.project_ray_normal(pixel))


func _set_hover(index: int):
	host.case.ui.hover(index)


func _desktop_pick(pixel: Vector2) -> bool:
	var origin: Vector3 = host.camera.project_ray_origin(pixel)
	var query:=PhysicsRayQueryParameters3D.create(origin,origin+host.camera.project_ray_normal(pixel)*3.,1|(1<<17))
	var hit:=host.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit.collider in host.loose.values():
		var panel:=_mouse_panel(pixel)
		if panel.is_finite() and origin.distance_to(hit.position)>origin.distance_to(host.case.world_point(Vector2(panel.x,panel.y)))+.02:return false
		return host._take_nearby("desktop",Transform3D(host.camera.global_basis,hit.collider.global_position))
	return false

## A held book owns both edges of its clicks. Doors, gifts and cooking must
## never consume the release of a page turn or a click on the front board.
func book_input(event: InputEvent, book: Node) -> bool:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if event.pressed:
				if not book.opened: book.open_book()
				elif event.button_index == MOUSE_BUTTON_RIGHT: book.close_book()
				elif book.get("is_scroll")==true: book.roll_sheet(1,true)
				else: book.turn(1)
			return true
		if book.opened and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
			if event.pressed: book.turn(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			return true
	if not event is InputEventKey or not event.pressed: return false
	if event.physical_keycode == KEY_E:
		if event.echo: return true
		if event.shift_pressed: host._store_held("desktop")
		elif not host._shelve_held("desktop"):
			if book.opened: book.close_book()
			else: book.open_book()
		return true
	if not book.opened: return false
	if book.get("is_scroll")==true:
		match event.physical_keycode:
			KEY_UP, KEY_LEFT: book.turn(-1)
			KEY_DOWN, KEY_RIGHT: book.turn(1)
			KEY_PAGEUP: book.roll_sheet(-1,true)
			KEY_PAGEDOWN: book.roll_sheet(1,true)
			KEY_HOME, KEY_END: book.jump_to_end(event.physical_keycode==KEY_END)
			KEY_T:
				if not book.inscription(): return false
				if not event.echo: book.toggle_script()
			_: return false
		return true
	match event.physical_keycode:
		KEY_LEFT, KEY_PAGEUP: book.turn(-1)
		KEY_RIGHT, KEY_PAGEDOWN: book.turn(1)
		_: return false
	return true
