extends Node
## Looks after the residents while the city is loaded: where each place of sky_day.gd is really
## reached, the names of those places, free seats, a body's first footing up here, the seats in the
## stadium and the crew at the rainbow line. It moves nopony. Every walk, seat and hour belongs to
## the ordinary day cards (world/life/day/actions/sky_visit.gd and sky_work.gd).
const SKY:=preload("res://world/cloudsdale/sky_day.gd")
const SHIFT:=preload("res://world/cloudsdale/shift.gd")
const SEAT:=preload("res://world/life/seat.gd")
const PLACES:=preload("res://world/navigation/place_directory.gd")
const HOUSE:=preload("res://world/buildings/house_interior.gd")
const FLOOR:=1|1<<18
const BODY:=.36
const APART:=1.1
## Rest between two batches and between two shifts, in real seconds. An hour lasts about 75.
const BREATHER:=14.
const RECESS:=50.
## The crew's own order. The first runs the bellows and the mixer, the second pours.
const CREW:=["clear_skies","cloudchaser","rainbowshine"]
var city:Node3D
var body:Node3D
var crew:SHIFT
## Places on the lowest tier of the stadium. No stair leads up there: whoever watches flies.
var stands:Array[Vector3]=[]
var _reached:Dictionary={}
var _seats:Dictionary={}
var _streets:Array[Dictionary]=[]
var _booked:Dictionary={}
var _taken:Dictionary={}
var _ahead:Dictionary={}
var _hands:Dictionary={}
var _pause:=.0

func open(owner_:Node3D,zone_body:Node3D)->void:
	city=owner_
	body=zone_body
	for level:Dictionary in city.data.floors.values():
		# Level streets only. A slope has no single height to stand a body on.
		if level.high-level.low<.12 and level.outline.size()>5:_streets.append(level)
	for row:Dictionary in city.data.seats.values():
		var seat:=city.seat_of(str(row.id)) as Node3D
		if seat!=null:_seats.get_or_add(row.floor,[]).append(seat)
	for key:String in SKY.SPOTS:_survey(key)
	_stands()
	_forget_the_land()
	PLACES._stamp=-INF

func close()->void:
	if crew!=null and not crew.over:crew.leave()
	crew=null
	_hands.clear()
	_booked.clear()
	_taken.clear()
	_ahead.clear()
	stands.clear()
	PLACES._stamp=-INF

## A world from before the city opened has resting places and outings for these residents on the land
## below it. They live up here now (world/life/living_world.gd keeps both).
func _forget_the_land()->void:
	var people:=get_tree().get_first_node_in_group("pony_populations")
	if people==null or not is_instance_valid(people.get("life")):return
	var core:RefCounted=people.life.core
	var state:Dictionary=core.state
	for key:String in state.places.keys():
		var place:Dictionary=state.places[key]
		if place.region!=SKY.REGION or not SKY.under(core.point(place.position)):continue
		for ticket:String in state.activities.keys():
			if state.activities.has(ticket) and state.activities[ticket].place==key:core.cancel(ticket,"She lives in the city now")
		for route:String in state.routes.keys():
			if state.routes[route].from==key or state.routes[route].to==key:state.routes.erase(route)
		for resident:Dictionary in state.residents.values():
			if resident.place==key:
				resident.place=""
				resident.journey={}
		state.places.erase(key)
		state.revision+=1

# ---- the ground up here ----

func _down(at:Vector3,up:=1.2,low:=1.2)->Dictionary:
	var ray:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*up,at+Vector3.DOWN*low,FLOOR)
	var hit:=body.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit if not hit.is_empty() and body.is_ancestor_of(hit.collider) and hit.normal.y>=city.SLOPE else {}

## A free footing at this height, or INF.
func _footing(at:Vector3)->Vector3:
	var foot:Vector3=city.deck(at,BODY,FLOOR)
	return foot if foot.is_finite() and city._clear(foot,BODY) else Vector3.INF

static func _apart(at:Vector3,others:Array,gap:float)->bool:
	for other:Vector3 in others:
		if at.distance_squared_to(other)<gap*gap:return false
	return true

## Room for one body at this place, on the same storey, a few steps aside when it is taken.
func beside(at:Vector3,others:Array=[],reach:=3.6)->Vector3:
	var ring:=.0
	while ring<=reach:
		var turns:=1 if ring==.0 else 8
		for i:int in turns:
			var p:=at+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/turns+ring)*ring
			var foot:=_footing(p)
			if foot.is_finite() and _apart(foot,others,APART):return foot
		ring+=1.2
	return Vector3.INF

