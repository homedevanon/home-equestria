extends Node
## The open edges of Cloudsdale. The colliders say who may stand on cloud, and nothing here changes
## that. This part answers what follows when somebody is suddenly on nothing: the land is most of
## a kilometre below and its height map is no floor up here.
## - Anon is brought back to the last place where he stood well inside a street. Whoever flies,
##   glides, sits or is carried goes down as he likes.
## - A winged pony without a floor is set back on a street. One without wings is not kept up here.
## - Things he drops over the edge come back to the street. A save made up here keeps its place, also
##   when the city has moved since.
## The static questions cost one group lookup and answer "not here" while no city is released.
const GROUP:=&"cloudsdale_city"
const ZONE:="cloudsdale"
const SHUTDOWN:=preload("res://world/shutdown_waits.gd")
const EXIT:=preload("res://world/life/couch/exit_space.gd")
const NAMES:=preload("res://world/names/names.gd")
const SAVE_KEY:="cloudsdale"
const CLOUD:=1<<18
## Anon himself. Nobody is set down inside him.
const PERSON:=2048
const LEVEL:=.7
## The city's own air: this far beside its floors and this far under the lowest one.
const BESIDE:=60.
const UNDER:=90.
## Where the city stood until 25 December 2026, and the air round the streets it had then. Saves from
## before then carry no root of their own. The mountain under it reaches 535 m, 35 m below this air.
const FIRST_ROOT:=Vector3(220.,450.,-3670.)
const FIRST_AIR:=AABB(Vector3(-255.,120.,-172.),Vector3(510.,296.,374.))
## Whatever a save has this little under the lowest street, or up to this far over the highest, was up here.
const SAGGED:=30.
const OVERHEAD:=150.
## Sections of a save without places in the world. They are long, so nobody looks through them.
const PLACELESS:=["context","books","paintings","clothes","summary",SAVE_KEY]
## A fall is one only when he drops this fast and is this far below his last step. Somebody who
## has wings gets the time to open them.
const FAST:=8.5
const DROP:=6.
const DROP_WINGED:=40.
## A lower street or bank this close below is a landing, not a fall.
const LANDING:=70.
const BEAT:=.25
## A good place has floor all round it this far out.
const INSIDE:=1.2
const BANK:=3.
const CRUMBS:=6
const CRUMB_GAP:=4.
## Falls this close together start further back each time. After the last crumb it is the harbour.
const AGAIN:=60000
const DOCK:=14.
const GRAIN:=2.5
const TRIES:=200
var city:Node3D
var body:Node3D
var falls:=0
var _trail:Array[Vector3]=[]
var _recent:Array[int]=[]
var _armed:=false
var _edge:=Vector3.INF
var _tried:=Vector3.INF
var _beat:=.0
var _grid:PackedVector3Array=[]
var _tall:PackedFloat32Array=[]

func open(owner_:Node3D,zone_body:Node3D)->void:
	city=owner_
	body=zone_body
	var samples:=street_samples(city)
	_grid=samples[0]
	_tall=samples[1]

## These local street points depend on the manifest, never on Jolt or
## who occupies a house. Each actual landing still tests live support.
const SAMPLES:=&"_street_recovery_points"
static func street_samples(owner_:Node3D)->Array:
	if owner_.has_meta(SAMPLES):return owner_.get_meta(SAMPLES)
	var points:=PackedVector3Array()
	var heights:=PackedFloat32Array()
	var rooms:Dictionary=owner_.places().get("homes",{})
	for level:Dictionary in owner_.data.floors.values():
		# He comes back to a street, never into somebody's home.
		if not rooms.has(level.id):_sow(level,points,heights)
	var pair:=[points,heights]
	owner_.set_meta(SAMPLES,pair)
	return pair

func close()->void:
	_armed=false
	_trail.clear()
	body=null

# ---- questions that work without the loaded zone ----

static func town(node:Node)->Node3D:
	if not is_instance_valid(node) or not node.is_inside_tree():return null
	for found:Node in node.get_tree().get_nodes_in_group(GROUP):
		if not found.is_queued_for_deletion():return found as Node3D
	return null

