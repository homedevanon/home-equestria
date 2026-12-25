extends SubViewport
## Close view of the very same rig that goes into the case. A controller and a mouse
## point into this camera in local pixels. Left / right turn the clay, never the room.
const ITEM:=preload("res://world/pottery/vase.gd")
const CODE:=preload("res://world/pottery/vase_code.gd")
const BRUSHES:={"brush":"brush","pencil":"pencil","sponge":"scraper"}
const RECT:=Rect2(72,98,583,542)
var vase:Node3D
var lens:Camera3D
var implements:Dictionary={}
var colours:Array[StandardMaterial3D]=[]
var tip:Dictionary={}
var face:ImageTexture
var selected:=""
var drawn:=0

func _ready()->void:
	size=Vector2i(RECT.size)
	msaa_3d=Viewport.MSAA_4X
	transparent_bg=true
	own_world_3d=true
	render_target_update_mode=SubViewport.UPDATE_ONCE
	vase=ITEM.new()
	add_child(vase)
	lens=Camera3D.new()
	add_child(lens)
	lens.projection=Camera3D.PROJECTION_ORTHOGONAL
	lens.size=.497
	lens.near=.02
	lens.far=4.
	lens.look_at_from_position(Vector3(0,.38,1.1),Vector3(0,.192,0),Vector3.UP)
	lens.current=true
	var env:=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color.TRANSPARENT
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("efddee")
	env.ambient_light_energy=.486
	env.tonemap_mode=Environment.TONE_MAPPER_LINEAR
	lens.environment=env
	_light(Vector3(-.84,.95,.836),Color("fff2de"),1.72)
	_light(Vector3(.577,.49,-.3),Color("c2edf1"),1.27)
	_light(Vector3(.4,-.53,.5),Color("ffd5ec"),.346)
	set_process(false)

func _light(at:Vector3,tint:Color,energy:float)->void:
	var lamp:=DirectionalLight3D.new()
	add_child(lamp)
	lamp.light_color=tint
	lamp.light_energy=energy
	lamp.look_at_from_position(at,Vector3.ZERO,Vector3.UP)
	lamp.shadow_enabled=false

func direct(values:Array,angle:float)->void:
	vase.apply(values)
	vase.rotation.y=angle
	changed()

func upload(image:Image)->void:
	if face==null:face=ImageTexture.create_from_image(image)
	else:face.update(image)
	vase.finish(face)
	changed()

func load_tool(id:String)->void:
	if not implements.has(id):
		var item:=load("res://world/painting/models/"+BRUSHES[id]+".glb").instantiate() as Node3D
		add_child(item)
		implements[id]=item
		var marker := item.find_child("Tip",true,false) as Node3D
		tip[id] = item.to_local(marker.global_position) if marker else Vector3.ZERO
		for m:MeshInstance3D in item.find_children("*","MeshInstance3D",true,false):
			m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if m.mesh==null or id!="brush":continue
			for index in m.mesh.get_surface_count():
				var orig:=m.mesh.surface_get_material(index) as StandardMaterial3D
				if orig==null or not orig.resource_name.to_lower().begins_with("bristle"):continue
				var copy:=orig.duplicate()
				m.set_surface_override_material(index,copy)
				colours.append(copy)
	implements[id].visible=false

func point(p:Vector2) -> Dictionary:
	if not RECT.has_point(p):return {}
	var pixel:=p-RECT.position
	var origin:Vector3=vase.to_local(lens.project_ray_origin(pixel))
	var direction:Vector3=vase.global_basis.inverse()*lens.project_ray_normal(pixel)
	return vase.contact(origin,direction)

func stylus(id:String,hit:Dictionary,tint:Color)->void:
	if selected!="" and implements.has(selected):implements[selected].hide()
	selected=""
	if hit:
		if not implements.has(id):load_tool(id)
		var point0:Vector3=vase.to_global(hit.at)
		var normal:Vector3=vase.global_basis*hit.normal
		var aim:=-(Vector3(.8,-.638,.87)+normal*.71).normalized()
		var basis:=Basis.looking_at(aim,Vector3.UP)*.751
		var item:Node3D=implements[id]
		item.global_transform=Transform3D(basis,point0-basis*tip[id])
		selected=id
		for colour:StandardMaterial3D in colours:colour.albedo_color=tint
		item.show()
	changed()

func changed()->void:
	render_target_update_mode=SubViewport.UPDATE_ONCE
	drawn=3
	set_process(true)

func _process(_delta:float)->void:
	drawn-=1
	if is_instance_valid(get_parent()):get_parent().queue_redraw()
	if drawn<=0:set_process(false)

