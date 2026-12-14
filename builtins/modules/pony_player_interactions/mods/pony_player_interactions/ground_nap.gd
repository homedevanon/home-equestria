extends Node
## Lying down on open ground as a pony. Human Anon's X on open grass makes the game's temporary nap surface
## (world/relationships/shared_nap_grass.gd toggle: supported_ground, sit_on, toggle_couch_sleep), a couch to the game:
## sleep (hold Space lying down, player_sleep.gd and its wake picker) and ponies' nap company and cuddles come from it.
## Its ground test and its company spots are measured for a human lying on his back (a 1.55 x 1.65 m box, her head at
## his shoulder 18 cm off his middle), so for a pony player the game's X makes a nap laid out for a human or, where that
## box does not fit, only lays her down on the spot (pony_form.gd ground posture), with no sleep and no company.
## Here, before the game reads the X (its _unhandled_input), a pony standing or sitting on open ground gets the game's
## own surface, made by its own static (shared_nap_grass.gd create_surface: its two seats, couch rules, company,
## release), named "GrassNap" and labelled grass as the game's own is, placed where she stands and facing her way, its
## second seat beside her at a lying pony's width (the two barrels side by side), on the side with room; the game's
## natural-ground, slope, water and clearance limits, sized for her lying body and laid along the ground (look). Then the
## game's own steps: sit_on its first seat, the "shared_nap_surface" mark, toggle_couch_sleep (the pony form lies down on
## it). Getting up: X again (here, through the rig's stand_up) or the game's Q; the surface is taken away once she has
## left its seat (its _exit_tree lets any pony on it go), as the game's temporary one takes itself away.
## Where there is no nap to be had, the game's X lies her down on the spot, without sleep; Space held there says why.

const GRASS := preload("res://world/relationships/shared_nap_grass.gd")
const WATER := preload("res://world/water/water_contact.gd")
const TYPING := preload("res://world/ui/typing_guard.gd")
## Her lying body (m, times her size): barrel width, height, nose to tail.
const LYING_SIZE := Vector3(0.56, 0.6, 1.45)
## The second seat beside hers: her half width and a grown mare's (shared_nap_grass.gd LYING_HALF_WIDTH 0.22) and a
## little air between.
const HALF_WIDTH := 0.22
const SIDE_AIR := 0.04
## The game's own limits (shared_nap_grass.gd supported_ground): the ground's steepest, how far it may be off level (here
## off the plane her body lies along), and where its clearance box starts above the ground. Her box lies along that plane
## too: a level box starting 5 cm up would touch the ground itself on a slope past 3 to 4 degrees.
const STEEPEST := 0.9
const UNEVEN := 0.12
const ROOM_FROM := 0.155
const PROBE := 0.6
## The game's sleep hold (desktop_player.gd SLEEP_HOLD).
const SLEEP_HOLD := 1.5
## Why there is no nap here, as the player is told it (the game's line over the quick slots).
const WHY := {
	"ground": "You can only sleep on open ground.",
	"steep": "Too steep to sleep here.",
	"water": "Too wet to sleep here.",
	"room": "Not enough room to sleep here.",
}

var rig: Node3D
var form: Node
var inventory: Node
## The surface while she is on it (or until she has left it).
var surface: Node3D
## Why the last X made no surface ("" when it did): a key of WHY, or the game's step that refused.
var last_refusal := ""
var _left_for := 0.0
var _space_held := 0.0


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.physical_keycode != KEY_X or key.ctrl_pressed or key.alt_pressed: return
	if TYPING.active(): return
	# Up from it, also while a movement key keeps the game's own mark off (shuffle.gd).
	if on_surface() and rig.get("controls_locked") != true:
		rig.call("stand_up")
		get_viewport().set_input_as_handled()
		return
	if _free() and lie_down():
		get_viewport().set_input_as_handled()


## She is on this surface's own seat.
func on_surface() -> bool:
	if not is_instance_valid(surface) or not is_instance_valid(rig): return false
	var seats: Variant = surface.get("seats")
	return seats is Array and not (seats as Array).is_empty() and is_instance_valid((seats as Array)[0]) and rig.get("seat") == (seats as Array)[0]


## Standing or sitting on the ground, nothing else holding her.
func _free() -> bool:
	if not is_instance_valid(rig) or not is_instance_valid(form): return false
	if rig.get("controls_locked") == true or rig.get("flying") == true: return false
	if rig.has_meta("shared_nap_surface"): return false
	var seat: Variant = rig.get("seat")
	if seat is Node and is_instance_valid(seat): return false
	var swim: Variant = rig.get("swimming")
	if swim is Object and (swim as Object).get("active") == true: return false
	if form.has_method("avatar_hidden") and form.call("avatar_hidden") == true: return false
	if form.has_method("_piloting") and form.call("_piloting") == true: return false
	if form.get("_seated") == true: return false
	var posture := str(form.call("ground_posture")) if form.has_method("ground_posture") else ""
	return posture == "" or posture == "sit"


