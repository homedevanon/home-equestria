extends RefCounted
## The two pairs of signals come on before the headlamp, then release
## only after the observation deck has passed. A half gate leaves an exit.
const WAY := preload("res://world/express/diagram.gd")
var site:String
var arms:Array[MeshInstance3D]=[]
var lamps:Array[MeshInstance3D]=[]
var at:Vector3
var lit:=false
var closed:=.0
var active:=false
var elapsed:=.0
var next_bell:=.0
var signal_at:Node3D

func _init(art:Node3D,street:String) -> void:
	site=street
	var hub:Node3D=art.get_node("Crown_"+site)
	at=hub.global_position
	for k in 2:
		var pole:=art.get_node("Bell_"+site+str(k)) as StaticBody3D
		arms.append(pole.get_node("Arm"))
		lamps.append(pole.get_node("Warning"))
		if k==0:signal_at=pole

func tick(rail:WAY,metres:float,speed:float,dt:float,cut:bool) -> bool:
	if not rail.events.has(site):return false
	var delta:float=rail.events[site][0]-metres
	var approach:=delta-WAY.LEAD
	var tail:=delta-WAY.TAIL
	var near:=approach<maxf(25.,speed*7.83) and tail> -8.
	if not near and not active and closed<=0.:return false
	if near!=active:
		active=near
		elapsed=.0
		next_bell=.0
	elapsed+=dt
	var time:=1. if active and (elapsed>1.14 or approach<13. or cut) else .0
	closed=time if cut else move_toward(closed,time,dt*.415)
	for m:MeshInstance3D in arms:m.rotation.z=1.229*(1.-smoothstep(.0,1.,closed))
	lit=active and fmod(elapsed,.778)<.492
	for m:MeshInstance3D in lamps:m.visible=lit
	if active and elapsed>next_bell:
		next_bell=elapsed+.778
		return true
	return false
