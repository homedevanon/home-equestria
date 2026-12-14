extends Node
## What's the time? (modChad): a clock and date tag on the map, from the game's own clock
## (TimeOfDay). Desktop: a child of the mini map's panel, in a corner of the map (mini and
## expanded). VR: the same tag on the opened map, on a small billboard over the left controller
## that shows while the hand is raised into view (wrist watch), and/or head-locked in a corner of
## the view. Settings > What's the time? (settings_ui.gd) has a PC and a VR section; saved per
## player in user://mods/data/whats_the_time/settings.cfg. No game file is replaced.
## VR is untested.
const ID := "whats_the_time"
const TAG := preload("res://mods/whats_the_time/tag.gd")
const SETTINGS_UI := preload("res://mods/whats_the_time/settings_ui.gd")
const HUD_SCRIPT := "res://world/ui/world_map_hud.gd"
const VR_SCRIPT := "res://world/ui/world_map_vr.gd"
const HEAD_HUD := "res://world/ui/head_locked_hud.gd"
## As world/ai/pony_schedule.gd DAYS (calendar day % 7).
const DAYS := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
const CORNERS := ["tl", "tr", "bl", "br"]
const DATES := ["short", "long", "weekday", "day", "none"]
const DEFAULTS := {
	"pc_on": true, "pc_mini": true, "pc_expanded": true, "pc_corner": "tl", "pc_size": 1.0,
	"pc_opacity": 0.45, "pc_icon": true, "pc_hours": "24", "pc_date": "short",
	"vr_on": true, "vr_map": true, "vr_wrist": true, "vr_head": false, "vr_corner": "tl", "vr_size": 1.0,
	"vr_opacity": 0.45, "vr_icon": true, "vr_hours": "24", "vr_date": "short"}
## Gap between the tag and the map's edge.
const EDGE := 6.0
## The map's own corners (world_map_view.gd _draw): the N badge top right (centre 18 px in,
## radius 12) and the scale bar with its figure bottom left (the lowest 34 px).
const NORTH_ROOM := 30.0
const SCALE_ROOM := 36.0
## The VR map's place names are 20 px against the desktop's 13: the tag grows with them.
const VR_MAP_SCALE := 1.6
## The wrist/view tag is drawn at twice its size and shown smaller, to stay sharp up close.
const PORT_SCALE := 2.0
const WRIST_PIXEL := 0.00037   # about 7 cm wide at 100%
const HEAD_PIXEL := 0.0006     # about 11 cm wide, a metre from the eyes
const WRIST_REACH := 0.65      # the hand this close to the head, and
const WRIST_CONE := 0.6        # this far into the view (cosine), shows the watch

var config: Dictionary = DEFAULTS.duplicate()
var _ui: RefCounted
var _tick := 0.0
var _hud: Node
var _pc_tag: Control
var _vr: Node
var _vr_tag: Control
var _port: SubViewport
var _port_tag: Control
var _port_dirty := true
var _wrist: Sprite3D
var _head: Sprite3D


func _ready() -> void:
	_load_config()
	Mods.on_node(HUD_SCRIPT, _on_hud)
	Mods.on_node(VR_SCRIPT, _on_vr)
	_ui = SETTINGS_UI.new(self)
	Mods.on_node("res://world/ui/settings_page.gd", _ui.attach)
	print("[whats_the_time] ready")


## Switched off in Settings > Mods: everything added is taken away again.
func _exit_tree() -> void:
	_drop_pc(); _drop_vr()
	if _ui != null: _ui.call("detach_all")


func defaults() -> Dictionary:
	return DEFAULTS.duplicate()


func _process(delta: float) -> void:
	if is_instance_valid(_wrist): _raise_wrist()
	_tick += delta
	if _tick < 0.25: return
	_tick = 0.0
	_refresh()


func _refresh() -> void:
	var clock := get_node_or_null("/root/TimeOfDay")
	if clock == null: return
	var night := clock.has_method("is_night") and bool(clock.call("is_night"))
	if is_instance_valid(_pc_tag) and is_instance_valid(_hud):
		_pc_tag.call("tell", time_text(clock, "pc"), date_text(clock, "pc"), night)
		_place_pc()
	if is_instance_valid(_vr): _refresh_vr(clock, night)


# --- words ----------------------------------------------------------------------------------

func time_text(clock: Node, prefix: String) -> String:
	var hours := fposmod(float(clock.get("hours")), 24.0)
	var h := int(hours)
	var m := int((hours - h) * 60.0)
	if str(config.get(prefix + "_hours")) == "12":
		return "%d:%02d %s" % [12 if h % 12 == 0 else h % 12, m, "AM" if h < 12 else "PM"]
	return "%02d:%02d" % [h, m]


