extends "res://world/life/day/actions/seasonal/seasonal_step.gd"
## Follow the real porch frame in either layout. Keep two clear walking
## lanes up the middle and never reserve the same vantage for two guests.
var _bell: Node3D
var _slot := -1
var _beat := 0

func start(ctx: Dictionary) -> bool:
	if ctx.step.get("target", "") != "landmark:town_hall": return false
	_bell = ctx.tree.get_first_node_in_group("festival_bells")
	if not is_instance_valid(_bell) or not _bell.active(): return false
	reach = .83
	play_kind = "sunrise"
	beat_seconds = Vector2(6., 10.)
	if super.start(ctx): return true
	_release_view()
	return false

func destination(ctx: Dictionary, _target: String) -> Vector3:
	var anchor: Transform3D = _bell.model.global_transform
	var offset := absi(hash(str(ctx.id) + str(_bell.calendar.today())))
	var slots: Dictionary = _bell.viewers
	# Sample a staggered arc on each side of the front steps. Discard
	# signs, paths too high or low, steep slopes and enclosed places.
	var attempts := 0
	for i in 18:
		var j := (offset + 7 * i) % 18
		if slots.has(j) and is_instance_valid(slots[j].get_ref()): continue
		var flank := 1. if j % 2 == 0 else -1.
		var rank := j / 6
		var lane := (j / 2) % 3
		var spread := 2.64 + 2.12 * lane + .43 * float(rank % 2)
		var depth := 13.19 + 2.28 * rank - .55 * lane + .21 * flank
		var goal := anchor * Vector3(flank * spread, 0., depth)
		if is_instance_valid(WorldTerrain.instance):
			goal.y = WorldTerrain.instance.height_at(goal)
		if not goal.is_finite() or absf(goal.y - anchor.origin.y) > 2.4: continue
		if attempts >= 4: break
		attempts += 1
		var at: Vector3 = ctx.nav.command_floor_slot(goal, goal)
		if not at.is_finite() or at.distance_to(goal) > .39: continue
		var eye := at + Vector3.UP
		var ray := PhysicsRayQueryParameters3D.create(eye, _bell.sun.global_position, 1)
		if not ctx.actor.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): continue
		slots[j] = weakref(self)
		_slot = j
		return at
	return Vector3.INF

func allowed(_ctx: Dictionary, at: Vector3) -> bool:
	return at.is_finite() and is_instance_valid(_bell) and _bell.active()

func tick(ctx: Dictionary, delta: float) -> String:
	if not allowed(ctx, _point) or str(ctx.nav.command_owner) != "day:" + str(ctx.id): return "failed"
	if _phase == "play" and not arrived(ctx, _point, 1.55): return "failed"
	return super.tick(ctx, delta)

func arrive(ctx: Dictionary) -> void:
	ctx.nav.face_point = _bell.sun.global_position
	_beat_in = randf_range(1.7, 5.4)

func beat(ctx: Dictionary) -> void:
	_beat += 1
	var clock: Node = ctx.tree.root.get_node_or_null("TimeOfDay")
	if is_instance_valid(clock) and clock.hours >= 5.7 and clock.hours <= 6.5 and _beat % 2 == 1:
		ctx.nav.face_point = ctx.actor.global_position + clock.sun_direction() * 8.
		return
	var neighbours := WORLD.playmates(ctx.tree, ctx.actor, play_kind, 3.5)
	if not neighbours.is_empty() and _beat % 3 == 2:
		ctx.nav.face_point = neighbours[0].global_position + Vector3.UP
		if randf() < .37: WORLD.gesture(ctx.actor, "earth")
	else:
		ctx.nav.face_point = _bell.sun.global_position

func _release_view() -> void:
	if _slot < 0 or not is_instance_valid(_bell): return
	var slots: Dictionary = _bell.viewers
	if slots.has(_slot) and slots[_slot].get_ref() == self: slots.erase(_slot)
	_slot = -1

func release(ctx: Dictionary) -> void:
	_release_view()
	super.release(ctx)
