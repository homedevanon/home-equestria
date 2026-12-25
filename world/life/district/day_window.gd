extends RefCounted
## Charged per world and morning, even across a rewind to an older save.
## Keep a high-water day next to the world's context. No private text or
## provider input is stored here. A damaged receipt file fails closed.
const SAVE := preload("res://world/save_file.gd")
const FILE := "public_day_window.json"


static func take(context: Node, day: int) -> bool:
	if not is_instance_valid(context) or context.get("_read_only") != false: return false
	var base: Variant = context.get("path")
	var world: Variant = context.get("world_id")
	if not base is String or base.is_empty() or not world is String or world.is_empty(): return false
	var folder: String = base.get_base_dir()
	if folder.get_file() != world or not DirAccess.dir_exists_absolute(folder):return false
	var receipt := folder.path_join(FILE)
	if FileAccess.file_exists(receipt):
		var last: Variant = SAVE.parse(receipt,1024)
		if not last is Dictionary or last.get("version") != 1 or last.get("world") != world: return false
		var paid: Variant = last.get("paid")
		if not (paid is float or paid is int) or not is_finite(float(paid)) or paid != int(paid) or paid >= day: return false
	return day>=0 and SAVE.write(receipt,{"version":1,"world":world,"paid":day}) == OK
