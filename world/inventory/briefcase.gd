extends Node3D
signal dismissed
signal changed
const MODEL := preload("res://world/inventory/assets/travelling_case.scn")
const VIEW := preload("res://world/inventory/inventory_view.gd")
const TRAY := preload("res://world/inventory/case_pockets.gd")
const CAMERA := preload("res://world/inventory/case_camera.gd")
const PIXEL := .0005
var model: Node3D
var lid: Node3D
var panel: Node3D
var viewport: SubViewport
var ui: Control
var sound: AudioStreamPlayer3D
var opened := false
var amount := 0.
var _closing := false
var desk: CanvasLayer
var pockets: RefCounted

func setup(store: RefCounted, desktop := false) -> void:
	model = MODEL.instantiate()
	if desktop:
		desk=CAMERA.new()
		add_child(desk)
		desk.setup(model)
	else: add_child(model)
	lid=model.get_node("Lid")
	panel=lid.get_node("Panel")
	viewport=SubViewport.new()
	viewport.size=Vector2i(VIEW.SIZE)
	viewport.disable_3d=true
	viewport.transparent_bg=true
	viewport.gui_disable_input=true
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	# Godot draws nested targets from the inside out. Render the lid before the case.
	if desk!=null: desk.view.add_child(viewport)
	else: add_child(viewport)
	ui=VIEW.new()
	ui.desktop=desktop
	viewport.add_child(ui)
	ui.dirty.connect(refresh)
	ui.bind(store)
	var screen:=Sprite3D.new()
	screen.texture=viewport.get_texture()
	screen.pixel_size=PIXEL
	screen.shaded=false
	screen.double_sided=false
	screen.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR
	screen.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	panel.add_child(screen)
	pockets=TRAY.new(model,store,_repaint)
	add_to_group(VIEW.CATALOG.ICON_CAMERA.GROUP)
	sound=AudioStreamPlayer3D.new()
	sound.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	sound.stream=load("res://world/inventory/assets/clasp.wav")
	sound.volume_db=-13
	sound.unit_size=1.
	sound.max_distance=6
	add_child(sound)
	hide()
	set_process(false)

func summon(at: Transform3D, open_immediately: bool = true) -> void:
	global_transform=at
	amount=0.
	opened=false
	_closing=false
	lid.rotation.x=0.
	show()
	if desk!=null: desk.display(true)
	refresh()
	if open_immediately: set_open(true)

func set_open(value: bool) -> void:
	if not visible: return
	opened=value
	_closing=not value
	sound.play()
	set_process(true)
	changed.emit()
	refresh()
	if VIEW.STYLE.still(): _process(1.)

func close() -> void:
	if not _closing: set_open(false)

func icon_ready(id: String) -> void:
	if pockets!=null: pockets.icon_ready(id)

func _repaint() -> void:
	if desk!=null: desk.redraw()

func refresh() -> void:
	if not is_instance_valid(viewport): return
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE if visible else SubViewport.UPDATE_DISABLED
	if not visible: return
	if pockets!=null: pockets.focus(ui.hovered)
	_repaint()

func _process(delta: float) -> void:
	var speed := (5. if opened else 6.5) if desk!=null else 3.2
	amount=move_toward(amount,1. if opened else 0.,delta*speed)
	lid.rotation.x=deg_to_rad(-105.)*smoothstep(0.,1.,amount)
	pockets.reveal(amount>.58)
	_repaint()
	if amount==0. and _closing:
		hide()
		if desk!=null: desk.display(false)
		_closing=false
		viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
		dismissed.emit()
	if amount==0. or amount==1.: set_process(false)

func handle_world() -> Vector3: return model.get_node("Handle").global_position
func clasp_world() -> Vector3: return model.get_node("Clasp").global_position

func panel_point(world: Vector3) -> Vector3:
	var local:=panel.to_local(world)
	return Vector3(local.x/PIXEL+VIEW.SIZE.x*.5,VIEW.SIZE.y*.5-local.y/PIXEL,local.z)

func world_point(pixel: Vector2, depth: float = .0) -> Vector3:
	var local := (pixel-VIEW.SIZE*.5)*PIXEL
	return panel.to_global(Vector3(local.x,-local.y,depth))

func ray_point(origin: Vector3, direction: Vector3) -> Vector3:
	var normal:=panel.global_basis.z.normalized()
	var denominator:=normal.dot(direction)
	if denominator>=-.0001: return Vector3.INF
	var t:=normal.dot(panel.global_position-origin)/denominator
	if t<0 or t>3.8: return Vector3.INF
	var point:=panel_point(origin+direction*t)
	return point if Rect2(Vector2.ZERO,VIEW.SIZE).has_point(Vector2(point.x,point.y)) else Vector3.INF

## The same pickup works on a pocket or its corresponding mark on the lid.
func trace(origin: Vector3, direction: Vector3) -> Dictionary:
	if not visible or not opened or amount<.95: return {}
	var point := ray_point(origin,direction)
	if point.is_finite():
		var xy := Vector2(point.x,point.y)
		return {"pixel":xy,"world":world_point(xy,.006)}
	var base: Vector3 = pockets.hit(origin,direction)
	if not base.is_finite(): return {}
	return {"pixel":ui.slot_rect(pockets.at(base)).get_center(),"world":base}

func desktop_pixel(at: Vector2) -> Vector2:
	if desk==null: return Vector2.INF
	return trace(desk.lens.global_position,desk.ray(at)).get("pixel",Vector2.INF)

## A physical grip over a pocket always belongs to the case. For a pointed
## world offer, reject a reach through the tray, but allow items in front.
func blocks_pick(sample: Dictionary, item: Dictionary) -> bool:
	if not visible: return false
	if not opened or amount<.95: return true
	var pose: Transform3D = sample.get("pose",Transform3D.IDENTITY)
	if pockets.at(sample.get("tip",pose.origin))>=0 or pockets.at(sample.get("grip_position",pose.origin))>=0:
		return true
	if not item.get("pointed",false) or not is_instance_valid(item.get("target")): return false
	var aim: Transform3D = sample.get("aim",pose)
	if not aim.is_finite(): return true
	var hit: Vector3 = pockets.hit(aim.origin,-aim.basis.z)
	return hit.is_finite() and aim.origin.distance_squared_to(hit)<=aim.origin.distance_squared_to(item.target.global_position)

func on_handle(at: Vector2) -> bool:
	if desk==null: return false
	var x: Vector2 = desk.point(handle_world()+Vector3.RIGHT*.094)
	var y: Vector2 = desk.point(handle_world()-Vector3.RIGHT*.094)
	return at.distance_to(Geometry2D.get_closest_point_to_segment(at,x,y))<maxf(16.,x.distance_to(y)*.13)

func _exit_tree() -> void:
	if sound!=null: sound.stop()
