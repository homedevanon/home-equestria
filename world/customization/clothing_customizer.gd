extends Node3D
signal dismissed
const VIEW := preload("res://world/customization/clothing_view.gd")
var profile: RefCounted
var ui: Control
var viewport: SubViewport
var mirror: SubViewport
var screen: Sprite3D
var camera: Camera3D
var opened := false
var _timer := 0.
var _avatar: Node3D
var _human_avatar: Node3D
var _preview_rect: TextureRect
var pony_mode := false
const STATION:=preload("res://world/customization/thread/station.gd")
const TRAVEL:=preload("res://world/customization/thread/rail_view.gd")
const ORDER:=preload("res://world/customization/thread/order_view.gd")
const SEWN:=preload("res://world/customization/thread/weave.gd")
var visit:={}
var last_order:={}
var _sample:RefCounted
var _window:FileDialog
var _desk:CanvasLayer
var _paper:TextureRect
var _recheck:=.0
var _sheet:=false
var _order:=false

func setup(settings: RefCounted, head: Camera3D, player_avatar: Node3D):
	profile=settings;camera=head
	viewport=SubViewport.new();viewport.size=Vector2i(1200,760);viewport.disable_3d=true;viewport.gui_disable_input=true
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED;add_child(viewport)
	ui=VIEW.new();viewport.add_child(ui);ui.dirty.connect(refresh);ui.bind(profile);ui.store=get_parent().get("inventory") if get_parent()!=null else null
	_avatar=player_avatar;_human_avatar=player_avatar
	ui.height_available = is_instance_valid(_avatar) and _avatar.has_method("begin_height_calibration") and XRServer.primary_interface != null and XRServer.primary_interface.is_initialized()
	_preview_rect=TextureRect.new();_preview_rect.position=Vector2(672,93);_preview_rect.size=Vector2(480,576)
	_preview_rect.mouse_filter=Control.MOUSE_FILTER_IGNORE;ui.add_child(_preview_rect)
	screen=Sprite3D.new();screen.texture=viewport.get_texture();screen.pixel_size=.00078;screen.shaded=false
	screen.double_sided=false;screen.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF;add_child(screen)
	hide();set_process(false)
func _change(view:Control)->void:
	ui.remove_child(_preview_rect)
	# An action can switch views while the old one emits a signal.
	viewport.remove_child(ui)
	ui.queue_free()
	ui=view
	viewport.add_child(ui)
	ui.dirty.connect(refresh)
	ui.add_child(_preview_rect)


func _discard_mirror()->void:
	_preview_rect.texture=null
	if mirror!=null:
		mirror.set_active(false)
		mirror.queue_free()
		mirror=null
	_sample=null


func show_at(where:Dictionary)->void:
	if pony_mode:
		if _is_pony():
			show_menu()
			return
		_use_human()
	visit=where
	var order:bool=not str(visit.get("cut","")).is_empty()
	if _order or order:_discard_mirror()
	_order=order
	_sheet=true
	_change(ORDER.new() if order else TRAVEL.new())
	ui.finish.connect(close)
	ui.zoom.connect(_focus)
	if _order:
		_sample=preload("res://world/customization/clothing_profile.gd").new()
		_sample.open("")
		_sample.restore(profile.saved)
		ui.enter(get_parent(),visit.cut,last_order)
		ui.browse.connect(_browse)
		ui.fitted.connect(_fit)
	else:
		ui.mods=_older_page().get_base_script()!=null
		ui.enter(get_parent(),str(visit.get("site","")))
		ui.palette.connect(_colours)
		ui.mod_page.connect(_suit_page)
		ui.height_available=_can_measure()
	show_menu()
	mirror.focus=.9
	mirror.zoom=3.
	mirror.yaw=0.
	if order:
		_focus()
		_fit()


func approves(who:Node)->bool:
	return opened and _order and who==ui and _near() and not choosing_file()


func _near()->bool:
	return visit.is_empty() or (not _is_pony() and STATION.keep(visit,get_parent()))


func _can_measure()->bool:
	return is_instance_valid(_avatar) and _avatar.has_method("begin_height_calibration") and XRServer.primary_interface!=null and XRServer.primary_interface.is_initialized()


func _colours()->void:
	if not visit.is_empty():_suit_page()


## Loaded at use: a mod that extends this page takes its place when the mods start.
func _older_page()->Script:
	return load("res://world/customization/clothing_view.gd")


## The older wardrobe page: suit colours, and the buttons clothes mods add to it.
func _suit_page()->void:
	if not _near() or _order:return
	_sheet=false
	_change(_older_page().new())
	ui.bind(profile)
	ui.store=get_parent().inventory
	ui.height_available=_can_measure()
	mirror.focus=.9
	mirror.zoom=3.
	refresh()


