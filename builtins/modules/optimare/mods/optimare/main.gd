extends Node
## Optimare: performance report (modChad). Read-only: it changes nothing in the game.
## Ctrl+Alt+V in a world: measures for 3 seconds, then prints the report and writes
##   user://vram_report.txt.
## Ctrl+Alt+P: physics probe (see the bottom of this file): which groups of scripts the physics
##   step and main thread spend their time on. Writes user://physics_probe.txt.
## Game textures (1.5.0; copies dropped in 1.5.1 because game 0.3.3.4 compresses these itself.
##   The code stays but does nothing without mods/optimare/game_tex/manifest.json):
##   ~215 of the game's own material textures shipped uncompressed (RGB8/RGBA8,
##   ~1 GB of video memory if all were loaded). tools/game_textures.gd makes S3TC copies (DXT1/DXT5,
##   BC5 for StandardMaterial normal maps, with mipmaps) from the game's own pck. Masks and any
##   texture a game script names are left alone (scripts may read their pixels). Loose texture files
##   are swapped as they load (a resource loader in front of Godot's, so nothing is loaded twice);
##   textures embedded in scenes are swapped in their materials as the scenes enter the tree. Each
##   copy is only used if the game file it came from is still the same size, so a game update or a
##   mod replacing that file just turns the copy off.
## unfplap request scan (1.5.0): unfplap checks every mare twice a second for a request (bed search,
##   pose checks, ~7 ms in one frame). While no unfplap mare is within 12 m (the sleep distance),
##   Optimare holds that scan, so only mares that near can come and ask. It runs again once one is.
## Mod pony fix (1.5.1): game 0.3.3.4 builds ponies on a native PonyLocomotionCore node, and
##   background_pony.gd now needs it. Mod ponies made before (apogee, dazzlings_ponified, anonfilly,
##   ...) still use CharacterBody3D, so the script can't attach and the navigator logs
##   "pony has no profile" every physics step. At startup Optimare finds mod scenes like that (text
##   .tscn under res://mods/ whose root is a CharacterBody3D running background_pony.gd or a script
##   extending it) and changes the root type in the loaded scene, in memory only; the mods' files
##   are untouched. Only when the game has PonyLocomotionCore.
## Invisible pony debug (1.5.2): game 0.3.3.4 ponies turn invisible at any distance and come
##   back later (a game bug, also on a clean install). Ctrl+Alt+Shift+V (1.5.4; Ctrl+Alt+I was taken by the game's inventory) writes every pony within 20 m to
##   the log and user://pony_inspect.txt: tier, which body shows (rig / merged far mesh / impostor),
##   each mesh's visibility, layers, visibility range, transparency and where its bounds sit
##   relative to her. Ctrl+Alt+O turns the main view's occlusion culling off and on (house shells
##   become occluders; a wrong one hides whatever is behind it). Both only act when pressed.
## Invisible pony workaround (1.5.5): the crowd (world/characters/crowd/pony_crowd.gd) hides each
##   pony's model pivot while she's outside the camera's view. Since 0.3.3.4 that test runs in native
##   code (FrameOwnersNative, libpony_solver) and hides ponies in plain view without showing them
##   again; the pony inspect showed every mesh hidden on HERO/NEAR ponies with no far mesh or
##   impostor. pony_crowd.gd still has its script version of the same test and uses it when its
##   static `_frame_native` is null, so Optimare sets that to null (in memory; the game's files are
##   untouched). Ctrl+Alt+Shift+O switches native / script to compare.
## Timing (1.4.1): Godot's TIME_PROCESS / TIME_PHYSICS_PROCESS monitors hold the WORST step of
##   the last second and update once a second, so they can't give averages. Two clock nodes
##   bracket every other node instead: one with the lowest process priority runs first, one with
##   the highest runs last. Last minus first = all nodes' _process (or _physics_process) work that
##   step; the gap from the last physics step's end to the next step (or the frame's _process) is
##   the engine's physics (simulation, navigation, signals). Averaged over every step and frame.
## Ctrl+Alt+H: stutter log on / off. While on, every frame that takes over twice the recent
##   average (and over 25 ms) is written to user://stutter_log.txt with the scenes added that frame.
## Sections:
## - Where and when: position, zone, time of day, preset, so runs can be compared.
## - Frame: average and worst frame time, GPU time vs main-thread (CPU) time, the render thread's
##   CPU time, the physics step (scripts' _physics_process + physics engine) per step and per
##   frame, and draw calls / objects / triangles for the main view vs the shadow pass.
## - Memory: the renderer's totals (exact), terrain regions x the per-region cost world_terrain.gd
##   states, shadow maps and screen size.
## - Textures used by materials: by folder, the 30 biggest, and every uncompressed one with what
##   compressing it would save. ESTIMATES from width x height x bytes per pixel (+1/3 mipmaps):
##   Godot 4.5 gives scripts no per-texture byte count.
## - Meshes: memory by tree place (each mesh counted once, every mesh even hidden ones), then
##   triangles actually drawn: visible in the tree and inside their visibility range (any
##   direction: the camera's view isn't checked), with shadow casters counted separately.
## - Materials, lights, scripts that run every frame, physics and node counts, and a per-mod
##   breakdown.
## unfplap (only when it is installed; 1.3.0):
## - Sleep: twice a second, every mare whose unfplap act is idle (not in an act, not handing over
##   to another body) and more than 12 m from the camera has her unfplap per-frame work paused:
##   her runtime, anatomy controller, teat jiggle and fluid. Within 10 m it all runs again, with
##   the process flags it had (or that unfplap gave it while paused). unfplap's own files are
##   untouched; if it turns a paused node back on, the next scan pauses it again.
## - Textures: unfplap's three 2048x2048 player anatomy textures ship uncompressed (64 MB of video
##   memory). Compressed copies (tools/unfplap_textures.gd, ~11 MB) take over those paths at
##   startup, so unfplap's own load() gets them.

const OUT := "user://vram_report.txt"
const STUTTER_OUT := "user://stutter_log.txt"
const MB := 1048576.0
const MEASURE_SECONDS := 3.0
const STUTTER_FLOOR_MS := 25.0   # never log frames faster than this
const STUTTER_RATIO := 2.0       # log frames over this many times the recent average

var _measuring := 0.0
var _samples: Array = []          # [frame ms, cpu ms, gpu ms, draws vis, draws shadow, objects vis, objects shadow, prims vis, prims shadow]
var _stutter := false
var _stutter_file: FileAccess
var _added: PackedStringArray = []
var _avg_ms := 0.0               # running average frame time for the stutter log
var _tris_cache := {}             # mesh instance id -> [triangles, estimated bytes]

const UNFPLAP_RUNTIME := "res://mods/unfplap/runtime.gd"
const UNFPLAP_GROUP := "unfplap_pony"           # unfplap runtime.gd RUNTIME_GROUP
const UNFPLAP_CONTROLLER := "res://mods/unfplap/anatomy/controller.gd"
const UNFPLAP_TEX := {
	"res://mods/unfplap/assets/anatomy/anon/anon_part_albedo.png": "res://mods/optimare/unfplap/anon_part_albedo.res",
	"res://mods/unfplap/assets/anatomy/anon/anon_part_ao.png": "res://mods/optimare/unfplap/anon_part_ao.res",
	"res://mods/unfplap/assets/anatomy/anon/anon_part_nrm.png": "res://mods/optimare/unfplap/anon_part_nrm.res"}
const SLEEP_AT_M := 12.0      # an idle mare further than this sleeps
const WAKE_AT_M := 10.0       # and wakes again within this (the gap stops flip-flopping at the edge)
const SCAN_S := 0.5
const FIND_S := 10.0          # refresh the per-pony jiggle cache
var _kept_tex: Array = []     # keeps the taken-over textures alive in the resource cache
var _textures_swapped := 0
var _paused := {}             # node instance id -> [node, had process, had physics process]
var _sleeping := {}           # runtime instance id -> true
const CONTROLLERS := &"_optimare_controllers"
var _scan_timer: Timer
var _jiggles := {}            # pony instance id -> teat jiggle node (or null)
var _find_left := 0.0

const GAME_TEX := "res://mods/optimare/game_tex/manifest.json"
const SCAN_HOLD_M := SLEEP_AT_M   # same as sleep: only mares near enough to be awake can ask
const UNFPLAP_WORLD_GROUP := "unfplap_world"
var _tex_loader: _TexLoader = null
var _sub_tex := {}                 # embedded texture path -> manifest entry
var _sub_loaded := {}              # embedded texture path -> our copy (shared)
var _seen_mats := {}
var _tex_swapped := 0
var _tex_skipped := {}             # paths whose game file changed
var _initiation: Node = null
var _scan_held := false

