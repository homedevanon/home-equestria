extends RefCounted
## Canvas and pottery images live beside paintings.json in the current world.
## Image readers can resolve an existing file without loading any easel or workbench.
static var directory := ""

static func open_world(world_dir: String) -> void:
	directory = world_dir.path_join("paintings") if not world_dir.is_empty() else ""

static func path(file: String) -> String:
	return directory.path_join(file) if not directory.is_empty() else ""
