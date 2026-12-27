extends RefCounted
## One home region per named pony. Config contains IDs, never executable paths.
const LIVE_PATH := "user://population/roster.json"
const DRAFT_PATH := "user://population/roster_draft.json"
const SIX := {
	"blue_fast": "res://world/characters/hybrid_mare/hybrid_mare.tscn",
	"purple_smart": "res://world/characters/mane6/purple_smart.tscn",
	"charity": "res://world/characters/mane6/charity.tscn",
	"ponka_po": "res://world/characters/mane6/ponka_po.tscn",
	"applesack": "res://world/characters/mane6/applesack.tscn",
	"flustershy": "res://world/characters/mane6/flustershy.tscn"}
const PRINCESSES := {
	"celeste": "res://world/characters/princesses/celeste.tscn",
	"luna": "res://world/characters/princesses/luna.tscn"}
const RETIRED := ["hitch_trailblazer", "aunt_holiday", "auntie_lofty", "bright_mac", "pear_butter", "sandbar", "sunset_shimmer", "juniper_montage"]
const FIRST_STALLIONS := ["big_mcintosh", "shining_armor", "braeburn"]
const STALLION_ROSTER_VERSION := 2
const STALLIONS := {
	"drwhooves": "horseville",
	"soarin": "cloudsdale",
	"thunderlane": "horseville",
	"braeburn": "appleloosa",
	"caramel": "horseville",
	"pokey_pierce": "horseville",
	"noteworthy": "horseville",
	"night_light": "cantertown",
	"sunburst": "crystal_empire",
	"double_diamond": "starlights_village",
	"party_favor": "starlights_village",
	"dr_caballeron": "everfree",
	"prince_blueblood": "cantertown",
	"shining_armor": "cantertown",
	"igneous_rock": "rock_farm",
	"big_mcintosh": "horseville",
	"flash_sentry": "crystal_empire",
	"jackpot": "los_pegasus",
	"comet_tail": "horseville",
	"king_sombra": "crystal_empire",
	"compass_star": "cantertown"
}
const HOUSEHOLDS = preload("res://world/population/pony_households.gd")
## One-time activation for existing worlds; later roster edits remain authoritative.
const FILLIES := {
	"apple_bloom": "horseville", "squeaky_belle": "horseville", "skataloo": "horseville",
	"diamond_tiara": "horseville", "silver_spoon": "horseville", "dinky_doo": "horseville",
	"ruby_pinch": "horseville", "archer": "horseville", "noi": "horseville", "spike": "horseville"}
var assignments: Dictionary = {}
var unavailable_assignments: Dictionary = {}
var nearby_limit := 24
var social_groups := true
var error := ""
var filly_households_added := false
var zecora_added := false
## dev 2026-10-18: "add spike". Added once to existing worlds; later roster edits stay authoritative.
var spike_added := false
## dev 2026-10-29: "why isnt teacherlee in the game!?! ADD HER AT ONCE!" Added once to existing
## worlds; later roster edits stay authoritative.
var teacherlee_added := false
## "Summon the Great Evil" (Settings > World, dev 2026-10-30): Sunset Shimmer is retired from the
## normal roster, but a world where she was summoned keeps her as a resident until exorcised.
const BARBIEPONE := "sunset_shimmer"
const BARBIEPONE_SCENE := "res://world/characters/background/sunset_shimmer.tscn"
var barbiepone := false
## dev 2026-10-15: "add linky to horseville, as well as flitter, and amethyst star." Moved
## once in existing worlds (Linky was still in Los Pegasus); later roster edits stay authoritative.
const HORSEVILLE_NEWCOMERS := ["shoeshine", "flitter", "amethyst_star"]
var newcomers_moved := false
## Bon Bon lives in Horseville (dev 2026-10-23: "move bonbon to horseville permanently"); existing
## installs had her in Cantertown.
const HORSEVILLE_MOVES_2026_10_23 := ["sweetie_drops"]
var bonbon_moved := false
## Play test 2026-11-16: "Move the following ponies to Horseville, and give them houses": the town's plan has a
## home for each. Moved once in existing worlds; later roster edits stay authoritative.
const HORSEVILLE_MOVES_2026_11_16 := ["cloudchaser", "thunderlane", "sunshower_raindrops", "white_lightning"]
var moved_2026_11_16 := false