const BG_PONY := "res://world/characters/background/background_pony.gd"
const PONY_CORE := "PonyLocomotionCore"
var _pony_scenes: Array = []       # patched mod pony scenes, kept loaded so the patch stays

const CROWD_SCRIPT := "res://world/characters/crowd/pony_crowd.gd"
var _crowd_script: Script = null    # kept loaded so its statics (and our change) stay
var _crowd_native: Object = null    # the game's FrameOwnersNative, kept to switch back
var _crowd_fix := false

const PROBE_OUT := "user://physics_probe.txt"
const PROBE_SCAN_WAIT_S := 2.0   # the node scan hitches; let it pass before measuring
const PROBE_BASE_S := 1.0        # baseline re-measured before every group
const PROBE_SETTLE_S := 0.3
const PROBE_MEASURE_S := 2.0
var _probing := false

# Clocks (1.4.1): see the header.
const CLOCK_PRIORITY := 1000000000
var _clock_first: Node = null
var _clock_last: Node = null
var _clock_result := {}
var _c_step_start := 0
var _c_proc_start := 0
var _c_last_end := 0
var _c_after_step := false
var _c_last_frame := 0
var _c_phys := 0.0; var _c_steps := 0
var _c_engine := 0.0
var _c_proc := 0.0
var _c_frame := 0.0; var _c_frames := 0


class _Clock extends Node:
	var on_process: Callable
	var on_physics: Callable
	func _process(_d: float) -> void: on_process.call()
	func _physics_process(_d: float) -> void: on_physics.call()


func _make_clocks() -> void:
	_clock_first = _Clock.new()
	_clock_first.name = "OptimareClockFirst"
	_clock_first.process_priority = -CLOCK_PRIORITY
	_clock_first.process_physics_priority = -CLOCK_PRIORITY
	_clock_first.on_process = _on_frame_start
	_clock_first.on_physics = _on_step_start
	_clock_last = _Clock.new()
	_clock_last.name = "OptimareClockLast"
	_clock_last.process_priority = CLOCK_PRIORITY
	_clock_last.process_physics_priority = CLOCK_PRIORITY
	_clock_last.on_process = _on_frame_end
	_clock_last.on_physics = _on_step_end
	for c: Node in [_clock_first, _clock_last]:
		c.process_mode = Node.PROCESS_MODE_ALWAYS
		c.set_process(false); c.set_physics_process(false)
		add_child(c)


func _clock_start() -> void:
	if _clock_first == null: _make_clocks()
	_c_step_start = 0; _c_proc_start = 0; _c_last_end = 0; _c_after_step = false; _c_last_frame = 0
	_c_phys = 0.0; _c_steps = 0; _c_engine = 0.0; _c_proc = 0.0; _c_frame = 0.0; _c_frames = 0
	for c: Node in [_clock_first, _clock_last]:
		c.set_process(true); c.set_physics_process(true)


func _clock_stop() -> void:
	for c: Node in [_clock_first, _clock_last]:
		if c != null: c.set_process(false); c.set_physics_process(false)


## Averages in ms since _clock_start(): frame, proc (per frame), phys_step, phys_frame,
## engine_frame, steps (per frame), frames.
func _clock_read() -> Dictionary:
	var f := maxf(1.0, float(_c_frames))
	return {"frames": _c_frames, "frame": _c_frame / f / 1000.0, "proc": _c_proc / f / 1000.0,
		"phys_step": _c_phys / maxf(1.0, float(_c_steps)) / 1000.0, "phys_frame": _c_phys / f / 1000.0,
		"engine_frame": _c_engine / f / 1000.0, "steps": float(_c_steps) / f}


func _on_step_start() -> void:
	var t := Time.get_ticks_usec()
	if _c_after_step: _c_engine += t - _c_last_end   # the previous step's simulation, same frame
	_c_after_step = false
	_c_step_start = t


func _on_step_end() -> void:
	var t := Time.get_ticks_usec()
	if _c_step_start == 0: return
	_c_phys += t - _c_step_start; _c_steps += 1
	_c_last_end = t; _c_after_step = true


func _on_frame_start() -> void:
	var t := Time.get_ticks_usec()
	if _c_after_step: _c_engine += t - _c_last_end   # the frame's last physics step's simulation
	_c_after_step = false
	if _c_last_frame > 0:
		_c_frame += t - _c_last_frame; _c_frames += 1
	_c_last_frame = t
	_c_proc_start = t


func _on_frame_end() -> void:
	if _c_proc_start == 0 or _c_last_frame == 0: return
	if _c_frames > 0: _c_proc += Time.get_ticks_usec() - _c_proc_start


func _ready() -> void:
	set_process(false)
	_setup_game_textures()
	_fix_mod_ponies()
	# This game has native crowd visibility. Keep the 0.3.3.4 script fallback
	# available via Ctrl+Alt+Shift+O without turning it on every time we boot.
	# A loose source file in the editor says nothing about whether a mod
	# is live. Also support an entry switched on after we started.
	Mods.child_entered_tree.connect(_optional_entry)
	if Mods.is_active("unfplap"): _start_scan()


# ---------------------------------------------------------------- unfplap

func _optional_entry(node: Node) -> void:
	if node.name == &"unfplap": _start_scan()


func _start_scan() -> void:
	if _scan_timer != null or not ResourceLoader.exists(UNFPLAP_RUNTIME): return
	_scan_timer = Timer.new()
	_take_over_unfplap_textures()
	Mods.on_node(UNFPLAP_CONTROLLER, _track_controller)
	_scan_timer.wait_time = SCAN_S
	_scan_timer.autostart = true
	_scan_timer.timeout.connect(_scan_unfplap)
	add_child(_scan_timer)


func _track_controller(node: Node) -> void:
	if not node.is_in_group(CONTROLLERS): node.add_to_group(CONTROLLERS)


func _take_over_unfplap_textures() -> void:
	for src: String in UNFPLAP_TEX:
		var ours: String = UNFPLAP_TEX[src]
		if not ResourceLoader.exists(src) or not ResourceLoader.exists(ours): continue
		var tex: Resource = load(ours)
		if tex == null: continue
		tex.take_over_path(src)
		_kept_tex.append(tex)
		_textures_swapped += 1
	if _textures_swapped > 0: print("[optimare] unfplap: %d anatomy textures replaced with compressed copies" % _textures_swapped)


func _scan_unfplap() -> void:
	if _probing: return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var at := cam.global_position
	_find_left -= SCAN_S
	var refind := _find_left <= 0.0
	if refind:
		_find_left = FIND_S
		_jiggles.clear()
	# Script watchers catch renamed siblings and controllers added on later
	# world loads. Empty groups cost no scene walk.
	var controllers := {}
	for c: Node in get_tree().get_nodes_in_group(CONTROLLERS):
		var p: Variant = c.get("pony")
		if is_instance_valid(p) and p is Node: controllers[p.get_instance_id()] = c
	var live := {}
	var nearest := INF
	for rt: Node in get_tree().get_nodes_in_group(UNFPLAP_GROUP):
		var pony: Variant = rt.get("pony")
		if not pony is Node3D or not is_instance_valid(pony): continue
		var id := rt.get_instance_id()
		live[id] = true
		nearest = minf(nearest, (pony as Node3D).global_position.distance_to(at))
		var busy := false
		var act: Variant = rt.get("act")
		if act != null:
			busy = int(act.get("state")) != 0   # unfplap shared/act_state.gd State.IDLE == 0
			if not busy and act.has_method("suspended"): busy = bool(act.call("suspended"))
		var d := (pony as Node3D).global_position.distance_to(at)
		var asleep := _sleeping.has(id)
		var sleep := not busy and d > (WAKE_AT_M if asleep else SLEEP_AT_M)
		if not sleep and not asleep: continue
		var pid := (pony as Node).get_instance_id()
		if not _jiggles.has(pid): _jiggles[pid] = (pony as Node).find_child("UnfplapAnatomyTeatJiggle", true, false)
		var nodes: Array = [rt, controllers.get(pid), _jiggles[pid], (pony as Node).get_node_or_null("UnfplapAnatomyFluid")]
		nodes.append_array(rt.find_children("*", "", true, false))   # its services (readiness, ...)
		if sleep:
			_sleeping[id] = true
			for n: Variant in nodes:
				if n is Node and is_instance_valid(n): _pause(n)
		else:
			_sleeping.erase(id)
			for n: Variant in nodes:
				if n is Node and is_instance_valid(n): _resume(n)
	_hold_scan(nearest > SCAN_HOLD_M)
	for id: Variant in _sleeping.keys():
		if not live.has(id): _sleeping.erase(id)
	for id: Variant in _paused.keys():
		if not is_instance_valid(_paused[id][0]): _paused.erase(id)


