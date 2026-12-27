extends CanvasLayer
## The round menu for a mouse. Hold the middle button, move toward a slice, let go. A short press
## leaves it open for a click. The same face as in the headset (mods/vr_action_wheel).
const STUDIO:=preload("res://world/figments/studio.gd")
const SCHEDULE:=preload("res://world/ai/pony_schedule.gd")
const PULL:=42.
const FAR:=130.
const SHORT:=.28
var game:Node
var look:Script
var face:Control
var rows:Array=[]
var _reach:=Vector2.ZERO
var _since:=0.
var _held:=false

func setup(game_:Node,look_:Script)->void:
	game=game_
	look=look_
	layer=30
	name="DesktopWheel"

func free_to_open()->bool:
	if not is_instance_valid(game) or game.xr_active or game.title_active or game.player_sleeping or get_tree().paused or game.has_node("LoadingCover"):return false
	var ui:Node=game.inventory
	if not is_instance_valid(ui) or not is_instance_valid(ui.player_body) or ui.player_body.controls_locked or ui.case.visible or ui.customizer.opened:return false
	return ui._mouse_captured() and not get_node("/root/Settings").typing_guard.active()

func open()->void:
	if face!=null or not free_to_open():return
	var ui:Node=game.inventory
	rows=[["Briefcase",ui.summon],["Wardrobe",ui._open_clothes]]
	if STUDIO.enabled():rows.insert(1,["Create a Figment",STUDIO.open.bind(game)])
	if is_instance_valid(ui.map_menu) and ui.map_menu.has_method("set_expanded"):rows.append(["Map",ui.map_menu.set_expanded.bind(true)])
	rows.append(["Saved games",game.save_menu.toggle])
	face=look.new()
	var side:=Vector2(face.CANVAS)
	face.size=side
	add_child(face)
	var room:=get_viewport().get_visible_rect().size
	var big:=minf(1.,room.y*.86/side.y)
	face.scale=Vector2.ONE*big
	face.position=(room-side*big)*.5
	face.labels=rows.map(func(row:Array)->String:return row[0])
	face.heading="Actions"
	_update_clock()
	TimeOfDay.time_changed.connect(_update_clock)
	_reach=Vector2.ZERO
	_since=Time.get_ticks_msec()*.001
	_held=true
	ui.player_body.controls_locked=true
	_point(-1)

func _update_clock(_hours:=0.0)->void:
	var stamp:="Day %d  %s"%[TimeOfDay.day_number(),TimeOfDay.time_string()]
	if face.clock_text==stamp:return
	face.clock_text=stamp
	face.weekday=SCHEDULE.day_name()
	face.queue_redraw()

func close()->void:
	if face==null:return
	if TimeOfDay.time_changed.is_connected(_update_clock):TimeOfDay.time_changed.disconnect(_update_clock)
	face.queue_free()
	face=null
	if is_instance_valid(game) and is_instance_valid(game.inventory.player_body):game.inventory.player_body.controls_locked=false

func _exit_tree()->void:close()
func _notification(what:int)->void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT:close()

func _point(which:int)->void:
	face.selected=which
	face.hint="Move the mouse" if which<0 else "Let go to choose" if _held else "Click to choose"
	face.queue_redraw()

func choose()->void:
	var which:int=face.selected
	close()
	if which>=0:(rows[which][1] as Callable).call()

func _input(event:InputEvent)->void:
	if face==null:
		if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_MIDDLE and event.pressed:
			open()
			if face!=null:get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		_reach=(_reach+event.relative).limit_length(FAR)
		var which:int=look.sector(Vector2(_reach.x,-_reach.y),rows.size()) if _reach.length()>PULL else -1
		if which!=face.selected:_point(which)
	elif event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_MIDDLE and not event.pressed and _held:
			_held=false
			if face.selected>=0:choose()
			elif Time.get_ticks_msec()*.001-_since>SHORT:close()
			else:_point(-1)
		elif event.pressed and event.button_index==MOUSE_BUTTON_LEFT:choose()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE]:close()
	elif event is InputEventKey:
		if event.pressed and event.physical_keycode==KEY_ESCAPE:close()
	else:return
	get_viewport().set_input_as_handled()
