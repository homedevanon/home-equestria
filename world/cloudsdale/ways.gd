extends Node
## Getting about in Cloudsdale. city.gd opens this part when the zone's colliders answer. It gives
## the zone its walk grid (world/navigation/cloud_grid.gd) and gives long walks their corners. The
## ordinary navigator still plans, checks and walks every leg.
##
## The rules up here:
## - only a pony with wings gets a route,
## - no walk leads down to the land or over open air,
## - a great spiral stair is climbed on foot by Anon. A pony takes that one leg on her wings.
## - walking is usual. A pegasus on her own errand may cross between two streets through the air
##   when the walk is much longer than the flight. An order from the player is walked.
##
## Without a loaded, released city `here` is null and every question answers as before.
const MAP:=preload("res://world/cloudsdale/way_map.gd")
const GRID:=preload("res://world/navigation/cloud_grid.gd")
const CLOUD:=1<<18
const MAP_META:=&"cloudsdale_way_map"
const FLOWN:=&"cloudsdale_flight"
## A corner is passed this near. The next leg is planned while she still walks this one.
const PASS:=9.
## One search of the grid finds a way this long by itself.
const ONE_SEARCH:=46.
const FLY_FROM:=60.
const DETOUR:=2.4
const FAR:=240.
## The game's own limit for a short flight.
const HOP:=190.
const OFF_STREET:=.9
## No street rises this much on the way to a corner she is this close to. Only a spiral stair does.
const CLIMB:=4.
## So far from the middle of a stair there is open sky over her.
const ROOM:=10.
## Whoever is this near to a stair and wants to go to its other end flies around it at once.
const REACH:=14.
## Where she last looked for a way through the air. One look a metre is enough.
const TRIED:=&"cloudsdale_tried"
static var here:Node
var city:Node3D
var body:Node3D
var map:MAP
var grid:Node3D
var missed:Array[String]=[]
## The great spiral stairs: {box, pads}.
var spirals:Array[Dictionary]=[]

func open(owner_:Node3D,zone_body:Node3D)->void:
	city=owner_
	body=zone_body
	map=map_of(city)
	missed=map.measure(body.get_world_3d().direct_space_state)
	map.body=body
	if not missed.is_empty():push_warning("[cloudsdale] no surface under: "+", ".join(missed))
	var stairs:={}
	for id:String in map._pad_at:
		if not id.begins_with(GRID.SPIRAL):continue
		var pad:Dictionary=map._pad_at[id]
		var stair:=id.rsplit("_",true,1)[0]
		var flat:Rect2=pad.rect
		var box:=AABB(Vector3(flat.position.x,pad.low-1.,flat.position.y),Vector3(flat.size.x,pad.high-pad.low+2.,flat.size.y))
		if not stairs.has(stair):stairs[stair]={"box":box,"pads":[]}
		stairs[stair].box=(stairs[stair].box as AABB).merge(box)
		stairs[stair].pads.append(pad)
	spirals.assign(stairs.values())
	grid=GRID.new()
	grid.setup(map,body)
	body.add_child(grid)
	PonyCrowd.cloud_grid=grid
	here=self

## Once every part of the city stands, the streets are cleared round what stands in them.
func _process(_delta:float)->void:
	if map==null or not is_instance_valid(city):set_process(false)
	elif city.settled() and not map.warm(1000):set_process(false)

func close()->void:
	if map!=null:map.body=null
	if here==self:
		here=null
		PonyCrowd.cloud_grid=null
	if not is_inside_tree():return
	for nav:Node in get_tree().get_nodes_in_group("pony_navigators"):
		if nav.has_meta(FLOWN):nav.remove_meta(FLOWN)
		if nav.has_meta(TRIED):nav.remove_meta(TRIED)
		if not is_instance_valid(grid) or nav.get("_service")!=grid:continue
		nav._leave_street_map()
		nav._unloaded_air=grid.bounds
		nav._service=null

func _exit_tree()->void:
	if map!=null:map.body=null
	if here!=self:return
	here=null
	PonyCrowd.cloud_grid=null

## The street map of a released city, loaded or not.
static func map_of(owner_:Node3D)->MAP:
	if owner_==null:return null
	if not owner_.has_meta(MAP_META):owner_.set_meta(MAP_META,MAP.new(owner_))
	return owner_.get_meta(MAP_META)

static func _up(at:Vector3)->bool:
	return is_instance_valid(here) and here.map.holds(at)

static func _flat(a:Vector3,b:Vector3)->float:
	return Vector2(a.x-b.x,a.z-b.z).length()

# ---- what a floor query must see ----

## The layers that carry this pony where she stands: the cloud too, up here, when she has wings.
static func mask(nav:Node)->int:
	if here==null:return 1
	var pony:Variant=nav.get("pony")
	return 1|CLOUD if is_instance_valid(pony) and _up(pony.global_position) and GRID.winged(pony) else 1

static func mask_at(at:Vector3)->int:
	return 1|CLOUD if here!=null and _up(at) else 1

# ---- the navigator ----