## This part, once the streets are there.
static func here(node:Node)->Node:
	var found:=town(node)
	return found.part("edges") if found!=null else null

static func aloft(owner_:Node3D,at:Vector3)->bool:
	if owner_==null or not at.is_finite():return false
	var air:=_air(owner_.data)
	var p:Vector3=at-owner_.data.root
	return p.y>air.low-UNDER and (air.box as Rect2).has_point(Vector2(p.x,p.z))

static func _air(list:Dictionary)->Dictionary:
	if not list.has("air"):
		var levels:Array=list.floors.values()
		var box:=Rect2(levels[0].outline[0],Vector2.ZERO)
		var low:=INF
		var high:=-INF
		for level:Dictionary in levels:
			low=minf(low,level.low)
			high=maxf(high,level.high)
			for p:Vector2 in level.outline:box=box.expand(p)
		list["air"]={"box":box.grow(BESIDE),"low":low,"high":high}
	return list.air

## What a loose thing may come to rest on: cloud as well as stone, up here only.
static func ground_mask(node:Node)->int:
	return 1|CLOUD if town(node)!=null else 1

## The body that really moves: the headset rig stays where it is and its Body walks.
static func mover(game:Node)->CharacterBody3D:
	if not is_instance_valid(game):return null
	var player:Node=game.get("player")
	if not is_instance_valid(player) or not player.is_inside_tree():return null
	return (player.get_node_or_null("Body") if game.get("xr_active")==true else player) as CharacterBody3D

## Room-scale: the ground under the tracked head. Everybody else: the rig itself.
static func feet(rig:CharacterBody3D)->Vector3:
	var at:=rig.global_position
	if rig.has_method("teleport"):
		var head:=rig.get_node_or_null("%XRCamera") as Node3D
		if head!=null and head.global_position.is_finite():return Vector3(head.global_position.x,at.y,head.global_position.z)
	return at

## The pony he is, or himself.
static func walker(rig:CharacterBody3D)->CharacterBody3D:
	var form:Variant=rig.get("form_driver")
	var pony:Variant=(form as Object).get("avatar") if is_instance_valid(form) else null
	return pony as CharacterBody3D if is_instance_valid(pony) else rig

## Nobody else is moving him: no wings open, no seat, no carrier, no basket, no debug flight.
static func afoot(rig:CharacterBody3D)->bool:
	if rig.get("flying")==true or rig.get("noclip")==true or is_instance_valid(rig.get("seat")):return false
	var wings:Variant=rig.get("wing_flight")
	if wings is Object and (wings.get("active")==true or wings.get("resume_pending")==true):return false
	var pony:=walker(rig)
	var flight:Variant=pony.get("flight") if pony!=rig else null
	if flight is Object and flight.active():return false
	var mount:Variant=rig.get_meta("passenger_mount") if rig.has_meta("passenger_mount") else null
	if mount is WeakRef and mount.get_ref()!=null:return false
	return not aboard(rig)

static func aboard(rig:CharacterBody3D)->bool:
	for ship:Node in rig.get_tree().get_nodes_in_group("hot_air_balloons"):
		if ship.has_method("holds_player") and ship.holds_player(rig):return true
	return false

static func set_down(rig:CharacterBody3D,at:Vector3)->void:
	var to:=rig.global_position+at+Vector3.UP*.04-feet(rig)
	if rig.has_method("teleport"):rig.teleport(to)
	else:
		rig.global_position=to
		rig.velocity=Vector3.ZERO
		rig.reset_physics_interpolation()
	if "auto_running" in rig:rig.auto_running=false
	var form:Variant=rig.get("form_driver")
	if is_instance_valid(form) and form.has_method("_reset_at_rig"):form._reset_at_rig()

# ---- a place to stand ----

static func _under(space:PhysicsDirectSpaceState3D,at:Vector3,up:float,down:float,mask:int,skip:Array[RID]=[])->Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*up,at+Vector3.DOWN*down,mask,skip))

