extends Control
## A 2D atlas with world-coordinate markers; never renders another 3D camera.
signal marker_selected(marker: Dictionary)
signal expand_requested
signal zoom_lock_changed(locked: bool)
const LOCAL_PLACES := preload("res://world/ui/named_map_places.gd")
const PLACE_FONT := preload("res://world/ui/fonts/CelestiaMediumRedux.ttf")
## The menus' look (world/ui/menu_style.gd): names on rounded dusk tags in cream, Atkinson Bold.
const STYLE := preload("res://world/ui/menu_style.gd")
const NAMES := preload("res://world/names/names.gd")
var _local_refresh_at := 0
const PONY_DATA := preload("res://world/ui/pony_map_data.gd")
const WAYS := preload("res://world/cloudsdale/ways.gd")
## The streets of the sky city, drawn over the land while he walks on them.
const STREET := Color(0.93, 0.95, 1.0, 0.62)
const ROOM := Color(0.80, 0.76, 0.93, 0.85)
const ATLAS := preload("res://docs/reference/equestria-map.jpg")
const AERIAL := preload("res://world/ui/aerial_map_layer.gd")
const INK := Color("142331")
const GOLD := Color("ffdc8c")
const CYAN := Color("73ecff")
# Opening the map shows about this far around the player (dev, 2026-10-31: "maps kind of useless if
# by default it shows you the whole world"). Whole map still frames everything.
const OPEN_RADIUS_M := 250.0
const MAX_ZOOM := 6.0 # Close enough to display the 0.25 m aerial pixels in full.
# Place updates replace the list. Panning, zooming and tile completion
# leave the relative label order alone while the player is stationary.
var markers: Array = []
var _transport: Dictionary = {}
var _drawn_transport: Dictionary = {}
var _order_source: Array = []
var _order_position := Vector2.INF
var _order_selected := ""
var _order_hovered := ""
var _order: Array = []
var pony_markers: Array = []
var pony_data := PONY_DATA.new()
var center := Vector2.ZERO
var zoom := 0.05
var zoom_locked := false
var preferences_path := "user://world_map.cfg"
var compact := true
var label_font_size := 13
var following := true
var live_position := Vector2.ZERO
var live_heading := Vector2.UP
var has_position := false
var selected_id := ""
var hovered_id := ""
## Controller pointer on the VR map (map pixels), (-1, -1) when off the map.
var cursor := Vector2(-1, -1)
var _dragging := false
var _press := Vector2.ZERO
var _drag_distance := 0.0
var _save_pending := false
var _save_delay := 0.0
var _aerial := AERIAL.new()
## The street map of the sky city while he is up there, else null.
var streets: RefCounted
## The way along those streets to the chosen place or pony.
var _trail := PackedVector2Array()
var _way: Dictionary = {}
var _way_from := Vector3.INF
var _way_to := Vector3.INF
## Live updates (10 Hz) redraw only once something moved at least this far on the map: the
## mini map spans kilometres, so a walking pony or player shifts a tiny fraction of a pixel.
const REDRAW_PIXELS := 0.25
const MARKER_KEYS := ["id", "tracking", "coat", "name", "icon_id", "kind"]
var _drawn_ponies: Array = []
var _drawn_live := Vector2.INF
var _drawn_heading := Vector2.ZERO
## What moves with the head lies on a sheet of its own over the map: the pointer, his arrow, and what
## is drawn over them. A turn of the head draws that again, and the map under it keeps its picture.
var over := Control.new()
var _drawn_center := Vector2.INF
var _drawn_view: Array = []
## The plan of the sky city cut into triangles once. A new plan brings a new list of outlines.
var _plan_rows: Array = []
var _plan_points := PackedVector2Array()
var _plan_colors := PackedColorArray()
var _plan_index := PackedInt32Array()
## A pony's disc is drawn once, on a small sheet of its own, and then only moved. All of them drawn
## again with every step cost more than the rest of the map. Marker id -> {sheet, look, on}.
var _discs: Dictionary = {}
const DISC_ORDER := -4096 # Under `over`, a child of the map like the sheets.
## No look at the places of the town was needed when the last one was due.
var places_wait := false
## One name tag, recoloured for each name as it is drawn (_tag()).
var _tag_box := STYLE.box(STYLE.INK, Color.WHITE, 1, 7, 0, 0)

