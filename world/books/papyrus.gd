extends Node3D
## One moving sheet between two copies of the turned spindle. The closed
## model, shelf copy, spindles and frayed contours come from Blender.
const SCRIPT := preload("res://world/books/cuneiform.gd")
var rare := false
var shakespearean := false
var translated := false
const LIB := preload("res://world/books/book_library.gd")
const MESHES := preload("res://world/books/papyrus.res")
const GRAIN := "res://world/books/papyrus_grain.res"
const INK := preload("res://world/books/papyrus.gdshader")
const TEXT := preload("res://world/books/scroll_text.gd")
const SFX := preload("res://world/audio/interaction_sounds.gd")
const RADIUS := .018
const HALF := .268
const HALF_WIDTH := .171
static var _closed_press: ShaderMaterial
var _sheet: MeshInstance3D
var _rollers: Array[MeshInstance3D] = []
var _mat: ShaderMaterial
var _viewport: SubViewport
var _print: TEXT
var _id := -1
var _session := -1
var _motion: Tween
var _anchor := {}
var _flick: Array = []
var goal := 0.
var open_amount := 0.:
	set(value):
		open_amount = clampf(value,0.,1.)
		if _sheet != null: _wind()

static func _material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = INK
	mat.set_shader_parameter("reeds",load(GRAIN))
	return mat

static func closed(id: int, upright: bool, size: Vector3) -> MeshInstance3D:
	var obj := MeshInstance3D.new()
	obj.name = "Book"
	obj.mesh = MESHES.get_item_mesh(3 if upright else 2)
	var scale_factor := size/Vector3(.28,.036,.32)
	if not upright: scale_factor.z = minf(scale_factor.y,scale_factor.z)
	obj.scale = scale_factor
	var material := _material()
	if _closed_press==null:
		_closed_press = _material()
		_closed_press.set_shader_parameter("furled",true)
	material.set_shader_parameter("plate",float(id%17))
	material.set_shader_parameter("furled",true)
	material.set_meta("press",_closed_press)
	material.set_meta("title",str(LIB.book(id).get("title","Papyrus")))
	material.set_meta("printed",true)
	obj.material_override = material
	return obj

func _part(index: int) -> MeshInstance3D:
	var obj := MeshInstance3D.new()
	obj.name = MESHES.get_item_name(index)
	obj.mesh = MESHES.get_item_mesh(index)
	obj.material_override = _mat
	obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(obj)
	return obj

func prepare(id: int) -> bool:
	var doc := LIB.text(id)
	if doc.get("chapters",[]).is_empty(): return false
	_id = id
	_session = LIB.reading_session
	var edition := SCRIPT.draw(LIB.world_key,id)
	rare = edition==1 or edition==2
	shakespearean = edition==2
	translated = false
	if _sheet==null:
		_mat = _material()
		_mat.set_shader_parameter("plate",float(id%17))
		_sheet = _part(0)
		_rollers.append(_part(1))
		_rollers.append(_part(1))
		_viewport = SubViewport.new()
		_viewport.name = "Writing"
		_viewport.size = TEXT.AREA
		_viewport.disable_3d = true
		_viewport.transparent_bg = true
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_viewport.gui_disable_input = true
		add_child(_viewport)
		_print = TEXT.new()
		_viewport.add_child(_print)
		_mat.set_shader_parameter("writing",_viewport.get_texture())
	_anchor = LIB.progress(id)
	reset_type()
	return true

func reset_type() -> void:
	if _motion!=null: _motion.kill()
	_flick.clear()
	var settings := get_node_or_null("/root/Settings")
	var em := int(settings.get_value("reading/size")) if settings!=null and settings.has_method("get_value") else 26
	var doc := LIB.text(_id)
	if doc.get("chapters",[]).is_empty(): return
	_print.typeset(LIB.book(_id),doc.chapters[0].paragraphs,roundi(em*2.5),rare and not shakespearean and not translated,shakespearean and not translated)
	goal = _print.resume(_anchor)
	_move(goal)

func toggle_script() -> bool:
	if not rare: return false
	translated = not translated
	reset_type()
	SFX.play_at(self,"page")
	return true

func _wind() -> void:
	var height := lerpf(.020,HALF,open_amount)
	_sheet.scale.z = height/HALF
	_mat.set_shader_parameter("opened",height/HALF)
	var metres := _print.offset * (2.*HALF/TEXT.AREA.y) if _print!=null else 0.
	var fraction := goal / maxf(_print.limit,1.) if _print!=null else 0.
	for i in 2:
		var s := 1. if i else -1.
		var roller := _rollers[i]
		roller.position = Vector3(0,.019,s*height)
		roller.rotation.x = (metres - s*(HALF-height))/RADIUS
		var wind := lerpf(.96,1.045,fraction if i==0 else 1.-fraction)
		roller.scale = Vector3(1.,wind,wind)

func _move(value: float) -> void:
	_print.offset = value
	_print.queue_redraw()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_mat.set_shader_parameter("travel",fposmod(value/TEXT.AREA.x+float(_id%23)/23.,1.))
	_wind()

func scroll(pixels: float) -> bool:
	if not is_finite(pixels) or _print==null or _session!=LIB.reading_session: return false
	var next := clampf(goal+pixels,0.,_print.limit)
	if is_equal_approx(goal,next): return false
	# Commit the destination when the gesture succeeds. A hand can drop,
	# shelve, change type, or leave the world before the tween finishes.
	var destination := _print.mark(next)
	if not LIB.save_page(_id,roundi(next),destination,true):
		push_warning("Could not save the scroll position")
	var rustle := _motion==null or not _motion.is_running()
	if _motion!=null: _motion.kill()
	if rustle: SFX.play_at(self,"page")
	goal = next
	_anchor = destination
	_motion = create_tween()
	var duration := clampf(absf(goal-_print.offset)/2400.,.13,.34)
	_motion.tween_method(_move,_print.offset,goal,duration).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	return true

func turn(dir: int, full := false) -> bool:
	return scroll(signi(dir)*(.66*TEXT.AREA.y if full else _print.em*2.7))

func finish() -> void:
	if _motion!=null: _motion.kill()
	_flick.clear()
	_move(goal)

func swipe(tip: Vector3, now: float) -> bool:
	if not tip.is_finite() or not is_finite(now):
		_flick.clear()
		return false
	var p := to_local(tip)
	if absf(p.x)>HALF_WIDTH+.009 or absf(p.z)>HALF+.016 or absf(p.y)>.065:
		_flick.clear()
		return false
	_flick.append([now,p.z,p.x])
	while not _flick.is_empty() and now-float(_flick[0][0])>.38: _flick.pop_front()
	if _flick.size()<3: return false
	var distance := float(_flick[0][1])-p.z
	if rare and absf(float(_flick[0][2])-p.x)>.076 and absf(distance)<.035:
		_flick.clear()
		return toggle_script()
	if absf(distance)<.037: return false
	_flick.clear()
	return scroll(distance*TEXT.AREA.y/(2.*HALF))