func _focus()->void:
	ui.limited=not ui.limited
	_zoom()
	ui.refresh()


func _zoom()->void:
	var hat:bool=_order and ui.style.cut=="cap"
	mirror.focus=(1.735 if hat else 1.245) if ui.limited else .9
	mirror.zoom=(.68 if hat else 1.54) if ui.limited else 3.


func _fit()->void:
	if not opened or not _order or mirror==null:return
	var worn:Dictionary=profile._wear.duplicate() if profile._managed else STATION.RAIL.fresh(profile.saved).wear
	if ui.style.cut=="shirt":worn.erase("coat")
	if ui.style.cut=="vest":worn.erase("coat")
	_sample._managed=true
	_sample._wear=worn
	_sample.apply_garments()
	SEWN.apply(mirror.skeleton,worn,ui.style,ui.picture())
	if ui.limited:_zoom()
	refresh()


func choosing_file()->bool:
	return is_instance_valid(_window)


func _browse()->void:
	if not approves(ui) or not get_parent()._desktop:return
	_window=FileDialog.new()
	_window.title="Choose a print for this piece"
	_window.access=FileDialog.ACCESS_FILESYSTEM
	_window.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	_window.filters=PackedStringArray(["*.png,*.jpg,*.jpeg ; PNG or JPEG"])
	_window.use_native_dialog=true
	_window.file_selected.connect(_selected.bind(_window))
	_window.canceled.connect(_cancel_file.bind(_window))
	add_child(_window)
	_window.popup_centered_ratio(.8)


func _cancel_file(window:FileDialog)->void:
	if window!=_window:return
	_window=null
	if is_instance_valid(window):window.queue_free()


func _selected(path:String,window:FileDialog)->void:
	if not is_instance_valid(window) or window!=_window:return
	_cancel_file(window)
	if approves(ui):ui.select_file(path)


func show_menu():
	# No crossover (dev 2026-10-14): the human wardrobe only for Anon, the pony one only for her.
	if pony_mode and not _is_pony():_use_human()
	if mirror==null:
		mirror=load("res://world/customization/pony_mirror.gd" if pony_mode else "res://world/customization/anon_mirror.gd").new();add_child(mirror);mirror.setup(_sample if _order else profile,null if _order else _avatar)
		_preview_rect.texture=mirror.get_texture()
		# A clothes mod undresses every new mirror and only dresses it again on a change.
		if not get_tree().process_frame.is_connected(_dress_mirror):get_tree().process_frame.connect(_dress_mirror,CONNECT_ONE_SHOT)
	var forward:Vector3=-camera.global_basis.z;forward.y=0
	if forward.length_squared()<.01:forward=Vector3.FORWARD
	var flat:bool=is_instance_valid(get_parent()) and get_parent().get("_desktop")==true
	screen.visible=not flat
	if flat:
		if _desk==null:
			# Draw above the minimap and quick strip only while trying
			# something on. Pause and the file chooser retain priority.
			_desk=CanvasLayer.new()
			_desk.layer=120
			add_child(_desk)
			_paper=TextureRect.new()
			_paper.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
			_paper.mouse_filter=Control.MOUSE_FILTER_IGNORE
			_paper.texture=viewport.get_texture()
			_desk.add_child(_paper)
		_align()
		_desk.show()
		if not camera.get_viewport().size_changed.is_connected(_align):camera.get_viewport().size_changed.connect(_align)
	else:
		screen.pixel_size=.00078
		global_position=camera.global_position+forward.normalized()*.67+Vector3.DOWN*.20
		look_at(camera.global_position,Vector3.UP,true)
	opened=true;show();mirror.set_active(true);set_process(true);refresh()
func _dress_mirror()->void:
	if not is_instance_valid(mirror) or pony_mode or _order:return
	profile.apply_garments()
	profile.changed.emit()


func _align()->void:
	# The same plane is used for aiming in both modes. Fit both axes at
	# the current camera's FOV, including if the player looks down.
	var extent:=camera.get_viewport().get_visible_rect().size
	if minf(extent.x,extent.y)<1.:return
	var depth:=.64
	var origin:=camera.project_position(Vector2.ZERO,depth)
	var w:=origin.distance_to(camera.project_position(Vector2(extent.x,0),depth))
	var h:=origin.distance_to(camera.project_position(Vector2(0,extent.y),depth))
	screen.pixel_size=.924*minf(w/1200.,h/760.)
	global_transform=Transform3D(camera.global_basis.orthonormalized(),camera.project_position(extent*.5,depth))
	_paper.size=VIEW.SIZE*(.924*minf(extent.x/VIEW.SIZE.x,extent.y/VIEW.SIZE.y))
	_paper.position=(extent-_paper.size)*.5