## unfplap initiation/api.gd adds delta to _scan_clock every frame and scans at 0.5 s; a large
## negative value holds it, 0 lets it run again within half a second.
func _hold_scan(hold: bool) -> void:
	if not is_instance_valid(_initiation):
		_initiation = null
		for n: Node in get_tree().get_nodes_in_group(UNFPLAP_WORLD_GROUP):
			if n.name == "UnfplapInitiation": _initiation = n; break
		if _initiation == null or not ("_scan_clock" in _initiation): _initiation = null; _scan_held = false; return
	if hold:
		_initiation.set("_scan_clock", -1.0e9)
	elif _scan_held or float(_initiation.get("_scan_clock")) < -1.0:
		_initiation.set("_scan_clock", 0.0)
	_scan_held = hold


func _pause(n: Node) -> void:
	var id := n.get_instance_id()
	if _paused.has(id):
		# unfplap turned it back on while paused: remember that it wants it, then pause again.
		if n.is_processing(): _paused[id][1] = true
		if n.is_physics_processing(): _paused[id][2] = true
	else:
		_paused[id] = [n, n.is_processing(), n.is_physics_processing()]
	n.set_process(false)
	n.set_physics_process(false)


func _resume(n: Node) -> void:
	var id := n.get_instance_id()
	if not _paused.has(id): return
	var rec: Array = _paused[id]
	_paused.erase(id)
	n.set_process(bool(rec[1]))
	n.set_physics_process(bool(rec[2]))


func _unfplap_line(lines: PackedStringArray) -> void:
	if _crowd_script != null:
		lines.append("CROWD view test: %s" % ("script (Optimare workaround for invisible ponies)" if _crowd_fix else "native"))
	if not _pony_scenes.is_empty():
		lines.append("MOD PONIES moved to %s: %s" % [PONY_CORE, ", ".join(_pony_scenes.map(func(ps: PackedScene) -> String: return ps.resource_path.trim_prefix("res://mods/")))])
	if _tex_loader != null:
		lines.append("GAME TEXTURES: %d compressed copies in use (%d loose files, %d embedded in scenes), %d turned off because the game file changed" % [_tex_loader.used + _tex_swapped, _tex_loader.used, _tex_swapped, _tex_skipped.size() + _tex_loader.skipped])
	if _scan_timer == null: return
	lines.append("UNFPLAP request scan: %s" % ("held (no mare within %.0f m)" % SCAN_HOLD_M if _scan_held else "running"))
	var total := get_tree().get_nodes_in_group(UNFPLAP_GROUP).size()
	lines.append("UNFPLAP: %d mares, %d asleep (idle and over %.0f m away; wake within %.0f m); %d of %d anatomy textures compressed" % [total, _sleeping.size(), SLEEP_AT_M, WAKE_AT_M, _textures_swapped, UNFPLAP_TEX.size()])


## _input, not _unhandled_key_input (1.5.3): the game opens its inventory on I before unhandled
## input reaches mods, so Ctrl+Alt+I never got here. Only Ctrl+Alt combos are taken.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not key.ctrl_pressed or not key.alt_pressed: return
	if key.physical_keycode == KEY_V and key.shift_pressed:
		_inspect_ponies()   # 1.5.4: was Ctrl+Alt+I, which the game takes for its inventory first
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_V:
		_start_report()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_H:
		_toggle_stutter()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_P:
		_start_probe()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_O and key.shift_pressed:
		_set_crowd_fix(not _crowd_fix)
		_say("Crowd view test: %s" % ("script (Optimare workaround)" if _crowd_fix else "native (the game's own)"))
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_O:
		var vp := get_viewport()
		vp.use_occlusion_culling = not vp.use_occlusion_culling
		_say("Occlusion culling %s (%d occluders in the world)" % ["ON" if vp.use_occlusion_culling else "OFF", get_tree().root.find_children("*", "OccluderInstance3D", true, false).size()])
		get_viewport().set_input_as_handled()


func _say(text: String) -> void:
	print("[optimare] ", text)
	if has_node("/root/Settings"): get_node("/root/Settings").set("message", text)


func _start_report() -> void:
	if _measuring > 0.0 or _probing: return
	_samples.clear()
	_clock_start()
	_measuring = MEASURE_SECONDS
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	set_process(true)
	_say("Measuring for %d seconds..." % int(MEASURE_SECONDS))


func _toggle_stutter() -> void:
	_stutter = not _stutter
	if _stutter:
		_stutter_file = FileAccess.open(STUTTER_OUT, FileAccess.WRITE)
		if _stutter_file != null:
			_stutter_file.store_line("Stutter log  %s  game %s  (frames over %.0fx the recent average and over %.0f ms)" % [Time.get_datetime_string_from_system(), ProjectSettings.get_setting("application/config/version", ""), STUTTER_RATIO, STUTTER_FLOOR_MS])
			_stutter_file.store_line("time  frame ms  (average ms)  position  scenes added that frame")
		_avg_ms = 0.0
		if not get_tree().node_added.is_connected(_on_node_added): get_tree().node_added.connect(_on_node_added)
		set_process(true)
		_say("Stutter log on: " + ProjectSettings.globalize_path(STUTTER_OUT))
	else:
		if get_tree().node_added.is_connected(_on_node_added): get_tree().node_added.disconnect(_on_node_added)
		if _stutter_file != null: _stutter_file.close(); _stutter_file = null
		if _measuring <= 0.0: set_process(false)
		_say("Stutter log off")


func _on_node_added(node: Node) -> void:
	if node.scene_file_path.is_empty() or _added.size() >= 12: return
	_added.append(node.scene_file_path.trim_prefix("res://"))


func _process(delta: float) -> void:
	var ms := delta * 1000.0
	if _stutter:
		if _avg_ms <= 0.0: _avg_ms = ms
		if ms > STUTTER_FLOOR_MS and ms > _avg_ms * STUTTER_RATIO and _stutter_file != null:
			var cam := get_viewport().get_camera_3d()
			var pos := cam.global_position if cam != null else Vector3.ZERO
			_stutter_file.store_line("%s  %6.1f  (%5.1f)  (%.0f, %.0f, %.0f)  %s" % [Time.get_time_string_from_system(), ms, _avg_ms, pos.x, pos.y, pos.z, ", ".join(_added) if not _added.is_empty() else "-"])
			_stutter_file.flush()
		else:
			_avg_ms = lerpf(_avg_ms, ms, 0.05)   # hitches stay out of the average
		_added.clear()
	if _measuring > 0.0:
		var vp := get_viewport()
		var rid := vp.get_viewport_rid()
		_samples.append([ms,
			RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu(),
			RenderingServer.viewport_get_measured_render_time_gpu(rid),
			vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
			vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
			vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
			vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)])
		_measuring -= delta
		if _measuring <= 0.0:
			_measuring = 0.0
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), false)
			if not _stutter: set_process(false)
			_clock_result = _clock_read()
			_clock_stop()
			report()


func report() -> void:
	_tris_cache.clear()
	var lines := PackedStringArray()
	var mods := {}   # mod id -> {nodes, tris, tex_mb, process}
	lines.append("Optimare performance report  %s  game %s  card %s" % [Time.get_datetime_string_from_system(), ProjectSettings.get_setting("application/config/version", ""), RenderingServer.get_video_adapter_name()])
	_where(lines)
	lines.append("")
	_frame(lines)
	lines.append("")
	var video := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / MB
	var tex := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / MB
	var buf := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / MB
	lines.append("MEMORY")
	lines.append("  Totals (renderer): video %.0f MB = textures %.0f MB + buffers %.0f MB + other %.0f MB" % [video, tex, buf, maxf(0.0, video - tex - buf)])
	_terrain(lines)
	_screen(lines)
	lines.append("")
	var materials := _materials()
	_textures(lines, materials, mods)
	lines.append("")
	_meshes(lines, mods)
	lines.append("")
	_material_counts(lines, materials)
	lines.append("")
	_lights(lines)
	lines.append("")
	_scripts(lines, mods)
	lines.append("")
	_physics(lines)
	lines.append("")
	_unfplap_line(lines)
	lines.append("")
	_per_mod(lines, mods)
	var text := "\n".join(lines)
	print(text)
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	if f != null:
		f.store_string(text); f.close()
	_say("Report written to " + ProjectSettings.globalize_path(OUT))


