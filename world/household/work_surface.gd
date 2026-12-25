extends Node3D
## A single-use desk surface, scaled to the desktop or held still in the room in XR.
## Captures input after a successful handoff. A closing turn never unlocks someone else's menu.
const OWNER:=preload("res://player/desktop_action_owner.gd")
const PAGE:=preload("res://world/ui/spatial_menu_panel.gd")
const POINTER:=preload("res://world/ui/controller_pointer.gd")
var card:Control
var panel:Node3D
var ui:Node
var source:Node3D
var layer:CanvasLayer
var body:Node
var pointers:Dictionary={}
var triggers:={"left":true,"right":true}
var started:=false
var owns_lock:=false
var mouse:=Input.MOUSE_MODE_CAPTURED
var desktop:=true
var moving_desk:=false
var local_panel:=Transform3D.IDENTITY
var whole:=Vector2(1280,800)
var _old_view:=Vector2.ZERO
var _button:=""
var _last := Vector2.ZERO
var _arm_after:=0

static func present(inventory:Node,spot:Node3D,sheet:Control,layout:=Vector2i(1280,800))->Node3D:
	if not is_instance_valid(inventory) or not inventory.is_inside_tree() or not is_instance_valid(inventory.get("camera")) or not is_instance_valid(inventory.get("player_body")):
		sheet.free()
		return null
	var p:Node3D=load("res://world/household/work_surface.gd").new()
	if not OWNER.claim(inventory,p):
		sheet.free()
		p.free()
		return null
	p.name="WorkSurface"
	inventory.add_child(p)
	p.mount(inventory,spot,sheet,layout)
	return p

func mount(inventory:Node,spot:Node3D,sheet:Control,layout:Vector2i)->void:
	ui=inventory
	card=sheet
	whole=Vector2(layout)
	source=spot
	body=ui.player_body
	desktop=ui._desktop
	owns_lock=not body.controls_locked
	body.controls_locked=true
	top_level=true
	card.size=whole
	card.mouse_filter=Control.MOUSE_FILTER_STOP
	if desktop:
		layer=CanvasLayer.new()
		layer.layer=117 # In front of the minimap, beneath pause and settings.
		add_child(layer)
		var shade:=ColorRect.new()
		shade.name="Dusk"
		shade.color=Color(.103,.047,.092,.62)
		layer.add_child(shade)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		layer.add_child(card)
		mouse=Input.mouse_mode
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
		_size()
	else:
		panel=PAGE.new()
		add_child(panel)
		panel.resize(layout,1.)
		panel.content.add_child(card)
		panel.display.pixel_size=1.048/float(layout.x)
		var eye:Transform3D=ui.camera.global_transform
		var view:Vector3=-eye.basis.z.normalized()
		if absf(view.y)>.956:view=-eye.basis.x.cross(Vector3.UP).normalized()
		var pitch:float=clampf(asin(clampf(view.y,-1.,1.)),-.30,.035)
		var face:=Vector3(view.x,.0,view.z).normalized()*cos(pitch)+Vector3.UP*sin(pitch)
		# Render on the near side of the worktop, at legible physical size.
		panel.global_transform=Transform3D(Basis.looking_at(face,Vector3.UP),eye.origin+face*.941)
		moving_desk=spot.has_meta("mobile_table")
		if moving_desk:local_panel=spot.global_transform.affine_inverse()*panel.global_transform
		panel.display.no_depth_test=true
		panel.display.render_priority=81
		for side:String in ["left","right"]:
			var pointer:=POINTER.new()
			add_child(pointer)
			pointers[side]=pointer
		card.draw.connect(panel.refresh)
		panel.refresh()
	if card.has_signal("dismiss"):card.connect("dismiss",cancel_desktop_activity)
	started=true
	_arm_after=Time.get_ticks_msec()+105
	if card.has_method("mounted"):card.mounted()

func _size()->void:
	var size0:=get_viewport().get_visible_rect().size
	if _old_view==size0:return
	_old_view=size0
	var s:=minf(size0.x/whole.x,size0.y/whole.y)*.972
	card.scale=Vector2(s,s)
	card.position=((size0-whole*s)*.5).round()

func _input(event:InputEvent)->void:
	if not started:return
	if event is InputEventKey:
		if not event.echo and event.pressed:
			if event.keycode==KEY_ESCAPE or event.physical_keycode==KEY_ESCAPE:_request_exit()
			elif card.has_method("key"):card.key(event.physical_keycode if event.physical_keycode else event.keycode)
		get_viewport().set_input_as_handled()
	elif desktop and event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT:
		if event.pressed:_request_exit()
		get_viewport().set_input_as_handled()

func _request_exit()->void:
	if card.has_method("request_exit"):card.request_exit()
	else:cancel_desktop_activity()

func _process(_dt:float) -> void:
	if not started:return
	if not is_instance_valid(body) or not is_instance_valid(ui) or OWNER.current(ui)!=self or not is_instance_valid(source) or not is_instance_valid(card) or not is_instance_valid(ui.camera):
		cancel_desktop_activity()
		return
	if desktop:
		_size()
		return
	if moving_desk:panel.global_transform=source.global_transform*local_panel
	var chosen:=""
	var pixel:=Vector2(-1,-1)
	for side:String in ["right","left"]:
		var pointer:Node3D=pointers[side]
		var s:Dictionary=ui.hand_sample(side)
		var aim:Transform3D=s.get("aim",Transform3D.IDENTITY)
		if not s.get("active",false) or not aim.is_finite() or not s.has("aim"):
			triggers[side]=true
			pointer.hide()
			if _button==side:panel.press(false);_button=""
			continue
		var p:Vector2=panel.ray_to_pixel(aim.origin,-aim.basis.z)
		var held:bool=float(s.get("trigger",0.))>(.34 if triggers[side] else .68)
		var click:bool=held and not triggers[side] and Time.get_ticks_msec()>_arm_after
		triggers[side]=held
		if p.x>=0.:
			pointer.aim(aim.origin,panel.pixel_to_world(p))
			if chosen=="" or click or side==_button:
				chosen=side
				pixel=p
			if click and _button=="":
				_button=side
				panel.point_at(p)
				panel.press(true)
		else:pointer.hide()
		if _button==side and not held:
			panel.point_at(p)
			panel.press(false)
			_button=""
	if chosen!="":panel.point_at(pixel)
	if is_instance_valid(card) and card.has_method("animating") and card.animating():panel.refresh()

func _finish()->void:
	if not started:return
	started=false
	var owner:=is_instance_valid(ui) and OWNER.current(ui)==self
	OWNER.release(ui,self)
	if is_instance_valid(card) and card.has_method("leaving"):card.leaving()
	if owner:
		if owns_lock and is_instance_valid(body):body.controls_locked=false
		if desktop:Input.mouse_mode=mouse
func cancel_desktop_activity()->void:
	_finish()
	queue_free()

func _exit_tree()->void:
	_finish()

