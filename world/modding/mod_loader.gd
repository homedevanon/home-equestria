extends RefCounted
## Mods (dev 2026-10-26: "anything moddable. ANYTHING"). A mod is a resource pack (.pck) that
## carries res://mods/<id>/mod.json and anything else. Settings._init calls boot() right after
## the game's own packs (world/update/resource_packs.gd) and before any other game script loads, so a mod can:
## - replace any game file (a file in the pack at the game's own path; fragile across updates),
## - deep-merge JSON into game data (res://mods/<id>/merge/<path under res://>),
## - extend any game script (mod.json "extends": scripts that `extends "res://<game script>"`),
## - run its own code (mod.json "entry": a Node the Mods autoload adds, world/modding/mods.gd).
## Packs come from three places and mount in this order, after the game's packs:
## 1. built-in modules from the game data, or a legacy mods/bundled/ fixture (world/modding/
##    bundled_mods.gd; dev 2026-11-08), each default on or off, in the manifest's order, a newer
##    downloaded update (user://mods/bundled_updates/) in place of the shipped file;
## 2. the mods folders (user://mods/, and mods/ beside the executable), in file name order;
## 3. loose .pck files beside the executable that are not the game's own (the older way).
## A pack whose mod.json "depends" names mods carried by a later pack mounts after those packs
## (_depends_first()); without "depends" the order above holds.
## A patch pack (bundled_mods.json or mod.json "patches": {"<mod id>": "<exact version>"}) mounts
## right after the pack it patches and switches with it. When a bundled mod and a pack the player
## installed carry the same mod id, the higher version loads and the other is "superseded".
## Switches in Settings → Mods are kept in user://mods/mods.cfg ([mods] disabled: file names of
## the player's packs; bundled_on / bundled_off: bundled mod ids) and apply at once for mods that
## only run an entry script (switch()); anything else applies on the next launch. Guide for modders
## and their AI agents: res://mods/README.md, res://mods/AGENTS.md (source repository only).
## Scenario mods (mod.json "scenario", world/modding/scenario.gd): at most one runs; a second one
## switched on is held with a reason (_one_scenario()), and their switches apply at the next launch.

const OLD_IDS := preload("res://world/names/id_alias.gd")
const COMPAT_LAYER := preload("res://world/modding/legacy_layer.gd")
static var _paths_registered := false
const USER_DIR := "user://mods"
const SETTINGS := "user://mods/mods.cfg"
const MERGED := "user://mods/.merged"
const CHECK_DIR := "user://mods/.check"
const MODS_ROOT := "res://mods"
const PACKS := preload("res://world/update/resource_packs.gd")
const BUNDLED := preload("res://world/modding/bundled_mods.gd")
const ID_PATTERN := "^[a-z0-9_]{1,40}$"
## Marker the build tool adds to a mod's folder inside its pack.
const BUILT := "mod.built.json"
## Bundled packs are listed under this prefix ("bundled/grooming.pck"), so their switches never
## mix with a pack of the same file name in the player's mods folder.
const BUNDLED_PREFIX := "bundled/"
## Game scripts whose replacement breaks new worlds, saving and loading when it is out of date.
const CORE_SCRIPTS := ["res://world/game.gd", "res://world/game_saves.gd"]
## Mods that became part of the game (mod id -> the game version that took them in): the mailbox at
## the player's front door (world/letters/courier/) and Applesack's wagon wheel (world/mechanics/
## wagon_wheel/). A pack that still carries one of these ids is not mounted, or the feature would
## run twice (two mailboxes, two letters from Applesack).
const BUILT_IN := {"mailbox": "0.3.2", "wagon_wheel": "0.3.2"}
## The town is a core feature. Older add-ons can still declare the versions
## they require, but mounting the former whole-project overlays would undo it.
const CORE_TOWN := {"ponyville_overhaul": "1.0.3", "ponyville_overhaul_compat": "1.0.3-he.1"}
## The scenario rules (mod.json "scenario"); loaded when first needed (it preloads this script).
const SCENARIO_PATH := "res://world/modding/scenario.gd"
## The hook API number of this game (mods.gd API; the same number, kept here because the loader
## cannot preload mods.gd without a cycle). mod.json "api" is compared with it (2026-12-03).
const HOOK_API := 1
## Game files the game has taken back from old whole-file copies (modding overhaul 2026-12-03,
## docs/MODDING.md): {"format": 1, "mods": {<mod id>: {up_to, since, files, why}}}.
const HOOKED_FILES := "res://world/modding/hooked_files.json"
## Restore packs: the game's own bytes of hooked files, mounted right after the old pack's group.
const HOOKED_DIR := "user://mods/.hooked"

## Every pack seen this launch: {file, path, enabled, loose, ids, mounted, error, overrides, game_version,
## title, author, version, held, bundled, bundle_id, default_on, superseded_by, reason, patches,
## patch_of, patched_by, covered, update, update_url, declared, scenario_held}. overrides: the game files the pack replaces (read from its
## directory before it mounts); game_version: the oldest game version its mods were made for; held:
## switched off this launch because it is an old mod that replaces game files (see is_old()), or
## its copy of a game script does not compile, or (scenario_held) another scenario mod is on; reason: why it is off or held, for the Mods screen.
## Read it through pack_rows() (the Mods autoload's Mods.pack_rows()), which is the stable shape.
static var packs: Array = []
## Mounted whole-file script replacements, in mount order. A restore pack can give
## a script back to the game. Used at actor registration, never in the tick loop.
static var replaced_scripts: Dictionary = {}
const SCENE_MIGRATOR := preload("res://world/modding/scene_migrator.gd")
static var _pack_scenes: Array = []
static var _pack_scripts: Array = []
## Every mod found: {id, name, version, author, description, game_version, entry, extends, depends,
## patches, update_url, api (mod.json "api", 0 when missing), scenario ({} or the parsed mod.json "scenario", world/modding/scenario.gd parse()),
## file, bundled, enabled, errors: Array[String]}. Only mods with no errors run.
static var mods: Array = []
static var booted := false
## The bundled-mods folder used this launch ("" when the install has none).
static var bundled_dir := ""
## Where downloaded bundled-mod updates live (tests point it elsewhere).
static var updates_dir := BUNDLED.UPDATES
## Tests: true/false in place of the developer-tools check for debug-only bundled mods (null = check).
static var debug_override: Variant = null
## Tests: a hooked-files table in place of HOOKED_FILES (null = read the file).
static var hooked_override: Variant = null
## The game's own bytes of each hooked file, read before the first mod pack mounted:
## {path: {"file": PackedByteArray or null, "remap": PackedByteArray or null}}. Kept for the whole run,
## so a second boot (tests) never takes a mounted pack's copy for the game's.
static var _base_bytes := {}

## Only committed layers publish a replacement. The same in-process
## lifetime as extensions below, with no additional Script references.
static var _extension_targets: Dictionary = {}

## A replacement or an extension can publish its own constants or callbacks.
## Ordinary lookups never load a script just to check for an override.
static func replacement_script(path: String) -> Script:
	if not replaced_scripts.has(path) and not _extension_targets.has(path): return null
	return load(path) as Script