## The weekday of the calendar day and "Day N" as the game counts the player's stay.
func date_text(clock: Node, prefix: String) -> String:
	var day := int(clock.get("day"))
	var number: int = int(clock.call("day_number")) if clock.has_method("day_number") else day + 1
	var weekday: String = DAYS[posmod(day, 7)]
	match str(config.get(prefix + "_date")):
		"short": return "%s · Day %d" % [weekday.left(3), number]
		"long": return "%s (Day %d)" % [weekday, number]
		"weekday": return weekday
		"day": return "Day %d" % number
	return ""


## Where a tag of `tag` size goes in a map at `origin` of `area` size: the chosen corner, clear
## of the N badge (top right) and the scale bar (bottom left), never outside the map.
func _corner(origin: Vector2, area: Vector2, tag: Vector2, corner: String) -> Vector2:
	var x := EDGE if corner.ends_with("l") else area.x - tag.x - EDGE
	var y := EDGE if corner.begins_with("t") else area.y - tag.y - EDGE
	if corner == "tr": x -= NORTH_ROOM
	if corner == "bl": y -= SCALE_ROOM
	return origin + Vector2(clampf(x, 0.0, maxf(0.0, area.x - tag.x)), clampf(y, 0.0, maxf(0.0, area.y - tag.y)))


# --- desktop --------------------------------------------------------------------------------

func _on_hud(hud: Node) -> void:
	var panel := hud.get("panel") as Control
	if panel == null: return
	_drop_pc()
	_hud = hud
	_pc_tag = TAG.new(); _pc_tag.name = "WhatsTheTimeTag"
	panel.add_child(_pc_tag)
	if hud.has_signal("expanded_changed"): hud.connect("expanded_changed", _on_expanded)
	hud.tree_exiting.connect(_drop_pc, CONNECT_ONE_SHOT)
	_apply()
	print("[whats_the_time] clock on the desktop map")


func _on_expanded(_open: bool) -> void:
	_refresh()


func _place_pc() -> void:
	var expanded := bool(_hud.get("expanded"))
	_pc_tag.visible = bool(config.pc_on) and bool(config.pc_expanded if expanded else config.pc_mini)
	if not _pc_tag.visible: return
	var host := _hud.get("_map_host") as Control
	if host == null: host = _hud.get("map") as Control
	if host == null: return
	_pc_tag.position = _corner(host.position, host.size, _pc_tag.size, str(config.pc_corner))


func _drop_pc() -> void:
	if is_instance_valid(_hud) and _hud.has_signal("expanded_changed") and _hud.is_connected("expanded_changed", _on_expanded):
		_hud.disconnect("expanded_changed", _on_expanded)
	if is_instance_valid(_pc_tag): _pc_tag.queue_free()
	_pc_tag = null; _hud = null


# --- VR (untested) ---------------------------------------------------------------------------

func _on_vr(vr_map: Node) -> void:
	_drop_vr()
	_vr = vr_map
	vr_map.tree_exiting.connect(_drop_vr, CONNECT_ONE_SHOT)


## The VR map builds its viewport in setup(), after it is ready: the pieces are added once it has.
func _build_vr() -> bool:
	var map := _vr.get("map") as Control
	if map == null or not is_instance_valid(_vr.get("viewport")) or map.get_parent() == null: return false
	_vr_tag = TAG.new(); _vr_tag.name = "WhatsTheTimeTag"
	map.get_parent().add_child(_vr_tag)
	# One small picture of the tag for the wrist watch and the view corner.
	_port = SubViewport.new(); _port.name = "WhatsTheTimePort"
	_port.transparent_bg = true; _port.disable_3d = true; _port.gui_disable_input = true
	_port.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_port)
	_port_tag = TAG.new(); _port.add_child(_port_tag)
	var left := _vr.get("left") as Node3D
	if left != null:
		_wrist = _sprite(WRIST_PIXEL); _wrist.name = "WhatsTheTimeWrist"
		_wrist.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_wrist.position = Vector3(0.0, 0.07, 0.03)
		_wrist.visible = false
		left.add_child(_wrist)
	_apply()
	print("[whats_the_time] clock on the VR map%s" % (" and wrist" if left != null else ""))
	return true


func _sprite(pixel: float) -> Sprite3D:
	var sprite := Sprite3D.new()
	sprite.texture = _port.get_texture(); sprite.pixel_size = pixel
	sprite.shaded = false; sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sprite.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return sprite