## What holds this body. Cloud holds Anon and everypony with wings, nobody else.
static func _solid(who:Object)->int:
	return 1|CLOUD if not who is CollisionObject3D or (who as CollisionObject3D).collision_mask&CLOUD else 1

## Himself, and in pony form both of him.
static func _skip(who:Object)->Array[RID]:
	var out:Array[RID]=[]
	if not who is CharacterBody3D:return out
	out.append((who as CharacterBody3D).get_rid())
	for other:Variant in [walker(who),who.get("rig")]:
		if other is CollisionObject3D and is_instance_valid(other) and other!=who:out.append((other as CollisionObject3D).get_rid())
	return out

func _mine(hit:Dictionary)->bool:
	return not hit.is_empty() and is_instance_valid(body) and body.is_ancestor_of(hit.collider)

## The city's floor here with floor all round it and nothing in the way, or INF.
func footing(at:Vector3,up:=.6,down:=1.,wide:=INSIDE,who:Object=null)->Vector3:
	if not is_instance_valid(body) or not at.is_finite():return Vector3.INF
	var space:=body.get_world_3d().direct_space_state
	var mask:=_solid(who)
	var skip:=_skip(who)
	var hit:=_under(space,at,up,down,mask,skip)
	if not _mine(hit) or hit.normal.y<LEVEL:return Vector3.INF
	var top:Vector3=hit.position
	for i in 8:
		if _under(space,top+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/8.)*wide,.7,.3,mask,skip).is_empty():return Vector3.INF
	return top if _roomy(space,top,who,skip) else Vector3.INF

func _roomy(space:PhysicsDirectSpaceState3D,top:Vector3,who:Object,skip:Array[RID],wide:=.3)->bool:
	var tall:=1.7
	var profile:Variant=(who as Object).get("profile") if who!=null else null
	if profile is Resource:
		wide=maxf(.2,float(profile.radius))
		tall=float(profile.clearance)
	var room:=CylinderShape3D.new()
	room.radius=wide
	room.height=maxf(.3,tall-.25)
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=room
	query.transform.origin=top+Vector3.UP*(.25+room.height*.5)
	query.collision_mask=1|CLOUD|PERSON
	query.exclude=skip
	return space.intersect_shape(query,1).is_empty()

static func _sow(level:Dictionary,points:PackedVector3Array,heights:PackedFloat32Array)->void:
	var box:=Rect2(level.outline[0],Vector2.ZERO)
	for p:Vector2 in level.outline:box=box.expand(p)
	var across:=maxi(1,ceili(box.size.x/GRAIN))
	var along:=maxi(1,ceili(box.size.y/GRAIN))
	for i in across:
		for k in along:
			var p:=box.position+box.size*Vector2((i+.5)/across,(k+.5)/along)
			if not Geometry2D.is_point_in_polygon(p,level.outline):continue
			points.append(Vector3(p.x,level.low,p.y))
			heights.append(level.high-level.low)

## The nearest proven place on a street, `apart` or more from here. INF for a body cloud does not hold.
func nearest(at:Vector3,who:Object=null,apart:=.0)->Vector3:
	if not is_instance_valid(body) or who!=null and _solid(who)==1:return Vector3.INF
	var p:Vector3=at-city.data.root
	var order:PackedVector2Array=[]
	for i in _grid.size():
		var spot:=_grid[i]
		var rise:=maxf(maxf(spot.y-p.y,p.y-spot.y-_tall[i]),.0)*2.
		order.append(Vector2(Vector2(spot.x-p.x,spot.z-p.z).length_squared()+rise*rise,i))
	order.sort()
	for i in mini(TRIES,order.size()):
		var k:=int(order[i].y)
		var foot:=footing(city.data.root+_grid[k],_tall[k]+.8,.8,INSIDE,who)
		if foot.is_finite() and foot.distance_to(at)>=apart:return foot
	return Vector3.INF

# ---- Anon ----