# ---------------------------------------------------------------- where and when

func _where(lines: PackedStringArray) -> void:
	var cam := get_viewport().get_camera_3d()
	var pos := cam.global_position if cam != null else Vector3.ZERO
	var zone := ""
	var loaded: Array = []
	var always := PackedStringArray()
	var zm := get_node_or_null("/root/ZoneManager")
	if zm != null:
		if zm.has_method("_containing_priority"): zone = str(zm.call("_containing_priority", pos))
		if zm.has_method("loaded_ids"): loaded = zm.call("loaded_ids")
		var container: Variant = zm.get("container")
		if container is Node:
			for c: Node in (container as Node).get_children(): always.append(str(c.name))
	var hours := -1.0
	var tod := get_node_or_null("/root/TimeOfDay")
	if tod != null: hours = float(tod.get("hours"))
	var preset := "?"
	var quality := get_node_or_null("/root/Quality")
	if quality != null and quality.has_method("preset_name"): preset = str(quality.call("preset_name"))
	lines.append("Where: (%.0f, %.0f, %.0f)  streamed zone %s  time %02d:%02d  preset %s" % [pos.x, pos.y, pos.z, zone if not zone.is_empty() else "(none here)", int(hours), int(fmod(hours, 1.0) * 60.0), preset])
	lines.append("Streamed zones loaded in detail: %s" % (", ".join(PackedStringArray(loaded)) if not loaded.is_empty() else "(none)"))
	lines.append("Under Zones (includes the always-loaded parts, e.g. PonyvilleTown): %s" % (", ".join(always) if not always.is_empty() else "(nothing)"))


# ---------------------------------------------------------------- frame

func _frame(lines: PackedStringArray) -> void:
	lines.append("FRAME (%d frames over %.0f s)" % [_samples.size(), MEASURE_SECONDS])
	if _samples.is_empty():
		lines.append("  no samples"); return
	var n := float(_samples.size())
	var sums := []; sums.resize(9); sums.fill(0.0)
	var worst := 0.0
	for s: Array in _samples:
		for i in 9: sums[i] += float(s[i])
		worst = maxf(worst, float(s[0]))
	var avg := func(i: int) -> float: return sums[i] / n
	lines.append("  Frame: average %.1f ms (%.0f fps), worst %.1f ms" % [avg.call(0), 1000.0 / maxf(0.001, avg.call(0)), worst])
	var c: Dictionary = _clock_result
	lines.append("  GPU %.1f ms; render thread CPU %.1f ms" % [avg.call(2), avg.call(1)])
	if c.get("frames", 0) > 0:
		var used: float = c.proc + c.phys_frame + c.engine_frame
		lines.append("  Main thread, averages per frame (Optimare's clocks):")
		lines.append("    nodes' _process (scripts, animation): %.1f ms" % c.proc)
		lines.append("    nodes' _physics_process: %.1f ms (%.1f ms a step x %.1f steps)" % [c.phys_frame, c.phys_step, c.steps])
		lines.append("    engine physics (simulation, navigation, physics signals): %.1f ms" % c.engine_frame)
		lines.append("    everything else (rendering prep, waiting on the GPU or vsync, input): %.1f ms" % maxf(0.0, float(c.frame) - used))
		var bound := "the graphics card (GPU)" if avg.call(2) >= avg.call(0) * 0.85 else "the CPU (game and mod scripts, physics)"
		lines.append("  Likely held back by: %s (GPU needs %.0f%% of the frame; nodes and physics %.0f%%)" % [bound, 100.0 * avg.call(2) / maxf(0.001, avg.call(0)), 100.0 * used / maxf(0.001, float(c.frame))])
	lines.append("  Main view: %.0f draw calls, %.0f objects, %.0f triangles" % [avg.call(3), avg.call(5), avg.call(7)])
	lines.append("  Shadows:   %.0f draw calls, %.0f objects, %.0f triangles" % [avg.call(4), avg.call(6), avg.call(8)])


# ---------------------------------------------------------------- memory

func _terrain(lines: PackedStringArray) -> void:
	var script: Script = load("res://world/terrain/world_terrain.gd")
	var world: Variant = script.get("instance") if script != null else null
	if world == null or not is_instance_valid(world):
		lines.append("  Terrain: not loaded"); return
	var t3d: Variant = world.get("terrain")
	var data: Variant = t3d.get("data") if t3d != null else null
	var regions: int = int(data.call("get_region_count")) if data != null and data.has_method("get_region_count") else -1
	var half := bool(world.get("half_res"))
	var each := 3.0 if half else 12.0
	lines.append("  Terrain: %d regions resident x %.0f MB = ~%.0f MB (window %s m%s; per-region figure from world_terrain.gd)" % [regions, each, regions * each, str(world.get("window_m")), ", half-res" if half else ""])


func _screen(lines: PackedStringArray) -> void:
	var vp := get_viewport()
	var size := vp.get_visible_rect().size
	var scale := vp.scaling_3d_scale
	var dir_size := 0
	var atlas := vp.positional_shadow_atlas_size
	var quality := get_node_or_null("/root/Quality")
	if quality != null and quality.has_method("get_value"): dir_size = int(quality.call("get_value", "directional_shadow_size", 0))
	var dir_mb := dir_size * dir_size * 2.0 / MB      # 16-bit depth (quality.gd sets it)
	var atlas_mb := atlas * atlas * (2.0 if vp.positional_shadow_atlas_16_bits else 4.0) / MB
	lines.append("  Shadow maps: sun %d x %d = ~%.0f MB, lamps atlas %d x %d = ~%.0f MB" % [dir_size, dir_size, dir_mb, atlas, atlas, atlas_mb])
	lines.append("  Screen: %d x %d, 3D at %.0f%% (%d x %d), MSAA %s" % [int(size.x), int(size.y), scale * 100.0, int(size.x * scale), int(size.y * scale), ["off", "2x", "4x", "8x"][clampi(vp.msaa_3d, 0, 3)]])


# ---------------------------------------------------------------- textures and materials

## Bytes per pixel by Image.Format (block formats averaged per pixel).
const BPP := {Image.FORMAT_L8: 1.0, Image.FORMAT_LA8: 2.0, Image.FORMAT_R8: 1.0, Image.FORMAT_RG8: 2.0,
	Image.FORMAT_RGB8: 4.0, Image.FORMAT_RGBA8: 4.0, Image.FORMAT_RGBA4444: 2.0, Image.FORMAT_RGB565: 2.0,
	Image.FORMAT_RF: 4.0, Image.FORMAT_RGF: 8.0, Image.FORMAT_RGBF: 16.0, Image.FORMAT_RGBAF: 16.0,
	Image.FORMAT_RH: 2.0, Image.FORMAT_RGH: 4.0, Image.FORMAT_RGBH: 8.0, Image.FORMAT_RGBAH: 8.0,
	Image.FORMAT_RGBE9995: 4.0, Image.FORMAT_DXT1: 0.5, Image.FORMAT_DXT3: 1.0, Image.FORMAT_DXT5: 1.0,
	Image.FORMAT_RGTC_R: 0.5, Image.FORMAT_RGTC_RG: 1.0, Image.FORMAT_BPTC_RGBA: 1.0, Image.FORMAT_BPTC_RGBF: 1.0,
	Image.FORMAT_BPTC_RGBFU: 1.0, Image.FORMAT_ETC: 0.5, Image.FORMAT_ETC2_R11: 0.5, Image.FORMAT_ETC2_R11S: 0.5,
	Image.FORMAT_ETC2_RG11: 1.0, Image.FORMAT_ETC2_RG11S: 1.0, Image.FORMAT_ETC2_RGB8: 0.5, Image.FORMAT_ETC2_RGBA8: 1.0,
	Image.FORMAT_ETC2_RGB8A1: 0.5, Image.FORMAT_ASTC_4x4: 1.0, Image.FORMAT_ASTC_8x8: 0.25}


