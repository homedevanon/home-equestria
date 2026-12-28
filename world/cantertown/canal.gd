extends RefCounted
## Both detail meshes already have physical water. Only replace the surface
## of each horizontal pool or reach. The animated curtains use vertical UVs.
const SPRAY := preload("res://world/cantertown/flow.gdshader")
const UNDERSIDE := preload("res://world/cantertown/pool_underside.gdshader")
var river: ShaderMaterial = WorldWater.surface(false)
var pool: ShaderMaterial = WorldWater.surface(false)
var basin: ShaderMaterial = WorldWater.fountain()
var water: WorldWater

func _init() -> void:
	for material: ShaderMaterial in [river, pool]:
		WorldWater.canal_banks(material)
		var underside := ShaderMaterial.new(); underside.shader = UNDERSIDE
		material.next_pass = underside
	river.set_shader_parameter("flow_enabled", 2.0)
	river.set_shader_parameter("flow_speed", 1.0)


func bind(host: WorldWater) -> void:
	if water == host: return
	if is_instance_valid(water):
		water.water_materials.erase(river)
		water.water_materials.erase(pool)
		water.water_materials.erase(basin)
	water = host
	if is_instance_valid(water):
		water.bind_surface(river)
		water.bind_surface(pool)
		water.bind_surface(basin)


func apply(scene: Node3D) -> void:
	for child in scene.get_children():
		var piece := child as MeshInstance3D
		if not piece or not piece.mesh: continue
		if String(piece.name).get_slice("_", 0) not in ["Canal", "Streams", "FountainJets"]: continue
		for i in piece.mesh.get_surface_count():
			var old := piece.mesh.surface_get_material(i) as ShaderMaterial
			if not old or old.shader != SPRAY: continue
			if old.get_shader_parameter("curtain") or old.get_shader_parameter("foam"): continue
			var look := river if old.get_shader_parameter("directional") else pool
			if String(piece.name).begins_with("FountainJets"): look = basin
			piece.set_surface_override_material(i, look)
