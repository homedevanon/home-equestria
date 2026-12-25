extends RefCounted
## One desktop/VR input and hint adapter for every physical station (P3 of
## docs/MECHANICS_ARCHITECTURE_2026_11_01.md, 6.3), mirroring world/cooking/cooking_input.gd and
## wired at the same points (briefcase click chain, VR grip, interaction_hints.gd).
## Station nodes join group "mechanics_station_nodes" and implement:
##   func station_hint(ui: Node, side: String) -> Dictionary   # {target, point, text, outline} or {}
##   func station_use(ui: Node, side: String, down: bool) -> bool  # true when it handled the press
## A node that handled a press (down) also gets that side's release (down = false), so a held
## action (desktop hold-click, VR grip on a crank) knows when it ends.
const CHOICES:=preload("res://world/mechanics/stations/station_choices.gd")
const TRADE:=preload("res://world/mechanics/stations/station_sale.gd")
const HAND:=preload("res://world/mechanics/stations/held_items.gd")
const COOKING := preload("res://world/cooking/cooking_input.gd")
const GROUP := "mechanics_station_nodes"
const REACH := 3.0
## side -> the node that took the press on that side.
static var _engaged: Dictionary = {}

## The nearest station node within REACH of the view (desktop) or the hand (VR), nearest first.
static func _nodes(ui: Node, side: String) -> Array[Node3D]:
	var found: Array[Node3D] = []
	var tree: SceneTree = ui.get_tree() if is_instance_valid(ui) and ui.is_inside_tree() else null
	if tree == null or not tree.has_group(GROUP): return found
	var from := _origin(ui, side)
	if not from.is_finite(): return found
	var near: Array = []
	for node: Node in tree.get_nodes_in_group(GROUP):
		if not node is Node3D or not (node as Node3D).is_visible_in_tree(): continue
		var gap := (node as Node3D).global_position.distance_to(from)
		if gap <= REACH: near.append([gap, node])
	near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for pair: Array in near: found.append(pair[1])
	return found

static func _origin(ui: Node, side: String) -> Vector3:
	if side == "desktop":
		var camera: Variant = ui.get("camera")
		return (camera as Node3D).global_position if camera is Node3D and is_instance_valid(camera) else Vector3.INF
	var sample: Dictionary = ui.hand_sample(side) if ui.has_method("hand_sample") else {}
	if not sample.get("active", false): return Vector3.INF
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var point: Variant = sample.get("grip_position", pose.origin)
	return point if point is Vector3 else pose.origin

## True while a station node holds this side's press.
static func engaged(side: String) -> bool:
	return is_instance_valid(_engaged.get(side))

## A press (down) goes to the nearest node that handles it; a release goes to the node that took
## the press. True when a station handled it.
static func offer(ui: Node, side: String, down: bool) -> bool:
	if not down:
		var holder: Variant = _engaged.get(side)
		_engaged.erase(side)
		if not is_instance_valid(holder):return false
		return bool(holder.station_use(ui,side,false)) if holder.has_method("station_use") else holder.has_method("station_entries")
	if not COOKING.allowed(ui): return false
	for node: Node3D in _nodes(ui, side):
		var hit:=false
		if node.has_method("station_use"):hit=bool(node.call("station_use",ui,side,true))
		elif node.has_method("station_entries"):hit=_select(ui,side,node)
		if hit:
			_engaged[side] = node
			return true
	return false

## True while a station has a use for the very thing this hand could touch, a pony's raised hoof on
## the arm table: the press is the station's then, not a stroke (player/desktop_interactions.gd).
static func owns_touch(ui: Node, side: String) -> bool:
	if not is_instance_valid(ui) or not ui.is_inside_tree() or not ui.get_tree().has_group(GROUP): return false
	for node: Node3D in _nodes(ui, side):
		if node.has_method("station_owns_touch") and bool(node.call("station_owns_touch", ui, side)): return true
	return false


