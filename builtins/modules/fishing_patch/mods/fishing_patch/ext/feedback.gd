extends "res://mods/fishing/feedback.gd"
## devanon patch 1.0.1 for Fishing 0.7.1: idle cost of a rod's feedback node (one for every rod in
## the world, used or not). CPU profile 2026-12-07 (49 ponies, town square, fast CPU): 6.1 us per
## physics tick over all rods. mod.json lists this file before ext/main.gd, so main.gd's FEEDBACK
## preload already finds this class.
## The line emits every transition, including a new cast after release.
## Let the spring and all effects finish, then wake on the next event.
## Otherwise a tiny residual bend keeps a used rod processing forever.


func _on_changed(state: String) -> void:
	set_physics_process(true)
	super(state)


func fly_fish(to: Vector3, seconds: float, into_water: bool, done: Callable) -> void:
	set_physics_process(true)
	super(to, seconds, into_water, done)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(rod) or line == null: return
	if line.state != "ready" or _bend_kick != 0.0 or absf(_bend) > 0.0000001 \
			or not _rings.is_empty() or not _fly.is_empty():
		super(delta)
		return
	_bend = 0.0
	var visual: Node3D = rod.get(&"visual")
	if is_instance_valid(visual) and visual.transform != _visual_rest: visual.transform = _visual_rest
	# _draw_cord("ready") and _reel_clicks("ready").
	if is_instance_valid(_cord): _cord.visible = false
	_last_remaining = line.remaining
	set_physics_process(false)
