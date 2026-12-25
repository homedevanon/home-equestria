extends RefCounted
## A single consented journey. The game flight controller sweeps and moves
## the actual pony. This owner supplies waypoints, verifies both footprints
## after streaming, and distinguishes an interruption from an arrival.
const PLACES:=preload("res://world/companions/adapters/places.gd")
const BUILDING:=preload("res://world/buildings/house_interior.gd")
const SKY:=preload("res://world/vehicles/balloon/cruise_chart.gd")
const CITY:=preload("res://world/cloudsdale/city.gd")
const TOWN:=preload("res://world/audio/soundscape.gd").TOWN
const COLUMNS:=12
const SEARCH_RADII:=[0.,1.3,2.7,4.2,6.,8.5,11.5]
# Only on cancellation. A safe landing here ends an interrupted trip.
# Never count a distant hillside as the entrance to a requested place.
const STOP_RADII:=[16.,23.,32.,44.,61.,84.,115.,156.]
const HEIGHT:=36.
## She flies the city's lane down to this height above the pad and lands from there.
const LANE_END:=12.
## She sets down at least this far from a moored balloon. Its envelope is wide above the basket and
## caught her on the way down at 4.2 m.
const BALLOON_ROOM:=5.6
## The city is large. She hovers beside the pad this long for it to load.
const CITY_WAIT:=45.
var key:=""
var pilot:CharacterBody3D
var rider:CharacterBody3D
var source:=Vector3.INF
var original_feet:=Vector3.INF
var target:=Vector3.INF
var lookup:WeakRef
var name:=""
var anchor:Vector3
var view:=Vector3.INF
var visited:=false
var stopped:=false
var retry_home:=false
var leg:=-1
var flight:RefCounted
var landing:=Vector3.INF
var off:=Vector3.INF
var elapsed:=0.
var seeking:=0.
var waited:=0.
var probe:=0
var at_goal:=false
var _seat:CapsuleShape3D
var _shape:PhysicsShapeQueryParameters3D
var _request_stop:=false


static func goal(pony:Node3D,to:String)->Dictionary:
	match to:
		"canterlot":return {"front":WorldLayout.raised_arrival("cantertown")}
		"town":return {"front":TOWN}
		"cloudsdale_airspace","canterlot_airspace":
			var way:=SKY.path(to.trim_suffix("_airspace"),pony.global_position)
			if way.is_empty():return {}
			return {"front":pony.global_position,"view":way[-1]}
		"cloudsdale":
			var city:=CITY.of(pony)
			return city.arrival() if city!=null else {}
	return PLACES.address(pony,to)


## Room to rise from where she stands. A canopy or a roof over her is a reason to walk out first.
static func open_sky(pony:CharacterBody3D)->bool:
	pony._ensure_flight()
	return pony.flight!=null and pony.flight.clear_segment(pony.global_position,pony.global_position+Vector3.UP*HEIGHT,pony.flight.passenger_margin())


func prepare(pony:CharacterBody3D,body:CharacterBody3D,to:String,token:String)->bool:
	if not is_instance_valid(pony) or not is_instance_valid(body) or token.is_empty():return false
	var destination:=goal(pony,to)
	if destination.is_empty():return false
	pilot=pony
	rider=body
	name=to
	key=token
	source=pilot.global_position
	original_feet=body.global_position
	target=destination.front
	if destination.has("node"):lookup=weakref(destination.node)
	view=destination.get("view",Vector3.INF)
	if not source.is_finite() or not original_feet.is_finite() or not target.is_finite():return false
	pilot._ensure_flight()
	flight=pilot.flight
	if flight==null or flight.active() or not flight.rider_rids.is_empty():return false
	if not flight.landing_surface(source).is_finite() or pilot._indoors(source):return false
	# Check before taking ownership. A roof or held body never grants
	# a provisional lift merely because the destination seems clear.
	return flight.clear_segment(source,source+Vector3.UP*HEIGHT,flight.passenger_margin())