## Every material in use (overrides, overlays, surface materials, next passes), by instance id.
func _materials() -> Dictionary:
	var materials := {}
	for node: Node in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if gi.material_override != null: materials[gi.material_override.get_instance_id()] = gi.material_override
		if gi.material_overlay != null: materials[gi.material_overlay.get_instance_id()] = gi.material_overlay
		if gi is MeshInstance3D:
			var mi := gi as MeshInstance3D
			for i in mi.get_surface_override_material_count():
				var m := mi.get_surface_override_material(i)
				if m != null: materials[m.get_instance_id()] = m
			if mi.mesh != null:
				for i in mi.mesh.get_surface_count():
					var m := mi.mesh.surface_get_material(i)
					if m != null: materials[m.get_instance_id()] = m
	var queue: Array = materials.values()
	var all := {}
	while not queue.is_empty():
		var m: Material = queue.pop_back()
		if m == null or all.has(m.get_instance_id()): continue
		all[m.get_instance_id()] = m
		if m.next_pass != null: queue.append(m.next_pass)
	return all


func _textures(lines: PackedStringArray, materials: Dictionary, mods: Dictionary) -> void:
	var found := {}   # texture RID id -> Texture
	for m: Material in materials.values():
		var values: Array = []
		if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
			for u: Dictionary in (m as ShaderMaterial).shader.get_shader_uniform_list(true):
				values.append((m as ShaderMaterial).get_shader_parameter(str(u.name)))
		else:
			for prop: Dictionary in m.get_property_list():
				if int(prop.get("type", 0)) == TYPE_OBJECT: values.append(m.get(str(prop.name)))
		for v: Variant in values:
			if v is Texture and is_instance_valid(v):
				var rid: RID = (v as Texture).get_rid()
				if rid.is_valid(): found[rid.get_id()] = v
	var groups := {}
	var rows: Array = []
	var total := 0.0
	for key: Variant in found:
		var t: Texture = found[key]
		var w := 0; var h := 0; var layers := 1
		if t is Texture2D: w = (t as Texture2D).get_width(); h = (t as Texture2D).get_height()
		elif t is TextureLayered: w = (t as TextureLayered).get_width(); h = (t as TextureLayered).get_height(); layers = (t as TextureLayered).get_layers()
		elif t is Texture3D: w = (t as Texture3D).get_width(); h = (t as Texture3D).get_height(); layers = (t as Texture3D).get_depth()
		var fmt := RenderingServer.texture_get_format(t.get_rid())
		var bytes := w * h * layers * float(BPP.get(fmt, 4.0)) * (4.0 / 3.0)
		total += bytes
		var path := t.resource_path
		var folder := _folder(path) if not path.is_empty() else "(made at runtime / no path)"
		if not groups.has(folder): groups[folder] = [0.0, 0]
		groups[folder][0] += bytes; groups[folder][1] += 1
		var mod := _mod_of(path)
		if not mod.is_empty(): _add(mods, mod, "tex_mb", bytes / MB)
		rows.append([bytes, path if not path.is_empty() else "(no path) " + t.get_class(), "%dx%d%s" % [w, h, (" x%d" % layers) if layers > 1 else ""], fmt])
	lines.append("TEXTURES in materials: %d, ~%.0f MB (estimate; the renderer's texture total above covers everything)" % [rows.size(), total / MB])
	lines.append("  By folder:")
	var keys := groups.keys(); keys.sort_custom(func(a, b) -> bool: return groups[a][0] > groups[b][0])
	for k: Variant in keys.slice(0, 30): lines.append("    %8.1f MB  %4d  %s" % [groups[k][0] / MB, groups[k][1], k])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	lines.append("  Biggest:")
	for r: Array in rows.slice(0, 30): lines.append("    %8.1f MB  %-14s fmt %-3d %s" % [r[0] / MB, r[2], r[3], r[1]])
	# Uncompressed colour textures: RGB8 would be DXT1 (1/8 the size), RGBA8 DXT5 (1/4).
	var saving := 0.0
	var plain: Array = []
	for r: Array in rows:
		if r[3] == Image.FORMAT_RGB8 or r[3] == Image.FORMAT_RGBA8:
			var save: float = r[0] * (0.875 if r[3] == Image.FORMAT_RGB8 else 0.75)
			saving += save
			plain.append([r[0], save, r[2], r[1]])
	lines.append("  Uncompressed (RGB8 / RGBA8): %d, compressing would save ~%.0f MB" % [plain.size(), saving / MB])
	for r: Array in plain: lines.append("    %8.1f MB  save %6.1f MB  %-14s %s" % [r[0] / MB, r[1] / MB, r[2], r[3]])


func _material_counts(lines: PackedStringArray, materials: Dictionary) -> void:
	var shaders := {}
	var standard := 0
	var transparent := 0
	var transparent_names := {}
	for m: Material in materials.values():
		var see_through := false
		if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
			var sh := (m as ShaderMaterial).shader
			shaders[sh.get_instance_id()] = sh
			var code := sh.code
			see_through = code.contains("ALPHA") and not code.contains("ALPHA_SCISSOR")
		elif m is BaseMaterial3D:
			standard += 1
			var bm := m as BaseMaterial3D
			see_through = bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA or bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		if see_through:
			transparent += 1
			var label := _folder(m.resource_path) if not m.resource_path.is_empty() else "(made at runtime / no path)"
			transparent_names[label] = int(transparent_names.get(label, 0)) + 1
	lines.append("MATERIALS: %d in use (%d standard, %d with %d custom shaders); %d see-through (drawn after everything else, can overdraw)" % [materials.size(), standard, materials.size() - standard, shaders.size(), transparent])
	var keys := transparent_names.keys(); keys.sort_custom(func(a, b) -> bool: return transparent_names[a] > transparent_names[b])
	for k: Variant in keys.slice(0, 10): lines.append("    %4d see-through  %s" % [transparent_names[k], k])


# ---------------------------------------------------------------- meshes

