extends RefCounted
## Pause menu > Support > "Get unstuck" (player bug board #37: climbing in through a Golden Oak
## window left a player inside the tree, and the save could not go on until he got out). Puts the
## player outside the front door of the nearest house, else on the ground where he stands.
const REACH := 40.0
const EDGES := preload("res://world/cloudsdale/edges.gd")

## Whatever keeps him slow or low goes too: the companion pace, a toggled walk, a crouch, a seat he cannot leave.
static func clear_slow(game: Node) -> void:
	var player: Node = game.get("player") if is_instance_valid(game) else null
	if player == null: return
	var body: Node = player.get_node_or_null("Body") if game.get("xr_active") == true else player
	if body == null: return
	if body.has_method("clear_slow"): body.clear_slow()

## What happened, for the Support page's status line.
static func run(game: Node) -> String:
	var body: Node3D = game.get("player") as Node3D if is_instance_valid(game) else null
	# The headset rig moves by its Body; the desktop player is the body itself and has no
	# teleport(), which made this button always answer "Nothing to move" on desktop (thread
	# report 2026-10-30).
	if body != null and bool(game.get("xr_active")): body = body.get_node_or_null("Body") as Node3D
	if body == null or not body.is_inside_tree(): return "Nothing to move right now."
	clear_slow(game)
	if is_instance_valid(body.get("seat")) and body.has_method("force_stand_up"): body.force_stand_up()
	var here := body.global_position
	var city := EDGES.town(body)
	if city != null and EDGES.aloft(city, here): return _in_city(city.part("edges"), body as CharacterBody3D)
	var nearest: Node3D = null
	var best := REACH
	for house: Node in body.get_tree().get_nodes_in_group("house_interiors"):
		if not (house is Node3D) or not house.has_method("outside"): continue
		var centre: Vector3 = house.center() if house.has_method("center") else (house as Node3D).global_position
		if here.distance_to(centre) < best: best = here.distance_to(centre); nearest = house
	var target := Vector3.INF
	if nearest != null:
		target = nearest.outside()
	elif WorldTerrain.instance != null:
		var ground: float = WorldTerrain.instance.height_at(here)
		if is_finite(ground): target = Vector3(here.x, ground, here.z)
		if target.is_finite():
			var town := _town(target)
			# In a ravine, far down the mountain under Cantertown, or asked twice: back to town.
			var again := _asked_msec >= 0 and Time.get_ticks_msec() - _asked_msec < AGAIN_MSEC
			var below := target.y < town.y - FAR_BELOW and Vector2(target.x - town.x, target.z - town.z).length() < TOWN_REACH
			_asked_msec = Time.get_ticks_msec()
			if again or below or trapped(target): target = town; _asked_msec = -1
	if not target.is_finite(): return "No safe ground found nearby. Try the map to travel instead."
	if "flying" in body: body.flying = false
	if body.has_method("teleport"): body.teleport(target + Vector3.UP * .3)
	else:
		body.global_position = target + Vector3.UP * .3
		if "velocity" in body: body.set("velocity", Vector3.ZERO)
	if is_instance_valid(WorldTerrain.instance): WorldTerrain.instance.focus(target)
	print("[unstuck] %s -> %s" % [here.round(), target.round()])
	if nearest != null: return "Moved you outside the nearest front door."
	return "Moved you back to town." if Vector2(target.x - here.x, target.z - here.z).length() > 1.0 else "Moved you onto the ground. Still stuck? Use it again and you go back to town."

## No front door near: the ground under him first, the nearer town the second time within a minute.
const AGAIN_MSEC := 60000
static var _asked_msec := -1
## The rocks 340 m below Cantertown (player issue #30, X 562 Z -2093): town at once.
const FAR_BELOW := 60.0
const TOWN_REACH := 600.0
## A hole he can only fall into: no way on foot leads
## ROAM metres off without a climb steeper than he can walk.
const ROAM := 80.0
const STEP := 2.0
static func trapped(at: Vector3) -> bool:
	var land: Node = WorldTerrain.instance
	var seen := {Vector2i.ZERO: at.y}
	var next: Array[Vector2i] = [Vector2i.ZERO]
	while not next.is_empty():
		var cell: Vector2i = next.pop_back()
		if Vector2(cell).length() * STEP >= ROAM: return false
		for side: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
			var there := cell + side
			if seen.has(there): continue
			var y: float = land.height_at(Vector3(at.x + there.x * STEP, 0.0, at.z + there.y * STEP))
			if not is_finite(y) or y - float(seen[cell]) > STEP: continue
			seen[there] = y
			next.append(there)
	return true

## Where a traveller arrives in the nearer of the two towns.
static func _town(here: Vector3) -> Vector3:
	var best := Vector3.INF
	for id: String in ["horseville", "cantertown"]:
		var at := WorldLayout.raised_arrival(id)
		if not at.is_finite():
			var spot := WorldLayout.spawn(id)
			at = Vector3(spot.x, 0.0, spot.y)
			at.y = WorldTerrain.instance.height_at(at)
		if is_finite(at.y) and (not best.is_finite() or here.distance_to(at) < here.distance_to(best)): best = at
	return best if best.is_finite() else here

## Up in Cloudsdale the land is no help, and a front door may be a storey away from him.
static func _in_city(edges: Node, body: CharacterBody3D) -> String:
	if edges == null: return "Cloudsdale is still loading. Try again in a moment."
	var here := body.global_position
	if is_instance_valid(body.get("seat")):
		if body.has_method("force_stand_up"): body.force_stand_up()
		else: body.stand_up()
	var target: Vector3 = edges.way_out(body)
	if not target.is_finite(): return "No safe ground found nearby. Try the map to travel instead."
	if "flying" in body: body.flying = false
	EDGES.set_down(body, target)
	print("[unstuck] %s -> %s" % [here.round(), target.round()])
	return "Moved you onto the nearest street."
