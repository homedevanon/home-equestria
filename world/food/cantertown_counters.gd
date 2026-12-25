extends RefCounted
## The two street stalls have their own checkpoint keys. All portions use the
## common food catalogue. Physical mounts are measured on the imported shelves.
const SHELVES := [
	{"id":"cantertown:orchard:fruit", "title":"The Orchard", "place":"produce", "board":"fruit", "offset":-.2, "margin":.219,
		"menu":["red-apple","apricot","orchard-pear","strawberry","carrot"]},
	{"id":"cantertown:orchard:banana", "title":"The Orchard", "place":"produce", "board":"fruit", "offset":1., "margin":.147,
		"menu":["banana"], "free":true},
	{"id":"cantertown:orchard:pantry", "title":"The Orchard", "place":"produce", "board":"kitchen", "offset":.0, "margin":.279,
		"menu":["oats","flour","egg","butter","mushroom","spices"]},
	{"id":"cantertown:joes:pastry", "title":"Joe’s", "place":"donuts", "board":"pastry", "offset":.0, "margin":.109,
		"menu":["bread-loaf","sprinkle-donut","apple-fritter","croissant","cinnamon-roll","sprinkle-donut","cherry-danish"]},
]

# The service-tops travel with the furnished rooms. Each physical portion
# is charged once through FoodDisplay, as at the outdoor market.
const ROOMS := [
	{"id":"cantertown:cafe:breakfast", "title":"Little Hooves", "place":"cafe", "board":"breakfast",
		"menu":["croissant","pear-porridge","apricot-crepes","blueberry-muffin","sunflower-smoothie","nectar"]},
	{"id":"cantertown:joes:diner", "title":"Joe’s Donuts", "place":"donuts", "board":"diner",
		"menu":["diner-coffee","sprinkle-donut","cinnamon-roll","chocolate-chip-muffin","cherry-danish","apple-fritter","sprinkle-donut","diner-coffee"]},
	{"id":"cantertown:tea:service", "title":"The Tea Garden", "place":"dining", "board":"teas",
		"menu":["rosehip-tea","honey-tea","strawberry-cake-slice","chocolate-chip-cookie","orchard-cup","rosehip-tea","honey-tea"]},
]

static func supplier(ui: Node, slug: String) -> Dictionary:
	if not is_instance_valid(ui) or not ui.is_inside_tree(): return {}
	var eye := ui.get("camera") as Camera3D
	if not is_instance_valid(eye) or not eye.is_inside_tree(): return {}
	var civic := ui.get_tree().get_first_node_in_group("civic_buildings") as Node3D
	if civic==null or not civic.is_inside_tree() or eye.get_world_3d()!=civic.get_world_3d(): return {}
	if eye.global_position.distance_squared_to(civic.global_position)>570.*570.: return {}
	for spec: Dictionary in SHELVES:
		if slug in spec.menu: return spec
	return {}

## Called from the existing stock refresh at most once per second while walking.
## A bought item has already been reparented into the inventory.
static func nearby(world: Node, displays: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var tree := world.get_tree()
	if not tree.has_group("civic_buildings"): return result
	var civic := tree.get_first_node_in_group("civic_buildings") as Node3D
	var camera := world.get_viewport().get_camera_3d()
	if not is_instance_valid(civic) or not is_instance_valid(camera) or not camera.is_inside_tree(): return result
	if civic.get_world_3d()!=camera.get_world_3d(): return result
	var here := camera.global_position
	for spec: Dictionary in SHELVES:
		var current: Variant = displays.get(spec.id)
		if is_instance_valid(current):
			if current.global_position.distance_squared_to(here)>85.*85.:
				displays.erase(spec.id)
				current.queue_free()
			continue
		var place: Variant = civic.structures.get(spec.place)
		if place==null or here.distance_squared_to(place.node.global_position)>55.*55.: continue
		var boards: Dictionary = place.info.extras.get("counters",{})
		if not boards.has(spec.board): continue
		var p: Array = boards[spec.board]
		var ids := PackedStringArray()
		for slug: String in spec.menu: ids.append("food:"+slug)
		result.append({"id":spec.id,"parent":place.node,"at":Vector3(p[0]+float(spec.offset),p[2],-p[1]),
			"columns":ids.size(),"table":false,"preset":spec.board,"ids":ids,
			"margin":Vector2(spec.margin,.147),"for_sale":not spec.get("free",false)})
	_inside(civic,displays,result)
	return result


static func _inside(civic:Node3D,displays:Dictionary,out:Array[Dictionary])->void:
	var rooms:RefCounted=civic.get("venues")
	if rooms==null:return
	for spec:Dictionary in ROOMS:
		var entry:Node=rooms.open.get(spec.place)
		# The previous room can already be gone when this poll arrives.
		# Godot raises an error even for an 'as' cast of a freed Node.
		var current:Variant=displays.get(spec.id)
		if is_instance_valid(current) and (not is_instance_valid(entry) or current.get_parent()!=entry.art or not current.is_inside_tree()):
			current.queue_free()
			current=null
		if is_instance_valid(current):continue
		displays.erase(spec.id)
		if not is_instance_valid(entry) or not entry.is_inside_tree():continue
		var counter:Dictionary=entry.doc.attrs.get("service",{}).get(spec.board,{})
		if counter.is_empty():continue
		var ids:=PackedStringArray()
		for slug:String in spec.menu:ids.append("food:"+slug)
		var p:Array=counter.p
		out.append({"id":spec.id,"parent":entry.art,"at":Vector3(p[0],p[1],p[2]),"turn":float(counter.yaw),
			"columns":ids.size(),"table":false,"preset":spec.board,"ids":ids,"indoor":true,
			"margin":Vector2(.165,.18),"for_sale":true})

