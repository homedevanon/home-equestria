extends Node
## Where the copter lives: parked outside Sugarcube Corner, the bakery Pinkie lives over. A world's first
## copter waits there rather than in the briefcase (session_item.gd place_new), and one left out in the
## world goes back there once a whole day has passed without the player coming near it (near: its body
## is out in the world, which the briefcase lets go of past 90 m: briefcase_drops.gd
## _sync_dropped_items). It is still a briefcase item: picked up, it goes wherever he takes it.
## The spot is worked out from Sugarcube Corner as the game has it (the town's sugarcube_corner building
## and its front door: house_interior.gd outside), never from fixed coordinates, so a game update or a
## mod that moves the town moves it too: the first level ground with room for the copter a few metres
## out from the door. It is looked for with the player within 100 m of the door, and found once the
## ground's collision there is loaded (the game keeps the terrain's collision only about 64 m round the
## camera); it is kept with the world (Mods.state "home") and checked again whenever he is near, against
## the ground and the buildings only (not ponies, nor the copter standing on it): one that no longer fits
## is replaced, and a copter waiting on it (no body) moves to the new one; one left out goes to the new
## one. That there is no room at all is only concluded with him within ROOM_NEAR of the door, where all
## of it is loaded. Switched off in Settings > Mods, none is parked any more (a save holding one would
## not load without the mod).
## A Ponyville without a Sugarcube Corner (another mod's) has no spot: the copter goes in the briefcase.
## So does one with no room by its door (something built there): with the player near enough to know, a
## new copter goes in the briefcase instead (session_item.gd give: past the quick slots; with the case
## full, none until it has room), and a kept spot that no longer fits, with no other, is forgotten.

