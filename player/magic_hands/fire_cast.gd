extends Node3D
## A short, non-damaging fire spell. The moving light and the dispersal
## follow the same swept trajectory. No combat, fire propagation or item transfer.
const AURA := preload("res://world/characters/magic/magic_aura.gd")
const GOLD := Color("ffc14e")
const EMBER := Color("ff5528")
const RADIUS := .122
const SPEED := 12.5
const GRAVITY := Vector3(0,-2.25,0)
const TIME := 1.55
var _flight:=0.
var _velocity:=Vector3.ZERO
var _body:Node3D
var _heart:Node3D
var _tail:Array[Node3D]=[]
var _light:OmniLight3D
var _query:=PhysicsShapeQueryParameters3D.new()
var landed:=false

func start(origin:Vector3,aim:Vector3,skip:Array[RID])->bool:
	if not origin.is_finite() or not aim.is_finite() or aim.length_squared()<.0001:return false
	top_level=true
	global_position=origin
	_velocity=aim.normalized()*SPEED
	var ball:=SphereShape3D.new()
	ball.radius=RADIUS
	_query.shape=ball
	_query.exclude=skip
	_query.collision_mask=1
	_query.transform=Transform3D(Basis.IDENTITY,origin)
	if not get_world_3d().direct_space_state.intersect_shape(_query,1).is_empty():return false
	_body=AURA.create(self,EMBER,1.,.192)
	_heart=AURA.create(self,GOLD,.86,.129,true)
	_light=OmniLight3D.new()
	_light.light_color=GOLD
	_light.light_energy=1.65
	_light.omni_range=2.9
	add_child(_light)
	for i in 3:
		var wisp:=Node3D.new()
		add_child(wisp)
		wisp.set_meta("aura",AURA.create(wisp,EMBER.lerp(GOLD,float(i)/4.),.6-float(i)*.11,.114-float(i)*.026,true))
		_tail.append(wisp)
	set_physics_process(true)
	return true

func _physics_process(delta:float)->void:
	if landed or not is_instance_valid(_light):return
	var span:=minf(delta,TIME-_flight)
	if span<=0.:
		_end()
		return
	var movement:=_velocity*span+GRAVITY*.5*span*span
	_query.transform=Transform3D(Basis.IDENTITY,global_position)
	_query.motion=movement
	var result:=get_world_3d().direct_space_state.cast_motion(_query)
	var free:=clampf(result[0],0.,1.) if result.size()==2 else 0.
	global_position+=movement*free
	_velocity+=GRAVITY*span
	_flight+=span
	for i in _tail.size():
		var delay:=minf(.023*float(i+1),_flight)
		_tail[i].position=-_velocity*delay+Vector3.UP*(.012+.006*i)*sin(32.*_flight-i)
	if free<1. or _flight>=TIME:_end()

func _end()->void:
	landed=true
	set_physics_process(false)
	if is_instance_valid(_body):_body.release()
	if is_instance_valid(_heart):_heart.release()
	for wisp in _tail:
		var aura:Variant=wisp.get_meta("aura") if wisp.has_meta("aura") else null
		if is_instance_valid(aura):aura.release()
	var pulse:=AURA.create(self,GOLD,.93,.316,true)
	var fade:=create_tween()
	fade.tween_property(_light,"light_energy",2.8,.07)
	if is_instance_valid(pulse):fade.tween_callback(pulse.release)
	fade.tween_property(_light,"light_energy",0.,.37)
	fade.tween_interval(.58)
	fade.tween_callback(queue_free)
