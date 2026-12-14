extends Node
## Shifting along while you rest, with the movement keys, without an animation. The game gives it to a human only: lying
## on a bed or a couch (world/life/couch/player_rest.gd shift, which desktop_player.gd skips for a pony) and sitting on
## the ground (its bundled Sit Anywhere). Here the player's pony is moved a little each physics tick, resting as she is:
## - lying on a bed or couch: along her own body and across it, as far as its own bounds for a shift go (a bed: her nose,
##   her middle and her hips; a couch: her middle) and while its cushion is under her at the height she lay down on. Her
##   seat stays the couch's, so getting up is unchanged.
## - sitting or lying on the ground: the way she looks, on ground no steeper than Sit Anywhere allows, along walls and
##   furniture (room for her to stand, as Sit Anywhere asks, and her head ahead of it), not into water or over an edge.
## - on the grass nap (ground_nap.gd) as on the ground, with her seat: the whole nap while she is alone on it, only her own
##   seat once a pony has the place beside her, so the two can be moved apart.
## The game stands the player up from a nap at any movement key, by the mark it keeps on the rig; that mark is off while a
## key shifts her and back when it is let go. Off in the mod's settings ("Shift along with WASD"), all this stays the game's.

const TYPING := preload("res://world/ui/typing_guard.gd")
const WATER := preload("res://world/water/water_contact.gd")
const GRASS := preload("res://world/relationships/shared_nap_grass.gd")
const MATTRESS := preload("res://world/life/couch/mattress.gd")
const MARK := "shared_nap_surface"
const SUPPORT_MARKS := ["soft_support", "shared_rest_support"]
## The game's speeds for a human (m/s): player_rest.gd SHIFT_SPEED, and Sit Anywhere's SHUFFLE_SPEED.
const LYING_SPEED := 0.3
const SITTING_SPEED := 0.55
## The ground's steepest (Sit Anywhere's GROUND_NORMAL), and the most it may rise or fall under her in one tick (m): less
## than a kerb, a mattress or a step. A cushion: no further than this from where she lay down on it.
const STEEPEST := 0.85
const RISE := 0.06
const CUSHION := 0.08
## Her nose ahead of her middle (the game's own reach for a lying pony, world/life/bed_fit.gd: 0.5 x 1.16) and her hips
## behind it (m, times her size).
const NOSE := 0.58
const HIPS := 0.25
## Her standing room is tried this high above the ground, clear of its own bumps; her middle and her head keep this much
## air before a wall (m).
const LIFT := 0.12
const AIR := 0.12
## Her tilt to the ground under her, taken again this often while she moves (s; the game's own posture rate).
const TILT_EVERY := 0.2

var rig: Node3D
var form: Node
var nap: Node
## The mod's settings: "Shift along with WASD".
var settings: Object
## For tests and debugging: how far she has been moved (m), and why the last step was not taken ("" when it was).
var shifted := 0.0
var last_refusal := ""
var _tilt_in := 0.0
var _was_moving := false
var _own: Array[RID] = []
## The couch or bed she has moved on: the height of its cushion under her at the first step, and the couch's solid marked
## as level support meanwhile (_settle).
var _cushion_of: Node3D
var _cushion := 0.0
var _marked: Node


func _ready() -> void:
	# Before the game's rig (0) reads its keys and the nap's mark, and before the pony's own tick (1).
	process_physics_priority = -10


