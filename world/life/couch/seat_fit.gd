extends RefCounted
## Which fitted shapes (world/characters/locomotion/seat_shape.gd) a real seat allows, and where her
## root goes for them. The furniture is measured with rays from the seat's own marker: the front
## lip, the back edge, the drop in front and a table top. Every number below comes from the fitted
## skin at size 1 (metres, seat top 0, root 0, forward -z). A shape that does not fit is refused
## with its reason before she climbs; nothing is stretched to reach.
const SHAPE := preload("res://world/characters/locomotion/seat_shape.gd")
## Seat depth under the shape's own contact, from the lip back.
const DEPTH := {"perch": .445, "side_l": .437, "side_r": .437, "edge": .30, "table39": .33, "table31": .33}
## Table top over the seat, and how far its edge lies ahead of her root.
const TABLES := {"table39": Vector2(.392, .24), "table31": Vector2(.31, .34)}
const TABLE_HEIGHT := .012
const TABLE_EDGE := .025
## Forelegs hanging over the lip reach this far down.
const HANG := .235
## She lands in the gathered crouch halfway through the entry and leaves from it: every hoof is on
## the seat there and none drags through its lip, while a pony standing up needs .69 m of seat.
const GATHERED := .48
## The room the settled body takes: [x from, x to, y from, y to, z from, z to]. The perch leaves the
## two fitted tables free, so she can go on to rest her chin from it.
const ROOM := {
	"perch": [[-.31, .33, .06, .18, -.33, .265], [-.24, .28, .18, .335, -.295, .265], [-.12, .12, .36, .92, -.19, .17]],
	"side_r": [[-.41, .23, .06, .15, -.38, .275], [-.33, .22, .15, .35, -.375, .27], [-.12, .18, .36, .92, -.19, .17]],
	"side_l": [[-.24, .41, .06, .15, -.38, .27], [-.23, .31, .15, .35, -.37, .265], [-.18, .12, .36, .92, -.19, .17]],
	"edge": [[-.32, .35, -.20, -.02, -.555, -.32], [-.32, .35, .06, .15, -.555, .065], [-.13, .15, .15, .35, -.37, .06], [-.12, .12, .36, .92, -.31, .10]],
	"table39": [[-.14, .13, .06, .33, -.22, .13]],
	"table31": [[-.15, .15, .06, .18, -.22, .145]],
}


static func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))


## How far the level seat runs from its marker along `way` (to 2 mm).
static func _extent(space: PhysicsDirectSpaceState3D, at: Vector3, way: Vector3) -> float:
	var good := 0.0
	var bad := -1.0
	for i in range(1, 61):
		var d := i * .02
		if _top(space, at + way * d, at.y): good = d
		else:
			bad = d
			break
	if bad < 0.0: return good
	while bad - good > .002:
		var middle := (good + bad) * .5
		if _top(space, at + way * middle, at.y): good = middle
		else: bad = middle
	return good


static func _top(space: PhysicsDirectSpaceState3D, at: Vector3, height: float) -> bool:
	var hit := _ray(space, at + Vector3.UP * .05, at + Vector3.DOWN * .05)
	return not hit.is_empty() and absf(hit.position.y - height) < .02


static func measure(seat: Node3D) -> Dictionary:
	if seat.has_meta(&"seat_fit"): return seat.get_meta(&"seat_fit")
	var space := seat.get_world_3d().direct_space_state
	var at := seat.global_position
	var forward := -seat.global_basis.orthonormalized().z
	var out := {"front": 0.0, "back": 0.0, "drop": 0.0, "top": at.y}
	var middle := _ray(space, at + Vector3.UP * .08, at + Vector3.DOWN * .08)
	if seat.get_meta("floor_sit", false) or middle.is_empty(): return out
	at.y = middle.position.y
	out.top = at.y - seat.global_position.y
	out.front = _extent(space, at, forward)
	out.back = _extent(space, at, -forward)
	if out.front + out.back <= 0.0: return out   # not in the world yet: measured again next time
	var lip: Vector3 = at + forward * float(out.front)
	var low := _ray(space, lip + forward * .12 + Vector3.DOWN * .02, lip + forward * .12 + Vector3.DOWN * 2.0)
	out.drop = at.y - low.position.y if not low.is_empty() else 2.0
	var step := .01
	for i in 60:
		var d := i * step
		var hit := _ray(space, at + forward * d + Vector3.UP * .62, at + forward * d + Vector3.UP * .16)
		if hit.is_empty(): continue
		var near := d - step
		var far := d
		while far - near > .002:
			var half := (near + far) * .5
			if _ray(space, at + forward * half + Vector3.UP * .62, at + forward * half + Vector3.UP * .16).is_empty(): near = half
			else: far = half
		out.table = hit.position.y - at.y
		out.edge = far
		break
	seat.set_meta(&"seat_fit", out)
	return out


## The fitted table shape for the table in front of this seat, or "".
static func at_table(fit: Dictionary, scale: float) -> String:
	if not fit.has("table"): return ""
	for shape: String in TABLES:
		var root: float = float(fit.edge) - TABLES[shape].y * scale
		if absf(float(fit.table) / scale - TABLES[shape].x) <= TABLE_HEIGHT and absf(fit.front - root - SHAPE.LIP * scale) <= TABLE_EDGE * scale \
				and fit.back + root >= .08 * scale: return shape
	return ""