func _via(from:Vector3,to:Vector3)->Array[Vector3]:
	var result:Array[Vector3]=[]
	var dist:=Vector2(to.x-from.x,to.z-from.z).length()
	var top:=maxf(from.y,to.y)+HEIGHT
	var samples:=clampi(ceili(dist/15.),2,384)
	for i in samples+1:
		var y:float=flight._terrain_y(from.lerp(to,float(i)/samples))
		if is_finite(y):top=maxf(top,y+HEIGHT)
	if from.y+1.<top:result.append(Vector3(from.x,top,from.z))
	if dist>.5:result.append(Vector3(to.x,top,to.z))
	if result.is_empty() or top>to.y+HEIGHT+1.:result.append(to+Vector3.UP*HEIGHT)
	return result


func _route()->Array[Vector3]:
	if view.is_finite():
		var points:Array[Vector3]=[]
		for pt:Vector3 in SKY.path(name.trim_suffix("_airspace"),source):
			points.append(pt)
		# A real visit to the lookout, then the same route in reverse.
		for i in range(points.size()-2,-1,-1):points.append(points[i])
		return points
	var city:=CITY.of(pilot)
	if city!=null and not city.lane().is_empty():
		if name=="cloudsdale":return _inbound(city)
		if city.floor_at(source)!="":return _outbound(city)
	var far:=Vector2(target.x-source.x,target.z-source.z).length()>1000.
	if far and name in ["canterlot","town"]:
		var route:=SKY.path("canterlot",target if name=="town" else source)
		if not route.is_empty():
			var points:Array[Vector3]=[]
			for pt:Vector3 in route:points.append(pt)
			points.append_array(_via(points[-1],source if name=="town" else target))
			if name=="town":points.reverse()
			return points
	return _via(source,target)


## The corridor between the valley and the city's own lane. The last chart point is the
## lookout over the roofs, which a carrier has no reason to visit.
func _valley(at:Vector3)->Array[Vector3]:
	var points:Array[Vector3]=[]
	for pt:Vector3 in SKY.path("cloudsdale",at):points.append(pt)
	points.pop_back()
	return points


## The art's lane, from the open sky to a hover beside its pad.
func _lane(city:Node3D)->Array[Vector3]:
	var way:Array[Vector3]=city.lane()
	var points:Array[Vector3]=[]
	for pt:Vector3 in way:
		points.append(pt)
		if pt.y<way[-1].y+LANE_END:break
	return points


func _inbound(city:Node3D)->Array[Vector3]:
	var lane:=_lane(city)
	var points:=_valley(source)
	if points.is_empty():points=_via(source,lane[0])
	var pad:Vector3=city.lane()[-1]
	if Vector2(pad.x-target.x,pad.z-target.z).length()<LANE_END and absf(pad.y-target.y)<LANE_END:
		points.append_array(lane)
	else:
		# The harbour failed its contact test. The next proven landing has no lane of its own.
		points.append(lane[0])
		points.append_array(_via(lane[0],target))
	return points


func _outbound(city:Node3D)->Array[Vector3]:
	var lane:=_lane(city)
	var pad:Vector3=city.lane()[-1]
	var points:Array[Vector3]=[]
	if absf(source.y-pad.y)<LANE_END and Vector2(pad.x-source.x,pad.z-source.z).length()<30.:
		points.append(source+Vector3.UP*LANE_END)
		lane.reverse()
		points.append_array(lane)
	else:
		# From a terrace further up: over the roofs first, then out where the lane begins.
		points.append(Vector3(source.x,lane[0].y,source.z))
		points.append(lane[0])
	var valley:=_valley(target) if name=="town" else ([] as Array[Vector3])
	valley.reverse()
	if valley.is_empty():points.append_array(_via(points[-1],target))
	else:points.append_array(valley)
	return points


func depart()->bool:
	leg=flight.trip
	return flight.carry_route(leg,_route(),Vector3.INF,true)


func _free(at:Vector3)->bool:
	if not at.is_finite() or BUILDING.at(pilot.get_tree(),at)!=null:return false
	if _seat==null:
		_seat=CapsuleShape3D.new()
		_seat.height=1.98
		_seat.radius=.4
		_shape=PhysicsShapeQueryParameters3D.new()
		_shape.shape=_seat
	_shape.collision_mask=pilot.floor_mask
	_shape.exclude=flight._own_rids()
	_shape.transform=Transform3D(Basis.IDENTITY,at+Vector3.UP*1.06)
	return pilot.get_world_3d().direct_space_state.intersect_shape(_shape,1).is_empty()