func _physics_process(delta: float) -> void:
	if not is_instance_valid(rig) or not is_instance_valid(form): return
	_leave(rig.get("seat"))
	var on: bool = settings != null and str(settings.call("get_value", "shuffle")) == "on"
	var keys := Vector2.ZERO
	if on and not TYPING.active(): keys = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var moving := keys.length_squared() > 0.02
	_keep_mark(moving)
	if moving and not _was_moving and is_instance_valid(nap): _own.assign(nap.call("excluded"))
	_was_moving = moving
	if not moving or not _free(): return
	var body := form.get("avatar") as CharacterBody3D
	var posture: Dictionary = body.call("posture_status")
	var kind := str(posture.get("kind", ""))
	if not kind in ["sit", "lie_down"] or str(posture.get("requested", "")) != kind or posture.get("settled") != true: return
	var seat: Variant = rig.get("seat")
	var couch: Node3D = null
	if seat is Node3D and is_instance_valid(seat):
		var value: Variant = (seat as Node3D).get_meta("couch") if (seat as Node3D).has_meta("couch") else null
		# Sitting on a seat, a movement key is the game's: it stands you up.
		if kind != "lie_down" or not (value is Node3D) or not is_instance_valid(value): return
		couch = value
	var own_nap: bool = couch != null and is_instance_valid(nap) and nap.get("surface") == couch
	var yaw := rig.rotation.y if couch == null or own_nap else body.global_rotation.y
	var step := Basis(Vector3.UP, yaw) * Vector3(keys.x, 0.0, keys.y)
	step = step.limit_length(1.0) * (LYING_SPEED if kind == "lie_down" else SITTING_SPEED) * delta
	# Held back, along whatever held her (Sit Anywhere's way: one world axis at a time).
	var moved := Vector3.ZERO
	for part: Vector3 in [step, Vector3(step.x, 0.0, 0.0), Vector3(0.0, 0.0, step.z)]:
		if part.length_squared() > 1e-9: moved = _move(body, part, couch, seat as Node3D if couch != null else null, own_nap)
		if moved != Vector3.ZERO: break
	if moved == Vector3.ZERO: return
	shifted += moved.length()
	if own_nap:
		if _company(couch): (seat as Node3D).global_position += moved
		else: couch.global_position += moved
		# The game's fallback for where she gets up (desktop_player.gd), as Sit Anywhere keeps it.
		if "_seat_return" in rig: rig.set("_seat_return", body.global_position)
	# Her tilt to the ground, taken again where she is now.
	if couch != null and not own_nap: return
	_tilt_in -= delta
	if _tilt_in <= 0.0:
		_tilt_in = TILT_EVERY
		var rest: Variant = body.get("posture")
		if rest is Object and (rest as Object).has_method("support"): (rest as Object).call("support")


## Nothing else has her: typing, a menu or an act (the rig's controls locked), a kiss, flight, a ride.
func _free() -> bool:
	if not (form.get("avatar") is CharacterBody3D) or not is_instance_valid(form.get("avatar")): return false
	if rig.get("controls_locked") == true or rig.get("flying") == true or rig.get("view_hold") == true: return false
	if rig.has_meta("kiss_hold") or rig.has_meta("lay_hold") or form.get("_on_balloon") == true: return false
	if form.has_method("avatar_hidden") and form.call("avatar_hidden") == true: return false
	if form.has_method("_piloting") and form.call("_piloting") == true: return false
	return true


## The game's mark for a nap on the ground (any movement key stands the player up): off while a key shifts her.
func _keep_mark(moving: bool) -> void:
	if not is_instance_valid(nap) or nap.call("on_surface") != true: return
	if moving:
		if rig.has_meta(MARK): rig.remove_meta(MARK)
	elif not rig.has_meta(MARK):
		rig.set_meta(MARK, nap.get("surface"))


## A pony has the nap's second place (or is on her way to it).
func _company(couch: Node3D) -> bool:
	var seats: Variant = couch.get("seats")
	if not (seats is Array) or (seats as Array).size() < 2 or not is_instance_valid((seats as Array)[1]): return false
	var other := (seats as Array)[1] as Node
	return other.has_meta("occupant") and is_instance_valid(other.get_meta("occupant"))


