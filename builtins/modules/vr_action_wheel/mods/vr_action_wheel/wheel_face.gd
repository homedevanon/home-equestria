extends Control

signal highlight_invalidated

const CATALOG := preload("res://world/inventory/item_catalog.gd")
const CANVAS := Vector2i(640, 640)
const CENTRE := Vector2(320, 320)
const INNER := 113.0
const OUTER := 303.0
var labels: Array = []
var heading := ""
var hint := "Tilt, then centre"
var clock_text := ""
var weekday := ""
var selected := -1
var store: RefCounted
var items: Array[Dictionary] = []

func show_slots(source: RefCounted) -> void:
	if store != null:
		store.changed.disconnect(_refresh_items)
		remove_from_group(CATALOG.ICON_CAMERA.GROUP)
	store = source
	items.clear()
	if store != null:
		add_to_group(CATALOG.ICON_CAMERA.GROUP)
		store.changed.connect(_refresh_items)
		_refresh_items()

func _refresh_items() -> void:
	for i in labels.size() - 1: # The final wedge is Back.
		var slot: Dictionary = store.slots[i]
		var id := str(slot.get("id", ""))
		if i == selected and i < items.size() and items[i].id != id:
			highlight_invalidated.emit()
		var details := {"id": id, "count": int(slot.get("count", 0)), "icon": null}
		if not id.is_empty():
			details.icon = CATALOG.icon(id)
		labels[i] = "Empty" if id.is_empty() else CATALOG.definition(id).get("name", id)
		if i < items.size(): items[i] = details
		else: items.append(details)
	queue_redraw()
	get_viewport().render_target_update_mode = SubViewport.UPDATE_ONCE

func icon_ready(id: String) -> void:
	for item in items:
		if item.id == id:
			_refresh_items()
			return

static func sector(stick: Vector2, count: int) -> int:
	if count == 0 or not stick.is_finite(): return -1
	return posmod(roundi(atan2(stick.x, stick.y) * count / TAU), count)

func _draw() -> void:
	var font := ThemeDB.fallback_font
	if labels.is_empty(): return
	var step := TAU / labels.size()
	for i in labels.size():
		var angle := -PI * 0.5 + step * i
		var points := PackedVector2Array()
		for j in 25:
			points.append(CENTRE + Vector2.from_angle(angle + step * (j / 24.0 - 0.5) * 0.976) * OUTER)
		for j in range(24, -1, -1):
			points.append(CENTRE + Vector2.from_angle(angle + step * (j / 24.0 - 0.5) * 0.976) * INNER)
		draw_colored_polygon(points, Color("#497678") if i == selected else Color("#253343f7"))
		var midpoint := CENTRE + Vector2.from_angle(angle) * 202
		if i < items.size():
			_draw_slot(font, midpoint, i)
			continue
		var label := str(labels[i])
		var fs := 24
		while fs > 14 and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > 148:
			fs -= 1
		draw_string(font, midpoint + Vector2(-76, fs * 0.34), label, HORIZONTAL_ALIGNMENT_CENTER, 152, fs, Color.WHITE)
	draw_circle(CENTRE, INNER - 4, Color("#14202df7"), true, -1.0, true)
	draw_string(font, CENTRE + Vector2(-100, -15), heading, HORIZONTAL_ALIGNMENT_CENTER, 200, 24, Color("#e4cd9c"))
	draw_string(font, CENTRE + Vector2(-107, 14), hint, HORIZONTAL_ALIGNMENT_CENTER, 214, 17, Color.WHITE)
	draw_string(font, CENTRE + Vector2(-100, 42), weekday, HORIZONTAL_ALIGNMENT_CENTER, 200, 18, Color("#bad7d6"))
	draw_string(font, CENTRE + Vector2(-90, 63), clock_text, HORIZONTAL_ALIGNMENT_CENTER, 180, 16, Color("#bad7d6"))

func _draw_slot(font: Font, midpoint: Vector2, index: int) -> void:
	var item := items[index]
	var caption := "Slot %d" % (index + 1)
	if item.count > 1: caption += "  ×%d" % int(item.count)
	var ink := Color("#bad7d6")
	var icon: Texture2D = item.icon
	if icon != null:
		draw_texture_rect(icon, Rect2(midpoint + Vector2(-30, -52), Vector2(60, 60)), false)
	var base := midpoint + Vector2(-74, 24 if icon != null else -2)
	draw_string(font, base, caption, HORIZONTAL_ALIGNMENT_CENTER, 148, 16, ink)
	draw_multiline_string(font, base + Vector2(0, 23), str(labels[index]), HORIZONTAL_ALIGNMENT_CENTER, 148, 19, 2)
