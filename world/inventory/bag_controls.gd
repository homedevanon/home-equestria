extends RefCounted
## Manage the UI gesture independently of the item's physical ownership.
## A drag is just a proposed slot move until its release lands on the lid.
const HOTBAR := preload("res://world/inventory/wrist_hotbar.gd")
const VIEW := preload("res://world/inventory/inventory_view.gd")
const ORDER := preload("res://world/inventory/bag_order.gd")
var host: Node3D
var ui: Control
var _start := Vector2.INF
var _source := -1
var _split := false
var _moved := false

func _init(runtime: Node3D) -> void:
	host = runtime

func setup() -> void:
	ui = host.case.ui
	host.inventory.changed.connect(_changed)
	host.case.dismissed.connect(cancel)

func _changed() -> void:
	# A pickup, checkpoint restore or other hand may invalidate a pending move.
	_start = Vector2.INF
	_source = -1
	_moved = false
	_split = false
	ui.drag = -1
	ui.moving = -1

func cancel() -> void:
	_changed()
	ui.pinned = false
	ui.pointer = Vector2.INF
	ui.hovered = -1
	ui.refresh()

func _held(side: String) -> int:
	var item: Node = host.held.get(side)
	if not is_instance_valid(item): return -1
	var row: Dictionary = host.inventory.loans.get(str(item.get_meta("token","")),{})
	return int(row.slot) if row.get("equipped",false) else -1

func _sync_slots() -> void:
	# Follow references to reorganised stacks without recreating either hand.
	for side: String in host.held:
		var at := _held(side)
		if at>=0: host._selected_slots[side] = at
	host._refresh_holding()

func _result(ok: bool, why: String) -> void:
	if not ok:
		var reason := str(host.inventory.last_error)
		host._error(reason if not reason.is_empty() else why)
		return
	_sync_slots()
	ui.selected = ui.order.focus
	ui.pinned = false
	ui.hovered = -1
	ui.message = ""
	if ui.tab!=0 and ui.slot_rect(ui.selected).size==Vector2.ZERO:
		var focus: int = ui.selected
		ui.filter(0)
		ui.selected = focus
	ui.refresh()
	host._play_deposit()

func move(source: int, target: int) -> void:
	if source==target or source<0 or target<0:
		cancel()
		return
	_result(ui.order.move(source,target),"That stack is already full.")

func _split_stack() -> void:
	if not ui.occupied(ui.selected): return
	if not ui.can_split():
		host._error("Split a stack of two or more into a free bag space.")
		return
	_result(ui.order.split(ui.selected,HOTBAR.SLOTS),"There is no free space in the bag.")

func _undo() -> void:
	if ui.order.can_undo():
		_result(ui.order.undo(),"That move could not be undone.")

func _start_move() -> void:
	if ui.moving>=0 or ui.drag>=0:
		cancel()
		return
	if not ui.occupied(ui.selected) or not host.inventory.writable: return
	var chosen: int = ui.selected
	if ui.tab!=0: ui.filter(0)
	ui.selected = chosen
	ui.moving = chosen
	ui.message = ""
	ui.refresh()

func _equip(i: int, side: String, pose: Transform3D, dismiss := true) -> void:
	if not ui.occupied(i):
		if host.held.has(side) and i>=0:
			host._store_held(side,-1 if _held(side)>=0 else i)
		return
	ui.selected = i
	ui.pinned = true
	ui.message = ""
	if _held(side)==i:
		host._store_held(side)
	elif host._select_slot(side,i,pose):
		if dismiss and side=="desktop": host.case.close()
	else:
		if ui.message.is_empty(): host._error("This item is unavailable.")
	ui.refresh()

func _choose(i: int) -> void:
	if i<0: return
	ui.pinned = true
	ui.selected = i
	ui.message = ""
	ui.refresh()

func activate(point: Vector2, side: String, pose: Transform3D, direct := false) -> void:
	if host.case.amount<.95 or not host.case.opened: return
	var i: int = ui.slot_at(point)
	if ui.CLOSE.has_point(point):
		host._release_case()
		host.case.close()
	elif ui.RECIPES.has_point(point) and ui.drag<0 and ui.moving<0: _open_recipes()
	elif ui.STORE.has_point(point) and not ui.carrying.is_empty():
		if host.held.has(side): host._store_held(side)
		else:
			var other := "left" if side=="right" else "right"
			if side!="desktop" and host.held.has(other): host._store_held(other)
			else: host._error("Point with the hand holding the item.")
	elif i>=0:
		if ui.moving>=0: move(ui.moving,i)
		elif direct: _equip(i,side,pose)
		else: _choose(i)
	elif ui.MOVE.has_point(point): _start_move()
	elif ui.moving<0:
		if ui.TAKE.has_point(point) and ui.occupied(ui.selected): _equip(ui.selected,side,pose,direct)
		elif ui.SPLIT.has_point(point) and ui.can_split(): _split_stack()
		elif ui.UNDO.has_point(point): _undo()
		elif ui.SORT_BAG.has_point(point) and host.inventory.writable:
			_result(ui.order.tidy(HOTBAR.SLOTS,ui.selected),"Cannot tidy this bag.")
		else:
			for tab in ORDER.TABS.size():
				if ui.tab_rect(tab).has_point(point):
					ui.filter(tab)
					return