## `bundled`: the bundled-mods folder (null = BUNDLED.dir(); "" = none).
static func boot(dirs: Array = [], loose_dirs: Array = [], disabled_override: Variant = null, bundled: Variant = null) -> void:
	booted = true
	if not _paths_registered:
		OLD_IDS.load_index()
		COMPAT_LAYER.mount_redirects(OLD_IDS.redirects())
		_paths_registered = true
	var clock := _Clock.new()
	packs.clear(); mods.clear()
	_snapshot_hooked()
	if dirs.is_empty(): dirs = mod_dirs()
	if loose_dirs.is_empty() and OS.has_feature("template") and not OS.has_feature("android"):
		loose_dirs = [OS.get_executable_path().get_base_dir()]
	var disabled: PackedStringArray = disabled_override if disabled_override is PackedStringArray else disabled_files()
	bundled_dir = str(bundled) if bundled is String else BUNDLED.dir()
	var rows: Array = []
	var dev_tools := debug_mods_allowed()
	for entry: Dictionary in BUNDLED.entries(bundled_dir):
		# D-36: debug-only bundled mods (modChad's teleports) are neither mounted nor listed for players.
		if entry.get("debug_only", false) == true and not dev_tools: continue
		var row := _new_row(BUNDLED_PREFIX + str(entry.file), str(entry.path), false)
		row.bundled = true; row.bundle_id = entry.id; row.default_on = entry.default_on
		row.offset = entry.offset
		row.title = entry.title; row.author = entry.author; row.version = entry.version; row.patches = entry.patches
		row.update_url = entry.update_url; row.caution = str(entry.get("caution", ""))
		var update := BUNDLED.update_for(str(entry.id), str(entry.version), updates_dir)
		if not update.is_empty():
			row.path = update.path; row.offset = 0; row.version = update.version; row.update = update.source
			print("[mods] %s %s: the downloaded update loads instead of the bundled %s" % [entry.id, update.version, entry.version])
		# The bundled copy was checked against this game version when it was staged; an author's
		# downloaded update was not, so it is judged by its own mod.json like any other pack.
		if update.is_empty():
			row.checked_game = str(entry.get("checked_game", ""))
			# Board Games now includes the reviewed game-side adapters. Keep the
			# age check for external packs and downloaded updates of the same ID.
			if bundled_dir == BUNDLED.INTERNAL and int(row.offset) > 0 and entry.id in ["board_games", "hair_lite"]:
				row.checked_game = game_version()
		row.enabled = BUNDLED.is_on(str(entry.id), bool(entry.default_on))
		if not FileAccess.file_exists(str(row.path)):
			row.enabled = false; row.error = "missing from the game folder"
		else: _inspect(row)
		rows.append(row)
	var seen := {}
	for dir: String in dirs + loose_dirs:
		if not DirAccess.dir_exists_absolute(dir): continue
		var names := DirAccess.get_files_at(dir)
		names.sort()
		var loose := dir in loose_dirs
		for name: String in names:
			if name.get_extension().to_lower() != "pck" or seen.has(name) or (loose and PACKS.is_game_pack(name)): continue
			seen[name] = true
			var row := _new_row(name, dir.path_join(name), loose)
			row.enabled = name not in disabled
			_inspect(row)
			rows.append(row)
	clock.mark("inspect %d packs" % rows.size())
	_supersede(rows)
	_built_in(rows)
	_link_patches(rows)
	for row: Dictionary in rows: _hold(row)
	var ordered: Array = _depends_first(BUNDLED.mount_order(rows))
	_one_scenario(ordered)
	_settle_patches(rows)
	clock.mark("rules")
	# Reporting individual mounts must not reset the total phase timer.
	var mounts := _Clock.new()
	for i in ordered.size():
		var row: Dictionary = ordered[i]
		if row.enabled and not row.overrides.is_empty() and not row.held:
			print("[mods] %s replaces %d game file(s): %s" % [row.file, row.overrides.size(), ", ".join(row.overrides.slice(0, 8))])
		packs.append(row)
		if row.enabled: _mount(row)
		if row.mounted:
			for path: String in row.overrides:
				if path.get_extension() == "gd": replaced_scripts[path] = true
			# A pack's imported scenes can reference textures absent from
			# the game's UID cache. Only declare missing IDs under the
			# pack's own mod directories, never under a game override.
			var namespaces := _ids_of(row)
			for path: String in (row.get("index", {}) as Dictionary):
				if path.ends_with(".png.import") and path.begins_with("res://mods/") \
						and path.get_slice("/", 3) in namespaces and path.simplify_path() == path:
					var source := path.trim_suffix(".import")
					var uid := ResourceLoader.get_resource_uid(source)
					if uid != ResourceUID.INVALID_ID and not ResourceUID.has_id(uid):
						ResourceUID.add_id(uid, source)
				var logical := path.trim_suffix(".remap")
				if logical.get_extension() in ["tscn", "scn"]: _pack_scenes.append(logical)
				elif logical.get_extension() in ["gd", "gdc"]: _pack_scripts.append(logical.get_basename() + ".gd")
		mounts.mark("mount " + str(row.file), 20.0)
		if row.mounted and row.has("checked"): _refresh_checked(row)
		row.erase("index"); row.erase("checked")
		# The game takes its hooked files back once the old pack and all its patch packs are mounted,
		# so neither copy wins over the game's own (2026-12-03). Packs mounted later still win.
		var head: Dictionary = row if str(row.patch_of).is_empty() else _row(str(row.patch_of))
		var next_patches := i + 1 < ordered.size() and not head.is_empty() and str(ordered[i + 1].patch_of) == str(head.file)
		if not next_patches and not head.is_empty() and head.mounted and not (head.hooked as PackedStringArray).is_empty() and not head.get("hooked_done", false):
			_restore_hooked(head)
			for path: String in head.hooked: replaced_scripts.erase(path)
	# "hooked" lists only the files really taken back (a pack that did not mount took none).
	for row: Dictionary in ordered:
		if not row.get("hooked_done", false): row.hooked = PackedStringArray()
		row.erase("hooked_done")
	# Standalone Quest profile (world/performance/quest_profile.gd): Quest copies of files the
	# bundled layers replace mount here, after every layer and before a merge or an extension
	# loads a script. Nothing happens off the headset (or the PC proxy lab).
	var quest: Script = load("res://world/performance/quest_profile.gd")
	if quest != null and bool(quest.call("active")):
		var mounted_ids := PackedStringArray()
		for row: Dictionary in packs:
			if row.mounted:
				for id: String in row.ids: mounted_ids.append(id)
		quest.call("mount_overlay", mounted_ids)
	# Source runs (development, mod authors): `-- --mod-src <id>` runs res://mods/<id> unpacked.
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--mod-src" and i + 1 < args.size() and DirAccess.dir_exists_absolute(MODS_ROOT.path_join(args[i + 1])):
			var row := _new_row("(source) " + args[i + 1], "", false)
			row.ids = [args[i + 1]]; row.mounted = true
			packs.append(row)
	clock.mark("mount")
	for row: Dictionary in packs:
		for id: String in row.ids: mods.append(read_manifest(id, row))
	_one_scenario_mod()
	_check_depends()
	clock.mark("manifests")
	for mod: Dictionary in mods:
		if mod.enabled and mod.errors.is_empty(): print("[mods] %s %s (%s)" % [mod.id, mod.version, mod.file])
		elif not mod.errors.is_empty(): push_warning("[mods] %s not loaded: %s" % [mod.id, "; ".join(mod.errors)])
	apply_merges(active())
	clock.mark("merges")
	apply_extensions(active())
	clock.mark("extensions")
	# Mod scenes saved before the native port (2026-12-07): nodes whose script now needs a native type
	# get it (world/modding/scene_migrator.gd).
	SCENE_MIGRATOR.migrate(_pack_scenes, _pack_scripts)
	_pack_scenes.clear(); _pack_scripts.clear()
	clock.mark("scene migration")

## Boot timings, printed when the environment has EQ_MODS_PROFILE=1.
class _Clock:
	var on := OS.get_environment("EQ_MODS_PROFILE") == "1"
	var last := Time.get_ticks_usec()
	func mark(what: String, over_ms := 0.0) -> void:
		if not on: return
		var now := Time.get_ticks_usec()
		if (now - last) / 1000.0 >= over_ms: print("[mods] boot %s: %.1f ms" % [what, (now - last) / 1000.0])
		last = now

static func _new_row(file: String, path: String, loose: bool) -> Dictionary:
	return {"file": file, "path": path, "enabled": true, "loose": loose, "ids": [], "mounted": false, "error": "",
		"overrides": PackedStringArray(), "game_version": "", "title": "", "author": "", "version": "", "held": false,
		"bundled": false, "bundle_id": "", "default_on": false, "superseded_by": "", "reason": "", "patches": {},
		"patched_by": [], "patch_of": "", "covered": false, "update": "", "update_url": "", "declared": {}, "scenario_held": false, "caution": "", "hooked": PackedStringArray(), "hooked_from": {}}

## Whether debug-only bundled mods load this launch (world/dev_tools.gd enabled()). Boot runs inside
## Settings._init, before the Settings node exists, so the player's Settings > Updates unlock is read
## from the settings file itself; an unlock made mid-game applies at the next start.
static func debug_mods_allowed() -> bool:
	if debug_override is bool: return debug_override
	var dev: GDScript = load("res://world/dev_tools.gd")
	if dev == null: return false
	if bool(dev.call("enabled")): return true
	var config := ConfigFile.new()
	return config.load("user://settings.cfg") == OK and config.get_value("debug", "unlocked", false) == true

## Mods that load and run this launch.
static func active() -> Array:
	return mods.filter(func(mod: Dictionary) -> bool: return mod.enabled and mod.errors.is_empty())

static func mod_dirs() -> Array:
	var dirs: Array = [ProjectSettings.globalize_path(USER_DIR)]
	if OS.has_feature("template") and not OS.has_feature("android"):
		dirs.append(OS.get_executable_path().get_base_dir().path_join("mods"))
	if OS.has_feature("android"):
		for dir: String in PACKS.android_directories(OS.get_user_data_dir()):
			var mods_dir := dir.path_join("mods")
			if mods_dir not in dirs: dirs.append(mods_dir)
	return dirs


static func disabled_files() -> PackedStringArray:
	var config := ConfigFile.new()
	if config.load(SETTINGS) != OK: return PackedStringArray()
	var value: Variant = config.get_value("mods", "disabled", PackedStringArray())
	return PackedStringArray(value) if value is Array or value is PackedStringArray else PackedStringArray()

## The stable read API for the Mods screen and for mods (Mods.pack_rows()): one Dictionary per
## pack seen this launch, in mount order: {file, ids, title, author, version, bundled, default_on,
## enabled (loaded this launch), mounted, switched_on (the switch for the next launch), switchable (has its
## own On/Off switch; patch packs and superseded packs follow another row), held, superseded_by,
## reason ("" or why it is off, held, or a mod in it does not run), warning ("" or a caution such as
## replacing world/game.gd), overrides, patches {mod id: version}, patch_of (the file of the pack
## this patch pack follows, or ""), patched_by [{file, title, version, bundled}],
## update ("" | "manifest" | "author": a downloaded update is loaded), update_url, game_version, error,
## checked_game (audited game version), covered (an enabled patch pack replaces all its game files again, so it is not held as old),
## scenario ({} or {id, name} of the scenario a mod in it declares, world/modding/scenario.gd),
## scenario_held (held because another scenario mod is on), declared ({mod id: {name, version,
## author, scenario, depends}} from the pack's mod.json files, also for a pack that is off), caution ("" or
## the bundled manifest's caution line), hooked (game files the game took back from this pack's whole
## copies, hooked_files.json; 2026-12-03)}.
static func pack_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Dictionary in packs:
		var reason := str(row.reason)
		if reason.is_empty() and not str(row.error).is_empty(): reason = str(row.error)
		if reason.is_empty() and row.enabled:
			for mod: Dictionary in mods:
				if mod.file == row.file and not mod.errors.is_empty():
					reason = "%s does not run: %s" % [mod.name, "; ".join(PackedStringArray(mod.errors))]; break
		var title := str(row.title)
		var author := str(row.author); var version := str(row.version)
		for mod: Dictionary in mods:
			if mod.file != row.file: continue
			if title.is_empty(): title = str(mod.name)
			if author.is_empty(): author = str(mod.author)
			if version.is_empty(): version = str(mod.version)
			break
		if title.is_empty(): title = str(row.file).get_file().get_basename()
		var warning := ""
		var core: Array = CORE_SCRIPTS.filter(func(path: String) -> bool: return path in (row.overrides as PackedStringArray))
		if not core.is_empty(): warning = "Replaces the game's %s: new worlds, saving and loading may break when the game updates." % " and ".join(PackedStringArray(core.map(func(path: String) -> String: return path.trim_prefix("res://"))))
		if warning.is_empty():
			for mod: Dictionary in mods:
				if mod.file == row.file and int(mod.get("api", 0)) > HOOK_API:
					warning = "Made for newer mod hooks (api %d; this game has %d)." % [int(mod.api), HOOK_API]; break
		out.append({"file": row.file, "ids": (row.ids as Array).duplicate() if not (row.ids as Array).is_empty() else (row.declared as Dictionary).keys(),
			"title": title, "author": author, "version": version, "bundled": row.bundled, "default_on": row.default_on,
			"enabled": row.enabled, "mounted": row.mounted, "switched_on": switched_on(str(row.file)), "switchable": switchable(row), "held": row.held,
			"superseded_by": row.superseded_by, "reason": reason, "warning": warning, "overrides": (row.overrides as PackedStringArray).duplicate(),
			"patches": (row.patches as Dictionary).duplicate(), "patch_of": row.patch_of, "patched_by": (row.patched_by as Array).duplicate(true), "update": row.update,
			"update_url": row.update_url, "game_version": row.game_version, "error": row.error, "covered": row.covered, "checked_game": row.get("checked_game", ""),
			"scenario": scenario_of_row(row), "scenario_held": bool(row.get("scenario_held", false)),
			"declared": (row.get("declared", {}) as Dictionary).duplicate(true), "caution": str(row.get("caution", "")),
			"hooked": (row.get("hooked", PackedStringArray()) as PackedStringArray).duplicate()})
	return out

