extends RefCounted
## Common enamel, lettering and bench fitting for the line. Solids and
## grabs use the same scene layers as household objects.
const FURNITURE := preload("res://world/household/surfaces.gd")
const SEAT := preload("res://world/life/seat.gd")
const NAMES := preload("res://world/names/names.gd")
const ENAMEL := preload("res://world/express/enamel.gdshader")
const TITLE := preload("res://world/ui/fonts/CelestiaMediumRedux.ttf")
const CLEAR := preload("res://world/books/fonts/AtkinsonHyperlegible-Bold.ttf")
const STORE := "res://world/express/kit/"
const WALL := 1
const REACH := FURNITURE.TOUCH
var spec: Dictionary
var parts: Dictionary
var surface: ShaderMaterial

func _init(id: String, lining := .0) -> void:
	var kit: Resource = load(STORE+id+".res")
	spec=kit.get_meta("spec")
	parts=kit.get_meta("parts")
	surface=ShaderMaterial.new()
	surface.shader=ENAMEL
	surface.set_shader_parameter("interior",lining)

func mount(parent: Node3D, key: String, end: float, shadow := true) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = key
	m.mesh = parts[key]
	m.material_override = surface
	m.visibility_range_end = end
	m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if not shadow: m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m

static func target(parent: Node3D, id: String, pivot: Vector3, size: Vector3, solid := false) -> StaticBody3D:
	var part := FURNITURE.body(parent,id,REACH|(WALL if solid else 0))
	part.set_meta("fixture_id",id)
	part.position=pivot
	FURNITURE.box(part,Vector3.ZERO,size)
	return part

static func label(parent: Node3D, text: String, point: Vector3, width: float, height: float,
		color: String, fancy := false, turn := .0) -> Label3D:
	var type := Label3D.new()
	type.font = TITLE if fancy else CLEAR
	type.font_size = 84 if fancy else 58
	type.outline_size = 0
	type.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	type.modulate=Color(color)
	type.shaded=false
	type.double_sided=false
	type.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	type.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	type.position=point
	type.rotation.y=turn
	type.visibility_range_end=46.
	type.set_meta("height",height)
	type.set_meta("width",width)
	parent.add_child(type)
	set_copy(type,text)
	return type

static func set_copy(type: Label3D, text: String) -> void:
	if type.text == text: return
	var size:=type.font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,type.font_size)
	type.pixel_size = minf(float(type.get_meta("height"))/type.font_size,
		float(type.get_meta("width"))/maxf(1.,size.x))
	type.text=text

## A lit bell promises that the next strike will finish the wait.
## Keep the original mesh and its materials intact, including the outline.
static func brass(post: bool) -> ShaderMaterial:
	var gleam := ShaderMaterial.new()
	gleam.shader = preload("res://world/express/ready_brass.gdshader")
	gleam.set_shader_parameter("post", post)
	return gleam

## Pointing temporarily owns material_overlay. Update the material to
## restore on focus loss without interrupting the ordinary blue outline.
static func light_bell(mesh: MeshInstance3D, gleam: ShaderMaterial, on: bool) -> void:
	if mesh.material_overlay == preload("res://world/ui/interact_outline.gd").material():
		if on and not mesh.has_meta("outline_previous"):
			mesh.set_meta("outline_previous", gleam)
		elif not on and mesh.has_meta("outline_previous") and mesh.get_meta("outline_previous") == gleam:
			mesh.remove_meta("outline_previous")
	elif on and mesh.material_overlay == null:
		mesh.material_overlay = gleam
	elif not on and mesh.material_overlay == gleam:
		mesh.material_overlay = null


static func station(upper: bool) -> String:
	return NAMES.display_name("cantertown","Cantertown") if upper else NAMES.display_name("horseville","Horseville")

static func bench(parent: Node3D, label0: String, at: Vector3, facing: float, high: float, width: float, depth: float, seats: int, allow_ponies: bool, back := true) -> Node3D:
	var slab := FURNITURE.body(parent,label0,WALL,Transform3D(Basis(Vector3.UP,facing),at))
	FURNITURE.box(slab,Vector3.UP*(high*.5),Vector3(width,high,depth))
	if back:
		var upper:=FURNITURE.body(slab,"SeatUpper")
		FURNITURE.box(upper,Vector3(0.,high+.249,depth*.5+.051),Vector3(width,.504,.102))
	for j in seats:
		var seat:=SEAT.new()
		seat.name="Place"+str(j)
		seat.depth=depth
		seat.for_ponies=allow_ponies
		seat.position=Vector3(width*((j+.5)/seats-.5)*.948,high,-.024)
		slab.add_child(seat)
	return slab
