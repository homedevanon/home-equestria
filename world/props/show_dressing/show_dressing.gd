extends Node3D
## The small things of the show's Horseville (v0.5.1): lilies, grass clumps, flowers, benches, planters, parasols, carts,
## bunting, bushes. Laid over the town as the kit does it (horseville_kit/kit_dressing.gd): one MultiMesh per kind per
## cell with a visible distance, no shadows for small things, one simple box each for the few solid ones.
## placements.json is written by art-source/show-look-v051/details/src/plan.py. A row is
## [kind, x, y, z, yaw, size, towns]; towns says at which town sizes it stands (bits: 1 minimum, 2 low, 4 medium, 8 high).
## Birds and butterflies: show_life.gd.

const SOLIDS := preload("res://world/props/show_dressing/solid_layout.gd")
const HERE := SOLIDS.HERE
const TOWNS := SOLIDS.TOWNS
## Family: [visible distance, cell size, casts a shadow].
const FAMILIES := {"fence": [320.0, 64.0, false], "tree": [260.0, 128.0, true], "small": [42.0, 48.0, false], "edge": [70.0, 64.0, false], "bush": [75.0, 64.0, false], "medium": [80.0, 64.0, true], "tall": [130.0, 96.0, true], "line": [130.0, 96.0, false]}
## Paint: [lit like the ground, sway, pressed by snow, greens turn with the season].
const PAINTS := {"plant": [0.8, 0.05, 0.8, 1.0], "reed": [0.6, 0.06, 0.35, 1.0], "flat": [1.0, 0.0, 0.8, 1.0], "hedge": [0.0, 0.0, 0.0, 1.0], "thing": [0.0, 0.0, 0.0, 0.0], "cloth": [0.0, 0.02, 0.0, 0.0]}
## Kind: [family, paint, gone in winter].
const KINDS := {
	"water_leaf_lily_a": ["small", "lily", true], "water_leaf_lily_b": ["small", "lily", true], "water_leaf_lily_c": ["small", "lily", true], "water_leaf_lily_d": ["small", "lily", true],
	"water_leaf_reeds_a": ["edge", "reed", false], "water_leaf_reeds_b": ["edge", "reed", false], "water_leaf_reeds_c": ["edge", "reed", false],
	"water_leaf_stones_a": ["edge", "thing", false], "water_leaf_stones_b": ["edge", "thing", false], "water_leaf_stone_water": ["edge", "thing", false],
	"plant_leaf_clump_a": ["small", "plant", true], "plant_leaf_clump_b": ["small", "plant", true], "plant_leaf_clump_c": ["small", "plant", true],
	"plant_leaf_tuft_a": ["small", "plant", false], "plant_leaf_tuft_b": ["small", "plant", false], "plant_leaf_tuft_c": ["small", "plant", false],
	"plant_leaf_clover": ["small", "plant", true], "plant_leaf_petals_a": ["small", "flat", true], "plant_leaf_petals_b": ["small", "flat", true],
	"plant_leaf_flowers_pink": ["small", "plant", true], "plant_leaf_flowers_white": ["small", "plant", true], "plant_leaf_flowers_yellow": ["small", "plant", true],
	"plant_leaf_flowers_lilac": ["small", "plant", true], "plant_leaf_flowers_mix": ["small", "plant", true],
	"street_leaf_bush_a": ["bush", "hedge", false], "street_leaf_bush_b": ["bush", "hedge", false], "street_leaf_topiary": ["bush", "hedge", false],
	"street_leaf_cypress_a": ["tree", "hedge", false], "street_leaf_cypress_b": ["tree", "hedge", false], "street_leaf_cypress_c": ["tree", "hedge", false],
	"furn_leaf_bench": ["medium", "thing", false], "furn_leaf_planter": ["medium", "hedge", false], "furn_leaf_barrel": ["medium", "thing", false],
	"furn_leaf_table": ["medium", "thing", false], "furn_leaf_stool": ["edge", "thing", false],
	"furn_leaf_parasol_red": ["tall", "thing", false], "furn_leaf_parasol_green": ["tall", "thing", false],
	"cart_leaf_cart_flowers": ["tall", "thing", false], "cart_leaf_cart_produce": ["tall", "thing", false],
	"street_leaf_banner_a": ["line", "thing", false], "street_leaf_banner_b": ["line", "thing", false], "street_leaf_flagpole": ["line", "thing", false],
	"street_leaf_bunting_9": ["line", "thing", false], "street_leaf_bunting_12": ["line", "thing", false], "street_leaf_bunting_16": ["line", "thing", false],
	"street_leaf_hanging_basket": ["edge", "hedge", false],
	"street_leaf_mailbox": ["edge", "thing", false], "street_leaf_signpost": ["edge", "thing", false], "street_leaf_washing": ["medium", "cloth", false],
	"street_leaf_heart_fence": ["fence", "thing", false], "street_leaf_heart_fence_post": ["fence", "thing", false],
}
const WINTER_CHECK := 3.0

