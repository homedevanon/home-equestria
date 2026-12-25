class_name WorldLayout
extends RefCounted
## The 15 km world frame (world/world_layout.json, WORLD.md): regions (native zones and
## generated-only canon places), links (roads, rails, rivers) and the canon-map transform.
## Loaded once per process; `tools/world_layout.py` validates and derives zones.json from it.

const PATH := "res://world/world_layout.json"
static var _cached: Dictionary = {}


static func data() -> Dictionary:
	if _cached.is_empty():
		var text := FileAccess.get_file_as_string(PATH)
		var parsed = JSON.parse_string(text)
		_cached = parsed if parsed is Dictionary else {}
	return _cached


static func regions() -> Array:
	return data().get("regions", [])


static func links() -> Array:
	return data().get("links", [])


static func region(id: String) -> Dictionary:
	for r in regions():
		if r.get("id") == id:
			return r
	return {}


## Region of the native zone `zone_id` (e.g. "horseville"), or empty.
static func region_of_zone(zone_id: String) -> Dictionary:
	for r in regions():
		if r.get("zone") == zone_id:
			return r
	return {}


## Where the player and roster stand in a region (`spawn` [x, z]); the region centre when
## the layout has none. Horseville's is the plaza spot the roster ring is built around.
static func spawn(id: String) -> Vector2:
	var r := region(id)
	if r.has("spawn") and (r.spawn as Array).size() >= 2:
		return Vector2(float(r.spawn[0]), float(r.spawn[1]))
	var c := center(id)
	return Vector2(c.x, c.z)


## An authored approach can stand on paving over a ravine. Its height is
## available before the destination terrain streams into a small window.
static func raised_arrival(id: String) -> Vector3:
	var r := region(id)
	if not r.has("spawn_height"): return Vector3.INF
	var p := spawn(id)
	return Vector3(p.x,float(r.spawn_height),p.y)


static func center(id: String) -> Vector3:
	var r := region(id)
	if r.is_empty():
		return Vector3.INF
	var c: Array = r.center
	return Vector3(float(c[0]), float(c[1]), float(c[2]))


## World XZ box (xmin, zmin, xmax, zmax) of a region: the zone footprint moved to its centre,
## or a square of `radius` for generated regions.
static func footprint(r: Dictionary) -> Rect2:
	var c: Array = r.center
	var cx := float(c[0])
	var cz := float(c[2])
	if r.has("footprint"):
		var fp: Array = r.footprint
		var lx := (float(fp[0]) + float(fp[2])) * 0.5
		var lz := (float(fp[1]) + float(fp[3])) * 0.5
		return Rect2(cx + float(fp[0]) - lx, cz + float(fp[1]) - lz, float(fp[2]) - float(fp[0]), float(fp[3]) - float(fp[1]))
	var radius := float(r.get("radius", 400.0))
	return Rect2(cx - radius, cz - radius, radius * 2.0, radius * 2.0)


## The streets of the sky city lie from its landing up to 280 m above it.
const ALOFT_MIDDLE := 120.0
const ALOFT_REACH := 190.0

## Nearest region to a world position (by distance to the footprint edge, 0 when inside).
static func nearest(pos: Vector3, kinds: Array = []) -> Dictionary:
	var best := {}
	var best_d := INF
	for r in regions():
		if not kinds.is_empty() and not (r.get("kind") in kinds):
			continue
		# A city that can be landed on lies over other land. Its height decides which of the two this is.
		if r.get("flight_only", false) and r.has("spawn_height"):
			if absf(pos.y - float(r.spawn_height) - ALOFT_MIDDLE) > ALOFT_REACH: continue
			if distance_to(r, pos) == .0: return r
		var d := distance_to(r, pos)
		# Ground with a surveyed spawn height can overlap a larger
		# landscape in plan view. Use altitude to break that tie. Sites
		# without surveyed ground retain their existing ordering.
		var raised:bool=d==.0 and best_d==.0 and r.has("spawn_height") and not r.get("flight_only",false)
		if raised:
			var floor_y:=float(r.spawn_height)
			var other_y:=float(best.get("spawn_height",best.center[1]))
			raised=absf(pos.y-floor_y)<absf(pos.y-other_y)
		if d < best_d or raised:
			best_d = d
			best = r
	return best


static func distance_to(r: Dictionary, pos: Vector3) -> float:
	var f := footprint(r)
	var dx := maxf(0.0, maxf(f.position.x - pos.x, pos.x - f.end.x))
	var dz := maxf(0.0, maxf(f.position.y - pos.z, pos.z - f.end.y))
	return Vector2(dx, dz).length()


static func sea_level() -> float:
	return float(data().get("sea_level", -80.0))


static func canon_to_world(px: Vector2) -> Vector2:
	var c: Dictionary = data().canon
	var m := float(c.m_per_px)
	return Vector2((px.x - float(c.horseville_px[0])) * m + float(c.horseville_world[0]),
		(px.y - float(c.horseville_px[1])) * m + float(c.horseville_world[1]))


static func world_to_canon(xz: Vector2) -> Vector2:
	var c: Dictionary = data().canon
	var m := float(c.m_per_px)
	return Vector2((xz.x - float(c.horseville_world[0])) / m + float(c.horseville_px[0]),
		(xz.y - float(c.horseville_world[1])) / m + float(c.horseville_px[1]))

const SHORE_M := 150.0

## The name to show for a spot. Broad ranges lie over the towns inside them (Vanhoover
## read "Unicorn Range"), so among the regions around the spot the one whose middle is
## nearest for its size names it. A bay's surveyed shore lies outside the bay's own circle
## and carries its name. Region ownership still uses nearest().
static func place_name(pos: Vector3) -> String:
	var owner := nearest(pos)
	if owner.has("spawn_height"): return str(owner.get("name", "Equestria"))
	var best := INF
	for r: Dictionary in regions():
		if r.has("spawn_height") or bool(r.get("flight_only", false)): continue
		if r.has("spawn") and spawn(str(r.id)).distance_to(Vector2(pos.x, pos.z)) < SHORE_M: return str(r.get("name", "Equestria"))
		if distance_to(r, pos) > 0.0: continue
		var middle := footprint(r).get_center()
		var reach := middle.distance_to(Vector2(pos.x, pos.z)) / maxf(float(r.get("radius", 400.0)), 1.0)
		if reach < best:
			best = reach
			owner = r
	return str(owner.get("name", "Equestria"))
