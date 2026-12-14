extends Node3D
## One chicken (the user's model, 2026-11-27): it wanders the little yard in front of its coop,
## stops to peck the ground, looks about, now and then ruffles its wings. All of it is posed in
## code on the model's own bones (there are no animations in the file).
##
## The model faces +Z with its feet at the origin. Measured on its rig (2026-11-27), turning a bone
## about its own X: neck/head/body + = forward and down (a peck), thigh + = the leg swings forward,
## shin + = the foot comes forward, foot + = toes up; head about its Y = a look to the side;
## wing.L about its Z - = out (wing.R +).

const MODEL := "res://mods/chickens/models/chicken.scn"
const WALK_SPEED := Vector2(0.35, 0.6)      # metres a second, picked per walk
const TURN_SPEED := 5.0                      # radians a second
const STRIDE := 0.22                         # metres per full step cycle (both legs)
const GROUND_EVERY := 0.15                   # seconds between ground rays while walking
const STEP_MAX := 0.35                       # the ground may rise or fall this much at once
const POSE_RATE := 12.0                      # how fast the bones follow their targets

var yard_centre := Vector3.ZERO              # set by main.gd before it is added
var yard_radius := 4.0
var rng := RandomNumberGenerator.new()
var flock: Array = []                        # the other chickens of the coop (to keep apart)

var _skeleton: Skeleton3D
var _bones := {}                             # name -> index
var _rest := {}                              # name -> rest rotation
var _angle := {}                             # name -> current Vector3 (x, y, z) radians
var _state := "idle"
var _left := 0.0                             # seconds left in this state
var _target := Vector3.INF
var _speed := 0.45
var _phase := 0.0
var _ground_in := 0.0
var _look := 0.0
var _look_in := 0.0
var _ruffle := 0.0


func _ready() -> void:
	var model: Node3D = (load(MODEL) as PackedScene).instantiate()
	model.name = "Model"
	add_child(model)
	_skeleton = model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for name: String in ["body", "neck", "head", "tail", "thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R", "wing.L", "wing.R"]:
		var index := _skeleton.find_bone(name)
		if index < 0: continue
		_bones[name] = index
		_rest[name] = _skeleton.get_bone_rest(index).basis.get_rotation_quaternion()
		_angle[name] = Vector3.ZERO
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = 60.0
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	rotation.y = rng.randf_range(-PI, PI)
	_left = rng.randf_range(0.5, 3.0)
	_phase = rng.randf_range(0.0, TAU)


## main.gd calls this instead of _process (only while Anon is near the coop).
func step(delta: float) -> void:
	_left -= delta
	match _state:
		"walk": _walk(delta)
		"peck", "idle":
			if _left <= 0.0: _next()
	_pose(delta)


func _next() -> void:
	var roll := rng.randf()
	if roll < 0.45 and _pick_target():
		_state = "walk"
		_speed = rng.randf_range(WALK_SPEED.x, WALK_SPEED.y)
		_left = 12.0
	elif roll < 0.8:
		_state = "peck"
		_left = rng.randf_range(1.2, 3.0)
	else:
		_state = "idle"
		_left = rng.randf_range(1.0, 3.5)
		if rng.randf() < 0.3: _ruffle = 0.6


## A spot in the yard on open ground, with nothing in the way at a chicken's height.
func _pick_target() -> bool:
	var space := get_world_3d().direct_space_state
	for _try in 8:
		var angle := rng.randf_range(-PI, PI)
		var distance := sqrt(rng.randf()) * yard_radius
		var at := yard_centre + Vector3(cos(angle), 0.0, sin(angle)) * distance
		if at.distance_to(global_position) < 0.8: continue
		var ground: Variant = _ground(at, yard_centre.y)
		if ground == null: continue
		at.y = float(ground)
		var crowded := false
		for other: Variant in flock:
			if other != self and is_instance_valid(other) and (other as Node3D).global_position.distance_to(at) < 0.6: crowded = true
		if crowded: continue
		var ray := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.15, at + Vector3.UP * 0.15, 1)
		if not space.intersect_ray(ray).is_empty(): continue
		_target = at
		return true
	return false


