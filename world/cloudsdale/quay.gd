extends Node3D
## The balloon harbour. Its bell calls a ride home for somebody without wings or a balloon.
## A resident with wings hears it, comes down beside Anon and carries him to the valley with
## the flight every friend uses (world/vehicles/carrier_journey.gd). By day that is whoever is
## out in the streets and free. When nobody is, one who lives here and is at home comes out:
## she is brought to the harbour through the air from a point nobody is looking at, as the
## princesses arrive for a visit (world/life/princess_visits.gd).
## city.gd opens this part with the zone. Nothing here exists while the city is unreleased.
const KIT:=preload("res://world/express/workshop.gd")
const WAIT:=preload("res://world/shutdown_waits.gd")
const SFX:=preload("res://world/audio/interaction_sounds.gd")
const NAMES:=preload("res://world/names/names.gd")
const HOUSE:=preload("res://world/buildings/house_interior.gd")
const WINGS:=preload("res://world/interiors/horseville/cottage_access.gd")
const REQUEST:=preload("res://world/companions/passenger_request.gd")
const JOURNEY:=preload("res://world/vehicles/carrier_journey.gd")
const KEY:="harbour:bell"
const BELL:="HarbourBell"
const BACK:="HarbourRide"
const FLOOR:=1|1<<18
const LIVES_HERE:="cloudsdale"
## Real seconds she waits beside Anon before she goes back to her own day.
const STAY:=150.
const LEFT:=60.
const COMING:=60.
## Residents asked for one ring.
const TRIES:=5
## A walk this short needs no wings.
const NEAR:=4.
const CROSS:=35.
const SWING:=6.
const REFUSED:={"busy":"She cannot take you right now. Stand beside her on your own feet.",
	"come_closer":"Step closer to her.","no_safe_footing":"Stand on firm floor beside her first.",
	"ride_unavailable":"Nopony can carry you now. The map still takes you home."}
var city:Node3D
var body:Node3D
var carrier:Node3D
var who:=""
## "" quiet, "calling" somepony was asked, "here" she stands beside Anon.
var stage:=""
var seat:StaticBody3D
var last_said:=""
var _held_nav:Node
var _stands_for:=.0
var _turn:=0
var _bell:Node3D
var _pull:Node3D
var _bell_rest:=Transform3D.IDENTITY
var _pull_rest:=Transform3D.IDENTITY
var _pivot:=Vector3.INF
var _axis:=Vector3.RIGHT
var _limit:=16.
var _swung:=INF
var _second:=false


func open(owner_:Node3D,zone_body:Node3D)->void:
	city=owner_
	body=zone_body
	var art:Dictionary=city.places().get("public",{}).get("quay-art",{})
	for row:Dictionary in art.get("handle",[]):
		var grip:=_point(row.pos)
		var stand:=grip
		for home:Dictionary in art.get("home",[]):stand=_point(home.pos)
		# Toward the ringer, so neither the post nor the cleat behind it hides the rope.
		var near:=Vector3(stand.x-grip.x,.0,stand.z-grip.z).limit_length(.12)
		var spot:=KIT.target(self,BELL,grip+near+Vector3.UP*.3,Vector3(.62,1.25,.62))
		spot.set_meta("ai_label","harbour bell")
		break
	_bell=body.find_child("Harbour Bell",true,false) as Node3D
	_pull=body.find_child("Harbour Pull",true,false) as Node3D
	_read_hinge()
	add_to_group("fixed_controls")


func close()->void:
	_turn+=1
	stage=""
	_let_go()


func _exit_tree()->void:
	_turn+=1


func _point(raw:Variant)->Vector3:
	return city.data.root+Vector3(raw[0],raw[1],raw[2])


# ---- the bell ----

