extends RefCounted
## Fitted seat shapes on top of the plain sit: perch, side_l, side_r, edge (forelegs over the seat's
## lip), table39 and table31 (chin and folded forelegs on a round cafe table, on a picnic table).
## Each has its own way down from standing, and any of them can change into another without her
## getting up: a change plays through the perch, forward or backward, and can be broken off.
## The clips were fitted on the mare's weighted skin with the seat top at y 0 and the seat's front
## lip LIP ahead of her root, inside the sit envelope, the standing limits and hind_leg_limits.gd at
## once (tools/sleep_poses/author_seats.gd). No bone is lengthened. world/life/couch/seat_fit.gd
## measures the furniture and decides which shapes a seat allows; pony_posture.gd plays them.
const LIBRARY := preload("res://world/characters/hybrid_mare/seat_poses.res")
const HUB := "perch"
const SHAPES: Array[String] = ["perch", "side_l", "side_r", "edge", "table39", "table31"]
const LIP := .30
## A stallion's fuller barrel and rump press this much deeper than the mare the clips were fitted on.
const STALLION_LIFT := .0055
## Getting up and undoing a change run a little faster than settling down.
const RISE_RATE := 1.35
## Seconds between the plain sit and the perch, which share one support (no clip of its own).
const PLAIN_SECONDS := .95
const JOIN_SECONDS := .18

var shape := ""              # "" = the plain sit
var look := 1.0              # how much of her looking about her neck and head follow
var join_seconds := JOIN_SECONDS
var _owner: WeakRef          # her pony_posture.gd, which owns this
var _posture: RefCounted:
	get: return _owner.get_ref() if _owner != null else null
var _legs: Array[Dictionary] = []
var _bones := {}             # clip -> [[bone, rotation track]...], hips track last
var _fits := -1


func bind(posture: RefCounted) -> void:
	_owner = weakref(posture)


func fits() -> bool:
	if _fits < 0: _fits = int(rig_fits(_posture.pony))
	return _fits == 1


## The shapes were fitted to one body skeleton (every mare, stallion and filly shares it; the
## princesses do not). Another rig keeps the plain sit.
static func rig_fits(pony: Object) -> bool:
	if pony == null or not pony.get("skeleton") is Skeleton3D or not pony.has_method("request_posture"): return false
	if pony.has_meta(&"seat_rig"): return bool(pony.get_meta(&"seat_rig"))
	var baked: AnimationLibrary = pony.get("_baked")
	var key := str(baked.get_meta(&"layout_key", "")) if baked != null else ""
	if key.is_empty(): key = load("res://world/characters/locomotion/baked_gaits.gd").layout_key(pony.skeleton)
	var same := key == str(LIBRARY.get_meta("layout"))
	pony.set_meta(&"seat_rig", same)
	return same


## Her body box while shaped (unscaled): inside the settled body, so a table over her knees or the
## bench's back never pushes her off the spot she was put on.
const BOX := AABB(Vector3(-.21, 0.0, -.22), Vector3(.42, .33, .36))


## Coming down on a seat too short to stand on, or about to leave it: the share of the entry at
## which every hoof is gathered on the seat.
func gathered(share: float) -> bool:
	if not _posture.active(): return true
	if _posture.phase == "recover": return true
	return _posture.phase == "reverse" and _posture.source_time <= share * _posture.seat_animation(_posture.clip).length


