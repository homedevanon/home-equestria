extends RefCounted
## One static height survey. Streams and their receiving basins share a grade.
## Apply before collision and after the original river field. The distant
## terrain uses the same edits at 8 metre lattice points.
const DIR := "res://world/terrain/banks/"
const PATCH := preload("res://world/terrain/terrain_overlay.gd")
## The rainbow lake under Cloudsdale came later. Its bed has a folder of its own and is stamped after
## the survey, which stays as it is. Written from world/cloudsdale/rainbow.json: move both together.
const RAINBOW := "res://world/terrain/banks/rainbow/"
static var _rainbow: Dictionary = {}
static var _survey: Dictionary = {}
static var _fields: Dictionary = {}
static var _readback: Dictionary = {}

## Called by the existing stream revision before starting preload workers.
static func revision() -> String:
	if _survey.is_empty():
		_survey = JSON.parse_string(FileAccess.get_file_as_string(DIR + "index.json"))
		var water: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://world/water/lakes.json"))
		# An extension may add lakes. Moving or replacing a surveyed lake
		# invalidates the paired terrain and the checkpoint certificates.
		if water is Dictionary and _matches(water.get("lakes", []), _survey.intervals):
			for id: String in _survey.fields:
				_fields[id] = DIR + id + ".res"
		if FileAccess.file_exists(RAINBOW + "index.json"):
			for id: String in JSON.parse_string(FileAccess.get_file_as_string(RAINBOW + "index.json")).fields:
				_rainbow[id] = RAINBOW + id + ".res"
	return ":banks:" + (str(_survey.revision) if not _fields.is_empty() else "custom")

static func _matches(lakes: Array, intervals: Array) -> bool:
	for row: Dictionary in intervals:
		if not row.has("center") or int(row.spacing) != 1: continue
		var present := false
		for lake: Dictionary in lakes:
			if lake.get("center") == row.center and lake.get("radius") == row.radius:
				present = true
				break
		if not present: return false
	return true

static func apply(data: Object, cell: Vector2i, key: String) -> int:
	if _survey.is_empty(): revision()
	var flags := 0
	for fields: Dictionary in [_fields, _rainbow]:
		if fields.has(key): flags |= PATCH.stamp_region(data.get_region(cell), fields[key])
	return flags

static func published(map: Image, key: String, layer := "height") -> void:
	if _survey.is_empty(): revision()
	for fields: Dictionary in [_fields, _rainbow]:
		if not fields.has(key): continue
		var tile: Resource = ResourceLoader.load(fields[key], "", ResourceLoader.CACHE_MODE_IGNORE)
		if tile != null and tile.has_meta(layer): PATCH.stamp_map(map, tile, layer)


## Boot-only. A lone checkpoint on a now silted bank can be below the
## terrain. Existing seat, flight, room, clearance, and live hit tests
## still decide whether to move the player. Read no history on normal loads.
static func heights(at: Vector3, half: bool, world: Node = null) -> Vector3:
	# The resume owner supplies its active terrain. Standalone surveys can
	# still ask the scene for the mounted ground without loading its builder.
	if world == null:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null: world = tree.get_first_node_in_group(&"world_terrain")
	if not is_instance_valid(world) or not at.is_finite(): return Vector3.INF
	var current: float = world.height_at(at)
	if not is_finite(current) or at.y >= current - .3: return Vector3.INF
	if _survey.is_empty(): revision()
	if _fields.is_empty(): return Vector3.INF
	var p := Vector2(at.x, at.z)
	var spacing := 2 if half else 1
	for row: Dictionary in _survey.intervals:
		if int(row.spacing) != spacing: continue
		var location := (p - Vector2(row.x, row.z)) / float(spacing)
		var side := Vector2i(row.size[0], row.size[1])
		var cell := Vector2i(location.floor())
		if not Rect2i(Vector2i.ZERO, side - Vector2i.ONE).has_point(cell): continue
		var record := _history(row.name, world)
		if record == null: continue
		var old: Image = record.get_meta("before")[0]
		var new: Image = record.get_meta("after")[0]
		var mask: Image = old.get_meta("mask")
		if old.get_size() != side or new.get_size() != side or mask.get_size() != side: continue
		if not _quad(mask, cell): continue
		var prior := _floor(old, cell, location)
		# The old ice surface and swimmers in the former water column also
		# had valid positions. Never extend the column past the actual lake.
		if row.has("center"):
			var lake: Array = row.center
			var offset := p - Vector2(lake[0], lake[2])
			# Stay inside the 48-sided water surface, including along each flat.
			var rim := float(row.radius) * cos(PI/48.) / cos(fposmod(offset.angle(), TAU/48.) - PI/48.)
			if offset.length() <= rim:
				prior = clampf(at.y, prior, maxf(prior, float(lake[1]) + .01))
		var x := location.x - cell.x
		var z := location.y - cell.y
		var a := new.get_pixelv(cell).r
		var query := a
		if (location - location.round()).length_squared() * spacing * spacing >= .0001:
			query = lerpf(lerpf(a, new.get_pixelv(cell + Vector2i.RIGHT).r, x),
					lerpf(new.get_pixelv(cell + Vector2i.DOWN).r, new.get_pixelv(cell + Vector2i.ONE).r, x), z)
		return Vector3(prior, query, _floor(new, cell, location))
	return Vector3.INF

static func _history(label: String, world: Node) -> Resource:
	if not _readback.has(label):
		if _readback.is_empty(): world.get_tree().process_frame.connect(_drop, CONNECT_ONE_SHOT)
		_readback[label] = ResourceLoader.load(DIR + label + ".res", "", ResourceLoader.CACHE_MODE_IGNORE)
	return _readback[label]

static func _drop() -> void:
	_readback.clear()

static func _quad(image: Image, p: Vector2i) -> bool:
	for offset in [Vector2i.ZERO, Vector2i.DOWN, Vector2i.RIGHT, Vector2i.ONE]:
		if image.get_pixelv(p + offset).a <= 0.: return false
	return true

static func _floor(image: Image, p: Vector2i, location: Vector2) -> float:
	# Same diagonal as the physical terrain heightfield.
	var x := location.x - p.x
	var z := location.y - p.y
	var a := image.get_pixelv(p).r
	var d := image.get_pixelv(p + Vector2i.ONE).r
	if x > z:
		var b := image.get_pixelv(p + Vector2i.RIGHT).r
		return a + (b - a) * x + (d - b) * z
	var c := image.get_pixelv(p + Vector2i.DOWN).r
	return a + (d - c) * x + (c - a) * z