func _walk(delta: float) -> void:
	var to := _target - global_position
	to.y = 0.0
	if to.length() < 0.08 or _left <= 0.0:
		_state = "peck" if rng.randf() < 0.6 else "idle"
		_left = rng.randf_range(1.0, 2.5)
		return
	var want := atan2(to.x, to.z)
	var diff := wrapf(want - rotation.y, -PI, PI)
	rotation.y += clampf(diff, -TURN_SPEED * delta, TURN_SPEED * delta)
	if absf(diff) > 0.35: return           # turn first, then go
	var move := minf(_speed * delta, to.length())
	global_position += to.normalized() * move
	_phase += move / STRIDE * TAU
	_ground_in -= delta
	if _ground_in <= 0.0:
		_ground_in = GROUND_EVERY
		var ground: Variant = _ground(global_position, global_position.y)
		if ground != null and absf(float(ground) - global_position.y) < STEP_MAX: global_position.y = float(ground)


## The ground under `at`: the first thing a ray down finds within reach of `near_y` (layer 1).
func _ground(at: Vector3, near_y: float) -> Variant:
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, near_y + 1.0, at.z), Vector3(at.x, near_y - 3.0, at.z), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or absf((hit.position as Vector3).y - near_y) > 1.0: return null
	return (hit.position as Vector3).y


# --- the pose ------------------------------------------------------------------------------------

func _pose(delta: float) -> void:
	var walking := _state == "walk"
	var t := Time.get_ticks_msec() / 1000.0
	var want := {}
	for name: String in _angle: want[name] = Vector3.ZERO
	if walking:
		var s := sin(_phase)
		var lift_l := maxf(0.0, cos(_phase)) * 0.5
		var lift_r := maxf(0.0, -cos(_phase)) * 0.5
		want["thigh.L"] = Vector3(0.45 * s, 0, 0)
		want["thigh.R"] = Vector3(-0.45 * s, 0, 0)
		want["shin.L"] = Vector3(lift_l, 0, 0)
		want["shin.R"] = Vector3(lift_r, 0, 0)
		want["foot.L"] = Vector3(-(0.45 * s + lift_l) * 0.8, 0, 0)
		want["foot.R"] = Vector3(-(-0.45 * s + lift_r) * 0.8, 0, 0)
		# The chicken head bob: thrust forward with each step, held back between.
		want["neck"] = Vector3(0.12 + 0.18 * sin(_phase * 2.0), 0, 0)
		want["body"] = Vector3(0.05, 0, 0.04 * sin(_phase))
	elif _state == "peck":
		# Quick dips to the ground, two or three a second, with short pauses.
		var dip := maxf(0.0, sin(t * 7.5 + float(get_instance_id() % 7)))
		dip = pow(dip, 3.0)
		want["body"] = Vector3(0.35 + 0.15 * dip, 0, 0)
		want["neck"] = Vector3(0.7 + 0.5 * dip, 0, 0)
		want["head"] = Vector3(0.35 * dip, 0, 0)
		want["tail"] = Vector3(-0.25, 0, 0)
	else:
		_look_in -= delta
		if _look_in <= 0.0:
			_look_in = rng.randf_range(0.4, 1.6)
			_look = rng.randf_range(-0.7, 0.7)
		want["head"] = Vector3(0, _look, 0)
		want["neck"] = Vector3(-0.05, 0, 0)
	if _ruffle > 0.0:
		_ruffle -= delta
		var flap := sin(_ruffle * 40.0) * 0.35
		want["wing.L"] = Vector3(0, 0, -absf(flap))
		want["wing.R"] = Vector3(0, 0, absf(flap))
		want["tail"] = (want["tail"] as Vector3) + Vector3(0.2 * flap, 0, 0)
	var rate := 1.0 - exp(-POSE_RATE * delta)
	var fast := 1.0 - exp(-POSE_RATE * 2.5 * delta)
	for name: String in _angle:
		var r := fast if (name == "neck" or name == "head") and _state == "peck" else rate
		if walking and (name.begins_with("thigh") or name.begins_with("shin") or name.begins_with("foot")): r = fast
		_angle[name] = (_angle[name] as Vector3).lerp(want[name], r)
		var a: Vector3 = _angle[name]
		var q := Quaternion(Vector3.RIGHT, a.x) * Quaternion(Vector3.UP, a.y) * Quaternion(Vector3.BACK, a.z)
		_skeleton.set_bone_pose_rotation(_bones[name], (_rest[name] as Quaternion) * q)