## The nearest open street, for somebody whose own place has no footing.
func street(at:Vector3,others:Array=[])->Vector3:
	var local:Vector3=at-city.data.root
	var flat:=Vector2(local.x,local.z)
	var order:Array=[]
	for level:Dictionary in _streets:
		var near:=flat
		if not Geometry2D.is_point_in_polygon(flat,level.outline):
			var best:=INF
			var line:PackedVector2Array=level.outline
			for i:int in line.size():
				var a:=line[i]
				var b:=line[(i+1)%line.size()]
				var p:=Geometry2D.get_closest_point_to_segment(flat,a,b)
				if p.distance_squared_to(flat)<best:
					best=p.distance_squared_to(flat)
					var inward:=(b-a).orthogonal().normalized()
					near=p+inward*1.5
					if not Geometry2D.is_point_in_polygon(near,line):near=p-inward*1.5
		var spot_:=Vector3(near.x,level.high,near.y)
		order.append([spot_.distance_squared_to(local),order.size(),spot_])
	order.sort()
	for i:int in mini(4,order.size()):
		var foot:=beside(city.data.root+order[i][2],others,4.8)
		if foot.is_finite():return foot
	return Vector3.INF

## A free bit of floor in the room this point lies in.
func _indoors(room:Node3D,at:Vector3,others:Array)->Vector3:
	var space:=body.get_world_3d().direct_space_state
	for ring:float in [0.,.8,1.6]:
		for i:int in 1 if ring==0. else 8:
			var p:=at+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/8.)*ring
			var hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*.8,p+Vector3.DOWN*1.2,FLOOR))
			if hit.is_empty() or hit.normal.y<city.SLOPE or not room.contains(hit.position+Vector3.UP*.1):continue
			if city._clear(hit.position,BODY) and _apart(hit.position,others,.8):return hit.position
	return Vector3.INF

## Where a resident's body may appear: exactly there, beside it, or on the nearest street. Never
## the land under the city.
func stand(at:Vector3,others:Array=[])->Vector3:
	if not at.is_finite():return Vector3.INF
	var room:Node3D=HOUSE.at(get_tree(),at+Vector3.UP*.1)
	if room!=null:
		var floor_:=_indoors(room,at,others)
		if floor_.is_finite():return floor_
	var foot:=beside(at,others)
	return foot if foot.is_finite() else street(at,others)

# ---- places ----

func _survey(key:String)->void:
	var row:Dictionary=SKY.spot(key)
	if row.is_empty():return
	var at:Vector3=city.data.root+row.pos
	var foot:=stand(at)
	if not foot.is_finite():
		push_warning("[cloudsdale] nobody can stand at "+key)
		return
	_reached[key]=foot
	# The name a pony can say and be asked to go to (world/navigation/place_directory.gd).
	var mark:=Marker3D.new()
	mark.name="Place_"+key
	mark.set_meta("ai_id","cloudsdale_"+key)
	mark.set_meta("ai_label",SKY.SPOTS[key].label)
	# Its height is measured. Nobody may look for the ground under it on the lowland's map.
	mark.set_meta("exact_place",true)
	mark.add_to_group("ai_observable")
	add_child(mark)
	mark.global_position=foot

func reached(key:String)->Vector3:
	return _reached.get(key,Vector3.INF)

## Her own spot at a place. At a counter she takes a free customer's place, elsewhere she stands aside.
func place_for(id:String,key:String)->Vector3:
	_taken.erase(id)
	_ahead.erase(id)
	var at:=reached(key)
	if not at.is_finite():return at
	var others:Array=_taken.values()+_bodies(id,at)
	var queue:Array=SKY.venue(key).get("customers",[])
	for i:int in queue.size():
		var place:Dictionary=queue[posmod(hash(id)+i,queue.size())]
		var foot:=_footing(place.at)
		if foot.is_finite() and _apart(foot,others,APART):
			_taken[id]=foot
			_ahead[id]=place.face
			return foot
	if SKY.SPOTS[key].has("shop") or SKY.SPOTS[key].has("from"):
		var ahead:=SKY.facing(key)
		var side:=ahead.cross(Vector3.UP)
		var row:Array=[Vector3.ZERO,side*1.2,side*-1.2,ahead*-1.4,ahead*-1.4+side*1.2,ahead*-1.4-side*1.2]
		for step:Vector3 in row:
			var foot:=_footing(at+step)
			if foot.is_finite() and _apart(foot,others,APART):
				_taken[id]=foot
				return foot
	var aside:=beside(at,others,4.8)
	if aside.is_finite():_taken[id]=aside
	return aside