func _refresh_vr(clock: Node, night: bool) -> void:
	if not is_instance_valid(_vr_tag) and not _build_vr(): return
	var time := time_text(clock, "vr")
	var date := date_text(clock, "vr")
	var map := _vr.get("map") as Control
	_vr_tag.visible = bool(config.vr_on) and bool(config.vr_map)
	var changed: bool = _vr_tag.call("tell", time, date, night)
	if map != null: _vr_tag.position = _corner(map.position, map.size, _vr_tag.size, str(config.vr_corner))
	# The open map redraws ten times a second by itself; this covers a change between those.
	var viewport := _vr.get("viewport") as SubViewport
	if changed and viewport != null and bool(_vr.get("opened")): viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_tend_head()
	if bool(_port_tag.call("tell", time, date, night)) or _port_dirty:
		_port_dirty = false
		_port.size = Vector2i(maxi(2, ceili(_port_tag.size.x)), maxi(2, ceili(_port_tag.size.y)))
		_port.render_target_update_mode = SubViewport.UPDATE_ONCE


## The view-corner tag exists only while its switch is on (the game's head-locked HUD captures
## whatever is registered with it).
func _tend_head() -> void:
	var camera := _vr.get("camera") as Camera3D
	var want := bool(config.vr_on) and bool(config.vr_head) and camera != null
	if want and not is_instance_valid(_head):
		_head = _sprite(HEAD_PIXEL); _head.name = "WhatsTheTimeView"
		_head.no_depth_test = true; _head.render_priority = 90
		camera.add_child(_head)
		load(HEAD_HUD).call("attach", camera, _head)
	elif not want and is_instance_valid(_head):
		_drop_head()
	if is_instance_valid(_head):
		var corner := str(config.vr_corner)
		_head.position = Vector3(-0.3 if corner.ends_with("l") else 0.3, 0.22 if corner.begins_with("t") else -0.22, -1.0)


func _drop_head() -> void:
	if not is_instance_valid(_head): _head = null; return
	var camera := _head.get_parent() as Camera3D
	if camera != null: load(HEAD_HUD).call("detach", camera, _head)
	_head.queue_free(); _head = null


## Raise-to-read: the watch shows while the left hand is near the head and in view.
func _raise_wrist() -> void:
	var camera := _vr.get("camera") as Node3D if is_instance_valid(_vr) else null
	var show := bool(config.vr_on) and bool(config.vr_wrist) and camera != null
	if show:
		var to := _wrist.global_position - camera.global_position
		var distance := to.length()
		show = distance > 0.05 and distance < WRIST_REACH and (-camera.global_basis.z).dot(to / distance) > WRIST_CONE
	_wrist.visible = show


func _drop_vr() -> void:
	_drop_head()
	for node: Variant in [_vr_tag, _wrist, _port]:
		if is_instance_valid(node): (node as Node).queue_free()
	_vr_tag = null; _wrist = null; _port = null; _port_tag = null; _vr = null


# --- settings --------------------------------------------------------------------------------

## Puts the tags in line with the settings, at once.
func _apply() -> void:
	if is_instance_valid(_pc_tag): _pc_tag.call("look", float(config.pc_size), float(config.pc_opacity), bool(config.pc_icon))
	if is_instance_valid(_vr_tag): _vr_tag.call("look", float(config.vr_size) * VR_MAP_SCALE, float(config.vr_opacity), bool(config.vr_icon))
	if is_instance_valid(_port_tag): _port_tag.call("look", float(config.vr_size) * PORT_SCALE, float(config.vr_opacity), bool(config.vr_icon))
	_port_dirty = true
	_refresh()


func _config_path() -> String:
	return Mods.data_folder(ID).path_join("settings.cfg")


func _load_config() -> void:
	var file := ConfigFile.new()
	if file.load(_config_path()) != OK: return
	for key: String in DEFAULTS:
		var value: Variant = file.get_value(ID, key, DEFAULTS[key])
		if typeof(value) == typeof(DEFAULTS[key]) or (DEFAULTS[key] is float and value is int): config[key] = value
	for prefix: String in ["pc", "vr"]:
		if not str(config[prefix + "_corner"]) in CORNERS: config[prefix + "_corner"] = DEFAULTS[prefix + "_corner"]
		if not str(config[prefix + "_date"]) in DATES: config[prefix + "_date"] = DEFAULTS[prefix + "_date"]
		if not str(config[prefix + "_hours"]) in ["24", "12"]: config[prefix + "_hours"] = "24"
		config[prefix + "_size"] = clampf(float(config[prefix + "_size"]), 0.6, 1.6)
		config[prefix + "_opacity"] = clampf(float(config[prefix + "_opacity"]), 0.0, 1.0)


## Changes one setting, saves it and shows it at once.
func set_setting(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key) or config.get(key) == value: return
	config[key] = value
	var file := ConfigFile.new()
	for k: String in config: file.set_value(ID, k, config[k])
	file.save(_config_path())
	_apply()