func _ready() -> void:
	add_to_group("world_map_views")
	set_process(false)
	_load_preferences()
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_aerial.changed.connect(_aerial_changed)
	add_child(_aerial)
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(over)
	over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	over.draw.connect(_draw_over)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# The Overhaul's farm has moved. Its farmhouse supplies the real label.
	var relocated_farm := FileAccess.file_exists("res://world/towns/horseville/density/houses.json")
	for region in WorldLayout.regions():
		if relocated_farm and region.id == "sweet_apple_acres": continue
		if region.get("phase"): continue
		markers.append({"id": str(region.id), "name": str(region.name), "kind": str(region.kind),
			"position": Vector2(float(region.center[0]), float(region.center[2]))})
	markers.append_array(LOCAL_PLACES.defaults())
	resized.connect(queue_redraw)
	mouse_exited.connect(func(): hovered_id = ""; queue_redraw())

## Activities publish only when availability changes; no aerial rebake or polling.
func set_activity_markers(owner_id: String, values: Array[Dictionary]) -> void:
	markers = markers.filter(func(marker: Dictionary): return marker.get("activity_owner", "") != owner_id)
	for value: Dictionary in values:
		var marker: Dictionary = value.duplicate(true)
		marker.activity_owner = owner_id
		markers.append(marker)
	if selected_id.begins_with("activity:") and selected_marker().is_empty(): selected_id = ""
	queue_redraw()

func _aerial_changed() -> void:
	if not is_visible_in_tree(): return
	queue_redraw()
	var viewport := get_viewport()
	if viewport is SubViewport and viewport.render_target_update_mode in [SubViewport.UPDATE_DISABLED, SubViewport.UPDATE_ONCE]:
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _load_preferences() -> void:
	if preferences_path.is_empty(): return
	var config := ConfigFile.new()
	if config.load(preferences_path) != OK: return
	var locked: Variant = config.get_value("view", "keep_zoom", false)
	var saved: Variant = config.get_value("view", "zoom", zoom)
	if not locked is bool or not locked: return
	if not (saved is float or saved is int) or not is_finite(float(saved)) or float(saved) <= 0: return
	zoom_locked = true
	zoom = clampf(float(saved), 0.008, MAX_ZOOM)

func set_zoom_locked(value: bool) -> void:
	if zoom_locked == value: return
	zoom_locked = value
	_save_pending = true
	save_preferences()
	zoom_lock_changed.emit(value)

func save_preferences() -> void:
	if not _save_pending: return
	_save_pending = false
	set_process(false)
	if preferences_path.is_empty(): return
	var config := ConfigFile.new()
	config.load(preferences_path)
	config.set_value("view", "keep_zoom", zoom_locked)
	config.set_value("view", "zoom", zoom)
	if config.save(preferences_path) != OK:
		push_warning("Could not save map zoom preference: " + preferences_path)

func _process(delta: float) -> void:
	_save_delay -= delta
	if _save_delay <= 0: save_preferences()

func _exit_tree() -> void:
	save_preferences()

func world_to_map(point: Vector2) -> Vector2:
	return (point - center) * zoom + size * 0.5

func map_to_world(point: Vector2) -> Vector2:
	return (point - size * 0.5) / zoom + center

func set_location(position_3d: Vector3, forward: Vector3) -> void:
	var point := Vector2(position_3d.x, position_3d.z)
	var heading := Vector2(forward.x, forward.z)
	if heading.length_squared() < 0.0001: heading = live_heading
	heading = heading.normalized()
	var changed := not has_position or not _drawn_live.is_finite() \
		or point.distance_squared_to(_drawn_live) * zoom * zoom > REDRAW_PIXELS * REDRAW_PIXELS
	var plan: RefCounted = WAYS.plan(position_3d) if WAYS.here != null else null
	if plan != streets:
		streets = plan
		changed = true
	live_position = point; live_heading = heading; has_position = true
	if following: center = live_position
	if changed: queue_redraw()
	elif heading.distance_squared_to(_drawn_heading) > 0.0001: over.queue_redraw()

## For a host that asks many times a second (world_map_vr.gd): the whole map again when something on it
## differs or has moved a visible step, else only the pointer and the arrow over it.
func refresh() -> void:
	if _drawn_view != [zoom, size, selected_id, hovered_id, label_font_size, compact] \
			or center.distance_squared_to(_drawn_center) * zoom * zoom > REDRAW_PIXELS * REDRAW_PIXELS: queue_redraw()
	else: over.queue_redraw()

## The words for a chosen place in the sky city and the line to walk, or "" for every other choice.
## The way is looked up again only after a metre of travel.
func sky_status(from: Vector3) -> String:
	var row := selected_marker() if WAYS.here != null and not selected_id.is_empty() else {}
	if not row.get("sky", false):
		if not _trail.is_empty():
			_trail = PackedVector2Array()
			queue_redraw()
		_way = {}
		_way_from = Vector3.INF
		return ""
	var to: Vector3 = row.landing
	if _way_from.distance_squared_to(from) > 1.0 or _way_to.distance_squared_to(to) > 1.0:
		_way_from = from
		_way_to = to
		_way = WAYS.guide(from, to)
		_trail = PackedVector2Array()
		for p: Vector3 in _way.get("line", PackedVector3Array()): _trail.append(Vector2(p.x, p.z))
		queue_redraw()
	return LOCAL_PLACES.sky_words(row, from, _way)

