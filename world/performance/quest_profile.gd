extends RefCounted
## Standalone Quest profile (2026-12-14, docs/QUEST3_PERFORMANCE_2026_12_14.md): the one switch
## every Quest-only cut asks. Desktop, PCVR and Stable never take these branches: active() is true
## only in an Android export, or in a SOURCE run started with `-- --quest-proxy` (the PC proxy lab,
## tools/profile/quest_proxy.gd). An exported desktop game cannot turn it on.
##
## Use from any script:
##   const QUEST := preload("res://world/performance/quest_profile.gd")
##   if QUEST.cut(&"water_no_depth"): ...
## Each cut has a name so one cut can be switched off for an A/B run:
##   PC proxy:  `-- --quest-proxy --quest-off=water_no_depth,tree_cards` (or `--quest-off=all`)
##   headset:   user://quest_profile.cfg  [cuts] off="water_no_depth,tree_cards"
## Quality pins (the packages' pins()) are values the headset reads in place of the preset's, at every tier.
##
## Files that a bundled mod layer replaces on the headset (148 of them: autoload/quality.gd, the
## water and terrain shaders, world_terrain.gd ...) cannot be changed from the APK: the layer in the
## downloaded data wins. Their Quest copies live in quest/overlay_src/<layer>/<res path> and ship as
## quest/overlay/<layer>.pck (tools/quest/build_overlay.gd). mount_overlay() mounts each pack right
## after the bundled layers, and only when that layer itself is mounted.

const PROXY_ARG := "--quest-proxy"
const OVERLAY_DIR := "res://quest/overlay"
const OVERLAY_INDEX := "res://quest/overlay/index.json"
const CONFIG_PATH := "user://quest_profile.cfg"
## Build marker printed in the log and shown by the telemetry line: two APKs can carry one version.
const BUILD := "quest-perf-3"

## The work packages (world/performance/quest/<name>.gd). Each is a script of static functions,
## all optional:
##   pins() -> Dictionary            Quality keys the headset pins: key -> [value, cut name]. Read by
##                                   the Quest copy of autoload/quality.gd (get_config, get_value). A
##                                   pin wins over the preset, the player's overrides and the XR
##                                   overrides; the labs' diagnostic overrides still win over it.
##   shader_patches() -> Array       [{"cut": name, "path": "res://x.gdshader", "edits": [[find, replace], ...]}]
##                                   Text edits made once at boot to the loaded Shader or ShaderInclude,
##                                   whichever layer supplied it. Every `find` must be in the code
##                                   exactly once, or the whole patch is left out with a warning.
##   boot() -> void                  after the overlay mounted, before other game scripts load.
##   world_ready(game: Node) -> void when the player rig of a world is set up.
const PACKAGE_DIR := "res://world/performance/quest"
const PACKAGES := ["water", "land", "foliage", "ponies", "ambience", "frame", "probe", "sky", "memory", "post", "tonemap"]

static var _state := -1
static var _off := {}
static var _on := {}
static var _telemetry: Node
static var _mounted := false
static var _pins := {}
static var _packages: Array[Script] = []
## Patched shaders stay referenced here, or the cache would drop them and load the plain file again.
static var _held: Array[Resource] = []
## What ran this launch, for the telemetry line: cut names of applied and of refused shader patches.
static var patched := PackedStringArray()
static var refused := PackedStringArray()
## Layer ids whose overlay pack mounted this launch.
static var overlay_layers := PackedStringArray()


static func active() -> bool:
	if _state < 0: _resolve()
	return _state == 1


## True when the profile is active and this cut is not switched off.
static func cut(id: StringName) -> bool:
	if _state < 0: _resolve()
	return _state == 1 and not _off.has(&"all") and not _off.has(id)


static func pinned(key: String) -> bool:
	if not active() or not _pins.has(key): return false
	return cut(StringName(str(_pins[key][1])))


static func pin_value(key: String) -> Variant:
	return _pins[key][0]


## Writes every live pin into a Quality config dictionary.
static func pin_config(config: Dictionary) -> void:
	if not active(): return
	for key: String in _pins:
		if pinned(key): config[key] = _pins[key][0]


static func pins() -> Dictionary:
	return _pins