## Where the others really stand near this place. A pony whose errand is over keeps her spot until
## she walks off.
func _bodies(id:String,at:Vector3)->Array:
	var found:Array=[]
	for nav:Node in get_tree().get_nodes_in_group("pony_navigators"):
		var other:Variant=nav.get("pony")
		if not is_instance_valid(other) or not other.is_inside_tree() or other.global_position.distance_to(at)>9.:continue
		if other.get("identity")!=null and str(other.identity.id)==id:continue
		found.append(other.global_position)
	return found

## Where she looks from there.
func look_from(id:String,key:String)->Vector3:
	return _ahead.get(id,SKY.facing(key))

# ---- seats ----

func _seat_ok(seat:Variant,actor:Node3D)->bool:
	return is_instance_valid(seat) and seat.is_inside_tree() and not seat in _booked.values() and seat.is_in_group("pony_seats") \
		and seat.free_for(actor)

## One free seat of the place, booked until she leaves. Different ponies like different seats.
func seat_for(id:String,actor:Node3D,key:String)->Node3D:
	_booked.erase(id)
	var pool:Array=[]
	for level:String in SKY.SPOTS[key].seats:pool.append_array(_seats.get(level,[]))
	for i:int in pool.size():
		var seat:Variant=pool[posmod(hash(id)+i,pool.size())]
		if not _seat_ok(seat,actor) or not front_of(seat).is_finite():continue
		_booked[id]=seat
		return seat
	return null

## Where she stands before she hops on. The seats' own ray only knows stone, and half the benches
## have cloud in front of them.
func front_of(seat:Node3D)->Vector3:
	# The survey has found a way past a table or a wall (city.gd fit).
	var aisle:Variant=seat.get_meta(&"aisle") if seat.has_meta(&"aisle") else null
	if is_instance_valid(aisle):return aisle.global_position
	var out:=float(seat.get_meta("depth",.45))*.5+.55
	for reach:float in [out,out+.3,out-.2]:
		var hit:=_down(seat.global_position-seat.global_basis.z*reach,.3,2.2)
		if not hit.is_empty():return hit.position
	return Vector3.INF

func leave(id:String)->void:
	_booked.erase(id)
	_taken.erase(id)
	_ahead.erase(id)

## The lowest tier of the stands, near the way in. The list gives the middle of each open edge, a
## hoof's width above the tier. A place lies further in, where the tier is flat.
func _stands()->void:
	var art:Dictionary=city.places().get("public",{}).get("stadium",{})
	var gate:=SKY.spot("stadium")
	if art.is_empty() or gate.is_empty():return
	var rows:Array=art.get("stand",[]).filter(func(r:Dictionary)->bool:return "_0_" in str(r.id))
	rows.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return SKY._vector(a.pos).distance_squared_to(gate.pos)<SKY._vector(b.pos).distance_squared_to(gate.pos))
	var middle:=arena()
	for row:Dictionary in rows:
		if stands.size()>=20:return
		var at:Vector3=city.data.root+SKY._vector(row.pos)
		var out:=(at-middle).slide(Vector3.UP).normalized()
		# With the next step up at her side she could sit there and never take off. The first place on
		# the tier with open air over it is the one.
		for reach:float in [1.9,1.6,1.3,1.,.7]:
			var foot:=_footing(at+out*reach)
			if not foot.is_finite() or absf(foot.y-at.y)>=.8 or not _apart(foot,stands,APART) or not _airy(foot):continue
			stands.append(foot)
			break

## Room to take off from here and climb, by the measure of a flier's own way up (pony_flight.gd clear_segment).
func _airy(foot:Vector3)->bool:
	var ball:=SphereShape3D.new()
	ball.radius=.75
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=ball
	query.collision_mask=FLOOR
	query.margin=.02
	query.transform=Transform3D(Basis.IDENTITY,foot+Vector3.UP*.86)
	query.motion=Vector3.UP*16.
	var space:=body.get_world_3d().direct_space_state
	return space.intersect_shape(query,1).is_empty() and space.cast_motion(query)[0]>=.999

## A free place up there for somebody who watches the practice, or INF.
func stand_for(id:String)->Vector3:
	_taken.erase(id)
	for i:int in stands.size():
		var foot:=stands[posmod(hash(id)+i,stands.size())]
		if not _apart(foot,_taken.values(),APART) or not _apart(foot,_bodies(id,foot),APART):continue
		_taken[id]=foot
		return foot
	return Vector3.INF

