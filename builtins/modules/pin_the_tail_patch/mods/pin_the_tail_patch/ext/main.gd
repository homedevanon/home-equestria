extends "res://mods/pin_the_tail/main.gd"
## devanon patch 1.0.3 for Pin the Tail on the Pony 0.4.2 (Anon, modChad). The author's pack is
## unchanged: this extends its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd)
## and loads only with exactly 0.4.2.
## 1.0.3 (2026-11-22): 0.4.2 already holds the rest of 1.0.2 (the AI-search fix and its own lighter
## tails), so only the desktop hint fix is left.


## 1.0.1 (audit 2026-11-20). On desktop the mod answers the game's hint poll (12 times a second,
## anywhere in the world) with a ray cast and a search of every held item's nodes. Its parts
## (poster, basket, reset) all sit within about a metre of the poster and the ray is short, so
## away from the poster it now answers "nothing" at once, as its VR path already did.
const PATCH_HINT_REACH := 4.0


func interaction_hint() -> Dictionary:
	if is_instance_valid(_poster):
		var inventory := _inventory()
		if inventory != null and _desktop(inventory):
			var camera := _camera(inventory)
			if camera == null or not _near_poster(camera.global_position, PATCH_HINT_REACH): return {}
	return super()