## Readers keep missing residents when the catalogue is damaged. A save worker
## must never parse a pack or run a resource loader, even on a cold first call.
## Publish a complete snapshot at once. Its values are immutable path strings.
static var _catalogue_ok := false
static var _main_catalogue: Dictionary = {}
static var _catalogue_lock := Mutex.new()

static func catalogue_ok() -> bool:
	_catalogue_lock.lock()
	var ready := _catalogue_ok
	_catalogue_lock.unlock()
	return ready

static func catalogue() -> Dictionary:
	_catalogue_lock.lock()
	var snapshot := _main_catalogue
	_catalogue_lock.unlock()
	if not snapshot.is_empty(): return snapshot.duplicate()
	if OS.get_thread_caller_id() == OS.get_main_thread_id(): return refresh_catalogue()
	# No published set yet. Treat unavailable residents as unknown, never removed.
	return _fixed_scenes()

static func _fixed_scenes() -> Dictionary:
	var result := SIX.duplicate()
	result.merge(PRINCESSES)
	result["zecora"] = "res://world/characters/zecora/zecora.tscn"
	result["spike"] = "res://world/characters/spike/spike.tscn"
	return result

static func _scene_available(path: String) -> bool:
	# Loose scenes can be checked without dispatching through scripted loaders.
	# Exported .remap files, virtual resources and nonstandard packs still need Godot.
	if path.begins_with("res://") and path.ends_with(".tscn") and FileAccess.file_exists(path): return true
	return ResourceLoader.exists(path)

## Packs mount before world setup. A tool changing packs in-process calls this
## explicitly after the mount, outside of a checkpoint. Autosaves call catalogue().
static func refresh_catalogue() -> Dictionary:
	if OS.get_thread_caller_id() != OS.get_main_thread_id(): return catalogue()
	var result := _fixed_scenes()
	if _scene_available(BARBIEPONE_SCENE): result[BARBIEPONE] = BARBIEPONE_SCENE
	var path := "res://world/characters/background/catalog.json"
	var extra: Variant
	if FileAccess.file_exists(path):
		var reader := JSON.new()
		if reader.parse(FileAccess.get_file_as_string(path)) == OK: extra = reader.data
	if extra is Dictionary:
		for id: String in extra:
			if id in RETIRED or result.has(id): continue
			var scene: String = str(extra[id])
			if not scene.is_empty() and _scene_available(scene): result[id] = scene
	else:
		push_warning("[population] background catalogue unreadable, preserving residents")
	result.make_read_only()
	_catalogue_lock.lock()
	_main_catalogue = result
	_catalogue_ok = extra is Dictionary
	_catalogue_lock.unlock()
	return result.duplicate()

static func regions() -> Array:
	return WorldLayout.regions().filter(func(r): return int(r.get("phase", 0)) < 7)

static func pony_name(id: String) -> String:
	if id == "shoeshine": return "Linky"      # (play test 2026-11-16: "Rename Linky (Shoeshine) to just Linky")
	return id.replace("_", " ").capitalize()

func defaults() -> void:
	assignments.clear()
	unavailable_assignments.clear()
	for id: String in SIX: assignments[id] = "horseville"
	for id: String in PRINCESSES: assignments[id] = "cantertown"
	var available := catalogue()
	for id: String in STALLIONS:
		if available.has(id): assignments[id] = STALLIONS[id]
	for id: String in FILLIES:
		if available.has(id): assignments[id] = FILLIES[id]
	filly_households_added = false
	_add_filly_households(available)
	assignments["zecora"] = "everfree"
	zecora_added = true
	assignments["spike"] = "horseville"
	spike_added = true
	teacherlee_added = true
	newcomers_moved = true
	bonbon_moved = true
	moved_2026_11_16 = true
	nearby_limit = 24; social_groups = true; error = ""
	# dev's own region setup is the default (2026-09-29): it overrides the code defaults above.
	_add_default_background(available, true)