func _ground(a:Vector3,high:float,low:float)->Vector3:
	if high<=low:return Vector3.INF
	var ray:=PhysicsRayQueryParameters3D.create(Vector3(a.x,high,a.z),Vector3(a.x,low,a.z),pilot.floor_mask|flight.WATER_MASK,flight._own_rids())
	var hit:=pilot.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y<.91 or not is_instance_valid(hit.collider):return Vector3.INF
	if hit.collider is CollisionObject3D and hit.collider.collision_layer & flight.WATER_MASK:return Vector3.INF
	if pilot.placement_recovery._roof(pilot,hit):return Vector3.INF
	return hit.position


func beside(feet:Vector3)->Vector3:
	for extra:float in [0.,.45,.9]:
		var foot:=_beside(feet,extra)
		if foot.is_finite():return foot
	return Vector3.INF


func _beside(feet:Vector3,extra:float)->Vector3:
	var spread:=maxf(1.18,.67*pilot.body_scale+.55)+extra
	for k:int in [0,4,1,3,5,7,2,6]:
		var point:=feet+pilot.global_basis.x.rotated(Vector3.UP,k*PI*.25)*spread
		var foot:=_ground(point,feet.y+.5,feet.y-.48)
		if not foot.is_finite() or not _free(foot):continue
		if not flight.clear_segment(feet+Vector3.UP*.14,foot+Vector3.UP*.14):continue
		return foot+Vector3.UP*.04
	return Vector3.INF


## A roof or a terrace with no way down is no place to leave someone who cannot fly.
func _stranded(foot:Vector3)->bool:
	var city:=CITY.of(pilot)
	if city==null or city.body==null:return false
	var ray:=PhysicsRayQueryParameters3D.create(foot+Vector3.UP*.3,foot+Vector3.DOWN*.3,pilot.floor_mask,flight._own_rids())
	var hit:=pilot.get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and city.body.is_ancestor_of(hit.collider) and city.way_home(foot).is_empty()


func _under_balloon(foot:Vector3)->bool:
	# Only the released city has a pad with a balloon on it. Rides in the valley land as they did.
	if CITY.of(pilot)==null:return false
	for ship:Node in pilot.get_tree().get_nodes_in_group(&"hot_air_balloons"):
		if not ship is Node3D:continue
		var gap:Vector3=(ship as Node3D).global_position-foot
		if gap.y>-9. and gap.y<12. and Vector2(gap.x,gap.z).length()<BALLOON_ROOM:return true
	return false


func _probe_column(index:int)->bool:
	var i:=maxi(index-1,0)
	var ring:=0 if index==0 else 1+floori(float(i)/COLUMNS)
	var angle:=TAU*(float(i%COLUMNS)+(.5 if ring%2==0 and ring>=SEARCH_RADII.size() else 0.))/COLUMNS
	var radius:float=SEARCH_RADII[ring] if ring<SEARCH_RADII.size() else STOP_RADII[ring-SEARCH_RADII.size()]
	var sample:=anchor+Vector3.FORWARD.rotated(Vector3.UP,angle)*radius
	var here:=pilot.global_position
	var foot:=_ground(sample,here.y+.25,here.y-2400.)
	if not foot.is_finite() or BUILDING.at(pilot.get_tree(),foot)!=null:return false
	if not stopped and absf(foot.y-target.y)>15.:return false
	if not stopped and name=="cloudsdale":
		var city:=CITY.of(pilot)
		if city==null or city.floor_at(foot)!=city.floor_at(target) or not city.deck(foot,.5,pilot.floor_mask).is_finite():return false
	if not stopped and lookup!=null:
		# Keep to the same accessible side of the entrance.
		var ignored:Array[RID]=flight._own_rids()
		# A balloon moored on the pad hides the middle of the harbour. It is no wall round it.
		if name=="cloudsdale":ignored.append_array(CITY.of(pilot).craft())
		var approach:=PhysicsRayQueryParameters3D.create(foot+Vector3.UP,target+Vector3.UP,pilot.floor_mask,ignored)
		if not pilot.get_world_3d().direct_space_state.intersect_ray(approach).is_empty():return false
	var safe:Vector3=flight.landing_surface(foot)
	if not safe.is_finite() or safe.distance_to(foot)>.15 or _stranded(safe) or _under_balloon(safe):return false
	var raised:=Vector3(foot.x,maxf(here.y,foot.y+2.),foot.z)
	if not flight.clear_segment(here,raised) or not flight.clear_segment(raised,safe):return false
	var other:=beside(safe)
	if not other.is_finite():return false
	var points:Array[Vector3]=[]
	if here.distance_to(raised)>.5:points.append(raised)
	points.append(safe+Vector3.UP*minf(6.,maxf(1.,here.y-safe.y)))
	if not flight.carry_route(leg,points,safe):return false
	landing=safe
	off=other
	at_goal=not stopped
	return true