## [triangles, estimated bytes] of a mesh, cached for this report.
func _mesh_cost(mesh: Mesh) -> Array:
	var id := mesh.get_instance_id()
	if _tris_cache.has(id): return _tris_cache[id]
	var tris := 0; var bytes := 0.0
	for s in mesh.get_surface_count():
		var verts := 0; var n := 0
		if mesh is ArrayMesh:
			verts = (mesh as ArrayMesh).surface_get_array_len(s)
			n = (mesh as ArrayMesh).surface_get_array_index_len(s)
		else:
			var a := mesh.surface_get_arrays(s)
			verts = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() if a[Mesh.ARRAY_VERTEX] != null else 0
			n = (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if a[Mesh.ARRAY_INDEX] != null else 0
		bytes += verts * 32.0 + n * 4.0
		tris += (n if n > 0 else verts) / 3
	var cost := [tris, bytes]
	_tris_cache[id] = cost
	return cost


func _in_range(gi: GeometryInstance3D, cam_pos: Vector3) -> bool:
	if not gi.is_visible_in_tree(): return false
	var d := gi.global_position.distance_to(cam_pos)
	if gi.visibility_range_end > 0.0 and d > gi.visibility_range_end + gi.visibility_range_end_margin: return false
	if gi.visibility_range_begin > 0.0 and d < gi.visibility_range_begin - gi.visibility_range_begin_margin: return false
	return true


func _meshes(lines: PackedStringArray, mods: Dictionary) -> void:
	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam != null else Vector3.ZERO
	var seen := {}
	var groups := {}   # tree place -> [bytes, meshes, triangles]
	var drawn := {}    # tree place -> [triangles drawn, of which cast shadows, instances]
	var total := 0.0
	var drawn_total := 0; var shadow_total := 0
	for node: Node in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var mesh: Mesh = null
		var copies := 1
		if node is MeshInstance3D: mesh = (node as MeshInstance3D).mesh
		elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
			var mm := (node as MultiMeshInstance3D).multimesh
			mesh = mm.mesh
			copies = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		if mesh == null: continue
		var cost := _mesh_cost(mesh)
		var place := _place(node)
		if not seen.has(mesh.get_instance_id()):
			seen[mesh.get_instance_id()] = true
			total += cost[1]
			if not groups.has(place): groups[place] = [0.0, 0, 0]
			groups[place][0] += cost[1]; groups[place][1] += 1; groups[place][2] += cost[0]
		var gi := node as GeometryInstance3D
		if _in_range(gi, cam_pos):
			var t: int = cost[0] * copies
			var sh := t if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else 0
			if not drawn.has(place): drawn[place] = [0, 0, 0]
			drawn[place][0] += t; drawn[place][1] += sh; drawn[place][2] += 1
			drawn_total += t; shadow_total += sh
			var mod := _node_mod(node)
			if not mod.is_empty(): _add(mods, mod, "tris", t)
	lines.append("MESHES in memory: %d unique, ~%.0f MB (estimate; every mesh, hidden ones too)" % [seen.size(), total / MB])
	var keys := groups.keys(); keys.sort_custom(func(a, b) -> bool: return groups[a][0] > groups[b][0])
	for k: Variant in keys.slice(0, 30): lines.append("    %8.1f MB  %5d meshes  %8d tris  %s" % [groups[k][0] / MB, groups[k][1], groups[k][2], k])
	lines.append("")
	lines.append("TRIANGLES DRAWN: %d visible and in range (%d of them also cast shadows). Any direction: whether the camera faces them isn't checked." % [drawn_total, shadow_total])
	keys = drawn.keys(); keys.sort_custom(func(a, b) -> bool: return drawn[a][0] > drawn[b][0])
	for k: Variant in keys.slice(0, 30): lines.append("    %8d tris  %8d shadow  %5d meshes  %s" % [drawn[k][0], drawn[k][1], drawn[k][2], k])


# ---------------------------------------------------------------- lights, scripts, physics

func _lights(lines: PackedStringArray) -> void:
	var counts := {"DirectionalLight3D": [0, 0], "OmniLight3D": [0, 0], "SpotLight3D": [0, 0]}
	var total := 0
	for node: Node in get_tree().root.find_children("*", "Light3D", true, false):
		var l := node as Light3D
		if not l.is_visible_in_tree(): continue
		total += 1
		var kind := l.get_class()
		if not counts.has(kind): counts[kind] = [0, 0]
		counts[kind][0] += 1
		if l.shadow_enabled: counts[kind][1] += 1
	var parts := PackedStringArray()
	for k: String in counts: parts.append("%s %d (%d with shadows)" % [k.trim_suffix("Light3D").to_lower(), counts[k][0], counts[k][1]])
	lines.append("LIGHTS: %d visible: %s" % [total, ", ".join(parts)])


func _scripts(lines: PackedStringArray, mods: Dictionary) -> void:
	var groups := {}   # script path -> [process, physics]
	for node: Node in get_tree().root.find_children("*", "", true, false):
		var p := node.is_processing(); var ph := node.is_physics_processing()
		if not p and not ph: continue
		var script: Script = node.get_script()
		var path := script.resource_path if script != null and not script.resource_path.is_empty() else "(engine) " + node.get_class()
		if not groups.has(path): groups[path] = [0, 0]
		if p: groups[path][0] += 1
		if ph: groups[path][1] += 1
		var mod := _mod_of(path)
		if not mod.is_empty(): _add(mods, mod, "frame_nodes", 1)
	lines.append("RUNNING EVERY FRAME: %d scripts / node types (count of nodes with _process, _physics_process); [mod] marks mods" % groups.size())
	var keys := groups.keys(); keys.sort_custom(func(a, b) -> bool: return groups[a][0] + groups[a][1] > groups[b][0] + groups[b][1])
	for k: Variant in keys.slice(0, 40): lines.append("    %5d process  %5d physics  %s%s" % [groups[k][0], groups[k][1], "[mod] " if str(k).begins_with("res://mods/") else "", str(k).trim_prefix("res://")])


func _physics(lines: PackedStringArray) -> void:
	lines.append("PHYSICS AND NODES: %d active bodies, %d collision pairs, %d islands; %d nodes, %d orphan nodes (made but never freed or added), %d objects, %d resources" % [
		int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)), int(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)),
		int(Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))])


# ---------------------------------------------------------------- per mod

func _mod(mods: Dictionary, id: String) -> Dictionary:
	if not mods.has(id): mods[id] = {"nodes": 0.0, "tris": 0.0, "tex_mb": 0.0, "frame_nodes": 0.0}
	return mods[id]


func _add(mods: Dictionary, id: String, key: String, amount: float) -> void:
	var d := _mod(mods, id)
	d[key] += amount


static func _mod_of(path: String) -> String:
	if not path.begins_with("res://mods/"): return ""
	return path.trim_prefix("res://mods/").get_slice("/", 0)


## The mod a node comes from: its script, its scene, or the scene that owns it.
static func _node_mod(node: Node) -> String:
	var script: Script = node.get_script()
	if script != null:
		var m := _mod_of(script.resource_path)
		if not m.is_empty(): return m
	var m2 := _mod_of(node.scene_file_path)
	if not m2.is_empty(): return m2
	if node.owner != null: return _mod_of(node.owner.scene_file_path)
	return ""


func _per_mod(lines: PackedStringArray, mods: Dictionary) -> void:
	for node: Node in get_tree().root.find_children("*", "", true, false):
		var m := _node_mod(node)
		if not m.is_empty(): _add(mods, m, "nodes", 1)
	lines.append("PER MOD (nodes from the mod's scenes and scripts, triangles drawn, material textures, nodes running every frame)")
	var keys := mods.keys(); keys.sort()
	for k: String in keys:
		var d: Dictionary = mods[k]
		lines.append("    %-28s %6d nodes  %8d tris  %7.1f MB textures  %4d every frame" % [k, d.nodes, d.tris, d.tex_mb, d.frame_nodes])


# ---------------------------------------------------------------- helpers

static func _folder(path: String) -> String:
	var p := path.trim_prefix("res://")
	if p.begins_with(".godot/imported/"): p = p.trim_prefix(".godot/imported/").get_slice("-", 0)
	var parts := p.split("/")
	return "/".join(parts.slice(0, mini(3, parts.size() - 1))) if parts.size() > 1 else p


## The node's place in the tree, two levels under the scene root's children (zone / building).
func _place(node: Node) -> String:
	var parts := str(node.get_path()).trim_prefix("/root/").split("/")
	return "/".join(parts.slice(0, mini(3, parts.size() - 1)))


# ---------------------------------------------------------------- physics probe (Ctrl+Alt+P)
## Godot can't time other scripts one by one, so this measures by switching groups off: it takes a
## baseline, then for each group of scripts (a game folder like world/characters, or a mod) turns
## off their _process and _physics_process for about a second, measures, and turns them back on
## exactly as they were. The drop in physics step and main-thread time is that group's cost.
## Ponies and mods in a group stand still for that second. What's left after every group is the
## engine itself (physics engine, rendering prep, animation).

func _probe_key(n: Node) -> String:
	var sc: Script = n.get_script()
	var path := sc.resource_path if sc != null else ""
	if path.is_empty(): return "(engine) " + n.get_class()
	if path.begins_with("res://mods/"): return "mod " + path.trim_prefix("res://mods/").get_slice("/", 0)
	var parts := path.trim_prefix("res://").split("/")
	return "game " + "/".join(parts.slice(0, mini(2, parts.size() - 1)))


func _probe_groups() -> Dictionary:
	var groups := {}
	for n: Node in get_tree().root.find_children("*", "", true, false):
		if n == self or is_ancestor_of(n) or n is Timer: continue
		if not n.is_processing() and not n.is_physics_processing(): continue
		var k := _probe_key(n)
		if k == "mod optimare": continue
		if not groups.has(k): groups[k] = []
		groups[k].append(n)
	return groups


func _probe_measure(seconds: float) -> Dictionary:
	_clock_start()
	await get_tree().create_timer(seconds, true, false, true).timeout
	var r := _clock_read()
	_clock_stop()
	return r


