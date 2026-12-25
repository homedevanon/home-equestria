extends RefCounted
## The supplied Expressions geometry re-fitted in Blender to the playable
## rig. Swaps mesh resources in place. Joints, driver, calibration, gesture
## targets and occupied hands belong to the existing avatar.
const MODEL := "appearance/anon_body"
const SYMBOL := "appearance/anon_expression"
const ROOT := "res://world/characters/anon/expressions/"
const ATLAS := ROOT + "runtime/atlas_01.res"
const CEL := preload("res://addons/cel-shader/cel-shader-base.gdshader")
const MARKED := preload("res://world/customization/anon_marked_outline.gdshader")
const TONE := preload("res://world/customization/anon_expressions_clothing.gdshader")
const GREEN := Color("45971c")
const EDGE := preload("res://addons/cel-shader/outline-tinted.gdshader")
const REPLACE := {
	"head_smd":"Expression", "torso0_smd":"Tailoring",
	"Trousers":"Legwear", "feet0_smd":"Footwear"
}
const ADD := {"GreenHands":"Hands","NeckAndWrists":"Seams"}
const DRAW := ["torso0_smd","Trousers","feet0_smd"]
const POSES := ["skeptical","angry","sad","surprised","none"]
const GLYPHS := ["Skeptical","Angry","Sad","Surprised","NoPictureAvailable"]
const UNDER := ["BodyFeet","BodyLegs","BodyTorso"]
const FLAG := &"fitted_expressions"
const PROFILE := &"anon_dresser"

var original := {}
var active := false
var face: MeshInstance3D
var linked := false
var _shown := ""
var _shoe: Mesh
var _socks: ShaderMaterial
var _skin: ShaderMaterial
# Keep the source material through the initial render synchronisation.
# All three tailored surfaces can receive their new wardrobe overrides
# in the very same frame that the skeleton was fitted.
var _cloth: ShaderMaterial
var _bare: ShaderMaterial
var _seam: ShaderMaterial


static func uses_fit(actor: Node) -> bool:
	return is_instance_valid(actor) and actor.get_meta(FLAG,false) == true


## The other body, at once and kept (Settings → Appearance and both wardrobe pages).
static func flip(prefs: Node) -> void:
	prefs.set_value(MODEL,"classic" if prefs.get_value(MODEL)=="expressions" else "expressions")


static func title(prefs: Node) -> String:
	return "New Anon" if prefs.get_value(MODEL)=="expressions" else "Old Anon"