## Pivot and axis as the art measured them, in the frame of the two meshes.
func _read_hinge()->void:
	if _bell==null or _bell.get_parent()==null:return
	_bell_rest=_bell.transform
	if _pull!=null:_pull_rest=_pull.transform
	var rows:Variant=_bell.get_parent().get_meta("fittings",[])
	if not rows is Array:return
	for row:Variant in rows:
		if not row is Dictionary or row.get("type")!="bell":continue
		var at:Variant=row.get("position")
		var axes:Variant=row.get("axes")
		if not at is Array or not axes is Array or axes.is_empty():return
		_pivot=Vector3(at[0],at[1],at[2])
		_axis=Vector3(axes[0][0],axes[0][1],axes[0][2]).normalized()
		_limit=float(row.get("angle_limit",_limit))
		return


static func _about(pivot:Vector3,axis:Vector3,angle:float)->Transform3D:
	var turn:=Basis(axis,angle)
	return Transform3D(turn,pivot-turn*pivot)


## The rope hangs from the clapper's eye and swings against the bell.
func _pose(angle:float)->void:
	if not _pivot.is_finite() or not is_instance_valid(_bell):return
	var ring_:=_about(_pivot,_axis,angle)
	_bell.transform=ring_*_bell_rest
	if is_instance_valid(_pull):_pull.transform=ring_*_about(_pivot+Vector3.DOWN*.153,_axis,-1.577*angle)*_pull_rest


func _strike(force:float)->void:
	var at:=global_position
	if is_instance_valid(_bell) and _pivot.is_finite():at=(_bell.get_parent() as Node3D).global_transform*_pivot
	SFX.play_event(self,"rail_bell",{"intensity":force},at)


func _process(delta:float)->void:
	if not is_finite(_swung):return
	_swung+=delta
	if _swung>=SWING:
		_swung=INF
		_pose(.0)
		return
	_pose(deg_to_rad(_limit)*sin(_swung*5.2)*exp(-_swung*.62))
	if not _second and _swung>.62:
		_second=true
		_strike(.55)


func ring()->void:
	_swung=.0
	_second=false
	_strike(.95)


func prompt(key:String,_where:Vector3,_handle:="")->String:
	if key==BELL:return "Ring for a ride home" if stage=="" else "Ring the harbour bell"
	if key==BACK and stage=="here":return "Fly home with "+_name(who)
	return ""


func outline(key:String)->Node:
	return _pull if key==BELL else null


func use_control(key:String,_inventory:Node,_side:String,_where:Vector3,_handle:="")->bool:
	if prompt(key,Vector3.ZERO).is_empty():return false
	if key==BACK:return _board()
	ring()
	if stage=="":_call()
	return true


# ---- who comes ----

func _service()->Node:
	return get_tree().get_first_node_in_group("pony_companions") if is_inside_tree() else null


func _name(id:String)->String:
	return NAMES.display_name(id,id.replace("_"," ").capitalize())


func _say(text:String)->void:
	last_said=text
	var service:=_service()
	if service!=null:service.hint.emit("",text)


func _anger(game:Node,id:String)->float:
	var context:Variant=game.get("world_context")
	var bonds:Variant=context.get("player_bonds") if is_instance_valid(context) else null
	return float(bonds.anger(id)) if is_instance_valid(bonds) and bonds.has_method("anger") else .0


## Everypony who could come, the likeliest first: awake in the streets, then at home in the
## city, then asleep. Somepony who is cross with Anon is asked last. Only ponies with wings
## are ever looked at.
func _crew(service:Node)->Array:
	var game:Node=service.game
	var pop:Node=game.get("population")
	if not is_instance_valid(pop):return []
	var feet:=REQUEST.body_of(game)
	var here:Vector3=feet.global_position if feet!=null else global_position
	var clock:=get_node_or_null("/root/TimeOfDay")
	var day:=int(clock.day) if clock!=null else 0
	var order:Array=[]
	for id:String in pop.config.assignments:
		if not pop.available.has(id) or pop.visiting.has(id) or pop._spawning==id or pop.on_train_trip(id):continue
		if not WINGS._pegasus(self,pop,id):continue
		var actor:Variant=pop.live.get(id,{}).get("actor")
		var rank:=.0
		if is_instance_valid(actor):
			if city.floor_at(actor.global_position)=="" or service.interrupted(id,actor,false,true) or service.occupied(id):continue
			if actor.get("flight")!=null and actor.flight.active():continue
			if actor.has_meta("seating") and actor.get("sleeping")!=true:continue
			rank=actor.global_position.distance_to(here)
			if actor.get("sleeping")==true or HOUSE.at(get_tree(),actor.global_position)!=null:rank+=20000.
		else:
			if pop.residence_region(id)!=LIVES_HERE or pop.is_overnight_visitor(id):continue
			# Not always the same one: the harbour goes round among those who are in.
			rank=10000.+posmod(hash(id+str(day)),1000)
		if _anger(game,id)>=CROSS:rank+=40000.
		order.append([rank,id])
	order.sort()
	return order.map(func(row:Array)->String:return row[1])


