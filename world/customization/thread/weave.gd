extends RefCounted
## Pure garment display. A preview never takes a slot or a loan.
const PIECE:=preload("res://world/customization/thread/piece.gd")
const PRINT:=preload("res://world/customization/thread/swatch.gd")
const CLOTH:=preload("res://world/customization/thread/fabric.gdshader")
const EDGE:=preload("res://addons/cel-shader/outline-tinted.gdshader")
const DIR:="res://world/customization/thread/"
const PARTS:={"shirt":"DayShirt","vest":"Waistcoat","cap":"Propeller"}


static func paint(style:Dictionary,swatch:Texture2D=null,turn:=false)->ShaderMaterial:
	var mat:=ShaderMaterial.new()
	mat.shader=CLOTH
	var print_no:=int(style.print)
	if print_no==4:
		if swatch==null:swatch=PRINT.texture(style.image)
		if swatch==null:
			print_no=0
			mat.set_meta("missing_print",true)
		else:
			var dims:=swatch.get_size().max(Vector2.ONE)
			mat.set_shader_parameter("textile",swatch)
			mat.set_shader_parameter("picture_rect",Vector2.ONE*maxf(dims.x,dims.y)/dims)
	mat.set_shader_parameter("cloth",Color(style.fabric))
	mat.set_shader_parameter("band",Color(style.trim))
	mat.set_shader_parameter("size",PIECE.SIZES[int(style.scale)])
	mat.set_shader_parameter("weave",print_no)
	mat.set_shader_parameter("shift",Vector2(int(style.x)-8,int(style.y)-8)*.05)
	mat.set_shader_parameter("tilt",float(style.angle)*PI/12.)
	mat.set_shader_parameter("repeat_print",bool(style.tile))
	mat.set_shader_parameter("spin",turn and style.cut=="cap")
	if style.cut!="cap":
		var hem:=ShaderMaterial.new()
		hem.shader=EDGE
		hem.set_shader_parameter("outline_width",.00165)
		hem.set_shader_parameter("outline_color",Color(style.fabric).darkened(.73))
		mat.next_pass=hem
	return mat


static func folded(item:String)->ShaderMaterial:
	var style:=PIECE.design(item)
	if style.is_empty():
		style=PIECE.defaults()
		style.print=0
		style.fabric="3b3c46" if item!="sew:shoes" else "191f22"
		style.trim="842d32" if item=="sew:suit" else "726c72"
	return paint(style)


static func _attachment(sk:Skeleton3D,model:String)->MeshInstance3D:
	var root:Node3D=sk
	var cap:=model=="Propeller"
	if cap:
		var link:=sk.get_node_or_null("Crown") as BoneAttachment3D
		if link==null:
			link=BoneAttachment3D.new()
			link.name="Crown"
			link.bone_name=&"Head"
			sk.add_child(link)
		root=link
	var part:=root.get_node_or_null(model) as MeshInstance3D
	if part!=null:return part
	var template:=sk.get_node("head_smd") as MeshInstance3D
	part=MeshInstance3D.new()
	part.name=model
	part.mesh=load(DIR+model+".res")
	part.cast_shadow=template.cast_shadow
	part.layers=template.layers
	if cap:
		part.transform=sk.get_bone_global_rest(sk.find_bone("Head")).affine_inverse()
		part.skeleton=NodePath("")
	else:
		part.skin=template.skin
	root.add_child(part)
	if not cap:part.skeleton=part.get_path_to(sk)
	return part


static func _layer(sk:Skeleton3D,style:Dictionary,key:String,image:Texture2D=null)->void:
	var model:String=PARTS[style.cut]
	var part:=_attachment(sk,model)
	part.visible=true
	if not key.is_empty() and part.get_meta("piece","")==key:return
	var settings:=sk.get_node_or_null("/root/Settings") if sk.is_inside_tree() else null
	var rotate:bool=settings==null or settings.get_value("access/reduced_motion")!=true
	part.set_surface_override_material(0,paint(style,image,rotate))
	part.set_meta("piece",key)


static func apply(sk:Skeleton3D,worn:Dictionary,order:Dictionary={},image:Texture2D=null)->void:
	if not is_instance_valid(sk) or not sk.has_node("head_smd"):return
	for model:String in ["DayShirt","Waistcoat","Crown/Propeller"]:
		var old:Node3D=sk.get_node_or_null(model)
		if old:old.visible=false
	var layers:={}
	for item:String in worn.values():
		var style:=PIECE.design(item)
		if not style.is_empty():layers[style.cut]=item
	if order.get("cut")=="vest" and not layers.has("shirt"):
		# The display shirt is part of the mannequin, never a free item.
		var under:=PIECE.defaults()
		under.print=0
		under.fabric="ece0c7"
		_layer(sk,under,"sample")
	if layers.has("shirt") or order.get("cut") in ["shirt","vest"]:
		for name:String in ["NeckAndWrists","BodyTorso","torso0_smd"]:
			var old:Node3D=sk.get_node_or_null(name)
			if old:old.visible=false
	for cut:String in layers:
		if cut==order.get("cut",""):continue
		var id:String=layers[cut]
		_layer(sk,PIECE.design(id),id)
	if not order.is_empty():_layer(sk,order,"",image)
