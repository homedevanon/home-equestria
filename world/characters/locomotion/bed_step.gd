extends RefCounted
## A short animated push, fold and landing over a bed hop. NightRest owns the
## path, the pause and its cancellation. Only the four limbs, their calibrated
## shoulder sockets and the model pivot are sampled here. No foot solves.
const TRAVEL := preload("res://world/characters/locomotion/travel_clips.gd")
const BOW := preload("res://world/minigames/apple_bucking/gather_crouch.gd")
# Departure, gathered, reach, landing in 32nds of the existing gallop loop.
# Forelegs peak before the hind pair. Mirror the clip's own stride lead.
const PHASE := [[25.,30.,36.,43.],[31.,36.,42.,49.],[1.,6.,12.,17.],[6.,11.,17.,23.]]
var _cycle: RefCounted
var _tracks: Array[Vector3i] = []
var _offsets: Array[Vector3i] = []
var _bow: RefCounted
var _origin := Transform3D.IDENTITY
var _standing: Array[Transform3D] = []
var _pivot := Vector3.ZERO
var _backward := false

func prepare(actor: Node3D, to: Vector3) -> void:
	if actor.get("_baked")==null or actor.get("modifier")==null or actor.get("profile")==null: return
	if not actor.has_method("_set_pivot_scaled") or not actor.modifier.active: return
	var lib: AnimationLibrary=actor._baked
	if not lib.has_animation("gallop") or actor.profile.legs.size()!=4: return
	var cycle := TRAVEL.Cycle.new(lib,"gallop",actor.skeleton,actor.profile)
	if not cycle.valid() or actor.corrected_pose.size()!=actor.profile.rest.size(): return
	var limbs := {}
	for i in 4:
		var leg: Dictionary=actor.profile.legs[i]
		for bone: int in leg.chain: limbs[bone]=i
	for i in cycle.bones.size():
		var bone := cycle.bones[i]
		if limbs.has(bone): _tracks.append(Vector3i(bone,cycle.tracks[i],limbs[bone]))
	for i in cycle.anchors.size():
		var bone := cycle.anchors[i]
		if limbs.has(bone): _offsets.append(Vector3i(bone,cycle.positions[i],limbs[bone]))
	if _tracks.size()<16: return
	_cycle=cycle
	_origin=actor.pivot.transform
	_standing=actor.corrected_pose.duplicate()
	_backward=actor.global_basis.z.dot(to-actor.global_position)>.15
	_pivot=Vector3.UP*float(actor.profile.hip_height)*actor.body_scale
	_bow=BOW.new()
	_bow.bind(actor)

func pose(actor: Node3D, t: float) -> void:
	if _cycle==null or actor.get("_held") or not actor.motion_paused: return
	var out: Array[Transform3D]=_standing.duplicate()
	var time:=PackedFloat32Array()
	var blend:=PackedFloat32Array()
	var u:=1.-t if _backward else t
	for i in 4:
		var fore:=i<2
		var p:=clampf((u-(0. if fore else .137))*(1.172 if fore else 1.159),0.,1.)
		var weights: Array=PHASE[i]
		var key:=mini(2,int(p*3.))
		var cursor:=lerpf(weights[key],weights[key+1],p*3.-key)
		time.append(fposmod(cursor/32.,1.)*_cycle.clip.length)
		var rise:=smoothstep(.0,.365,p)
		var release:=smoothstep(.614,1.,p)
		blend.append(rise*(1.-release)*(.835 if fore else .738))
	var load_bend:=.32*(1.-smoothstep(.0,.174,absf(t-.12)))+.27*(1.-smoothstep(0.,.132,absf(t-.907)))
	load_bend*=smoothstep(0.,.115,t)*(1.-smoothstep(.897,1.,t))
	_bow.apply_amount(out,load_bend)
	for s in _offsets:
		out[s.x].origin=out[s.x].origin.lerp(_cycle.clip.position_track_interpolate(s.y,time[s.z]),blend[s.z])
	for s in _tracks:
		var a:=out[s.x].basis
		var q:=a.orthonormalized().get_rotation_quaternion().slerp(_cycle.clip.rotation_track_interpolate(s.y,time[s.z]),blend[s.z])
		out[s.x].basis=actor.joint_limits.constrain(s.x,Basis(q).scaled_local(a.get_scale()))
	var tilt:=Basis(Vector3.RIGHT,.121*sin(u*TAU)*sin(u*PI))
	var bow: Transform3D=_bow.pivot_at(load_bend)
	bow.origin*=actor.body_scale
	var offset:=Transform3D(tilt,_pivot-tilt*_pivot)
	actor._set_pivot_scaled(offset*bow*_origin)
	actor.corrected_pose=out
	actor.modifier.prepared=out

