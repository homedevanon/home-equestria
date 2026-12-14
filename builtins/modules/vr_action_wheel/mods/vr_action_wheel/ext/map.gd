extends "res://world/ui/world_map_vr.gd"

func _left_pressed(action: StringName) -> void:
	var wheel := get_node_or_null("/root/Mods/vr_action_wheel")
	if action == &"primary_click" and not opened and is_instance_valid(wheel) and wheel.owns_map(self):
		wheel.toggle()
		return
	super(action)
