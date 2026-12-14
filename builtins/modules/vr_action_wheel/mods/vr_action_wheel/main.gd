extends Node

const FACE := preload("res://mods/vr_action_wheel/wheel_face.gd")
const SCHEDULE := preload("res://world/ai/pony_schedule.gd")
const FILTER := "vr_action_wheel.actions"
var game: Node
var wheel: Sprite3D
var viewport: SubViewport
var face: FACE
var actions: Array = []
var extras: Array = []
var armed := false
var keyboard_mode := false
var pending_carry := ""
@onready var clock := get_node("/root/TimeOfDay")

func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	var mods := get_parent()
	mods.world_ready.connect(_world_ready)
	mods.world_closed.connect(_world_closed)
	if is_instance_valid(mods.game): _world_ready(mods.game)

func _world_ready(world: Node) -> void:
	game = world

func _world_closed(_world: Node) -> void:
	close()
	pending_carry = ""
	set_physics_process(false)
	game = null

func owns_map(map: Node) -> bool:
	return is_instance_valid(game) and game.world_map == map and game.xr_active

func available() -> bool:
	if not is_instance_valid(game) or not game.xr_active or game.title_active or game.player_sleeping or get_tree().paused: return false
	var ui: Node = game.inventory
	if not is_instance_valid(ui) or not is_instance_valid(ui.camera) or not is_instance_valid(ui.player_body): return false
	if ui.hud_hidden or ui.player_body.controls_locked or game.get_node_or_null("LoadingCover") != null: return false
	if is_instance_valid(game.world_map) and (game.world_map.opened or game.world_map.get("_dream_suspended") == true): return false
	return not get_node("/root/Settings").typing_guard.active()

func toggle() -> void:
	if is_instance_valid(wheel):
		close()
		return
	if not available(): return
	var ui: Node = game.inventory
	var head: Transform3D = ui.camera.global_transform.orthonormalized()
	if not head.is_finite(): return
	wheel = Sprite3D.new()
	wheel.name = "ActionWheel"
	game.add_child(wheel)
	wheel.global_transform = Transform3D(head.basis, head * Vector3(0, -0.045, -0.76))
	wheel.pixel_size = 0.00081
	wheel.no_depth_test = true
	wheel.render_priority = 100
	wheel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewport = SubViewport.new()
	viewport.size = FACE.CANVAS
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	wheel.add_child(viewport)
	face = FACE.new()
	face.highlight_invalidated.connect(_reset_selection.bind("Slot changed"))
	face.size = FACE.CANVAS
	viewport.add_child(face)
	wheel.texture = viewport.get_texture()
	ui.player_body.set_meta("vr_action_wheel_open", true)
	ui.player_body._on_thruster(Vector2.ZERO)
	_root_page()
	set_process(true)

