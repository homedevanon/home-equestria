extends RefCounted
## Using the mattress settles the player next to the other sleeper.
## Only a separate Sleep press starts a review or opens the wake picker.

static func mattress(seat: Node) -> bool:
	if not is_instance_valid(seat): return false
	var bed := seat.get_parent()
	return is_instance_valid(bed) and bed.has_meta(&"mattress_top") and seat.has_meta(&"couch")

static func use(body: Node, target: Node3D) -> bool:
	if not is_instance_valid(target) or not body.sit_on(target): return false
	if mattress(target) and not body.get_meta(&"couch_sleeping", false):
		body.toggle_couch_sleep()
	return true

static func choose_time(body: Node) -> bool:
	if not body.is_inside_tree() or body.get("controls_locked") == true: return false
	var seat: Node3D = body.get("seat") as Node3D
	if not is_instance_valid(seat) or not seat.has_meta(&"couch"): return false
	var sleeper := body.get_tree().get_first_node_in_group(&"player_sleep")
	if not is_instance_valid(sleeper) or not sleeper.has_method(&"sleep"): return false
	if not body.get_meta(&"couch_sleeping", false) and not body.toggle_couch_sleep(): return false
	sleeper.call(&"sleep")
	return true


static func quilt(body:Node)->bool:
	if not is_instance_valid(body) or not mattress(body.get("seat")) or not body.get_meta("couch_sleeping",false):return false
	var pose:Node=body.get("_couch_rest")
	return is_instance_valid(pose) and pose.spread!=null and pose.spread.toggle(pose)