## Constant downward acceleration in the flight interval. The first and
## last part of the clip carry weight on the floor and on the mattress.
static func lift(scale: float, going_up: bool) -> float:
	var reach := maxf(0.,scale-1.)
	return .37+.115*reach if going_up else .344+.083*reach


static func seconds(scale: float, distance: float, going_up: bool) -> float:
	var flight := sqrt(8.*lift(scale,going_up)/9.8)
	return clampf(maxf(flight,distance/4.55)/.77,.65,1.3)


static func path(start: Vector3, end: Vector3, scale: float, going_up: bool, t: float) -> Vector3:
	var u := clampf((t-.12)/.77,0.,1.)
	if u==0.: return start
	if u==1.: return end
	return start.lerp(end,u)+Vector3.UP*(4.*lift(scale,going_up)*u*(1.-u))


## Wake-up may remove its request before the pony reaches the bedside.
## Follow the body through the wind-up and dismount. The weak lease is
## local to this transfer and never goes into the saved routine.
const LEASE := &"bed_transfer"
var _tween: WeakRef
var _owner: String
var _house: WeakRef
var _pin := false
var _out_of_view := false
var _goal := Vector3.ZERO
var _pose_pending := false

## Keep ownership and the whole transfer path. Only the limb pose needs
## the full solver. A visible transfer keeps the solver through landing,
## even when the pony goes out of sight between frames.
func needs_solver(actor: Node3D) -> bool:
	if _out_of_view and (not actor.get_meta(&"crowd_hidden", false) or actor.sim_tier != actor.SimTier.FAR):
		_out_of_view = false
	return not _out_of_view

func begin(actor: Node3D, nav: Node, house: Node3D, tween: Tween) -> void:
	cancel(actor)
	_owner=nav.command_owner if is_instance_valid(nav) else ""
	_tween=weakref(tween)
	_house=weakref(house)
	actor.set_meta(LEASE,weakref(self))
	_out_of_view = actor.get_meta(&"crowd_hidden", false) and actor.get("sim_tier") == actor.SimTier.FAR

func claim(actor: Node3D, to: Vector3) -> void:
	_pin=true
	_goal=to
	_pose_pending=not needs_solver(actor)
	if _pose_pending:
		actor.motion_paused=true
		return
	# The full animation modifier is parked on distant clip bodies.
	# Bring it back only for the short, visible transfer.
	if actor.get("_baked")!=null and actor.has_method("set_sim_tier") and actor.has_method("_set_pivot_scaled"):
		actor.set_sim_tier(actor.SimTier.HERO)
	actor.motion_paused=true
	prepare(actor,to)

func check(actor: Node3D, nav: Node, interrupted: bool, entry: Dictionary) -> bool:
	if not actor.has_meta(LEASE) or actor.get_meta(LEASE).get_ref()!=self: return false
	var house: Node3D=_house.get_ref()
	var alive:=is_instance_valid(house) and house.is_inside_tree() and not house.is_queued_for_deletion()
	if alive and not interrupted and is_instance_valid(nav) and str(nav.command_owner)==_owner and (not _pin or actor.motion_paused):
		# The player can turn, fly or teleport into view during the hop.
		if _pose_pending and needs_solver(actor):
			claim(actor, _goal)
		return true
	entry.erase("climb_tween")
	entry.phase="done"
	cancel(actor)
	return false

func complete(actor: Node3D) -> void:
	if actor.has_meta(LEASE) and actor.get_meta(LEASE).get_ref()==self:
		actor.remove_meta(LEASE)
		_pin=false