func follow() -> void:
	following = true
	if has_position: center = live_position
	queue_redraw()

func frame_player() -> void:
	if zoom_locked: follow(); return
	if not has_position: frame_world(); return
	zoom = clampf(minf(size.x, size.y) / (OPEN_RADIUS_M * 2.0), 0.008, MAX_ZOOM)
	follow()

func frame_world() -> void:
	if zoom_locked: return
	var bounds := _aerial.frame_bounds()
	if not _aerial.available():
		if markers.is_empty(): return
		bounds = Rect2(markers[0].position, Vector2.ZERO)
		for marker in markers: bounds = bounds.expand(marker.position)
		bounds = bounds.grow(700)
	center = bounds.get_center()
	zoom = minf(size.x / bounds.size.x, size.y / bounds.size.y)
	following = false; queue_redraw()

func zoom_at(factor: float, pixel: Vector2) -> void:
	var before := map_to_world(pixel)
	zoom = clampf(zoom * factor, 0.008, MAX_ZOOM)
	center += before - map_to_world(pixel)
	following = false; queue_redraw()
	if zoom_locked:
		_save_pending = true; _save_delay = 0.35
		set_process(true)

func select_marker(id: String) -> void:
	for marker in markers + pony_markers:
		if marker.id != id: continue
		selected_id = id; marker_selected.emit(marker); queue_redraw(); return