## A pony who arrived in the city, or left it, changes to the grid under her hooves.
static func adopt(nav:Node)->void:
	if not is_instance_valid(here) or not is_instance_valid(here.grid):return
	var up:bool=here.map.holds(nav.pony.global_position)
	if up!=is_same(nav._service,here.grid):
		if is_instance_valid(nav._service):nav._leave_street_map()
		else:nav._cancel_queries()
		nav._unloaded_air=AABB()
		nav._service=here.grid if up else null
		nav._map_revision=-1
		if up:here.grid.ensure_near(nav.pony.global_position,2.)
	if nav.has_meta(FLOWN):
		# Down again. The rest of the trip is planned from where she really landed.
		nav.remove_meta(FLOWN)
		if nav.has_meta(TRIED):nav.remove_meta(TRIED)
		var goal:Vector3=nav._live_goal
		if up and nav._has_target and goal.is_finite() and here.map.holds(goal):_walk(nav,goal)

## A new trip. True when the city has decided how it goes, or that it cannot.
static func start(nav:Node,to:Vector3)->bool:
	if not is_instance_valid(here) or nav.pony==null:return false
	var pony:CharacterBody3D=nav.pony
	var from:=pony.global_position
	var up:bool=here.map.holds(from)
	var goes_up:bool=here.map.holds(to)
	if not up and not goes_up:return false
	nav._journey_via=[]
	if not GRID.winged(pony):
		nav._fail(GRID.NO_WINGS)
		return true
	if up!=goes_up:
		if not nav._flight_shortcuts or not _fly(nav,to,true):nav._fail(GRID.NO_WAY)
		return true
	if not here.map.on_way(from,OFF_STREET) or here.map.perched(from):
		# Blown or thrown on to a bank of cloud beside the streets. No walk leads back from there.
		var road:Vector3=here.map.road(from)
		if road.is_finite() and _flat(road,from)>2. and _fly(nav,to if nav._flight_shortcuts else road,false):return true
	var gap:=from.distance_to(to)
	if absf(to.y-from.y)>=CLIMB:
		var stair:=_stair(from)
		if not stair.is_empty() and is_same(stair,_stair(to)) and _round(nav,stair,to):return true
	if nav._flight_shortcuts and gap>FLY_FROM:
		var walk:float=here.map.on_foot(from,to)
		if (walk>FAR or walk>gap*DETOUR) and _fly(nav,nav._flight_landing(to),gap>HOP):return true
	_walk(nav,to)
	return true

## Somebody follows a leader who is several corners ahead: along the streets, never over the gap.
static func trail(nav:Node,to:Vector3)->void:
	if _up(nav.pony.global_position) and _up(to):_walk(nav,to)

static func _fly(nav:Node,to:Vector3,far:bool)->bool:
	var pony:CharacterBody3D=nav.pony
	if not to.is_finite() or not pony.has_method("request_flight") or not pony.request_flight(to,0.,far):return false
	return _flown(nav)

## Around the outside of a great spiral stair, from its foot to its head or back.
static func _round(nav:Node,stair:Dictionary,to:Vector3)->bool:
	var pony:CharacterBody3D=nav.pony
	if stair.is_empty() or not to.is_finite() or not pony.has_method("_ensure_flight") or pony.identity==null or not pony.identity.can_fly:return false
	pony._ensure_flight()
	return pony.flight.request_round(stair.box,to) and _flown(nav)

## The stair she stands close to, {} away from all of them.
static func _stair(at:Vector3)->Dictionary:
	for stair:Dictionary in here.spirals:
		if (stair.box as AABB).grow(REACH).has_point(at):return stair
	return {}

static func _flown(nav:Node)->bool:
	nav._cancel_queries()
	nav.path=PackedVector3Array()
	nav._needs_path=true
	nav.state=nav.State.MOVING
	nav.reason="Flying there"
	nav.set_meta(FLOWN,true)
	return true

static func _walk(nav:Node,to:Vector3)->void:
	var from:Vector3=nav.pony.global_position
	nav._journey_via=[]
	nav._journey_goal=Vector3.INF
	nav._journey_attempt=0
	# A short walk inside one room needs no street itinerary. Keep
	# the ordinary grid request, including its floor and obstacle tests.
	# Joining two points through the front door used to launch up to
	# four whole-street detours for a two metre walk beside the bed.
	if absf(from.y-to.y)<.25 and from.distance_squared_to(to)<16.:
		var room:String=here.map.room_of(from)
		if not room.is_empty() and room==here.map.room_of(to):return
	var line:PackedVector3Array=here.map.route(from,to)
	if line.is_empty():return
	var foot:=MAP.length(line)
	if foot<=ONE_SEARCH and foot<=_flat(from,to)*1.35+4.:return
	nav._journey_via=MAP.corners(line)
	nav._journey_goal=to
	leg(nav)