## The hop to or from such a seat: she gathers her legs, or lets them down again, in the air.
class Hop extends RefCounted:
	var _pony: Node3D
	var _from: Array[Transform3D] = []
	var _to: Array[Transform3D] = []
	var _pivot := Transform3D.IDENTITY
	var _up := true
	## Standing before and after (a bed, a sofa, a plain sit): she only draws her legs up on the way.
	var _through := false

	func _init(pony: Node3D, shape: String, share: float, up: bool) -> void:
		# The crowd's player has no pose in the air: the full body carries this short visible hop, and
		# body_pinned() keeps it there until end().
		var crowd: bool = pony.get("sim_tier") == 1
		if crowd: pony.set_sim_tier(0)
		if pony.get("sim_tier") != 0 or pony.get("modifier") == null or pony.corrected_pose.size() != pony.profile.rest.size(): return
		_pony = pony
		_up = up
		pony.set_meta(&"bed_transfer", weakref(self))
		var clip := "sit_" + shape
		if not up and LIBRARY.has_animation(pony.posture.clip): _from = pony.posture.seat.pose(pony.posture.clip, pony.posture.source_time)
		elif crowd: _from = pony.profile.standing.duplicate()
		else: _from = pony.corrected_pose.duplicate()
		_to = pony.posture.seat.pose(clip, LIBRARY.get_animation(clip).length * share) if up else pony.profile.standing.duplicate()
		_pivot = pony.pivot.transform.orthonormalized()

	func end() -> void:
		if is_instance_valid(_pony) and _pony.has_meta(&"bed_transfer") and _pony.get_meta(&"bed_transfer").get_ref() == self: _pony.remove_meta(&"bed_transfer")

	func pose(t: float) -> void:
		if not is_instance_valid(_pony) or _pony.get("_held") or _pony.sim_tier != 0: return
		# Going down her legs stay gathered until they are past the lip.
		var amount := smoothstep(.12, .92, t) if _up else smoothstep(.42, 1.0, t)
		if _through: amount = .7 * sin(PI * clampf(t, 0.0, 1.0))
		var out: Array[Transform3D] = _from.duplicate()
		for b in out.size(): out[b] = _from[b].interpolate_with(_to[b], amount)
		_pony._set_pivot_scaled(_pivot.interpolate_with(Transform3D.IDENTITY, amount))
		_pony.corrected_pose = out
		_pony.modifier.prepared = out


## The hop of a pony who lands standing; null for a build without the fitted poses, and out in the
## crowd, where nobody sees her legs and the full body would cost more than it shows.
static func across(pony: Node3D) -> RefCounted:
	if not rig_fits(pony) or pony.get("sim_tier") != 0: return null
	load("res://world/characters/locomotion/pony_posture.gd").of(pony)
	var hop := Hop.new(pony, HUB, .48, true)
	hop._through = true
	return hop


static func owns(clip: String) -> bool:
	return clip != "sit" and LIBRARY.has_animation(clip)


func clear() -> void:
	shape = ""
	join_seconds = JOIN_SECONDS
	look = 1.0
	_legs.clear()


## A chin on the table stays there: her eyes look about, her neck and head do not.
func ease_look(step: float) -> void:
	var rests := shape.begins_with("table")
	for leg in _legs: rests = rests or str(leg.clip).contains("table")
	look = move_toward(look, 0.0 if rests and _posture.phase != "reverse" else 1.0, step * 2.5)


func changing() -> bool:
	return not _legs.is_empty()


## The shape for her next sit (standing), or a change of shape where she sits. "" or the reason.
func take(value: String) -> String:
	if value != "" and (value not in SHAPES or not fits()): return "Not a shape she can sit in"
	if not _posture.active():
		shape = value
		return ""
	if _posture.kind != "sit" or _posture.requested != "sit" or _posture.phase != "hold": return "Not settled on a seat"
	var pony: Node = _posture.pony
	if pony.get("sleeping") == true: return "Asleep"
	if pony.get("_held") == true: return "She is being held"
	if pony.hoof_hold.leg_index >= 0: return "Someone has her hoof"
	for key: StringName in [&"cuddle_active", &"affection_active", &"shared_nap_head_supported"]:
		if pony.get_meta(key, false): return "She is in someone's arms"
	if value == shape: return ""
	_legs = _route(shape, value)
	_begin_leg()
	return ""


static func _route(from: String, to: String) -> Array[Dictionary]:
	var legs: Array[Dictionary] = []
	if from == "": legs.append({"clip": "", "to": HUB})
	elif from != HUB: legs.append({"clip": "sit_perch_" + from, "back": true, "to": HUB})
	if to == "": legs.append({"clip": "", "to": ""})
	elif to != HUB: legs.append({"clip": "sit_perch_" + to, "back": false, "to": to})
	return legs


func _begin_leg() -> void:
	var leg := _legs[0]
	_posture.phase = "change"
	_posture._last_source_time = -1.0
	if leg.clip == "":
		# Between the plain sit and the perch her whole pose eases from one to the other.
		var target := "sit" if leg.to == "" else "sit_" + str(leg.to)
		_posture._start_clip_raw(target, "change", _posture.seat_animation(target).length)
		join_seconds = PLAIN_SECONDS
		return
	var length: float = LIBRARY.get_animation(leg.clip).length
	_posture._start_clip_raw(leg.clip, "change", length if leg.back else 0.0)
	leg.goal = 0.0 if leg.back else length
	join_seconds = JOIN_SECONDS


