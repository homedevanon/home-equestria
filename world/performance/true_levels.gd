extends RefCounted
## The size of the step from a full shape to one of its simpler levels, as the eye sees it.
##
## ImporterMesh.generate_lods() reports a weighted average of what it moved. A cottage without its door and with triangles
## for windows came out as "3 cm off", so the engine showed it from 25 m on, and chimneys fell into floating slices at 20 m
## (25 December 2026). Here points spread over the full surface look for the simpler one along their normal and along the axes.
## The third farthest of them counts: about one hundredth of the surface may be farther off, a door may not.
## Data only, safe on a worker thread.
const SWITCH := preload("res://world/perf/try_switch.gd")
const POINTS := 256
const FARTHEST := 3
const AXES: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
static var _available := FARTHEST == 3 and preload("res://world/performance/draw_source.gd").supported \
		and ClassDB.class_exists(&"TownLevelsNative") and ClassDB.class_has_method(&"TownLevelsNative", &"residual") \
		and ClassDB.class_has_method(&"TownLevelsNative", &"measure")
static var _measured := _available and not SWITCH.off("level_checks")

## [point, normal] pairs, evenly by area. Always the same ones for the same shape.
static func spread(vertices: PackedVector3Array, indices: PackedInt32Array) -> Array[PackedVector3Array]:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var sums := PackedFloat64Array()
	var total := 0.0
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		total += (vertices[indices[i + 1]] - a).cross(vertices[indices[i + 2]] - a).length()
		sums.append(total)
	if total <= 0.0: return [points, normals]
	for k in POINTS:
		var t := sums.bsearch((k + 0.5) / POINTS * total) * 3
		if t >= indices.size(): break
		var a := vertices[indices[t]]
		var b := vertices[indices[t + 1]] - a
		var c := vertices[indices[t + 2]] - a
		# The golden ratio scatters the points inside the triangles without a random number.
		var u := fposmod(k * 0.754877666, 1.0)
		var v := fposmod(k * 0.569840291, 1.0)
		if u + v > 1.0: u = 1.0 - u; v = 1.0 - v
		points.append(a + b * u + c * v)
		normals.append(b.cross(c).normalized())
	return [points, normals]

## In the shape's own units. `reach`: anything farther counts as this far.
static func gap(points: Array[PackedVector3Array], vertices: PackedVector3Array, level: PackedInt32Array, reach: float) -> float:
	var at := points[0]
	if at.is_empty() or level.is_empty(): return reach
	var faces := PackedVector3Array()
	faces.resize(level.size())
	for i in level.size(): faces[i] = vertices[level[i]]
	var shape := TriangleMesh.new()
	if not shape.create_from_faces(faces): return reach
	var far := PackedFloat32Array()
	for i in at.size():
		var best := reach
		for way: Vector3 in [points[1][i], -points[1][i]] + AXES:
			if best < reach * 0.002: break
			# From a hair behind the point, so a surface that has not moved is met as well.
			var hair := reach * 0.0005
			var hit := shape.intersect_ray(at[i] - way * hair, way)
			if not hit.is_empty(): best = minf(best, absf((hit.position - at[i]).dot(way)))
		far.append(best)
	far.sort()
	return far[maxi(0, far.size() - FARTHEST)]

## The same levels under their true size. A coarser level never claims less than a finer one, and two never share a size.
static func honest(vertices: PackedVector3Array, indices: PackedInt32Array, levels: Dictionary, floor_size := 0.0) -> Dictionary:
	if levels.is_empty(): return levels
	var points: Array[PackedVector3Array] = []
	var reach := 0.0
	if _measured:
		var sample: Array = ClassDB.class_call_static(&"TownLevelsNative", &"measure", vertices, indices, POINTS)
		if sample.size() == 3:
			points.append(sample[0])
			points.append(sample[1])
			reach = sample[2]
	if points.is_empty():
		var box := AABB(vertices[indices[0]], Vector3.ZERO)
		for i in indices: box = box.expand(vertices[i])
		reach = box.size.length() * 0.5
		points = spread(vertices, indices)
	var sizes: Array = levels.keys()
	sizes.sort_custom(func(a: float, b: float) -> bool: return (levels[a] as PackedInt32Array).size() > (levels[b] as PackedInt32Array).size())
	var out := {}
	var last := 0.0
	for size: float in sizes:
		var level: PackedInt32Array = levels[size]
		var minimum := maxf(maxf(size, floor_size), last * 1.02 + 0.0001)
		# Only a residual greater than this minimum can change the LOD.
		var value := -1.0
		if _measured:
			value = ClassDB.class_call_static(&"TownLevelsNative", &"residual", points[0], points[1], vertices, level, reach, minimum)
		if value < 0.0: value = gap(points, vertices, level, reach)
		last = maxf(minimum, value)
		out[last] = level
	return out
