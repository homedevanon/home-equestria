extends RefCounted
## World-side calls only. No generated text, audio decoding, performer
## identity, destination handle or new scheduler.
const RADII:={"music":7.,"tower_bell":9.5,"shop_bell":5.8,"chimes":7.}


static func publish(source:Node3D,kind:String,at:Vector3)->void:
	if not RADII.has(kind) or not at.is_finite() or not is_instance_valid(source) or not source.is_inside_tree():return
	if source.is_queued_for_deletion() or not source.is_visible_in_tree() or source.global_position.distance_squared_to(at)>12.25:return
	var service:Node=source.get_tree().get_first_node_in_group(&"pony_companions")
	if not is_instance_valid(service) or not service.is_inside_tree() or service.is_queued_for_deletion():return
	var watcher:RefCounted=service.get("neighbours")
	if watcher==null or not watcher.enabled:return
	watcher.sound_at(source,kind,at,RADII[kind])

static func connect_stands(counters:Dictionary)->void:
	for stand:Variant in counters.values():
		if not is_instance_valid(stand) or not stand.has_signal("bell_rang"):continue
		if not stand.bell_rang.is_connected(_counter):stand.bell_rang.connect(_counter)


static func _counter(bell:Node3D)->void:
	if is_instance_valid(bell) and bell.is_inside_tree():
		publish(bell,"shop_bell",bell.global_position+Vector3.UP*.06)