var _winter_gone: Array[GeometryInstance3D] = []
var _paints: Dictionary = {}

## The one call from the town (world/props/horseville/outdoor_props.gd).
static func attach(town: Node) -> void:
	if town == null or town.has_node(^"ShowDressing"): return
	var layer: Node3D = load(HERE + "show_dressing.gd").new()
	layer.name = "ShowDressing"
	town.add_child.call_deferred(layer)

func _ready() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SOLIDS.PLAN))
	if not (parsed is Dictionary): return
	var plan: Dictionary = parsed
	var town := get_parent()
	var size: int = int(TOWNS.get(str(town.get_meta("town_density", "high")) if town != null else "high", 8))
	var names: Array = plan.kinds
	var cells := {}
	var body := StaticBody3D.new()
	body.name = "ShowCollision"
	add_child(body)
	for row: Array in plan.rows:
		if int(row[6]) & size == 0: continue
		var kind := str(names[int(row[0])])
		var place := SOLIDS.placement(row)
		var cell: float = FAMILIES[KINDS[kind][0]][1]
		var key := "%s|%d|%d" % [kind, floori(place.origin.x / cell), floori(place.origin.z / cell)]
		if KINDS[kind][0] == "fence": key = kind + "|run"
		(cells.get_or_add(key, []) as Array).append(place)
		if SOLIDS.present(kind): _solid(body, kind, place)
	for key: String in cells: _batch(key.get_slice("|", 0), cells[key])
	var life: Node3D = preload("res://world/props/show_dressing/show_life.gd").new()
	life.name = "ShowLife"
	life.birds = _spots(plan.get("birds", []), size)
	life.flowers = _spots(plan.get("butterflies", []), size)
	add_child(life)
	_winter_check()
	var timer := Timer.new()
	timer.name = "WinterCheck"
	timer.wait_time = WINTER_CHECK
	timer.autostart = true
	timer.timeout.connect(_winter_check)
	add_child(timer)

## Places [x, y, z, towns] that count at this town size.
func _spots(rows: Array, size: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for row: Array in rows:
		if int(row[3]) & size != 0: out.append(Vector3(float(row[0]), float(row[1]), float(row[2])))
	return out

func _batch(kind: String, places: Array) -> void:
	var path := HERE + kind + ".res"
	if not ResourceLoader.exists(path): return
	var family: Array = FAMILIES[KINDS[kind][0]]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = load(path)
	mm.instance_count = places.size()
	var is_fence: bool = KINDS[kind][0] == "fence"
	var box := AABB((places[0] as Transform3D).origin, Vector3.ZERO)
	for place: Transform3D in places:
		box = box.expand(place.origin)
	# Self fade measures to the node origin. Use the actual centre of the
	# whole fence run and keep its post/rail world transforms unchanged.
	var centre := box.get_center() if is_fence else Vector3.ZERO
	for i: int in places.size():
		var relative: Transform3D = places[i]
		relative.origin -= centre
		mm.set_instance_transform(i, relative)
	var reach := box.size.length() * 0.5
	var batch := MultiMeshInstance3D.new()
	batch.position = centre
	batch.multimesh = mm
	batch.material_override = _paint(KINDS[kind][1])
	batch.visibility_range_end = float(family[0]) + reach
	batch.visibility_range_end_margin = 46.0 if is_fence else 4.0
	if is_fence: batch.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if not family[2]: batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(batch)
	if KINDS[kind][2]: _winter_gone.append(batch)

func _paint(key: String) -> ShaderMaterial:
	if _paints.has(key): return _paints[key]
	var paint := ShaderMaterial.new()
	if key == "lily": paint.shader = preload("res://world/props/show_dressing/show_lily.gdshader")
	else:
		paint.shader = preload("res://world/props/show_dressing/show_plant.gdshader")
		var look: Array = PAINTS[key]
		for i: int in 4: paint.set_shader_parameter(["lift", "sway", "press", "turns"][i], look[i])
	_paints[key] = paint
	return paint

func _solid(body: StaticBody3D, kind: String, place: Transform3D) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = SOLIDS.BOXES[kind][0]
	shape.shape = box
	shape.transform = SOLIDS.box_transform(kind, place)
	body.add_child(shape)

## Flowers, clumps and lilies are gone in winter, and lilies whenever the river is frozen.
func _winter_check() -> void:
	var season: Node = get_tree().get_first_node_in_group("season_state")
	var gone: bool = season != null and (bool(season.call("is_winter")) or float(season.call("ice")) > 0.2)
	for batch: GeometryInstance3D in _winter_gone:
		if batch.visible == gone: batch.visible = not gone
