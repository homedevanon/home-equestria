extends RefCounted
## A representative material and actual vertex stream per draw layout.
## The loading cover owns this temporary grid. No rooms, catalog editions,
## inventory slots, live physics bodies or player controls are created.
const BOOK:=preload("res://world/books/book_item.gd")
const PANE:=preload("res://world/cantertown/shop_glass.gdshader")
# First visits otherwise compile these four shader programs during the
# first few frames of a town crossing. Hold just the shader resources.
const LEADLIGHT:=preload("res://world/cantertown/leadlight.gdshader")
const DRESS:=preload("res://world/cantertown/venue_dress.gdshader")
const GLASS:=preload("res://world/cantertown/venue_glass.gdshader")
const LAUREL:=preload("res://world/cantertown/laurel.gdshader")
const INDOOR:=preload("res://world/cantertown/room_light.gd")


static func samples()->Array[GeometryInstance3D]:
	var out:Array[GeometryInstance3D]=[]
	if DisplayServer.get_name()=="headless":return out
	# All the near civic meshes share the same packed colour stream.
	var stone:=load("res://world/cantertown/civic/pavilion_silhouette.res") as Mesh
	if stone:
		var swatches:Array[ShaderMaterial]=[INDOOR.paint()]
		for shader:Shader in [PANE,LEADLIGHT,DRESS,GLASS,LAUREL]:
			var sample:=ShaderMaterial.new()
			sample.shader=shader
			swatches.append(sample)
		for material in swatches:
			var object:=MeshInstance3D.new()
			object.mesh=stone
			object.material_override=material
			if material.shader in [PANE,LEADLIGHT,GLASS]:
				object.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			out.append(object)
	var roll:=BOOK.PAPYRUS._material()
	roll.set_shader_parameter("furled",true)
	for item:Array in [[BOOK.BINDING.get_item_mesh(0),BOOK.JACKETS._sheet(Vector2i(4,4),1)],[BOOK.PAPYRUS.MESHES.get_item_mesh(3),roll]]:
		var stock:=MultiMesh.new()
		stock.transform_format=MultiMesh.TRANSFORM_3D
		stock.use_custom_data=true
		stock.mesh=item[0]
		stock.instance_count=1
		stock.set_instance_transform(0,Transform3D.IDENTITY)
		stock.set_instance_custom_data(0,Color(0.,0.,0.,1.))
		var slot:=MultiMeshInstance3D.new()
		slot.multimesh=stock
		slot.material_override=item[1]
		slot.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.append(slot)
		# A held copy or an individual outline is a single-instance draw.
		var copy:=MeshInstance3D.new()
		copy.mesh=item[0]
		copy.material_override=item[1]
		copy.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.append(copy)
	return out

## The first visible spine also needs the 2D print pipeline. Warm a
## single anonymous jacket once, with no book id, title lookup or readback.
static func prime_press(rig:Node3D)->void:
	var box:=SubViewport.new()
	box.name="CoverSample"
	box.disable_3d=true
	box.size=BOOK.JACKETS.SHELF_SIZE
	box.render_target_update_mode=SubViewport.UPDATE_ONCE
	var sample:=BOOK.JACKETS.COVER.new()
	sample.meta={"title":"Library"}
	sample.scale=Vector2(box.size)/1024.
	sample.color=Color("382c63")
	box.add_child(sample)
	rig.add_child(box)
