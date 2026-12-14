extends Node
## Chickens (user's idea and model, 2026-11-27): a small flock pecks about in front of each of the
## town's two chicken coops, the Sweet Apple Acres one ("henhouse_01") and Fluttershy's by her
## cottage ("henhouse_02"). Just ambience: nothing to collect.
##
## The coops are found in the town's scenery while playing, so the flocks follow them with the game's
## bundled Ponyville Overhaul on or off. In a coop's own frame its door is at DOOR_LOCAL (the same
## in both towns: rnl_scenery.json door points), opening toward -X; the yard is a disc YARD_OUT metres
## out from the door. Each coop gets 4-6 chickens (the same number every time). The flocks only move
## while Anon is within ACTIVE metres (their meshes fade out at 60 m); otherwise they cost nothing.

const COOPS := ["henhouse_01", "henhouse_02"]
const CHICKEN := preload("res://mods/chickens/chicken.gd")
const DOOR_LOCAL := Vector3(-7.83, 0.0, -0.35)
const YARD_OUT := 3.5
const YARD_RADIUS := 4.0
const FLOCK := Vector2i(4, 6)
const ACTIVE := 70.0
const SOUND := "res://world/audio/soundscape/chickens.ogg"
const SOUND_DB := -12.0

var _game: Node
var _flocks := {}          # coop name -> {"coop": Node3D, "root": Node3D, "chickens": Array, "sound": AudioStreamPlayer3D}
var _check := 0.0


func _ready() -> void:
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_process(false)
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_clear()
	_game = game
	set_process(true)


func _on_closed(_node: Node) -> void:
	_clear()
	_game = null
	set_process(false)


func _exit_tree() -> void:
	_clear()


func _clear() -> void:
	for row: Dictionary in _flocks.values():
		if is_instance_valid(row.root): (row.root as Node).queue_free()
	_flocks = {}


func _process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_check -= delta
	if _check <= 0.0:
		_check = 1.0
		_keep_flocks()
	var anon := _anon()
	for row: Dictionary in _flocks.values():
		var near: bool = anon.is_finite() and anon.distance_to((row.root as Node3D).global_position) < ACTIVE
		(row.root as Node3D).visible = near
		if not near: continue
		for chicken: Variant in row.chickens:
			if is_instance_valid(chicken): (chicken as Node).call("step", delta)


## Once a second: a flock for each coop that has loaded; a coop that went (its zone unloaded) takes
## its flock with it, and it comes back when the coop does.
func _keep_flocks() -> void:
	for name: String in COOPS:
		var row: Variant = _flocks.get(name)
		if row is Dictionary and is_instance_valid((row as Dictionary).coop) and ((row as Dictionary).coop as Node).is_inside_tree(): continue
		if row is Dictionary:
			if is_instance_valid((row as Dictionary).root): ((row as Dictionary).root as Node).queue_free()
			_flocks.erase(name)
		var coop := _find_coop(name)
		if coop != null: _build(name, coop)


func _find_coop(name: String) -> Node3D:
	for town: Node in get_tree().get_nodes_in_group("town_roots"):
		var scenery: Node = town.get_node_or_null("RNLScenery")
		var found: Node = scenery.find_child(name, true, false) if scenery != null else null
		if found is Node3D and (found as Node3D).is_inside_tree(): return found as Node3D
	return null


func _build(name: String, coop: Node3D) -> void:
	var frame := coop.global_transform
	var outward := (frame.basis * Vector3.LEFT).normalized()
	outward.y = 0.0
	var centre := frame * DOOR_LOCAL + outward.normalized() * YARD_OUT
	var ground: Variant = _ground(centre)
	if ground == null: return          # its ground has no collision yet: next second
	centre.y = float(ground)
	var root := Node3D.new()
	root.name = "Chickens_" + name
	_game.add_child(root)
	root.global_position = centre
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var count := rng.randi_range(FLOCK.x, FLOCK.y)
	var chickens: Array = []
	for i in count:
		var chicken: Node3D = CHICKEN.new()
		chicken.name = "Chicken%d" % i
		chicken.set("yard_centre", centre)
		chicken.set("yard_radius", YARD_RADIUS)
		(chicken.get("rng") as RandomNumberGenerator).seed = hash(name) + i * 7919
		root.add_child(chicken)
		var angle := TAU * float(i) / count + rng.randf_range(-0.4, 0.4)
		var at := centre + Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(0.6, YARD_RADIUS * 0.7)
		var y: Variant = _ground(at)
		at.y = float(y) if y != null else centre.y
		chicken.global_position = at
		chickens.append(chicken)
	for chicken: Node3D in chickens: chicken.set("flock", chickens)
	var sound := AudioStreamPlayer3D.new()
	sound.name = "Clucking"
	var stream: Variant = load(SOUND)
	if stream is AudioStream:
		var looped := (stream as AudioStream).duplicate()
		if "loop" in looped: looped.set("loop", true)
		sound.stream = looped
		sound.bus = "WorldAmbience" if AudioServer.get_bus_index("WorldAmbience") >= 0 else ("Ambience" if AudioServer.get_bus_index("Ambience") >= 0 else "Master")
		sound.volume_db = SOUND_DB
		sound.unit_size = 3.0
		sound.max_distance = 35.0
		root.add_child(sound)
		sound.position = Vector3.UP * 0.4
		sound.play()
	_flocks[name] = {"coop": coop, "root": root, "chickens": chickens, "sound": sound}
	print("[chickens] %d chickens at %s, yard %s" % [count, name, centre])


func _ground(at: Vector3) -> Variant:
	var world := (_game as Node3D).get_world_3d() if _game is Node3D else get_viewport().get_world_3d()
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 6.0, at + Vector3.DOWN * 20.0, 1)
	var hit := world.direct_space_state.intersect_ray(query)
	return null if hit.is_empty() else (hit.position as Vector3).y


func _anon() -> Vector3:
	var player: Variant = _game.get("player") if is_instance_valid(_game) else null
	return (player as Node3D).global_position if player is Node3D and is_instance_valid(player) else Vector3.INF


## For tests: where each flock is and what its chickens are doing.
func debug_state() -> Dictionary:
	var out := {}
	for name: String in _flocks:
		var row: Dictionary = _flocks[name]
		var list := []
		for chicken: Variant in row.chickens:
			if is_instance_valid(chicken): list.append([(chicken as Node3D).global_position.snapped(Vector3.ONE * 0.01), (chicken as Object).get("_state")])
		out[name] = {"yard": (row.root as Node3D).global_position, "visible": (row.root as Node3D).visible, "chickens": list}
	return out
