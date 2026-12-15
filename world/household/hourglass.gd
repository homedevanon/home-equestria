extends Node
## The glass turns around its axle. Sand already in the bottom becomes the
## next pour, so turning it back early measures just the elapsed interval.
const SECONDS := 60.
const SWING := .84
const PARTS := ["hourglass","sand_base","sand_cap","sand_stream"]
var pivot: Node3D
var bottom: Node3D
var top: Node3D
var stream: Node3D
var rest: Basis
var amount := 0.
var swing := 0.
var flipped := false

static func install(parent:Node3D,pieces:Array)->Node:
	var art:={}
	for part:Dictionary in pieces:
		var key:String=part.get("action","")
		if key in PARTS:art[key]=part.node
	if not art.has("hourglass"):return null
	if art.size()!=PARTS.size():
		push_warning("The hourglass is missing its sand.")
		return null
	var timer:Node=load("res://world/household/hourglass.gd").new()
	timer.name="Hourglass"
	parent.add_child(timer)
	timer.mount(art)
	return timer

func mount(art:Dictionary)->void:
	pivot=art.hourglass
	rest=pivot.basis
	bottom=art.sand_base
	top=art.sand_cap
	stream=art.sand_stream
	for bowl:Node3D in [bottom,top]:bowl.reparent(pivot,true)
	_show_sand()
	set_process(false)

func _fill(bowl:Node3D,share:float)->void:
	bowl.visible=share>.001
	bowl.scale.y=maxf(.001,share)

func _show_sand()->void:
	_fill(top,amount)
	_fill(bottom,1.-amount)
	stream.visible=swing<=0. and amount>0.

func turn()->bool:
	if swing>0.:return false
	swing=SWING
	stream.hide()
	set_process(true)
	return true

func prompt()->String:
	if swing>0.:return "Turning the glass…"
	if amount>0.:return "Turn the hourglass · %d s left" % ceili(amount*SECONDS)
	return "Turn the hourglass · one minute"

func _process(delta:float)->void:
	if swing>0.:
		var used:=minf(delta,swing)
		swing-=used
		delta-=used
		var tilt:=smoothstep(.0,1.,1.-swing/SWING)
		pivot.basis=rest*Basis(Vector3.RIGHT,PI*(1.-tilt if flipped else tilt))
		if swing>0.:return
		flipped=not flipped
		var lower:=bottom
		bottom=top
		top=lower
		amount=1.-amount
	amount=maxf(.0,amount-delta/SECONDS)
	if amount<.000001:amount=.0
	_show_sand()
	if amount==0.:set_process(false)
