extends Node
## Opt-in sampling of the actual game, including its rig, character and XR wait.
## All samples stay in memory until the run ends; screenshots are taken afterward.

const COUNTERS := {
	"mesh": Performance.PIPELINE_COMPILATIONS_MESH,
	"surface": Performance.PIPELINE_COMPILATIONS_SURFACE,
	"draw": Performance.PIPELINE_COMPILATIONS_DRAW,
	"specialization": Performance.PIPELINE_COMPILATIONS_SPECIALIZATION,
}
const CPU_SCOPES := preload("res://world/performance/cpu_profile.gd")
signal completed
var keep_open:=false
var _rows: Array[Dictionary] = []
var _start := 0
var _last := 0
var _ready_at := 0
var _duration := 30.0
var _out := "res://captures/performance/runtime.json"
var _initial_counters := {}
var _metadata := {}
var _finishing := false
var _transition_frame := false
var _physics_frames := -1


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	# --profile-no-labels: clean timings (the CPU labels add a clock read around every labelled call).
	CPU_SCOPES.enabled = "--profile-no-labels" not in OS.get_cmdline_user_args()
	_duration = clampf(float(_arg(args, "--profile-seconds", "30")), 2.0, 300.0)
	_out = _arg(args, "--profile-out", _out)
	_initial_counters = counters()
	_start = Time.get_ticks_usec()
	_last = _start
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	RenderingServer.frame_post_draw.connect(_sample)


func begin(game: Node) -> void:
	# Optional start spot and hour, to profile where a player saw low fps (Anon 2026-12-01: "i am
	# still getting subpar fps", Horseville centre at 08:00): --profile-at X,Z --profile-hour 8
	var args := OS.get_cmdline_user_args()
	var at := _arg(args, "--profile-at", "")
	if at != "" and is_instance_valid(game.player):
		var xz := at.split_floats(",")
		var ground: float = WorldTerrain.instance.height_at(Vector3(xz[0], 0.0, xz[1]))
		if is_finite(ground):
			game.player.global_position = Vector3(xz[0], ground + 1.5, xz[1])
			game.player.velocity = Vector3.ZERO
	# --profile-look X,Z: face that point (a reproducible view, e.g. the library door).
	var look := _arg(args, "--profile-look", "")
	if look != "" and is_instance_valid(game.player):
		var lz := look.split_floats(",")
		var from: Vector3 = game.player.global_position
		var dir := Vector3(lz[0] - from.x, 0.0, lz[1] - from.z)
		if dir.length() > 0.01: _look_yaw = atan2(-dir.x, -dir.z); game.player.rotation.y = _look_yaw
	var hour := _arg(args, "--profile-hour", "")
	if hour != "": get_node("/root/TimeOfDay").hours = float(hour)
	CPU_SCOPES.reset()
	# --profile-scripts (needs the engine's -d): Godot's script profiler over the measured window; the
	# engine prints its accumulated per-function table when it stops (2026-12-08 CPU pass).
	if "--profile-scripts" in OS.get_cmdline_user_args() and EngineDebugger.is_active():
		# --profile-scripts-after N: start it N seconds in, once streaming and spawning have settled.
		_start_scripts(float(_arg(OS.get_cmdline_user_args(), "--profile-scripts-after", "0")))
	_ready_at = Time.get_ticks_usec()
	_transition_frame = true
	var interface := XRServer.find_interface("OpenXR")
	var xr: bool = game.xr_active and interface != null and interface.is_initialized() and get_viewport().use_xr
	_metadata = {
		"schema": 1, "when": Time.get_datetime_string_from_system(true),
		"mode": "openxr_multiview" if xr else "desktop_mono",
		"gpu": RenderingServer.get_video_adapter_name(), "engine": Engine.get_version_info(),
		"viewport": var_to_str(get_viewport().size), "world_scale": XRServer.world_scale,
		"quality": get_node("/root/Quality").get_config(),
		"player_scene": game.player.scene_file_path,
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"loading_seconds": (_ready_at - _start) / 1000000.0,
		"counter_note": "Some Performance counters can update up to one second late; temporal correlation is approximate.",
		"timing_note": "Frame intervals include XR pacing/compositor waits. GPU/CPU values are engine viewport measurements, not transport latency.",
	}
	if xr:
		_metadata["per_eye_size"] = var_to_str(interface.get_render_target_size())
		_metadata["refresh_rate_hz"] = interface.get_display_refresh_rate()
	print("[runtime-profile] measuring %s for %.1f seconds; look around and move your hands normally" % [_metadata.mode, _duration])


