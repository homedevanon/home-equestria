extends AnimatableBody3D
## One Blender sash about its measured pin. E on either leaf turns the same latch.
@export var axis := Vector3.UP
@export var angle := 0.
@export var timber: ArrayMesh
@export var glass: ArrayMesh

func window_latch() -> Node3D:
	return get_parent()

func toggle_door() -> void:
	window_latch().toggle_door()

func display(moving: bool, finish: Material) -> void:
	# No per-leaf render instances in an untouched house. Closed leaves and
	# catches are two shared draws for the whole building.
	if moving and not has_node("Frame"):
		var frame := MeshInstance3D.new()
		frame.name = "Frame"
		frame.mesh = timber
		frame.position = -position
		frame.material_override = finish
		frame.extra_cull_margin = 1.1
		add_child(frame)
		var pane := MeshInstance3D.new()
		pane.name = "Pane"
		pane.mesh = glass
		pane.material_override = get_parent().get_parent().get_node("MergedGlass").material_override
		pane.extra_cull_margin = 1.1
		pane.position = -position
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(pane)
	visible = moving
