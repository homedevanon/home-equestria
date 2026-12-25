extends "res://world/life/day/actions/seasonal/seasonal_step.gd"
## A Winter Wrap Up volunteer has a civic shovel for her shift. Do not
## take a shop display, a player's shovel or an actor's occupied grip.
## All cuts come from real blade contacts through SnowPlay. Streaming
## can finish the trip to a site but never invents work done there.
const CARRY := preload("res://world/life/day/pony_snack.gd")
const TOOL := preload("res://world/inventory/assets/snow-shovel.tscn")
const BLADE := preload("res://world/seasons/snow_play/shovel.gd")
const FX := preload("res://world/seasons/snow_play/snow_fx.gd")
var _grip: Node3D
var _play: Node
var _end := Vector3.INF
var _previous := Vector3.INF
var _from := Vector3.INF
var _start := Vector3.INF
var _cuts := 0
var _sample_in := .0
var _next_sound := .0
var _pitch := 1.19
var _event: Node

func allowed(ctx: Dictionary, _at: Vector3) -> bool:
	_event = ctx.tree.get_first_node_in_group("town_calendar")
	_play = ctx.tree.get_first_node_in_group("snow_play")
	return is_instance_valid(_event) and _event.active("winter_wrap_up") and is_instance_valid(_play) \
		and _play.snow_cover() >= .08 and not _busy(ctx.actor)

func _busy(actor: Node3D) -> bool:
	return actor.has_node("PonyCarry") or actor.has_node("PonySnack") or actor.has_meta("seating") \
		or actor.get("sleeping") == true or actor.get("_held") == true

func _ground(at: Vector3) -> Vector3:
	var land := WorldTerrain.instance
	if not is_instance_valid(land) or not land.has_ground(at): return Vector3.INF
	at.y = land.height_at(at)
	return at

func _lane(ctx: Dictionary) -> Vector3:
	var forward: Vector3 = -ctx.actor.global_basis.z
	for turn: float in [.0, .62, -.62, 1.36, -1.36, 2.64]:
		var direction := forward.rotated(Vector3.UP, turn)
		var end := _ground(_start + 3.85 * direction)
		if not end.is_finite() or absf(_start.y - end.y) > .54: continue
		var check := PhysicsRayQueryParameters3D.create(_start + .51 * Vector3.UP, end + .51 * Vector3.UP, 1)
		if not ctx.actor.get_world_3d().direct_space_state.intersect_ray(check).is_empty(): continue
		var p := _ground(_start + 1.82 * direction)
		if not p.is_finite() or _play.cover_at(p) < .22 or _play.cover_at(end) < .22: continue
		var stop := _ground(_start + 2.85 * direction)
		if not stop.is_finite(): continue
		var spot: Vector3 = ctx.nav.command_floor_slot(stop, _start)
		if spot.is_finite() and spot.distance_squared_to(stop) <= .34: return spot
	return Vector3.INF

func arrive(ctx: Dictionary) -> void:
	if not allowed(ctx, _point): return
	_start = ctx.actor.global_position
	_end = _lane(ctx)
	if not _end.is_finite(): return
	_grip = CARRY.hold(ctx.actor, TOOL, Transform3D(Basis(Vector3.RIGHT, _pitch), Vector3.ZERO))
	if not is_instance_valid(_grip): return
	_grip.tool_motion = _follow_grip
	ctx.nav.go_to(_end, ctx.nav.Gait.WALK, false)

func _follow_grip(delta: float) -> void:
	if not is_instance_valid(_grip) or not is_instance_valid(_play) or _grip.is_queued_for_deletion(): return
	if not is_instance_valid(_event) or not is_instance_valid(_grip.mare): return
	_sample_in -= delta
	_next_sound -= delta
	var pitch := _pitch
	if _sample_in <= .0:
		_sample_in = .08
		if _grip.mare.get("_held") == true or not _event.active("winter_wrap_up"):
			_previous = Vector3.INF
			return
		var tip: Vector3 = _grip.global_transform * (_grip.offset * BLADE.EDGE)
		var ground := _ground(tip)
		if not ground.is_finite(): _previous = Vector3.INF; return
		var gap := _grip.global_position.y - ground.y - .035
		# The lip is the pivot. Keep the handle length fixed on a slope.
		pitch = acos(clampf(gap / BLADE.EDGE.length(), .12, .994)) - atan2(-BLADE.EDGE.z, -BLADE.EDGE.y)
		var current: Vector3 = _grip.mare.global_position
		if tipped_through_wall(tip):
			_previous = Vector3.INF
			_from = current
			return
		if absf(tip.y - ground.y) > .145 or not _from.is_finite() or current.distance_squared_to(_from) > 1.44:
			_previous = Vector3.INF
		elif _previous.is_finite() and _previous.distance_squared_to(ground) <= .64 and current.distance_squared_to(_from) > .0016:
			if _play.clear_snow(_previous, ground):
				_cuts += 1
				if _next_sound <= 0.:
					_next_sound = .39
					FX.puff(_play, ground+Vector3.UP*.076, .62, _play.effects_level())
					FX.sound(_grip,"snow_play_scoop",ground)
		_previous = ground if absf(tip.y - ground.y) <= .145 else Vector3.INF
		_from = current
		_pitch = pitch
	var angle: float = move_toward(_grip.offset.basis.get_euler().x, _pitch, 3.3 * delta)
	_grip.offset = Transform3D(Basis(Vector3.RIGHT, angle), Vector3.ZERO)

func tipped_through_wall(edge: Vector3) -> bool:
	var line := PhysicsRayQueryParameters3D.create(_grip.global_position, edge + Vector3.UP * .065, 1)
	line.hit_back_faces = true
	return not _grip.get_world_3d().direct_space_state.intersect_ray(line).is_empty()

func tick(ctx: Dictionary, delta: float) -> String:
	if not is_instance_valid(_event) or not _event.active("winter_wrap_up"): return "failed"
	if _phase == "travel": return super.tick(ctx, delta)
	if not is_instance_valid(_grip) or _grip.is_queued_for_deletion() or not is_instance_valid(_play): return "failed"
	if ctx.nav.command_owner != "day:" + str(ctx.id) or ctx.actor.get("_held") == true: return "failed"
	seconds += delta
	if seconds > 14. or ctx.nav.state in [ctx.nav.State.UNREACHABLE, ctx.nav.State.BLOCKED]: return "failed"
	if arrived(ctx, _end, .52) or ctx.nav.state == ctx.nav.State.ARRIVED:
		return "done" if _cuts > 1 and arrived(ctx, _end, .72) else "failed"
	return "running"

func release(ctx: Dictionary) -> void:
	if is_instance_valid(_grip):
		_grip.tool_motion = Callable()
		_grip.queue_free()
		_grip = null
	super.release(ctx)