func _start_probe() -> void:
	if _probing or _measuring > 0.0: return
	_probing = true
	var groups := _probe_groups()
	var keys := groups.keys()
	keys.sort_custom(func(a, b) -> bool: return groups[a].size() > groups[b].size())
	var per := PROBE_BASE_S + PROBE_SETTLE_S * 2 + PROBE_MEASURE_S
	_say("Physics probe: about %d s. Each group of scripts pauses for %.0f s in turn." % [int(keys.size() * per + PROBE_SCAN_WAIT_S + 4), PROBE_MEASURE_S])
	await get_tree().create_timer(PROBE_SCAN_WAIT_S, true, false, true).timeout   # the scan above hitches
	var first: Dictionary = await _probe_measure(2.0)
	var rows: Array = []
	var not_restored := PackedStringArray()
	var order := 0
	for k: Variant in keys:
		order += 1
		var base: Dictionary = await _probe_measure(PROBE_BASE_S)
		var saved: Array = []
		for n: Variant in groups[k]:
			if not is_instance_valid(n): continue
			saved.append([n, (n as Node).is_processing(), (n as Node).is_physics_processing()])
			(n as Node).set_process(false)
			(n as Node).set_physics_process(false)
		await get_tree().create_timer(PROBE_SETTLE_S, true, false, true).timeout
		var m: Dictionary = await _probe_measure(PROBE_MEASURE_S)
		for r: Array in saved:
			if is_instance_valid(r[0]):
				(r[0] as Node).set_process(bool(r[1]))
				(r[0] as Node).set_physics_process(bool(r[2]))
		var bad := 0
		for r: Array in saved:
			if is_instance_valid(r[0]) and ((r[0] as Node).is_processing() != bool(r[1]) or (r[0] as Node).is_physics_processing() != bool(r[2])): bad += 1
		if bad > 0: not_restored.append("%s (%d nodes)" % [k, bad])
		await get_tree().create_timer(PROBE_SETTLE_S, true, false, true).timeout
		rows.append([k, saved.size(), order,
			float(base.phys_frame) - float(m.phys_frame), float(base.proc) - float(m.proc),
			float(base.engine_frame) - float(m.engine_frame), float(base.frame) - float(m.frame), float(base.frame)])
	var last: Dictionary = await _probe_measure(2.0)
	_probing = false
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[3] + a[4] > b[3] + b[4])
	var lines := PackedStringArray()
	var cam := get_viewport().get_camera_3d()
	var pos := cam.global_position if cam != null else Vector3.ZERO
	var tod := get_node_or_null("/root/TimeOfDay")
	var hours := float(tod.get("hours")) if tod != null else -1.0
	lines.append("Optimare physics probe 1.4.1  %s  at (%.0f, %.0f, %.0f)  time %02d:%02d" % [Time.get_datetime_string_from_system(), pos.x, pos.y, pos.z, int(hours), int(fmod(hours, 1.0) * 60.0)])
	for pair: Array in [["Start", first], ["End  ", last]]:
		var c: Dictionary = pair[1]
		lines.append("%s: frame %.1f ms (%.0f fps); per frame: _physics_process %.1f ms (%.1f a step x %.1f steps), _process %.1f ms, engine physics %.1f ms" % [pair[0], c.frame, 1000.0 / maxf(0.001, float(c.frame)), c.phys_frame, c.phys_step, c.steps, c.proc, c.engine_frame])
	lines.append("Each group: baseline measured just before it, then the group paused for %.0f s. Columns are ms saved per frame (averages)." % PROBE_MEASURE_S)
	lines.append("Under ~0.3 ms is noise. 'engine' drops too when paused ponies stop moving. #: the order groups were tested in.")
	lines.append("  _physics  _process  engine   frame  (frame before)  nodes    #  group")
	for r: Array in rows:
		lines.append("   %6.2f    %6.2f  %6.2f  %6.1f  (%6.1f)       %5d  %3d  %s" % [r[3], r[4], r[5], r[6], r[7], r[1], r[2], r[0]])
	if not_restored.is_empty():
		lines.append("Every group was switched back on as it was.")
	else:
		lines.append("NOT switched back as they were (the game or a mod may have changed them meanwhile): " + ", ".join(not_restored))
	var text := "\n".join(lines)
	print(text)
	var f := FileAccess.open(PROBE_OUT, FileAccess.WRITE)
	if f != null:
		f.store_string(text); f.close()
	_say("Physics probe written to " + ProjectSettings.globalize_path(PROBE_OUT))


# ---------------------------------------------------------------- game textures (1.5.0)

func _setup_game_textures() -> void:
	if not FileAccess.file_exists(GAME_TEX): return
	var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(GAME_TEX))
	if not list is Array: return
	var files := {}
	for e: Dictionary in list:
		if e.kind == "file": files[e.src] = e
		else: _sub_tex[e.path] = e
	_tex_loader = _TexLoader.new()
	_tex_loader.entries = files
	ResourceLoader.add_resource_format_loader(_tex_loader, true)
	if not _sub_tex.is_empty():
		get_tree().node_added.connect(_on_tex_node)
	print("[optimare] game textures: %d loose files and %d embedded ready to swap" % [files.size(), _sub_tex.size()])


func _exit_tree() -> void:
	if _scan_timer != null:
		if _scan_held: _hold_scan(false)
		for rec: Array in _paused.values():
			if is_instance_valid(rec[0]): _resume(rec[0])
		for node: Node in get_tree().get_nodes_in_group(CONTROLLERS):
			node.remove_from_group(CONTROLLERS)
	if _tex_loader != null: ResourceLoader.remove_resource_format_loader(_tex_loader)


static func _file_len(path: String) -> int:
	var real := path
	for side in [".remap", ".import"]:
		if FileAccess.file_exists(path + side):
			for line in FileAccess.get_file_as_string(path + side).split("\n"):
				if line.begins_with("path=\"") or line.begins_with("path.s3tc=\""):
					real = line.get_slice("\"", 1); break
			break
	if not FileAccess.file_exists(real): return -1
	var f := FileAccess.open(real, FileAccess.READ)
	return f.get_length() if f != null else -1


func _on_tex_node(node: Node) -> void:
	if node is GeometryInstance3D: _swap_geometry(node)


func _swap_geometry(g: GeometryInstance3D) -> void:
	var mats: Array = [g.material_override, g.material_overlay]
	var mesh: Mesh = null
	if g is MeshInstance3D:
		mesh = (g as MeshInstance3D).mesh
		for i in (g as MeshInstance3D).get_surface_override_material_count():
			mats.append((g as MeshInstance3D).get_surface_override_material(i))
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null:
		mesh = (g as MultiMeshInstance3D).multimesh.mesh
	if mesh != null:
		for i in mesh.get_surface_count(): mats.append(mesh.surface_get_material(i))
	for m: Variant in mats:
		var depth := 0
		while m is Material and depth < 4:
			var id: int = (m as Material).get_instance_id()
			if _seen_mats.has(id): break
			_seen_mats[id] = true
			_swap_material(m)
			m = (m as Material).next_pass
			depth += 1
	if _seen_mats.size() > 200000: _seen_mats.clear()


func _swap_material(m: Material) -> void:
	if m is BaseMaterial3D:
		for i in BaseMaterial3D.TEXTURE_MAX:
			var t := (m as BaseMaterial3D).get_texture(i)
			var r := _replacement(t)
			if r != null: (m as BaseMaterial3D).set_texture(i, r)
	elif m is ShaderMaterial and (m as ShaderMaterial).shader != null:
		for u: Dictionary in (m as ShaderMaterial).shader.get_shader_uniform_list():
			if u.type != TYPE_OBJECT: continue
			var r := _replacement((m as ShaderMaterial).get_shader_parameter(u.name))
			if r != null: (m as ShaderMaterial).set_shader_parameter(u.name, r)


func _replacement(t: Variant) -> Texture2D:
	if not t is Texture2D: return null
	var path := (t as Texture2D).resource_path
	if path.is_empty() or not _sub_tex.has(path) or _tex_skipped.has(path): return null
	if _sub_loaded.has(path): return _sub_loaded[path]
	var e: Dictionary = _sub_tex[path]
	if _file_len(e.owner) != int(e.len) or (t as Texture2D).get_width() != int(e.w) or (t as Texture2D).get_height() != int(e.h):
		_tex_skipped[path] = true
		return null
	var copy := ResourceLoader.load(e.res, "", ResourceLoader.CACHE_MODE_REUSE) as Texture2D
	if copy == null: _tex_skipped[path] = true; return null
	_sub_loaded[path] = copy
	_tex_swapped += 1
	return copy


## Answers for the game's own loose texture files listed in the manifest (their imported .ctex,
## or a texture .res) and hands back the compressed copy instead. Anything else, or a file whose
## size no longer matches, falls through to Godot's own loaders.
class _TexLoader extends ResourceFormatLoader:
	var entries := {}        # real file path -> manifest entry
	var checked := {}        # real file path -> bool (size still matches)
	var used := 0
	var skipped := 0
	var lock := Mutex.new()

	func _ok(path: String) -> bool:
		if not entries.has(path): return false
		lock.lock()
		var known: Variant = checked.get(path)
		lock.unlock()
		if known != null: return known
		var f := FileAccess.open(path, FileAccess.READ)
		var good := f != null and f.get_length() == int(entries[path].len)
		lock.lock()
		checked[path] = good
		if not good: skipped += 1
		lock.unlock()
		return good

	func _get_recognized_extensions() -> PackedStringArray:
		return PackedStringArray(["ctex", "res"])

	func _recognize_path(path: String, _type: StringName) -> bool:
		return _ok(path)

	func _handles_type(type: StringName) -> bool:
		return type == &"Texture2D" or type == &"CompressedTexture2D" or type == &"ImageTexture" or type == &"Texture"

	func _get_resource_type(path: String) -> String:
		return "ImageTexture" if _ok(path) else ""

	func _load(path: String, _original_path: String, _use_sub_threads: bool, _cache_mode: int) -> Variant:
		if not _ok(path): return ERR_FILE_UNRECOGNIZED
		var copy := ResourceLoader.load(entries[path].res, "", ResourceLoader.CACHE_MODE_IGNORE)
		if copy == null: return ERR_FILE_CORRUPT
		lock.lock(); used += 1; lock.unlock()
		return copy


