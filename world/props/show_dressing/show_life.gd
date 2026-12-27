extends Node3D
## Ground birds and butterflies of the show dressing (v0.5.1). A few small flocks stand near the player, hop and peck,
## fly up when the player or a pony comes close, and come back when it is quiet. Butterflies circle the flowers on spring
## and summer days. One MultiMesh each; the shaders move them (show_bird.gdshader, show_butterfly.gdshader). This script
## looks round five times a second and only turns the clock while something is in sight.

const PLAYER_VIEW := preload("res://world/player_view.gd")
const FLOCKS := 3
const BIRDS := 6
const SEE := 40.0
const LEAVE := 46.0
## Somebody this near to the middle of a flock sends it up.
const SHY := 3.6
const QUIET := 7.0
const REST := Vector2(14.0, 30.0)
const BUTTERFLIES := 10
const BUTTERFLY_SEE := 30.0
const LOOK_EVERY := 0.2
enum {GROUND, GONE}

var birds: PackedVector3Array
var flowers: PackedVector3Array
var _clock := 0.0
var _look_in := 0.0
var _slow_in := 0.0
var _bird_day := false
var _butterfly_day := false
var _flocks: Array[Dictionary] = []
var _bird_mesh: MultiMesh
var _butterfly_mesh: MultiMesh
var _bird_node: MultiMeshInstance3D
var _butterfly_node: MultiMeshInstance3D
var _near_flowers := PackedInt32Array()
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	_bird_node = _make("life_leaf_birds", "show_bird", FLOCKS * BIRDS)
	_butterfly_node = _make("life_leaf_butterfly", "show_butterfly", BUTTERFLIES)
	_bird_mesh = _bird_node.multimesh
	_butterfly_mesh = _butterfly_node.multimesh
	for i: int in FLOCKS: _flocks.append({"spot": -1, "state": GONE, "until": 0.0})

func _make(mesh: String, shader: String, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = load("res://world/props/show_dressing/" + mesh + ".res")
	mm.instance_count = count
	for i: int in count: mm.set_instance_custom_data(i, Color(0.0, -100.0, 8.0, 0.0))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	var paint := ShaderMaterial.new()
	paint.shader = load("res://world/props/show_dressing/" + shader + ".gdshader")
	node.material_override = paint
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.visible = false
	add_child(node)
	return node

func _process(delta: float) -> void:
	_clock += delta
	_look_in -= delta
	if _look_in <= 0.0:
		_look_in = LOOK_EVERY
		var camera := PLAYER_VIEW.camera(self)
		if camera != null and camera.global_position.is_finite(): _look(camera.global_position)
	if _bird_node.visible: (_bird_node.material_override as ShaderMaterial).set_shader_parameter("clock", _clock)
	if _butterfly_node.visible: (_butterfly_node.material_override as ShaderMaterial).set_shader_parameter("clock", _clock)

func _look(eye: Vector3) -> void:
	_slow_in -= LOOK_EVERY
	if _slow_in <= 0.0:
		_slow_in = 1.0
		_read_day()
		_pick_flowers(eye)
	var changed := false
	for number: int in FLOCKS:
		var flock := _flocks[number]
		if int(flock.spot) >= 0 and birds[int(flock.spot)].distance_to(eye) > LEAVE:
			flock.spot = -1
			_event(number, 1, -100.0, 0.0)
			changed = true
		if int(flock.spot) < 0:
			var spot := _free_spot(eye)
			if spot < 0 or not _bird_day: continue
			flock.spot = spot
			changed = true
			_place(number)
			var near := birds[spot].distance_to(eye) < 14.0
			flock.state = GONE if near else GROUND
			flock.until = _clock + 1.0
			if not near: _event(number, 0, -100.0, 0.0)
			continue
		var middle: Vector3 = birds[int(flock.spot)]
		var from := _somebody_near(middle, eye, SHY if int(flock.state) == GROUND else QUIET)
		if int(flock.state) == GROUND:
			if from.is_finite() or not _bird_day:
				var away: Vector3 = middle - (from if from.is_finite() else eye)
				_event(number, 1, _clock, atan2(away.x, away.z))
				flock.state = GONE
				flock.until = _clock + _rng.randf_range(REST.x, REST.y)
		elif _clock > float(flock.until) and _bird_day and not from.is_finite():
			_event(number, 2, _clock, _rng.randf_range(-PI, PI))
			flock.state = GROUND
	if changed: _bound()

## The player or the first pony closer than `reach`, else INF.
func _somebody_near(at: Vector3, eye: Vector3, reach: float) -> Vector3:
	if Vector2(at.x - eye.x, at.z - eye.z).length() < reach and absf(at.y - eye.y) < 5.0: return eye
	for pony: Node in get_tree().get_nodes_in_group("ai_characters"):
		if pony is Node3D and (pony as Node3D).is_visible_in_tree() and (pony as Node3D).global_position.distance_to(at) < reach:
			return (pony as Node3D).global_position
	return Vector3.INF

func _free_spot(eye: Vector3) -> int:
	var best := -1
	var nearest := SEE
	for i: int in birds.size():
		var far := birds[i].distance_to(eye)
		if far < nearest and not _flocks.any(func(f: Dictionary) -> bool: return int(f.spot) == i):
			nearest = far
			best = i
	return best

func _place(number: int) -> void:
	var middle: Vector3 = birds[int(_flocks[number].spot)]
	for i: int in BIRDS:
		var turn := TAU * (i + _rng.randf_range(-0.3, 0.3)) / BIRDS
		var at := middle + Vector3(sin(turn), 0.0, cos(turn)) * _rng.randf_range(0.45, 1.5)
		if is_instance_valid(WorldTerrain.instance):
			var ground: float = WorldTerrain.instance.height_at(at)
			if is_finite(ground) and absf(ground - middle.y) < 0.5: at.y = ground
		_bird_mesh.set_instance_transform(number * BIRDS + i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * _rng.randf_range(0.92, 1.12)), at))

