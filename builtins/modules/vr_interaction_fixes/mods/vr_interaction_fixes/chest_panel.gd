extends Node
## Attached only to the Overhaul chest's spatial panel. Its menu owns the
## lid, item rows, confirmation, close button and controller input.
const LAYOUT := preload("res://mods/vr_interaction_fixes/panel_layout.gd")
const LID_MARGIN := 0.08

@onready var panel: Node3D = get_parent()
@onready var menu: Node = panel.get_parent()

func _ready() -> void:
	set_process(false)
	panel.visibility_changed.connect(_on_visibility)

func _on_visibility() -> void:
	var opened: bool = panel.is_visible_in_tree() and menu.opened
	set_process(opened)
	if not opened: return
	panel.resize(LAYOUT.SIZE)
	menu._build(Vector2(LAYOUT.SIZE))
	var chest: Node3D = menu.chest
	var view: Node3D = menu.ui.camera
	if not is_instance_valid(chest) or not is_instance_valid(view): return

	var lid := chest.get_node_or_null("Lid/LidMesh") as MeshInstance3D
	if lid == null: return
	var eye := view.global_position
	var ahead := chest.global_position - eye
	ahead.y = 0
	var distance := ahead.length()
	if distance < 0.1:
		ahead = -view.global_basis.z.slide(Vector3.UP)
		if ahead.length_squared() < 0.01: ahead = -chest.global_basis.z
	var reach := clampf(distance - 0.35, 0.65, 1.4)
	var scale_factor := reach / 1.4
	var center := eye + ahead.normalized() * reach
	# The lid swings through vertical and overshoots when it opens. Bound
	# the entire sweep about its X hinge, even on the frame it is still shut.
	var hinge := lid.get_parent_node_3d()
	var bounds := lid.transform * lid.get_aabb()
	var radius := Vector2(maxf(absf(bounds.position.y), absf(bounds.end.y)),
		maxf(absf(bounds.position.z), absf(bounds.end.z))).length()
	var half_height: float = panel.display.pixel_size * panel.viewport.size.y * scale_factor * 0.5
	center.y = maxf(eye.y, hinge.global_position.y + radius + LID_MARGIN + half_height)
	panel.global_transform = Transform3D(Basis.looking_at(eye - center, Vector3.UP, true).scaled(Vector3.ONE * scale_factor), center)

func _process(delta: float) -> void:
	LAYOUT.scroll_pointed_list(panel, menu.ui, delta)
