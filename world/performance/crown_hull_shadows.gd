extends Node3D
## Crown shadow hulls (2026-12-13). In summer each town tree crown casts its sun shadow from a few
## solid low-polygon lobes in place of the alpha-cut leaf cards in MergedTreeShadows (the render
## budget's tree casters). Each lobe wraps the outer edge of the leaf cards, and the shadow pass
## moves it away from the light, so the sunny first leaf layer stays lit.
## The proxy casts a similar silhouette with lighter shading inside the crown.
## Other seasons keep the leaf cards, because leaves fall or bloom there.
## One launch without it: --try=no_crown_hulls (world/perf/try_switch.gd).

const TRY := preload("res://world/perf/try_switch.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const BRANCHES := preload("res://world/foliage/boughs/seasonal_wood.gd")
const LEAVES := "res://world/terrain/kits/grassy_fields/leaves.gdshader"
const CARD_DEPTH := "res://world/performance/crown_shadow.gdshader"
const CELL := 64.0
## Share of a card's half size added to the reach, so the hull covers the leaf envelope.
const GROW_CARDS := 0.7
## Card half sizes the caster is moved away from the light in the shadow pass.
const PUSH_CARDS := 2.0
const LOBES := 4
const LOBE_ROUNDS := 8
const LOBE_MIN_POINTS := 4
const RINGS := 5
const SEGMENTS := 8
const MAX_POINTS := 600
## Season and caster check interval.
const CHECK_S := 1.0
## The build yields after this much work in one frame.
const SLICE_US := 1500
const HULL_SHADER := """shader_type spatial;
render_mode unshaded, cull_back;
// Shadow passes look along the light. Move the caster away from the light by UV.x metres:
// its shadow on everything behind it stays in place, and the first leaf layer stays lit.
void vertex() {
	vec3 away = normalize(inverse(mat3(MODEL_MATRIX)) * (mat3(INV_VIEW_MATRIX) * vec3(0.0, 0.0, -1.0)));
	VERTEX += away * UV.x;
}
"""

var statistics := {}
var _town: Node3D
## The render budget's caster holder these hulls were built for, and its child count then.
var _holder: Node3D
var _holder_children := 0
var _hulls: Array[MeshInstance3D] = []
var _cards: Array[MeshInstance3D] = []
var _using_hulls := false
var _check_timer := Timer.new()
var _building := false
var _failed := false

## Called once per town, after the render budget is set up (world/game_town_adapters.gd).
static func attach(town: Node3D) -> void:
	if is_instance_valid(town): BRANCHES.town(town)
	if town == null or town.has_node("CrownHullShadows") or TRY.off("crown_hulls"): return
	if "--reference-town-shadows" in OS.get_cmdline_user_args(): return
	var node: Node3D = (load("res://world/performance/crown_hull_shadows.gd") as GDScript).new()
	node.name = "CrownHullShadows"
	node.set("_town", town)
	town.add_child(node)

func _ready() -> void:
	_check_timer.wait_time = CHECK_S
	_check_timer.autostart = true
	_check_timer.timeout.connect(refresh)
	add_child(_check_timer)

func refresh() -> void:
	if _building or _failed or not is_instance_valid(_town): return
	if _holder != null and (not is_instance_valid(_holder) or _holder.get_child_count() != _holder_children):
		teardown()  # the render budget rebuilt its tree casters
	# Do not cluster leaves or allocate meshes on shadowless presets. A
	# live change of tier or season can still enable this later in the visit.
	if not _eligible():
		if _using_hulls: _show(false)
		return
	if _holder == null:
		var holder := _town.get_node_or_null("MergedTreeShadows") as Node3D
		# The render budget shows the holder once every tree caster is in it.
		if holder != null and holder.visible: _build(holder)
		return
	if not _using_hulls: _show(true)

func _fail(why: String) -> void:
	for hull in _hulls:
		if is_instance_valid(hull): hull.queue_free()
	_hulls.clear()
	_cards.clear()
	_building = false
	_failed = true
	_check_timer.stop()
	statistics = {"error": why}
	print("[crown hulls] off, leaf cards stay: ", why)

## Builds one hull mesh per 64 m cell, a little work per frame. Nothing is switched until all
## of it is ready.
func _build(holder: Node3D) -> void:
	_building = true
	var started := Time.get_ticks_usec()
	var slice := started
	var trees := _town.get_node_or_null("TownTrees")
	if trees == null:
		_fail("TownTrees missing")
		return
	global_transform = holder.global_transform
	var to_hull := global_transform.affine_inverse()
	var sphere := _sphere()
	var directions: PackedVector3Array = sphere[0]
	var indices: PackedInt32Array = sphere[1]
	var shapes := {}
	var cells := {}
	var tree_count := 0
	var unbuilt := 0
	for node in trees.find_children("*", "MeshInstance3D", true, false):
		if Time.get_ticks_usec() - slice > SLICE_US:
			if not await SHUTDOWN.frame(self): return
			if not is_instance_valid(holder) or not is_instance_valid(_town):
				_building = false
				return
			slice = Time.get_ticks_usec()
		if not is_instance_valid(node): continue
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.visibility_range_begin > 0.0: continue
		var used := false
		for surface in mi.mesh.get_surface_count():
			var material := mi.get_active_material(surface)
			if not _is_crown(material): continue
			var shape: Dictionary = _local_hull(shapes, mi.mesh, surface, directions, LOBES)
			if shape.is_empty():
				unbuilt += 1
				continue
			var lobes: Array = shape.lobes
			# Card half size in metres, from the tree's own leaf material.
			var leaf := material as ShaderMaterial
			var size_cm: Variant = leaf.get_shader_parameter(&"billboard_size_cm")
			var card_scale: Variant = leaf.get_shader_parameter(&"billboard_scale")
			var size_value: float = 5.0 if size_cm == null else float(size_cm)
			var scale_value: float = 9.0 if card_scale == null else float(card_scale)
			var tree_scale: float = mi.global_transform.basis.get_scale().x
			var card_m: float = tree_scale * size_value * scale_value * 0.01
			var grow := GROW_CARDS * card_m
			var push := PUSH_CARDS * card_m
			var xf: Transform3D = to_hull * mi.global_transform
			var world_centre := (mi.global_transform * mi.get_aabb()).get_center()
			var key := Vector2i(floori(world_centre.x / CELL), floori(world_centre.z / CELL))
			if not cells.has(key):
				cells[key] = {"v": PackedVector3Array(), "uv": PackedVector2Array(), "i": PackedInt32Array(), "push": 0.0}
			var cell: Dictionary = cells[key]
			# Packed arrays come out of a Dictionary as copies: work on locals, store them back.
			var v: PackedVector3Array = cell.v
			var uv: PackedVector2Array = cell.uv
			var index: PackedInt32Array = cell.i
			for lobe: Dictionary in lobes:
				var lobe_centre: Vector3 = lobe.centre
				var reach: PackedFloat32Array = lobe.reach
				var centre: Vector3 = xf * lobe_centre
				var base := v.size()
				for k in directions.size():
					var p: Vector3 = xf * (lobe_centre + directions[k] * reach[k])
					var out := p - centre
					if out.length() > 0.001:
						p += out.normalized() * grow
					v.append(p)
					uv.append(Vector2(push, 0.0))
				for at in indices.size():
					index.append(indices[at] + base)
			cell.v = v
			cell.uv = uv
			cell.i = index
			var cell_push: float = cell.push
			cell.push = maxf(cell_push, push)
			used = true
		if used: tree_count += 1
	if cells.is_empty():
		_fail("no supported crown found")
		return
	# A crown with leaf cards but no hull would lose its shadow when the cards are hidden.
	if unbuilt > 0:
		_fail("%d crown surfaces gave no hull" % unbuilt)
		return
	var card_triangles := 0
	var layers := -1
	for child in holder.get_children():
		var draw := child as MeshInstance3D
		if draw == null or draw.mesh == null or draw.mesh.get_surface_count() == 0: continue
		var depth := draw.mesh.surface_get_material(0) as ShaderMaterial
		if depth == null or depth.shader == null or depth.shader.resource_path != CARD_DEPTH: continue
		if layers < 0: layers = draw.layers
		_cards.append(draw)
		card_triangles += int(draw.mesh.surface_get_array_index_len(0) / 3.0)
	if _cards.is_empty():
		_fail("no leaf card caster found")
		return
	var shader := Shader.new()
	shader.code = HULL_SHADER
	var solid := ShaderMaterial.new()
	solid.shader = shader
	var hull_triangles := 0
	for key: Vector2i in cells:
		var cell: Dictionary = cells[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = cell.v
		arrays[Mesh.ARRAY_TEX_UV] = cell.uv
		arrays[Mesh.ARRAY_INDEX] = cell.i
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, solid)
		# The shader moves vertices out of the mesh bounds: widen them by the largest push.
		var cell_max_push: float = cell.push
		mesh.custom_aabb = mesh.get_aabb().grow(cell_max_push)
		var hull := MeshInstance3D.new()
		hull.name = "CrownHull_%d_%d" % [key.x, key.y]
		hull.mesh = mesh
		hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		hull.visible = false
		if layers >= 0: hull.layers = layers
		add_child(hull)
		_hulls.append(hull)
		var cell_indices: PackedInt32Array = cell.i
		hull_triangles += int(cell_indices.size() / 3.0)
	_holder = holder
	_holder_children = holder.get_child_count()
	_building = false
	statistics = {"trees": tree_count, "species": shapes.size(), "hull_meshes": _hulls.size(),
		"hull_triangles": hull_triangles, "cards": _cards.size(), "card_triangles": card_triangles,
		"build_ms": snappedf((Time.get_ticks_usec() - started) / 1000.0, 0.1)}
	# The season or tier can change while the builder yields.
	_show(_eligible())
	print("[crown hulls] %d trees, %d hull meshes, %d triangles in place of %d leaf triangles in %d casters, built over %.0f ms, in use: %s" % [
		tree_count, _hulls.size(), hull_triangles, card_triangles, _cards.size(), float(statistics.build_ms), _using_hulls])

## The same test as _crown_supported in the render budget, without its switch.
static func _is_crown(material: Material) -> bool:
	if not material is ShaderMaterial or material.next_pass != null: return false
	var value := material as ShaderMaterial
	if value.shader == null or value.shader.resource_path != LEAVES: return false
	var density: Variant = value.get_shader_parameter(&"twig_density")
	return (density == null or float(density) == 0.0) and value.get_shader_parameter(&"opacity_mask") is Texture2D

## A UV sphere of unit directions: top, RINGS - 1 rings, bottom. 34 points, 64 triangles.
static func _sphere() -> Array:
	var directions := PackedVector3Array()
	directions.append(Vector3.UP)
	for r in range(1, RINGS):
		var polar := PI * r / RINGS
		for s in SEGMENTS:
			var azimuth := TAU * s / SEGMENTS
			directions.append(Vector3(sin(polar) * cos(azimuth), cos(polar), sin(polar) * sin(azimuth)))
	directions.append(Vector3.DOWN)
	var bottom := directions.size() - 1
	var triangles: Array[Vector3i] = []
	for s in SEGMENTS:
		var next := (s + 1) % SEGMENTS
		triangles.append(Vector3i(0, 1 + s, 1 + next))
		for r in range(1, RINGS - 1):
			var upper := 1 + (r - 1) * SEGMENTS
			var lower := upper + SEGMENTS
			triangles.append(Vector3i(upper + s, lower + s, lower + next))
			triangles.append(Vector3i(upper + s, lower + next, upper + next))
		var last := 1 + (RINGS - 2) * SEGMENTS
		triangles.append(Vector3i(bottom, last + next, last + s))
	var indices := PackedInt32Array()
	for t in triangles:
		var a := t.x
		var b := t.y
		var c := t.z
		# Godot front faces wind clockwise seen from outside: flip any that do not.
		var normal := (directions[b] - directions[a]).cross(directions[c] - directions[a])
		var outward := directions[a] + directions[b] + directions[c]
		if normal.dot(outward) > 0.0:
			var swap := b
			b = c
			c = swap
		indices.append(a)
		indices.append(b)
		indices.append(c)
	return [directions, indices]

## Up to `lobes` lobes of one crown surface, each a centre and a reach per direction,
## in mesh-local units: {"lobes": [{"centre", "reach"}, ...]}.
static func _local_hull(shapes: Dictionary, mesh: Mesh, surface: int, directions: PackedVector3Array, lobes: int) -> Dictionary:
	var key := [mesh.get_instance_id(), surface]
	if shapes.has(key):
		var known: Dictionary = shapes[key]
		return known
	var arrays: Array = mesh.surface_get_arrays(surface)
	var raw: Variant = arrays[Mesh.ARRAY_VERTEX]
	if not raw is PackedVector3Array or (raw as PackedVector3Array).size() < 4:
		shapes[key] = {}
		return {}
	var source: PackedVector3Array = raw
	var stride := maxi(1, ceili(float(source.size()) / MAX_POINTS))
	var points := PackedVector3Array()
	var mean := Vector3.ZERO
	for at in range(0, source.size(), stride):
		points.append(source[at])
		mean += source[at]
	mean /= float(points.size())
	var found: Array = []
	var count := maxi(1, mini(lobes, int(points.size() / float(LOBE_MIN_POINTS))))
	if count > 1:
		# Seeds: the point farthest from the mean, then each point farthest from all seeds so far.
		var centres := PackedVector3Array()
		var far := 0
		for at in points.size():
			if points[at].distance_squared_to(mean) > points[far].distance_squared_to(mean): far = at
		centres.append(points[far])
		while centres.size() < count:
			var best_at := 0
			var best := -1.0
			for at in points.size():
				var nearest := INF
				for seed_point: Vector3 in centres:
					nearest = minf(nearest, points[at].distance_squared_to(seed_point))
				if nearest > best:
					best = nearest
					best_at = at
			centres.append(points[best_at])
		for _pass in LOBE_ROUNDS:
			var member_of := _assign(points, centres)
			var sums := PackedVector3Array()
			sums.resize(count)
			sums.fill(Vector3.ZERO)
			var sizes := PackedInt32Array()
			sizes.resize(count)
			sizes.fill(0)
			for at in points.size():
				sums[member_of[at]] += points[at]
				sizes[member_of[at]] += 1
			# A centre with no points stays where it is.
			for c in count:
				if sizes[c] > 0: centres[c] = sums[c] / float(sizes[c])
		var final_of := _assign(points, centres)
		for c in count:
			var members := PackedVector3Array()
			for at in points.size():
				if final_of[at] == c: members.append(points[at])
			if members.size() >= LOBE_MIN_POINTS: found.append(_lobe(members, directions))
	if found.is_empty(): found.append(_lobe(points, directions))
	var shape := {"lobes": found}
	shapes[key] = shape
	return shape

## Index of the nearest centre for each point; ties go to the lower index.
static func _assign(points: PackedVector3Array, centres: PackedVector3Array) -> PackedInt32Array:
	var member_of := PackedInt32Array()
	member_of.resize(points.size())
	for at in points.size():
		var best := 0
		var best_distance := INF
		for c in centres.size():
			var distance := points[at].distance_squared_to(centres[c])
			if distance < best_distance:
				best_distance = distance
				best = c
		member_of[at] = best
	return member_of

## Centre (mean) and reach per direction of one group of points.
static func _lobe(points: PackedVector3Array, directions: PackedVector3Array) -> Dictionary:
	var centre := Vector3.ZERO
	for point in points:
		centre += point
	centre /= float(points.size())
	var reach := PackedFloat32Array()
	reach.resize(directions.size())
	for k in directions.size():
		var direction := directions[k]
		var best := 0.05
		for point: Vector3 in points:
			best = maxf(best, (point - centre).dot(direction))
		reach[k] = best
	return {"centre": centre, "reach": reach}

## Early autumn still has zero leaf drop. Check the actual season.
func _eligible() -> bool:
	if not is_inside_tree(): return false
	var quality := get_node_or_null("/root/Quality")
	if quality == null or not quality.get_value("shadows_enabled", true): return false
	var seasons := get_tree().get_first_node_in_group("season_state")
	return seasons != null and seasons.season() == "summer" and seasons.leaf_drop() <= 0.001 and seasons.spring() <= 0.0005

func _show(hulls_on: bool) -> void:
	_using_hulls = hulls_on
	statistics.using_hulls = hulls_on
	for hull in _hulls:
		if is_instance_valid(hull) and hull.visible != hulls_on: hull.visible = hulls_on
	for draw in _cards:
		if is_instance_valid(draw): draw.visible = not hulls_on and not BRANCHES.shed(draw)

## Leaf cards cast again and the hulls go; the next check builds for the casters then present.
func teardown() -> void:
	for draw in _cards:
		if is_instance_valid(draw): draw.visible = not BRANCHES.shed(draw)
	for hull in _hulls:
		if is_instance_valid(hull): hull.queue_free()
	_hulls.clear()
	_cards.clear()
	_holder = null
	_holder_children = 0
	_using_hulls = false
	statistics.clear()

func _exit_tree() -> void:
	teardown()