func marker_at(pixel: Vector2) -> Dictionary:
	var best := {}; var distance := 14.0
	for marker in markers:
		if marker.get("local_place", false) and marker.id != selected_id and LOCAL_PLACES.opacity(zoom) <= 0: continue
		var d := world_to_map(marker.position).distance_to(pixel)
		if d < distance: distance = d; best = marker
	# Drawn on top of place markers; allow selecting the actual coat-colored disc.
	var pony_distance := INF
	for marker in pony_markers:
		var d := world_to_map(marker.position).distance_to(pixel)
		# Exactly stacked discs (residents parked on one place point) resolve to the lowest id.
		if d <= pony_radius()+3 and (d < pony_distance or (d == pony_distance and marker.id < best.id)): pony_distance=d; best=marker
	return best

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed: zoom_at(1.25, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed: zoom_at(0.8, event.position)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if compact and event.pressed: expand_requested.emit()
			elif event.pressed: _dragging = true; _press = event.position; _drag_distance = 0
			else:
				_dragging = false
				if _drag_distance < 5:
					var marker := marker_at(event.position)
					if not marker.is_empty(): select_marker(marker.id)
		accept_event()
	elif event is InputEventMouseMotion:
		if _dragging:
			_drag_distance += event.relative.length()
			center -= event.relative / zoom; following = false
		var marker := marker_at(event.position)
		var previous := hovered_id
		hovered_id = str(marker.get("id", ""))
		tooltip_text = str(marker.get("name", "")) + (" · " + str(marker.tracking) if marker.has("tracking") else "")
		if marker.has("position"): tooltip_text += " · X %.1f  Z %.1f" % [marker.position.x, marker.position.y]
		if _dragging or previous != hovered_id: queue_redraw()
		accept_event()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT: _dragging = false
	elif what == NOTIFICATION_PREDELETE:
		for disc: Dictionary in _discs.values(): RenderingServer.free_rid(disc.sheet)

func _label_order() -> Array:
	if is_same(markers, _order_source) and markers.size() == _order.size() and _order_position == live_position \
			and _order_selected == selected_id and _order_hovered == hovered_id:
		return _order
	_order_source = markers
	_order_position = live_position
	_order_selected = selected_id
	_order_hovered = hovered_id
	_order = _in_order(markers)
	return _order

## Chosen names first, then the landmarks, shops and homes of the town, then regions. Nearest first in each.
func _in_order(rows: Array) -> Array:
	var keys: Array = []
	for i: int in rows.size():
		var row: Dictionary = rows[i]
		var rank := 0 if row.id == selected_id or row.id == hovered_id else 3
		if not row.get("local_place", false): rank += 2
		elif row.kind != "landmark": rank += 1
		keys.append([rank, row.position.distance_squared_to(live_position), i])
	keys.sort()
	var ordered: Array = []
	for key: Array in keys: ordered.append(rows[key[2]])
	return ordered

## The rows that can show on the small map. It moves with every step, and most places lie outside it.
func _in_view(area: Rect2) -> Array:
	var rows: Array = []
	var places := LOCAL_PLACES.opacity(zoom) > 0.0
	for row: Dictionary in markers:
		if not places and row.get("local_place", false) and row.id != selected_id: continue
		if area.has_point(world_to_map(row.position)): rows.append(row)
	return rows

func _draw() -> void:
	_drawn_transport.clear()
	for key in _transport: _drawn_transport[key] = _transport[key].position
	_drawn_ponies = pony_markers; _drawn_live = live_position if has_position else Vector2.INF
	_drawn_center = center; _drawn_view = [zoom, size, selected_id, hovered_id, label_font_size, compact]
	over.queue_redraw()
	var font: Font = STYLE.BOLD
	# Deep blue-violet beyond the world's edge, between its sea and the card around it.
	draw_rect(Rect2(Vector2.ZERO, size), Color("22203f"))
	if _aerial.available():
		_aerial.draw_into(self)
	else:
		var top_left := WorldLayout.canon_to_world(Vector2.ZERO)
		var metres: float = WorldLayout.data().canon.m_per_px
		draw_texture_rect(ATLAS, Rect2(world_to_map(top_left), ATLAS.get_size() * metres * zoom), false, Color(0.78, 0.81, 0.81))
	if streets != null:
		_draw_sky()
		_draw_streets()
	var area := Rect2(Vector2(5, 5), size - Vector2(10, 10))
	var ordered := _in_order(_in_view(area)) if compact else _label_order()
	var labels: Array[Rect2] = []
	if has_position: labels.append(Rect2(world_to_map(live_position) - Vector2(16, 17), Vector2(69, 34)))
	# The compact map's name budget (four, the YOU tag counting as one) ignores the reserved spots.
	var placed := 1 if has_position else 0
	# Names keep clear of the scale bar, the north disc and the pony discs drawn over them
	# (thread 43671981: "Berry Punch & Ruby Pinch's home" under the minimap's scale bar, names
	# hidden under pony icons on the big map).
	var length_m := _scale_length()
	labels.append(_scale_rect(length_m, font))
	labels.append(Rect2(Vector2(size.x - 32, 4), Vector2(28, 28)))
	var disc := pony_radius() + 2.0
	for marker: Dictionary in pony_markers:
		var at := world_to_map(marker.position)
		if area.grow(disc).has_point(at): labels.append(Rect2(at - Vector2.ONE * disc, Vector2.ONE * disc * 2.0))
	if has_position:
		# Leave the live arrow and the small YOU legend clear, including at
		# a platform where the train and the observer can share a pixel.
		labels.append(Rect2(world_to_map(live_position)-Vector2(17.,17.),Vector2(66.,34.)))
		for marker in markers:
			if marker.id == selected_id and _trail.size() < 2: draw_dashed_line(world_to_map(live_position), world_to_map(marker.position), GOLD, 1.5, 6)
	for marker in ordered:
		var pixel := world_to_map(marker.position)
		if not area.has_point(pixel): continue
		var chosen: bool = marker.id == selected_id or marker.id == hovered_id
		var local: bool = marker.get("local_place", false)
		# A nearby stop under the own-position arrow has a live bearing and
		# distance in the compact status bar. Reserve this space for the arrow.
		if compact and marker.id==selected_id and (selected_id.begins_with("cantertown:place:") or marker.get("sky",false) or marker.kind=="transport") and has_position and pixel.distance_squared_to(world_to_map(live_position))<68.*68.:continue
		var alpha := LOCAL_PLACES.opacity(zoom) if local and marker.id != selected_id else 1.0
		if alpha <= 0: continue
		var color := GOLD if marker.kind in ["town", "city", "village", "sky_city", "farm"] else Color("acd2b0")
		draw_circle(pixel, 7 if chosen else 5, Color(INK, alpha))
		draw_circle(pixel, 4.5 if chosen else 3, Color(GOLD if chosen else color, alpha))
		if marker.kind == "transport":
			var tint := GOLD if chosen else CYAN
			draw_circle(pixel, 10, INK, true, -1., true)
			draw_arc(pixel, 9., 0., TAU, 24, tint, 1.35, true)
			if marker.get("symbol") == "rail":
				draw_rect(Rect2(pixel+Vector2(-4,-5),Vector2(8,8)),tint)
				draw_rect(Rect2(pixel+Vector2(-3,-4),Vector2(6,3)),INK)
				for side in [-1.,1.]:
					draw_line(pixel+Vector2(side*2,3),pixel+Vector2(side*4,5),tint,1.5,true)
					draw_circle(pixel+Vector2(side*2,1),.9,INK)
			else:
				draw_circle(pixel, 4., tint)
		elif marker.get("activity", "") == "apple_bucking":
			# Two lobes, a tapered base and green leaf: visible even on the wrist map.
			draw_colored_polygon(PackedVector2Array([pixel+Vector2(-5,0),pixel+Vector2(5,0),pixel+Vector2(3,6),pixel+Vector2(-3,6)]), Color("f46950"))
			draw_circle(pixel+Vector2(-2,-1),3.5,Color("f46950"))
			draw_circle(pixel+Vector2(2,-1),3.5,Color("f46950"))
			draw_line(pixel+Vector2(0,-4),pixel+Vector2(4,-7),Color("a7d875"),2.5,true)
		elif marker.get("activity", "") == "trixie_show":
			# Trixie's own map mark in a ring that flashes while her show is on (show_runtime.gd).
			var radius := pony_radius() + 3.0
			var lit: bool = marker.get("flash", false)
			draw_circle(pixel, radius + 3.0, Color(GOLD if lit else INK, alpha))
			draw_circle(pixel, radius, Color(0.45, 0.6, 1.0, alpha))
			PONY_DATA.load_icons()
			var icon: Dictionary = PONY_DATA.icons.get("trixie", {})
			if not icon.is_empty() and PONY_DATA.atlas != null:
				var rect: Array = icon.rect
				var side := radius * sqrt(2.0)
				draw_texture_rect_region(PONY_DATA.atlas, Rect2(pixel - Vector2.ONE * side * 0.5, Vector2.ONE * side), Rect2(rect[0], rect[1], rect[2], rect[3]), Color(1, 1, 1, alpha))
		if compact and placed >= 4 and not chosen: continue
		var place_font: Font = PLACE_FONT if local else font
		var font_size: int = LOCAL_PLACES.FONT_SIZE if local else label_font_size
		# Drawn by hand, so not translated: the display names go in here (world/names/names.gd).
		var shown := NAMES.rename_text(str(marker.name))
		var text_size := place_font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var spot: Vector2 = pixel
		if marker.kind == "transport" and has_position and pixel.distance_squared_to(world_to_map(live_position))<36.*36.:
			if compact: continue
			spot.y += 33. if pixel.y<size.y*.5 else -33.
		var box := place_label(spot, text_size + Vector2(12, 6), size, labels)
		if not box.has_area():
			# The chosen name always shows, on its usual right-hand spot.
			if not chosen: continue
			box = place_label(spot, text_size + Vector2(12, 6), size, [])
		var pos := box.position
		placed += 1
		labels.append(box.grow(3))
		_tag(self, box, chosen, alpha)
		draw_string(place_font, pos + Vector2(6, font_size + 2), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(GOLD if chosen else STYLE.CREAM, alpha))
	_place_ponies(area)

func _draw_over() -> void:
	_drawn_heading = live_heading
	var font: Font = STYLE.BOLD
	_draw_chosen(font, Rect2(Vector2(5, 5), size - Vector2(10, 10)))
	if cursor.x >= 0:
		over.draw_arc(cursor, 9, 0, TAU, 24, CYAN, 2.0, true); over.draw_circle(cursor, 2, CYAN)
	if has_position:
		var pixel := world_to_map(live_position)
		if Rect2(Vector2(5, 5), size - Vector2(10, 10)).has_point(pixel):
			var side := Vector2(-live_heading.y, live_heading.x)
			var arrow := PackedVector2Array([pixel + live_heading * 12, pixel - live_heading * 8 + side * 8, pixel - live_heading * 4, pixel - live_heading * 8 - side * 8])
			over.draw_circle(pixel, 16, Color(0.02, 0.1, 0.15, 0.85))
			over.draw_colored_polygon(arrow, CYAN)
			over.draw_string_outline(font, pixel + Vector2(18, 5), "YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, INK)
			over.draw_string(font, pixel + Vector2(18, 5), "YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, CYAN)
	# North on a small dusk disc.
	var north := Vector2(size.x - 18, 18)
	over.draw_circle(north, 12, Color(STYLE.INK, 0.85))
	over.draw_arc(north, 12, 0, TAU, 32, Color(STYLE.LILAC, 0.7), 1.0, true)
	var n_size := font.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	over.draw_string(font, north + Vector2(-n_size.x * 0.5, 5), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, STYLE.CREAM)
	var from := Vector2(14, size.y - 16)
	var length_m := _scale_length()
	over.draw_line(from, from + Vector2(length_m * zoom, 0), Color.WHITE, 2)
	var scale_text := _scale_text(length_m)
	over.draw_string_outline(font, from - Vector2(0, 7), scale_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, INK)
	over.draw_string(font, from - Vector2(0, 7), scale_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


## The photo of the world shows the forest under the city. While he stands up there the sky lies over it:
## closed under the streets and the small map, soft at its rim, so the big map still leads home.
const SKY_BLUE := Color("5f82bd")
static var _sky: GradientTexture2D
func _draw_sky() -> void:
	if _sky == null:
		var fade := Gradient.new()
		fade.offsets = PackedFloat32Array([0.0, 0.76, 1.0])
		fade.colors = PackedColorArray([SKY_BLUE, SKY_BLUE, Color(SKY_BLUE, 0.0)])
		_sky = GradientTexture2D.new()
		_sky.gradient = fade
		_sky.fill = GradientTexture2D.FILL_RADIAL
		_sky.fill_from = Vector2(0.5, 0.5)
		_sky.fill_to = Vector2(1.0, 0.5)
		_sky.width = 256
		_sky.height = 256
	var air: AABB = streets.box
	var middle := Vector2(air.get_center().x, air.get_center().z)
	var reach := Vector2(air.size.x, air.size.z) * 0.95 + Vector2.ONE * 160.0
	draw_texture_rect(_sky, Rect2(world_to_map(middle - reach), reach * 2.0 * zoom), false)

## The plan of the sky city, the lowest street first, and the way to walk on top.
func _draw_streets() -> void:
	var rows: Array = streets.outlines()
	if not is_same(rows, _plan_rows): _cut_plan(rows)
	if not _plan_index.is_empty():
		draw_set_transform(size * 0.5 - center * zoom, 0.0, Vector2.ONE * zoom)
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _plan_index, _plan_points, _plan_colors)
		draw_set_transform(Vector2.ZERO)
	for i in _trail.size() - 1:
		draw_line(world_to_map(_trail[i]), world_to_map(_trail[i + 1]), INK, 5.0, true)
	for i in _trail.size() - 1:
		draw_line(world_to_map(_trail[i]), world_to_map(_trail[i + 1]), GOLD, 2.5, true)

## One list in the order of the outlines, so what lies higher still covers what is under it.
func _cut_plan(rows: Array) -> void:
	_plan_rows = rows
	_plan_points = PackedVector2Array(); _plan_colors = PackedColorArray(); _plan_index = PackedInt32Array()
	for row: Dictionary in rows:
		var first := _plan_points.size()
		for corner: int in Geometry2D.triangulate_polygon(row.poly): _plan_index.append(first + corner)
		_plan_points.append_array(row.poly)
		var tint: Color = ROOM if row.room else STREET
		for i: int in row.poly.size(): _plan_colors.append(tint)

## The scale bar's round length in metres for the current zoom.
func _scale_length() -> float:
	var length_m := pow(10.0, floor(log(90.0 / zoom) / log(10.0)))
	if length_m * zoom < 35: length_m *= 5
	return length_m

func _scale_text(length_m: float) -> String:
	return "%.1f km" % (length_m / 1000) if length_m >= 1000 else "%d m" % int(length_m)

## The bottom-left corner the scale bar and its figure take (bar at y - 16, text 7 px above it).
func _scale_rect(length_m: float, font: Font) -> Rect2:
	var text_width := font.get_string_size(_scale_text(length_m), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var width := maxf(length_m * zoom, text_width) + 8.0
	return Rect2(Vector2(10, size.y - 34), Vector2(width, 24))

## A free spot for a name tag of `box_size` beside the marker at `pixel`, inside a map of
## `bounds`: right of the dot first (the usual spot), then left, below and above. Rect2() when
## every spot overlaps one of `occupied`.
static func place_label(pixel: Vector2, box_size: Vector2, bounds: Vector2, occupied: Array) -> Rect2:
	var spots: Array[Vector2] = [pixel + Vector2(10, -11), pixel + Vector2(-10 - box_size.x, -11),
		pixel + Vector2(-box_size.x * .5, 9), pixel + Vector2(-box_size.x * .5, -box_size.y - 9)]
	for spot: Vector2 in spots:
		var pos := Vector2(clampf(spot.x, 4, maxf(4, bounds.x - box_size.x)), clampf(spot.y, 4, maxf(4, bounds.y - 22)))
		var box := Rect2(pos, box_size)
		var free := true
		for taken: Rect2 in occupied:
			if taken.intersects(box): free = false; break
		if free: return box
	return Rect2()


# Transport pins share the map's update cadence. Keep each live dictionary
# stable while the vehicle moves. Only departures, arrivals and renames
# invalidate menu and label caches. Accept public data, never callbacks,
# teleport points, character references or private manifests.
func _update_transport(reference: Node3D) -> void:
	if not is_instance_valid(reference) or not reference.is_inside_tree(): return
	var seen := {}
	var rebuild := false
	var redraw := false
	var area := Rect2(Vector2.ZERO,size).grow(16.)
	var limit := REDRAW_PIXELS * REDRAW_PIXELS / maxf(zoom * zoom, 1e-12)
	for service in reference.get_tree().get_nodes_in_group("public_transport"):
		if not service is Node3D or service.is_queued_for_deletion() or not service.has_method("transport_markers"): continue
		if service.get_world_3d() != reference.get_world_3d(): continue
		var rows: Variant = service.transport_markers()
		if not rows is Array: continue
		for entry in rows:
			if not entry is Dictionary or not entry.get("at") is Vector3 or not entry.at.is_finite(): continue
			if not entry.get("id") is String or not entry.id.is_valid_identifier(): continue
			if not entry.get("name") is String or entry.name.is_empty(): continue
			var key := "transit:" + str(entry.id)
			if seen.has(key): continue
			var point := Vector2(entry.at.x,entry.at.z)
			var pin: Dictionary = _transport.get(key, {"id":key,"kind":"transport"})
			var title: String = entry.name.strip_edges().left(72)
			var symbol := "rail" if entry.get("symbol") == "rail" else "vehicle"
			if pin.get("name") != title or pin.get("symbol") != symbol: rebuild = true
			pin.name = title
			pin.position = point
			pin.symbol = symbol
			pin.tracking = str(entry.get("tracking","")).left(80)
			if key == hovered_id:
				tooltip_text = title + " · " + pin.tracking + " · X %.1f  Z %.1f" % [point.x,point.y]
			seen[key] = pin
			var before: Vector2 = _drawn_transport.get(key,point)
			if before.distance_squared_to(point) > limit and (selected_id == key or area.has_point(world_to_map(before)) or area.has_point(world_to_map(point))):
				redraw = true
	for key in _transport:
		if seen.has(key): continue
		rebuild = true
		if key == selected_id: selected_id = ""
		if key == hovered_id:
			hovered_id = ""
			tooltip_text = ""
	_transport = seen
	if rebuild:
		markers = markers.filter(func(row: Dictionary): return row.get("kind") != "transport")
		markers.append_array(seen.values())
	if redraw or rebuild: queue_redraw()


func update_ponies(reference: Node3D, force := false) -> void:
	_update_transport(reference)
	var now := Time.get_ticks_msec()
	# The small map over the land is too far out for shops and homes (_in_view). Their list then waits
	# until the map opens or comes near enough, or a place on it is chosen.
	places_wait = not force and compact and selected_id.is_empty() and LOCAL_PLACES.opacity(zoom) <= 0.0
	if force or not places_wait and now >= _local_refresh_at:
		_local_refresh_at = now + 2000
		var places: Array = LOCAL_PLACES.sample(reference)
		# Retain offline civic anchors when town is unloaded, never default residents.
		var seen := {}
		for place: Dictionary in places: seen[place.id] = true
		for place: Dictionary in LOCAL_PLACES.defaults():
			if not seen.has(place.id): places.append(place)
		var old: Array = markers.filter(func(row: Dictionary): return row.get("local_place", false))
		if old != places:
			markers = markers.filter(func(row: Dictionary): return not row.get("local_place", false))
			markers.append_array(places)
			if selected_id.begins_with("house:") and selected_marker().is_empty(): selected_id = ""
			queue_redraw()
	var next: Array = pony_data.sample(reference, force)
	if next != pony_markers:
		pony_markers = next
		if selected_id.begins_with("pony:") and selected_marker().is_empty(): selected_id=""
		if _ponies_moved(): queue_redraw()

## Whether the markers differ visibly from the ones last drawn.
func _ponies_moved() -> bool:
	if pony_markers.size() != _drawn_ponies.size(): return true
	var limit := REDRAW_PIXELS * REDRAW_PIXELS / maxf(zoom * zoom, 1e-12)
	for i in pony_markers.size():
		var a: Dictionary = pony_markers[i]; var b: Dictionary = _drawn_ponies[i]
		for key: String in MARKER_KEYS:
			if a.get(key) != b.get(key): return true
		var at: Vector2 = a.get("position", Vector2.INF)
		if not at.is_finite() or at.distance_squared_to(b.get("position", Vector2.INF)) > limit: return true
	return false

func selected_marker() -> Dictionary:
	for marker: Dictionary in markers + pony_markers:
		if marker.id == selected_id: return marker
	return {}

func pony_radius() -> float:
	return 7.0 if compact else (21.0 if label_font_size>=20 else 17.0)

## Every pony but the chosen ones: her disc moves to where she is now.
func _place_ponies(area: Rect2) -> void:
	var radius := pony_radius()
	var reach := area.grow(radius)
	var shown := {}
	for marker: Dictionary in pony_markers:
		if marker.id == selected_id or marker.id == hovered_id: continue
		var pixel := world_to_map(marker.position)
		if not reach.has_point(pixel): continue
		var look: Array = [marker.coat, marker.icon_id, marker.tracking == "Live", radius, PONY_DATA.atlas != null]
		var disc: Dictionary = _discs.get(marker.id, {})
		if disc.is_empty():
			disc = {"sheet": RenderingServer.canvas_item_create(), "look": [], "on": true}
			RenderingServer.canvas_item_set_parent(disc.sheet, get_canvas_item())
			# The picture is taken once, so a sheet must be in its place at once, not on its way there.
			RenderingServer.canvas_item_set_interpolated(disc.sheet, false)
			RenderingServer.canvas_item_set_default_texture_filter(disc.sheet, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
			_discs[marker.id] = disc
		if disc.look != look:
			disc.look = look
			RenderingServer.canvas_item_clear(disc.sheet)
			_paint_disc(disc.sheet, Vector2.ZERO, marker, radius, false)
		RenderingServer.canvas_item_set_transform(disc.sheet, Transform2D(0.0, pixel))
		RenderingServer.canvas_item_set_draw_index(disc.sheet, DISC_ORDER + shown.size())
		if not disc.on:
			disc.on = true
			RenderingServer.canvas_item_set_visible(disc.sheet, true)
		shown[marker.id] = true
	for id: String in _discs.keys():
		if shown.has(id): continue
		if _discs.size() > pony_markers.size() + 32:
			RenderingServer.free_rid(_discs[id].sheet)
			_discs.erase(id)
		elif _discs[id].on:
			_discs[id].on = false
			RenderingServer.canvas_item_set_visible(_discs[id].sheet, false)

func _paint_disc(sheet: RID, pixel: Vector2, marker: Dictionary, radius: float, chosen: bool) -> void:
	RenderingServer.canvas_item_add_circle(sheet, pixel, radius + 2, INK)
	RenderingServer.canvas_item_add_circle(sheet, pixel, radius, marker.coat)
	if marker.tracking == "Live" or chosen:
		_ring(sheet, pixel, radius, 0, TAU, 40, GOLD if chosen else Color(.95,.97,1,.9), 1.5)
	else:
		for segment in 8: _ring(sheet, pixel, radius, segment*TAU/8, (segment+.55)*TAU/8, 5, Color(.85,.9,.95), 1.0)
	var icon: Dictionary = PONY_DATA.icons.get(marker.icon_id, {})
	if not icon.is_empty() and PONY_DATA.atlas != null:
		var rect: Array = icon.rect
		# Inscribed square guarantees every mark pixel remains inside the circle.
		var side := radius * sqrt(2.0)
		RenderingServer.canvas_item_add_texture_rect_region(sheet, Rect2(pixel - Vector2.ONE * side * .5, Vector2.ONE * side), PONY_DATA.atlas.get_rid(), Rect2(rect[0], rect[1], rect[2], rect[3]))

## As draw_arc() with smooth edges, on any sheet.
static func _ring(sheet: RID, pixel: Vector2, radius: float, from: float, to: float, points: int, color: Color, width: float) -> void:
	var line := PackedVector2Array()
	for i in points: line.append(pixel + Vector2.from_angle(from + (to - from) * i / (points - 1.0)) * radius)
	RenderingServer.canvas_item_add_polyline(sheet, line, PackedColorArray([color]), width, true)

## The selected pony and the one under the pointer lie over all others, each with her line and name.
func _draw_chosen(font: Font, area: Rect2) -> void:
	if selected_id.is_empty() and hovered_id.is_empty(): return
	var radius := pony_radius()
	for marker: Dictionary in pony_markers:
		if marker.id != selected_id and marker.id != hovered_id: continue
		var pixel := world_to_map(marker.position)
		if not area.grow(radius).has_point(pixel): continue
		if has_position and not (marker.id==selected_id and _trail.size()>1):
			over.draw_dashed_line(world_to_map(live_position),pixel,GOLD,1.5,6)
		_paint_disc(over.get_canvas_item(), pixel, marker, radius, true)
		if not compact:
			var label: String=NAMES.rename_text(str(marker.name))
			var width:=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,label_font_size).x
			var at:=pixel+Vector2(radius+5,-label_font_size*.5)
			at.x=clampf(at.x,4,maxf(4,size.x-width-12)); at.y=clampf(at.y,4,maxf(4,size.y-label_font_size-8))
			_tag(over,Rect2(at-Vector2(5,0),Vector2(width+10,label_font_size+7)),true)
			over.draw_string(font,at+Vector2(0,label_font_size),label,HORIZONTAL_ALIGNMENT_LEFT,-1,label_font_size,GOLD)


## A name's tag: rounded dusk, a faint rim, gold for the chosen one.
func _tag(sheet: Control, box: Rect2, chosen: bool, alpha := 1.0) -> void:
	_tag_box.bg_color = Color(STYLE.INK, 0.88 * alpha)
	_tag_box.border_color = Color(GOLD, 0.8 * alpha) if chosen else Color(1, 1, 1, 0.16 * alpha)
	sheet.draw_style_box(_tag_box, box)
