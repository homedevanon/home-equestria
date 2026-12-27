extends RefCounted
## Immutable kit pieces used by SurfaceTool. The renderer otherwise reads
## each stream back for each copy. Cache the original decoded arrays and
## leave all transforms, index offsets, format rules and commits to Godot.
## No cached object is assigned to a visual, collider or serialized resource.
const TRY:=preload("res://world/perf/try_switch.gd")
const LIMIT:=32*1024*1024
const PIECES:=384
static var supported := OS.has_feature("linux") and OS.has_feature("x86_64") and not OS.has_feature("double") \
		and (int(Engine.get_version_info().hex) >> 8) == 0x0405 and DisplayServer.get_name() != "headless" \
		and RenderingServer.get_current_rendering_method() == "forward_plus"
static var _enabled := supported and not TRY.off("draw_sources")
static var _stored:={}
static var _bytes:=0

class Surface extends Mesh:
	var original:WeakRef
	var data:Array
	var cost:int
	var flags:int
	var bounds:AABB

	func forget()->void:
		data=[]

	func _get_surface_count()->int:return 1
	func _surface_get_primitive_type(_surface:int)->int:return Mesh.PRIMITIVE_TRIANGLES
	func _surface_get_arrays(_surface:int)->Array:return data
	func _surface_get_array_len(_surface:int)->int:return data[Mesh.ARRAY_VERTEX].size() if not data.is_empty() else 0
	func _surface_get_array_index_len(_surface:int)->int:
		return data[Mesh.ARRAY_INDEX].size() if not data.is_empty() and data[Mesh.ARRAY_INDEX]!=null else 0
	func _surface_get_format(_surface:int)->int:return flags
	func _surface_get_material(_surface:int)->Material:return null
	func _surface_set_material(_surface:int,_material:Material)->void:pass
	func _surface_get_lods(_surface:int)->Dictionary:return {}
	func _surface_get_blend_shape_arrays(_surface:int)->Array[Array]:return []
	func _get_blend_shape_count()->int:return 0
	func _get_blend_shape_name(_index:int)->StringName:return &""
	func _set_blend_shape_name(_index:int,_name:StringName)->void:pass
	func _get_aabb()->AABB:return bounds

static func array_bytes(arrays:Array)->int:
	var n:=0
	for part:Variant in arrays:
		match typeof(part):
			TYPE_NIL:continue
			TYPE_PACKED_BYTE_ARRAY:n+=part.size()
			TYPE_PACKED_INT32_ARRAY,TYPE_PACKED_FLOAT32_ARRAY:n+=part.size()*4
			TYPE_PACKED_INT64_ARRAY,TYPE_PACKED_FLOAT64_ARRAY,TYPE_PACKED_VECTOR2_ARRAY:n+=part.size()*8
			TYPE_PACKED_VECTOR3_ARRAY:n+=part.size()*12
			TYPE_PACKED_VECTOR4_ARRAY,TYPE_PACKED_COLOR_ARRAY:n+=part.size()*16
			_:return 0
	return n

static func _remove(id:int)->void:
	var item:Surface=_stored[id]
	var source:=item.original.get_ref() as ArrayMesh
	if source!=null and source.changed.is_connected(item.forget):
		source.changed.disconnect(item.forget)
	_bytes-=item.cost
	_stored.erase(id)

## Kit meshes may outlive the world. Disconnect their callbacks while
## the old surfaces still exist and release the decoded arrays.
static func clear()->void:
	for id:int in _stored.keys():_remove(id)

static func _read(mesh:ArrayMesh)->Mesh:
	if mesh.get_script()!=null or not mesh.resource_path.begins_with("res://world/"): return mesh
	var id:=mesh.get_instance_id()
	var item:Surface=_stored.get(id)
	if item!=null:
		if item.original.get_ref()==mesh and not item.data.is_empty():return item
		_remove(id)
	if mesh.get_surface_count()!=1 or mesh.surface_get_primitive_type(0)!=Mesh.PRIMITIVE_TRIANGLES or mesh.get_blend_shape_count()!=0:return mesh
	if mesh.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE: return mesh
	var data:=mesh.surface_get_arrays(0)
	if data.size()!=Mesh.ARRAY_MAX or not data[Mesh.ARRAY_VERTEX] is PackedVector3Array:return mesh
	item=Surface.new()
	item.original=weakref(mesh)
	item.data=data
	item.cost=array_bytes(data)
	item.flags=mesh.surface_get_format(0)
	item.bounds=mesh.get_aabb()
	if item.cost<=0 or item.cost>LIMIT:return item
	# Bounded FIFO. Drop expired owners before evicting a live piece.
	if _stored.size()>=PIECES or _bytes+item.cost>LIMIT:
		for old:int in _stored.keys():
			var view:Surface=_stored[old]
			if view.original.get_ref()==null or view.data.is_empty():_remove(old)
		for old:int in _stored.keys():
			if _stored.size()<PIECES and _bytes+item.cost<=LIMIT:break
			_remove(old)
	mesh.changed.connect(item.forget,CONNECT_ONE_SHOT)
	_stored[id]=item
	_bytes+=item.cost
	return item

static func append(tool:SurfaceTool,source:Mesh,placement:Transform3D)->void:
	tool.append_from(_read(source) if _enabled and source is ArrayMesh else source,0,placement)