## The surface made and her lying on it, through the game's own steps; false (nothing changed) where the ground is not
## open grass, then the game's own X goes on (she lies down on the spot).
func lie_down() -> bool:
	var avatar: Variant = form.get("avatar")
	if not (avatar is CharacterBody3D) or not is_instance_valid(avatar): return false
	var body := avatar as CharacterBody3D
	var size := float(body.get("body_scale")) if body.get("body_scale") is float else 1.0
	var forward := -body.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.01: forward = Vector3.FORWARD
	var facing := Basis.looking_at(forward.normalized(), Vector3.UP)
	var space := body.get_world_3d().direct_space_state
	var excludes := excluded()
	var here := look(space, body.global_position, facing, size, excludes)
	last_refusal = str(here.why)
	if not last_refusal.is_empty(): return false
	var at: Vector3 = here.at
	# Her partner's seat: on her right if there is room for a pony lying there, else her left, else right anyway (the
	# game's own fits() and invite() then judge each pony who would come); at the ground's height there.
	var gap := HALF_WIDTH * size + HALF_WIDTH + SIDE_AIR
	var side := gap
	var beside := at.y
	for try: float in [gap, -gap]:
		var spot := look(space, at + facing * Vector3(try, 0, 0), facing, 1.0, excludes)
		if str(spot.why).is_empty():
			side = try
			beside = (spot.at as Vector3).y
			break
	var root: Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	var offsets: Array[Vector3] = [Vector3.ZERO, Vector3(side, beside - at.y, 0)]
	var made: Node3D = GRASS.create_surface(root, Transform3D(facing, at + Vector3.UP * 0.015), offsets)
	if made == null:
		last_refusal = "the game made no surface"
		return false
	made.name = "GrassNap"
	made.set("rest_label", "grass")
	if not _sit(made.get("seats")[0]):
		made.queue_free()
		last_refusal = "the seat refused her"
		return false
	rig.set_meta("shared_nap_surface", made)
	if not bool(rig.call("toggle_couch_sleep")):
		rig.call("stand_up")
		if rig.has_meta("shared_nap_surface"): rig.remove_meta("shared_nap_surface")
		made.queue_free()
		last_refusal = "she could not lie down on it"
		return false
	surface = made
	_left_for = 0.0
	last_refusal = ""
	return true


## The game takes a seat only within 3 m and in sight of the camera drawn now (world/life/seating.gd
## player_seat_accessible). The third-person camera is that far behind her from a "Your size" of x1.2, or zoomed out a
## notch, and every nap would be refused: her own eye's camera answers for her here, and the drawn one is back at once.
func _sit(seat: Node3D) -> bool:
	var drawn := get_viewport().get_camera_3d()
	var own: Variant = rig.get("camera")
	if own is Camera3D and is_instance_valid(own): (own as Camera3D).current = true
	var sat: bool = rig.call("sit_on", seat) == true
	if is_instance_valid(drawn) and drawn != own: drawn.current = true
	return sat


## Her own bodies, which no test here should hit.
func excluded() -> Array[RID]:
	var out: Array[RID] = []
	var avatar: Variant = form.get("avatar") if is_instance_valid(form) else null
	for owner_node: Variant in [rig, avatar]:
		if not (owner_node is Node) or not is_instance_valid(owner_node): continue
		if owner_node is CollisionObject3D: out.append((owner_node as CollisionObject3D).get_rid())
		for part: Node in (owner_node as Node).find_children("*", "CollisionObject3D", true, false):
			out.append((part as CollisionObject3D).get_rid())
	return out


