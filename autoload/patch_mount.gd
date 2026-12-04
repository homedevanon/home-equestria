extends Node
## FIRST autoload (project.godot): mounts this build's patch pack before any other game script
## loads (dev 2026-12-04: "we need to redo the whole system to allow updates of any kind to just
## be a patch"). Every script after it (settings.gd, packs.gd, the mod loader, the XR tools
## autoloads, everything) then loads from the patch, and the engine re-reads the global class list
## when a pack mounts (ProjectSettings._load_resource_pack -> refresh_global_class_list), so new
## or moved classes work from a patch too. Project settings changed since the full release ride in
## override.cfg beside the executable (tools/build/release_patch.py), read by the engine at start.
##
## This file is the one thing a patch can never change (it runs from the full release's own pack),
## so it stays this small: mount HomeEquestria-update-<this version>.pck if it is there, then let
## the (patched) tools/build/packs.gd mount the data packs and the patch again last, as before.

const PATCH_PREFIX := "HomeEquestria-update-"


func _init() -> void:
	if not OS.has_feature("template"): return
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	var dirs: Array[String] = [OS.get_executable_path().get_base_dir()]
	if OS.has_feature("android"): dirs.append(OS.get_user_data_dir())
	for dir in dirs:
		var patch := dir.path_join(PATCH_PREFIX + version + ".pck")
		if FileAccess.file_exists(patch) and ProjectSettings.load_resource_pack(patch, true):
			print("[patch] mounted %s first" % patch.get_file())
			break
	var packs := load("res://tools/build/packs.gd") as Script
	if packs != null: packs.call("load_extra_packs")
