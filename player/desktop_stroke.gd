extends RefCounted
## A held mouse controls one palm. Follow a patch of the moving coat while
## still. A drag spends the actual pointer motion against the visible skin.
## No offscreen cursor, controller emulation or search for a new recipient.
const COAT := preload("res://world/characters/hybrid_mare/coat_contact.gd")
const METRES_PER_PIXEL := .00135
const MAX_SWIPE := .24
const EDGE := .06
## A hand that runs into an edge, a strand of hair or a fold rests where it is and the drag it could not
## follow is dropped. Only a patch that stays out of sight this long lets go (player, 27 December: "kinda
## hard to pet on desktop, the hand slips off easily").
const GRACE := .7
## Coat this close in front of a hidden patch takes the hand over: a mane or a leg swung across it.
const REGRIP := .11
var _pending := Vector2.ZERO
var _patch: RefCounted
var _point := Vector3.INF
var _normal := Vector3.UP
var _facet: Dictionary = {}
var _lost := 0.
var ended_by := ""

func _stop(why: String) -> Dictionary:
	ended_by = why
	return {}

var travel := 0.0
var speed := 0.0
var slide := 0.0


func start(hit: Dictionary) -> bool:
	_point = hit.point
	_normal = hit.normal
	return _attach(hit)


func _attach(hit: Dictionary) -> bool:
	var touch: Node = hit.target.get("touch_body")
	if not is_instance_valid(touch): return false
	if not "mare" in touch: return true
	var next := COAT.new()
	if not next.bind(touch, hit): return false
	_patch = next
	_facet = hit.get("entry",{})
	return true


func drag(relative: Vector2) -> void:
	var d := relative * METRES_PER_PIXEL
	if not d.is_finite(): return
	# A quick flick strokes as far as a hand can follow. It does not throw the hand off her.
	_pending = (_pending + d.limit_length(MAX_SWIPE)).limit_length(MAX_SWIPE)


func sample(view: Camera3D, target: Node3D, limit: float, dt: float, approaching := false) -> Dictionary:
	slide = 0.
	var touch: Node = target.get("touch_body")
	if not is_instance_valid(touch) or not target.is_visible_in_tree() or target.is_held(): return _stop("lost ownership")
	var origin := view.global_position
	# A moving or breathing pony should move the resting hand without
	# registering a stroke. A missing skeleton immediately drops the hand.
	var base: Vector3 = _patch.point() if _patch != null else _point
	if not base.is_finite() or base.distance_to(_point) > .18: return _stop("moved")
	if origin.distance_to(base)>limit: return _stop("reach")
	var part := Vector2.ZERO if approaching else _pending.limit_length(clampf(dt*1.6, .012, .045))
	_pending -= part
	var offset := view.global_basis.x*part.x - view.global_basis.y*part.y
	# The next ray can graze a narrow strand or edge. Slide the requested
	# displacement along the coat, then try a partial step. Only advance by
	# the visible distance. No projection through a gap or towards another body.
	var current := _probe(touch,target,view,base,offset,limit)
	if current.is_empty() and not part.is_zero_approx() and _patch!=null:
		var tangent:=offset.slide(_normal)
		current=_probe(touch,target,view,base,tangent,limit)
		if current.is_empty():current=_probe(touch,target,view,base,tangent*.38,limit)
		if current.is_empty():
			current=_probe(touch,target,view,base,Vector3.ZERO,limit)
			if not current.is_empty() and (current.point as Vector3).distance_to(base)>.014:
				return _rest(touch,target,base,limit,dt,"edge",origin)
			part=Vector2.ZERO
	if current.is_empty() and _patch!=null and not _facet.is_empty():
		# A line ending at the exact silhouette can miss the same convex
		# patch on the next skeleton update. Verify that patch just inside
		# its rim. A different patch, hidden point or missing rig lets go.
		var centre: Vector3 = _facet.world.origin
		var inset := base.move_toward(centre, .006)
		var check := _probe(touch,target,view,base,inset-base,limit)
		if is_same(check.get("entry"),_facet) and (check.point as Vector3).distance_to(base)<.014:
			current=check
			part=Vector2.ZERO
	if current.is_empty():return _rest(touch,target,base,limit,dt,"missed",origin)
	var at: Vector3 = current.point
	var n: Vector3 = current.normal
	if _patch == null and not preload("res://player/carry_support.gd").clear(target, origin, at): return {}
	if not part.is_zero_approx():
		slide = minf(part.length(), at.distance_to(base))
		travel += slide
		if not _attach(current): return _rest(touch,target,base,limit,dt,"patch",origin)
	elif _patch != null and at.distance_to(base) < .014:
		# The hull can settle a few millimetres between skeleton ticks.
		# Keep the original attachment instead of walking it along a seam.
		at = base
		current.region = _patch.region
	speed = lerpf(speed, slide/maxf(.001,dt), 1.-exp(-dt*12.))
	_normal = _normal.slerp(n.normalized(), 1.-exp(-dt*22.)).normalized()
	_point = at
	_lost = 0.
	current.point = at
	current.normal = _normal
	current.kind = "pet"
	return current