## The middle of the stadium, at the height of its way in.
func arena()->Vector3:
	var level:Dictionary=city.data.floors.get("stadium",{})
	if level.is_empty():return Vector3.INF
	var box:=Rect2(level.outline[0],Vector2.ZERO)
	for p:Vector2 in level.outline:box=box.expand(p)
	var middle:=box.get_center()
	var gate:=SKY.spot("stadium")
	return city.data.root+Vector3(middle.x,gate.pos.y if not gate.is_empty() else level.low,middle.y)

# ---- weather ----

## Rain, hail or a blizzard at this point, by the same test that sends the valley indoors.
func storm(at:Vector3)->bool:
	var shelter:=get_tree().get_first_node_in_group("weather_shelter")
	if shelter==null or not shelter.wet:return false
	var weather:Variant=shelter.weather
	return is_instance_valid(weather) and weather.has_method("is_wet_at") and weather.is_wet_at(at)

# ---- the rainbow line ----
# The rules are in shift.gd, the machine and the shift that runs in works.gd. Here is only who of the
# crew does what. Their shift is the city's own, so Anon can lend a hoof on it.

func _works()->Node:
	return city.part("works") if is_instance_valid(city) else null

func line_open()->bool:
	var works:=_works()
	return works!=null and works.open_now()

## She is counted from the moment she stands in the factory until she leaves it.
func clock_in(id:String,actor:Node3D)->bool:
	if not id in CREW or not line_open():return false
	_hands[id]=actor
	return true

func clock_out(id:String)->void:
	_hands.erase(id)
	if crew!=null and not crew.over and crew.worker==id:crew.leave()

func _order()->Array:
	var names:=_hands.keys()
	names.sort_custom(func(a:String,b:String)->bool:return CREW.find(a)<CREW.find(b))
	return names

func _worker(step:int,last:int)->String:
	var names:=_order()
	return str(names[1] if step==last and names.size()>1 else names[0])

func _mine()->bool:
	return crew!=null and not crew.over and _works()!=null and _works().running()==crew

## Where this worker is wanted now: {"at","face","key"}, or {} when the line is not open. Between two
## shifts, and while Anon has a shift of his own, the first station stays free for him.
func task(id:String)->Dictionary:
	if not _hands.has(id) or not line_open():return {}
	var line:Dictionary=_works().line()
	var last:int=line.steps.size()-1
	if _works().running()!=null and not _mine():
		var hall:=reached("weather_factory")
		var press:Transform3D=city.world(line.steps[0][0])
		return {"at":hall,"face":press.origin,"key":"aside"} if hall.is_finite() else {}
	var step:int=crew.step if _mine() else mini(1,last)
	if _worker(step,last)!=id:step=last if step<last else 0
	var row:Dictionary=line.steps[step][0]
	if step==last and not line.colours.is_empty():
		var colour:String=crew.colour() if _mine() else str(line.colours[0])
		for other:Dictionary in line.steps[last]:
			if str(other.raw.get("channel",""))==colour:row=other
	var spot_:Transform3D=city.world(row)
	return {"at":spot_.origin,"face":spot_*Vector3(0,float(row.raw.get("reach",1.)),-.6),"key":row.id}

func _physics_process(delta:float)->void:
	if _hands.is_empty():return
	for id:String in _hands.keys():
		if not is_instance_valid(_hands[id]) or not _hands[id].is_inside_tree():_hands.erase(id)
	if _hands.is_empty() or not line_open():return
	_pause-=delta
	if _works().running()==null:
		crew=null
		if _pause>0.:return
		var lead:=str(_order()[0])
		crew=_works().start(lead,_hands[lead])
		if crew==null:
			_pause=BREATHER
			return
		crew.moved.connect(_moved)
		crew.finished.connect(_ended)
		return
	if not _mine() or _pause>0.:return
	var key:String=crew.next_station()
	if key=="":return
	var id:=_worker(crew.step,crew.job.steps.size()-1)
	if _at(_hands[id],crew.stand(key).origin):crew.use(key,id,_hands[id])

func _moved(_station:String,batch:Dictionary)->void:
	if int(batch.get("step",0))==-1:_pause=BREATHER

func _ended(_report:Dictionary)->void:
	_pause=RECESS

func _at(actor:Node3D,at:Vector3)->bool:
	var gap:=actor.global_position-at
	var wings:Variant=actor.get("flight")
	return Vector2(gap.x,gap.z).length()<.8 and absf(gap.y)<.6 and not (wings!=null and wings.active())
