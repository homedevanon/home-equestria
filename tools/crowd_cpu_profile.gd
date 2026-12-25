extends "res://world/performance/cpu_profile.gd"
## Retain the old profiling entry point for labs and mods. Only labs swap scripts.
static func attach(node: Node, replacement: Script) -> void:
	# Keep all authored scene exports when selecting the profiling subclass.
	var saved := {}
	for prop in node.get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and prop.usage & PROPERTY_USAGE_STORAGE:
			saved[prop.name] = node.get(prop.name)
	node.set_script(replacement)
	for key in saved: node.set(key,saved[key])
