extends Node3D
## The lantern glass belongs to the street kit. Only the few pools of light
## closest to the passerby need real lights on the pavement at dusk.
const QUEST := preload("res://world/performance/quest_profile.gd")
const POST := preload("res://world/street_lamps.gd")
const VIEW := preload("res://world/player_view.gd")
const INTERVAL:=.212
const LIMITS:=[0,4,8,12,16]
var bulbs:=PackedVector3Array()
var pool:Array[OmniLight3D]=[]
var last:=Vector3.INF
var tier:=-1
var clock:Node
var settings:Node
var last_energy:=-1.

func setup(anchor:Node3D,library:MeshLibrary)->void:
	name="Lamplight"
	anchor.add_child(self)
	physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	if DisplayServer.get_name()=="headless" or QUEST.active():
		return
	clock=get_node_or_null("/root/TimeOfDay")
	settings=get_node_or_null("/root/Quality")
	var places:PackedFloat32Array=library.get_meta("poses")
	for row:Dictionary in library.get_meta("placements"):
		if row.id!="Lamp":continue
		for i in range(row.first,row.first+row.count):
			var n:=i*7
			var socket:=Vector3(places[n],places[n+1],places[n+2])
			var turn:=Basis(Vector3.UP,places[n+3])
			bulbs.append(socket+turn*Vector3(.943*places[n+4],2.482*places[n+5],0.))
		break
	if bulbs.is_empty():return
	var timer:=Timer.new()
	timer.wait_time=INTERVAL
	timer.autostart=true
	timer.timeout.connect(_refresh)
	add_child(timer)
	_refresh.call_deferred()

func _refresh()->void:
	if not is_inside_tree() or is_queued_for_deletion():return
	var eye:=VIEW.camera(self)
	if not eye or not clock:return
	focus(to_local(eye.global_position),int(settings.preset) if settings else 3,1.-smoothstep(.08,.45,clock.daylight()))

func focus(at:Vector3,quality:int,energy:float)->void:
	var count:int=LIMITS[clampi(quality,0,4)]
	if energy<.002 or count==0 or at.length_squared()>495.*495.:
		visible=false
		return
	var moved:=not visible or tier!=quality or at.distance_squared_to(last)>4.
	visible=true
	if moved:
		last=at
		tier=quality
		var spots:=[]
		for b:Vector3 in bulbs:
			var d:=at.distance_squared_to(b)
			if d<35.*35.:spots.append([d,b])
		spots.sort_custom(func(a:Array,b:Array)->bool:return a[0]<b[0])
		count=mini(count,spots.size())
		while pool.size()<count:
			var light:=OmniLight3D.new()
			light.omni_range=5.931
			light.omni_attenuation=1.233
			light.light_color=Color("ffb36c")
			light.shadow_enabled=false
			light.light_bake_mode=Light3D.BAKE_DISABLED
			light.set_meta("night_energy",4.08)
			var socket:=Node3D.new()
			add_child(socket)
			socket.add_child(light)
			POST._setup(light)
			light.distance_fade_begin=20.
			light.distance_fade_length=14.
			pool.append(light)
		for i in pool.size():
			pool[i].get_parent().visible=i<count
			if i<count:pool[i].position=spots[i][1]
	if moved or absf(energy-last_energy)>.004:
		last_energy=energy
		for light:OmniLight3D in pool:POST.apply(light,energy)

