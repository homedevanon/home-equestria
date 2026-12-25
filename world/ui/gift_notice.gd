extends Control
## A short receipt on desktop. A hand-side progress card in XR with no world-space buttons.
## Lazily attached on the first actual offer and ticked by the existing hand feeding owner.
const STYLE:=preload("res://world/ui/menu_style.gd")
const CARD:=preload("res://world/ui/menu_card.gd")
const ICON:=preload("res://world/ui/menu_icon.gd")
const SIZE:=Vector2(478,110)
const RANGE_M:=.87
var headline:=""
var detail:=""
var kind:="gift"
var fraction:=-1.
var _life:=0.
var _viewport:SubViewport
var _bill:Sprite3D
var _screen:CanvasLayer
var _camera:Camera3D
var _side:=""
var below_book := false:
	set(value):
		if below_book==value: return
		below_book = value
		if is_instance_valid(_screen): _fit()

func attach(owner_node:Node, camera:Camera3D, stereo:bool) -> void:
	_camera=camera
	mouse_filter=MOUSE_FILTER_IGNORE
	size=SIZE
	if stereo:
		_viewport=SubViewport.new()
		_viewport.transparent_bg=true
		_viewport.disable_3d=true
		_viewport.size=Vector2i(SIZE*2.)
		_viewport.size_2d_override=Vector2i(SIZE)
		_viewport.size_2d_override_stretch=true
		_viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
		owner_node.add_child(_viewport)
		_viewport.add_child(self)
		_bill=Sprite3D.new()
		_bill.texture=_viewport.get_texture()
		_bill.shaded=false
		_bill.pixel_size=.000394
		_bill.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		owner_node.add_child(_bill)
		_bill.hide()
	else:
		_screen=CanvasLayer.new()
		_screen.layer=7
		owner_node.add_child(_screen)
		_screen.add_child(self)
		get_viewport().size_changed.connect(_fit)
		_fit()
	var panel:=CARD.new()
	panel.show_behind_parent=true
	panel.radius=24
	panel.inset=8
	add_child(panel)
	panel.size=SIZE
	hide()

func _fit() -> void:
	var space:=get_viewport_rect().size
	var k:=clampf(minf(space.y/924.,space.x/682.),.59,1.23)
	scale=Vector2.ONE*k
	position=Vector2((space.x-SIZE.x*k)*.5,space.y*(.87 if below_book else .116)-SIZE.y*k*.52).round()

func present(label:String, line:String, icon:String, side:String, progress:=-1.) -> void:
	headline=label
	detail=line
	kind=icon
	fraction=progress
	_side=side
	_life=.23 if progress>=0 else 2.8
	show()
	queue_redraw()
	if is_instance_valid(_bill):
		_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
		_bill.show()

func stop(holding_only:=false) -> void:
	if holding_only and fraction<0:return
	_life=0.
	hide()
	if is_instance_valid(_bill):
		_bill.hide()
		_viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED

func tick(dt:float, hands:Dictionary) -> void:
	if _life<=0:return
	_life-=dt
	if _life<=0 or not is_instance_valid(_camera) or not _camera.current:
		stop()
		return
	if not is_instance_valid(_bill):return
	# Keep the muzzle and the held item visible. At arm's length the card is
	# big enough to read without occupying the centre of the player's view.
	var basis:=_camera.global_basis.orthonormalized()
	var held:Variant=hands.get(_side)
	var item:Node3D=held as Node3D if is_instance_valid(held) else null
	var target:=Vector3(0,-.224,-RANGE_M)
	if is_instance_valid(item) and fraction>=0:
		var local:=basis.transposed()*(item.global_position-_camera.global_position)
		var depth:=clampf(-local.z,.62,1.14)
		target=Vector3(clampf(local.x,-depth*.37,depth*.37),clampf(local.y-.15,-depth*.46,depth*.015),-depth)
	_bill.global_transform=Transform3D(basis,_camera.global_position+basis*target)

func _line(words:String,face:Font,sz:int,y:float,color:Color) -> void:
	while sz>17 and face.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x>349:sz-=1
	while words.length()>1 and face.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x>349:
		words=words.left(-2)+"…"
	draw_string(face,Vector2(96,y),words,HORIZONTAL_ALIGNMENT_LEFT,349,sz,color)

func _package(o:Vector2,color:Color) -> void:
	draw_set_transform(o)
	draw_rect(Rect2(-14,-2,28,18),color)
	draw_rect(Rect2(-17,-6,34,6),STYLE.PINK)
	draw_rect(Rect2(-2,-6,4,22),STYLE.INK)
	for i:float in [-1.,1.]:
		draw_polyline(PackedVector2Array([Vector2(0,-6),Vector2(i*4,-13),
			Vector2(i*9,-15),Vector2(i*12,-11),Vector2(i*9,-7),Vector2(0,-6)]),STYLE.BUTTER,2.4,true)
	draw_set_transform(Vector2.ZERO)

func _draw() -> void:
	var tint:=STYLE.BUTTER if kind=="info" else STYLE.MINT if kind=="check" else STYLE.PINK
	var o:=Vector2(54,55)
	draw_circle(o,30,Color(STYLE.INK,.51))
	draw_arc(o,31,0,TAU,64,Color(tint,.39),1.6,true)
	if fraction>=0:
		draw_arc(o,31,-PI*.5,-PI*.5+TAU*clampf(fraction,0,1),52,STYLE.BUTTER,4,true)
	if kind=="gift":_package(o,tint)
	else:ICON.paint(get_canvas_item(),Rect2(o-Vector2.ONE*17,Vector2.ONE*34),kind,tint)
	ICON.paint(get_canvas_item(),Rect2(425,21,20,20),"sparkle",STYLE.BUTTER)
	_line(headline,STYLE.HEADING,30,50,tint)
	_line(detail,STYLE.BOLD,19,79,STYLE.CREAM)
