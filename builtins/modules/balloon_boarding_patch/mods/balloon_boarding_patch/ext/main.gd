extends "res://mods/balloon_boarding/main.gd"
## devanon patch 1.0.1 for Balloon Boarding 1.0.0 (modChad). The author's pack is unchanged: this
## extends its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd) and loads only
## with exactly 1.0.0.
## Idle cost: 1.0.0 went over every live pony for every balloon on every physics tick, wherever Anon
## was: about 30 us per tick with nopony near a balloon (tools/modding/test_bundled_smoke_a.gd). Its
## two cases need Anon at a balloon (he carries a pony into the basket while aboard) or a pony
## boarding one (the balloon's own _boarding list). So the mod now runs only while one of those
## holds, or while a pony it is tracking (held, just let go, invited) is still in its lists, and
## otherwise looks again PATCH_CHECK seconds later. Behaviour near a balloon is unchanged.

## Metres from a balloon within which Anon counts as at it (the ramp, the basket, carrying her in).
const PATCH_NEAR := 20.0
const PATCH_CHECK := 0.5
## 1.0.1 (audit 2026-11-20): at a balloon with nopony tracked yet, the mod looked over every live
## pony on every physics tick, the whole flight long. It now looks PATCH_SCAN seconds apart until a
## pony is tracked; from then on it runs on every tick as the author wrote it (a release must be
## seen on its own tick, before the balloon's). A carried pony is first seen at most 0.1 s later.
const PATCH_SCAN := 0.1
var _patch_wait := 0.0


func _physics_process(delta: float) -> void:
	if _held.is_empty() and _released.is_empty() and _invited.is_empty():
		_patch_wait -= delta
		if _patch_wait > 0.0: return
		if not _patch_busy():
			_patch_wait = PATCH_CHECK
			return
		_patch_wait = PATCH_SCAN
	super(delta)


## Anon within PATCH_NEAR of a balloon, or somepony on her way up a ramp.
func _patch_busy() -> bool:
	var balloons := get_tree().get_nodes_in_group("hot_air_balloons")
	if balloons.is_empty(): return false
	var anon := _patch_anon()
	for balloon: Node in balloons:
		if not balloon is Node3D: continue
		var boarding: Variant = balloon.get("_boarding")
		if boarding is Dictionary and not (boarding as Dictionary).is_empty(): return true
		if anon != null and anon.global_position.distance_squared_to((balloon as Node3D).global_position) < PATCH_NEAR * PATCH_NEAR: return true
	return false


func _patch_anon() -> Node3D:
	var game: Node = Mods.game
	var inventory: Variant = game.get("inventory") if is_instance_valid(game) else null
	var body: Variant = inventory.get("player_body") if inventory != null and is_instance_valid(inventory) else null
	return body if body is Node3D and is_instance_valid(body) else null