## The shipped population (dev 2026-09-29: "my current region setup should be the default"):
## default_assignments.json is dev's own population file. A fresh install takes it whole
## (`override`); an existing install only gains the ponies it never assigned (a tester's
## fresh 0.3.0 install had no background mares at all, since the code defaults never placed
## them). The population tool still overrides everything per install.
const DEFAULT_ASSIGNMENTS := "res://world/population/default_assignments.json"
var background_added := false
func _add_default_background(available: Dictionary, override := false) -> void:
	var region_ids := {}
	for r: Dictionary in regions(): region_ids[str(r.id)] = true
	if FileAccess.file_exists(DEFAULT_ASSIGNMENTS):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_ASSIGNMENTS))
		if data is Dictionary and data.get("assignments") is Dictionary:
			for id: String in data.assignments:
				var region := str(data.assignments[id])
				if id in RETIRED or not available.has(id) or not region_ids.has(region): continue
				if assignments.has(id) and not override: continue
				assignments[id] = region
			if override:
				var limit: Variant = data.get("nearby_limit", nearby_limit)
				if limit is float or limit is int: nearby_limit = clampi(int(limit), 1, 64)
				if data.get("social_groups") is bool: social_groups = data.social_groups
	background_added = true

func as_dict() -> Dictionary:
	var data := {"version": 1, "assignments": assignments.duplicate(), "nearby_limit": nearby_limit, "social_groups": social_groups, "stallions_added": true, "stallion_roster_version": STALLION_ROSTER_VERSION, "filly_households_added": filly_households_added, "zecora_added": zecora_added, "spike_added": spike_added, "teacherlee_added": teacherlee_added, "barbiepone": barbiepone, "background_added": background_added, "newcomers_moved": newcomers_moved, "bonbon_moved": bonbon_moved, "moved_2026_11_16": moved_2026_11_16}
	if not unavailable_assignments.is_empty(): data["unavailable_assignments"] = unavailable_assignments.duplicate()
	return data

## A character or destination can go missing for a single mod configuration.
## Keep only identifiers, outside the live population, until both are back.
## Explicit choices always win over an address from the unavailable set.
static func reconcile_assignments(data: Dictionary) -> int:
	var known := catalogue()
	var regions_now := {}
	for region: Dictionary in regions(): regions_now[str(region.id)] = true
	var kept := {}
	var waiting := _valid_unavailable(data)
	var count := 0
	for id: Variant in data.assignments:
		var place: Variant = data.assignments[id]
		waiting.erase(id)
		if (known.has(id) or not catalogue_ok()) and place is String and regions_now.has(place):
			kept[id] = place
			continue
		count += 1
		if _can_remember(id,place): waiting[id] = place
	for id: String in waiting.keys():
		if known.has(id) and regions_now.has(waiting[id]):
			kept[id] = waiting[id]
			waiting.erase(id)
	data.assignments = kept
	if waiting.is_empty(): data.erase("unavailable_assignments")
	else: data["unavailable_assignments"] = waiting
	return count

static func _valid_unavailable(data: Dictionary) -> Dictionary:
	var waiting := {}
	var raw: Variant = data.get("unavailable_assignments")
	if raw is Dictionary:
		for id: Variant in raw:
			if _can_remember(id,raw[id]): waiting[id] = raw[id]
	return waiting

static func _can_remember(id: Variant, place: Variant) -> bool:
	const ID := preload("res://world/ai/world_id.gd")
	return id is String and place is String and id not in RETIRED and ID.valid_id(id) and ID.valid_id(place)