## The scenario a pack declares ({id, name} from its mod.json files), {} when none.
static func scenario_of_row(row: Dictionary) -> Dictionary:
	for mod: Dictionary in mods:
		if mod.file == row.file and mod.get("scenario") is Dictionary and not (mod.scenario as Dictionary).is_empty():
			return {"id": str(mod.scenario.id), "name": str(mod.scenario.name)}
	for id: String in row.get("declared", {}):
		var info: Variant = row.declared[id]
		if info is Dictionary and info.get("scenario") is Dictionary and not (info.scenario as Dictionary).is_empty(): return (info.scenario as Dictionary).duplicate()
	return {}

## One scenario mod at a time (dev 2026-11-08): of the switched-on packs that declare a scenario,
## the first in load order runs; the others are held with a reason (they stay switched on, so the
## player sees why). Runs before mounting, on the scenarios read from the packs' directories.
static func _one_scenario(ordered: Array) -> void:
	var kept: Dictionary = {}
	for row: Dictionary in ordered:
		if not row.enabled: continue
		var scenario := scenario_of_row(row)
		if scenario.is_empty(): continue
		if kept.is_empty(): kept = {"title": row.title if not str(row.title).is_empty() else str(row.file).get_file().get_basename(), "scenario": scenario}; continue
		row.enabled = false; row.held = true; row.scenario_held = true
		row.reason = "Held: %s (%s) is the scenario mod that runs. Only one scenario mod runs at a time; switch that one off to use this one." % [kept.title, kept.scenario.name]
		push_warning("[mods] %s is off: %s" % [row.file, row.reason])

## The same rule for mods found only after mounting (a pack whose directory could not be read,
## `--mod-src` source runs): the later scenario mod gets an error and does not run.
static func _one_scenario_mod() -> void:
	var first := ""
	for mod: Dictionary in mods:
		if not mod.enabled or not mod.errors.is_empty() or not mod.get("scenario") is Dictionary or (mod.scenario as Dictionary).is_empty(): continue
		if first.is_empty(): first = str(mod.scenario.name); continue
		(mod.errors as Array).append("held: the %s scenario mod is on; only one scenario mod runs at a time" % first)

## Whether a pack carries a scenario mod (its switch applies at the next launch only).
static func is_scenario_row(row: Dictionary) -> bool:
	return not scenario_of_row(row).is_empty()

## Whether a pack row has its own On/Off switch: not a source run, not a patch pack (it follows
## the pack it patches), not superseded by another copy of its mod.
static func switchable(row: Dictionary) -> bool:
	return not str(row.file).begins_with("(source)") and str(row.get("patch_of", "")).is_empty() and str(row.get("superseded_by", "")).is_empty()

static func _row(file: String) -> Dictionary:
	for row: Dictionary in packs:
		if row.file == file: return row
	return {}

## Settings → Mods switch. Saves it for the next launch, then applies it now when every mod in the
## pack only runs an entry script: a pack first switched on mid-game is mounted without replacing
## game files, so its own res://mods/<id> files arrive now and any game-file replacements wait for
## the next launch. Packs that extend scripts, merge data, only replace game files or carry a patch
## pack (but see _patches_go_along()) keep their current state until then. Returns true when the mods' enabled flags changed now;
## the Mods autoload then starts or stops their entry scripts. `file` is a pack row's file
## ("bundled/<file>" for a bundled mod).
static func switch(file: String, enabled: bool) -> bool:
	set_enabled(file, enabled)
	var row := _row(file)
	if row.is_empty() or row.enabled == enabled or not switchable(row) or not _patches_go_along(row): return false
	# A scenario changes how worlds start and which saves load: never mid-game.
	if is_scenario_row(row): return false
	if enabled and not row.mounted:
		var folders := _mod_folders()
		if not ProjectSettings.load_resource_pack(row.path, false, int(row.get("offset", 0))):
			row.error = "could not be read as a resource pack"; return false
		if not COMPAT_LAYER.apply(row, true):
			row.error = "could not prepare the updated game paths"
			return false
		row.mounted = true
		var declared: Array = (row.declared as Dictionary).keys()
		for id: String in _mod_folders():
			if (id not in folders or id in declared) and id not in row.ids:
				row.ids.append(id)
				mods.append(read_manifest(id, row))
		_check_depends()
	var list := mods.filter(func(mod: Dictionary) -> bool: return mod.file == file)
	if list.is_empty() or not list.all(_entry_only): return false
	row.enabled = enabled
	for mod: Dictionary in list: mod.enabled = enabled
	for entry: Dictionary in row.patched_by:
		var patch := _row(str(entry.file))
		patch.enabled = enabled and bool(patch.mounted)   # (not mounted: its parent was off at the start, so from the next one on)
		for mod: Dictionary in mods:
			if mod.file == patch.file: mod.enabled = patch.enabled
	return true

## A patch pack with "live_switch": true in its mod.json lives in its parent's own node and replaces
## nothing of the game, so it stops and starts with the parent. With any other the change waits.
static func _patches_go_along(row: Dictionary) -> bool:
	# The integrated adapters previously required a restart. A later external
	# extension may still hold a reference to one of the parent's scripts.
	if row.has("integrated"): return false
	return (row.patched_by as Array).all(func(entry: Dictionary) -> bool:
		var patch := _row(str(entry.file))
		return not patch.is_empty() and (patch.overrides as PackedStringArray).is_empty() and not (patch.declared as Dictionary).is_empty() \
			and (patch.declared as Dictionary).values().all(func(info: Dictionary) -> bool: return info.get("live_switch", false)))

static func _entry_only(mod: Dictionary) -> bool:
	return (mod.extends as Array).is_empty() and not DirAccess.dir_exists_absolute(MODS_ROOT.path_join(mod.id).path_join("merge"))

## Saves a Settings → Mods switch for the next launch. Switching on an old mod that replaces game
## files (is_old()) also lets it load for this game version; the next game update asks again.
## A bundled mod's switch is kept by its mod id (bundled_mods.gd set_on()).
static func set_enabled(file: String, enabled: bool) -> void:
	var row := _row(file)
	if not row.is_empty() and row.bundled:
		BUNDLED.set_on(str(row.bundle_id), bool(row.default_on), enabled)
	elif not file.begins_with(BUNDLED_PREFIX):
		var disabled := disabled_files()
		if enabled:
			if file in disabled: disabled.remove_at(disabled.find(file))
		elif file not in disabled: disabled.append(file)
		var list := ConfigFile.new()
		list.load(SETTINGS)
		list.set_value("mods", "disabled", disabled)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER_DIR))
		list.save(SETTINGS)
	var config := ConfigFile.new()
	config.load(SETTINGS)
	var allowed := _allowed_old(config)
	if enabled and not row.is_empty() and is_old(row): allowed[file] = game_version()
	else: allowed.erase(file)
	config.set_value("mods", "allowed_old", allowed)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER_DIR))
	config.save(SETTINGS)

## Mounts one pack and notes which mods it brought: the mods its directory declares (a
## res://mods/<id>/mod.json in the pack), or, when the directory cannot be read, res://mods/<id>
## folders that are new or that gained a BUILT marker (tools/modding/build_mod.gd writes it into
## the pack only, so a pack built from a source project that also holds res://mods/<id> is still
## recognised).
static func _mount(row: Dictionary) -> void:
	# Declared modules need no repeated directory scan of the preceding layers.
	var scan := (row.declared as Dictionary).is_empty()
	var folders := _mod_folders() if scan else PackedStringArray()
	var built := _built_ids() if scan else PackedStringArray()
	if not ProjectSettings.load_resource_pack(row.path, true, int(row.get("offset", 0))):
		row.error = "could not be read as a resource pack"; push_warning("[mods] could not load %s" % row.path); return
	if not COMPAT_LAYER.apply(row):
		row.error = "could not prepare the updated game paths"
		return
	row.mounted = true
	if not (row.declared as Dictionary).is_empty():
		for id: String in row.declared:
			if FileAccess.file_exists(MODS_ROOT.path_join(id).path_join("mod.json")): row.ids.append(id)
		return
	for id: String in _mod_folders():
		if id not in folders or (id not in built and FileAccess.file_exists(MODS_ROOT.path_join(id).path_join(BUILT))): row.ids.append(id)

## Settings → Mods: whether the pack is switched on for the next launch (not switched off, and
## not an old game-file replacer the player has not allowed for this game version). A patch pack
## follows the pack it patches.
static func switched_on(file: String) -> bool:
	var row := _row(file)
	if not str(row.get("patch_of", "")).is_empty(): return switched_on(str(row.patch_of))
	if not row.is_empty() and row.bundled:
		if not BUNDLED.is_on(str(row.bundle_id), bool(row.default_on)): return false
	elif file in disabled_files(): return false
	return row.is_empty() or not is_old(row) or _allowed(file)

## Old mods that replace game files (/mlp/ thread 43671981, 2026-11-03: an old menu and subtitle
## overhaul still mounted after updates hid the spa and the pause menu's Journal button, and
## reinstalling did not help because the mods folder survived). Like an update pack made for
## another version (world/update/resource_packs.gd patch_fits()), such a pack stays off until the player
## switches it on in Settings → Mods; that choice holds until the next game version. A mod that
## replaces no game file, declares no version, or declares this one is never held back, and
## neither is a pack whose replaced game files are all covered by an enabled patch pack made for
## exactly its version (covered, _link_patches()), and neither is a bundled pack whose replaced files
## were checked against this game version when it was staged (bundled_mods.json "checked_game").
static func is_old(row: Dictionary) -> bool:
	if bool(row.get("covered", false)) or (row.get("overrides", PackedStringArray()) as PackedStringArray).is_empty(): return false
	var checked := str(row.get("checked_game", ""))
	if not checked.is_empty() and not version_older(checked, game_version()): return false
	return version_older(str(row.get("game_version", "")), game_version())

