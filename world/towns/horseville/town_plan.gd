extends RefCounted
## The live plan is shared by terrain, garden placement and town construction.
## It can be queried before a town is built. Only town_density.gd loads the town,
## remembers a home, attaches services or asks to reload a world.

const SETTINGS := ["minimum", "low", "medium", "high"]
const CHOICES := [["preset", "Follow preset"], ["minimum", "Minimum (75 houses)"], ["low", "Low (130)"], ["medium", "Medium (190)"], ["high", "High (260)"]]
const LABELS := {"minimum": "Minimum", "low": "Low", "medium": "Medium", "high": "High"}
## Follow preset: the town for each quality preset (Very Low, Low, Medium, High, Ultra), when quality.gd has no
## town_density of its own.
const BY_PRESET := ["minimum", "low", "medium", "high", "high"]
const CONFIG := "user://town_density.cfg"

## The setting the loaded town was built at ("" before a town is built by fill).
static var active := ""
## Names of the homes keep_homes put back into the loaded town.
static var restored: Array[String] = []
static var _kit_cache: Dictionary = {}

## Older mods can replace or extend the whole town owner. Readers keep
## using that plan when mounted. The unmodified town inherits the state below.
const TOWN := "res://world/towns/horseville/town_density.gd"
const LOADER := preload("res://world/modding/mod_loader.gd")

static func mounted_density() -> String:
	var replacement := LOADER.replacement_script(TOWN)
	return replacement.current() if replacement != null else current()


static func restored_homes() -> Array:
	var replacement := LOADER.replacement_script(TOWN)
	return replacement.restored if replacement != null else restored


static func gardens(parsed: Dictionary, density: String) -> Array:
	var replacement := LOADER.replacement_script(TOWN)
	return replacement.kit_entries(parsed, density) if replacement != null else kit_entries(parsed, density)


## The row's value: "preset" or one of SETTINGS.
static func choice() -> String:
	var config := ConfigFile.new()
	if config.load(CONFIG) != OK: return "preset"
	var value := str(config.get_value("town", "density", "preset"))
	return value if value == "preset" or value in SETTINGS else "preset"


static func set_choice(value: String) -> void:
	if value != "preset" and not value in SETTINGS: return
	var config := ConfigFile.new()
	config.load(CONFIG)
	config.set_value("town", "density", value)
	config.save(CONFIG)


## The setting the player chose, "Follow preset" resolved through the quality preset.
static func chosen() -> String:
	var value := choice()
	if value == "preset":
		var tree := Engine.get_main_loop() as SceneTree
		var quality: Node = tree.root.get_node_or_null("Quality") if tree != null else null
		value = "high"
		if quality != null:
			var own: Variant = quality.call("get_value", "town_density", null)
			value = str(own) if own != null else BY_PRESET[clampi(int(quality.get("preset")), 0, BY_PRESET.size() - 1)]
	return value if value in SETTINGS else "high"


## The setting of the town that is loaded, else of the one that would be.
static func current() -> String:
	return active if active != "" else chosen()

static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path): return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

# ---- the gardens ----

## The kit's rows (placements.json "entries") for the town at `setting`: below high, the full town's gardens (rows
## of group house:*, id *_ovNNNN) give way to that town's own (horseville_kit/density/<setting>.json).
static func kit_entries(parsed: Dictionary, setting: String = "") -> Array:
	if setting.is_empty(): setting = current()
	var entries: Array = parsed.get("entries", [])
	if setting == "high":
		var garden := entries.duplicate()
		for i in garden.size():
			var row: Dictionary = garden[i]
			if row.get("id") not in ["lupin_clump_ov0598", "sunflower_clump_ov0599"]: continue
			var flower := row.duplicate()
			flower.x = float(row.x) - 0.51
			flower.z = float(row.z) - 0.43
			garden[i] = flower
		return garden
	if _kit_cache.has(setting): return _kit_cache[setting]
	var patch: Variant = _read_json("res://world/props/horseville_kit/density/%s.json" % setting)
	if not patch is Dictionary: return entries
	var full_garden := RegEx.create_from_string("_ov\\d+$")
	var out: Array = []
	for row: Variant in entries:
		if row is Dictionary and str(row.get("group", "")).begins_with("house:") and full_garden.search(str(row.get("id", ""))) != null: continue
		out.append(row)
	out.append_array((patch as Dictionary).get("entries", []))
	_kit_cache[setting] = out
	return out
