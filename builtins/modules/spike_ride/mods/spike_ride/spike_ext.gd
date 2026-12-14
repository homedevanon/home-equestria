extends "res://world/characters/spike/spike.gd"
## Spike Rides Along: Spike's body while riding a pony's back. main.gd decides when he gets on and off; this only
## carries him. While riding, his own walking physics is off: each physics frame he is placed on the seat main.gd
## computes from the mount's skeleton (so he bobs and turns with her), sitting in his own "sit" clip, with his
## collision off (so he doesn't shove her). Being picked up or thrown ends the ride at once.
## His tail (0.5.0): ride_tail.gd, a skeleton modifier added after his animation, lays it back over her tail while he
## sits up there; his clips are not changed.

const _SR_HOP_S := 0.7       ## seconds of the hop up / down
const _SR_HOP_ARC := 0.35    ## metres of arc
const _SR_TAIL := preload("res://mods/spike_ride/ride_tail.gd")

var sr_mount: Node3D = null      ## the pony he is riding (null = not riding)
var sr_seat: Callable            ## () -> Transform3D: the seat in world space (basis = her heading)
var _sr_hop := 1.0               ## 0..1 hop up progress (1 = sitting)
var _sr_from := Vector3.ZERO
var _sr_down: Dictionary = {}    ## hop down: {from, to, yaw, t}
var sr_tail: SkeletonModifier3D  ## lays his tail back over hers while seated
## 0.9.1: why the ride last ended by itself here (main.gd reads and clears it), e.g. "Twilight is being held"
var sr_ended := ""
var _sr_lost := 0.0              ## seconds her seat couldn't be found
var _sr_col_off := false         ## his collision is off because of the ride (only then does sr_unstick turn it on)


func sr_riding() -> bool:
	return is_instance_valid(sr_mount)


## Sitting on her back (not hopping up or down): his tail lies on hers.
func sr_seated() -> bool:
	return sr_riding() and _sr_hop >= 1.0 and _sr_down.is_empty()


func sr_busy() -> bool:
	return sr_riding() or not _sr_down.is_empty()


## Get on. hop = false: straight onto the seat (a save loaded mid-ride, the console).
func sr_start(mount: Node3D, seat: Callable, hop := true) -> void:
	_sr_down.clear()
	stop()
	thrown.cancel()
	posture.reset(true)
	sleeping = false
	sr_mount = mount
	sr_seat = seat
	_sr_from = global_position
	_sr_hop = 0.0 if hop else 1.0
	_sr_collide(false)
	_sr_tail_on()


func _sr_tail_on() -> void:
	if skeleton == null or (sr_tail != null and is_instance_valid(sr_tail)): return
	sr_tail = _SR_TAIL.new()
	sr_tail.name = "SpikeRideTail"
	sr_tail.set("spike", self)
	skeleton.add_child(sr_tail)


## Get off onto the ground at `to` (hop = false: straight there).
func sr_stop(to: Vector3, hop := true) -> void:
	var yaw := rotation.y
	sr_mount = null
	if hop and to.is_finite():
		_sr_down = {"from": global_position, "to": to, "yaw": yaw, "t": 0.0}
	else:
		_sr_land(to if to.is_finite() else global_position, yaw)


## Twilight held in Anon's hands or arms, carried, or thrown: why, else "".
static func sr_mount_taken(mount: Node) -> String:
	if not is_instance_valid(mount): return ""
	if mount.get("_held") == true or (mount.has_method("is_held") and bool(mount.call("is_held"))): return "Twilight is being held"
	var carry: Variant = mount.get("carry")
	if carry is Object and is_instance_valid(carry) and (carry as Object).get("active") == true: return "Twilight is being held"
	var flung: Variant = mount.get("thrown")
	if flung is RefCounted and (flung as RefCounted).has_method("active") and bool(flung.call("active")): return "Twilight was thrown"
	return ""