## The next leg of a walk in the city: from corner to corner in the middle of the streets, each at
## its own height. False for every other trip.
static func leg(nav:Node)->bool:
	if not is_instance_valid(here) or nav.pony==null:return false
	var goal:Vector3=nav._journey_goal
	var from:Vector3=nav.pony.global_position
	if not goal.is_finite() or not here.map.holds(goal) or not here.map.holds(from):return false
	var via:Array=nav._journey_via
	while not via.is_empty() and _flat(from,via[0])<PASS and absf(from.y-via[0].y)<4.:via.pop_front()
	# Somebody has put a cart on this corner. The one after it leads the same way.
	if nav._journey_attempt>=3 and via.size()>1:via.pop_front()
	var aim:Vector3=via[0] if not via.is_empty() else goal
	if _spiral(from) or _spiral(aim) or absf(aim.y-from.y)>=CLIMB and _flat(from,aim)<PASS:
		# She lands at the first corner past the stair that has room. The rest is planned from there (adopt).
		if not nav.has_meta(TRIED) or from.distance_to(nav.get_meta(TRIED))>1.:
			nav.set_meta(TRIED,from)
			var lands:Array=via.filter(func(p:Vector3)->bool:return not _spiral(p)).slice(0,3)
			lands.append(goal)
			nav._live_goal=goal
			var stair:=_stair(from)
			for land:Vector3 in lands:
				if absf(land.y-from.y)>=CLIMB and _round(nav,stair,land):return true
			for land:Vector3 in lands:
				if _fly(nav,land,false) or _fly(nav,land,true):return true
		# Under its turns nobody can rise. A few steps out from it first.
		var out:=_beside(from)
		if out.is_finite():aim=out
	var busy:bool=not nav.path.is_empty() or nav._request>=0 or nav._needs_path
	if busy and nav._live_goal.distance_to(aim)<.5:return true
	nav.target=aim
	nav._live_goal=aim
	nav._needs_path=true
	nav._request=-1
	nav.reason="Walking the streets of Cloudsdale"
	return true

## On one of the great spiral stairs, a step beside it allowed.
static func _spiral(at:Vector3)->bool:
	for stair:Dictionary in here.spirals:
		if not (stair.box as AABB).has_point(at):continue
		for pad:Dictionary in stair.pads:
			if at.y>pad.low-.6 and at.y<pad.high+.6 and Geometry2D.is_point_in_polygon(Vector2(at.x,at.z),pad.poly):return true
	return false

## The place ROOM metres from the stair she stands close to, on her own side of it. Vector3.INF away from one.
static func _beside(at:Vector3)->Vector3:
	for stair:Dictionary in here.spirals:
		var mid:Vector3=(stair.box as AABB).get_center()
		var way:=Vector3(at.x-mid.x,0.,at.z-mid.z)
		if way.length()>=ROOM-1. or not (stair.box as AABB).grow(ROOM).has_point(at):continue
		var out:=Vector3(mid.x,at.y,mid.z)+(way.normalized() if way.length()>.1 else Vector3.RIGHT)*ROOM
		return out if here.map.on_way(out) else here.map.road(out)
	return Vector3.INF

# ---- the places ----

## The homes that no walk-in house stands for yet, for the place directory: {id, label, at, node}.
## A home's place is the front of its door, at the height of its own street.
static func homes(tree:SceneTree)->Array[Dictionary]:
	var out:Array[Dictionary]=[]
	if not is_instance_valid(here) or not is_instance_valid(here.grid):return out
	var known:Dictionary={}
	for house:Node in tree.get_nodes_in_group("house_interiors"):
		if not house is Node3D or not house.is_inside_tree() or not house.has_method("center"):continue
		var room:String=here.map.room_of(house.center())
		if room!="":known[room]=true
	var art:Dictionary=here.city.places().get("homes",{})
	for id:String in art:
		if known.has(id) or not here.map.fronts.has(id):continue
		var number:=id.get_slice("-",1)
		var label:="House %d in Cloudsdale"%number.to_int() if number.is_valid_int() else "The Shy family's home in Cloudsdale"
		out.append({"id":"cloudsdale_"+id.replace("-","_"),"label":label,"at":here.map.fronts[id],"node":here.grid})
	return out

## In front of the door of the building this point lies in. Vector3.INF on the land.
static func door_of(at:Vector3)->Vector3:
	if not is_instance_valid(here) or not here.map.holds(at):return Vector3.INF
	return here.map.fronts.get(here.map.room_of(at),Vector3.INF)

# ---- the player's guide ----

## The city's street map while somebody stands in it, for the maps to draw. Null on the land.
static func plan(at:Vector3)->MAP:
	return here.map if is_instance_valid(here) and here.map.holds(at) else null

## {metres, climb, turn, line}: the way on foot between two points of the city, how far the goal lies
## above, and the farthest point of that way he can walk to in a straight line, past every post and
## corner. Empty when either is outside the city.
static func guide(from:Vector3,to:Vector3)->Dictionary:
	if not is_instance_valid(here):return {}
	from=here.map.standing(from)
	var line:PackedVector3Array=here.map.route(from,to)
	if line.is_empty():return {}
	return {"metres":MAP.length(line),"climb":to.y-from.y,"turn":here.map.ahead(line),"line":line}
