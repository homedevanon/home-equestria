extends Node3D
## A rigid floor between two swivelling ends, with a flexible pleated sleeve.
const KIT := preload("res://world/express/workshop.gd")
const MAT := preload("res://world/express/gangway.gdshader")
const ROUTE := preload("res://world/express/diagram.gd")
var fore: Node3D
var aft: Node3D
var front_z:=.0
var back_z:=.0
var high: MeshInstance3D
var low: MeshInstance3D
var surface: StaticBody3D
var length:=.0
var number:=0

func build(f: Node3D, b: Node3D, order: int, kit:KIT) -> void:
	number=order
	fore=f
	aft=b
	front_z=fore.spec.car.length*.5-.152
	back_z=-aft.spec.car.length*.5+.152
	high=kit.mount(self,"Bellows",128.,false)
	low=kit.mount(self,"JointLow",1200.,false)
	var cloth:=ShaderMaterial.new()
	cloth.shader=MAT
	high.material_override=cloth
	high.custom_aabb=AABB(Vector3(-1.34,.874,-2.3),Vector3(2.68,3.431,4.6))

func prepare() -> void:
	if surface:return
	surface=KIT.FURNITURE.body(self,"Passage")
	surface.set_meta("express_deck",true)
	surface.set_meta("audio_material","wood")
	var reach:float=fore.spec.car.center-aft.spec.car.center-front_z+back_z
	KIT.FURNITURE.box(surface,Vector3(0.,ROUTE.FLOOR-.081,0.),Vector3(1.64,.177,reach+.226))
	KIT.FURNITURE.box(surface,Vector3(0.,3.793,0.),Vector3(1.609,.214,reach+.37))
	for s in [-1.,1.]:
		KIT.FURNITURE.box(surface,Vector3(s*.812,2.407,.0),Vector3(.137,2.46,reach+.27))

func release() -> void:
	if surface:
		remove_child(surface)
		surface.queue_free()
		surface=null

func follow(close:bool) -> void:
	var p := fore.global_transform
	var q := aft.global_transform
	var shoulder:=p*Vector3(0,0,front_z)
	var tail:=q*Vector3(0,0,back_z)
	length=shoulder.distance_to(tail)
	if length<.035:return
	var bearing:=Basis.looking_at(shoulder-tail,Vector3.UP)
	global_transform=Transform3D(bearing,shoulder.lerp(tail,.5))
	high.visible=close
	low.visible=not close
	if not close:
		low.scale.z=length+.096
		return
	var inv:=bearing.transposed()
	_set_end("bow",inv*p.basis)
	_set_end("stern",inv*q.basis)

func _set_end(prefix:String,frame:Basis) -> void:
	high.set_instance_shader_parameter(prefix+"_right",Vector4(frame.x.x,frame.x.y,frame.x.z,length))
	high.set_instance_shader_parameter(prefix+"_up",Vector4(frame.y.x,frame.y.y,frame.y.z,length))

func contains(p:Vector3) -> bool:
	var q:=to_local(p)
	return absf(q.x)<.96 and q.y>.868 and q.y<3.47 and absf(q.z)<length*.5+.14