## The hint of the nearest station node with something to offer, or {}.
static func hint(ui: Node) -> Dictionary:
	if not is_instance_valid(ui) or not ui.is_inside_tree() or not ui.get_tree().has_group(GROUP) or not COOKING.allowed(ui): return {}
	for side: String in (["desktop"] if bool(ui.get("_desktop")) else ["right", "left"]):
		for node: Node3D in _nodes(ui, side):
			if not node.has_method("station_hint"):
				if node.has_method("station_entries") and not node.has_method("station_use"):
					var found:=_shared(ui,side,node)
					if not found.is_empty():return {"target":node,"point":found.entry.point,"text":found.text,"outline":found.entry.node}
				continue
			var shown: Variant = node.call("station_hint", ui, side)
			if shown is Dictionary and not (shown as Dictionary).is_empty(): return shown
	return {}


## A display can expose physical points directly through station_entries.
## Existing station_hint/use owners still control their original inputs.
## A single public press never guesses between two available choices.
static func _shared(ui:Node,side:String,node:Node3D)->Dictionary:
	if ui.has_method("hand_busy") and ui.hand_busy(side):return {}
	var eye:=_origin(ui,side)
	if not eye.is_finite():return {}
	var picked:={}
	for entry:Dictionary in CHOICES.entries(node,"player"):
		var near:bool=HAND.looking_at(ui,entry.point,.21,REACH) if side=="desktop" else eye.distance_to(entry.point)<.25
		if not near:continue
		var ray:=PhysicsRayQueryParameters3D.create(eye,entry.point,1)
		var hit:=node.get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and hit.collider!=node and not node.is_ancestor_of(hit.collider):continue
		var active:Dictionary={}
		for c:Dictionary in entry.choices:
			if not c.allowed or not c.available or c.has("with"):continue
			if not active.is_empty():return {}
			active=c
		if active.is_empty():continue
		if not picked.is_empty():return {}
		var text:="Click" if side=="desktop" else "Grip"
		text+=" · "+str(active.action).replace("_"," ").capitalize()
		if active.mode=="purchase":text+=" "+str(active.item).replace("_"," ")+" · "+str(active.price)+" bits"
		picked={"entry":entry,"choice":active,"text":text}
	return picked


static func _select(ui:Node,side:String,node:Node3D)->bool:
	var found:=_shared(ui,side,node)
	if found.is_empty():return false
	var option:Dictionary=found.choice
	match option.mode:
		"player":
			return node.has_method("station_player") and node.station_player(ui,side,found.entry.key,option.action)==true
		"purchase":
			var service:Node=ui.get_tree().get_first_node_in_group("pony_companions")
			if not is_instance_valid(service) or service.game.get("inventory")!=ui:return false
			return TRADE.purchase(service,"player",found.entry,option,1,option.price,TRADE.TX.key())==""
		"local":
			return node.has_method("station_apply") and node.station_apply("player",found.entry.key,option.action)==""
	return false

## A held tool follows the same equipped body during an activity.
## Gates run before calculating its pose. Inventory keeps collision,
## throw history and the hand presentation on that same transform.
static func item_pose(ui:Node,tool:Node3D,base:Transform3D)->Transform3D:
	var station:Variant=_engaged.get("desktop")
	if not is_instance_valid(station) or not station is Node3D or not station.has_method("station_item_pose"):return base
	if not is_instance_valid(ui) or not is_instance_valid(tool) or not station.is_inside_tree() or not station.is_visible_in_tree() or station.is_queued_for_deletion():return base
	if not tool.is_inside_tree() or tool.is_queued_for_deletion() or ui.held.get("desktop")!=tool or station.get_world_3d()!=tool.get_world_3d():return base
	if not COOKING.allowed(ui) or not is_instance_valid(ui.camera) or ui.camera.global_position.distance_to(station.global_position)>REACH:return base
	var at:Variant=station.station_item_pose(ui,tool,base)
	if not at is Transform3D or not at.is_finite() or not is_equal_approx(at.basis.determinant(),1.):return base
	if ui.camera.global_position.distance_to(at.origin)>REACH:return base
	return at

