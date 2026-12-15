extends MultiMeshInstance3D
## Reuse the same set of authored cloud shapes. Old puffs rise at the
## point where they left the stack. New ones inherit a little forward motion.
const KIT := preload("res://world/express/workshop.gd")
const STEAM := preload("res://world/express/cloud.gdshader")
const SPACE := 29
var wind:=Vector3(.436,.0,.254)
var last:=.0
var count:=0
var samples:Array[Dictionary]=[]

func setup(model:KIT) -> void:
	name="Steam"
	physics_interpolation_mode=PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var steam:=ShaderMaterial.new()
	steam.shader=STEAM
	material_override=steam
	var set0:=MultiMesh.new()
	set0.transform_format=MultiMesh.TRANSFORM_3D
	set0.mesh=model.parts.Steam
	set0.instance_count=SPACE
	set0.visible_instance_count=0
	set0.custom_aabb=AABB(Vector3(-88.,-16.,-88.),Vector3(176.,44.,176.))
	multimesh=set0

func clear() -> void:
	samples.clear()
	multimesh.visible_instance_count=0
	hide()
	last=.0

func tick(stack:Vector3,move:Vector3,speed:float,dt:float,under:float,cheap:bool,whistle:float) -> void:
	if last>.0 and stack.distance_squared_to(global_position)>52.*52.:clear()
	show()
	global_position=stack
	last+=dt
	var every:=lerpf(.718,.111,clampf(speed/21.,.0,1.)) if whistle<.5 else .089
	if cheap:every*=1.77
	if last>=every and under<-.421 and samples.size()<SPACE:
		last=fmod(last,every)
		count+=1
		var lifetime:=1.42 if cheap else 2.57
		samples.append({"start":stack,"a":count*1.756,"age":0.,"duration":lifetime,
			"drift":move*speed*.123+wind+Vector3.UP*(1.381+whistle*.72),"bell":whistle})
	var used:=0
	for i in range(samples.size()-1,-1,-1):
		var f:=samples[i]
		f.age+=dt
		var t:float=f.age/f.duration
		if t>=1.:
			samples.remove_at(i)
			continue
		var at:Vector3=Vector3(f.start)-stack+Vector3(f.drift)*f.age
		at+=Vector3(sin(t*3.61+f.a),0,cos(t*3.165-f.a))*.48*t
		var size:float=(.346+1.47*t+.526*f.bell)*(1.-smoothstep(.676,1.,t))
		var turn:=Basis(Vector3.UP,f.a+t*.971).scaled(Vector3.ONE*maxf(size,.01))
		multimesh.set_instance_transform(used,Transform3D(turn,at))
		used+=1
	multimesh.visible_instance_count=used