## --profile-spin: after SPIN_SETTLE seconds of the measured window, turn the player 45 degrees every
## SPIN_STEP seconds (8 headings) and report draws and triangles per heading, so the heaviest view of a
## spot can be found and then measured on its own with --profile-look.
const SPIN_SETTLE := 40.0
const SPIN_STEP := 5.0
var _spin: Dictionary = {}   # heading index -> [draws, triangles] sums and count

func _spin_step(now: int) -> void:
	if _ready_at == 0: return
	var t := (now - _ready_at) / 1000000.0 - SPIN_SETTLE
	if t < 0.0: return
	var index := int(t / SPIN_STEP)
	if index >= 8: return
	var game: Node = get_parent()
	var player: Node3D = game.get("player") if game != null else null
	if player == null: return
	if not _spin.has(index):
		_spin[index] = [0.0, 0.0, 0]
		player.rotation.y = _spin_base + index * TAU / 8.0
		print("[runtime-profile] spin heading %d: yaw %.0f deg" % [index, rad_to_deg(player.rotation.y)])
	elif fmod(t, SPIN_STEP) > 1.0:   # the first second after a turn settles culling and LODs
		var row: Array = _spin[index]
		row[0] += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		row[1] += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		row[2] += 1
var _spin_base := 0.0
var _look_yaw := INF
var _view_costs_done := false
var _dump_done := false

func _sample() -> void:
	if _finishing:
		return
	var now := Time.get_ticks_usec()
	if "--profile-spin" in OS.get_cmdline_user_args(): _spin_step(now)
	# --profile-view-costs: the render profiler's "what costs in this view" (Shift+F11) once, 60 s in.
	if not _view_costs_done and _ready_at != 0 and now - _ready_at > 60000000 and "--profile-view-costs" in OS.get_cmdline_user_args():
		_view_costs_done = true
		var profiler: Node = get_parent().get_node_or_null("RenderProfiler") if get_parent() != null else null
		if profiler == null: profiler = get_tree().root.find_child("RenderProfiler", true, false)
		if profiler != null and profiler.has_method("measure_view"):
			print("[runtime-profile] view costs measured")
			profiler.measure_view()
		else: print("[runtime-profile] no RenderProfiler for view costs")
	# --profile-dump NAME: once, 50 s in, every GeometryInstance3D under the first node called NAME
	# (class, surfaces, triangles, LOD levels, visibility range, lod_bias), for render budget work.
	if not _dump_done and _ready_at != 0 and now - _ready_at > 50000000:
		var dump_name := _arg(OS.get_cmdline_user_args(), "--profile-dump", "")
		if dump_name != "":
			_dump_done = true
			var top: Node = get_tree().root.find_child(dump_name, true, false)
			print("[runtime-profile] dump %s: %s" % [dump_name, top.get_path() if top != null else "not found"])
			if top != null:
				for g: Node in top.find_children("*", "GeometryInstance3D", true, false):
					var gi := g as GeometryInstance3D
					var mesh: Mesh = (gi as MeshInstance3D).mesh if gi is MeshInstance3D else ((gi as MultiMeshInstance3D).multimesh.mesh if gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh != null else null)
					var tris := 0; var lods := 0
					if mesh != null:
						for si in mesh.get_surface_count():
							var sd: Dictionary = RenderingServer.mesh_get_surface(mesh.get_rid(), si)
							tris += int(sd.get("index_count", sd.get("vertex_count", 0))) / 3
							lods = maxi(lods, (sd.get("lods", []) as Array).size())
					print("[runtime-profile] dump %s | %s | surfaces %d | tris %d | lods %d | range %.0f-%.0f | bias %.2f | visible %s" % [
						top.get_path_to(gi), gi.get_class(), mesh.get_surface_count() if mesh != null else 0, tris, lods,
						gi.visibility_range_begin, gi.visibility_range_end, gi.lod_bias, gi.is_visible_in_tree()])
	# --profile-look: held for the first seconds (the restored save turns the player back after begin()).
	if is_finite(_look_yaw) and _ready_at != 0 and now - _ready_at < 5000000:
		var player: Node3D = get_parent().get("player") if get_parent() != null else null
		if player != null: player.rotation.y = _look_yaw
	var vp := get_viewport().get_viewport_rid()
	# Physics steps the engine ran since the last sample (GPT review 2026-12-07): frames with 0, 1 and 2 steps
	# are reported apart, so a two-step frame shows as such instead of hiding in the average.
	var physics_frames := Engine.get_physics_frames()
	var steps := 0 if _physics_frames < 0 else physics_frames - _physics_frames
	_physics_frames = physics_frames
	var row := {"steps": steps, "elapsed_s": (now - _start) / 1000000.0, "wall_ms": (now - _last) / 1000.0,
		"stage": "loading" if _ready_at == 0 else ("transition" if _transition_frame else "active"),
		"cpu_ms": RenderingServer.viewport_get_measured_render_time_cpu(vp),
		"gpu_ms": RenderingServer.viewport_get_measured_render_time_gpu(vp),
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"pipelines": counters()}
	_rows.append(row)
	_last = now
	# Keep the final loading frame in the trace, but only time complete
	# gameplay frames in the active distribution.
	if _transition_frame:
		_transition_frame = false
		_ready_at = now
	if _ready_at > 0 and now - _ready_at >= _duration * 1000000.0:
		_finishing = true
		_finish.call_deferred()


