extends RefCounted
## Painted rooms of the show look (v0.5.1): one mesh per room, made in Blender, in the frame of its building.
const DIR := "res://world/buildings/show_rooms/"

## Adds a piece. No shadow of its own; it goes away beyond `far` metres.
static func piece(parent: Node3D, art: String, at := Vector3.ZERO, yaw := 0.0, far := 45.0, label := "") -> MeshInstance3D:
	var view := MeshInstance3D.new()
	view.name = label if label != "" else art.to_pascal_case()
	view.mesh = load(DIR + art + ".res")
	view.transform = Transform3D(Basis(Vector3.UP, yaw), at)
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	view.visibility_range_end = far
	parent.add_child(view)
	return view

## A plain block that stops bodies. `at` is its middle.
static func block(parent: Node3D, at: Vector3, size: Vector3, yaw := 0.0, label := "RoomBlock") -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = label
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.transform = Transform3D(Basis(Vector3.UP, yaw), at)
	parent.add_child(body)
	return body

const GRADE := preload("res://world/buildings/show_rooms/room_grade.gdshader")
static var _graded: Dictionary = {}

## Puts the show's light colours on every textured or plain part below `root`. Glass and lit parts stay.
## `rules` maps a material name to the shader's switches (panels, meadow, stone, rug, soft, gentle); "*" is for
## every other name.
static func grade(root: Node, rules := {}) -> void:
	var views := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D: views.append(root)
	for view: MeshInstance3D in views:
		if view.mesh == null: continue
		for s: int in view.mesh.get_surface_count():
			var old := view.get_active_material(s) as BaseMaterial3D
			if old == null or old.emission_enabled or old.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA: continue
			var rule: Dictionary = rules.get(old.resource_name, rules.get("*", {}))
			var painted := 0.0
			if old.vertex_color_use_as_albedo: painted = 1.0 if old.vertex_color_is_srgb else 2.0
			var key := "%s|%s|%s|%s|%s|%s" % [old.transparency, old.albedo_texture, old.albedo_color, old.uv1_scale, painted, rule]
			if not _graded.has(key):
				var paint := ShaderMaterial.new()
				paint.shader = GRADE
				if old.albedo_texture != null: paint.set_shader_parameter("art", old.albedo_texture)
				paint.set_shader_parameter("tint", old.albedo_color)
				paint.set_shader_parameter("uv_scale", old.uv1_scale)
				paint.set_shader_parameter("painted", painted)
				if old.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED: paint.set_shader_parameter("cutout", 0.4)
				for switch: String in rule: paint.set_shader_parameter(switch, rule[switch])
				_graded[key] = paint
			view.set_surface_override_material(s, _graded[key])

## The same light colours for one household model (`name` as in world/props/household) that wears the dye shader.
static func grade_prop(root: Node, name: String) -> void:
	for view: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if view.mesh == null: continue
		for s: int in view.mesh.get_surface_count():
			var old := view.get_active_material(s) as ShaderMaterial
			if old == null: continue
			var art := old.get_shader_parameter("albedo_tex") as Texture2D
			if art == null or not art.resource_path.contains(name): continue
			if not _graded.has(art):
				var paint := ShaderMaterial.new()
				paint.shader = GRADE
				paint.set_shader_parameter("art", art)
				paint.set_shader_parameter("soft", 1.0)
				_graded[art] = paint
			view.set_surface_override_material(s, _graded[art])

## Slots of the cottage paint that are structural timber: beam, end grain, frame. They keep their dark stain.
const TIMBER := [4, 6, 28]
static var _repainted: Dictionary = {}

## The cottage paint (paint.gdshader) with every pigment lifted to the show's clear colours, for one room only.
static func repaint(view: MeshInstance3D) -> void:
	if view.mesh == null: return
	for s: int in view.mesh.get_surface_count():
		var old := view.get_active_material(s) as ShaderMaterial
		if old == null or old.get_shader_parameter("pigments") == null: continue
		if not _repainted.has(old):
			var paint := old.duplicate() as ShaderMaterial
			var inks: Array = Array(paint.get_shader_parameter("pigments"))
			for i: int in inks.size():
				if i in TIMBER: continue
				var v: Variant = inks[i]
				var c: Color = v if v is Color else Color((v as Vector4).x, (v as Vector4).y, (v as Vector4).z, (v as Vector4).w)
				var bright := cheer(c.linear_to_srgb()).srgb_to_linear()
				bright.a = c.a
				inks[i] = bright if v is Color else Vector4(bright.r, bright.g, bright.b, c.a)
			paint.set_shader_parameter("pigments", inks)
			_repainted[old] = paint
		view.set_surface_override_material(s, _repainted[old])

## Dark or brown inks become full, light ones of the same family. sRGB in and out.
static func cheer(c: Color) -> Color:
	var high := c.v
	var out := Color.from_hsv(c.h, minf(c.s * 0.92, 0.74), 0.66 + 0.34 * smoothstep(0.1, 0.85, high))
	var degrees := c.h * 360.0
	if c.s < 0.14: return Color(0.72, 0.69, 0.82).lerp(Color(0.99, 0.975, 1.0), smoothstep(0.12, 0.75, high))
	if degrees > 12.0 and degrees < 46.0 and c.s > 0.28:
		if high > 0.8 and degrees > 36.0 and c.s < 0.55: return Color(1.0, 0.955, 0.835)   # plaster stays cream
		return Color(0.79, 0.485, 0.31).lerp(Color(0.955, 0.715, 0.435), smoothstep(0.16, 0.85, high))
	if degrees < 12.0 or degrees > 340.0: out.v = maxf(out.v, 0.84)
	return out