func use_pony(actor: Node3D) -> void:
	if pony_mode and _avatar == actor:return
	_sheet=false
	_order=false
	visit={}
	_sample=null
	pony_mode=true;_avatar=actor;profile.attach_pony(actor)
	if mirror!=null:mirror.queue_free();mirror=null
	ui.remove_child(_preview_rect);ui.free()
	ui=load("res://world/customization/pony_clothing_view.gd").new();viewport.add_child(ui)
	ui.dirty.connect(refresh);ui.bind(profile);ui.add_child(_preview_rect)
	ui.set_store(get_parent().get("inventory") if get_parent()!=null else null)

func _is_pony() -> bool:
	var form:GDScript=load("res://world/life/player_form.gd")
	return is_inside_tree() and form.call("is_pony",form.call("active",get_tree()))==true

## Back on two legs: the human wardrobe and mirror again.
func _use_human() -> void:
	_sheet=false
	_order=false
	visit={}
	pony_mode=false;_avatar=_human_avatar
	if mirror!=null:mirror.queue_free();mirror=null
	ui.remove_child(_preview_rect);ui.free()
	ui=VIEW.new();viewport.add_child(ui);ui.dirty.connect(refresh);ui.bind(profile);ui.store=get_parent().get("inventory") if get_parent()!=null else null;ui.add_child(_preview_rect)
	ui.height_available=is_instance_valid(_avatar) and _avatar.has_method("begin_height_calibration") and XRServer.primary_interface!=null and XRServer.primary_interface.is_initialized()
func close(save: bool = false):
	if not opened:return
	if not visit.is_empty() and not _near():save=false
	if not _sheet:
		if save and not profile.save():ui.message=profile.last_error;ui.refresh();return
		if not save:profile.revert()
	elif not _order and profile.data!=profile.saved:profile.revert()
	if choosing_file():_cancel_file(_window)
	if _order:
		ui.textile={}
		ui.catalog.clear()
	visit={}
	if _desk!=null:
		_desk.hide()
		if is_instance_valid(camera) and camera.is_inside_tree() and camera.get_viewport().size_changed.is_connected(_align):camera.get_viewport().size_changed.disconnect(_align)
	opened=false;hide();mirror.set_active(false);set_process(false)
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	if _order:_discard_mirror()
	dismissed.emit()
func refresh():
	if viewport!=null:viewport.render_target_update_mode=SubViewport.UPDATE_ONCE if opened else SubViewport.UPDATE_DISABLED
func _process(delta: float):
	_recheck+=delta
	if _recheck>.25:
		_recheck=0.
		if not _near():
			close(false)
			return
	if ui.height_available and not _avatar.calibration_message.is_empty():
		ui.message = _avatar.calibration_message; ui.queue_redraw()
	_timer+=delta
	if _timer>=.05:_timer=0.;refresh()
func activate(point: Vector2):
	if not opened or choosing_file() or not point.is_finite():return
	if not _near():close(false);return
	if VIEW.HEIGHT.has_point(point) and ui.height_available: _avatar.begin_height_calibration()
	elif not _sheet and VIEW.SAVE.has_point(point):close(true)
	elif not _sheet and VIEW.CANCEL.has_point(point):close(false)
	elif Rect2(680,682,72,52).has_point(point):mirror.yaw-=.4
	elif Rect2(766,682,99,52).has_point(point):
		mirror.yaw=0.
		if _sheet:_zoom()
		else:mirror.zoom=3.
	elif Rect2(879,682,72,52).has_point(point):mirror.yaw+=.4
	else:ui.choose(point)
func world_point(pixel: Vector2, depth: float = 0.) -> Vector3:return to_global(Vector3((pixel.x-600)*screen.pixel_size,(380-pixel.y)*screen.pixel_size,depth))
func panel_point(at: Vector3) -> Vector3:
	var p:=to_local(at);return Vector3(p.x/screen.pixel_size+600.,380.-p.y/screen.pixel_size,p.z)
func ray_point(origin: Vector3, direction: Vector3) -> Vector3:
	var denominator:=global_basis.z.dot(direction)
	if denominator>=-.0001:return Vector3.INF
	var t:=global_basis.z.dot(global_position-origin)/denominator
	return panel_point(origin+direction*t) if t>=0 and t<=3. else Vector3.INF