static func cancel(actor: Node3D) -> void:
	if not is_instance_valid(actor) or not actor.has_meta(LEASE): return
	var prior: RefCounted=actor.get_meta(LEASE).get_ref()
	actor.remove_meta(LEASE)
	if prior==null: return
	var job: Tween=prior._tween.get_ref()
	if job!=null and job.is_valid(): job.kill()
	if prior._pin and not actor.get("_held") and not (actor.get("flight")!=null and actor.flight.active()):
		actor.motion_paused=false


var _walk: RefCounted
var _turn_from := Transform3D.IDENTITY
var _turn_end := Transform3D.IDENTITY
var _yaw := 0.

## A low footboard with enough space behind it permits a stepped turn.
## Check all four supports on the scaled mattress in the bed's own frame.
## A shared lane, tiny bunk or side exit gets no extra turn.
func plan_turn(actor: Node3D, bed: Node3D, side: Vector3, shared: bool) -> float:
	if shared or not is_instance_valid(bed) or not bed.has_meta("bed_size") or not side.is_finite(): return 0.
	if actor.get("_baked")==null or actor.get("profile")==null or actor.profile.legs.size()!=4: return 0.
	if not actor._baked.has_animation("walk") or not actor.has_method("_set_pivot_scaled"): return 0.
	var frame:=Transform3D(bed.global_basis.orthonormalized(),bed.global_position)
	var local:=frame.affine_inverse()
	var half:Vector3=bed.get_meta("bed_size")*bed.global_basis.get_scale().abs()*.5
	var origin:=local*actor.global_position
	var exit:=local*side
	if exit.z<half.z or absf(exit.x)>half.x or half.z<.72: return 0.
	var offset:Vector3=(side-actor.global_position).slide(Vector3.UP).normalized()
	if actor.global_basis.z.dot(offset)<.72: return 0.
	var width:float=actor.body_scale*.105
	var end:=origin
	end.x=clampf(exit.x,-half.x*.21,half.x*.21)
	end.z=clampf(end.z,-half.z*.22,half.z*.12)
	_turn_from=actor.global_transform
	_turn_end=Transform3D(Basis.looking_at((side-frame*end).slide(Vector3.UP),Vector3.UP),frame*end)
	_yaw=(-actor.global_basis.z).signed_angle_to(-_turn_end.basis.z,Vector3.UP)
	if absf(_yaw)>PI*.91:_yaw=-PI if origin.x>=0 else PI
	for i in 13:
		var pose:=_stance(i/12.)
		for leg:Dictionary in actor.profile.legs:
			var point: Vector3=local*(pose*(Vector3(leg.neutral_sole)*actor.body_scale))
			if absf(point.x)+width>=half.x or absf(point.z)+width>=half.z: return 0.
	_walk=TRAVEL.Cycle.new(actor._baked,"walk",actor.skeleton,actor.profile)
	if not _walk.valid(): _walk=null; return 0.
	return clampf(absf(_yaw)*.398,.88,1.31)


func _stance(t: float) -> Transform3D:
	var amount := smoothstep(0.,1.,t)
	var at := _turn_from.origin.lerp(_turn_end.origin,smoothstep(0.,.73,t))
	var look:=Basis(Vector3.UP,_yaw*amount)*_turn_from.basis
	return Transform3D(look,at)


func turn(actor: Node3D, t: float) -> void:
	if _walk==null or (_cycle==null and not _out_of_view): return
	if t==0. or t<.05:
		_turn_from.origin.y=actor.global_position.y
		_turn_end.origin.y=_turn_from.origin.y
	var desired:=_stance(t)
	desired.origin.y=actor.global_position.y
	actor.global_transform=desired
	if _cycle==null: return
	var weight:=smoothstep(0.,.17,t)*(1.-smoothstep(.82,1.,t))
	var beat:=2.*smoothstep(0.,1.,t)
	var pose_now:Array[Transform3D]=_standing.duplicate()
	_walk.sample(pose_now,fposmod(beat,1.),.64*weight)
	for part in _tracks:
		var b:=part.x
		pose_now[b].basis=actor.joint_limits.constrain(b,pose_now[b].basis)
	actor.corrected_pose=pose_now
	actor.modifier.prepared=pose_now
	_backward=false