## Called every physics tick by player_ground_rescue.gd while he is in the city's air.
func watch(rig:CharacterBody3D,delta:float)->void:
	if not rig.is_physics_processing():return
	var at:=feet(rig)
	if not afoot(rig):
		# From a basket at the quay he can still step out beside the quay.
		_armed=aboard(rig) and _docked(at)
		_edge=at
		return
	var who:=walker(rig)
	_beat-=delta
	if who.is_on_floor():
		if _beat>.0:return
		_beat=BEAT
		if _mine(_under(rig.get_world_3d().direct_space_state,at,.4,.8,_solid(who),_skip(rig))):
			_armed=true
			_edge=at
			_remember(at,who)
		elif _armed and at.distance_to(_edge)>DOCK:_armed=false
		return
	if not _armed or who.velocity.y>-FAST or _edge.y-at.y<(DROP_WINGED if _winged(rig) else DROP):return
	var below:=_under(rig.get_world_3d().direct_space_state,at,.0,LANDING,_solid(who),_skip(rig))
	if _mine(below) and below.normal.y>.5 and (below.collider.collision_layer&CLOUD or city.floor_at(below.position)!=""):return
	_bring_back(rig,at)

func _winged(rig:CharacterBody3D)->bool:
	var wings:Variant=rig.get("wing_flight")
	if not wings is Object or float(wings.get("charge"))<1.:return false
	if rig.get("meal_wings")==true:return true
	var form:Variant=rig.get("form_driver")
	return form.is_pegasus() if is_instance_valid(form) else rig.get("wing_sandals_equipped")==true

func _docked(at:Vector3)->bool:
	for pad:Vector3 in city.ready_at.values():
		if pad.distance_to(at)<DOCK:return true
	return false

## A trail of good places, some steps apart, the newest last. The bank beside the streets counts
## too, but only well away from its rim.
func _remember(at:Vector3,who:CharacterBody3D)->void:
	if at.distance_squared_to(_tried)<1.:return
	_tried=at
	var foot:=footing(at,.4,.8,INSIDE if city.floor_at(at)!="" else BANK,who)
	if not foot.is_finite():return
	if _trail.size()>1 and _trail[-2].distance_to(foot)<CRUMB_GAP:_trail[-1]=foot
	else:
		_trail.append(foot)
		if _trail.size()>CRUMBS:_trail.remove_at(0)

## The newest good place that is still good. Each further fall within a minute starts one earlier.
func refuge(rig:CharacterBody3D,back:=0)->Vector3:
	var who:=walker(rig)
	for i in range(_trail.size()-1-back,-1,-1):
		var foot:=footing(_trail[i],.4,.8,INSIDE,who)
		if foot.is_finite():return foot
	return _harbour(rig)

func _harbour(rig:CharacterBody3D)->Vector3:
	var who:=walker(rig)
	var gate:Dictionary=city.arrival()
	if not gate.is_empty():
		# The middle of the pad, or beside a basket that is moored on it.
		for i in 9:
			var side:=Vector3.ZERO if i==0 else Vector3.FORWARD.rotated(Vector3.UP,i*TAU/8.)*2.4
			var foot:=footing(gate.front+side,.6,1.,.6,who)
			if foot.is_finite():return foot
		var street_:=nearest(gate.front,who)
		if street_.is_finite():return street_
	return nearest(feet(rig),who)

## For the Support page: the nearest street that is not where he already stands.
func way_out(rig:CharacterBody3D)->Vector3:
	var foot:=nearest(feet(rig),walker(rig),1.)
	return foot if foot.is_finite() else _harbour(rig)

func _bring_back(rig:CharacterBody3D,at:Vector3)->void:
	var now:=Time.get_ticks_msec()
	while not _recent.is_empty() and now-_recent[0]>AGAIN:_recent.remove_at(0)
	var to:=refuge(rig,_recent.size())
	_armed=false
	if not to.is_finite():return
	_recent.append(now)
	falls+=1
	print("[player] off the edge of Cloudsdale at %s, back to %s"%[at.snapped(Vector3.ONE*.1),to.snapped(Vector3.ONE*.1)])
	set_down(rig,to)
	_edge=to