## One tick's step, if she may take it: how far she went.
func _move(body: CharacterBody3D, step: Vector3, couch: Node3D, seat: Node3D, own_nap: bool) -> Vector3:
	var from := body.global_position
	var at := from + step
	var space := body.get_world_3d().direct_space_state
	var under := _under(space, from)
	var next := _under(space, at)
	if under.is_empty() or next.is_empty(): return _refuse("nothing under her")
	var floor: float = (next.position as Vector3).y
	var rise := floor - (under.position as Vector3).y
	if absf(rise) > RISE: return _refuse("an edge or a step")
	at.y += rise
	var eye: Variant = rig.get("camera")
	var head: Vector3 = (eye as Node3D).global_position if eye is Node3D and is_instance_valid(eye) else from + Vector3.UP * 0.4
	var there := head + at - from
	if couch == null or own_nap:
		if (next.normal as Vector3).y < STEEPEST: return _refuse("too steep")
		if is_finite(WATER.surface_above(space, Vector3(at.x, floor + 0.01, at.z))): return _refuse("water")
		var middle := from + Vector3.UP * 0.3
		if not _clear(space, middle, middle + step + step.normalized() * AIR): return _refuse("something in the way")
		if not _room(space, body, at) and _room(space, body, from): return _refuse("no room to stand there")
		if not _head_clear(space, at, there) and _head_clear(space, from, head): return _refuse("something in front of her head")
	if couch == null: pass
	elif own_nap and not _company(couch):
		if not str((nap.call("ground", space, at, _own) as Dictionary).why).is_empty(): return _refuse("not open ground")
	else:
		if not own_nap:
			if _cushion_of != couch: _settle(couch, under)
			if absf(floor - _cushion) > CUSHION: return _refuse("off the cushion")
		# Already past the bounds (a big pony on a short bed): back toward the middle is always allowed.
		if not _inside(couch, seat, body, at) and (_inside(couch, seat, body, from) or _flat(at, seat) >= _flat(from, seat)):
			return _refuse("the edge of the %s" % str(couch.call("rest_word")))
	last_refusal = ""
	body.global_position = at
	return at - from


func _refuse(why: String) -> Vector3:
	last_refusal = why
	return Vector3.ZERO


func _flat(point: Vector3, seat: Node3D) -> float:
	return Vector2(point.x - seat.global_position.x, point.z - seat.global_position.z).length()


func _under(space: PhysicsDirectSpaceState3D, at: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.4, at - Vector3.UP * 0.4, 1, _own))


func _clear(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1, _own)).is_empty()


## Nothing solid between her middle and her head, and a little past it (the view sits there).
func _head_clear(space: PhysicsDirectSpaceState3D, at: Vector3, head: Vector3) -> bool:
	var middle := Vector3(at.x, head.y, at.z)
	var way := head - middle
	return way.length_squared() < 1e-6 or _clear(space, middle, head + way.normalized() * AIR)


## Room for her standing body at `at` (the capsule the game stands her in; her resting box reaches half a metre past her
## head). Only asked as "no worse than here": the game may have laid her down where she could not stand.
func _room(space: PhysicsDirectSpaceState3D, body: CharacterBody3D, at: Vector3) -> bool:
	var posture: Variant = body.get("posture")
	var shape: Variant = (posture as Object).get("_standing_shape") if posture is Object else null
	if not (shape is CapsuleShape3D): return true
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.exclude = _own
	query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * ((shape as CapsuleShape3D).height * 0.5 + LIFT))
	return space.intersect_shape(query, 1).is_empty()


## The couch's own bounds for a shift, with her middle at `at`. A nap or a blanket has none for the human (he cannot shift
## there): its rest's.
func _inside(couch: Node3D, seat: Node3D, body: Node3D, at: Vector3) -> bool:
	if not couch.has_method("shift_contains") or is_instance_of(couch, GRASS): return couch.call("rest_contains", seat, at) == true
	var ahead := -body.global_basis.orthonormalized().z * float(body.get("body_scale"))
	for along: float in [0.0, NOSE, -HIPS]:
		if couch.call("shift_contains", seat, at + ahead * along) != true: return false
	return true


## The first step on a couch or bed: its cushion's height kept, and a couch marked as the game marks a bed's shared support
## (pony_posture.gd support): her tilt is then the cushion's under her, not a slope between the couch's arms and the floor.
func _settle(couch: Node3D, under: Dictionary) -> void:
	_cushion_of = couch
	_cushion = (under.position as Vector3).y
	var solid := under.collider as Node
	if solid == null or MATTRESS.bed_of(solid) != null: return
	_marked = solid
	for mark: String in SUPPORT_MARKS: solid.set_meta(mark, true)


func _leave(seat: Variant) -> void:
	if _cushion_of == null: return
	if seat is Node3D and is_instance_valid(seat) and is_instance_valid(_cushion_of) and (seat as Node3D).has_meta("couch") and (seat as Node3D).get_meta("couch") == _cushion_of: return
	_cushion_of = null
	if is_instance_valid(_marked):
		for mark: String in SUPPORT_MARKS: _marked.remove_meta(mark)
	_marked = null


func _exit_tree() -> void:
	_leave(null)
	if is_instance_valid(rig): _keep_mark(false)