func apply_data(data: Variant, available: Dictionary = {}) -> bool:
	data = preload("res://world/names/id_alias.gd").canon_value(data)
	error = ""
	if not data is Dictionary or data.get("version") != 1 or not data.get("assignments") is Dictionary:
		error = "Invalid population file; expected version 1 and pony assignments."; return false
	var migration: Variant = data.get("stallion_roster_version", 0)
	if not (migration is float or migration is int) or not is_finite(float(migration)) or float(migration) != floorf(float(migration)) or int(migration) < 0 or int(migration) > STALLION_ROSTER_VERSION:
		error = "Invalid stallion roster migration version."; return false
	if not data.get("stallions_added", false) is bool:
		error = "Invalid stallion roster migration flag."; return false
	if available.is_empty(): available = catalogue()
	var region_ids := {}
	for r: Dictionary in regions(): region_ids[str(r.id)] = true
	for id in data.assignments:
		if id in RETIRED: continue
		if not available.has(id):
			if catalogue_ok(): error = "Unavailable pony: " + str(id); return false
			continue  # catalogue unreadable this run: keep her
		if not region_ids.has(data.assignments[id]): error = "Unknown region for " + str(id); return false
	var limit: Variant = data.get("nearby_limit", 24)
	if not (limit is float or limit is int) or not is_finite(float(limit)) or float(limit) != floorf(float(limit)) or int(limit) < 1 or int(limit) > 64:
		error = "Nearby population limit must be a whole number from 1 to 64."; return false
	if not data.get("social_groups", true) is bool: error = "Invalid social groups setting."; return false
	if not data.get("filly_households_added", false) is bool: error = "Invalid filly household migration flag."; return false
	if not data.get("zecora_added", false) is bool: error = "Invalid Zecora migration flag."; return false
	if not data.get("spike_added", false) is bool: error = "Invalid Spike migration flag."; return false
	if not data.get("teacherlee_added", false) is bool: error = "Invalid Teacherlee migration flag."; return false
	if not data.get("barbiepone", false) is bool: error = "Invalid summoned pony flag."; return false
	if not data.get("newcomers_moved", false) is bool: error = "Invalid Horseville newcomer migration flag."; return false
	if not data.get("bonbon_moved", false) is bool: error = "Invalid Bon Bon migration flag."; return false
	if not data.get("moved_2026_11_16", false) is bool: error = "Invalid Horseville move flag."; return false
	assignments = data.assignments.duplicate()
	unavailable_assignments = _valid_unavailable(data)
	for id: String in unavailable_assignments.keys():
		if assignments.has(id):
			unavailable_assignments.erase(id)
		elif available.has(id) and region_ids.has(unavailable_assignments[id]):
			assignments[id] = unavailable_assignments[id]
			unavailable_assignments.erase(id)
	barbiepone = data.get("barbiepone", false)
	for id: String in RETIRED:
		if not (id == BARBIEPONE and barbiepone): assignments.erase(id)
	if not barbiepone: assignments.erase(BARBIEPONE)
	nearby_limit = int(limit); social_groups = data.get("social_groups", true)
	filly_households_added = data.get("filly_households_added", false)
	if not filly_households_added: _add_filly_households(available)
	zecora_added = data.get("zecora_added", false)
	if not zecora_added and available.has("zecora"):
		# Add her once; preserve every existing assignment and later roster removals.
		if not assignments.has("zecora"): assignments["zecora"] = "everfree"
		zecora_added = true
	spike_added = data.get("spike_added", false)
	if not spike_added and available.has("spike"):
		if not assignments.has("spike"): assignments["spike"] = "horseville"
		spike_added = true
	teacherlee_added = data.get("teacherlee_added", false)
	if not teacherlee_added and available.has("teacherlee"):
		if not assignments.has("teacherlee"): assignments["teacherlee"] = "horseville"
		teacherlee_added = true
	background_added = data.get("background_added", false) is bool and data.get("background_added", false)
	if not background_added: _add_default_background(available)
	newcomers_moved = data.get("newcomers_moved", false)
	if not newcomers_moved:
		for id: String in HORSEVILLE_NEWCOMERS:
			if available.has(id): assignments[id] = "horseville"
		newcomers_moved = true
	bonbon_moved = data.get("bonbon_moved", false)
	if not bonbon_moved:
		for id: String in HORSEVILLE_MOVES_2026_10_23:
			if available.has(id): assignments[id] = "horseville"
		bonbon_moved = true
	moved_2026_11_16 = data.get("moved_2026_11_16", false)
	if not moved_2026_11_16:
		for id: String in HORSEVILLE_MOVES_2026_11_16:
			if available.has(id): assignments[id] = "horseville"
		moved_2026_11_16 = true
	# Missing regions must not be replaced with an unrelated default address.
	for id: String in unavailable_assignments: assignments.erase(id)
	return true

func _add_filly_households(available: Dictionary) -> void:
	for id: String in FILLIES:
		if available.has(id) and not assignments.has(id): assignments[id] = FILLIES[id]
	for family: Array in HOUSEHOLDS.FAMILIES:
		var child: String = family.back()
		if assignments.get(child, "") != "horseville": continue
		for id: String in family:
			if available.has(id): assignments[id] = "horseville"
	filly_households_added = true

