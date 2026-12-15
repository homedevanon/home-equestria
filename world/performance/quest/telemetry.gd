extends Node
## Headset telemetry of the standalone Quest profile (world/performance/quest_profile.gd). Made by
## Settings at boot on the headset (and in the PC proxy lab), so it covers the title screen, the
## load, the world and the way back.
##
## Two rolling files in the app's own external folder, each line flushed when written, so the
## last lines survive a kill by the system:
##   quest_perf.log  one QUEST_PERF line every 5 s: frame intervals, late frames, the engine's
##                   own times, the Meta runtime's counters (app and compositor CPU/GPU time,
##                   dropped frames), eye size, refresh rate, draws, memory.
##   quest_mem.log   one line a second from a thread: it keeps writing while the main thread
##                   loads a world, which is when memory peaks.
## The files of the session before are kept as *.prev.log. Every line also goes to the log
## (`adb logcat -s godot`), the memory lines only when memory moved.
## Nothing here names an account, a save, a mod a player installed or a file path.
const QUEST := preload("res://world/performance/quest_profile.gd")
const PERIOD := 5.0
const BUDGET_USEC := 13889          # one 72 Hz frame
const PERF_LINES := 1500            # about two hours
const MEM_LINES := 7200
const BUILTIN_IDS := ["ponyville_overhaul", "ponyville_overhaul_compat", "vr_interaction_fixes", "board_games", "board_games_compat"]

var folder := ""
var _perf: FileAccess
var _perf_lines := 0
var _started := Time.get_ticks_msec()
var _last_usec := 0
var _intervals := PackedInt32Array()
var _vp_cpu := 0.0
var _vp_gpu := 0.0
var _vp_gpu_max := 0.0
var _process_max := 0.0
var _physics_max := 0.0
var _thread: Thread
var _running := true
var _lock := Mutex.new()
var _memory := {}
var _rss_peak := 0.0
var _events: Array[String] = []
var _metrics: Object
var _metric_paths := PackedStringArray()
var _next_report := 0


func _ready() -> void:
	name = "QuestTelemetry"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1 << 20
	folder = _folder()
	_rotate("quest_perf")
	_rotate("quest_mem")
	_perf = FileAccess.open(folder.path_join("quest_perf.log"), FileAccess.WRITE)
	RenderingServer.viewport_set_measure_render_time(get_tree().root.get_viewport_rid(), true)
	# The report is timed in _process from the wall clock. A Timer catches up after a long stall
	# (a world load): it fired once per frame for many frames and wrote one line per frame.
	_next_report = Time.get_ticks_msec() + int(PERIOD * 1000.0)
	_thread = Thread.new()
	_thread.start(_memory_loop.bind(folder.path_join("quest_mem.log")))
	_write("QUEST_BOOT " + JSON.stringify(_boot_facts()))


func _exit_tree() -> void:
	_running = false
	if _thread != null and _thread.is_started(): _thread.wait_to_finish()
	_write("QUEST_END clean exit")
	if _perf != null: _perf.close()


## The app's external files folder on the headset (readable over USB without a debug build);
## the user data folder anywhere else, or when the external folder cannot be made.
static func _folder() -> String:
	var internal := OS.get_user_data_dir().path_join("quest-perf")
	if OS.has_feature("android"):
		var package := OS.get_user_data_dir().get_base_dir().get_file()
		for root: String in ["/storage/emulated/0", "/sdcard"]:
			var external := root.path_join("Android/data").path_join(package).path_join("files/quest-perf")
			if DirAccess.make_dir_recursive_absolute(external) == OK or DirAccess.dir_exists_absolute(external):
				var probe := FileAccess.open(external.path_join(".probe"), FileAccess.WRITE)
				if probe != null:
					probe.close()
					return external
	DirAccess.make_dir_recursive_absolute(internal)
	return internal


## Keeps the last session's file as NAME.prev.log, and says how that session ended.
func _rotate(stem: String) -> void:
	var path := folder.path_join(stem + ".log")
	if not FileAccess.file_exists(path): return
	if stem == "quest_perf":
		var text := FileAccess.get_file_as_string(path).strip_edges()
		var last := text.get_slice("\n", text.get_slice_count("\n") - 1)
		if not last.begins_with("QUEST_END"):
			print("[quest] the session before this one ended without a clean exit. Its last line: ", last.left(600))
	var kept := folder.path_join(stem + ".prev.log")
	if FileAccess.file_exists(kept): DirAccess.remove_absolute(kept)
	DirAccess.rename_absolute(path, kept)


