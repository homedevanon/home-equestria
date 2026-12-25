extends RefCounted
## The things of a group that lie near a point. The goods, the food and the bookcases of the whole town
## are in these groups, while an eye or a hand reaches a few metres and asks twelve times a second. The
## list is made anew when anything joined or left the group, after MOVED metres and after half a second.
## Whoever asks still looks at each one's own distance, so a list that holds too much changes nothing.
const WIDE := 14.0
const MOVED := 2.0
const KEEP_MS := 500
static var _lists := {} # Group -> {all, near, at, made}.

## Only for the player's own eye and hands (one list per group). `point` must be finite, and nothing
## further away than 8 metres may matter to the caller. A node with the meta "shelf_radius" reaches
## that much further.
static func of(tree: SceneTree, group: StringName, point: Vector3) -> Array[Node]:
	var all := tree.get_nodes_in_group(group)
	var list: Dictionary = _lists.get(group, {})
	if not list.is_empty() and Time.get_ticks_msec() - int(list.made) < KEEP_MS and point.distance_squared_to(list.at) < MOVED * MOVED and list.all == all:
		return list.near
	var near: Array[Node] = []
	for node: Node in all:
		if not node is Node3D or not node.is_inside_tree(): continue
		var reach := WIDE
		if node.has_meta(&"shelf_radius"):
			var size := (node as Node3D).global_basis.get_scale().abs()
			reach += float(node.get_meta(&"shelf_radius")) * maxf(size.x, maxf(size.y, size.z))
		if (node as Node3D).global_position.distance_squared_to(point) < reach * reach: near.append(node)
	_lists[group] = {"all": all, "near": near, "at": point, "made": Time.get_ticks_msec()}
	return near
