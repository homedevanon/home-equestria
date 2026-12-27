extends RefCounted
## Resolve painted bars along with the illuminated pane once they are
## narrower than a pixel. The lighting atlas never changes the source
## mesh, the shape of a sash or its collision. A different layout falls
## back to its own paint. No vertex buffers are read during play.
const ATLAS := preload("res://world/look/glazing/coverage.res")
const SHAPE := preload("res://world/performance/town_lod_source.gd")
static var _surfaces: Dictionary = ATLAS.get_meta(&"surfaces", {})

static func paint(mesh: Mesh, base: ShaderMaterial) -> ShaderMaterial:
	if base == null or base.shader == null or not mesh is ArrayMesh: return base
	var row: Array = _surfaces.get(mesh.resource_path, [])
	if row.is_empty() or row[1] != SHAPE.shape(mesh): return base
	# A mod may have replaced the paint while retaining the same mesh.
	if not ("leadwork.gdshaderinc" in base.shader.code or "house_surface.gdshaderinc" in base.shader.code):
		return base
	var filtered := base.duplicate() as ShaderMaterial
	filtered.set_shader_parameter(&"leadwork", ATLAS)
	filtered.set_shader_parameter(&"leadwork_start", row[0])
	return filtered

static func bind(view: MeshInstance3D) -> void:
	var source := view.mesh
	if view.get_meta(&"leadwork_source", -1) == (source.get_instance_id() if source != null else -1): return
	if view.has_meta(&"leadwork_source"):
		if view.has_meta(&"leadwork_finish") and view.get_surface_override_material_count() > 0 and view.get_surface_override_material(0) == view.get_meta(&"leadwork_finish"):
			view.set_surface_override_material(0,null)
		view.remove_meta(&"leadwork_source")
		view.remove_meta(&"leadwork_finish")
	if source == null or not _surfaces.has(source.resource_path) or source.get_surface_count() < 1: return
	if view.get_surface_override_material(0) != null: return
	var base := source.surface_get_material(0) as ShaderMaterial
	var filtered := paint(source,base)
	if filtered == base: return
	view.set_surface_override_material(0,filtered)
	view.set_meta(&"leadwork_source",source.get_instance_id())
	view.set_meta(&"leadwork_finish",filtered)