## Off her back now, without a hop: onto the ground straight below him (she may be up in Anon's hands).
func _sr_drop(why: String) -> void:
	var yaw := rotation.y
	sr_mount = null
	_sr_lost = 0.0
	var at := global_position
	if is_inside_tree():
		var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.2, at + Vector3.DOWN * 6.0, collision_mask, [get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		# not onto her (or Anon's) body: the first hit below that isn't a character
		while not hit.is_empty() and hit.collider is CharacterBody3D:
			query.exclude = query.exclude + [(hit.collider as CollisionObject3D).get_rid()]
			hit = get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty(): at = hit.position
	_sr_land(at, yaw)
	sr_ended = why


func _sr_collide(on: bool) -> void:
	_sr_col_off = not on
	_collision.set_deferred("disabled", not on)


## 0.9.1 safety net (main.gd, while he is neither riding nor hopping): the ride's collision change undone.
func sr_unstick() -> bool:
	if sr_busy() or not _sr_col_off: return false
	_sr_collide(true)
	return true


func _sr_land(at: Vector3, yaw: float) -> void:
	_sr_down.clear()
	_sr_collide(true)
	reset_motion(Transform3D(Basis(Vector3.UP, yaw), at + Vector3.UP * 0.02))


func _physics_process(delta: float) -> void:
	if not _sr_down.is_empty():
		if _held or thrown.active():
			_sr_down.clear(); _sr_collide(true)
			super(delta); return
		var t: float = minf(1.0, float(_sr_down.t) + delta / _SR_HOP_S)
		_sr_down.t = t
		global_position = (_sr_down.from as Vector3).lerp(_sr_down.to, t) + Vector3.UP * sin(PI * t) * _SR_HOP_ARC
		_sr_still()
		if t >= 1.0: _sr_land(_sr_down.to, float(_sr_down.yaw))
		return
	if sr_mount == null:
		super(delta); return
	if not is_instance_valid(sr_mount) or not sr_mount.is_inside_tree() or _held or thrown.active() or not sr_seat.is_valid():
		# picked up, thrown, or she is gone: the ride is over (main.gd notices and lets his day go on)
		sr_mount = null
		_sr_collide(true)
		sr_ended = "the ride ended"
		super(delta); return
	# 0.9.1 (user: picking Twilight up left him sitting on the ground, stuck): she is picked up or thrown -> off at once,
	# straight down onto the ground under him, his collision back; main.gd gives his day back on its next tick
	var taken := sr_mount_taken(sr_mount)
	if taken != "":
		_sr_drop(taken); super(delta); return
	var seat: Transform3D = sr_seat.call()
	if not seat.origin.is_finite():
		_sr_lost += delta
		if _sr_lost > 0.5: _sr_drop("Twilight's back can't be found")
		super(delta); return
	_sr_lost = 0.0
	if _sr_hop < 1.0:
		_sr_hop = minf(1.0, _sr_hop + delta / _SR_HOP_S)
		var e := ease(_sr_hop, -1.6)
		global_position = _sr_from.lerp(seat.origin, e) + Vector3.UP * sin(PI * _sr_hop) * _SR_HOP_ARC
	else:
		global_position = seat.origin
	var fwd := -seat.basis.z; fwd.y = 0.0
	if fwd.length() > 0.01: rotation.y = atan2(-fwd.x, -fwd.z)
	_sr_still()


func _sr_still() -> void:
	velocity = Vector3.ZERO
	_speed = 0.0
	actual_speed = 0.0
	_air_time = 0.0
	nav_executed_speed = 0.0
	nav_executed_yaw_rate = 0.0
	state = Motion.STANDING


func _choose_base() -> void:
	if not sr_busy():
		super(); return
	var clip := "sit" if sr_riding() and _sr_hop >= 1.0 else "fall"
	if clip != _base_clip:
		_base_clip = clip
		tree.set("parameters/base/transition_request", clip)
	if _scale_set != 1.0:
		_scale_set = 1.0
		tree.set("parameters/speed/scale", 1.0)


func action_interruption_reason() -> String:
	if sr_riding(): return "Riding on %s's back" % _sr_name()
	if not _sr_down.is_empty(): return "Hopping down"
	return super()


func needs_full_rate() -> bool:
	return sr_busy() or super()


func is_sitting() -> bool:
	return sr_riding() or super()


func _sr_name() -> String:
	var who: Variant = sr_mount.get("identity") if is_instance_valid(sr_mount) else null
	var name: Variant = (who as Resource).get("display_name") if who is Resource else null
	return str(name) if name != null and str(name) != "" else "Twilight"
