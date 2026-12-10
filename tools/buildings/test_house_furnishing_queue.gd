extends SceneTree
## Run against the game with --headless --script res://tools/buildings/test_house_furnishing_queue.gd.

class House extends Node3D:
	var _furnished := false
	var furnish_done := false
	var starts := 0
	func begin_queued_furnishing() -> void:
		_furnished = true
		starts += 1
	func _reach_squared() -> float: return 4.0
	func contains(point: Vector3) -> bool: return point.distance_to(global_position) <= 1.0

var checks := 0
var failures := 0

func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("HOUSE_FURNISHING_FAIL ", description)

func home(parent: Node, x: float) -> House:
	var house := House.new()
	parent.add_child(house)
	house.position.x = x
	return house

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var scheduler: Script = load("res://world/interiors/house_furnishing_queue.gd")
	var world := Node3D.new()
	root.add_child(world)
	var queue: Node = scheduler.new()
	world.add_child(queue)
	queue.set_process(false)
	var eye := Node3D.new()
	world.add_child(eye)
	var near := home(world, 10.0)
	var edge := home(world, 60.0)
	var far := home(world, 170.0)
	var owned := home(world, 500.0)
	owned.set_meta("shared_player_home", true)
	var outside := home(root, 0.0)
	check(not scheduler.enqueue(outside), "standalone interiors keep the ordinary furnishing path")
	for house in [edge, far, owned, near]: check(scheduler.enqueue(house), "playing-world house enqueued")
	scheduler.enqueue(near)
	queue._process(1.0)
	check(near.starts == 0, "wait for the streaming anchor")
	queue.anchor = eye
	check(queue.wanted_at_start(edge) and queue.wanted_at_start(owned) and not queue.wanted_at_start(far), "cover waits for near and player homes")
	queue._process(1.0)
	check(near.starts == 1 and edge.starts == 0, "nearest starts first")
	queue._process(1.0)
	check(edge.starts == 0, "one layout at a time")
	near.furnish_done = true
	queue._process(1.0)
	check(edge.starts == 1, "house on the radius is included")
	edge.free()
	queue._process(1.0)
	check(owned.starts == 1, "an unloaded active house releases its turn")
	owned.furnish_done = true
	queue._process(1.0)
	check(far.starts == 0, "distant vacant house stays pending")
	eye.position.x = 170.0
	queue._process(1.0)
	check(far.starts == 1, "moving the anchor schedules the destination")
	far.furnish_done = true
	eye.position = Vector3.ZERO
	queue._process(1.0)
	check(near.starts == 1, "revisiting keeps the completed layout")
	var occupied := home(world, 550.0)
	scheduler.enqueue(occupied)
	var pony := Node3D.new()
	world.add_child(pony)
	pony.position = occupied.position
	pony.add_to_group("sim_ponies")
	queue._process(1.0)
	check(occupied.starts == 0, "distant resident waits through startup")
	queue.serve_residents = true
	queue._process(1.0)
	check(occupied.starts == 1, "resident inside a distant home requests its layout")
	world.free()
	outside.free()
	print("HOUSE_FURNISHING_DONE checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
