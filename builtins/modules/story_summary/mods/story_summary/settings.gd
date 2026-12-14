extends RefCounted
## Story Summary settings: per player, shared by every world.
## Stored as a ConfigFile in the mod's data folder (user://mods/data/story_summary/settings.cfg).
## Defaults follow the design spec's Settings table.

signal changed(key: String)

const SECTION := "settings"

## key -> default. Types matter: values loaded from disk are coerced to the default's type.
const DEFAULTS := {
	# UI
	"notify_icon": true,
	"review_window": "on",            # on | unreviewed | off
	# Chains and events
	"skip_lines": 4,
	"skip_chars": 200,
	"chain_silence_s": 120.0,
	"scan_gap_min": 25.0,          # journal scan: pause in Anon's speech (in-game minutes) that splits
	"greet_gap_min": 6.0,             # journal scan: quiet time (in-game minutes) before a greeting splits
	"greet_gap_s": 25.0,              # live: quiet time (seconds of play) before a greeting splits
	# Gossip
	"gossip": true,
	"gossip_journal": true,
	"gossip_chance": 1.0,
	"rumour_hops": 3,
	# Prompt injection
	"block_chars": 900,
	# Chronicle
	"lull_wait_s": 150.0,
	"lull_min_events": 3,
	"days_detailed": 3,
	# Luna
	"luna_ledger": true,
	"luna_profile": true,
	"dream_budget_s": 300.0,
	"dream_line_mult": 1.0,
	"dream_pace": 24.0,               # in-game minutes per real minute
	"dawn_warning_min": 30.0,
	# Debug
	"debug": false,
}

## Allowed values for choice settings, and numeric ranges, used by set_value().
const CHOICES := {"review_window": ["on", "unreviewed", "off"]}
const RANGES := {
	"skip_lines": [0, 20], "skip_chars": [0, 2000], "chain_silence_s": [60.0, 600.0], "scan_gap_min": [5.0, 180.0], "greet_gap_min": [1.0, 60.0], "greet_gap_s": [5.0, 120.0],
	"gossip_chance": [0.0, 2.0], "rumour_hops": [1, 5],
	"block_chars": [300, 2000], "lull_wait_s": [60.0, 900.0], "lull_min_events": [1, 10],
	"days_detailed": [1, 7], "dream_budget_s": [120.0, 900.0], "dream_line_mult": [0.5, 3.0],
	"dream_pace": [6.0, 60.0], "dawn_warning_min": [0.0, 120.0],
}

var path := ""
var _values := {}


func load_from(file_path: String) -> void:
	path = file_path
	_values = DEFAULTS.duplicate(true)
	if path.is_empty():
		return
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return
	for key: String in DEFAULTS:
		if config.has_section_key(SECTION, key):
			_values[key] = _clean(key, config.get_value(SECTION, key))


func get_value(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))


func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		push_warning("[story_summary] unknown setting %s" % key)
		return
	var clean: Variant = _clean(key, value)
	if _values.get(key) == clean:
		return
	_values[key] = clean
	save()
	changed.emit(key)


func reset() -> void:
	_values = DEFAULTS.duplicate(true)
	save()
	changed.emit("")


func save() -> void:
	if path.is_empty():
		return
	var config := ConfigFile.new()
	for key: String in _values:
		config.set_value(SECTION, key, _values[key])
	var err := config.save(path)
	if err != OK:
		push_warning("[story_summary] could not save settings to %s (error %d)" % [path, err])


func _clean(key: String, value: Variant) -> Variant:
	var fallback: Variant = DEFAULTS[key]
	var out: Variant = fallback
	match typeof(fallback):
		TYPE_BOOL:
			out = bool(value)
		TYPE_INT:
			out = int(value) if (value is int or value is float or (value is String and str(value).is_valid_float())) else fallback
		TYPE_FLOAT:
			out = float(value) if (value is int or value is float or (value is String and str(value).is_valid_float())) else fallback
		TYPE_STRING:
			out = str(value)
	if CHOICES.has(key) and not (out in CHOICES[key]):
		out = fallback
	if RANGES.has(key):
		var r: Array = RANGES[key]
		out = clampi(out, r[0], r[1]) if out is int else clampf(out, r[0], r[1])
	return out
