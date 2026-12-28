extends CanvasLayer
## One line at the foot of the screen when the companion pace goes on or off. Caps Lock turned it on without
## a word and left players slow for the rest of the session (player issue #28).
const SECONDS := 4.0
const NAME := "PaceNotice"

static func show_for(rig: Node, on: bool) -> void:
	if not rig.is_inside_tree() or rig.get("headset_view") == true: return
	var old := rig.get_node_or_null(NAME)
	if old != null: old.name = NAME + "Old"; old.queue_free()
	var notice: CanvasLayer = load("res://player/pace_notice.gd").new()
	notice.name = NAME; notice.layer = 20
	var line := Label.new()
	line.text = "Walking at your companion's pace. Caps Lock or sprint ends it." if on else "Walking at your own pace again."
	line.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	line.grow_horizontal = Control.GROW_DIRECTION_BOTH; line.grow_vertical = Control.GROW_DIRECTION_BEGIN
	line.offset_bottom = -150.0
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_theme_font_size_override("font_size", 22)
	line.add_theme_color_override("font_outline_color", Color(0.10, 0.07, 0.16, 0.9))
	line.add_theme_constant_override("outline_size", 8)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notice.add_child(line); rig.add_child(notice)
	var fade := notice.create_tween()
	fade.tween_interval(SECONDS)
	fade.tween_property(line, "modulate:a", 0.0, 0.5)
	fade.tween_callback(notice.queue_free)