static func game_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))

## True when `a` names an older game version than `b` by their leading numbers ("0.1.0-maredev"
## is older than "0.1.1.1", and equal to "0.1.0"). False when either has no version number.
static func version_older(a: String, b: String) -> bool:
	var x := _version_numbers(a); var y := _version_numbers(b)
	if x.is_empty() or y.is_empty(): return false
	for i in maxi(x.size(), y.size()):
		var p: int = x[i] if i < x.size() else 0
		var q: int = y[i] if i < y.size() else 0
		if p != q: return p < q
	return false

static func _version_numbers(text: String) -> Array:
	var found := RegEx.create_from_string("^\\s*v?(\\d+(?:\\.\\d+)*)").search(text)
	if found == null: return []
	return Array(found.get_string(1).split(".")).map(func(part: String) -> int: return int(part))

## A mod whose author field names the game itself ("Home: Equestria"); the Mods screen says it is
## a third-party mod (thread 43671981: the "Anonfilly (NPC)" mod did this).
static func claims_game_author(author: String) -> bool:
	var plain := RegEx.create_from_string("[^a-z]").sub(author.to_lower(), "", true)
	var game := RegEx.create_from_string("[^a-z]").sub(str(ProjectSettings.get_setting("application/config/name", "Home: Equestria")).to_lower(), "", true)
	return not plain.is_empty() and (plain == game or plain == "homeequestria")

static func _allowed(file: String) -> bool:
	var config := ConfigFile.new()
	if config.load(SETTINGS) != OK: return false
	return str(_allowed_old(config).get(file, "")) == game_version()

static func _allowed_old(config: ConfigFile) -> Dictionary:
	var value: Variant = config.get_value("mods", "allowed_old", {})
	return (value as Dictionary).duplicate() if value is Dictionary else {}

## Reads a pack's directory without mounting it: the game files it replaces, the mods it declares
## (declared: {id: {name, version, author, patches}} from each res://mods/<id>/mod.json), the game
## version its mod.json files declare (or, failing that, the version tools/modding/build_mod.gd
## stamped into its BUILT marker), and the first mod's name, author and version.
static func _inspect(row: Dictionary) -> void:
	var index := COMPAT_LAYER.prepare(row, pack_index(str(row.path), int(row.get("offset", 0))))
	row.index = index
	var manifests := {}   # id -> {json, built}
	var overrides: PackedStringArray = row.overrides
	for path: String in index:
		if path.begins_with(MODS_ROOT + "/"):
			if path.get_base_dir().get_base_dir() == MODS_ROOT and path.get_file() in ["mod.json", BUILT]:
				var id := path.get_base_dir().get_file()
				if not manifests.has(id): manifests[id] = {}
				manifests[id][path.get_file()] = parse(pack_text(str(row.path), index[path]))
			continue
		if path.begins_with("res://.godot/"): continue
		var shown := _game_file(path)
		if not shown.is_empty() and shown not in overrides: overrides.append(shown)
	overrides.sort()
	var ids := manifests.keys(); ids.sort()
	var patches: Dictionary = row.patches
	for id: String in ids:
		var doc: Variant = manifests[id].get("mod.json")
		var built: Variant = manifests[id].get(BUILT)
		var version := ""
		if doc is Dictionary and doc.get("game_version") is String: version = str(doc.game_version).strip_edges()
		if version.is_empty() and built is Dictionary: version = str(built.get("game_version", "")).strip_edges()
		if not version.is_empty() and (str(row.game_version).is_empty() or version_older(version, str(row.game_version))): row.game_version = version
		if not doc is Dictionary: continue
		var info := {"name": str(doc.get("name", id)), "version": str(doc.get("version", "")).strip_edges(), "author": str(doc.get("author", "")), "scenario": {}, "depends": {},
			"api": maxi(0, api_number(doc.get("api", 0))), "live_switch": doc.get("live_switch") == true}
		# The mods it needs, for the load order (_depends_first()); a wrong shape is reported later.
		if doc.get("depends") is Dictionary: info.depends = (doc.depends as Dictionary).duplicate()
		if doc.get("scenario") is Dictionary and doc.scenario.get("id") is String and RegEx.create_from_string(ID_PATTERN).search(str(doc.scenario.id)) != null:
			info.scenario = {"id": str(doc.scenario.id), "name": str(doc.scenario.get("name", doc.scenario.id)) if doc.scenario.get("name", doc.scenario.id) is String else str(doc.scenario.id)}
		# Only generated first-party entries can supply an old patch ID. This
		# version follows the parent and never grants privileges to an update.
		if row.bundled and bundled_dir == BUNDLED.INTERNAL and int(row.offset) > 0 and id == row.bundle_id and doc.get("integrated") is Dictionary:
			row.integrated = (doc.integrated as Dictionary).duplicate()
		row.declared[id] = info
		if str(row.title).is_empty() and doc.get("name") is String: row.title = str(doc.name).strip_edges()
		if str(row.author).is_empty() and doc.get("author") is String: row.author = str(doc.author).strip_edges()
		if str(row.version).is_empty() or (row.bundled and id == row.bundle_id and not str(info.version).is_empty()): row.version = info.version
		if doc.get("patches") is Dictionary:
			for target: Variant in doc.patches:
				if not patches.has(str(target)): patches[str(target)] = str(doc.patches[target]).strip_edges()
	_plan_hooked(row)

## mod.json "api" as a whole number; -1 when it is not one (2026-12-03: JSON numbers are floats).
static func api_number(value: Variant) -> int:
	if (value is int or value is float) and float(value) >= 0.0 and float(value) == floorf(float(value)): return int(value)
	return -1