const ITEM := "food:pinkie-copter"
const STORE := preload("res://world/inventory/inventory_store.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const HOUSE := preload("res://world/buildings/house_interior.gd")
const COPTER := preload("res://mods/pinkie_copter/copter.gd")
const COPTER_ITEM := preload("res://mods/pinkie_copter/copter_item.gd")
const BUILDING := "sugarcube_corner"
const LANDMARK := "Sugarcube Corner"
## Left this many game hours without the player near it, it is back at Sugarcube Corner.
const AWAY_HOURS := 24.0
const CHECK_EVERY := 3.0
## The spot is worked out only with the camera this near the door.
const NEAR := 100.0
## Within this of the camera the briefcase keeps a set-down item's body (briefcase_drops.gd: 80 m to
## make one, 90 m to let it go).
const BODY_NEAR := 80.0
## Tried in turn: this far out from the door (m), and this far to either side of the way out.
const OUT := [5.0, 6.5, 8.0, 4.0, 9.5]
const SIDE := [0.0, 2.5, -2.5, 4.5, -4.5]
## The pocket copter's centre over the ground (copter_item.gd _half: the item's half height).
const HALF := 0.12
## Ground it stands on: no rougher than this (copter_item.gd ROUGH); the copter's ski points to test.
const ROUGH := 0.35
const SKI := [-1.1, -0.2, 0.7]
## No spot found on this many checks in a row, with the player within ROOM_NEAR of the door and the
## ground there loaded, is no room there (the spots tried reach 9.5 m from the door, and the terrain's
## collision about 64 m round the camera).
const NO_ROOM_CHECKS := 2
const ROOM_NEAR := 40.0
## A spot this close to the one worked out before is the same spot.
const SAME := 2.0
## What a spot must be clear of: the world and solid clouds (copter_item.gd ROOM_MASK without the ponies
## and the player, who move on).
const STATIC_MASK := 1 | 2048 | (1 << 18)

## Emitted when the copter is parked at Sugarcube Corner, new or back there (its loan token).
signal parked(token: String)

var mod: Node   # main.gd
## How far out from the door the spot is tried (OUT); a test may narrow it.
var out_from: Array = OUT
var _wait := 0.0
var _pending := false   # a new one to park, once the spot can be worked out
var _told := false
var _misses := 0   # checks in a row near the door with no spot found


func _ready() -> void:
	Mods.world_ready.connect(func(_world: Node) -> void: _pending = false)


## This mod's save section: "home" (the spot: at, yaw), "seen" (game hours when the player last had it
## near him or with him).
func _state() -> Dictionary:
	var state := Mods.state("pinkie_copter")
	for key: String in state.keys():
		if key not in ["home", "seen"]: state.erase(key)   # what versions before this one kept
	return state


## session_item.gd place_new: a new copter for a player with none, parked at Sugarcube Corner now or as
## soon as the spot can be worked out. False (into the briefcase instead) when Ponyville has no Sugarcube
## Corner.
func park_new() -> bool:
	_misses = 0
	if _no_sugarcube():
		print("[pinkie_copter] Ponyville has no Sugarcube Corner here: the copter goes in the briefcase")
		return false
	_pending = true
	_try_park()
	return true


func pending() -> bool:
	return _pending


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0: return
	_wait = CHECK_EVERY
	if not is_instance_valid(mod.game) or mod.game.get("title_active") == true or mod.inventory_store() == null: return
	_refresh_home()
	if _pending: _try_park()
	_watch()


## Parks the new one if the spot is known: a set-down copter there, as the briefcase keeps one
## (briefcase_drops.gd spawn_owned_drop), standing the way the spot faces. Its body stays only if the
## player is near; otherwise the briefcase makes it when he comes.
func _try_park() -> void:
	if bool(mod.session.call("switched_off")):
		_pending = false
		return
	var store: Object = mod.inventory_store()
	if store == null: return
	if int(mod.session.call("count")) > 0:
		_pending = false
		return
	var home: Variant = _home()
	if not home is Transform3D:
		# Near enough to work the spot out, and none fits: the briefcase instead.
		_misses = _misses + 1 if _room_known() else 0
		if _misses >= NO_ROOM_CHECKS: _in_case(store)
		return
	_misses = 0
	var body: Variant = mod.game.inventory.call("spawn_owned_drop", ITEM, home)
	if not body is RigidBody3D:
		if not _told: print("[pinkie_copter] the briefcase is full: the copter is parked at Sugarcube Corner once it has room")
		_told = true
		return
	_pending = false
	_told = false
	var item := body as RigidBody3D
	var token := str(item.get_meta("token", ""))
	# Standing as the spot faces (copter_item.gd keeps a frozen item's heading, as one put back from a save).
	item.freeze = true
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_to((home as Transform3D).origin) > BODY_NEAR:
		(mod.game.inventory.get("loose") as Dictionary).erase(token)
		item.queue_free()
	_state()["seen"] = _now()
	Mods.save_changed()
	print("[pinkie_copter] parked at Sugarcube Corner")
	parked.emit(token)


## Left out a whole day without him near it, it is back at Sugarcube Corner. With him, in his hand, out
## near him or ridden, the day starts again.
func _watch() -> void:
	var state := _state()
	var now := _now()
	var token := _set_down()
	if token == "" or _out(token):
		if absf(now - float(state.get("seen", -INF))) >= 1.0:
			state["seen"] = now
			Mods.save_changed()
		return
	if now - float(state.get("seen", now)) < AWAY_HOURS: return
	var home: Variant = _home()
	if not home is Transform3D: return
	var store: Object = mod.inventory_store()
	var at: Vector3 = STORE.decode_pose(store.get("loans")[token].world_transform).origin
	state["seen"] = now
	Mods.save_changed()
	if at.distance_to((home as Transform3D).origin) < SAME: return
	store.call("update_drops", {token: home})
	print("[pinkie_copter] left out a day: the copter is back at Sugarcube Corner")
	parked.emit(token)


## The kept spot checked again while he is near it: it stays while it still fits; one that no longer does
## is replaced, and a copter waiting there (no body) moves to the new one.
func _refresh_home() -> void:
	var state := _state()
	var old: Variant = _decode(state.get("home"))
	var door: Variant = _door()
	if not door is Array: return
	if old is Transform3D and _fits(old as Transform3D) is Transform3D: return
	# Not fitting may only mean the ground's collision there is not loaded yet (_fits finds no ground):
	# the kept spot is replaced only with the ground round the door known to be there.
	if old is Transform3D and not _room_known(): return
	var spot: Variant = _spot()
	if not spot is Transform3D:
		if old is Transform3D and _room_known():
			_state().erase("home")
			Mods.save_changed()
			print("[pinkie_copter] Sugarcube Corner's spot no longer fits, and there is no other by its door")
		return
	var fresh := spot as Transform3D
	_keep(fresh)
	if not old is Transform3D: return
	var token := _set_down()
	if token == "" or _out(token): return
	var store: Object = mod.inventory_store()
	var at: Vector3 = STORE.decode_pose(store.get("loans")[token].world_transform).origin
	if at.distance_to((old as Transform3D).origin) < SAME:
		store.call("update_drops", {token: fresh})
		print("[pinkie_copter] Sugarcube Corner's spot moved: the copter waiting there moved with it")


## No room by Sugarcube Corner's door: the new copter goes in the briefcase (session_item.gd give), or,
## with the case full, waits until it has room (tried again on each check, said once).
func _in_case(store: Object) -> void:
	if STORE._place(store.get("slots"), ITEM, -1) < 0:
		if not _told: print("[pinkie_copter] no room by Sugarcube Corner's door, and the briefcase is full: the copter comes once it has room")
		_told = true
		return
	_pending = false
	_told = false
	_misses = 0
	if bool(mod.session.call("give")): print("[pinkie_copter] no room by Sugarcube Corner's door: the copter is in the briefcase")


## A copter stuck where it was set down with no open ground near it (set_down_rescue.gd fallback): its
## spot here, unless that is where it is stuck; null for the briefcase.
func rescue_home(token: String) -> Variant:
	var home: Variant = _home()
	var loans: Dictionary = mod.inventory_store().get("loans")
	if not home is Transform3D or not loans.has(token): return null
	if STORE.decode_pose(loans[token].world_transform).origin.distance_to((home as Transform3D).origin) < SAME: return null
	return {"pose": home, "where": "back at Sugarcube Corner"}


## The spot: the one kept with the world, else worked out now if he is near enough; null if neither.
func _home() -> Variant:
	var kept: Variant = _decode(_state().get("home"))
	if kept is Transform3D: return kept
	var spot: Variant = _spot()
	if spot is Transform3D: _keep(spot as Transform3D)
	return spot


func _keep(spot: Transform3D) -> void:
	_state()["home"] = {"at": [snappedf(spot.origin.x, 0.01), snappedf(spot.origin.y, 0.01), snappedf(spot.origin.z, 0.01)], "yaw": snappedf(spot.basis.get_euler().y, 0.001)}
	Mods.save_changed()


## Where the copter is set down (its loan token), or "".
func _set_down() -> String:
	var store: Object = mod.inventory_store()
	if store == null: return ""
	var loans: Dictionary = store.get("loans")
	for token: Variant in loans:
		var loan: Dictionary = loans[token]
		if CATALOG.canonical(str(loan.get("id", ""))) == ITEM and loan.has("world_transform") and not loan.has("furnishing_home"): return str(token)
	return ""


## Its body is out in the world: the player is near it (or riding it).
func _out(token: String) -> bool:
	var loose: Dictionary = mod.game.inventory.get("loose")
	return loose.has(token) and is_instance_valid(loose[token])


## Where it is set down, or where it waits to be parked; INF with neither (for the map).
func marker_at() -> Vector3:
	var token := _set_down()
	if token != "": return STORE.decode_pose(mod.inventory_store().get("loans")[token].world_transform).origin
	if _pending:
		var home: Variant = _home()
		if home is Transform3D: return (home as Transform3D).origin
		var building := _building()
		if building != null: return building.global_position
	return Vector3.INF


## The spot outside Sugarcube Corner's door, worked out from the building as the game has it now, or
## null: no Sugarcube Corner loaded, the player too far off for the ground there to be solid, or no room.
## Its nose along the front, so somepony coming out of the door sees it side-on, its seat towards them.
func _spot() -> Variant:
	var door: Variant = _door()
	if not door is Array: return null
	var at: Vector3 = door[0]
	var out: Vector3 = door[1]
	var side := out.cross(Vector3.UP).normalized()
	var facing := Basis.looking_at(side, Vector3.UP)
	for distance: float in out_from:
		for across: float in SIDE:
			var spot: Variant = _fits(Transform3D(facing, at + out * distance + side * across))
			if spot is Transform3D: return spot
	return null


## He is near enough Sugarcube Corner's door, and its ground loaded, to know whether there is room by it.
func _room_known() -> bool:
	var door: Variant = _door()
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if not door is Array or camera == null or camera.global_position.distance_to(door[0]) > ROOM_NEAR: return false
	var at: Vector3 = door[0]
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN * 4.0, STATIC_MASK)
	return not get_viewport().get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Sugarcube Corner's door and the way out of it ([point, unit vector]), while the player is near enough