## Her root on this seat, the same for every shape so that she can change between them in place: the
## front lip decides it, or the table's edge where her chin can rest on one.
static func rest(seat: Node3D, actor: Node3D) -> Transform3D:
	var fit := measure(seat)
	var scale := float(actor.get("body_scale"))
	var basis := seat.global_basis.orthonormalized()
	var ahead: float = fit.front - SHAPE.LIP * scale
	var table := at_table(fit, scale)
	if table != "": ahead = float(fit.edge) - TABLES[table].y * scale
	return Transform3D(basis, seat.global_position - basis.z * ahead + Vector3.UP * (float(fit.top) + .001))


## "" when she can sit this way here, else why not, in words.
static func refusal(seat: Node3D, actor: Node3D, shape: String) -> String:
	if not DEPTH.has(shape): return "That is not a way to sit"
	if not SHAPE.rig_fits(actor): return "Her build only knows the plain sit"
	if seat.get_meta("floor_sit", false): return "That place is on the floor"
	var fit := measure(seat)
	var scale := float(actor.get("body_scale"))
	var depth: float = fit.front + fit.back
	if depth <= 0.0: return "There is no level seat there"
	if depth < float(DEPTH[shape]) * scale: return "The seat is too shallow for that"
	var table := at_table(fit, scale)
	if TABLES.has(shape):
		if not fit.has("table"): return "There is no table in front of that seat"
		if table != shape: return "That table is the wrong height or too far away for her chin"
	elif fit.has("table") and float(fit.edge) < fit.front + .30 * scale and not (shape == "perch" and table != ""): return "The table is in the way"
	if shape == "edge" and float(fit.drop) < HANG * scale: return "The seat is too low for her forelegs to hang"
	var at := rest(seat, actor)
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	query.shape = box
	query.collision_mask = 3
	query.exclude = [actor.get_rid()] if actor is CollisionObject3D else []
	for row: Array in ROOM[shape]:
		box.size = Vector3(row[1] - row[0], row[3] - row[2], row[5] - row[4]) * scale
		query.transform = at * Transform3D(Basis.IDENTITY, Vector3(row[0] + row[1], row[2] + row[3], row[4] + row[5]) * .5 * scale)
		if not seat.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(): return "Something is in the way there"
	return ""


## The shapes that fit, in the order of seat_shape.gd SHAPES.
static func shapes(seat: Node3D, actor: Node3D) -> Array[String]:
	var out: Array[String] = []
	for shape: String in SHAPE.SHAPES:
		if refusal(seat, actor, shape).is_empty(): out.append(shape)
	return out


## Her own pick for an ordinary sit: chin on the table is left to those who ask for it, and she does
## not copy whoever sits right beside her when she has a choice.
static func pick(seat: Node3D, actor: Node3D, seats: Array[Node3D]) -> String:
	var open := shapes(seat, actor)
	for shape: String in TABLES: open.erase(shape)
	if open.size() > 1:
		for other: Node3D in seats:
			if not is_instance_valid(other) or other == seat or not other.has_meta("occupant") or other.global_position.distance_to(seat.global_position) > 1.3: continue
			var beside: Variant = other.get_meta("occupant")
			if is_instance_valid(beside) and beside.get("posture") != null and beside.posture.get("seat") != null and open.size() > 1:
				open.erase(str(beside.posture.seat.shape))
	return open.pick_random() if not open.is_empty() else ""


## What a pony or player calls a way of sitting -> the wish below; "" for anything else.
static func word(said: String) -> String:
	var text := said.strip_edges().to_lower().replace("_", " ").replace("-", " ")
	for row: Array in [["table", ["table", "chin"]], ["edge", ["edge", "over the front", "dangl", "hang"]], ["side", ["side", "hip", "casual"]], ["perch", ["perch", "upright", "straight", "properly", "normal"]]]:
		for key: String in row[1]:
			if text.contains(key): return row[0]
	return ""


## Where she stands before a seat pushed up to a table: behind it, or beside it, never under the
## table top she will face. INF when the seat is not at a table.
static func behind(seat: Node3D, scale: float) -> Vector3:
	var fit := measure(seat)
	if not fit.has("table") or float(fit.edge) > float(fit.front) + .3: return Vector3.INF
	var space := seat.get_world_3d().direct_space_state
	var basis := seat.global_basis.orthonormalized()
	var head := seat.global_position + Vector3.UP * .25
	for way: Vector3 in [basis.z * (float(fit.back) + .55 * scale), basis.x * .85 * scale + basis.z * .1, -basis.x * .85 * scale + basis.z * .1]:
		if not _ray(space, head, head + way + way.normalized() * .2).is_empty(): continue
		var ground := _ray(space, head + way, head + way + Vector3.DOWN * 3.0)
		# Streamed ground is not there yet for a seat far from the player: the usual seat height below.
		if ground.is_empty(): return head + way + Vector3.DOWN * .7
		if seat.global_position.y - ground.position.y > .12: return ground.position
	return Vector3.INF


## The wish in plain words: "side" becomes the free side, "table" the table that is there.
static func resolve(seat: Node3D, actor: Node3D, wish: String) -> Dictionary:
	var names: Array = {"side": ["side_r", "side_l"], "table": ["table39", "table31"]}.get(wish, [wish])
	var why := ""
	for shape: String in names:
		var no := refusal(seat, actor, shape)
		if no.is_empty(): return {"shape": shape, "why": ""}
		if why.is_empty(): why = no
	return {"shape": "", "why": why}
