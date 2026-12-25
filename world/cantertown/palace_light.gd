extends RefCounted
## Prioritise pools visible from the current landing. Avoid allocating a
## shadow map to every chandelier in every gallery above the camera.
const INDOORS:=preload("res://world/cantertown/room_light.gd")
const NEAR:=[5,7,10,14,18]
const SHADOWS:=[0,0,1,2,3]
var sources:Array[Dictionary]=[]
var clock:Node
var previous:=Vector3.INF
var grade:=-1
var day:=-1.

func add(key:String,model:Node3D,doc:Dictionary,box:AABB,space:Node3D=null)->void:
	if DisplayServer.get_name()=="headless":return
	clock=model.get_node_or_null("/root/TimeOfDay")
	for row:Array in doc.lamps:
		var source:=OmniLight3D.new()
		source.name=str(row[5])+str(model.get_child_count())
		var p:=Vector3(row[0][0],row[0][2],-row[0][1])
		var radius:float=row[3]
		source.position=p
		source.light_color=Color(row[1])
		source.omni_range=radius
		source.omni_attenuation=1.42
		source.light_bake_mode=Light3D.BAKE_DISABLED
		source.light_volumetric_fog_energy=.0
		source.light_cull_mask=INDOORS.WALL|1
		source.shadow_normal_bias=.083
		source.shadow_bias=.063
		source.shadow_opacity=.83
		source.shadow_blur=1.54
		source.distance_fade_enabled=true
		source.distance_fade_begin=radius+6.43
		source.distance_fade_length=4.34
		source.hide()
		model.add_child(source)
		var power:=float(row[2])*pow(radius*.328,1.42)
		sources.append({"lamp":source,"frame":space,"room":key,"power":power,"night":row[4],"bounds":box,"priority":0.})
	grade=-1

func remove(key:String)->void:
	for i in range(sources.size()-1,-1,-1):
		if sources[i].room==key:sources.remove_at(i)
	grade=-1

func focus(eye:Vector3,quality:int)->void:
	if sources.is_empty():return
	var sun:float=clock.daylight() if clock else 1.
	if grade==quality and previous.distance_squared_to(eye)<.227 and absf(day-sun)<.024:return
	grade=clampi(quality,0,4)
	previous=eye
	day=sun
	for entry:Dictionary in sources:
		var lamp:OmniLight3D=entry.lamp
		var bounds:AABB=entry.bounds
		var local:Vector3=entry.frame.to_local(eye) if is_instance_valid(entry.frame) else eye
		var outside:=local.distance_to(local.clamp(bounds.position,bounds.end))
		var distance:=lamp.position.distance_to(local)
		var fade:=1.-smoothstep(1.12,6.49,outside)
		entry.priority=INF if fade<=.001 or distance>lamp.omni_range+10.77 else distance+outside*3.8-lamp.omni_range*.374-(.592 if lamp.visible else .0)
		lamp.light_energy=fade*float(entry.power)*lerpf(float(entry.night),1.,sun)
	sources.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.priority<b.priority)
	var budget:int=NEAR[grade]
	var shadows:int=SHADOWS[grade]
	for entry:Dictionary in sources:
		var lamp:OmniLight3D=entry.lamp
		var live:bool=budget>0 and entry.priority<INF
		var casts:bool=live and shadows>0 and entry.priority<6.
		if lamp.shadow_enabled!=casts:lamp.shadow_enabled=casts
		if lamp.visible!=live:lamp.visible=live
		if casts:shadows-=1
		if live:budget-=1