## After a load: stay where the save says when that is a floor with room. Else the nearest free
## place on the same floor, then a street.
func settle(rig:CharacterBody3D)->bool:
	var at:=feet(rig)
	if not is_instance_valid(body) or not aloft(city,at) or not afoot(rig):return false
	var space:=rig.get_world_3d().direct_space_state
	var who:=walker(rig)
	var skip:=_skip(rig)
	var hit:=_under(space,at,.35,.6,_solid(who),skip)
	if not hit.is_empty() and hit.normal.y>=LEVEL and _roomy(space,hit.position,who,skip,.2):
		if absf(hit.position.y-at.y)>.06:set_down(rig,hit.position)
		return false
	var level:String=city.floor_at(at)
	for reach:float in [.5,.9,1.4,2.,2.8]:
		for i in 8:
			var side:=at+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/8.)*reach
			var foot:=footing(side,.5,1.,.3,who)
			if not foot.is_finite() or city.floor_at(foot)!=level:continue
			# Never through a wall.
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*1.1,foot+Vector3.UP*1.1,1,skip)).is_empty():continue
			set_down(rig,foot)
			return true
	var open_:=nearest(at,who)
	if not open_.is_finite():open_=_harbour(rig)
	if not open_.is_finite():return false
	print("[player] no room at %s in Cloudsdale, put on the street at %s"%[at.snapped(Vector3.ONE*.1),open_.snapped(Vector3.ONE*.1)])
	set_down(rig,open_)
	return true

# ---- saves ----

## What a save made up here needs beside the ordinary position: his place in the city's own frame,
## on a floor also when he sits, sleeps or is just falling. {} when he is not on the city.
static func stamp(who:Node3D,at:Vector3)->Dictionary:
	var owner_:=town(who)
	var rig:=who as CharacterBody3D
	if owner_==null or rig==null or not aloft(owner_,at):return {}
	var part:Node=owner_.part("edges")
	var foot:Vector3=part._keep(rig,at) if part!=null else (at if owner_.floor_at(at)!="" and afoot(rig) else Vector3.INF)
	if not foot.is_finite():return {}
	var p:Vector3=foot-owner_.data.root
	return {"feet":foot,"row":{"local":[p.x,p.y,p.z],"floor":owner_.floor_at(foot)}}

func _keep(rig:CharacterBody3D,at:Vector3)->Vector3:
	var seat:Variant=rig.get("seat")
	var space:=rig.get_world_3d().direct_space_state
	if is_instance_valid(seat):
		var back:Variant=rig.get("_seat_return")
		var out:=EXIT.find_exit(rig,seat,back if back is Vector3 else at,1.7,.3)
		return out if out.is_finite() and out.distance_to(seat.global_position)<4. and _mine(_under(space,out,.3,.5,1|CLOUD,_skip(rig))) else at
	# The floor before his legs: on a pony's back `at` is where she picked him up.
	if _mine(_under(space,at,.4,.8,_solid(walker(rig)),_skip(rig))):return at
	return refuge(rig) if _armed and afoot(rig) else Vector3.INF

## Where such a save puts him now. INF when the city is not in this world any more. A world that is
## just starting restores its save before it has zones, so then the city's own list answers.
static func recall(node:Node,doc:Dictionary,otherwise:Vector3)->Vector3:
	var row:Variant=doc.get(SAVE_KEY)
	if not row is Dictionary or not _numbers(row.get("local"),3):return otherwise
	var list:=_list(node)
	if list.is_empty():return Vector3.INF
	return list.root+Vector3(row.local[0],row.local[1],row.local[2])

static func _list(node:Node)->Dictionary:
	var owner_:=town(node)
	if owner_!=null:return owner_.data
	var registry:GDScript=load("res://world/cloudsdale/city.gd")
	return registry.read(registry.manifest)

static func _numbers(raw:Variant,count:int)->bool:
	return raw is Array and raw.size()==count and raw.all(func(n:Variant)->bool:return typeof(n) in [TYPE_FLOAT,TYPE_INT] and is_finite(float(n)))

