extends "res://mods/fishing/reactions.gd"
## devanon patch 1.0.0 for Fishing 0.7.1: a pony's own catch is called out (over her head and in
## her voice) only when Anon is within PATCH_HEAR of her, and any catch is written to the ponies'
## memory only when Anon is within the mod's own WITNESS_RANGE of the rod. Before, both happened
## anywhere in town: the voice line could use a paid speech service and the memory line went into
## later AI prompts. Anon's own catches are unchanged (he is at the rod).

## Metres from Anon's camera inside which he hears a pony call out her catch.
const PATCH_HEAR := 15.0


func pony_caught(rod: Node3D, fish: Dictionary) -> void:
	var pony := _actor_for(rod)
	if pony == null or not _patch_near(pony.global_position, PATCH_HEAR): return
	super(rod, fish)


func _remember(rod: Node3D, text: String, always := false) -> void:
	if not _patch_near(rod.global_position, WITNESS_RANGE): return
	super(rod, text, always)


## Is Anon's camera within `within` metres of `at`?
func _patch_near(at: Vector3, within: float) -> bool:
	if not is_instance_valid(host) or not host.is_inside_tree(): return false
	var cam: Camera3D = host.get_viewport().get_camera_3d()
	return cam != null and cam.global_position.distance_to(at) <= within