func _call()->void:
	var service:=_service()
	if service==null or REQUEST.for_hire(service)==null:
		_say(REFUSED.ride_unavailable)
		return
	stage="calling"
	_turn+=1
	var turn:=_turn
	_say("The bell carries far over the clouds. Somepony will come.")
	var asked:=0
	for id:String in _crew(service):
		if asked>=TRIES:break
		asked+=1
		var came:bool=await _fetch(service,id,turn)
		if turn!=_turn or not is_inside_tree():return
		if came:
			stage="here"
			_stands_for=.0
			_saddle()
			_say(_name(id)+" came for the bell and can fly you home.")
			return
		_let_go()
	stage=""
	_say("Nopony is free to come just now. Ring again in a little while.")


## Brings her to a free place near the bell. False when she could not come.
func _fetch(service:Node,id:String,turn:int)->bool:
	var game:Node=service.game
	var pop:Node=game.population
	var found:Variant=pop.live.get(id,{}).get("actor")
	var from_home:=not is_instance_valid(found)
	if from_home:
		found=await _come_out(game,pop,id,turn)
		if turn!=_turn:return false
	if not is_instance_valid(found) or not _claim(id,found):return false
	var actor:Node3D=found
	if actor.get("sleeping")==true:
		var rest:Node=game.get_node_or_null("NightRest")
		if rest==null or not rest.wake_up(id):return false
	if not await _until(turn,20.,func()->bool:return _ready_to_fly(actor)):return false
	var spot:=_landing(game,actor)
	if not spot.is_finite():return false
	var outdoors:=HOUSE.at(get_tree(),actor.global_position)==null
	var gap:=actor.global_position.distance_to(spot)
	var flying:=false
	if not from_home and outdoors:
		if gap<NEAR:return _face(game)
		flying=actor.request_flight(spot,.0,gap>190.)
	elif from_home or not _seen(game,actor.global_position):
		# Out of her own door and over the roofs. Nobody watches that part.
		var before:=actor.global_transform
		var air:=_air(game,actor,spot)
		if air.is_finite():
			var way:=spot-air
			actor.reset_motion(Transform3D(Basis.looking_at(Vector3(way.x,.0,way.z).normalized(),Vector3.UP),air))
			actor.reset_physics_interpolation()
			flying=actor.request_arrival(spot)
			if not flying:actor.reset_motion(before)
	if not flying:return false
	if not await _until(turn,COMING,func()->bool:return not actor.flight.active()):return false
	return actor.global_position.distance_to(spot)<NEAR and _face(game)


## Waits for a condition, never longer than the limit. False when she, the city or the call is gone.
func _until(turn:int,limit:float,done:Callable)->bool:
	var left:=limit
	while left>.0:
		if turn!=_turn or not is_instance_valid(carrier) or not carrier.is_inside_tree() or carrier.get("_held")==true:return false
		if not is_instance_valid(_held_nav) or _held_nav.reserved_by!=KEY:return false
		if done.call():return true
		if not await WAIT.physics_frame(self):return false
		left-=1./Engine.physics_ticks_per_second
	return false


static func _ready_to_fly(actor:Node3D)->bool:
	if actor.get("sleeping")==true or actor.get("motion_paused")==true:return false
	if str(actor.posture_status().get("requested","stand"))!="stand":actor.request_posture("stand")
	return actor.posture==null or not actor.posture.active()