static func _paint(texture: Texture2D, shade: Color, width: float, fade := false, marked := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader=TONE if marked else CEL
	m.set_shader_parameter("color",shade)
	if texture!=null:m.set_shader_parameter("base_texture",texture)
	m.set_shader_parameter("specular",Color(.2,.2,.2,.1))
	m.set_shader_parameter("fresnel",Color(.12,.12,.12,.08))
	if width>0.:
		var outline:=ShaderMaterial.new()
		outline.shader=MARKED if marked else EDGE
		outline.set_shader_parameter("outline_width",width)
		outline.set_shader_parameter("outline_color",Color(.06,.075,.06))
		if not marked:outline.set_shader_parameter("width_from_vertex_alpha",fade)
		m.next_pass=outline
	return m


func select(actor: Node3D, sk: Skeleton3D, settings: Node) -> void:
	if not sk or not settings or not sk.has_node("BodyTorso"):return
	var chosen: bool=settings.get_value(MODEL)=="expressions"
	if active==chosen:
		if active: set_pose(str(settings.get_value(SYMBOL)))
		return
	var bare: Material=sk.get_node("BodyTorso").get_surface_override_material(0)
	if chosen:
		if not _fit(sk):return
	else:
		for key:String in original:
			var part:MeshInstance3D=sk.get_node(key)
			part.mesh=original[key][0]
			part.set_surface_override_material(0,original[key][1])
		for key:String in ADD:
			var part:=sk.get_node_or_null(key)
			if part:
				sk.remove_child(part)
				part.queue_free()
		face=null
		linked=false
		_shown=""
		active=chosen
	actor.set_meta(FLAG,active)
	_carry_skin(sk,bare,sk.get_node("BodyTorso").get_surface_override_material(0))
	var hide:=sk.get_node_or_null("HeadHide")
	if hide and hide.has_method("refresh_shadow"):hide.refresh_shadow()
	if active:set_pose(str(settings.get_value(SYMBOL)))
	var weak:WeakRef=actor.get_meta(PROFILE) if actor.has_meta(PROFILE) else null
	var profile:RefCounted=weak.get_ref() if weak else null
	if profile!=null:
		profile.attach(actor)
		# Clothes mods hide the stock pieces themselves: this is where they do it again.
		profile.changed.emit()
	elif actor.is_node_ready() and actor.has_method("refresh_forearm_clearance"):
		actor.refresh_forearm_clearance()


## Clothes mods cut bare arms and legs out of BodyTorso and hang them beside it. They keep the
## colour of the body they were cut from, so they change skin together with it.
static func _carry_skin(sk:Skeleton3D,from:Material,to:Material)->void:
	if from==null or from==to:return
	for part:Node in sk.get_children():
		if part is not MeshInstance3D or part.mesh==null:continue
		for surface:int in part.mesh.get_surface_count():
			if part.get_surface_override_material(surface)==from:part.set_surface_override_material(surface,to)


func _fit(sk:Skeleton3D)->bool:
	var pieces:={}
	for key:String in REPLACE.keys()+ADD.keys()+UNDER:
		if not ADD.has(key):
			var part:=sk.get_node_or_null(key) as MeshInstance3D
			if not part or not part.mesh or part.mesh.get_surface_count()!=1:return false
	for file:String in REPLACE.values()+ADD.values()+["Socks"]:
		var path:=ROOT+"fitted/"+file+".res"
		if not ResourceLoader.exists(path):return false
		var mesh:=load(path) as ArrayMesh
		if mesh==null or mesh.get_surface_count()!=1:return false
		pieces[file]=mesh
	if pieces.Expression.get_blend_shape_count()!=20:return false
	for key:String in REPLACE.keys()+UNDER:
		var part:MeshInstance3D=sk.get_node(key)
		if not original.has(key):
			original[key]=[part.mesh,part.get_surface_override_material(0)]
	if _cloth==null:
		var atlas:Texture2D=load(ATLAS)
		_cloth=_paint(atlas,Color.WHITE,.0023)
		_bare=_paint(atlas,Color.WHITE,.0016,false,true)
		_seam=_paint(null,GREEN,0.)
		_bare.set_shader_parameter("skin_tone",GREEN)
		_skin=_paint(null,GREEN,.002,true)
		_socks=_paint(null,Color("27293a"),.0)
		_shoe=pieces.Socks
	face=sk.get_node("head_smd")
	for key:String in REPLACE:
		var part:MeshInstance3D=sk.get_node(key)
		part.mesh=pieces[REPLACE[key]]
		part.set_surface_override_material(0,_bare if part==face else _cloth)
	for key:String in ADD:
		var part:=MeshInstance3D.new()
		part.name=key
		part.mesh=pieces[ADD[key]]
		part.skin=face.skin
		part.cast_shadow=face.cast_shadow
		part.layers=face.layers
		sk.add_child(part)
		part.skeleton=part.get_path_to(sk)
		part.set_surface_override_material(0,_bare if key=="GreenHands" else _seam)
	for key:String in UNDER:sk.get_node(key).set_surface_override_material(0,_skin)
	active=true
	finish(sk)
	return true


func finish(sk:Skeleton3D)->void:
	if not active:return
	sk.get_node("NeckAndWrists").visible=sk.get_node("BodyTorso").visible
	var feet:MeshInstance3D=sk.get_node("BodyFeet")
	var shoes:bool=sk.get_node("feet0_smd").visible
	feet.mesh=_shoe if shoes else original.BodyFeet[0]
	feet.set_surface_override_material(0,_socks if shoes else _skin)


func set_pose(key:String)->void:
	linked=active and key=="hands"
	show_glyph("neutral" if linked else key)


func show_glyph(key:String)->void:
	if face==null or key==_shown:return
	_shown=key
	for i:int in GLYPHS.size():
		var index:=face.find_blend_shape_by_name(GLYPHS[i])
		if index>=0:face.set_blend_shape_value(index,1. if key==POSES[i] else 0.)


func gesture(grips:Dictionary,triggers:Dictionary)->void:
	# Deliberate opt-in. Running and tapping controls never silently
	# change the face in the default mode.
	for side:String in ["right","left"]:
		if float(grips.get(side,.0))>.7:
			show_glyph("angry" if float(triggers.get(side,.0))>.7 else "skeptical")
			return
	show_glyph("neutral")