## Every save says where the city stood, also one made in the valley: its residents are in it too.
static func mark(who:Node3D,doc:Dictionary,held:Dictionary)->void:
	var row:Dictionary=held.get("row",{})
	var owner_:=town(who)
	if owner_!=null:
		var root:Vector3=owner_.data.root
		row["root"]=[root.x,root.y,root.z]
	if not row.is_empty():doc[SAVE_KEY]=row

## A save from before the city moved has its residents, their plans, the balloon at the harbour and what
## lay on the streets where the city stood then. All of it moves along, to the same street. What was in
## the valley stays. The document itself is not changed.
static func moved(node:Node,doc:Dictionary)->Dictionary:
	var list:=_list(node)
	if list.is_empty():return doc
	var from:=FIRST_ROOT
	var box:=FIRST_AIR
	var row:Variant=doc.get(SAVE_KEY)
	if row is Dictionary and _numbers(row.get("root"),3):
		from=Vector3(row.root[0],row.root[1],row.root[2])
		var air:=_air(list)
		var plan:Rect2=air.box
		box=AABB(Vector3(plan.position.x,air.low-SAGGED,plan.position.y),Vector3(plan.size.x,air.high-air.low+SAGGED+OVERHEAD,plan.size.y))
	var by:Vector3=list.root-from
	if by.length()<.5:return doc
	box.position+=from
	var out:=doc.duplicate()
	for key:Variant in doc:
		if key in PLACELESS or not (doc[key] is Dictionary or doc[key] is Array):continue
		var part:Variant=doc[key].duplicate(true)
		if _carry(part,box,by):out[key]=part
	return out

## Saves write a point as three numbers and a pose as twelve, the point last.
static func _carry(raw:Variant,box:AABB,by:Vector3)->bool:
	var any:=false
	if raw is Dictionary:
		for key:Variant in raw:
			if (raw[key] is Dictionary or raw[key] is Array) and _carry(raw[key],box,by):any=true
	elif raw is Array:
		var last:int=raw.size()-3
		if last in [0,9] and _numbers(raw,last+3):
			if not box.has_point(Vector3(raw[last],raw[last+1],raw[last+2])):return false
			raw[last]+=by.x
			raw[last+1]+=by.y
			raw[last+2]+=by.z
			return true
		for value:Variant in raw:
			if (value is Dictionary or value is Array) and _carry(value,box,by):any=true
	return any

## Behind the loading cover: the streets first, then his feet. False only at shutdown.
static func arrive(game:Node)->bool:
	var owner_:=town(game)
	if owner_==null:return true
	var rig:=mover(game)
	if rig==null or not aloft(owner_,feet(rig)):return true
	var until:=Time.get_ticks_msec()+20000
	while is_instance_valid(owner_) and not owner_.settled() and owner_.manager._defs.has(ZONE) and Time.get_ticks_msec()<until:
		if not await SHUTDOWN.physics_frame(game):return false
	var part:=here(game)
	if part!=null and is_instance_valid(rig):part.settle(rig)
	return true

# ---- ponies and things ----

## A resident with nothing under her hooves whom nobody holds. The crowd's clips have no gravity and
## never ask for support, so in the air of the city she would hang there for good.
static func adrift(pony:CharacterBody3D)->bool:
	var owner_:=town(pony)
	return owner_!=null and aloft(owner_,pony.global_position) and pony.get("rig")==null and pony.sim_tier!=pony.SimTier.HERO \
		and not pony.has_meta("seated") and (pony.posture==null or not pony.posture.active())