func _write(line: String) -> void:
	print(line)
	if _perf == null: return
	if _perf_lines >= PERF_LINES:
		_perf.close()
		_rotate("quest_perf")
		_perf = FileAccess.open(folder.path_join("quest_perf.log"), FileAccess.WRITE)
		_perf_lines = 0
		if _perf == null: return
	_perf.store_line(line)
	_perf.flush()
	_perf_lines += 1


## A named moment in the files (world ready, XR started, ...).
func mark(what: String) -> void:
	var event := {"t": _seconds(), "event": what, "mem": _memory_copy()}
	if what == "world_ready": event["pins_live"] = _pins_live()
	_write("QUEST_EVENT " + JSON.stringify(event))


## Proof that the pinned Quality values are the ones the game reads: "6/6", or the keys that
## still give another value (the overlay did not mount, or a layer replaced Quality again).
func _pins_live() -> String:
	var quality: Node = get_tree().root.get_node_or_null("Quality")
	if quality == null or not quality.has_method("get_value"): return "no Quality"
	var pins: Dictionary = QUEST.pins()
	var wrong := PackedStringArray()
	var live := 0
	for key: String in pins:
		if not QUEST.pinned(key): continue
		live += 1
		var got: Variant = quality.call("get_value", key, null)
		if got == null or not is_equal_approx(float(got), float(pins[key][0])): wrong.append(key)
	return "%d/%d" % [live - wrong.size(), live] + ("" if wrong.is_empty() else " wrong: " + ",".join(wrong))


