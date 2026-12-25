extends RefCounted
## What shines blue in Cloudsdale while he looks at it or reaches for it. The art draws its benches in rows, and door handles,
## lamps and the benches of a hall as part of one big mesh, so the game's outline (world/ui/interact_outline.gd) found nothing
## to go round. A twin of the piece alone lies in the same place. It is drawn only while the outline is on it, as the books of
## a full shelf are (batched_hidden).
const BOOK:="res://world/cloudsdale/glow.res"
static var _clear:ShaderMaterial
static var _pieces:Dictionary={}

## "seats": id -> [mesh, pose in the seat's own frame], "handles": name of the leaf's mesh owner -> mesh in the leaf's frame.
## Written by tools/cloudsdale/bake_glow.gd.
static func piece(kind:String,id:String)->Variant:
	if _pieces.is_empty() and ResourceLoader.exists(BOOK):
		var book:Resource=load(BOOK)
		for part:String in ["seats","handles"]:_pieces[part]=book.get_meta(part,{})
	return (_pieces.get(kind,{}) as Dictionary).get(id)

static func twin(mesh:Mesh,pose:=Transform3D.IDENTITY)->MeshInstance3D:
	if _clear==null:
		var code:=Shader.new()
		code.code="shader_type spatial;render_mode unshaded,shadows_disabled,depth_draw_never;void fragment(){discard;}"
		_clear=ShaderMaterial.new()
		_clear.shader=code
	var out:=MeshInstance3D.new()
	out.name="Glow"
	out.mesh=mesh
	out.transform=pose
	out.material_override=_clear
	out.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	out.visible=false
	out.set_meta(&"batched_hidden",true)
	return out

## Round shading, so that the outline has no gaps at the edges.
static func solid(faces:PackedVector3Array)->ArrayMesh:
	var tool_:=SurfaceTool.new()
	tool_.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool_.set_smooth_group(0)
	for p:Vector3 in faces:tool_.add_vertex(p)
	tool_.index()
	tool_.generate_normals()
	return tool_.commit()