static func off_list() -> PackedStringArray:
	if _state < 0: _resolve()
	var out := PackedStringArray()
	for id: StringName in _off: out.append(String(id))
	out.sort()
	return out


static func _resolve() -> void:
	var args := OS.get_cmdline_user_args()
	var on := OS.has_feature("android")
	if not on and not OS.has_feature("template") and PROXY_ARG in args: on = true
	_state = 1 if on else 0
	if not on: return
	var listed := ""
	var asked := ""
	for arg: String in args:
		if arg.begins_with("--quest-off="): listed = arg.substr(12)
		elif arg.begins_with("--quest-on="): asked = arg.substr(11)
	# The switch file: user://quest_profile.cfg, or (headset) the same name in the app's external
	# files folder, which a PC can write over USB without a debug build:
	#   [cuts]
	#   off="water_no_depth,sky_lite"    cuts to leave out ("all": every cut)
	#   on="foveation_low"               trial cuts, which are off unless named here
	var config := ConfigFile.new()
	var found := false
	for path: String in _config_paths():
		if config.load(path) == OK:
			found = true
			break
	if found:
		if listed.is_empty(): listed = str(config.get_value("cuts", "off", ""))
		if asked.is_empty(): asked = str(config.get_value("cuts", "on", ""))
	for id: String in listed.split(",", false):
		_off[StringName(id.strip_edges())] = true
	for id: String in asked.split(",", false):
		_on[StringName(id.strip_edges())] = true
	print("[quest] profile %s on (%s), cuts off: %s, trial cuts on: %s" % [BUILD, "android" if OS.has_feature("android") else "pc proxy",
		", ".join(off_list()) if not _off.is_empty() else "none", ", ".join(PackedStringArray(_on.keys())) if not _on.is_empty() else "none"])


static func _config_paths() -> PackedStringArray:
	var paths := PackedStringArray()
	if OS.has_feature("android"):
		var package := OS.get_user_data_dir().get_base_dir().get_file()
		for root: String in ["/storage/emulated/0", "/sdcard"]:
			paths.append(root.path_join("Android/data").path_join(package).path_join("files/quest_profile.cfg"))
	paths.append(CONFIG_PATH)
	return paths


## A trial cut: off unless the switch file or --quest-on names it. For changes that need a
## headset to judge before they become the default.
static func trial(id: StringName) -> bool:
	if _state < 0: _resolve()
	return _state == 1 and _on.has(id) and not _off.has(&"all") and not _off.has(id)


static func on_list() -> PackedStringArray:
	return PackedStringArray(_on.keys())


## The telemetry node (world/performance/quest/telemetry.gd), made once by Settings at boot.
static func start_telemetry(parent: Node) -> void:
	if not active() or not cut(&"telemetry") or is_instance_valid(_telemetry): return
	var script := load(PACKAGE_DIR.path_join("telemetry.gd")) as Script
	if script == null: return
	_telemetry = script.new()
	parent.add_child(_telemetry)


## A named moment in the telemetry files.
static func mark(what: String) -> void:
	if is_instance_valid(_telemetry): _telemetry.call("mark", what)


## The XR session started on this viewport (world/game_player_rig.gd).
static func xr_started(iface: XRInterface, viewport: Viewport) -> void:
	if not active(): return
	for script: Script in _packages:
		if _has(script, &"xr_started"): script.call("xr_started", iface, viewport)


## Loads the packages and collects their pins. After the overlay mounted: a package may name files
## the overlay supplies.
static func _load_packages() -> void:
	for name: String in PACKAGES:
		var path := PACKAGE_DIR.path_join(name + ".gd")
		if not ResourceLoader.exists(path): continue
		var script := load(path) as Script
		if script == null:
			push_warning("[quest] package %s did not load" % name); continue
		_packages.append(script)
		if _has(script, &"pins"):
			var wanted: Dictionary = script.call("pins")
			for key: String in wanted: _pins[key] = wanted[key]
	for script: Script in _packages:
		if _has(script, &"shader_patches"):
			for patch: Dictionary in script.call("shader_patches"): _patch_shader(patch)
	for script: Script in _packages:
		if _has(script, &"boot"): script.call("boot")
	print("[quest] %d package(s), %d pin(s), shader patches applied: %s%s" % [_packages.size(), _pins.size(),
		", ".join(patched) if not patched.is_empty() else "none",
		"; REFUSED: " + ", ".join(refused) if not refused.is_empty() else ""])


