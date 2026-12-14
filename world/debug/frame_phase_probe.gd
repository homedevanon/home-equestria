extends Node
## Diagnostic-only wall-clock boundaries, verified against Godot 4.5 main.cpp and scene_tree.cpp.
## These spans partition the frame; no average is subtracted from Performance's one-second peaks.
## Callback signals and clocks add a small measurement overhead. Deferred skeleton/transform work
## belongs to the span where Godot executes it; no span is labelled as Jolt alone.
var phase := ""
var last_us := 0
var totals: Dictionary = {}
var final: Node
var _clock: Object
var _cpu_start := -1
var _cpu_last := -1
var _cpu_totals := {}
var _per_phase := false

class EndProbe extends Node:
	var owner_probe: Node
	func _physics_process(_delta: float) -> void:
		owner_probe.mark("after_physics_callbacks")
	func _process(_delta: float) -> void:
		owner_probe.mark("after_process_callbacks")

func _ready() -> void:
	process_priority = -100000
	process_physics_priority = -100000
	final = EndProbe.new()
	final.owner_probe = self
	final.process_priority = 100000
	final.process_physics_priority = 100000
	add_child(final)
	get_tree().physics_frame.connect(_physics_signal)
	get_tree().process_frame.connect(_process_signal)
	RenderingServer.frame_pre_draw.connect(_pre_draw)
	RenderingServer.frame_post_draw.connect(_post_draw)

func _physics_signal() -> void: mark("before_physics_callbacks")
func _physics_process(_delta: float) -> void: mark("physics_callbacks")
func _process_signal() -> void: mark("before_process_callbacks")
func _process(_delta: float) -> void: mark("process_callbacks")
func _pre_draw() -> void: mark("render_frame")
func _post_draw() -> void: mark("after_render_to_next_frame")

func mark(next_phase: String) -> void:
	var now := Time.get_ticks_usec()
	if last_us > 0: totals[phase] = int(totals.get(phase, 0)) + now - last_us
	if _per_phase:
		var tick: int = _clock.call(&"thread_cpu_usec")
		if tick < _cpu_last:
			_clock = null
			_per_phase = false
		else:
			_cpu_totals[phase] = int(_cpu_totals.get(phase, 0)) + tick - _cpu_last
			_cpu_last = tick
	last_us = now
	phase = next_phase

func reset(measure_thread := false) -> void:
	totals.clear()
	_cpu_totals.clear()
	_clock = null
	if measure_thread and ClassDB.class_exists(&"FrameOwnersNative"):
		_clock = ClassDB.instantiate(&"FrameOwnersNative")
		if _clock and not _clock.has_method(&"thread_cpu_usec"): _clock = null
	# Windows GetThreadTimes advances in coarse ticks. Only compare the whole capture there.
	_per_phase = _clock != null and OS.get_name() != "Windows"
	last_us = Time.get_ticks_usec()
	if _clock:
		_cpu_start = _clock.call(&"thread_cpu_usec")
		_cpu_last = _cpu_start
		if _cpu_start < 0:
			_clock = null
			_per_phase = false

func last_thread_tick() -> int:
	return _cpu_last if _per_phase else -1

## CPU service includes polling. The difference includes blocking and preemption, not just GPU waits.
func thread_report(frames: int, wall_ms: float) -> Dictionary:
	if not _clock: return {}
	var stop: int = _cpu_last if _per_phase else _clock.call(&"thread_cpu_usec")
	if stop < _cpu_start: return {}
	var scale := 1000.0 * maxi(frames, 1)
	var cpu_ms := float(stop - _cpu_start) / scale
	var by_phase := {}
	for key: String in _cpu_totals:
		by_phase[key] = float(_cpu_totals[key]) / scale
	return {"cpu_ms": cpu_ms, "off_cpu_ms": maxf(0.0, wall_ms - cpu_ms), "phases_cpu_ms": by_phase}

func report(frames: int, include_tail := true) -> Dictionary:
	if include_tail: mark(phase)
	var result := {}
	for key: String in totals:
		result[key] = float(totals[key]) / (1000.0 * maxi(frames, 1))
	return result

func monitors() -> Dictionary:
	return {
		"physics_backend": ProjectSettings.get_setting("physics/3d/physics_engine", "DEFAULT"),
		"physics_counter_note": "Godot 4.5 built-in Jolt returns zero for all process-info monitors; zero does not mean no physics work",
		"active_physics_objects": Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
		"collision_pairs": Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS),
		"physics_islands": Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT),
		"audio_output_latency_seconds": Performance.get_monitor(Performance.AUDIO_OUTPUT_LATENCY),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"static_memory_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
		"render_thread_model": ProjectSettings.get_setting("rendering/driver/threads/thread_model", 1),
		"monitor_note": "TIME_* values are last-second peaks; audio output latency is not CPU time"}
