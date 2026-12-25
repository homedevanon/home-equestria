extends BaseButton
## One little character that can be pressed. It has two poses and changes between them with the rest
## of the page. Under the pointer it cannot stand still, and the chosen one wears a star.
const ART:=preload("res://world/figments/art.gd")
var poses:Array=[]
var chosen_poses:Array=[]
var chosen:=false:
	set(value):
		chosen=value
		queue_redraw()
var pose:=0:
	set(value):
		pose=value
		queue_redraw()
var hop:=0.:
	set(value):
		hop=value
		queue_redraw()
var star:=true
var _wiggle:=0.

func _init(poses_:Array,middle:Vector2,tip:="",room:=Vector2(4,4))->void:
	poses=poses_
	size=poses[0].get_size()+room
	position=(middle-size*.5).floor()
	tooltip_text=tip
	focus_mode=Control.FOCUS_NONE
	pressed.connect(jump)

func jump()->void:
	var way:=create_tween()
	way.tween_property(self,"hop",5.,.09).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	way.tween_property(self,"hop",0.,.13).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)

func _process(delta:float)->void:
	if not is_hovered() or disabled:
		if _wiggle!=0.:
			_wiggle=0.
			queue_redraw()
		return
	var before:=int(_wiggle*5.)
	_wiggle+=delta
	if int(_wiggle*5.)!=before:queue_redraw()

func _draw()->void:
	var list:=chosen_poses if chosen and not chosen_poses.is_empty() else poses
	var shown:Texture2D=list[(pose+int(_wiggle*5.))%list.size()]
	var at:=((size-shown.get_size())*.5).floor()-Vector2(0,roundf(hop))
	if is_pressed() and not disabled:at.y+=1.
	draw_texture(shown,at,Color(1,1,1,.3) if disabled else Color.WHITE)
	if chosen and star:draw_texture(ART.sprite("star"),Vector2(size.x-6,-1+pose%2))