## A resident who is at home in the city and has no body out in it. The population knows her
## home; the ordinary spawn gives her a street up here.
func _come_out(game:Node,pop:Node,id:String,turn:int)->Node3D:
	pop.visiting[id]=true
	var packed:PackedScene=await _scene(pop,str(pop.available[id]))
	var actor:Node3D
	var feet:=REQUEST.body_of(game)
	if packed!=null and turn==_turn and feet!=null and is_instance_valid(pop) and not pop.live.has(id):
		var view:Node3D=game._find_camera(game.player)
		var behind:=view.global_basis.z if view!=null else Vector3.BACK
		behind=Vector3(behind.x,.0,behind.z).normalized()
		var region:String=pop.residence_region(id)
		actor=await game._spawn_resident(id,region,feet.global_position+behind*70.,packed,"",self)
		if is_instance_valid(actor):
			pop.live[id]={"actor":actor,"region":region}
			if is_instance_valid(pop.life):pop.life.attach(id,actor)
		else:print("[cloudsdale] ",id," could not come to the harbour: ",game.get("spawn_failure"))
	if is_instance_valid(pop):pop.visiting.erase(id)
	return actor if is_instance_valid(actor) else null


## The scene and what its body loads, read in the background as the population does.
func _scene(pop:Node,path:String)->PackedScene:
	var packed:Resource=await _load(path)
	if packed==null or DisplayServer.get_name()=="headless":return packed as PackedScene
	var kept:Array[Resource]=[]
	for piece:String in pop._rig_dependencies(packed):
		if not is_inside_tree() or WAIT.active:return null
		kept.append(await _load(piece))
	return packed as PackedScene


func _load(path:String)->Resource:
	# The dummy renderer cannot take meshes from a loading thread (pony_population.gd).
	if DisplayServer.get_name()=="headless":return ResourceLoader.load(path)
	if ResourceLoader.load_threaded_request(path)!=OK:return null
	while ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if not await WAIT.physics_frame(self):
			# The user left while the resident was loading. This balances
			# the request without handing a late scene to the old harbour.
			ResourceLoader.load_threaded_get(path)
			return null
	return ResourceLoader.load_threaded_get(path)


func _claim(id:String,actor:Node3D)->bool:
	var nav:=actor.get_node_or_null("Navigator")
	if nav==null or not str(nav.reserved_by).is_empty():return false
	nav.reserve(KEY,[KEY])
	nav.stay()
	nav.command_owner=KEY
	carrier=actor
	who=id
	_held_nav=nav
	return true


func _let_go()->void:
	if is_instance_valid(seat):seat.queue_free()
	seat=null
	if is_instance_valid(_held_nav) and _held_nav.reserved_by==KEY:
		_held_nav.face_point=Vector3.INF
		_held_nav.stay()
		if _held_nav.command_owner==KEY:_held_nav.command_owner=""
		_held_nav.release_reservation(KEY)
	_held_nav=null
	carrier=null
	who=""


# ---- where she lands ----

func _seen(game:Node,at:Vector3)->bool:
	var view:=game._find_camera(game.player) as Camera3D
	return view!=null and (view.global_position.distance_to(at)<12. or view.is_position_in_frustum(at+Vector3.UP*.8))


## A free place on this floor, from `near` metres outward. With a pony it is also open to the sky.
func _free(at:Vector3,near:float,apart:Array,actor:CharacterBody3D=null)->Vector3:
	var level:String=city.floor_at(at)
	for step:float in [.0,.9,1.9,3.1,4.5,6.]:
		for i:int in 12:
			var p:=at+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/12.)*(near+step)
			var foot:Vector3=city.deck(p,.55,FLOOR)
			if not foot.is_finite() or city.floor_at(foot)!=level or not city._clear(foot,.6):continue
			if apart.any(func(other:Vector3)->bool:return foot.distance_squared_to(other)<2.25):continue
			if actor!=null:
				if not actor.flight.landing_surface(foot).is_finite() or not actor.flight.clear_segment(foot,foot+Vector3.UP*JOURNEY.HEIGHT,actor.flight.passenger_margin()):continue
			return foot
	return Vector3.INF