static func _has(script: Script, method: StringName) -> bool:
	for row: Dictionary in script.get_script_method_list():
		if row.name == method: return true
	return false


static func _patch_shader(patch: Dictionary) -> void:
	var id := str(patch.get("cut", ""))
	if not cut(StringName(id)): return
	var path := str(patch.get("path", ""))
	var resource: Resource = load(path) if ResourceLoader.exists(path) else null
	if resource == null or not "code" in resource:
		refused.append("%s (%s missing)" % [id, path.get_file()]); return
	var code := str(resource.get("code"))
	for edit: Array in patch.get("edits", []):
		if code.count(str(edit[0])) != 1:
			refused.append("%s (%s: text not found once)" % [id, path.get_file()])
			push_warning("[quest] shader patch %s left out: %s no longer holds: %s" % [id, path, str(edit[0]).left(80)])
			return
		code = code.replace(str(edit[0]), str(edit[1]))
	resource.set("code", code)
	_held.append(resource)
	patched.append("%s@%s" % [id, path.get_file()])


## Called by world/game_player_rig.gd when a world's player rig is set up.
static func world_ready(game: Node) -> void:
	if not active(): return
	mark("world_ready")
	for script: Script in _packages:
		if _has(script, &"world_ready"): script.call("world_ready", game)


## Called by world/modding/mod_loader.gd boot() after the last bundled layer and player mod
## mounted, before any merge or extension loads a script. `mounted_ids`: mod ids mounted so far.
static func mount_overlay(mounted_ids: PackedStringArray) -> void:
	if _mounted or not active(): return
	_mounted = true
	_mount_layers(mounted_ids)
	_load_packages()


static func _mount_layers(mounted_ids: PackedStringArray) -> void:
	if not FileAccess.file_exists(OVERLAY_INDEX):
		print("[quest] no overlay in this build")
		return
	var index: Variant = JSON.parse_string(FileAccess.get_file_as_string(OVERLAY_INDEX))
	if not index is Dictionary or not (index as Dictionary).get("layers") is Dictionary:
		push_warning("[quest] overlay index is not readable"); return
	var layers: Dictionary = index.layers
	var names := layers.keys(); names.sort()
	for layer: String in names:
		if cut(&"overlay") == false: break
		if layer != "game" and layer not in mounted_ids:
			print("[quest] overlay %s skipped: that layer is not mounted" % layer)
			continue
		var pack := _local_pack(layer, str((layers[layer] as Dictionary).get("sha256", "")))
		if pack.is_empty() or not ProjectSettings.load_resource_pack(pack, true):
			push_warning("[quest] overlay %s could not be mounted" % layer); continue
		overlay_layers.append(layer)
		print("[quest] overlay %s mounted: %d file(s)" % [layer, int((layers[layer] as Dictionary).get("files", 0))])


## A pack inside the APK is a compressed asset; the engine mounts packs from a real file. The
## copy lands in the app's own cache folder once per overlay hash. Source runs mount the file
## where it is.
static func _local_pack(layer: String, sha: String) -> String:
	var source := OVERLAY_DIR.path_join(layer + ".pck")
	if not OS.has_feature("template"): return ProjectSettings.globalize_path(source)
	var folder := OS.get_user_data_dir().path_join("quest-overlay")
	var target := folder.path_join("%s-%s.pck" % [layer, sha.left(16)])
	if FileAccess.file_exists(target): return target
	var bytes := FileAccess.get_file_as_bytes(source)
	if bytes.is_empty(): return ""
	DirAccess.make_dir_recursive_absolute(folder)
	# Older copies of this layer are stale: one small file each, removed so they never pile up.
	for name: String in DirAccess.get_files_at(folder):
		if name.begins_with(layer + "-") and name.ends_with(".pck"): DirAccess.remove_absolute(folder.path_join(name))
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null: return ""
	file.store_buffer(bytes); file.close()
	return target
