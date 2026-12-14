extends RefCounted

const SIZE := Vector2i(1536, 840)

static func scroll_pointed_list(panel: Node, ui: Node, delta: float) -> void:
	var controllers: Variant = ui.get("controllers")
	if not controllers is Dictionary: return
	var controller: XRController3D = controllers.get("right")
	if not is_instance_valid(controller) or not controller.get_is_active(): return
	var stick := controller.get_vector2("primary")
	if stick.length() < 0.25: return
	var hovered: Node = panel.viewport.gui_get_hovered_control()
	while hovered != null and not hovered is ScrollContainer:
		hovered = hovered.get_parent()
	if hovered is ScrollContainer:
		var scroll := hovered as ScrollContainer
		var speed := delta * 800.0
		if absf(stick.y) >= absf(stick.x): scroll.scroll_vertical -= roundi(stick.y * speed)
		else: scroll.scroll_horizontal += roundi(stick.x * speed)
		panel.refresh()