## for the ground there to be solid; null otherwise.
func _door() -> Variant:
	var building := _building()
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if building == null or camera == null: return null
	var interior := building.get_node_or_null("HouseInterior")
	var door: Vector3 = interior.call("outside") if interior != null and interior.has_method("outside") else building.global_position
	if Vector2(door.x - camera.global_position.x, door.z - camera.global_position.z).length() > NEAR: return null
	var centre: Vector3 = interior.call("center") if interior != null and interior.has_method("center") else building.global_position
	var out := door - centre
	out.y = 0.0
	if out.length() < 0.1: out = Vector3(building.global_basis.z.x, 0.0, building.global_basis.z.z)
	return [door, out.normalized()]


## The copter standing there (its pose, as its item keeps it) if the spot fits: outdoors, on ground no
## rougher than ROUGH under its ski, with room for it among the world's things (not ponies, nor the
## copter itself if it stands there); null if not.
func _fits(spot: Transform3D) -> Variant:
	var space := get_viewport().get_world_3d().direct_space_state
	var size := COPTER.form_size(get_tree())
	var point := spot.origin
	if HOUSE.at(get_tree(), point) != null: return null
	var low := INF
	var high := -INF
	for along: float in SKI:
		var under := point + spot.basis * Vector3(0.0, 0.0, along * size)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(under + Vector3.UP * 2.0, under + Vector3.DOWN * 4.0, 1 | (1 << 18)))
		if hit.is_empty(): return null
		low = minf(low, (hit.position as Vector3).y)
		high = maxf(high, (hit.position as Vector3).y)
	if high - low > ROUGH: return null
	var where := Transform3D(spot.basis, Vector3(point.x, high, point.z))
	if not COPTER_ITEM.room(space, where, size, STATIC_MASK, _own_bodies()): return null
	return Transform3D(spot.basis, where.origin + Vector3.UP * HALF)


