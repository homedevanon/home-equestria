extends CanvasLayer
## A close camera on the same hinged 3D prop. In first person its own depth
## buffer keeps doorframes, the avatar's chest and held props out of the lid.
## No copy of the interface, no second case and no pass while it is put away.
var view := SubViewport.new()
var lens := Camera3D.new()
var holder := SubViewportContainer.new()
var _zoom := 0.
var _pitch := 15.
var _yaw := 0.
var _grip := Vector2.INF
var _angle := Vector2.ZERO
var _travel := 0.

func setup(model: Node3D) -> void:
	layer = 9
	hide()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.stretch = true
	add_child(holder)
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.transparent_bg = true
	view.own_world_3d = true
	view.gui_disable_input = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	holder.add_child(view)
	view.add_child(model)
	view.add_child(lens)
	lens.near = .04
	lens.far = 6.
	lens.environment = Environment.new()
	lens.environment.background_mode = Environment.BG_CLEAR_COLOR
	lens.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lens.environment.ambient_light_color = Color("fff3fd")
	lens.environment.ambient_light_energy = .43
	lens.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50,33,10)
	sun.light_color = Color("fff1da")
	sun.light_energy = .9
	view.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-32,-125,0)
	fill.light_color = Color("e8e4ff")
	fill.light_energy = .39
	view.add_child(fill)
	get_viewport().size_changed.connect(frame)
	frame()

func display(active: bool) -> void:
	visible = active
	_grip = Vector2.INF
	if not active:
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_zoom = 0.
	_pitch = 15.
	_yaw = 0.
	frame()

func frame() -> void:
	var size := get_viewport().get_visible_rect().size
	if size.x<=0 or size.y<=0: return
	var aspect := size.x/size.y
	var pitch := deg_to_rad(_pitch)
	var yaw := deg_to_rad(_yaw)
	var offset := Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))
	var center := Vector3(0,.19,-.075).lerp(Vector3(0,.285,-.246),_zoom)
	lens.position = center+offset*2.42
	lens.look_at(center)
	# Keep a rim around the handle in landscape or portrait. The wheel pulls
	# the lettering closer, keeping the complete display in view.
	var span := maxf(lerpf(.762+.002*(_pitch-15.),.452,_zoom),lerpf(.88,.687,_zoom)/aspect)
	lens.fov = rad_to_deg(2.*atan(span/4.84))
	redraw()

func redraw() -> void:
	if visible: view.render_target_update_mode = SubViewport.UPDATE_ONCE

func point(world: Vector3) -> Vector2:
	return lens.unproject_position(world)*get_viewport().get_visible_rect().size/Vector2(view.size)

func ray(mouse: Vector2) -> Vector3:
	var pixel := mouse*Vector2(view.size)/get_viewport().get_visible_rect().size
	return lens.project_ray_normal(pixel)

func zoom(step: float) -> void:
	_zoom = clampf(_zoom+step,0.,1.)
	_yaw = lerpf(_yaw,0.,_zoom)
	_pitch = lerpf(_pitch,15.,_zoom)
	frame()

func start(mouse: Vector2) -> void:
	_grip = mouse
	_angle = Vector2(_yaw,_pitch)
	_travel = 0.

func adjusting() -> bool:
	return _grip.is_finite()

func adjust(mouse: Vector2) -> void:
	if not adjusting(): return
	var delta := mouse-_grip
	_travel = maxf(_travel,delta.length())
	_yaw = clampf(_angle.x-delta.x*.15,-32.,32.)
	_pitch = clampf(_angle.y-delta.y*.1,10.,38.)
	frame()

func finish() -> void:
	_grip = Vector2.INF
	if _travel<6.:
		_yaw = 0.
		_pitch = 15.
		frame()
