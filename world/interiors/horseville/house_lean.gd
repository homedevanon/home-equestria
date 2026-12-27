extends RefCounted
## Interpolate the two mirrored timber profiles authored by cant.py. Every
## crossing triangle is already cut at the breaks. All offsets use house
## metres including the floor datum, before the plot transform.
const GLASS := preload("res://world/interiors/horseville/casement_glass.gdshader")
var cuts: Vector4
var factor: float

func _init(plan: Dictionary, place: String) -> void:
	var seed := ("gable:"+place).sha256_buffer()
	factor = lerpf(.46,1.,seed.decode_u32(1)/4294967295.) * (-1. if seed[0]&1 else 1.)
	var lower: Array = plan.cant[0]
	var upper: Array = plan.cant[1] if plan.cant.size()>1 else [lower[0],0.]
	cuts = Vector4(lower[0],upper[0],(factor-1.)*float(lower[1]),(factor-1.)*float(upper[1]))

func offset(y: float) -> float:
	return cuts.z*maxf(0.,y-cuts.x) + cuts.w*maxf(0.,y-cuts.y)

func slope(y: float) -> float:
	return (cuts.z if y>cuts.x else 0.) + (cuts.w if y>cuts.y else 0.)

static func _array(point: Vector3) -> Array:
	return [point.x,point.y,point.z]

static func _vec(p: Array) -> Vector3:
	return Vector3(p[0],p[1],p[2])

func _move(p: Vector3) -> Vector3:
	p.x += offset(p.y)
	return p

func _hull(node: CollisionShape3D) -> void:
	# Never edit the other houses' shared resource. Only the roof, walls
	# and (when they reach the cut) loft rails and upper treads move.
	var original := node.shape as ConcavePolygonShape3D
	var points := original.get_faces()
	var changed := false
	for i in points.size():
		var p := points[i]
		if p.y<=cuts.x: continue
		changed = true
		p.x += cuts.z*(p.y-cuts.x) + cuts.w*maxf(0.,p.y-cuts.y)
		points[i] = p
	if not changed: return
	var fitted := ConcavePolygonShape3D.new()
	fitted.backface_collision = original.backface_collision
	fitted.set_faces(points)
	node.shape = fitted

func _fit_pane(row: Dictionary, latch: StaticBody3D) -> AABB:
	var c := _vec(row.c)
	var u := _vec(row.u)
	var v := _vec(row.v)
	var n := _vec(row.n)
	if c.y>cuts.x:
		# A window occupies one unbroken band. Its entire motion stays
		# rigid about the inclined pin after the closed leaf has been fitted.
		var tangent := slope(c.y)
		v.x += tangent*v.y
		c = _move(c)
		n = u.cross(v).normalized()
		row.c = _array(c)
		row.v = _array(v)
		row.n = _array(n)
		for side: String in ["inside","outside"]:
			var p := _move(_vec(row[side]))
			row[side] = _array(p)
			latch.get_node(side.capitalize()+"PullCollision").position = p
		for spec: Dictionary in row.leaves:
			var leaf: AnimatableBody3D = latch.get_node(spec.key.trim_prefix(row.key))
			leaf.position = _move(leaf.position)
			leaf.axis = v.normalized()
			spec.hinge = _array(leaf.position)
			var holder := leaf.get_node("Solid") as CollisionShape3D
			var pane := holder.shape.duplicate() as ConvexPolygonShape3D
			var points := pane.points
			for i in points.size(): points[i].x += points[i].y*tangent
			pane.points = points
			holder.shape = pane
	var span := u.abs()+v.abs()+n.abs()*.025
	return AABB(c-span,2.*span)

func _card(painted: Dictionary) -> Dictionary:
	var row := painted.duplicate()
	var c := _vec(row.c)
	if c.y>cuts.x:
		var v := _vec(row.v)
		v.x += slope(c.y)*v.y
		row.c = _array(_move(c))
		row.v = _array(v)
		row.n = _array(_vec(row.u).cross(v).normalized())
	return row

func install(house: Node3D, lining: Node3D, template: Dictionary, inside: ShaderMaterial, outer: ShaderMaterial) -> Dictionary:
	var plan := template.duplicate()
	plan.panes = template.panes.duplicate(true)
	house.set_meta(&"gable_multiplier",factor)
	inside.set_shader_parameter(&"house_lean",cuts)
	outer.set_shader_parameter(&"house_lean",cuts)
	for key: String in ["Structure/Physics_Walls","Structure/Physics_Roof"]:
		_hull(house.get_node(key))
	if plan.has("loft") and float(plan.floor_y)+float(plan.loft.height)+1.1>cuts.x:
		for key: String in ["Physics_Stairs/Joinery","Physics_Loft/Joinery"]:
			_hull(lining.get_node(key))
		plan.loft = template.loft.duplicate()
		plan.loft.lean_delta = cuts.z
	var bank := house.get_node("Casements")
	var lens := ShaderMaterial.new()
	lens.shader = GLASS
	lens.set_shader_parameter(&"house_lean",cuts)
	bank.get_node("MergedGlass").material_override = lens
	var boxes: Array[AABB] = []
	for row: Dictionary in plan.panes:
		boxes.append(_fit_pane(row,bank.get_node(row.key)))
	bank.set_meta(&"closed_boxes",boxes)
	# The lamp cards reuse these same axes at plot scale.
	# The painted windows of the upper floor have a card and no leaf. They follow the panes in the same order as window_panes.json.
	var cards: Array = plan.panes.duplicate()
	for row: Dictionary in template.get("blind",[]): cards.append(_card(row))
	house.set_meta(&"cottage_panes",cards)
	return plan
