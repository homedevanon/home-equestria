extends RefCounted
## Show look (v0.5.1): the drawn pier over the bodies of world/minigames/fishing/fishing_dock.gd.
## The dock keeps its colliders, rods, bucket and spots; only its plain boxes give way.
const PIER := "res://world/look/kit/pier_leaf_%s.res"
const RANGE := 260.0

static func dress(dock: Node3D) -> void:
	if not ResourceLoader.exists(PIER % "pier"): return
	var ramp: Node3D
	for part: Node in dock.get_children():
		if part is Label3D:
			var words := part as Label3D
			words.position.z = 3.158
			words.pixel_size = 0.0026
			words.modulate = Color("6b4fc0")
			continue
		if part == dock.get("bucket") or part in (dock.get("rods") as Array): continue
		if String(part.name).begins_with("Bank ramp"): ramp = part as Node3D
		for view: Node in part.get_children():
			if view is MeshInstance3D and (view as MeshInstance3D).mesh is BoxMesh: view.free()
	_piece(dock, "pier")
	var lamps := _piece(dock, "lamps")
	var light := (lamps.mesh.surface_get_material(0) as ShaderMaterial).duplicate() as ShaderMaterial
	light.set_shader_parameter("glow", 1.0)
	lamps.material_override = light
	lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ramp == null: return
	# The ramp follows the bank: its body knows how long it had to be. The model is 2 m long, its top at 0.
	for body: Node in ramp.get_children():
		if body is CollisionShape3D and (body as CollisionShape3D).shape is BoxShape3D:
			var size := ((body as CollisionShape3D).shape as BoxShape3D).size
			var view := _piece(ramp, "ramp")
			view.position.y = size.y * 0.5
			view.scale.z = size.z * 0.5

static func _piece(parent: Node3D, label: String) -> MeshInstance3D:
	var view := MeshInstance3D.new()
	view.name = "Show" + label.capitalize()
	view.mesh = load(PIER % label)
	view.visibility_range_end = RANGE
	parent.add_child(view)
	return view