func interrupt()->void:
	if stopped:return
	stopped=true
	_request_stop=true


func _brake()->void:
	_request_stop=false
	at_goal=false
	if landing.is_finite():return
	var drift:=pilot.velocity
	var gap:=drift.length_squared()/(2.*maxf(flight._brake(),1.))
	anchor=pilot.global_position+drift.normalized()*gap
	anchor.y=maxf(pilot.global_position.y,anchor.y)
	var points:Array[Vector3]=[anchor]
	if not flight.carry_route(leg,points):
		anchor=pilot.global_position
		points[0]=anchor
		if not flight.carry_route(leg,points):flight.land()
	probe=0
	seeking=0.


func _still_valid()->bool:
	if lookup==null:return true
	if lookup.get_ref()==null:return false
	var now:=goal(pilot,name)
	return now.get("node")==lookup.get_ref() and now.get("front",Vector3.INF).distance_to(target)<.45


func _seek(delta:float)->void:
	seeking+=delta
	if seeking<.15:return
	if not stopped and name=="cloudsdale":
		var city:=CITY.of(pilot)
		if city!=null and not city.settled() and waited<CITY_WAIT:
			# Never search a city that has no floor yet. Keep her in the air beside it.
			waited+=delta
			seeking=0.
			flight.hover_seconds=maxf(flight.hover_seconds,4.)
			return
		# The real deck is known only now. Follow the city if it had to move.
		var now:Vector3=goal(pilot,name).get("front",target)
		if now.distance_to(target)>.45:
			target=now
			seeking=0.
			probe=0
			if flight.carry_route(leg,_via(pilot.global_position,target)):return
	if not stopped:anchor=target
	if not anchor.is_finite():anchor=pilot.global_position
	# Bounded search only during the hover at a destination, with a
	# short grace period to allow terrain collision to finish streaming.
	var limit:=1+(SEARCH_RADII.size()-1)*COLUMNS
	if stopped and not retry_home:limit+=STOP_RADII.size()*COLUMNS
	for j in 3:
		if _probe_column(probe):return
		probe+=1
		if probe>=limit:
			probe=0
			if seeking<1.8:return
			stopped=true
			if not retry_home and pilot.global_position.distance_to(source)>15.:
				retry_home=true
				anchor=source
				seeking=.0
				if flight.carry_route(leg,_via(pilot.global_position,source)):return
			flight.land()
			return


func advance(delta:float)->String:
	elapsed+=delta
	if pilot.flight!=flight or flight.trip!=leg:return "interrupted"
	if not flight.active():
		if not stopped and at_goal and landing.is_finite() and flight.landed_trip==leg and pilot.global_position.distance_to(landing)<.75 and _still_valid() and (not view.is_finite() or visited):
			return "arrived"
		return "interrupted"
	if view.is_finite() and pilot.global_position.distance_to(view)<10.:visited=true
	if elapsed>560. or flight._returning:interrupt()
	if _request_stop:_brake()
	if flight.state=="hover" and not landing.is_finite() and not flight._returning:
		_seek(delta)
	return ""