func _start_scripts(after: float) -> void:
	if after > 0.0: await get_tree().create_timer(after).timeout
	EngineDebugger.profiler_enable("scripts", true)
	print("[runtime-profile] script profiler on")


func _finish() -> void:
	if not _spin.is_empty():
		for index: int in _spin:
			var row: Array = _spin[index]
			if row[2] > 0: print("[runtime-profile] spin result heading %d yaw %.0f deg: draws %.0f, triangles %.2f M" % [index,
				rad_to_deg(_spin_base + index * TAU / 8.0), row[0] / row[2], row[1] / row[2] / 1e6])
	if "--profile-scripts" in OS.get_cmdline_user_args() and EngineDebugger.is_active():
		EngineDebugger.profiler_enable("scripts", false)
		print("[runtime-profile] script profiler off")
	var active := _rows.filter(func(row: Dictionary) -> bool: return row.stage == "active")
	var summary := {}
	for metric in ["wall_ms", "cpu_ms", "gpu_ms", "physics_ms", "process_ms", "draw_calls", "primitives"]:
		var samples: Array[float] = []
		for row in active:
			samples.append(float(row[metric]))
		summary[metric] = distribution(samples)
	for steps in [0, 1, 2]:
		var walls: Array[float] = []
		for row in active:
			if int(row.get("steps", -1)) == steps: walls.append(float(row.wall_ms))
		summary["wall_ms_%d_steps" % steps] = distribution(walls)
		summary["frames_%d_steps" % steps] = walls.size()
	var pipelines := counters()
	for key in pipelines:
		pipelines[key] -= int(_initial_counters[key])
	_metadata.merge({"summary": summary, "frames": active.size(), "pipelines_total": pipelines, "samples": _rows})
	_metadata["script_cpu_inclusive"]=CPU_SCOPES.report()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out.get_base_dir()))
	var file := FileAccess.open(_out, FileAccess.WRITE)
	if file == null:
		if keep_open or "--profile-keep-open" in OS.get_cmdline_user_args():
			push_warning("Cannot save runtime profile: " + _out)
			_resume_game()
		else:
			push_error("Cannot save runtime profile: " + _out)
			get_tree().quit(1)
		return
	file.store_string(JSON.stringify(_metadata, "\t"))
	file.close()
	print("[runtime-profile] ", summary)
	print("[runtime-profile] wrote ", _out)
	if "--profile-screenshot" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_out.get_basename() + ".png")
	if not keep_open and "--profile-keep-open" not in OS.get_cmdline_user_args():get_tree().quit()
	else:_resume_game()


func _resume_game() -> void:
	CPU_SCOPES.enabled=false
	if RenderingServer.frame_post_draw.is_connected(_sample):
		RenderingServer.frame_post_draw.disconnect(_sample)
	completed.emit()


static func counters() -> Dictionary:
	var result := {}
	for key in COUNTERS:
		result[key] = int(Performance.get_monitor(COUNTERS[key]))
	return result


static func distribution(samples: Array[float]) -> Dictionary:
	if samples.is_empty():
		return {"count": 0}
	var ordered := samples.duplicate()
	ordered.sort()
	var sum := 0.0
	var over_11 := 0
	var over_22 := 0
	for value in ordered:
		sum += value
		if value > 1000.0 / 90.0: over_11 += 1
		if value > 1000.0 / 45.0: over_22 += 1
	return {"count": ordered.size(), "mean": sum / ordered.size(),
		"p50": ordered[int((ordered.size() - 1) * 0.50)],
		"p95": ordered[int((ordered.size() - 1) * 0.95)],
		"p99": ordered[int((ordered.size() - 1) * 0.99)], "max": ordered[-1],
		"above_11_11": over_11, "above_22_22": over_22}


static func _arg(args: PackedStringArray, key: String, fallback: String) -> String:
	var index := args.find(key)
	return args[index + 1] if index >= 0 and index + 1 < args.size() else fallback