## The hand stays on its patch while the next one cannot be found.
func _rest(touch: Node, target: Node3D, base: Vector3, limit: float, dt: float, why: String, origin: Vector3) -> Dictionary:
	_pending = Vector2.ZERO
	_lost += dt
	speed = lerpf(speed, 0., 1.-exp(-dt*12.))
	if _patch == null: return _stop(why)
	var ray := (base-origin).normalized()
	var front: Dictionary = touch.desktop_offer(origin,origin+ray*(limit+EDGE))
	if front.get("target") == target:
		var at: Vector3 = front.point
		if at.is_finite() and origin.distance_to(at) <= limit and at.distance_to(base) < REGRIP and _attach(front):
			# Hers and in sight, just not the same patch any more.
			_point = at; _lost = 0.
			_normal = _normal.slerp((front.normal as Vector3).normalized(), 1.-exp(-dt*22.)).normalized()
			front.normal = _normal; front.kind = "pet"
			return front
	if _lost > GRACE: return _stop(why)
	_point = base
	return {"target": target, "point": base, "normal": _normal, "region": _patch.region, "kind": "pet"}


func _probe(touch: Node, target: Node3D, view: Camera3D, base: Vector3, offset: Vector3, limit: float) -> Dictionary:
	var origin := view.global_position
	var ray := (base+offset-origin).normalized()
	if ray.dot(-view.global_basis.z)<.76:return {}
	# Stop judging reach by where the ray segment happens to finish.
	# Measure the nearest actual intersection, including very shallow hits.
	var hit: Dictionary = touch.desktop_offer(origin,origin+ray*(limit+EDGE))
	if hit.is_empty() or hit.get("target")!=target:return {}
	var at: Vector3=hit.point
	var n: Vector3=hit.normal
	if not at.is_finite() or not n.is_finite() or n.length_squared()<.01:return {}
	if origin.distance_to(at)>limit or at.distance_to(base)>EDGE+offset.length():return {}
	if n.dot(_normal)<-.36:
		# Touching facets at a ridge can have opposite normals. If the
		# original resting point is still in sight, stay on the existing
		# facet without counting movement or following the new normal.
		if _patch==null or not offset.is_zero_approx() or at.distance_to(base)>=.014:return {}
		var previous:Vector3=_patch.outward()
		if not previous.is_finite() or previous.length_squared()<.01:return {}
		hit.normal=previous
	return hit


## Open, tangent palm. Derive the fingers from view and surface. Looking
## straight down uses camera up as the only stable in-plane direction.
static func palm(point: Vector3, normal: Vector3, view: Basis, side: String, scale: float) -> Transform3D:
	var n := normal.normalized()
	var back := (view.z - view.y*.65).slide(n)
	if back.length_squared() < .005: back = -view.y.slide(n)
	if back.length_squared() < .005: back = view.x.slide(n)
	back = (back.normalized() - n*.14).normalized()
	var across := n.slide(back).normalized() * (1. if side == "right" else -1.)
	var basis := Basis(across,back.cross(across),back)
	return Transform3D(basis,point+(n*.022-back*.017-basis.y*.007)*scale)
