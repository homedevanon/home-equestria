extends RefCounted
## Manual flight at basket height keeps the original rope and tiller
## response. Full travel in clear air picks up speed. One fan of short
## rays predicts braking, while the actual balloon still sweeps every step.
const CRUISE:=25.
const RISE:=14.
const SINK:=12.
const DRIFT:=5.5
const DOCK:=2.2
const STOP:=11.5
const BRAKE:=8.4
var _remaining:=.0
var _origin:=Vector3.INF
var _heading:=Vector3.ZERO
var _ground:=-INF
var _ceiling:=INF
var _ahead:=INF
var _seconds:=.0
var _climb:=.0
var _settling:=false
var _query:PhysicsRayQueryParameters3D


func reset()->void:
	_remaining=.0
	_origin=Vector3.INF
	_seconds=.0
	_climb=.0
	_settling=false


func _cast(space:PhysicsDirectSpaceState3D,start:Vector3,end:Vector3)->float:
	_query.from=start
	_query.to=end
	var hit:=space.intersect_ray(_query)
	return INF if hit.is_empty() else start.distance_to(hit.position)


func _look(ship:CharacterBody3D,heading:Vector3)->void:
	if not _query:
		_query=PhysicsRayQueryParameters3D.new()
		_query.exclude=[ship.get_rid(),ship.get_node("Gate").get_rid(),ship.get_node("Ramp").get_rid()]
	_query.collision_mask=ship.collision_mask
	_origin=ship.global_position
	_heading=heading
	var space:=ship.get_world_3d().direct_space_state
	_ground=-INF
	# The loaded collision wins above terrain, including raised cloud floors.
	var centre:=_origin+Vector3.UP*.18
	var base:=_cast(space,centre,centre+Vector3.DOWN*67.)
	if is_finite(base):_ground=centre.y-base
	var tall:=_origin+Vector3.UP*5.8
	_ceiling=tall.y+_cast(space,tall,tall+Vector3.UP*34.)-3.
	_ahead=INF
	if not heading.is_zero_approx():
		for rise:float in [.58,4.82,7.72]:
			var probe:=_origin+Vector3.UP*rise
			_ahead=minf(_ahead,_cast(space,probe,probe+heading*54.))
		# Look down the braking path before dropping onto a deck.
		if ship.velocity.y<-.1 and ship.velocity.length_squared()>22.:
			for reach:float in [6.,15.,26.]:
				var next:=centre+heading*reach
				var down:=_cast(space,next,next+Vector3.DOWN*27.)
				if is_finite(down):_ground=maxf(_ground,next.y-down)
	_remaining=.112


func drive(ship:CharacterBody3D,wanted:Vector3,dt:float)->Vector3:
	var old:=ship.velocity
	if not is_finite(dt) or dt<=.0 or not wanted.is_finite():return old
	var planar:=Vector3(wanted.x,.0,wanted.z)
	var fraction:=clampf(planar.length()/DRIFT,.0,1.)
	var rope:=clampf(wanted.y/DOCK,-1.,1.)
	var heading:=planar.normalized()
	_seconds=_seconds+dt if fraction>=.76 else .0
	_climb=_climb+dt if absf(rope)>=.76 else .0
	# Once a high-speed brake starts, finish it. Falling just below the
	# ordinary 5.5 m/s band otherwise adds another three seconds of drift.
	_settling=Vector2(old.x,old.z).length_squared()>DRIFT*DRIFT+.01 or absf(old.y)>DOCK+.01 or (_settling and old.length_squared()>wanted.length_squared()+.001)
	var fast:=_seconds>.48 or _climb>.65 or _settling
	if not fast:
		_remaining=.0
		return old.move_toward(wanted,dt*1.8)
	_remaining-=dt
	if _remaining<=.0 or _origin.distance_squared_to(ship.global_position)>14. or _heading.dot(heading)<.86 and fraction>.1:
		_look(ship,heading)
	var at:=ship.global_position
	var floor_y:=_ground
	if is_finite(ship._ground_height):floor_y=maxf(floor_y,ship._ground_height)
	var gap:=maxf(.0,at.y-floor_y)
	var distant:=smoothstep(8.,25.,gap)
	var reach:=_ahead-(at-_origin).dot(_heading)
	var safe:=maxf(DRIFT,sqrt(2.*BRAKE*maxf(.0,reach-7.)))
	var blend:=distant*smoothstep(.48,3.8,_seconds)*smoothstep(.76,1.,fraction)
	var speed:=minf(safe,lerpf(DRIFT,CRUISE,blend))*fraction
	var room:=gap if rope<.0 else _ceiling-at.y
	var lift_limit:=maxf(DOCK,sqrt(12.*maxf(.0,room-4.6)))
	var blend_y:=smoothstep(4.,19.,gap)*smoothstep(.65,2.6,_climb)*smoothstep(.76,1.,absf(rope))
	var vertical:=rope*minf(lift_limit,lerpf(DOCK,SINK if rope<.0 else RISE,blend_y))
	var now:=Vector3(old.x,.0,old.z)
	var slowing:=now.length_squared()>speed*speed+.002 or now.dot(heading)<.0
	var response:=STOP if slowing else lerpf(1.8,5.35,distant)
	var h:=now.move_toward(heading*speed,dt*response)
	var rising_slow:=absf(old.y)>absf(vertical)+.001 or old.y*vertical<.0
	h.y=move_toward(old.y,vertical,dt*(BRAKE if rising_slow else lerpf(1.8,4.73,blend_y)))
	return h
