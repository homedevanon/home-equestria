extends Node3D
## Both faces read the same civil time. Signs use local axes, so the back
## clock turns in the opposite direction in model space.
const FRAME:=preload("res://world/household/surfaces.gd")
var arms:Array[MeshInstance3D]=[]
var origins:=PackedFloat32Array()
var periods:=PackedFloat32Array()
var directions:=PackedFloat32Array()
var previous:=-1
var clock:Node

func mount(anchor:Node3D,folder:String,info:Dictionary)->void:
	name="TownClock"
	anchor.add_child(self)
	for part:Dictionary in info.extras.moving:
		if part.kind not in ["Minute","Hour"]:continue
		var needle:=MeshInstance3D.new()
		needle.mesh=load(folder+str(info.id)+"_"+part.file+".res")
		needle.name=("Town" if part.face<0 else "Platform")+part.kind
		needle.position=FRAME.at(part.origin)
		needle.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(needle)
		arms.append(needle)
		origins.append(part.rest)
		periods.append(12. if part.kind=="Hour" else 1.)
		directions.append(part.face)
	clock=get_node_or_null("/root/TimeOfDay")
	tick(clock.hours if clock else 10.483)

func set_active(enabled:bool)->void:
	if visible==enabled:return
	visible=enabled
	if enabled and clock:
		tick(clock.hours)
		if not clock.time_changed.is_connected(tick):clock.time_changed.connect(tick)
	elif clock and clock.time_changed.is_connected(tick):
		clock.time_changed.disconnect(tick)

func tick(hours:float)->void:
	var minute:=floori(hours*60.)
	if previous==minute:return
	previous=minute
	for i in arms.size():
		arms[i].rotation.z=TAU*directions[i]*(origins[i]-fposmod(minute/60./periods[i],1.))