func _open_recipes() -> void:
	if not host.case.opened or host.case.dismissed.is_connected(_show_recipes): return
	# Finish closing and restore the previous controls before taking a new lock.
	host.case.dismissed.connect(_show_recipes,CONNECT_ONE_SHOT)
	host._release_case()
	host.case.close()

func _show_recipes() -> void:
	if not is_instance_valid(host) or not host.is_inside_tree() or not is_instance_valid(host.camera): return
	if host.customizer.opened or host._map_open() or host.get_tree().paused: return
	load("res://world/cooking/book.gd").open(host,host.camera,[],true)

func _step_key(direction: Vector2) -> void:
	var origin: Vector2 = ui.slot_rect(ui.hovered if ui.hovered>=0 else ui.selected).get_center()
	var distance := INF
	var choice := -1
	for i in host.inventory.slots.size():
		if not ui.occupied(i) and ui.moving<0: continue
		var r: Rect2 = ui.slot_rect(i)
		if not r.has_area(): continue
		var delta := r.get_center()-origin
		if delta.dot(direction)<1.: continue
		var score := delta.length()+2.*absf(delta.cross(direction))
		if score<distance:
			distance=score
			choice=i
	if choice<0: return
	ui.hovered = choice
	ui.pointer = Vector2.INF
	if ui.moving<0: _choose(choice)
	else: ui.refresh()

func _keys(event: InputEventKey) -> void:
	if not event.pressed: return
	var key := event.physical_keycode if event.physical_keycode!=0 else event.keycode
	if key in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]:
		_step_key({KEY_UP:Vector2.UP,KEY_DOWN:Vector2.DOWN,KEY_LEFT:Vector2.LEFT,KEY_RIGHT:Vector2.RIGHT}[key])
		return
	if event.echo: return
	if key==KEY_ESCAPE and (ui.drag>=0 or ui.moving>=0 or _start.is_finite()):
		cancel()
	elif key in [KEY_I,KEY_ESCAPE]:
		host.case.close()
	elif key==KEY_TAB:
		ui.filter(posmod(ui.tab+(-1 if event.shift_pressed else 1),ORDER.TABS.size()))
	elif key==KEY_Z and (event.ctrl_pressed or event.meta_pressed):
		_undo()
	elif key==KEY_M:
		_start_move()
	elif key==KEY_S and ui.moving<0:
		_split_stack()
	elif key==KEY_R and ui.drag<0 and ui.moving<0:
		_open_recipes()
	elif key==KEY_U:
		host._open_clothes()
	elif key in [KEY_E,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
		if ui.moving>=0: move(ui.moving,ui.hovered)
		else: _equip(ui.selected,"desktop",host.camera.global_transform)
	elif key>=KEY_1 and key<KEY_1+HOTBAR.SLOTS:
		var index: int = key-KEY_1
		if ui.moving>=0: move(ui.moving,index)
		elif event.shift_pressed and ui.occupied(ui.selected): move(ui.selected,index)
		elif ui.occupied(index): _equip(index,"desktop",host.camera.global_transform)
		elif host.held.has("desktop"): host._store_held("desktop")

func desktop_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		_keys(event)
		return true
	if not event is InputEventMouse: return false
	var desk: CanvasLayer = host.case.desk
	if desk.adjusting():
		if event is InputEventMouseMotion: desk.adjust(event.position)
		elif event is InputEventMouseButton and not event.pressed: desk.finish()
		return true
	if event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
			if not _start.is_finite():
				desk.zoom(.5 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -.5)
			return true
		if event.button_index==MOUSE_BUTTON_LEFT:
			if not host.case.opened:
				host.case.set_open(true)
				return true
			if host.case.on_handle(event.position):
				desk.start(event.position)
				return true
	var point: Vector2 = host.case.desktop_pixel(event.position)
	var slot: int = ui.slot_at(point)
	if event is InputEventMouseMotion:
		if _start.is_finite() and point.distance_to(_start)>10.:
			_moved = true
			if _source>=0 and ui.occupied(_source) and ui.moving<0:
				ui.drag = _source
				ui.selected = _source
		ui.point_at(point)
		ui.hover(slot)
		return true
	if not event is InputEventMouseButton: return true
	ui.point_at(point)
	if event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:
		if ui.moving>=0 or ui.drag>=0: cancel()
		elif slot>=0: _choose(slot)
		else: cancel()
	elif event.button_index==MOUSE_BUTTON_LEFT:
		if event.pressed:
			_start=point
			_source=slot
			_split=event.shift_pressed
			_moved=false
		elif _start.is_finite():
			var source := _source
			var drag: int = ui.drag
			var moved := _moved or _start.distance_to(point)>10.
			var split := _split
			_start=Vector2.INF
			_source=-1
			ui.drag=-1
			if drag>=0 and slot>=0:
				move(drag,slot)
			elif not moved and slot==source:
				if split and slot>=0 and ui.moving<0:
					_choose(slot)
					_split_stack()
				else: activate(point,"desktop",host.camera.global_transform,true)
			else: ui.refresh()
	return true
