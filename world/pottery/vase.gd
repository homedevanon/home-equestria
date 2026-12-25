extends Node3D
## A Blender shape key rig shared by the preview, inventory camera and placed pot.
const CLAY:=preload("res://world/pottery/wheel.res")
const SHADE:=preload("res://world/pottery/ceramic.gdshader")
const CODE:=preload("res://world/pottery/vase_code.gd")
const STORE:=preload("res://world/pottery/vase_store.gd")
var bounds:=AABB()
var body:MeshInstance3D
var material:ShaderMaterial
var profile:=PackedVector2Array()
var height:=.0

func configure_body(item:RigidBody3D,holder:CollisionShape3D)->void:
	var id:=str(item.get_meta("item_id",""))
	apply(CODE.shape(id))
	reglaze(id)
	var box:=BoxShape3D.new()
	box.size=bounds.size
	holder.shape=box
	item.mass=.342
	holder.position=bounds.get_center()
	add_to_group("ai_observable")

func reglaze(id:String)->void:
	var canvas:=STORE.read(id)
	finish(ImageTexture.create_from_image(canvas) if canvas!=null else null)
	set_meta("ai_id",id)
	set_meta("ai_label","a hand-thrown vase" if canvas==null else "a hand-painted vase made by the player")

func finish(image:Texture2D)->void:
	material.set_shader_parameter("glaze",image)
	material.set_shader_parameter("painted",image!=null)

func apply(p:Array)->void:
	if body==null:
		body=MeshInstance3D.new()
		body.mesh=CLAY
		material=ShaderMaterial.new()
		material.shader=SHADE
		body.material_override=material
		body.name="Vessel"
		add_child(body)
	for i in 4:body.set_blend_shape_value(i,float(p[i]))
	height=CODE.height(p)
	body.scale.y=height/CODE.H
	material.set_shader_parameter("ground",CODE.COLOURS[p[5]])
	profile.clear()
	bounds=measure(p,profile)

## Use the same authored profile for collision, placement and the mesh.
static func measure(p:Array,rings:=PackedVector2Array())->AABB:
	var radius:=0.
	var h:=CODE.height(p)
	for point:Array in CLAY.get_meta("section").rings:
		var r:float=point[1]
		for i in 4:r+=float(p[i])*float(point[2+i])
		r*=.001
		rings.append(Vector2(r,float(point[0])*h))
		radius=maxf(radius,r)
	return AABB(Vector3(-radius,0,-radius),Vector3(radius*2,h,radius*2))

# Intersect the outside of each section. Keeping the first forward hit prevents
# marks from bleeding onto the back, through the lip or across empty space.
func contact(ray:Vector3,dir:Vector3)->Dictionary:
	var best:=INF
	var uv:=Vector2.ZERO
	var normal:=Vector3.ZERO
	for i in range(profile.size()-1):
		var a:=profile[i]
		var b:=profile[i+1]
		var incline:float=(b.x-a.x)/(b.y-a.y)
		var r:=a.x+(ray.y-a.y)*incline
		var k:=dir.y*incline
		var aa:=dir.x*dir.x+dir.z*dir.z-k*k
		if absf(aa)<.00000001:continue
		var bb:=ray.x*dir.x+ray.z*dir.z-r*k
		var cc:=ray.x*ray.x+ray.z*ray.z-r*r
		var delta:=bb*bb-aa*cc
		if delta<.0:continue
		var t:=(-bb-sqrt(delta))/aa
		if t<=0. or t>=best:continue
		var p:=ray+dir*t
		if p.y<a.y-.000001 or p.y>b.y+.000001:continue
		best=t
		uv=Vector2(atan2(p.x,p.z)/TAU+.5,1.-p.y/height)
		normal=(Vector3(p.x,0,p.z).normalized()-Vector3.UP*incline).normalized()
	if not is_finite(best) or uv.y<.032 or uv.y>.941:return {}
	return {"uv":uv,"at":ray+dir*best,"normal":normal}

