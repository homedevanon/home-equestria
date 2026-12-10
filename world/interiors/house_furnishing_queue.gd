extends Node
## Procedural dressing follows the same moving camera as zone streaming. Each house
## keeps its shell, collision and beds while it waits, and keeps its furniture once built.
const MANAGERS := &"house_furnishing_queues"
const RADIUS := 60.0
var pending_group := StringName("pending_house_furnishing_%d" % get_instance_id())
var anchor: Node3D
var active: Node3D
var serve_residents := false
var _poll := 0.0
var _resident_index := 0


func _ready() -> void:
	add_to_group(MANAGERS)


## Only the playing world installs a queue. Standalone house scenes and capture
## harnesses keep their original furnishing path. Group membership follows the
## scene tree, so unloaded houses drop out without keeping a queue of stale nodes.
static func enqueue(house: Node3D) -> bool:
	for queue: Node in house.get_tree().get_nodes_in_group(MANAGERS):
		if queue.get_parent().is_ancestor_of(house):
			if not house.is_in_group(queue.pending_group):
				house.add_to_group(queue.pending_group)
			return true
	return false


func wanted_at_start(house: Node3D) -> bool:
	return house.is_in_group(pending_group) and is_instance_valid(anchor) and is_finite(priority(house, anchor.global_position))


static func priority(house: Node3D, eye: Vector3) -> float:
	var offset := house.global_position - eye
	var distance := Vector2(offset.x, offset.z).length_squared()
	if distance <= RADIUS * RADIUS: return distance
	if str(house.get_meta("reserved_for", "")) == "player" or house.get_meta("shared_player_home", false) or house.get_meta("welcome_table_required", false):
		return distance
	return INF


func _process(delta: float) -> void:
	if is_instance_valid(active) and active.is_inside_tree() and active._furnished and not active.furnish_done: return
	_poll -= delta
	if _poll > 0.0 or not is_instance_valid(anchor) or not anchor.is_inside_tree(): return
	_poll = 0.2
	var pending := get_tree().get_nodes_in_group(pending_group)
	if pending.is_empty(): return
	var closest: Node3D
	var best := INF
	for house: Node3D in pending:
		if house.is_queued_for_deletion(): continue
		var distance := priority(house, anchor.global_position)
		if distance < best:
			best = distance
			closest = house
	# A distant resident actually using a house may need its kitchen or activity spots.
	# Sample one resident per poll once the player's starting neighbourhood is ready.
	if closest == null and serve_residents:
		var residents := get_tree().get_nodes_in_group(PonyCrowd.MEMBERS)
		if not residents.is_empty():
			var resident: Node3D = residents[_resident_index % residents.size()]
			_resident_index += 1
			var feet := resident.global_position
			for house: Node3D in pending:
				if not house.is_queued_for_deletion() and house.global_position.distance_squared_to(feet) <= house._reach_squared() and house.contains(feet):
					closest = house
					break
	if closest != null:
		closest.remove_from_group(pending_group)
		active = closest
		closest.begin_queued_furnishing()