## Rhythm, time, event and colour, heading: read by show_bird.gdshader. Two of the three colours in one flock.
func _event(number: int, kind: int, time: float, heading: float) -> void:
	for i: int in BIRDS:
		var colour := (number + (1 if i % 3 == 0 else 0)) % 3
		_bird_mesh.set_instance_custom_data(number * BIRDS + i, Color(fmod(0.137 + (number * BIRDS + i) * 0.618034, 1.0), time, kind * 8 + colour, heading))

func _bound() -> void:
	var box := AABB()
	var some := false
	for flock: Dictionary in _flocks:
		if int(flock.spot) < 0: continue
		var here := AABB(birds[int(flock.spot)] - Vector3(20.0, 2.0, 20.0), Vector3(40.0, 16.0, 40.0))
		box = box.merge(here) if some else here
		some = true
	_bird_node.visible = some
	if some: _bird_node.custom_aabb = box

func _read_day() -> void:
	var sky: Node = get_node_or_null("/root/TimeOfDay")
	var daylight: float = float(sky.call("daylight")) if sky != null else 1.0
	var weather: Node = get_tree().get_first_node_in_group("weather")
	var params: Dictionary = weather.get("params") if weather != null and weather.get("params") is Dictionary else {}
	var dry := float(params.get("rain", 0.0)) < 0.2 and float(params.get("snow", 0.0)) < 0.3 and float(params.get("gust", 0.0)) < 0.8
	var season: Node = get_tree().get_first_node_in_group("season_state")
	var now := str(season.call("season")) if season != null else "summer"
	_bird_day = dry and daylight > 0.35 and now != "winter"
	_butterfly_day = dry and daylight > 0.55 and now in ["spring", "summer"]

func _pick_flowers(eye: Vector3) -> void:
	var near: Array = []
	if _butterfly_day:
		for i: int in flowers.size():
			var far := flowers[i].distance_squared_to(eye)
			if far < BUTTERFLY_SEE * BUTTERFLY_SEE: near.append([far, i])
	near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	near.resize(mini(near.size(), BUTTERFLIES))
	var picked := PackedInt32Array()
	for entry: Array in near: picked.append(int(entry[1]))
	picked.sort()
	_butterfly_node.visible = not picked.is_empty()
	if picked == _near_flowers or picked.is_empty(): return
	_near_flowers = picked
	_butterfly_mesh.visible_instance_count = picked.size()
	var box := AABB(flowers[picked[0]], Vector3.ZERO)
	for n: int in picked.size():
		# Everything follows from the flower's own number, so a butterfly stays the same when others join or leave.
		var i := picked[n]
		_butterfly_mesh.set_instance_transform(n, Transform3D(Basis.IDENTITY, flowers[i]))
		_butterfly_mesh.set_instance_custom_data(n, Color(fmod(i * 0.618034, 1.0), (i * 7) % 4, 1.0 + 0.35 * fmod(i * 0.41, 1.0), 0.55 + 0.6 * fmod(i * 0.77, 1.0)))
		box = box.expand(flowers[i])
	_butterfly_node.custom_aabb = box.grow(3.0)
