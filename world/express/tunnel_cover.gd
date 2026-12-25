extends RefCounted
## The tunnel liner follows the active timetable's rail heights. Ground queries
## are unreliable here because a portal cuts a real hole in the height map.
## Each chord stores a centre, half length, horizontal direction and slope.
const SPAN := 12.0
const CELL := 32.0
const HALF_WIDTH := 4.10
const CEILING := 6.55
const MAX_CHORDS := 40
static var revision := 0
static var _owner := 0
static var _centres := PackedVector4Array()
static var _directions := PackedVector4Array()
static var _bins := {}

static func install(routes: Array) -> void:
	_owner = routes[0].get_instance_id()
	_clear()
	var ends: Array = []
	for road: RefCounted in routes:
		_add_route(road, ends)

static func _add_route(road: RefCounted, ends: Array) -> void:
	for interval: Array in road.bores:
		var start: float = interval[0]
		var length: float = interval[1] - start
		# Short tangents at either mouth keep the cut normal to the arch.
		var lip := minf(length * .25, 2.5)
		var steps := ceili((length - 2. * lip) / SPAN) + 2
		var a: Vector3 = road.point(start)
		var previous := 0.0
		var end: Vector3 = road.point(start + length)
		# Most services share the same tunnel in reverse. The station branches
		# can diverge and each needs its own shelter, including the down line.
		var shared := false
		for pair: Array in ends:
			if a.distance_squared_to(pair[1]) < 1. and end.distance_squared_to(pair[0]) < 1.:
				shared = true
				break
		if shared: continue
		ends.append([a, end])
		for i in steps:
			var next := lip + (length - 2. * lip) * i / (steps - 2)
			var b: Vector3 = end if i + 1 == steps else road.point(start + next)
			var axis := b - a
			var flat := Vector2(axis.x, axis.z).length()
			var centre := (a + b) * .5
			var index := _centres.size()
			_centres.append(Vector4(centre.x, centre.y, centre.z, flat * .5))
			# Slight overlap on bends, terminate at the two faces of the arch.
			var flags := int(i == 0) + 2 * int(i + 1 == steps)
			# The long crystal gallery widens behind the collision liner.
			# Its visible arch grows by 5.46 m beyond the entrance halls.
			if length > 300.0 and next > 46. and previous < length - 46.:
				flags |= 4
			previous = next
			_directions.append(Vector4(axis.x / flat, axis.y / flat, axis.z / flat, flags))
			var margin := Vector3.ONE * (HALF_WIDTH + 1.)
			var lo := _cell(a.min(b) - margin)
			var hi := _cell(a.max(b) + margin)
			for x in range(lo.x, hi.x + 1):
				for z in range(lo.y, hi.y + 1):
					var key := Vector2i(x, z)
					if not _bins.has(key): _bins[key] = []
					_bins[key].append(index)
			a = b

static func release(road: RefCounted) -> void:
	if _owner == road.get_instance_id():
		_owner = 0
		_clear()

static func _clear() -> void:
	_centres.clear()
	_directions.clear()
	_bins.clear()
	revision += 1

static func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))

## A stream in the mountain above the lining cannot flood the train.
## A water surface actually inside the bore must still be reported.
static func covered(p: Vector3, level := INF) -> bool:
	var key := _cell(p)
	if not _bins.has(key): return false
	for i: int in _bins[key]:
		var c := _centres[i]
		var d := _directions[i]
		var x := p.x - c.x
		var z := p.z - c.z
		var along := x * d.x + z * d.z
		if absf(x * d.z - z * d.x) > HALF_WIDTH: continue
		if along < -c.w - (.08 if int(d.w) & 1 else .65): continue
		if along > c.w + (.08 if int(d.w) & 2 else .65): continue
		var rail := c.y + d.y * along
		if p.y >= rail - .55 and p.y <= rail + CEILING and level >= rail + 6.35:
			return true
	return false

## Updated only after a five metre move during actual snowfall. The streaks
## are tested at their own world positions, including when looking in or out.
static func bind(material: ShaderMaterial, eye: Vector3, reach: float) -> int:
	var centres := PackedVector4Array()
	var directions := PackedVector4Array()
	var radius := reach + 5.0 + SPAN
	for i in _centres.size():
		var c := _centres[i]
		if eye.distance_squared_to(Vector3(c.x, c.y, c.z)) > radius * radius: continue
		centres.append(c)
		directions.append(_directions[i])
	var count := centres.size()
	if count > 0:
		centres.resize(MAX_CHORDS)
		directions.resize(MAX_CHORDS)
		material.set_shader_parameter("tunnel_centres", centres)
		material.set_shader_parameter("tunnel_axes", directions)
	material.set_shader_parameter("tunnel_count", mini(MAX_CHORDS, count))
	return count