func _landing(game:Node,actor:Node3D)->Vector3:
	actor._ensure_flight()
	var feet:=REQUEST.body_of(game)
	if actor.flight==null or feet==null:return Vector3.INF
	var at:=feet.global_position
	var others:Array=[at]
	for other:Variant in game.mares:
		if is_instance_valid(other) and other!=actor and other.global_position.distance_to(at)<20.:others.append(other.global_position)
	# He rang and may have walked on. She comes to him as long as he is on the harbour.
	var home:Dictionary=city.way_home(at)
	if home.is_empty():at=city.arrival().get("front",at)
	elif home.at.distance_to(at)>14.:at=home.at
	return _free(at,2.3,others,actor as CharacterBody3D)


## A start in the open air with a clear glide to the landing, out of Anon's sight when there is one.
func _air(game:Node,actor:Node3D,spot:Vector3)->Vector3:
	var flare:=spot+Vector3.UP*1.5*float(actor.body_scale)
	if not actor.flight.clear_segment(flare,spot):return Vector3.INF
	var second:=Vector3.INF
	for span:Vector2 in [Vector2(52.,30.),Vector2(38.,30.),Vector2(26.,34.)]:
		for i:int in 12:
			var at:=spot+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/12.)*span.x+Vector3.UP*span.y
			if not actor.flight.clear_segment(at,flare):continue
			if not _seen(game,at):return at
			if not second.is_finite():second=at
	return second


## Where a traveller is put down: here, or beside the balloon when it stands on the pad.
func foothold(at:Vector3)->Vector3:
	if city.floor_at(at)=="":return at
	var foot:Vector3=city.deck(at,.4,FLOOR)
	if foot.is_finite() and city._clear(foot,.5):return at
	var free:=_free(at,1.,[])
	return free+Vector3.UP*.05 if free.is_finite() else at


# ---- beside Anon ----

func _face(game:Node)->bool:
	var feet:=REQUEST.body_of(game)
	if feet!=null and is_instance_valid(_held_nav):_held_nav.face_point=feet.global_position+Vector3.UP
	return true


## A touch on her is the "yes, now". It moves with her and never stands in anybody's way.
func _saddle()->void:
	var size:=float(carrier.body_scale)
	seat=KIT.target(self,BACK,carrier.global_position+Vector3.UP*.72*size,Vector3(1.05,1.45,1.65)*size)
	seat.rotation.y=carrier.global_rotation.y


func _physics_process(delta:float)->void:
	if stage!="here":return
	var service:=_service()
	if service==null or not is_instance_valid(carrier) or not carrier.is_inside_tree() or not is_instance_valid(_held_nav) or _held_nav.reserved_by!=KEY or carrier.get("_held")==true:
		_let_go()
		stage=""
		return
	_stands_for+=delta
	var feet:=REQUEST.body_of(service.game)
	if _stands_for>STAY or feet==null or feet.global_position.distance_to(carrier.global_position)>LEFT:
		_say(_name(who)+" went back to her day. The bell calls again whenever you need it.")
		_let_go()
		stage=""
		return
	seat.position=carrier.global_position+Vector3.UP*.72*float(carrier.body_scale)
	seat.rotation.y=carrier.global_rotation.y
	if Engine.get_physics_frames()%30==0:_face(service.game)


func _board()->bool:
	var service:=_service()
	if service==null or not is_instance_valid(carrier):return false
	var actor:=carrier
	var id:=who
	# The ride takes its own hold of her. Two owners at once would refuse it.
	_let_go()
	var answer:String=service.passengers.hire(service,actor,id,"town")
	if answer=="ok":
		stage=""
		return true
	if _claim(id,actor):_saddle()
	else:stage=""
	_say(REFUSED.get(answer,"She cannot take off from here. Walk out from under the roof."))
	return true