func _seconds() -> float:
	return snappedf((Time.get_ticks_msec() - _started) / 1000.0, 0.1)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last_usec > 0 and _intervals.size() < 4096: _intervals.append(now - _last_usec)
	_last_usec = now
	var vp := get_tree().root.get_viewport_rid()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(vp)
	_vp_cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
	_vp_gpu += gpu
	_vp_gpu_max = maxf(_vp_gpu_max, gpu)
	# The engine reports the longest process and physics frame of its last second.
	_process_max = maxf(_process_max, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	_physics_max = maxf(_physics_max, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	var ms := Time.get_ticks_msec()
	if ms >= _next_report:
		# After a stall, the next report is one period from now: never a burst of lines.
		_next_report = ms + int(PERIOD * 1000.0)
		_report()


static func _mib(bytes: float) -> float:
	return snappedf(bytes / 1048576.0, 0.1)


func _boot_facts() -> Dictionary:
	var root := get_tree().root
	var facts := {
		"build": QUEST.BUILD, "version": str(ProjectSettings.get_setting("application/config/version", "")),
		"device": OS.get_model_name(), "os": OS.get_name() + " " + OS.get_version(), "debug_engine": OS.is_debug_build(),
		"adapter": RenderingServer.get_video_adapter_name(), "renderer": RenderingServer.get_current_rendering_method(),
		"cores": OS.get_processor_count(), "ram_mib": _mib(float(OS.get_memory_info().get("physical", 0))),
		"textures": {"s3tc": RenderingServer.has_os_feature("s3tc"), "bptc": RenderingServer.has_os_feature("bptc"),
			"etc2": RenderingServer.has_os_feature("etc2"), "astc": RenderingServer.has_os_feature("astc")},
		"cuts_off": QUEST.off_list(), "overlay": QUEST.overlay_layers, "pins": QUEST.pins().size(),
		"shader_patches": QUEST.patched, "shader_patches_refused": QUEST.refused,
		"settings": {
			"foveation_level": ProjectSettings.get_setting_with_override("xr/openxr/foveation_level"),
			"foveation_dynamic": ProjectSettings.get_setting_with_override("xr/openxr/foveation_dynamic"),
			"dynamic_resolution": ProjectSettings.get_setting_with_override("xr/openxr/extensions/meta/dynamic_resolution"),
			"physics_hz": Engine.physics_ticks_per_second, "max_physics_steps": Engine.max_physics_steps_per_frame},
		"log_folder": "external" if folder.contains("/Android/data/") else "internal",
	}
	var mods: Node = root.get_node_or_null("Mods")
	if mods != null and mods.has_method("pack_rows"):
		var built_in := {}
		var others := 0
		for row: Dictionary in mods.call("pack_rows"):
			if not bool(row.get("mounted", false)): continue
			for id: String in row.get("ids", []):
				if id in BUILTIN_IDS: built_in[id] = true
				else: others += 1
		facts["layers"] = built_in.keys()
		facts["other_mod_ids"] = others
	return facts


func _viewport_facts() -> Dictionary:
	var root := get_tree().root
	return {"xr": root.use_xr, "size": [root.size.x, root.size.y], "msaa": root.msaa_3d, "aa": root.screen_space_aa,
		"scale": root.scaling_3d_scale, "bias": root.texture_mipmap_bias, "vrs": root.vrs_mode,
		"lod": root.mesh_lod_threshold, "aniso": root.anisotropic_filtering_level}


func _xr_facts() -> Dictionary:
	var iface := XRServer.find_interface("OpenXR")
	if iface == null or not iface.is_initialized(): return {}
	var size: Vector2 = iface.get_render_target_size()
	var facts := {"eye": [int(size.x), int(size.y)], "hz": snappedf(float(iface.get("display_refresh_rate")), 0.1),
		"views": iface.get_view_count()}
	if iface.has_method("get_available_display_refresh_rates"): facts["rates"] = iface.call("get_available_display_refresh_rates")
	if "render_target_size_multiplier" in iface: facts["target_multiplier"] = iface.get("render_target_size_multiplier")
	if "foveation_level" in iface: facts["foveation"] = [iface.get("foveation_level"), iface.get("foveation_dynamic")]
	return facts


## The Meta runtime's own counters (XR_META_performance_metrics through the vendors plugin):
## app and compositor CPU/GPU frame time, dropped frames, utilisation. Empty off the headset.
func _runtime_counters() -> Dictionary:
	if _metrics == null:
		if not Engine.has_singleton("OpenXRVendorPerformanceMetrics"): return {}
		_metrics = Engine.get_singleton("OpenXRVendorPerformanceMetrics")
		if _metrics == null: return {}
	if not bool(_metrics.call("is_capturing_performance_metrics")):
		_metrics.call("set_capture_performance_metrics", true)
		return {}
	if _metric_paths.is_empty(): _metric_paths = _metrics.call("get_performance_metrics_counter_paths")
	var out := {}
	for path: String in _metric_paths:
		var row: Variant = _metrics.call("query_performance_metrics_counter", path)
		if not row is Dictionary: continue
		var key := path.trim_prefix("/perfmetrics_meta/").replace("/", ".")
		for field: String in ["float_value", "uint_value"]:
			if (row as Dictionary).has(field) and (not out.has(key) or float(out[key]) == 0.0):
				out[key] = snappedf(float(row[field]), 0.01)
	return out


func _report() -> void:
	var count := _intervals.size()
	var frames := {}
	if count > 0:
		var sorted := Array(_intervals)
		sorted.sort()
		var total := 0
		var late := 0
		var very_late := 0
		for usec: int in sorted:
			total += usec
			if usec > BUDGET_USEC * 3 / 2: late += 1
			if usec > BUDGET_USEC * 5 / 2: very_late += 1
		frames = {"n": count, "fps": snappedf(count * 1e6 / maxf(total, 1.0), 0.1), "mean": snappedf(total / 1000.0 / count, 0.01),
			"p50": sorted[count / 2] / 1000.0, "p95": sorted[mini(count - 1, count * 95 / 100)] / 1000.0,
			"p99": sorted[mini(count - 1, count * 99 / 100)] / 1000.0, "max": sorted[count - 1] / 1000.0,
			# Intervals over 1.5 and over 2.5 frames of 72 Hz: one missed refresh, two or more.
			"late": late, "very_late": very_late}
	var n := maxi(count, 1)
	var line := {
		"t": _seconds(), "scene": _scene(), "frame_ms": frames,
		"engine_ms": {"viewport_cpu": snappedf(_vp_cpu / n, 0.01), "viewport_gpu": snappedf(_vp_gpu / n, 0.01),
			"viewport_gpu_max": snappedf(_vp_gpu_max, 0.01), "process_max": snappedf(_process_max, 0.1), "physics_max": snappedf(_physics_max, 0.1)},
		"runtime": _runtime_counters(), "xr": _xr_facts(), "view": _viewport_facts(),
		"draw": {"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			"prims_k": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)) / 1000,
			"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))},
		"mem": _memory_copy(),
		"engine_mib": {"texture": _mib(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)),
			"buffer": _mib(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)),
			"static": _mib(Performance.get_monitor(Performance.MEMORY_STATIC)),
			"static_peak": _mib(Performance.get_monitor(Performance.MEMORY_STATIC_MAX))},
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"world": _world_facts(),
	}
	_write("QUEST_PERF " + JSON.stringify(line))
	_intervals.clear(); _vp_cpu = 0.0; _vp_gpu = 0.0; _vp_gpu_max = 0.0; _process_max = 0.0; _physics_max = 0.0


func _scene() -> String:
	var scene := get_tree().current_scene
	return scene.scene_file_path.get_file().get_basename() if scene != null else "none"


func _world_facts() -> Dictionary:
	var out := {}
	var crowd: Node = get_tree().root.get_node_or_null("PonyCrowd")
	if crowd != null and "statistics" in crowd:
		var stats: Dictionary = crowd.get("statistics")
		for key: String in ["hero", "near", "far", "hidden", "resting"]:
			if stats.has(key): out[key] = stats[key]
	var camera := get_viewport().get_camera_3d()
	# Where in the world, to 10 m: a memory rise or a slow place can be found again.
	if camera != null: out["at"] = [int(snappedf(camera.global_position.x, 10.0)), int(snappedf(camera.global_position.y, 10.0)), int(snappedf(camera.global_position.z, 10.0))]
	var quality: Node = get_tree().root.get_node_or_null("Quality")
	if quality != null and quality.has_method("preset_name"): out["tier"] = quality.call("preset_name")
	return out


func _memory_copy() -> Dictionary:
	_lock.lock()
	var copy := _memory.duplicate()
	copy["rss_peak"] = _rss_peak
	_rss_peak = float(_memory.get("rss", 0.0))
	_lock.unlock()
	return copy


## On Android an absolute path goes through the Java file layer, which takes the size of a /proc
## file (0) as its length and reads nothing. A user:// path goes through the native file layer
## (fopen), which reads /proc. The "../" steps climb from the app's data folder to "/".
static func _proc_path(path: String) -> String:
	if not OS.has_feature("android"): return path
	return "user://" + "../".repeat(12) + path.trim_prefix("/")


static func _fields(path: String, wanted: Dictionary, out: Dictionary) -> void:
	var f := FileAccess.open(_proc_path(path), FileAccess.READ)
	if f == null: return
	for row: String in f.get_buffer(1 << 16).get_string_from_utf8().split("\n"):
		var name := row.get_slice(":", 0)
		if wanted.has(name): out[wanted[name]] = snappedf(float(row.get_slice(":", 1).strip_edges().get_slice(" ", 0)) / 1024.0, 0.1)


## One memory sample a second, in MiB. RSS and its parts are this process; `avail` is the whole
## headset (MemAvailable); `pss` (every 15 s, the figure the system's limit uses) is this process.
## These overlap: never add them together.
func _memory_loop(path: String) -> void:
	var out := FileAccess.open(path, FileAccess.WRITE)
	var lines := 0
	var tick := 0
	var printed_rss := 0.0
	var pss := 0.0
	while _running:
		var row := {}
		_fields("/proc/self/status", {"VmRSS": "rss", "RssAnon": "anon", "RssFile": "file", "RssShmem": "shmem", "VmHWM": "hwm", "VmSwap": "swap"}, row)
		_fields("/proc/meminfo", {"MemAvailable": "avail", "MemFree": "free"}, row)
		if tick % 15 == 0:
			var rollup := {}
			_fields("/proc/self/smaps_rollup", {"Pss": "pss"}, rollup)
			pss = float(rollup.get("pss", 0.0))
		row["pss"] = pss
		# The engine's own heap count: it works on every platform, also when /proc cannot be read.
		row["static"] = _mib(float(OS.get_static_memory_usage()))
		row["t"] = _seconds()
		_lock.lock()
		_memory = row
		_rss_peak = maxf(_rss_peak, float(row.get("rss", 0.0)))
		_lock.unlock()
		var text := "QUEST_MEM " + JSON.stringify(row)
		if out != null:
			if lines >= MEM_LINES:
				out.close()
				out = FileAccess.open(path, FileAccess.WRITE)
				lines = 0
			if out != null:
				out.store_line(text)
				out.flush()
				lines += 1
		var rss := float(row.get("rss", 0.0))
		# To the log only when memory moved 128 MiB, or the headset is nearly out of memory.
		if absf(rss - printed_rss) >= 128.0 or (float(row.get("avail", 99999.0)) < 500.0 and tick % 3 == 0):
			printed_rss = rss
			print(text)
		tick += 1
		OS.delay_msec(1000)
	if out != null: out.close()