## A lying pony of this size at `from`, her head along `facing`: {"why": "" or a key of WHY, "at": the ground under her}.
## The ground under her middle, her two sides and her two ends has to be open ground, no steeper than the game allows and
## dry; and her body, laid along it, clear of the world, ponies and the game's other blockers (its mask, 1 | 2 | 2048).
func look(space: PhysicsDirectSpaceState3D, from: Vector3, facing: Basis, size: float, excludes: Array[RID]) -> Dictionary:
	var middle := ground(space, from, excludes)
	if not str(middle.why).is_empty(): return middle
	var at: Vector3 = middle.at
	var rim: Array[Vector3] = []
	for offset: Vector3 in [Vector3(LYING_SIZE.x * 0.5, 0, 0), Vector3(-LYING_SIZE.x * 0.5, 0, 0), Vector3(0, 0, LYING_SIZE.z * 0.5), Vector3(0, 0, -LYING_SIZE.z * 0.5)]:
		var point := ground(space, at + facing * (offset * size), excludes, false)
		if not str(point.why).is_empty(): return {"why": point.why, "at": at}
		rim.append(point.at)
	for pair: Array in [[rim[0], rim[1]], [rim[2], rim[3]]]:
		if absf(((pair[0] as Vector3).y + (pair[1] as Vector3).y) * 0.5 - at.y) > UNEVEN: return {"why": "steep", "at": at}
	var back := (rim[2] - rim[3]).normalized()
	var up := back.cross(rim[0] - rim[1]).normalized()
	var box := BoxShape3D.new()
	box.size = Vector3(LYING_SIZE.x * size, LYING_SIZE.y * size + 0.05 - ROOM_FROM, LYING_SIZE.z * size)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = 1 | 2 | 2048
	query.exclude = excludes
	query.transform = Transform3D(Basis(up.cross(back).normalized(), up, back), at + up * (ROOM_FROM + box.size.y * 0.5))
	return {"why": "" if space.intersect_shape(query, 1).is_empty() else "room", "at": at}


## The ground at one point, by the game's rules: the terrain or a collider marked "nap_ground" (`open`: asked of her middle
## only, as the game does), no steeper than STEEPEST, not under water.
func ground(space: PhysicsDirectSpaceState3D, from: Vector3, excludes: Array[RID], open := true) -> Dictionary:
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from + Vector3.UP * PROBE, from - Vector3.UP * PROBE, 1, excludes))
	if hit.is_empty(): return {"why": "steep", "at": from}
	var at: Vector3 = hit.position
	if open:
		var collider := hit.collider as Node
		if collider == null or not (collider.is_class("Terrain3D") or "terrain" in collider.name.to_lower() or collider.get_meta("nap_ground", false)):
			return {"why": "ground", "at": at}
	if (hit.normal as Vector3).y < STEEPEST: return {"why": "steep", "at": at}
	if is_finite(WATER.surface_above(space, at + Vector3.UP * 0.01)): return {"why": "water", "at": at}
	return {"why": "", "at": at}


## Lying on the spot (the game's own X, where there is no nap), Space held as long as its sleep takes: the nap tried from
## here, and slept on; or the reason there is none, on the game's line over the quick slots.
func _ask_sleep(delta: float) -> void:
	var lying: bool = is_instance_valid(form) and form.has_method("ground_posture") and str(form.call("ground_posture")) == "lie_down"
	if not lying or TYPING.active() or not is_instance_valid(rig) or rig.get("controls_locked") == true or not Input.is_action_pressed("move_jump"):
		_space_held = 0.0
		return
	var before := _space_held
	_space_held += delta
	if before >= SLEEP_HOLD or _space_held < SLEEP_HOLD: return
	if lie_down():
		var sleeper := get_tree().get_first_node_in_group("player_sleep")
		if sleeper != null: sleeper.call("sleep")
		return
	var bar: Variant = inventory.get("hotbar") if is_instance_valid(inventory) else null
	if bar is Object and is_instance_valid(bar) and (bar as Object).has_method("set_message"):
		(bar as Object).call("set_message", WHY.get(last_refusal, "You can't sleep here."))


## Once she has left its first seat (the game stood her up), the surface goes, letting any pony on it go.
func _physics_process(delta: float) -> void:
	_ask_sleep(delta)
	if surface == null: return
	if not is_instance_valid(surface):
		surface = null
		return
	if on_surface():
		_left_for = 0.0
		return
	_left_for += delta
	if _left_for > 0.2: _take_away()


func _take_away() -> void:
	if is_instance_valid(surface):
		if is_instance_valid(rig) and rig.has_meta("shared_nap_surface") and rig.get_meta("shared_nap_surface") == surface:
			rig.remove_meta("shared_nap_surface")
		surface.queue_free()
	surface = null


## Switched off (or the form gone) while she lies on it: the game stands her up, and the surface goes. Not when the
## world itself is closing: her rig has left the tree with it by then, and the game's stand-up would look for floor in a
## world that is gone (exit_space.gd clear_floor).
func _exit_tree() -> void:
	if on_surface() and rig.is_inside_tree():
		if rig.has_meta("shared_nap_surface"): rig.remove_meta("shared_nap_surface")
		if rig.has_method("force_stand_up"): rig.call("force_stand_up")
	_take_away()