## A pony with no floor within reach (pony_support_recovery.gd). True when the city has seen to
## her and the land below must not be asked.
static func keep_up(pony:CharacterBody3D)->bool:
	var owner_:=town(pony)
	if owner_==null or not aloft(owner_,pony.global_position):return false
	# The player's own pony falls on. watch() brings them both back.
	if pony.get("rig")!=null:return true
	# A guest in the basket has its deck, whatever her own feet say.
	if is_instance_valid(pony.get("moving_support")) or pony.has_meta("balloon_passenger"):return true
	if _solid(pony)==1:return _sent_home(pony)
	var part:Node=owner_.part("edges")
	if part==null:
		# Her street is still loading.
		pony.velocity=Vector3.ZERO
		pony._heightmap_supported=true
		return true
	var to:Vector3=part.nearest(pony.global_position,pony)
	if not to.is_finite():return false
	print("[pony] %s had no street under her at %s, set back at %s"%[pony.name,pony.global_position.snapped(Vector3.ONE*.1),to.snapped(Vector3.ONE*.1)])
	pony.reset_motion(Transform3D(pony.global_basis,to+Vector3.UP*.03))
	pony.reset_physics_interpolation()
	var nav:Node=pony.get_node_or_null("Navigator")
	if nav!=null and "path" in nav and "_needs_path" in nav:
		nav.set("path",PackedVector3Array())
		nav.set("_needs_path",true)
	return true

## Cloud never holds a pony without wings. Under the city lies a wilderness, hours on foot from any
## town, so a resident who was set down on it is put in front of her own door instead. Her day goes on
## there. False for somebody without a home: she falls to the land below, as before.
static func _sent_home(pony:CharacterBody3D)->bool:
	# Lifted out of the balloon at the harbour, she hops back in as soon as he lets go of her.
	for ship:Node in pony.get_tree().get_nodes_in_group("hot_air_balloons"):
		var strays:Variant=ship.get("_strays")
		if strays is Dictionary and strays.has(pony) and ship.get("gate_open")==true and (ship as Node3D).global_position.distance_to(pony.global_position)<25.:
			pony.velocity=Vector3.ZERO
			return true
	for people:Node in pony.get_tree().get_nodes_in_group("pony_populations"):
		var live:Dictionary=people.get("live")
		for id:String in live:
			if live[id].get("actor")!=pony:continue
			var door:Vector3=people.home_position(id,true)
			if not door.is_finite() or aloft(town(pony),door):return false
			print("[pony] %s has no wings and fell through the clouds at %s, put down at home at %s"%[pony.name,pony.global_position.snapped(Vector3.ONE*.1),door.snapped(Vector3.ONE*.1)])
			pony.reset_motion(Transform3D(pony.global_basis,door+Vector3.UP*.03))
			pony.reset_physics_interpolation()
			var nav:Node=pony.get_node_or_null("Navigator")
			if nav!=null and nav.has_method("stay"):
				var wandering:bool=nav.wander_enabled
				nav.stay()
				nav.wander_enabled=wandering
			var service:Node=pony.get_tree().get_first_node_in_group("pony_companions")
			if service!=null and service.paired(id):service.withdraw(id,"no_floor")
			if service!=null:service.hint.emit("","Clouds hold only ponies with wings. "+NAMES.display_name(id,id.replace("_"," ").capitalize())+" is back at home.")
			return true
	return false

## Where a flight may end by itself in the city: on a listed floor or on a bank of cloud, never on the
## top of a roof, a shelter or a stall. True everywhere else in the world.
static func landable(who:CharacterBody3D,at:Vector3)->bool:
	var owner_:=town(who)
	if owner_==null or not aloft(owner_,at) or owner_.floor_at(at)!="":return true
	var hit:=_under(who.get_world_3d().direct_space_state,at,.3,.3,1|CLOUD,[who.get_rid()])
	return not hit.is_empty() and hit.collider is CollisionObject3D and ((hit.collider as CollisionObject3D).collision_layer&CLOUD)!=0

## A street for a winged pony who hangs in the air or sits on something she cannot leave. INF
## anywhere else.
static func street(pony:CharacterBody3D)->Vector3:
	var owner_:=town(pony)
	if owner_==null or not aloft(owner_,pony.global_position):return Vector3.INF
	var part:Node=owner_.part("edges")
	return part.nearest(pony.global_position,pony) if part!=null else Vector3.INF

## Where a thing that went over the edge comes to rest: the nearest street, while the city is here.
static func washed_up(node:Node,at:Vector3)->Vector3:
	var owner_:=town(node)
	if owner_==null or not aloft(owner_,at):return Vector3.INF
	var part:Node=owner_.part("edges")
	return part.nearest(at) if part!=null else Vector3.INF