## The copter's own bodies, if it is set down with a body (its item and the grown copter's).
func _own_bodies() -> Array[RID]:
	var bodies: Array[RID] = []
	var token := _set_down()
	var item: Variant = (mod.game.inventory.get("loose") as Dictionary).get(token) if token != "" else null
	if not item is Node or not is_instance_valid(item): return bodies
	for node: Node in [item as Node] + (item as Node).find_children("*", "CollisionObject3D", true, false):
		if node is CollisionObject3D: bodies.append((node as CollisionObject3D).get_rid())
	return bodies


## Sugarcube Corner in a loaded town (place_directory.gd finds it the same way), by its node name, or a
## building tagged as it (town.tscn: landmark_plot, landmark).
func _building() -> Node3D:
	if not is_inside_tree(): return null
	for town: Node in get_tree().get_nodes_in_group("town_roots"):
		var building := town.get_node_or_null(BUILDING) as Node3D
		if building != null: return building
		for child: Node in town.get_children():
			if child is Node3D and (str(child.get_meta("landmark_plot", "")) == BUILDING or str(child.get_meta("landmark", "")) == LANDMARK): return child
	return null


## Ponyville is loaded and has no Sugarcube Corner.
func _no_sugarcube() -> bool:
	if _building() != null or not is_inside_tree(): return false
	return get_tree().get_nodes_in_group("town_roots").any(func(town: Node) -> bool: return String(town.name).to_lower().contains("ponyville"))


func _now() -> float:
	return float(TimeOfDay.day) * 24.0 + float(TimeOfDay.hours)


static func _decode(value: Variant) -> Variant:
	if not value is Dictionary or not (value as Dictionary).get("at") is Array or ((value as Dictionary).at as Array).size() != 3: return null
	var at: Array = value.at
	return Transform3D(Basis(Vector3.UP, float(value.get("yaw", 0.0))), Vector3(float(at[0]), float(at[1]), float(at[2])))
