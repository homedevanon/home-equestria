extends RefCounted
## The mod's settings: the player's, for every world (user://mods/data/pony_player_interactions/settings.cfg), each with
## its default. The settings tab (options.gd) writes them through set_value(); the parts read them as they act.

signal changed(key: String)

const SECTION := "pony_player_interactions"
const DEFAULTS := {
	# The glow on a pony carried in your magic (magic_carry.gd): "subtle" flashes at the lift and the set-down and is a
	# faint rim between; "full" is the game's own aura throughout; "off" shows none.
	"carry_glow": "subtle",
	# How the ponies are told you carry them (prompt_words.gd): "hooves", in your forelegs; "magic", in your magic.
	# "race" (the default): a unicorn's magic, every other race's hooves.
	"carry_words": "race",
	# The crouch's hold key (crouch.gd), a physical keycode put on the "ppi_crouch" InputMap action at start and on a
	# change. V: free in the game (C is its cuddle, Ctrl its own crouch and pony walk).
	"crouch_key": KEY_V,
	# The third-person play camera's toggle key (play_camera.gd), a physical keycode put on the "ppi_third_person"
	# InputMap action at start and on a change. Default Y, which the bundled Dance Mod also reads (its key is fixed).
	"third_person_key": KEY_Y,
	# Throwing the pony in your magic (magic_carry.gd), as the human throws: hold G, release. Off by default (a pony is
	# easily thrown into the river by accident); off, G sets her down at once.
	"carry_throw": "off",
	# Your pony's size (body_size.gd), a factor on the game's Pony size preset, adults only: "1.0" (the default) is the
	# game's own size for the player (a stallion player as big as a mare); "stallion" is the game's own factor for its
	# stallions (world/game.gd STALLION_SIZE, read from the game); "1.25" the cap.
	"your_size": "1.0",
	# Shifting along with the movement keys while sitting or lying (shuffle.gd): "off" leaves those keys to the game.
	"shuffle": "on",
	# How deep the crouch goes (crouch.gd), a factor on hoof_pose.gd CROUCH_DROP (already times the body's size).
	"crouch_depth": "1.0",
}
## The choice settings' allowed values (a stored value outside them reads as the default).
const CHOICES := {
	"carry_glow": ["subtle", "full", "off"],
	"carry_words": ["race", "hooves", "magic"],
	"carry_throw": ["off", "on"],
	"your_size": ["1.0", "1.05", "1.1", "1.15", "stallion", "1.25"],
	"crouch_depth": ["0.6", "1.0", "1.4", "1.8"],
	"shuffle": ["on", "off"],
}

var values := {}
var _path := ""


func _init() -> void:
	values = DEFAULTS.duplicate()


## Reads the file (a missing file or key keeps the default; a value of the wrong type is ignored).
func load_from(folder: String) -> void:
	_path = folder.path_join("settings.cfg")
	var file := ConfigFile.new()
	if file.load(_path) != OK:
		return
	for key: String in DEFAULTS:
		if file.has_section_key(SECTION, key):
			var value: Variant = file.get_value(SECTION, key)
			if typeof(value) == typeof(DEFAULTS[key]):
				values[key] = value


func get_value(key: String) -> Variant:
	var value: Variant = values.get(key, DEFAULTS.get(key))
	if CHOICES.has(key) and not str(value) in (CHOICES[key] as Array):
		return DEFAULTS[key]
	return value


func set_value(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key) or values.get(key) == value:
		return
	values[key] = value
	_save()
	changed.emit(key)


func _save() -> void:
	if _path.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(_path.get_base_dir())
	var file := ConfigFile.new()
	for key: String in values:
		file.set_value(SECTION, key, values[key])
	file.save(_path)