## The hooked-files table (hooked_override in tests): {"format": 1, "mods": {<id>: {up_to, since, files, why}}}.
## A missing or unreadable file is an empty table.
static func hooked_table(path := HOOKED_FILES) -> Dictionary:
	var doc: Variant = hooked_override if hooked_override is Dictionary else (parse(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null)
	if not doc is Dictionary or not doc.get("mods") is Dictionary: return {"format": 1, "mods": {}}
	return doc

## Reads the game's own bytes of every hooked file once, before any mod pack replaces them.
static func _snapshot_hooked() -> void:
	var table: Dictionary = hooked_table().mods
	for id: Variant in table:
		var spec: Variant = table[id]
		if not spec is Dictionary or not spec.get("files") is Array: continue
		for path: Variant in spec.files:
			if not path is String or _base_bytes.has(path): continue
			var remap := str(path) + ".remap"
			_base_bytes[path] = {"file": FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null,
				"remap": FileAccess.get_file_as_bytes(remap) if FileAccess.file_exists(remap) else null}

## The files of this pack the game will take back (row.hooked; the restore makes it real): the pack
## carries a listed mod id at a version not newer than "up_to", and replaces the listed file. A mod
## that declares "api" 1 or more never matches: a new pack that ships a whole copy means it.
static func _plan_hooked(row: Dictionary) -> void:
	var table: Dictionary = hooked_table().mods
	var out := PackedStringArray()
	var from := {}
	for id: String in _ids_of(row):
		var spec: Variant = table.get(id)
		if not spec is Dictionary or not spec.get("files") is Array: continue
		var info: Variant = (row.declared as Dictionary).get(id)
		if info is Dictionary and int(info.get("api", 0)) >= 1: continue
		var version := _version_of(row, id)
		if version_older(str(spec.get("up_to", "")), version): continue
		for path: Variant in spec.files:
			if path is String and path in (row.overrides as PackedStringArray) and path not in out:
				out.append(path); from[path] = [id, version, str(spec.get("since", ""))]
	row.hooked = out
	row.hooked_from = from

## Mounts one restore pack with the game's own bytes of the row's hooked files. In a source run the
## game has <path> and no .remap, so a <path>.remap pointing at <path> is added: an old pack's own
## .remap cannot send the path elsewhere. Scripts already loaded are loaded again.
static func _restore_hooked(row: Dictionary) -> void:
	row.hooked_done = true
	var kept := PackedStringArray()
	var folder := ProjectSettings.globalize_path(HOOKED_DIR)
	DirAccess.make_dir_recursive_absolute(folder)
	var target := folder.path_join("%d.pck" % _serial); _serial += 1
	var packer := PCKPacker.new()
	var why := ""
	if packer.pck_start(target) != OK: why = "cannot write %s" % target
	var n := 0
	for path: String in (row.hooked as PackedStringArray):
		if not why.is_empty(): break
		var snap: Variant = _base_bytes.get(path)
		if not snap is Dictionary or (snap.file == null and snap.remap == null):
			_hooked_failed(row, path, "the game has no copy of it"); continue
		var items := {}
		if snap.file != null: items[path] = snap.file
		if snap.remap != null: items[path + ".remap"] = snap.remap
		else: items[path + ".remap"] = ("[remap]\n\npath=\"%s\"\n" % path).to_utf8_buffer()
		for at: String in items:
			var source := folder.path_join("%s_%d" % [target.get_file().get_basename(), n]); n += 1
			var file := FileAccess.open(source, FileAccess.WRITE)
			if file == null: why = "cannot write %s" % source; break
			file.store_buffer(items[at]); file.close()
			if packer.add_file(at, source) != OK: why = "cannot add %s to %s" % [at, target]; break
		if why.is_empty(): kept.append(path)
	if why.is_empty() and packer.flush() != OK: why = "cannot write %s" % target
	if why.is_empty() and not kept.is_empty() and not ProjectSettings.load_resource_pack(target, true): why = "cannot mount %s" % target
	if not why.is_empty():
		for path: String in kept: _hooked_failed(row, path, why)
		row.hooked = PackedStringArray(); return
	row.hooked = kept
	for path: String in kept:
		var from: Array = (row.hooked_from as Dictionary).get(path, ["?", "?", "?"])
		print("[mods] hooked %s: %s %s carries a whole copy; the game's own copy loads (hooks since %s)" % [path, from[0], from[1], from[2]])
		if not ResourceLoader.has_cached(path): continue
		# CACHE_MODE_REPLACE may keep a cached GDScript's old source (GDScriptCache), so a script
		# already loaded from the old copy also gets the game's text and recompiles (2026-12-03).
		var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
		var snap: Dictionary = _base_bytes[path]
		if loaded is GDScript and snap.file != null:
			var text := (snap.file as PackedByteArray).get_string_from_utf8()
			if (loaded as GDScript).source_code != text:
				(loaded as GDScript).source_code = text
				if (loaded as GDScript).reload() != OK: push_warning("[mods] hooked %s: the game's copy did not recompile" % path)

static func _hooked_failed(row: Dictionary, path: String, why: String) -> void:
	var from: Array = (row.hooked_from as Dictionary).get(path, ["?", "?", "?"])
	print("[mods] hooked %s: could not restore the game's copy (%s); %s's copy loads" % [path, why, from[0]])

## The version of mod `id` a row carries (its mod.json, else the bundled manifest's).
static func _version_of(row: Dictionary, id: String) -> String:
	var info: Variant = (row.declared as Dictionary).get(id)
	if info is Dictionary and not str(info.version).is_empty(): return str(info.version)
	return str(row.version) if row.bundled and row.bundle_id == id else ""

static func _ids_of(row: Dictionary) -> Array:
	var out: Array = (row.declared as Dictionary).keys()
	if row.bundled and str(row.bundle_id) not in out: out.append(str(row.bundle_id))
	return out

## A bundled mod and a pack the player installed with the same mod id: the higher version loads;
## the other is not mounted and says "superseded by <title> <version>". Equal versions keep the
## bundled one.
static func _supersede(rows: Array) -> void:
	for user: Dictionary in rows:
		if user.bundled: continue
		for bundled: Dictionary in rows:
			if not bundled.bundled or not str(bundled.superseded_by).is_empty(): continue
			for id: String in _ids_of(user):
				if id not in _ids_of(bundled): continue
				var mine := _version_of(user, id); var theirs := _version_of(bundled, id)
				var loser: Dictionary = bundled if BUNDLED.newer(mine, theirs) else user
				var winner: Dictionary = user if loser == bundled else bundled
				loser.superseded_by = "%s %s" % [winner.title, _version_of(winner, id)]
				loser.enabled = false
				loser.reason = "Superseded by %s %s%s." % [winner.title, _version_of(winner, id), " (bundled with the game)" if winner.bundled else " (in your mods folder)"]
				break
			if not str(user.superseded_by).is_empty(): break
	# Two packs in the mods folder with the same mod id (dev 2026-12-07: unfplap 0.7.0 and 0.7.2 were
	# both mounted, so 0.7.0's files that 0.7.2 dropped stayed in the game): the higher version loads,
	# the other is off and says so. Equal versions keep the file that sorts last (usually the newer name).
	for a: Dictionary in rows:
		if a.bundled or not str(a.superseded_by).is_empty(): continue
		for b: Dictionary in rows:
			if b == a or b.bundled or not str(b.superseded_by).is_empty(): continue
			for id: String in _ids_of(a):
				if id not in _ids_of(b): continue
				var va := _version_of(a, id); var vb := _version_of(b, id)
				var a_wins := BUNDLED.newer(va, vb) or (not BUNDLED.newer(vb, va) and str(a.file) > str(b.file))
				var winner: Dictionary = a if a_wins else b
				var loser: Dictionary = b if a_wins else a
				loser.superseded_by = "%s %s" % [winner.title, _version_of(winner, id)]
				loser.enabled = false
				loser.reason = "Superseded by %s %s (%s in your mods folder). You can remove this copy." % [winner.title, _version_of(winner, id), winner.file]
				break
			if not str(a.superseded_by).is_empty(): break

## A pack carrying a mod the game now has built in (BUILT_IN) stays off, with the reason on the
## Mods screen. It has no switch: like a superseded copy, it follows the thing that replaced it.
static func _built_in(rows: Array) -> void:
	var integrated := {}
	for row: Dictionary in rows:
		if row.has("integrated") and str(row.superseded_by).is_empty():
			integrated.merge(row.integrated)
	for row: Dictionary in rows:
		if not str(row.superseded_by).is_empty(): continue
		for id: String in _ids_of(row):
			if bundled_dir == BUNDLED.INTERNAL and CORE_TOWN.has(id):
				row.superseded_by = "the game"
				row.enabled = false
				row.reason = "The game already includes the Ponyville overhaul."
				break
			if integrated.has(id) and not BUNDLED.newer(_version_of(row, id), str(integrated[id])):
				row.superseded_by = "the integrated fixes"
				row.enabled = false
				row.reason = "The bundled mod already includes these fixes."
				break
			if not BUILT_IN.has(id): continue
			row.superseded_by = "the game"
			row.enabled = false
			row.reason = "Part of the game since %s, so this pack stays off. You can remove it." % str(BUILT_IN[id])
			break

## Patch packs: each finds the pack it patches (the copy of that mod that is not superseded). It
## loads only while that pack is on and carries exactly the version it was made for; a pack whose
## replaced game files are all replaced again by such a patch is "covered" and never held as old.
static func _link_patches(rows: Array) -> void:
	for patch: Dictionary in rows:
		var targets: Dictionary = patch.patches
		if targets.is_empty(): continue
		for target: String in targets:
			var parent: Dictionary = {}
			for row: Dictionary in rows:
				if row != patch and target in _ids_of(row) and str(row.superseded_by).is_empty(): parent = row; break
			if parent.is_empty():
				patch.reason = "Patch for %s %s, which is not installed." % [target, targets[target]]
				patch.enabled = false; continue
			patch.patch_of = parent.file
			(parent.patched_by as Array).append({"file": patch.file, "title": patch.title, "version": patch.version, "bundled": patch.bundled})
			var found := _version_of(parent, target)
			if patch.bundled: patch.enabled = bool(parent.enabled)
			else: patch.enabled = patch.enabled and bool(parent.enabled)
			if not BUNDLED.satisfies(found, "=" + str(targets[target])):
				patch.enabled = false
				patch.reason = "Made for %s %s; %s is installed, so it stays off." % [parent.title, targets[target], found if not found.is_empty() else "another version"]
			elif not parent.enabled:
				patch.reason = "Off while %s is off." % parent.title
			elif patch.enabled and not is_old(patch):
				# A hooked file counts as covered: the game takes it back after the group mounts, so
				# a compat pack that stops shipping it must not leave its parent held (2026-12-03).
				var mine: PackedStringArray = patch.overrides
				var hooked: PackedStringArray = parent.get("hooked", PackedStringArray())
				if not (parent.overrides as PackedStringArray).is_empty() and Array(parent.overrides).all(func(path: String) -> bool: return path in mine or path in hooked):
					parent.covered = true
			break

## After holding: a patch pack whose parent was held stays off with it.
static func _settle_patches(rows: Array) -> void:
	for patch: Dictionary in rows:
		if str(patch.patch_of).is_empty(): continue
		for parent: Dictionary in rows:
			if parent.file == patch.patch_of and not parent.enabled and patch.enabled:
				patch.enabled = false
				patch.reason = "Off while %s is held: %s" % [parent.title, parent.reason]

## Old packs that replace game files: held off unless the player allowed them for this game
## version; an allowed one whose copies of game scripts do not compile any more is held too.
static func _hold(row: Dictionary) -> void:
	if not row.enabled or not is_old(row): return
	if not _allowed(str(row.file)):
		row.enabled = false; row.held = true
		row.reason = "Made for game %s (this is %s) and replaces %d game file(s). Kept off; switch it on to use it anyway." % [row.game_version, game_version(), row.overrides.size()]
		push_warning("[mods] %s is off: made for game %s (this is %s) and replaces %d game file(s): %s. Switch it on in Settings → Mods to use it anyway." % [row.file, row.game_version, game_version(), row.overrides.size(), ", ".join(row.overrides.slice(0, 8))])
		return
	row.checked = true
	var broken := compile_check(row)
	if broken.is_empty(): return
	row.enabled = false; row.held = true
	row.reason = "Kept off: its copy of %s does not work with this game version." % broken.trim_prefix("res://")
	push_warning("[mods] %s is off: its copy of %s does not work with this game version (%s)" % [row.file, broken, game_version()])

## Compiles each game script an old pack replaces from the pack's own text, before the pack
## replaces anything. The pack's new files (paths the game does not have) are mounted first, copied
## into a small pack of their own, so the copies can reach them; nothing at a game path changes.
## (load_resource_pack(replace_files = false) is not enough: in a source run the game's files are
## not in a pack, so it would replace them.) Returns the first script that does not compile, or "".
## Copies kept only as binary tokens cannot be checked and pass.
static func compile_check(row: Dictionary) -> String:
	var index: Dictionary = row.get("index", {})
	var scripts: Array = []
	for path: String in row.overrides:
		if path.get_extension() != "gd": continue
		var text := ""
		if index.has(path): text = _checked_text(row, path, index[path])
		if not text.is_empty(): scripts.append([path, text])
	if scripts.is_empty(): return ""
	_mount_new_files(row)
	for item: Array in scripts:
		var check := GDScript.new()
		check.source_code = RegEx.create_from_string("(?m)^class_name\\s+\\w+\\s*").sub(str(item[1]), "", true)
		if check.reload() != OK: return str(item[0])
	return ""

static func _checked_text(row: Dictionary, path: String, entry: Array) -> String:
	var cooked: Dictionary = row.get("converted", {})
	if cooked.has(path): return (cooked[path] as PackedByteArray).get_string_from_utf8()
	return pack_text(str(row.path), entry)


## Mounts the files of a pack that the game does not have (none of its replacements) as a pack of
## their own in user://mods/.check/.
static func _mount_new_files(row: Dictionary) -> void:
	var index: Dictionary = row.get("index", {})
	var source := FileAccess.open(str(row.path), FileAccess.READ)
	if source == null: return
	var folder := ProjectSettings.globalize_path(CHECK_DIR)
	DirAccess.make_dir_recursive_absolute(folder)
	var target := folder.path_join("%d.pck" % _serial); _serial += 1
	var packer := PCKPacker.new()
	if packer.pck_start(target) != OK: return
	var n := 0
	for path: String in index:
		var entry: Array = index[path]
		if (int(entry[2]) & 3) != 0 or FileAccess.file_exists(path) or not _game_file(path).is_empty(): continue
		source.seek(int(entry[0]))
		var copy := folder.path_join("%s_%d" % [target.get_file().get_basename(), n]); n += 1
		var file := FileAccess.open(copy, FileAccess.WRITE)
		if file == null: continue
		var cooked: Dictionary = row.get("converted", {})
		file.store_buffer(cooked[path] if cooked.has(path) else source.get_buffer(int(entry[1])))
		file.close()
		packer.add_file(path, copy)
	packer.flush()
	if n > 0: ProjectSettings.load_resource_pack(target, true)

## A compile check (compile_check()) may have loaded game scripts this pack replaces; once the pack
## is mounted, those cached scripts are recompiled from the pack's copies so they do not shadow them.
static func _refresh_checked(row: Dictionary) -> void:
	var index: Dictionary = row.get("index", {})
	for path: String in row.overrides:
		if path.get_extension() != "gd" or not index.has(path) or not ResourceLoader.has_cached(path): continue
		var script := ResourceLoader.get_cached_ref(path) as GDScript
		var text := _checked_text(row, path, index[path])
		if script == null or text.is_empty(): continue
		script.source_code = text
		if script.reload() != OK: push_warning("[mods] %s: %s did not recompile from the pack" % [row.file, path])

## The game file a pack path replaces, or "" when the game has none there. Exported games keep
## scripts as .gdc behind a .remap and assets behind a .import, so either form counts.
static func _game_file(path: String) -> String:
	var base := path.trim_suffix(".remap").trim_suffix(".import")
	if base.get_extension() == "gdc": base = base.get_basename() + ".gd"
	for candidate: String in [base, base + ".remap", base + ".import"]:
		if FileAccess.file_exists(candidate): return base
	if base.get_extension() == "gd" and FileAccess.file_exists(base.get_basename() + ".gdc"): return base
	return ""

## A pack's directory, {res:// path: [offset, size, flags]}, read from its header (Godot's
## PackedSourcePCK format 2 and 3); empty when the file is not a plain pack or its directory is
## encrypted.
static func pack_index(path: String, start := 0) -> Dictionary:
	var out := {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or start < 0 or file.get_length() - start < 40: return out
	file.seek(start)
	if file.get_32() != 0x43504447: return out   # "GDPC"
	var format := file.get_32()
	file.get_32(); file.get_32(); file.get_32()   # Godot version
	var flags := file.get_32()
	if format < 2 or format > 3 or (flags & 1) != 0: return out
	var base := file.get_64()
	if (flags & 2) != 0: base += start
	if format == 3:
		var at := start + file.get_64()
		if at < start or at > file.get_length() - 4: return out
		file.seek(at)
	else:
		for i in 16: file.get_32()
	var count := file.get_32()
	if count > 1000000: return out
	for i in count:
		var length := file.get_32()
		if length > 4096 or file.eof_reached(): break
		var bytes := file.get_buffer(length)
		var end := bytes.find(0)
		var name := (bytes.slice(0, end) if end >= 0 else bytes).get_string_from_utf8()
		var offset := file.get_64(); var size := file.get_64()
		file.get_buffer(16)   # md5
		var file_flags := file.get_32()
		if not name.begins_with("res://"): name = "res://" + name
		out[name] = [base + offset, size, file_flags]
	return out

## The text of one file in a pack's directory (pack_index()), or "" when it is encrypted or a
## removal entry.
static func pack_text(path: String, entry: Array) -> String:
	if (int(entry[2]) & 3) != 0 or int(entry[1]) > 1 << 20: return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return ""
	file.seek(int(entry[0]))
	return file.get_buffer(int(entry[1])).get_string_from_utf8()

static func _built_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for id: String in _mod_folders():
		if FileAccess.file_exists(MODS_ROOT.path_join(id).path_join(BUILT)): out.append(id)
	return out

static func _mod_folders() -> PackedStringArray:
	return DirAccess.get_directories_at(MODS_ROOT) if DirAccess.dir_exists_absolute(MODS_ROOT) else PackedStringArray()

static func read_manifest(id: String, row: Dictionary) -> Dictionary:
	var mod := {"id": id, "name": id, "version": "", "author": "", "description": "", "game_version": "",
		"entry": "", "extends": [], "depends": {}, "patches": {}, "update_url": "", "scenario": {}, "file": row.file,
		"bundled": bool(row.get("bundled", false)), "enabled": row.enabled, "errors": [], "api": 0}
	if row.has("integrated") and row.bundle_id == id: mod.integrated = row.integrated
	var errors: Array = mod.errors
	var regex := RegEx.create_from_string(ID_PATTERN)
	if regex.search(id) == null: errors.append("folder name must be lower-case letters, digits or _")
	var path := MODS_ROOT.path_join(id).path_join("mod.json")
	var doc: Variant = parse(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if not doc is Dictionary: errors.append("no readable %s" % path); return mod
	for key: String in ["name", "version", "author", "description", "game_version", "entry"]:
		if doc.has(key):
			if doc[key] is String: mod[key] = str(doc[key]).strip_edges()
			else: errors.append("%s must be text" % key)
	if doc.has("id") and str(doc.id) != id: errors.append("id \"%s\" does not match its folder" % str(doc.id))
	if doc.has("extends"):
		if doc.extends is Array and (doc.extends as Array).all(func(p: Variant) -> bool: return p is String): mod.extends = doc.extends.duplicate()
		else: errors.append("extends must be a list of script paths")
	# Dependencies and patch targets: {"<mod id>": "<version spec>"} (bundled_mods.gd satisfies()).
	for key: String in ["depends", "patches"]:
		if not doc.has(key): continue
		if doc[key] is Dictionary and (doc[key] as Dictionary).keys().all(func(k: Variant) -> bool: return regex.search(str(k)) != null) \
				and (doc[key] as Dictionary).values().all(func(v: Variant) -> bool: return v is String):
			mod[key] = (doc[key] as Dictionary).duplicate()
		else: errors.append("%s must map mod ids to versions, like {\"other_mod\": \">=1.0.0\"}" % key)
	if doc.get("update_url") is String and str(doc.update_url).begins_with("https://"): mod.update_url = str(doc.update_url)
	# The hook API the mod was made for (2026-12-03): missing = 0, an old pack with every compat rule.
	if doc.has("api"):
		if api_number(doc.api) < 0: errors.append("api must be a whole number")
		else:
			mod.api = api_number(doc.api)
			if int(mod.api) > HOOK_API: print("[mods] hook api: %s wants api %d; this game has %d" % [id, int(mod.api), HOOK_API])
	# A scenario (world/modding/scenario.gd): a broken one stops the mod, like a broken entry.
	if doc.has("scenario"):
		var scenario_script := load(SCENARIO_PATH) as GDScript
		var parsed: Dictionary = scenario_script.call("parse", doc.scenario, id) if scenario_script != null else {"scenario": {}, "error": "scenario support is missing"}
		if not str(parsed.error).is_empty(): errors.append(str(parsed.error))
		else: mod.scenario = parsed.scenario
	# Any other key is the mod's own business (or a newer game's): ignored.
	if not str(mod.entry).is_empty() and not ResourceLoader.exists(str(mod.entry)): errors.append("entry %s is missing" % mod.entry)
	return mod

## mod.json "depends": a mod whose dependency is not running, or runs an older version than it
## needs, gets an error and does not run (repeated until stable: that can stop its dependants).
## Mods whose needs loop back to themselves (a needs b, b needs a) cannot load one before the
## other, so none of them runs and each says which loop it is in (player board #57).
static func _check_depends() -> void:
	var by_id := {}
	for mod: Dictionary in mods:
		if mod.enabled and mod.errors.is_empty() and not by_id.has(mod.id): by_id[mod.id] = mod
	var loops := {}   # mod id -> [ids around the loop, starting and ending with it]
	for id: String in by_id:
		var path := _need_loop(id, id, by_id, [id])
		if not path.is_empty(): loops[id] = path
	for id: String in loops:
		var path: Array = loops[id]
		var names := PackedStringArray(path.map(func(other: String) -> String: return _mod_title(other)))
		(by_id[id].errors as Array).append("needs %s, which needs it back (a loop: %s); one of them must stop needing the other" % [names[1], " needs ".join(names)])
	var changed := true
	while changed:
		changed = false
		var running := {}
		for mod: Dictionary in mods:
			if mod.enabled and mod.errors.is_empty():
				running[mod.id] = str(mod.version)
				if mod.has("integrated"): running.merge(mod.integrated)
		if bundled_dir == BUNDLED.INTERNAL: running.merge(CORE_TOWN)
		for mod: Dictionary in mods:
			if not mod.enabled or not mod.errors.is_empty(): continue
			for id: String in mod.depends:
				var spec := str(mod.depends[id])
				var need := "needs %s%s" % [_mod_title(id), _spec_words(spec)]
				if not running.has(id):
					# A switched-off pack is not mounted, so its mods are known only from its directory.
					var present := mods.any(func(other: Dictionary) -> bool: return other.id == id) \
						or packs.any(func(row: Dictionary) -> bool: return (row.get("declared", {}) as Dictionary).has(id))
					mod.errors.append(need + (" (it is switched off or not loaded)" if present else " (not installed)"))
				elif not BUNDLED.satisfies(str(running[id]), spec):
					mod.errors.append(need + " (%s is installed)" % running[id])
				else: continue
				changed = true
				break

## The ids from `id` through the needs of running mods back to `start` ([start, ..., start]), or []
## when its needs never lead back. `seen` is the path so far; each mod is walked once per path.
static func _need_loop(start: String, id: String, by_id: Dictionary, seen: Array) -> Array:
	var mod: Variant = by_id.get(id)
	if not mod is Dictionary: return []
	for need: String in (mod as Dictionary).depends:
		if need == start: return seen + [start]
		if need in seen: continue
		var path := _need_loop(start, need, by_id, seen + [need])
		if not path.is_empty(): return path
	return []

## A mod's name for the player ("Bakery Core"), else its id when it is not installed.
static func _mod_title(id: String) -> String:
	for mod: Dictionary in mods:
		if mod.id == id and not str(mod.name).strip_edges().is_empty(): return str(mod.name)
	for row: Dictionary in packs:
		var info: Variant = (row.get("declared", {}) as Dictionary).get(id)
		if info is Dictionary and not str(info.get("name", "")).strip_edges().is_empty(): return str(info.name)
	return id

## A "depends" version spec in plain words: ">=1.2" is " 1.2 or newer", "" and "*" say nothing.
static func _spec_words(spec: String) -> String:
	var text := spec.strip_edges()
	if text.is_empty() or text == "*": return ""
	for pair: Array in [[">=", " %s or newer"], ["<=", " %s or older"], ["==", " %s"], [">", " newer than %s"], ["<", " older than %s"], ["=", " %s"]]:
		if text.begins_with(str(pair[0])): return str(pair[1]) % text.substr(str(pair[0]).length()).strip_edges()
	return " %s or newer" % text

## mod.json "depends" and the load order (player board #57): a pack mounts after the packs that
## carry the mods it needs, so their files, data merges, script extensions and entry scripts come
## first. A pack whose needs are later in the list waits for them and every other pack keeps its
## place; a patch pack stays right after the pack it patches. Packs whose needs loop keep their
## order (_check_depends() stops and reports them). Without any "depends" the order is unchanged.
static func _depends_first(ordered: Array) -> Array:
	var groups: Array = []   # a pack and the patch packs right after it
	for row: Dictionary in ordered:
		var last: Array = groups.back() if not groups.is_empty() else []
		if not str(row.get("patch_of", "")).is_empty() and last.any(func(other: Dictionary) -> bool: return other.file == row.patch_of): last.append(row)
		else: groups.append([row])
	var owner := {}   # mod id -> the group that carries it (a superseded copy never mounts)
	for i in groups.size():
		for row: Dictionary in groups[i]:
			if not str(row.get("superseded_by", "")).is_empty(): continue
			for id: String in _ids_of(row):
				if not owner.has(id): owner[id] = i
			for alias: String in row.get("integrated", {}):
				if not owner.has(alias): owner[alias] = i
	var waits: Array = []   # group index -> the group indexes it waits for
	var any := false
	for i in groups.size():
		var list: Array = []
		for row: Dictionary in groups[i]:
			for id: String in row.declared:
				var info: Variant = row.declared[id]
				var needs: Variant = (info as Dictionary).get("depends", {}) if info is Dictionary else {}
				if not needs is Dictionary: continue
				for need: Variant in needs:
					var at: int = owner.get(str(need), -1)
					if at >= 0 and at != i and at not in list: list.append(at)
		any = any or not list.is_empty()
		waits.append(list)
	if not any: return ordered
	var placed := {}
	var out: Array = []
	while placed.size() < groups.size():
		var next := -1
		for i in groups.size():
			if not placed.has(i) and (waits[i] as Array).all(func(j: int) -> bool: return placed.has(j)): next = i; break
		if next < 0:
			# The rest wait on a loop: they keep their order.
			for i in groups.size():
				if not placed.has(i): placed[i] = true; out.append_array(groups[i])
			break
		placed[next] = true
		out.append_array(groups[next])
	return out

## Deep-merges each mod's res://mods/<id>/merge/<path>.json over the game's res://<path>.json
## (dictionaries merge key by key, lists append, anything else replaces; later mods win) and mounts
## the results as one more pack, so every reader sees the merged data.
static func apply_merges(list: Array) -> void:
	var merged := {}   # res:// target -> Variant
	for mod: Dictionary in list:
		var root := MODS_ROOT.path_join(mod.id).path_join("merge")
		for source: String in _files_under(root):
			if source.get_extension().to_lower() != "json": continue
			var target := OLD_IDS.canon_path("res://" + source.trim_prefix(root + "/"))
			# A translated override has both a raw and an adapted mount.
			# Read it once, preferring the file in the current namespace.
			if root.path_join(target.trim_prefix("res://")) != source and FileAccess.file_exists(root.path_join(target.trim_prefix("res://"))): continue
			var patch: Variant = parse(FileAccess.get_file_as_string(source))
			if patch == null: push_warning("[mods] %s: %s is not valid JSON" % [mod.id, source]); continue
			var base: Variant = merged.get(target, JSON.parse_string(FileAccess.get_file_as_string(target)) if FileAccess.file_exists(target) else null)
			merged[target] = deep_merge(base, patch)
	if merged.is_empty(): return
	# One folder per game process (2026-12-03): a second process (a headless tool, a second game)
	# rewrote the shared merged.pck under a running game, whose mounted pack then read garbage at
	# the old offsets (the background catalogue failed to parse and the town lost its residents).
	var parent := ProjectSettings.globalize_path(MERGED)
	_clear_stale_merges(parent)
	var folder := parent.path_join(str(OS.get_process_id()))
	DirAccess.make_dir_recursive_absolute(folder)
	var packer := PCKPacker.new()
	var pack := folder.path_join("merged.pck")
	if packer.pck_start(pack) != OK: push_warning("[mods] could not write %s" % pack); return
	var n := 0
	for target: String in merged:
		var file_path := folder.path_join("%d.json" % n); n += 1
		var file := FileAccess.open(file_path, FileAccess.WRITE)
		if file == null: continue
		file.store_string(JSON.stringify(merged[target], "\t")); file.close()
		packer.add_file(target, file_path)
	packer.flush()
	if not ProjectSettings.load_resource_pack(pack, true): push_warning("[mods] could not mount merged data")
	else: print("[mods] merged %d data file(s)" % merged.size())

## Removes merge folders of game processes that have ended (and the old shared merged.pck).
static func _clear_stale_merges(parent: String) -> void:
	if not DirAccess.dir_exists_absolute(parent): return
	if FileAccess.file_exists(parent.path_join("merged.pck")): DirAccess.remove_absolute(parent.path_join("merged.pck"))
	for name in DirAccess.get_files_at(parent):
		if name.ends_with(".json"): DirAccess.remove_absolute(parent.path_join(name))
	for name in DirAccess.get_directories_at(parent):
		if not name.is_valid_int() or int(name) == OS.get_process_id() or OS.is_process_running(int(name)): continue
		var old := parent.path_join(name)
		for file in DirAccess.get_files_at(old): DirAccess.remove_absolute(old.path_join(file))
		DirAccess.remove_absolute(old)

## JSON text, or null when it is not valid (quietly: a broken mod must not flood the log).
static func parse(text: String) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(text) == OK else null

static func deep_merge(base: Variant, patch: Variant) -> Variant:
	if base is Dictionary and patch is Dictionary:
		var out: Dictionary = (base as Dictionary).duplicate(true)
		for key: Variant in patch: out[key] = deep_merge(out.get(key), patch[key])
		return out
	if base is Array and patch is Array: return (base as Array) + (patch as Array)
	return patch

## Script extensions: each listed script `extends "res://<game script>"` and takes over that path,
## so everything that loads the game script afterwards gets the mod's subclass. Two mods extending
## one script chain in load order. Scripts already loaded before boot() (Settings' own preloads,
## XR tools) cannot be extended.
##
## A plain take_over_path() left the subclass named after the mod's file while the parser read
## the game's file for that path, so every later `preload()` of the game script failed to parse
## (player board #40). Instead what stands at the game path is copied to BASES as N_hash.gd, the mod's
## source is compiled at the game path extending that copy, and preloads find the class they expect.
## In an exported game the game script is binary tokens (x.gdc behind x.gd.remap): the copy is
## then N_hash.gdc behind N_hash.gd.remap and the mod extends N_hash.gd, the way the exported game reaches its
## own scripts (Godot names a script's class after its .gd path, so extending "N.gdc" directly
## cannot compile; the remap technique comes from HorseBucker's Watch Party loader, ported here).
## A copy never keeps the game script's global class_name: source copies drop the line, token
## copies rename the class (_tokens_renamed()). When an extension cannot compile, the game script
## stays the game's own, every extension that mod already applied is undone, and the mod gets the
## error "could not extend <path> in this build" and does not run. A listed script that extends
## no script path (a mod's own boot script) is only loaded, as before. Relative paths in an
## extending script resolve against the game path.
const BASES := "user://mods/.bases"
## The resource cache does not own what it lists: an extension nothing references is freed and
## the next load() reads the game script from disk again.
static var extensions: Array[Script] = []
## Keep in-process copies distinct when a tool runs boot() more than once.
static var _serial := 0
static var _extends_line := RegEx.create_from_string("(?m)^extends\\s+[\"']([^\"']+)[\"']")
static var _static_field := RegEx.create_from_string("\\bstatic\\s+var\\b")
# Empty containers contain no initializer expressions. A populated
# literal can run arbitrary code and still needs both setup passes.
static var _plain_field := RegEx.create_from_string("^[ \\t]+\\w+(?:[ \\t]*:[ \\t]*\\w+)?(?:[ \\t]*:?=[ \\t]*(?:true|false|null|\\{\\}|\\[\\]))?[ \\t\\r]*$")

static var _script_preload := RegEx.create_from_string("\\bpreload\\s*\\(\\s*(?:[\"']([^\"']+\\.gd)[\"']\\s*\\))?")

## Preserve both original static initialization passes if a mod might run code
## while its own script is loading. Plain fields cannot reorder later mods.
static func _has_static_setup(code: String, seen: Dictionary = {}) -> bool:
	if code.contains("_static_init"): return true
	for field: RegExMatch in _static_field.search_all(code):
		var declaration := code.substr(field.get_end()).get_slice("\n", 0)
		if _plain_field.search(declaration) == null: return true
	# A helper can snapshot the resource currently at the target before its
	# mod takes over (Watch Party's hooks.gd). Follow uncached source imports
	# and retain the original load order for opaque or relative dependencies.
	for imported: RegExMatch in _script_preload.search_all(code):
		var path := imported.get_string(1)
		if path.is_empty() or seen.size() >= 128: return true
		if seen.has(path) or ResourceLoader.has_cached(path): continue
		if not path.begins_with("res://") or not FileAccess.file_exists(path) or FileAccess.file_exists(path + ".remap"): return true
		seen[path] = true
		if _has_static_setup(FileAccess.get_file_as_string(path), seen): return true
	return false

## A cache key identifies the mounted input, never a promise that the file on disk
## is safe to load. Check the exact payload against the mounted bytes on every hit.
## The digest in the name keeps different game processes from replacing one
## another's active bases. Earlier layers' names are part of the next layer's text.
class _ExtensionCache:
	var folder: DirAccess
	var order: String
	var hits := 0
	var writes := 0
	var double_loads := 0
	var profile := OS.get_environment("EQ_MODS_PROFILE") == "1"

	func _init(list: Array) -> void:
		# Include enabled order now but read extension paths only at their turn.
		var selected := []
		for mod: Dictionary in list:
			selected.append([mod.id, mod.get("version", ""), mod.get("file", "")])
		order = JSON.stringify([1, Engine.get_version_info().hex, selected]).sha256_text()

	func key(index: int, target: String, base: PackedByteArray, binary: bool, global: String, source_hash: String) -> String:
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(JSON.stringify([order, target, binary, global, source_hash]).to_utf8_buffer())
		digest.update(base)
		return BASES.path_join("%d_%s" % [index, digest.finish().hex_encode()])

	func put(path: String, bytes: PackedByteArray) -> bool:
		if folder == null:
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BASES))
			folder = DirAccess.open(BASES)
		if folder == null or folder.is_link(path): return false
		if FileAccess.file_exists(path):
			var old := FileAccess.open(path, FileAccess.READ)
			if old != null and old.get_length() == bytes.size() and old.get_buffer(bytes.size()) == bytes:
				hits += 1
				return true
		# Publish only complete files, including repairs after an interrupted write.
		var temp := path + ".%d.tmp" % OS.get_process_id()
		if folder.is_link(temp): return false
		var file := FileAccess.open(temp, FileAccess.WRITE)
		if file == null or not file.store_buffer(bytes): return false
		file.flush()
		if file.get_error() != OK: return false
		file.close()
		if folder.rename(temp, path) != OK: return false
		writes += 1
		return true

	func put_source(path: String, code: String) -> bool:
		# Godot honors a sibling remap even for a plain .gd. Never let an
		# unexpected cache file redirect execution away from the verified text.
		if FileAccess.file_exists(path + ".remap") and not put(path + ".remap", ("[remap]\n\npath=\"%s\"\n" % path).to_utf8_buffer()):
			return false
		return put(path, code.to_utf8_buffer())

static func apply_extensions(list: Array) -> void:
	var cache := _ExtensionCache.new(list)
	var standing := {}   # game path -> source text compiled there
	for mod: Dictionary in list:
		var applied: Array = []   # [target, previous source or null, own path, Script, prior Resource]
		var failed := ""
		# mod.extends is read live: a mod's earlier extension may reorder later lists (homestead).
		for path: String in mod.extends:
			var started := Time.get_ticks_usec() if cache.profile else 0
			var text := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
			var target := _extends_target(text, path)
			cache.order = JSON.stringify([cache.order, mod.id, path]).sha256_text()
			if text.is_empty() or target.is_empty():
				var script := load(path) as Script
				var base: Script = script.get_base_script() if script != null else null
				if base == null or base.resource_path.is_empty():
					push_warning("[mods] %s: %s does not extend a game script" % [mod.id, path]); continue
				failed = "could not extend %s in this build (%s has no source text)" % [base.resource_path, path]; break
			var index := _serial; _serial += 1
			var before: Resource = ResourceLoader.get_cached_ref(target) if ResourceLoader.has_cached(target) else null
			var copy := _copy_base(target, standing, index, cache, text.sha256_text())
			if copy.is_empty():
				failed = "could not extend %s in this build (the game's script cannot be read)" % target; break
			var own := copy.get_basename() + "_extension.gd"
			var code := _with_head(text, copy)
			var result: Variant = _compile_at(code, target, own, cache, before)
			if cache.profile:
				# Includes the target's first uncached imports, shared by later layers.
				print("[mods] apply %s -> %s: %.1f ms" % [mod.id, target, (Time.get_ticks_usec() - started) / 1000.0])
			if result is String:
				failed = "could not extend %s in this build (%s)" % [target, result]; break
			var previous: Variant = standing.get(target)
			standing[target] = code
			applied.append([target, previous, own, result, before])
			print("[mods] %s extends %s" % [mod.id, target])
		if failed.is_empty():
			for item: Array in applied:
				extensions.append(item[3])
				_extension_targets[item[0]] = true
			continue
		# Undo this mod's extensions, newest first: each game path gets back what stood there.
		applied.reverse()
		for item: Array in applied:
			if item[1] is String: standing[item[0]] = item[1]
			else: standing.erase(item[0])
			if item[4] != null: (item[4] as Resource).take_over_path(str(item[0]))
			else: (item[3] as Script).take_over_path(str(item[2]))
		(mod.errors as Array).append(failed)
		push_warning("[mods] %s not loaded: %s; the game's scripts are unchanged" % [mod.id, failed])
	if cache.profile:
		print("[mods] extension files verified=%d written=%d static loads=%d" % [cache.hits, cache.writes, cache.double_loads])

## The res:// path a script's source extends by path, resolved against the script's folder; "".
static func _extends_target(text: String, path: String) -> String:
	var found := _extends_line.search(text)
	if found == null: return ""
	var target := found.get_string(1)
	if not target.begins_with("res://"): target = path.get_base_dir().path_join(target).simplify_path()
	return target

## The source with its `extends "<game path>"` line pointing at `base` instead.
static func _with_head(text: String, base: String) -> String:
	var found := _extends_line.search(text)
	if found == null: return text
	return text.substr(0, found.get_start()) + 'extends "%s"' % base + text.substr(found.get_end())

## Register an empty, private script before take_over_path(). In Godot 4.5
## this moves the GDScript cache entry too, including when a prior layer
## already held the target. Compile the actual extension just once, with
## the game path's class name. A script with static setup keeps the original
## two loads since that setup can run code and change later mod declarations.
static func _compile_at(code: String, target: String, own: String, cache: _ExtensionCache, before: Resource) -> Variant:
	if not cache.put_source(own, code): return "cannot write %s" % own
	var sub: GDScript
	if _has_static_setup(code):
		cache.double_loads += 1
		sub = ResourceLoader.load(own, "", ResourceLoader.CACHE_MODE_REPLACE) as GDScript
		if sub == null: return "the extension did not compile"
	else:
		sub = GDScript.new()
		sub.take_over_path(own)
		sub.source_code = "extends RefCounted\n"
		if sub.reload() != OK: return "cannot register the extension"
		sub.source_code = code
	sub.take_over_path(target)
	if sub.reload() != OK:
		if before != null: before.take_over_path(target)
		else: sub.take_over_path(own)
		return "the extension did not compile over it"
	return sub

## Cache the exact current base: the preceding extension, source or exported tokens.
## Exported scripts still need a .gd.remap pointing to the matching .gdc.
static func _copy_base(target: String, standing: Dictionary, index: int, cache: _ExtensionCache, source_hash: String) -> String:
	var real := target
	if not standing.has(target):
		if FileAccess.file_exists(target + ".remap"):
			var remap := ConfigFile.new()
			if remap.load(target + ".remap") == OK: real = str(remap.get_value("remap", "path", target))
		elif not FileAccess.file_exists(target) and FileAccess.file_exists(target.get_basename() + ".gdc"):
			real = target.get_basename() + ".gdc"
	var binary := not standing.has(target) and real.get_extension() == "gdc"
	var global := _global_name(target) if binary else ""
	var bytes := str(standing[target]).to_utf8_buffer() if standing.has(target) else FileAccess.get_file_as_bytes(real)
	if bytes.is_empty(): return ""
	var stem := cache.key(index, target, bytes, binary, global, source_hash)
	var copy := stem + ".gd"
	if binary:
		var tokens := stem + ".gdc"
		bytes = _tokens_renamed(bytes, global)
		if bytes.is_empty() or not cache.put(tokens, bytes): return ""
		return copy if cache.put(copy + ".remap", ("[remap]\n\npath=\"%s\"\n" % tokens).to_utf8_buffer()) else ""
	var source := bytes.get_string_from_utf8()
	if source.is_empty(): return ""
	return copy if cache.put_source(copy, _without_class_name(source)) else ""

## The global class_name the game declares at `path` ("" when none).
static func _global_name(path: String) -> String:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		if str(entry.get("path", "")) == path: return str(entry.get("class", ""))
	return ""

## A copy must not claim the game script's global class name.
static func _without_class_name(text: String) -> String:
	if not text.contains("class_name"): return text
	return RegEx.create_from_string("(?m)^class_name\\s+\\w+\\s*").sub(text, "", true)

## Binary tokens (Godot 4.5 GDScriptTokenizerBuffer: "GDSC", version, decompressed size, then
## the zstd-compressed or plain contents: four u32 counts (identifiers, constants, lines, tokens),
## then the identifiers, each a u32 length and UTF-32 characters xor 0xb6; checked against a 4.5
## export, tools/modding/fixtures/loader/exported/) with the identifier `class_name`
## renamed to <name>__mod_base everywhere the script uses it, so the copy compiles under its own
## path (Godot refuses a script that "hides a global script class"). Returned uncompressed when
## renamed, unchanged when `class_name` is ""; [] when they cannot be read.
static func _tokens_renamed(bytes: PackedByteArray, class_name_: String) -> PackedByteArray:
	if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != "GDSC": return PackedByteArray()
	if class_name_.is_empty(): return bytes
	var size := bytes.decode_u32(8)
	var contents := bytes.slice(12) if size == 0 else bytes.slice(12).decompress(size, FileAccess.COMPRESSION_ZSTD)
	if contents.size() < 16: return PackedByteArray()
	var count := contents.decode_u32(0)
	var at := 16
	for i in count:
		if at + 4 > contents.size(): return PackedByteArray()
		var length := contents.decode_u32(at)
		if at + 4 + length * 4 > contents.size(): return PackedByteArray()
		var name := ""
		for j in length:
			var code := 0
			for k in 4: code |= (contents[at + 4 + j * 4 + k] ^ 0xb6) << (8 * k)
			name += String.chr(code)
		if name != class_name_:
			at += 4 + length * 4; continue
		var renamed := (name + "__mod_base").to_utf32_buffer()
		var encoded := PackedByteArray()
		encoded.resize(4); encoded.encode_u32(0, renamed.size() >> 2)
		for b in renamed: encoded.append(b ^ 0xb6)
		var out := bytes.slice(0, 8)
		out.append_array(PackedByteArray([0, 0, 0, 0]))
		out.append_array(contents.slice(0, at))
		out.append_array(encoded)
		out.append_array(contents.slice(at + 4 + length * 4))
		return out
	return bytes

static func _escape(text: String) -> String:
	var out := ""
	for c in text: out += ("\\" + c) if c in ".^$*+?()[]{}|\\/" else c
	return out

static func _files_under(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(dir): return out
	for name: String in DirAccess.get_files_at(dir): out.append(dir.path_join(name))
	for sub: String in DirAccess.get_directories_at(dir): out.append_array(_files_under(dir.path_join(sub)))
	return out