func close() -> void:
	if not is_instance_valid(wheel): return
	if is_instance_valid(game) and is_instance_valid(game.inventory) and is_instance_valid(game.inventory.player_body):
		game.inventory.player_body.remove_meta("vr_action_wheel_open")
	face.show_slots(null)
	wheel.hide()
	wheel.queue_free()
	wheel = null
	face = null
	actions.clear()
	extras.clear()
	keyboard_mode = false
	set_process(false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_PAUSED:
		close()

func _exit_tree() -> void:
	close()

func _root_page() -> void:
	var ui: Node = game.inventory
	_page("Actions", [
		["Briefcase", ui.summon], ["Quick slots", _quick_slots, true], ["Wardrobe", ui._open_clothes],
		["Ponies", _pony_page, true], ["Map", game.world_map.set_open.bind(true)],
		["Saved games", game.save_menu.toggle],
		["Mod actions", _mods_page, true]
	])

func _pony_page() -> void:
	var rows := []
	if is_instance_valid(game.inventory.inspector):
		rows.append(["Inspect", game.inventory.inspector.toggle])
	if is_instance_valid(game.grabber) and game.grabber.has_method("wheel_carry") and game.grabber.has_method("wheel_put_down"):
		rows.append_array([["Pick up", _queue_carry.bind("ordinary")],
			["Bridal carry", _queue_carry.bind("bridal")], ["Put down", _queue_carry.bind("release")]])
	rows.append(["Back", _root_page, true])
	_page("Ponies", rows)

func _mods_page() -> void:
	extras = []
	var supplied: Array = get_parent().filter(FILTER, [], {"game": game})
	var seen := {}
	for row: Variant in supplied:
		if not row is Dictionary: continue
		var id: Variant = row.get("id")
		var label: Variant = row.get("label")
		var run: Variant = row.get("run")
		if not id is String or id.is_empty() or seen.has(id) or not label is String or label.strip_edges().is_empty(): continue
		if not run is Callable or not run.is_valid(): continue
		seen[id] = true
		extras.append([label, run])
	_mods_slice(0)

func _mods_slice(start: int) -> void:
	var rows := extras.slice(start, start + 6)
	if extras.size() > 6: rows.append(["More", _mods_slice.bind(0 if start + 6 >= extras.size() else start + 6), true])
	rows.append(["Back", _root_page, true])
	_page("Mod actions" if not extras.is_empty() else "No mod actions", rows)

func _page(title: String, rows: Array, store: RefCounted = null) -> void:
	actions = rows
	face.labels = rows.map(func(row: Array): return row[0])
	face.show_slots(store)
	face.heading = title
	face.hint = "← →   Enter to choose" if keyboard_mode else "Tilt, then centre"
	_update_clock()
	face.selected = -1
	armed = false
	_refresh()

func _refresh() -> void:
	face.queue_redraw()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _update_clock() -> void:
	var stamp := "Day %d  %s" % [clock.day_number(), clock.time_string()]
	if face.clock_text == stamp: return
	face.clock_text = stamp
	face.weekday = SCHEDULE.day_name()
	_refresh()

func _select(index: int) -> void:
	if index < 0 or index >= actions.size(): return
	var run: Callable = actions[index][1]
	if not run.is_valid():
		close()
		return
	# Navigation rows keep the panel. Leaf actions run after the sticks are released.
	if actions[index].size() == 3:
		run.call()
		return
	close()
	if available(): run.call()

func _process(_delta: float) -> void:
	if not available():
		close()
		return
	_update_clock()
	if keyboard_mode: return
	var controller: XRController3D = game.inventory.controllers.get("left")
	if controller == null or not controller.get_is_active() or not controller.get_has_tracking_data():
		close()
		return
	_stick(controller.get_vector2("primary"))

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or not available(): return
	if event.physical_keycode == KEY_TAB:
		keyboard_mode = not is_instance_valid(wheel)
		toggle()
	elif is_instance_valid(wheel):
		match event.physical_keycode:
			KEY_ESCAPE: close()
			KEY_LEFT, KEY_RIGHT:
				var step := 1 if event.physical_keycode == KEY_RIGHT else -1
				keyboard_mode = true
				_highlight(posmod(face.selected + step, actions.size()) if face.selected >= 0 else 0)
			KEY_ENTER, KEY_KP_ENTER: _select(face.selected)
			_: return
	else: return
	get_viewport().set_input_as_handled()

func _stick(stick: Vector2) -> void:
	if not stick.is_finite():
		close()
		return
	if stick.length() < 0.22:
		if armed and face.selected >= 0: _select(face.selected)
		elif not armed: armed = true
	elif armed and stick.length() >= 0.56:
		var index := FACE.sector(stick, actions.size())
		if face.selected != index:
			_highlight(index)

func _highlight(index: int) -> void:
	face.selected = index
	if index < face.items.size():
		if face.items[index].id != "":
			face.hint = "Equip in right hand"
		elif game.inventory.held.has("right"):
			face.hint = "Store right-hand item"
		else:
			face.hint = "Slot is empty"
	elif not face.items.is_empty():
		face.hint = "Return to Actions"
	_refresh()

func _reset_selection(hint: String) -> void:
	face.hint = hint
	face.selected = -1
	armed = false
	_refresh()

func _quick_slots() -> void:
	var ui: Node = game.inventory
	var rows := []
	for index in ui.HOTBAR.SLOTS:
		rows.append(["Empty", _choose_slot.bind(index), true])
	rows.append(["Back", _root_page, true])
	_page("Quick slots", rows, ui.inventory)

func _choose_slot(index: int) -> void:
	var ui: Node = game.inventory
	var sample: Dictionary = ui.hand_sample("right")
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	if not sample.get("active", false) or not pose.is_finite():
		_reset_selection("Track the right hand")
	elif ui.customizer.opened or (ui.inspector != null and ui.inspector.active):
		_reset_selection("Close the other panel")
	elif ui.hand_busy("right") and not ui.held.has("right"):
		_reset_selection("Right hand is busy")
	elif ui.inventory.slots[index].is_empty():
		if not ui.held.has("right"):
			_reset_selection("Slot is empty")
		elif ui._store_held("right", index):
			close()
		else:
			_reset_selection("Couldn’t store item")
	elif ui._select_slot("right", index, pose):
		close()
	else:
		_reset_selection("Item unavailable")

func _queue_carry(mode: String) -> void:
	pending_carry = mode
	set_physics_process(true)

func _physics_process(_delta: float) -> void:
	set_physics_process(false)
	var mode := pending_carry
	pending_carry = ""
	if not available() or not is_instance_valid(game.grabber): return
	var taken: bool = game.grabber.wheel_put_down() if mode == "release" else game.grabber.wheel_carry(mode == "bridal")
	if not taken:
		toggle()
		if is_instance_valid(wheel):
			_pony_page()
			face.hint = "No pony held" if mode == "release" else "Reach near their chest"
			_refresh()
