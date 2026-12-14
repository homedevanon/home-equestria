extends "res://mods/grooming/main.gd"
## devanon patch 1.0.4 for Grooming 1.0.5 (Anon, modChad; 1.0.0 was for 1.0.2, 1.0.2 for 1.0.3, 1.0.3 for 1.0.4, same fix;
## 1.0.5 only seats the ruffled feathers on the wing, 2026-12-04). The author's pack is unchanged: this
## extends its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd) and loads only
## with exactly 1.0.5 (the fields and _physics_process this reads are unchanged since 1.0.4).
## Idle cost: 1.0.2 and 1.0.3 go over every visible pony twenty times a second for wing preening (her
## touch body's petting state), whether or not Anon was anywhere near one: about 26 us per physics
## tick with nothing groomed (tools/modding/test_bundled_smoke_a.gd). Preening needs Anon's hand
## or his desktop petting on her wing, so now the ponies are only looked over while one stands
## within PATCH_REACH of his camera, or a grooming is under way. Everything else is unchanged.

## Between its 20-a-second looks, with nothing groomed, no desktop brush shown and the brushing
## loop silent, its per-tick easing steps have nothing to do: they are skipped until the next look
## (measured 10.6 -> 9.3 us per tick; what is left is the 20-a-second look itself).

## Metres from Anon's camera inside which a pony can be preened (her wing, the biggest princess).
const PATCH_REACH := 4.0


func _physics_process(delta: float) -> void:
	if _tick + delta < TICK and _sessions.is_empty() and not _desk_down and _desk_blend <= 0.0 and not is_instance_valid(_desk_item) \
			and (_loop == null or not _loop.playing) and Time.get_ticks_msec() >= _loop_until:
		_tick += delta
		return
	super(delta)


func _sense_preening(game: Node, dt: float) -> void:
	if _sessions.is_empty() and not _patch_pony_near(game): return
	super(game, dt)


func _patch_pony_near(game: Node) -> bool:
	var camera := _camera()
	if camera == null: return false
	var at := camera.global_position
	var mares: Variant = game.get("mares")
	if not mares is Array: return false
	for pony: Variant in mares:
		if is_instance_valid(pony) and pony is Node3D and (pony as Node3D).global_position.distance_squared_to(at) < PATCH_REACH * PATCH_REACH: return true
	return false


## 1.0.2 (audit 2026-11-20). 1.0.3's _ponies() builds the list of every awake pony in town for each
## caller: the 20 Hz preening look once anypony is near, and on desktop the wing hint 12.5 times a
## second. Every caller then needs her within 3 m of the camera (desktop) or 2.5 m of a brush tip
## in Anon's hand, so only ponies within PATCH_LIST_REACH of the camera go through the author's
## checks. Without a camera the author's list is used as it is.
const PATCH_LIST_REACH := 6.0


func _ponies(game: Node) -> Array:
	var camera := _camera()
	if camera == null: return super(game)
	var out := []
	var mares: Variant = game.get("mares")
	if not mares is Array: return out
	var at := camera.global_position
	for pony: Variant in mares:
		if not is_instance_valid(pony) or not pony is Node3D: continue
		var mare: Node3D = pony
		if not mare.is_inside_tree() or mare.global_position.distance_squared_to(at) > PATCH_LIST_REACH * PATCH_LIST_REACH: continue
		if mare.is_visible_in_tree() and not bool(mare.get("sleeping")): out.append(mare)
	return out
