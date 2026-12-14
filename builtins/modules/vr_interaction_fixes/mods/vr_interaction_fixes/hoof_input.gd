extends "res://player/pony_hoof_grabber.gd"

# The native hoof solver accepts a contact strictly inside this radius. At
# the shoulder both a chest grip and a foreleg can be in reach of one fist.
const HOOF_REACH := 0.09

func pressed(side: String) -> bool:
	if not super(side): return false
	# Let the native solver update or release a hoof it already owns.
	if held.has(side) or owner_node._holding[side]: return true
	var chest: Dictionary = owner_node._pick(side)
	# Any eligible hoof is closer than a chest outside the hoof contact radius.
	if chest.is_empty() or chest.distance >= HOOF_REACH: return true
	return nearer_hoof(side, chest.distance) != null

func nearer_hoof(side: String, chest_distance: float) -> Node3D:
	var distance := minf(chest_distance, HOOF_REACH)
	if distance <= 0.0: return null
	var hand: Node3D = owner_node._hands[side]
	var nearest: Node3D
	for actor: Node3D in owner_node.ponies:
		if not is_instance_valid(actor) or owner_node.is_carrying(actor) or actor.get_meta("cuddle_active", false): continue
		var hoof: Variant = actor.get("hoof_hold")
		if hoof == null: continue
		# Use the native hoof solver's broad phase before it poses the legs.
		var size: Variant = actor.get("body_scale")
		var span := FAR * maxf(1.0, float(size) if size != null else 1.0)
		if hand.global_position.distance_squared_to(actor.global_position) > span * span: continue
		var hit: Dictionary = hoof.candidate(hand.global_position, distance)
		if not hit.is_empty():
			distance = hit.distance
			nearest = actor
	# begin() only takes the winning hoof while the pony is standing on the ground.
	if nearest != null:
		if nearest.has_method("grounded") and not nearest.grounded(): return null
		var posture: Variant = nearest.get("posture")
		if posture != null and posture.active(): return null
	return nearest
