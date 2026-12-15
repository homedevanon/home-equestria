extends RefCounted
## For a character standing on the pre-Canter surface when the world was
## saved, prove the former floor from the matching generated region on disk.
## The live stamp never changes that file. Read it only for a buried save.
const GROUND := preload("res://world/cantertown/ground.gd")
static var inputs := {}
static var verified := {}
static var lookup_cache := {}

static func _release() -> void:
	lookup_cache.clear()

static func heights(at: Vector3, half: bool) -> Vector3:
	var p := Vector2(at.x,at.z)
	var cell := Vector2i((p/1024.).floor())
	if not GROUND.EXTENT.has_point(cell): return Vector3.INF
	var world := WorldTerrain.instance
	if not is_instance_valid(world) or not world.has_node("Cantertown"): return Vector3.INF
	var h := world.height_at(at)
	if not is_finite(h) or at.y>=h-.30: return Vector3.INF
	var name := "%d_%d" % [cell.x,cell.y]
	var key := ("data_half_" if half else "data_")+name+".f32"
	if inputs.is_empty():
		inputs = JSON.parse_string(FileAccess.get_file_as_string(GROUND.DIR+"survey.json"))
	if not inputs.has(key): return Vector3.INF
	var path: String = inputs[key][0]
	if not verified.has(key):
		verified[key] = FileAccess.get_sha256(path)==inputs[key][1]
	if not verified[key]: return Vector3.INF
	var location := p-Vector2(cell*1024)
	var local := location/(2. if half else 1.)
	var corner := Vector2i(local.floor())
	var size := 512 if half else 1024
	if corner.x>=size-1 or corner.y>=size-1: return Vector3.INF
	# Slopes can invoke several probes in one restoration. Keep only this
	# frame's input tiles so a steep bank cannot cause repeated disk reads.
	if lookup_cache.is_empty(): world.get_tree().process_frame.connect(_release,CONNECT_ONE_SHOT)
	if not lookup_cache.has(key):
		lookup_cache[key] = _read(path,name,half)
	var pair: Array = lookup_cache[key]
	if pair.is_empty(): return Vector3.INF
	var old_map: Image = pair[0]
	var stamp: Image = pair[1]
	var mask: Image = stamp.get_meta("mask")
	for offset in [Vector2i.ZERO,Vector2i.DOWN,Vector2i.RIGHT,Vector2i.ONE]:
		if mask.get_pixelv(corner+offset).a==0.: return Vector3.INF
	var old := _triangle(old_map,corner,local)
	var now := _triangle(stamp,corner,local)
	var query := stamp.get_pixelv(corner).r if (local-local.round()).length_squared()*(4. if half else 1.)<.0001 else _bilinear(stamp,corner,local)
	return Vector3(old,query,now)

static func _read(path: String, name: String, half: bool) -> Array:
	# The region cache can already refer to the stamped map.
	var before: Object = ResourceLoader.load(path,"",ResourceLoader.CACHE_MODE_IGNORE)
	var stamp: Image = ResourceLoader.load(GROUND.DIR+name+".res","",ResourceLoader.CACHE_MODE_IGNORE)
	if before==null or not stamp: return []
	var mask: Image = stamp.get_meta("mask")
	if half:
		stamp.resize(512,512,Image.INTERPOLATE_BILINEAR)
		mask.resize(512,512,Image.INTERPOLATE_BILINEAR)
	return [before.get_height_map(),stamp]

static func _triangle(map: Image, corner: Vector2i, pos: Vector2) -> float:
	# Terrain3D's physical diagonal runs from the top left to bottom right.
	var t := pos-Vector2(corner)
	var a := map.get_pixelv(corner).r
	var b := map.get_pixelv(corner+Vector2i.ONE).r
	if t.x>t.y:
		var right := map.get_pixelv(corner+Vector2i.RIGHT).r
		return a+(right-a)*t.x+(b-right)*t.y
	var down := map.get_pixelv(corner+Vector2i.DOWN).r
	return a+(b-down)*t.x+(down-a)*t.y

static func _bilinear(map: Image, corner: Vector2i, pos: Vector2) -> float:
	var t := pos-Vector2(corner)
	var top := lerpf(map.get_pixelv(corner).r,map.get_pixelv(corner+Vector2i.RIGHT).r,t.x)
	var bottom := lerpf(map.get_pixelv(corner+Vector2i.DOWN).r,map.get_pixelv(corner+Vector2i.ONE).r,t.x)
	return lerpf(top,bottom,t.y)

## Sample the archived first street grade only for feet inside that footprint.
## A valid point needs both the old surface and a dry, higher walk collider
## at the same XZ. Another layer of rock or water is never a destination.
static func raised_street(at: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array[RID]) -> Dictionary:
	if not at.is_finite() or absf(at.y-GROUND.ORIGIN.y)>14. or at.distance_squared_to(GROUND.ORIGIN)>450.*450.: return {}
	var site := WorldTerrain.instance.get_node_or_null("Cantertown/SunCourt") as Node3D
	if not site or not site.has_node("Supports"): return {}
	var local := site.to_local(at)
	var former: Image = load(GROUND.DIR+"former_streets.res")
	if not former: return {}
	var corner: Vector2i = former.get_meta("corner")
	var spacing: float = former.get_meta("spacing")
	var pixel := Vector2i(((Vector2(local.x,local.z)-Vector2(corner))/spacing).round())
	if not Rect2i(Vector2i.ZERO,former.get_size()).has_point(pixel): return {}
	# Half-metre grid. Allow for the previous crossfall between samples.
	var old := former.get_pixelv(pixel).r
	if absf(local.y-old)>.20: return {}
	var ray := PhysicsRayQueryParameters3D.create(at+Vector3.UP*5.6, at+Vector3.UP*.15, 1, exclude)
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or hit.collider.get_meta("canter_kind","")!="walk": return {}
	if hit.collider.get_parent()!=site.get_node("Supports") or hit.normal.y<.8: return {}
	return hit
