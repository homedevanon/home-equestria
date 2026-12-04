extends RefCounted
## The nightly channel's own user folder (dev 2026-12-03: "a new branch called nightly
## where we push nightly shit and new content immediately as it's made").
##
## A nightly build is a patch pack (tools/build/release_patch.py --nightly) whose
## override.cfg sets application/config/custom_user_dir_name to FOLDER, so its saves, settings and
## mods live apart from the stable game's: a broken nightly build cannot damage a stable save.
## The first start of a nightly build copies the stable folder once (copy_once()); later
## stable changes do not follow. Leaving the channel (world/update/updater.gd leave_nightly())
## puts the stable folder's update channel back to stable.

const STABLE := "home-equestria-public"
const FOLDER := "home-equestria-public-nightly"
const MARKER := "user://nightly_copied"
## Not copied: logs, the updater's own state and caches the game rebuilds.
const SKIP := ["logs", "update_staging", "update_check.json", "update_state.cfg", "shader_cache",
	"vulkan", "performance", "nightly_copied"]


## True when this run's user folder is the nightly one.
static func active() -> bool:
	return OS.get_user_data_dir().get_file() == FOLDER


## The stable game's user folder (it sits beside the nightly one).
static func stable_dir() -> String:
	return OS.get_user_data_dir().get_base_dir().path_join(STABLE)


## Copies the stable folder into this one, once. Runs before anything reads user:// (the first
## lines of autoload/settings.gd). Safe to call again: the marker stops it.
static func copy_once() -> void:
	if not OS.has_feature("template") or not active() or FileAccess.file_exists(MARKER): return
	var from := stable_dir()
	var to := OS.get_user_data_dir()
	var copied := 0
	if DirAccess.dir_exists_absolute(from): copied = _copy_tree(from, to)
	# The copied settings still name the stable channel's choice; this folder is nightly.
	var config := ConfigFile.new()
	if config.load(to.path_join("settings.cfg")) == OK:
		config.set_value("updates", "channel", "nightly")
		config.save(to.path_join("settings.cfg"))
	var marker := FileAccess.open(MARKER, FileAccess.WRITE)
	if marker != null: marker.store_string("copied %d files from %s on %s\n" % [copied, from, Time.get_date_string_from_system()])
	print("[nightly] first start: copied %d files from the stable folder" % copied)


## The stable folder's update channel back to stable, so the stable build does not offer the
## nightly one again right after the player left it.
static func set_stable_channel() -> void:
	var path := stable_dir().path_join("settings.cfg")
	var config := ConfigFile.new()
	if config.load(path) != OK: return
	config.set_value("updates", "channel", "stable")
	config.save(path)


static func _copy_tree(from: String, to: String) -> int:
	var count := 0
	DirAccess.make_dir_recursive_absolute(to)
	for name in DirAccess.get_directories_at(from):
		if name in SKIP: continue
		count += _copy_tree(from.path_join(name), to.path_join(name))
	for name in DirAccess.get_files_at(from):
		if name in SKIP: continue
		if DirAccess.copy_absolute(from.path_join(name), to.path_join(name)) == OK: count += 1
	return count
