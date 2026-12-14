extends SceneTree
## Old-style mod scenes still load after the native port (world/modding/scene_migrator.gd, 2026-12-07).
## Builds a mod pack the way a mod made before the port ships it: a custom pony whose root is saved as
## CharacterBody3D with the game's hybrid_mare.gd, a second pony whose root runs the mod's own script
## (extends hybrid_mare.gd) with a saved script variable and a signal from a child Timer to a method of
## that script, and a navigator child saved as a plain Node with pony_navigator.gd. Boots the real mod
## loader on it, then checks every node got its native type, its script, its saved values and its
## connection. Needs an isolated XDG_DATA_HOME (it writes packs under user://).
##   XDG_DATA_HOME=<empty> run_owned_godot.py --project home-equestria-public --expect SCENE_MIGRATION_DONE \
##     --log LOG res://tools/modding/test_scene_migration.gd
## Prints SCENE_MIGRATION_DONE PASS|FAIL checks=N failures=M.

const LOADER := preload("res://world/modding/mod_loader.gd")
var checks := 0
var failures := 0

func check(ok: bool, text: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("[scene-migration] %s %s" % ["PASS" if ok else "FAIL", text])

func _initialize() -> void:
	run.call_deferred()

func pack(path: String, files: Dictionary) -> void:
	var temp := path.get_base_dir()
	var packer := PCKPacker.new()
	packer.pck_start(path)
	var n := 0
	for target: String in files:
		var source := temp.path_join("src_%d" % n); n += 1
		var f := FileAccess.open(source, FileAccess.WRITE); f.store_string(str(files[target])); f.close()
		packer.add_file(target, source)
	packer.flush()

const OLD_PONY := """[gd_scene load_steps=3 format=3]

[ext_resource type="Script" path="res://world/characters/hybrid_mare/hybrid_mare.gd" id="1"]
[ext_resource type="Script" path="res://world/characters/navigation/pony_navigator.gd" id="2"]

[node name="OldPony" type="CharacterBody3D"]
collision_layer = 5
script = ExtResource("1")
head_width_factor = 0.81

[node name="Navigator" type="Node" parent="."]
script = ExtResource("2")
"""

const MOD_SCRIPT := """extends "res://world/characters/hybrid_mare/hybrid_mare.gd"
@export var custom := 0
var ticks := 0
func _on_tick() -> void:
	ticks += 1
"""

const MOD_PONY := """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://mods/oldpony/my_pony.gd" id="1"]

[node name="ModPony" type="CharacterBody3D"]
script = ExtResource("1")
custom = 7

[node name="Tick" type="Timer" parent="."]

[connection signal="timeout" from="Tick" to="." method="_on_tick"]
"""

func run() -> void:
	if not OS.get_environment("XDG_DATA_HOME").contains("migration-test"):
		printerr("SCENE_MIGRATION_REFUSED requires an isolated XDG_DATA_HOME containing 'migration-test'"); quit(1); return
	var temp := ProjectSettings.globalize_path("user://scene_migration_test")
	var user := temp.path_join("mods"); var empty := temp.path_join("empty"); var bundled := temp.path_join("bundled")
	for dir in [user, empty, bundled]: DirAccess.make_dir_recursive_absolute(dir)
	pack(user.path_join("oldpony.pck"), {
		"res://mods/oldpony/mod.json": JSON.stringify({"id": "oldpony", "name": "Old Pony", "version": "1.0.0", "author": "Tester"}),
		"res://mods/oldpony/pony.tscn": OLD_PONY,
		"res://mods/oldpony/my_pony.gd": MOD_SCRIPT,
		"res://mods/oldpony/mod_pony.tscn": MOD_PONY})
	LOADER.boot([user], [empty], PackedStringArray(), bundled)

	var old := (load("res://mods/oldpony/pony.tscn") as PackedScene).instantiate()
	check(old != null and old.is_class("PonyLocomotionCore"), "old pony root became PonyLocomotionCore (%s)" % [old.get_class() if old else "null"])
	check(old != null and old.get_script() != null and old.get_script().resource_path == "res://world/characters/hybrid_mare/hybrid_mare.gd", "old pony keeps hybrid_mare.gd")
	check(old != null and is_equal_approx(float(old.get("head_width_factor")), 0.81), "old pony keeps its saved script variable")
	check(old != null and int(old.get("collision_layer")) == 5, "old pony keeps its saved node property")
	var nav: Node = old.get_node_or_null("Navigator") if old else null
	check(nav != null and nav.is_class("PonyNavigatorNative") and nav.get_script() != null, "navigator child became PonyNavigatorNative with its script")
	var mod := (load("res://mods/oldpony/mod_pony.tscn") as PackedScene).instantiate()
	check(mod != null and mod.is_class("PonyLocomotionCore"), "mod script pony root became PonyLocomotionCore")
	check(mod != null and int(mod.get("custom")) == 7, "mod pony keeps the mod script's saved variable")
	var tick: Timer = mod.get_node_or_null("Tick") if mod else null
	if tick != null: tick.timeout.emit()
	check(mod != null and int(mod.get("ticks")) == 1, "the child Timer's signal still reaches the mod script")
	check(LOADER.SCENE_MIGRATOR.kept.size() == 2, "two scenes migrated and kept (%d)" % LOADER.SCENE_MIGRATOR.kept.size())
	for n in [old, mod]:
		if n != null: n.free()
	print("SCENE_MIGRATION_DONE %s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
