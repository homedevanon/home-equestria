extends Node3D
## Held snow shovel. The D grip is the scene origin. The same steel edge
## contacts the terrain during a desktop push or a tracked hand movement.
const USE := preload("res://world/cooking/cooking_input.gd")
const FX := preload("res://world/seasons/snow_play/snow_fx.gd")
const SHAPE := preload("res://world/props/seasons/snow_blade.res")
const EDGE := Vector3(0., -1.42, -.104)
const TICK := .06
const IDLE := .42
var _last := Vector3.INF
var _active := false
var _start := 0
var _sound_at := 0
var _pressed := false
var _timer: Timer
var strokes := 0

func _enter_tree() -> void:
	# A direct sale reparents the shelf body. The collision child follows
	# the visual until the inventory adopts it and normalizes their order.
	_attach.call_deferred()

func _attach() -> void:
	if not is_inside_tree() or _timer != null: return
	# Neither a catalogue preview nor unsold stock should receive player input.
	if not get_parent() is RigidBody3D or get_parent().get_meta("for_sale", false): return
	for shape: CollisionShape3D in get_parent().find_children("*", "CollisionShape3D", false, false):
		configure_body(get_parent(), shape)
		break
	add_to_group("mechanics_station_nodes")
	_timer = Timer.new()
	_timer.wait_time = IDLE
	_timer.timeout.connect(_sample)
	add_child(_timer)
	_timer.start()

func configure_body(_body: RigidBody3D, collision: CollisionShape3D) -> void:
	collision.shape = SHAPE
	collision.position = Vector3.ZERO

func _side(ui: Node) -> String:
	if not is_instance_valid(ui) or not is_visible_in_tree(): return ""
	var tool := get_parent()
	if not is_instance_valid(tool) or tool.is_queued_for_deletion() or tool.get_meta("for_sale", false): return ""
	for side: String in ui.held:
		if ui.held[side] == tool: return side
	return ""

func _face(camera: Node3D) -> Basis:
	var front := -camera.global_basis.z
	front.y = 0.
	if front.length_squared() < .001: front = Vector3.UP.cross(camera.global_basis.x)
	return Basis.looking_at(front.normalized())

func _ahead(camera: Node3D, reach: float) -> Vector3:
	var land := WorldTerrain.instance
	if not is_instance_valid(land): return Vector3.INF
	var p := camera.global_position + _face(camera) * Vector3(.111, 0., -reach)
	if not land.has_ground(p): return Vector3.INF
	p.y = land.height_at(p)
	var lift := camera.global_position.y - p.y
	return p if p.is_finite() and lift >= .37 and lift < 2.45 else Vector3.INF

func _can_reach(ui: Node, at: Vector3) -> bool:
	if not at.is_finite() or not is_instance_valid(ui.camera): return false
	var eye: Vector3 = ui.camera.global_position
	if eye.distance_squared_to(at) > 7.7: return false
	var q := PhysicsRayQueryParameters3D.create(eye, at + .085 * Vector3.UP, 1)
	var skip: Array[RID] = [(get_parent() as RigidBody3D).get_rid()]
	if ui.player_body is CollisionObject3D: skip.append(ui.player_body.get_rid())
	q.exclude = skip
	q.hit_back_faces = true
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func station_hint(ui: Node, side: String) -> Dictionary:
	if side != "desktop" or _side(ui) != side: return {}
	var state := get_tree().get_first_node_in_group("season_state")
	if not is_instance_valid(state) or state.snow_cover() < .08: return {}
	var at := _ahead(ui.camera, 1.16)
	if not at.is_finite(): return {}
	return {"target":self, "point":at, "text":"Hold and push · Shovel snow", "outline":null}

func station_use(ui: Node, side: String, down: bool) -> bool:
	if side != "desktop": return false
	if not down:
		var had := _pressed
		_pressed = false
		_active = false
		_last = Vector3.INF
		return had
	if station_hint(ui, side).is_empty(): return false
	_last = Vector3.INF
	_pressed = true
	_active = true
	_start = Engine.get_physics_frames()
	_timer.start(TICK)
	return true

func _seconds() -> float:
	return float(Engine.get_physics_frames() - _start) / Engine.physics_ticks_per_second

## The briefcase owns the hand. The station supplies a target only while
## the button is down. The actual settled pose drives the blade samples.
func station_item_pose(ui: Node, tool: Node3D, base: Transform3D) -> Transform3D:
	if not _active or tool != get_parent(): return base
	var seconds := _seconds()
	var push := smoothstep(.20, .72, seconds)
	var tip := _ahead(ui.camera, lerpf(.967, 1.56, push))
	if not tip.is_finite(): return base
	var angle := lerpf(.48, .793, push)
	var facing := _face(ui.camera) * Basis(Vector3.RIGHT, angle)
	var goal := Transform3D(facing, tip + Vector3.UP * .018 - facing * EDGE)
	return base.interpolate_with(goal, smoothstep(.0, .22, seconds))

func _sample() -> void:
	var play := get_tree().get_first_node_in_group(&"snow_play")
	var ui: Node = play.ui() if is_instance_valid(play) and play.active() else null
	var side := _side(ui)
	var working := not side.is_empty() and (side != "desktop" or _active)
	if not working or not USE.allowed(ui):
		_timer.wait_time = IDLE
		_last = Vector3.INF
		_active = false
		return
	_timer.wait_time = TICK
	if side == "desktop" and _seconds() < .2: return
	var at := global_transform * EDGE
	var land := WorldTerrain.instance
	if not is_instance_valid(land) or not land.has_ground(at):
		_last = Vector3.INF
		return
	var floor_y := land.height_at(at)
	if absf(at.y - floor_y) > .14:
		_last = Vector3.INF
		return
	at.y = floor_y
	if not _can_reach(ui, at):
		_last = Vector3.INF
		return
	if not _last.is_finite():
		_last = at
		if side != "desktop": return
	var previous := _last
	var dist := previous.distance_to(at)
	if dist > 1.25:
		_last = at
		return
	if dist < .075 and (side != "desktop" or _seconds() > .31): return
	_last = at
	if not play.clear_snow(previous, at): return
	strokes += 1
	var now := Time.get_ticks_msec()
	if now < _sound_at: return
	_sound_at = now + 280
	FX.puff(play, at + Vector3.UP * .078, .71, play.effects_level())
	FX.sound(self, "snow_play_scoop", at)
	if side != "desktop" and ui.has_method("_haptic"): ui._haptic(side)