func load_file(path: String = LIVE_PATH) -> bool:
	var missing := not FileAccess.file_exists(path)
	if missing and not FileAccess.file_exists(path + ".previous"): defaults(); return true
	const FILE := preload("res://world/save_file.gd")
	var data: Variant = FILE.parse(path)
	if data == null: data = FILE.parse(path+".previous")
	if data is Dictionary and data.get("assignments") is Dictionary:
		reconcile_assignments(data)
	if not apply_data(data): return false
	# Rebuild a missing primary before migration copies it for the first time.
	if missing:
		var primary := ProjectSettings.globalize_path(path)
		if preload("res://world/save_file.gd")._copy_atomic(primary + ".previous", primary) != OK:
			error = "Could not recover the previous resident list."
			return false
	var needs_filly_save: bool = not data.get("filly_households_added", false)
	var needs_zecora_save: bool = not data.get("zecora_added", false) and zecora_added
	var needs_spike_save: bool = not data.get("spike_added", false) and spike_added
	var needs_teacherlee_save: bool = not data.get("teacherlee_added", false) and teacherlee_added
	var needs_newcomer_save: bool = not data.get("newcomers_moved", false)
	var needs_bonbon_save: bool = not data.get("bonbon_moved", false)
	var needs_move_save: bool = not data.get("moved_2026_11_16", false)
	if needs_move_save:
		var list_path := ProjectSettings.globalize_path(path)
		var move_backup := list_path + ".before-horseville-2026-11-16"
		if not FileAccess.file_exists(move_backup) and DirAccess.copy_absolute(list_path, move_backup) != OK:
			error = "Could not back up the resident list."; return false
	if needs_bonbon_save:
		var original_list := ProjectSettings.globalize_path(path)
		var bonbon_backup := original_list + ".before-bonbon-horseville"
		if not FileAccess.file_exists(bonbon_backup) and DirAccess.copy_absolute(original_list, bonbon_backup) != OK:
			error = "Could not back up the resident list."; return false
	if needs_newcomer_save:
		var absolute := ProjectSettings.globalize_path(path)
		var backup := absolute + ".before-horseville-newcomers"
		if not FileAccess.file_exists(backup) and DirAccess.copy_absolute(absolute, backup) != OK:
			error = "Could not back up the resident list."; return false
	if needs_filly_save:
		var original := ProjectSettings.globalize_path(path)
		var copy := original + ".before-filly-households"
		if not FileAccess.file_exists(copy) and DirAccess.copy_absolute(original, copy) != OK:
			error = "Could not back up the resident list."; return false
	if int(data.get("stallion_roster_version", 0)) < STALLION_ROSTER_VERSION:
		var available := catalogue()
		for id: String in STALLIONS:
			# The first release already gave these three to this save. Respect later removals.
			if bool(data.get("stallions_added", false)) and id in FIRST_STALLIONS: continue
			if available.has(id) and not assignments.has(id): assignments[id] = STALLIONS[id]
		var absolute := ProjectSettings.globalize_path(path)
		var backup := absolute + ".before-stallions-v2"
		if not FileAccess.file_exists(backup) and DirAccess.copy_absolute(absolute, backup) != OK:
			error = "Could not back up the resident list."; return false
		return save_file(path)
	if needs_filly_save: return save_file(path)
	if needs_zecora_save or needs_spike_save or needs_teacherlee_save or needs_newcomer_save or needs_bonbon_save or needs_move_save: return save_file(path)
	return true

func assign(id: String, region_id: String) -> void:
	unavailable_assignments.erase(id)
	if region_id == "": assignments.erase(id)
	else: assignments[id] = region_id

func residents(region_id: String) -> Array:
	var result := []
	for id in assignments:
		if assignments[id] == region_id: result.append(id)
	return result

func save_file(path: String = LIVE_PATH) -> bool:
	# The mirror can outlive an install. A newer primary or backup must not
	# be replaced by a fresh roster after a downgrade.
	for suffix in ["",".previous"]:
		var old: Variant = preload("res://world/save_file.gd").parse(path + suffix)
		if not old is Dictionary: continue
		var version: Variant = old.get("version")
		var revision: Variant = old.get("stallion_roster_version")
		if ((version is float or version is int) and version > 1) or ((revision is float or revision is int) and revision > STALLION_ROSTER_VERSION):
			error = "A newer game wrote the resident list. It was kept unchanged."
			return false
	# Validate before replacing anything, and rename only a fully flushed file.
	if not apply_data(as_dict()): return false
	if preload("res://world/save_file.gd").write(path, as_dict()) != OK:
		error = "Could not replace population file; previous settings retained."; return false
	return true
