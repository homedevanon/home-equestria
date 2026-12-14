extends "res://mods/mirror_pool/main.gd"
## devanon patch 1.0.0 for Mirror Pool 0.3.4 (Anon). The author's pack is unchanged: this extends
## its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd) and loads only with
## exactly 0.3.4.
## 0.3.4 keeps the world it was given (`game`) after that world is gone. Back on the title screen
## (game.gd quits to TITLE_SCENE) or while another save loads, pool_clones.gd `_process` copies the
## freed world into a typed variable once a second ("Trying to assign invalid previously freed
## instance", a script error each time), and pool_flow.gd `_exit_tree` does the same at quit. The
## world is forgotten as it closes (Mods.world_closed), so every `is_instance_valid(mod.game)` check
## in the pack sees "no world", as it does before the first world loads. Nothing else changes.


func _ready() -> void:
	super()
	Mods.world_closed.connect(_patch_world_closed)


func _patch_world_closed(world: Node) -> void:
	if game == world:
		game = null
