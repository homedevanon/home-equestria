extends Marker3D
## One actor-bound, nonpersistent approach target. Only the game constructs
## this marker from a resolved observation. The movement executor retains
## navigator ownership, turn rejection, interruption and cancellation.
const BODY := preload("res://world/buildings/house_interior.gd")
var _subject: WeakRef
var _destination: WeakRef
var _frame: WeakRef
var _local := Vector3.INF
var _touchdown := Vector3.INF
var _place := ""
var _anchor := Vector3.INF
var _original := Vector3.INF
var _landing := Vector3.INF
var _key := ""
var _via := ""
var _serial := -1
var reason := ""


func bind(pony: Node3D, info: Dictionary, order: String, via: String) -> bool:
	if info.get("kind") != "place" or not is_instance_valid(info.get("node")): return false
	if via not in ["", "direct", "sonic_rainboom"]: return false
	_original = info.data.get("front", Vector3.INF)
	if not _original.is_finite(): return false
	if info.data.get("marked",false) and info.data.has("frame"):
		_frame = info.data.frame
		_local = info.data.local
		var deck: Node3D = _frame.get_ref()
		if not is_instance_valid(deck) or not deck.is_inside_tree() or not _local.is_finite(): return false
		_original = deck.to_global(_local)
	_place = info.data.get("place", "")
	_subject = weakref(pony)
	_destination = weakref(info.node)
	if not _place.is_empty() and info.node is Node3D:
		_anchor = info.node.global_position
	_via = via
	_key = order
	global_position = _original
	return true


func valid_target(pony: Node3D, key: String) -> bool:
	if key != _key or _subject == null or _subject.get_ref() != pony: return false
	if _frame != null:
		var deck: Node3D = _frame.get_ref()
		if not is_instance_valid(deck) or deck.is_queued_for_deletion() or not deck.is_inside_tree(): return false
	var target: Node = _destination.get_ref()
	if not is_instance_valid(target) or not target.is_inside_tree() or target.is_queued_for_deletion(): return false
	return not _anchor.is_finite() or _anchor.is_equal_approx(target.global_position)


func _landing_for(pony: Node3D, nav: Node) -> Vector3:
	var center := _original
	if _frame != null: center = _frame.get_ref().to_global(_local)
	if not _place.is_empty():
		var current: Vector3 = nav.command_location(_place)
		if not current.is_finite() or current.distance_to(_original) > .35: return Vector3.INF
		center = nav._flight_landing(current)
	var flight: RefCounted = pony.flight
	# Check the complete descent first. A clear patch under an awning
	# can have several metres of headroom and still be unreachable.
	# Keep a return mark within a single footprint of the original.
	var marked := _place.is_empty()
	var rings := [0.,.48] if marked else [0.,1.15,2.3,3.45]
	var height := 44. if _via == "sonic_rainboom" else 22.
	for radius: float in rings:
		for i in (1 if radius == 0. else 8):
			var at := center + Vector3.FORWARD.rotated(Vector3.UP,TAU*i/8.)*radius
			var safe: Vector3 = flight.landing_surface(at)
			if not safe.is_finite() or BODY.at(pony.get_tree(),safe) != null: continue
			if marked and safe.distance_to(center) > .6: continue
			if not flight.clear_segment(safe,safe+Vector3.UP*height): continue
			if radius > 0.:
				# The address can touch a door, step or wall. Check the
				# approach from outside up to one body radius away. Do
				# not claim a neighbour's yard on the far side of a wall.
				var near := center.move_toward(safe,minf(radius,.8*pony.body_scale))
				if not flight.clear_segment(safe,near): continue
				var lift: Vector3 = Vector3.UP*.8*pony.body_scale
				var q := PhysicsRayQueryParameters3D.create(safe+lift,center+lift,pony.floor_mask,flight._own_rids())
				if not pony.get_world_3d().direct_space_state.intersect_ray(q).is_empty():continue
			return safe
	return Vector3.INF


func _refuse(cause: String) -> String:
	reason = cause
	return "failed"


func step(pony: Node3D, nav: Node, key: String) -> String:
	if not valid_target(pony,key): return _refuse("target_changed")
	if not pony.has_method("request_flight") or not pony.identity.has_wings() or not pony.identity.can_fly:
		return _refuse("no_flight")
	if _via == "sonic_rainboom" and str(pony.identity.id) != "blue_fast": return _refuse("unavailable")
	if _serial < 0:
		if pony._indoors(pony.global_position): return _refuse("takeoff_indoors")
		if pony.flight != null and pony.flight.active(): return _refuse("already_flying")
		var pose: Dictionary = pony.posture_status()
		if pose.kind != "stand" or not pose.settled:
			pony.request_posture("stand")
			return "running"
		pony._ensure_flight()
		if not pony.flight.rider_rids.is_empty(): return _refuse("carrying_a_passenger")
		_landing = _landing_for(pony, nav)
		if not _landing.is_finite(): return _refuse("no_safe_landing")
		if _frame != null: _touchdown = _frame.get_ref().to_local(_landing)
		var requested: bool
		if _via == "sonic_rainboom":
			requested = pony.flight.request_burst_to(_landing)
		else:
			# A baked shortcut can be stale after town changes. Prefer a
			# swept corridor above the live roofs for a long outdoor flight.
			requested = pony.flight.request(_landing, 0., true, 18., false)
			if not requested: requested = pony.request_flight(_landing, 0., true)
		if not requested: return _refuse("no_clear_flight_path")
		pony.flight.loops = 0
		_serial = pony.flight.trip
		return "running"
	if pony.flight == null or pony.flight.trip != _serial: return _refuse("flight_interrupted")
	if pony.flight.active():
		# Allow gradual deck motion while descending. A discontinuous
		# relocation or loss of support aborts this leg. The flight
		# controller still sweeps every centimetre of the approach.
		if _frame != null and pony.flight.state=="landing" and not pony.flight._returning:
			var deck: Node3D = _frame.get_ref()
			var point := deck.to_global(_touchdown)
			if not point.is_finite() or point.distance_to(_landing) > 4.: return _refuse("target_changed")
			if point.distance_squared_to(_landing) > .0004:
				var support: Vector3 = pony.flight.landing_surface(point)
				if not support.is_finite() or support.distance_to(point) > .20: return _refuse("target_changed")
				_landing = support
				pony.flight.destination = support
		return "running"
	if _frame != null and pony.global_position.distance_to(_frame.get_ref().to_global(_touchdown)) > .75: return _refuse("did_not_arrive")
	if pony.flight.landed_trip != _serial or pony.global_position.distance_to(_landing) > .75: return _refuse("did_not_arrive")
	if _via == "sonic_rainboom" and not pony.flight._boomed: return _refuse("sound_barrier_not_reached")
	return "completed"


func release(pony: Node3D) -> void:
	if _serial >= 0 and is_instance_valid(pony) and pony.flight != null and pony.flight.trip == _serial and pony.flight.active():
		pony.flight.land()