# ---------------------------------------------------------------- mod pony fix (1.5.1)

func _fix_mod_ponies(force := false, root := "res://mods/") -> void:
	if not force and not ClassDB.class_exists(PONY_CORE): return
	var found: Array = []
	_find_pony_scenes(root, found, 0)
	for path: String in found:
		var ps := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE) as PackedScene
		if ps == null: continue
		var b: Dictionary = ps.get("_bundled")
		var names: PackedStringArray = b.get("names", PackedStringArray())
		var nodes: PackedInt32Array = b.get("nodes", PackedInt32Array())
		if nodes.size() < 3 or nodes[2] < 0 or nodes[2] >= names.size() or names[nodes[2]] != "CharacterBody3D": continue
		var idx := names.find(PONY_CORE)
		if idx < 0:
			names.append(PONY_CORE); idx = names.size() - 1
		nodes[2] = idx   # root node: parent, owner, TYPE, name, ...
		b["names"] = names; b["nodes"] = nodes
		ps.set("_bundled", b)
		if ps.get_state().get_node_type(0) == StringName(PONY_CORE):
			_pony_scenes.append(ps)
	if not _pony_scenes.is_empty():
		print("[optimare] mod ponies moved to %s: %s" % [PONY_CORE, ", ".join(_pony_scenes.map(func(ps: PackedScene) -> String: return ps.resource_path))])


## Text .tscn files under res://mods/ whose root is a CharacterBody3D running background_pony.gd
## (directly, or through a script whose first line extends it). Cheap: reads headers only.
func _find_pony_scenes(dir: String, out: Array, depth: int) -> void:
	if depth > 6 or dir.begins_with("res://mods/optimare/"): return
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."): _find_pony_scenes(dir + sub + "/", out, depth + 1)
	for n in DirAccess.get_files_at(dir):
		if not n.ends_with(".tscn"): continue
		var f := FileAccess.open(dir + n, FileAccess.READ)
		if f == null: continue
		var scripts := {}   # ext id -> path
		var root_ok := false
		var script_id := ""
		var lines := 0
		while not f.eof_reached() and lines < 40:
			var line := f.get_line(); lines += 1
			if line.begins_with("[ext_resource") and line.contains("type=\"Script\""):
				scripts[line.get_slice("id=\"", 1).get_slice("\"", 0)] = line.get_slice("path=\"", 1).get_slice("\"", 0)
			elif line.begins_with("[node"):
				if line.contains("parent="): break
				root_ok = line.contains("type=\"CharacterBody3D\"")
			elif root_ok and line.begins_with("script = ExtResource(\""):
				script_id = line.get_slice("\"", 1)
				break
		if root_ok and scripts.has(script_id) and _is_bg_pony_script(scripts[script_id]):
			out.append(dir + n)


static func _is_bg_pony_script(path: String) -> bool:
	if path == BG_PONY: return true
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return false
	for i in 5:
		var line := f.get_line().strip_edges()
		if line.begins_with("extends"): return line.contains(BG_PONY)
	return false


# ---------------------------------------------------------------- invisible pony debug (1.5.2)

const INSPECT_OUT := "user://pony_inspect.txt"
const INSPECT_M := 20.0

func _inspect_ponies() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null: _say("No camera"); return
	var at := cam.global_position
	var vp := get_viewport()
	var lines := PackedStringArray()
	lines.append("== Optimare pony inspect %s  camera (%.1f, %.1f, %.1f) cull_mask %d  occlusion %s  occluders %d" % [Time.get_datetime_string_from_system(), at.x, at.y, at.z, cam.cull_mask, "on" if vp.use_occlusion_culling else "off", get_tree().root.find_children("*", "OccluderInstance3D", true, false).size()])
	var ponies: Array = []
	for n: Node in get_tree().get_nodes_in_group("ai_characters"):
		if n is Node3D and is_instance_valid(n) and (n as Node3D).global_position.distance_to(at) <= INSPECT_M:
			ponies.append(n)
	ponies.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.distance_to(at) < b.global_position.distance_to(at))
	for p: Node3D in ponies:
		var d := p.global_position.distance_to(at)
		var tier: Variant = p.get("sim_tier")
		var fields := []
		fields.append("crowd_hidden=%s" % p.has_meta(&"crowd_hidden"))
		var piv: Variant = p.get("pivot")
		if piv is Node3D: fields.append("pivot_visible=%s" % (piv as Node3D).visible)
		for f in ["_far_mesh_shown", "_impostor_shown", "_near_waiting", "_far_mesh_waiting", "_far", "motion_paused", "coarse_motion", "_held"]:
			var v: Variant = p.get(f)
			if v != null: fields.append("%s=%s" % [f.trim_prefix("_"), v])
		lines.append("%s  %.1f m  %s  visible_in_tree=%s  scale=%.2f  tier=%s  %s" % [p.name, d, p.get_class(), p.is_visible_in_tree(), p.global_basis.get_scale().x, ["HERO", "NEAR", "FAR"][int(tier)] if tier is int and int(tier) >= 0 and int(tier) < 3 else str(tier), " ".join(fields)])
		var shown := 0; var hidden := 0
		for g: Node in p.find_children("*", "GeometryInstance3D", true, false):
			var gi := g as GeometryInstance3D
			var vis := gi.is_visible_in_tree()
			if vis: shown += 1
			else: hidden += 1
			var mesh_name := ""
			var aabb := AABB()
			if gi is MeshInstance3D:
				var mesh := (gi as MeshInstance3D).mesh
				mesh_name = "no mesh" if mesh == null else "%d surf" % mesh.get_surface_count()
				aabb = gi.global_transform * gi.get_aabb()
			else:
				aabb = gi.global_transform * gi.get_aabb()
			var off := aabb.get_center().distance_to(p.global_position) if aabb.size != Vector3.ZERO else -1.0
			var mat := gi.material_override
			var extra := ""
			if gi.visibility_range_end > 0.0 or gi.visibility_range_begin > 0.0: extra += " vis_range %.0f-%.0f" % [gi.visibility_range_begin, gi.visibility_range_end]
			if gi.transparency > 0.0: extra += " transparency %.2f" % gi.transparency
			if mat != null: extra += " override %s" % mat.get_class()
			if (gi.layers & cam.cull_mask) == 0: extra += " NOT IN CAMERA LAYERS"
			lines.append("    %s %-28s %s  %s  bounds %.1f m wide, %.1f m from her%s" % ["+" if vis else "-", String(p.get_path_to(gi)).right(28), gi.get_class(), mesh_name, aabb.size.length(), off, extra])
		lines.append("    meshes shown %d, hidden %d" % [shown, hidden])
	if ponies.is_empty(): lines.append("(no ponies within %.0f m)" % INSPECT_M)
	var text := "\n".join(lines)
	print(text)
	var f := FileAccess.open(INSPECT_OUT, FileAccess.READ_WRITE if FileAccess.file_exists(INSPECT_OUT) else FileAccess.WRITE)
	if f != null:
		f.seek_end(); f.store_string(text + "\n\n"); f.close()
	_say("Pony inspect: %d ponies within %.0f m written to %s" % [ponies.size(), INSPECT_M, ProjectSettings.globalize_path(INSPECT_OUT)])


# ---------------------------------------------------------------- crowd view test workaround (1.5.5)

func _set_crowd_fix(on: bool) -> void:
	if _crowd_script == null:
		if not ResourceLoader.exists(CROWD_SCRIPT): return
		_crowd_script = load(CROWD_SCRIPT) as Script
		if _crowd_script == null: return
	var current: Variant = _crowd_script.get("_frame_native")
	if current is Object and current != null: _crowd_native = current
	if on:
		if _crowd_native == null: _crowd_fix = false; return   # no native test in this game version
		_crowd_script.set("_frame_native", null)
	elif _crowd_native != null:
		_crowd_script.set("_frame_native", _crowd_native)
	_crowd_fix = on and _crowd_script.get("_frame_native") == null
	print("[optimare] crowd view test: ", "script (workaround)" if _crowd_fix else "native")