## One step of the change. Someone wanting her up ends it at the nearer shape. False when done.
func advance(step: float, leaving: bool) -> bool:
	if _legs.is_empty(): return false
	var leg := _legs[0]
	if leg.clip == "":
		if _posture._join_time < join_seconds: return true
	else:
		if leaving and not leg.get("cut", false):
			leg.cut = true
			var length: float = LIBRARY.get_animation(leg.clip).length
			var near: float = 0.0 if _posture.source_time < length * .5 else length
			if near != float(leg.goal):
				leg.goal = near
				leg.to = HUB if near == 0.0 else str(leg.clip).trim_prefix("sit_perch_")
		_posture.source_time = move_toward(_posture.source_time, float(leg.goal), step * (RISE_RATE if leaving else 1.0))
		if _posture.source_time != float(leg.goal): return true
	shape = leg.to
	_legs.pop_front()
	if leaving: _legs.clear()
	if _legs.is_empty():
		join_seconds = JOIN_SECONDS
		return false
	_begin_leg()
	return true


## Local bone transforms at `time`. Bones the shape does not move keep their rest.
func pose(clip: String, time: float) -> Array[Transform3D]:
	var pony: Node = _posture.pony
	var source: Animation = LIBRARY.get_animation(clip)
	var out: Array[Transform3D] = pony.profile.rest.duplicate()
	if not _bones.has(clip):
		var rows: Array = []
		for t in source.get_track_count():
			var bone: int = pony.skeleton.find_bone(source.track_get_path(t).get_subname(0))
			if source.track_get_type(t) == Animation.TYPE_ROTATION_3D: rows.append(PackedInt32Array([bone, t]))
			else: rows.append(PackedInt32Array([bone, t, 1]))
		_bones[clip] = rows
	for row: PackedInt32Array in _bones[clip]:
		var b := row[0]
		if row.size() == 3:
			out[b].origin = pony.profile.native_position(b, source.position_track_interpolate(row[1], time))
			if pony.identity != null and pony.identity.stallion:
				out[b].origin.y += STALLION_LIFT * (1.0 if clip.begins_with("sit_perch_") else minf(1.0, time / (source.length * .4)))
		else: out[b].basis = Basis(source.rotation_track_interpolate(row[1], time)).scaled_local(out[b].basis.get_scale())
	return out


## The same clips for the crowd's animation player (baked_gaits.gd attach), before any pony plays
## that library: an entry or change under its own name and the settled shape as "<clip>_hold".
static func add_to(baked: AnimationLibrary, layout: String) -> void:
	if layout != str(LIBRARY.get_meta("layout")): return
	var base := str(baked.get_meta("base_path", ""))
	if base.is_empty(): return
	for name: StringName in LIBRARY.get_animation_list():
		if baked.has_animation(name): continue
		var source: Animation = LIBRARY.get_animation(name)
		var clip: Animation = source.duplicate(true)
		var hold := Animation.new()
		hold.length = 1.0
		hold.loop_mode = Animation.LOOP_LINEAR
		for t in clip.get_track_count():
			var path := NodePath(base + ":" + clip.track_get_path(t).get_concatenated_subnames())
			clip.track_set_path(t, path)
			var k := hold.add_track(clip.track_get_type(t))
			hold.track_set_path(k, path)
			hold.track_insert_key(k, 0.0, clip.track_get_key_value(t, clip.track_get_key_count(t) - 1))
		baked.add_animation(name, clip)
		if not str(name).begins_with("sit_perch_"): baked.add_animation(str(name) + "_hold", hold)


## pony_clip_tier.gd posture_clip(): what the crowd's player shows for this shape.
func crowd_clip(choice: Dictionary) -> bool:
	match _posture.phase:
		"enter", "reverse":
			if not owns(_posture.clip): return false
			choice.clip = _posture.clip
			choice.speed = -RISE_RATE if _posture.phase == "reverse" else 1.0
		"change":
			var leg: Dictionary = _legs[0] if not _legs.is_empty() else {}
			if str(leg.get("clip", "")).is_empty():
				choice.clip = _posture.clip + "_hold"
				choice.hold = true
				choice.blend = PLAIN_SECONDS
				choice.exact = false
			else:
				choice.clip = leg.clip
				choice.speed = -1.0 if float(leg.goal) == 0.0 else 1.0
		"hold":
			if shape == "" or _posture.kind != "sit": return false
			choice.clip = "sit_" + shape + "_hold"
			choice.hold = true
		_: return false
	return true
