extends RefCounted
## A single rider, named pilot and destination. The player grants the
## trip by asking, the pony accepts with a spoken reply and one block.
## Flight and scheduling remain with the selected transport owner.
const CITY:=preload("res://world/cloudsdale/city.gd")
const SKY:=preload("res://world/cloudsdale/sky_day.gd")
const CHART:=preload("res://world/vehicles/balloon/cruise_chart.gd")
const FORM:=preload("res://world/life/player_form.gd")
const TEXT:=preload("res://world/relationships/relationship_intent.gd")
const WORDS:=preload("res://world/companions/outing_request.gd")
const NAMES:=preload("res://world/names/names.gd")
const PLATFORM:=preload("res://world/vehicles/platform_rider.gd")
const DUTY:="res://world/life/day/actions/fly_balloon.gd"
const GROUP:=&"companion_air_carriers"
const BALLOON:=r"(?:(?:in|on|by|with) (?:your |the |a )?(?:hot[ -]air )?balloon)"
const LEAD:=r"^(?:hey[, ]+|please[, ]+|(?:can|could|will|would) you (?:please )?|would you mind |i'd like you to |i want you to )+"
const MOVE:=r"^(fly|flying|take|taking|carry|carrying|give|giving) me( a (?:ride|lift|balloon ride))? (to|over|above) (?:the )?(.+)$"
const TAIL:=r"(?:,? (?:please|now|thanks|thank you))+$"
const STOP:=r"^(?:stop(?: (?:this|the|our) (?:ride|flight|trip))?|land(?: now| here| as soon as (?:it is |it's )?safe)?|let me (?:off|down)|put me down|take me back|turn (?:back|around)|cancel (?:this|the|our) (?:flight|trip|ride|balloon ride)|don't (?:take off|fly me|carry me)|i (?:want|need) to get (?:down|off))$"
## Nobody walks to a city in the clouds. Once it stands there, plain words are enough for a ride to it,
## and she takes the way she has: the balloon with its pilot, her back with anypony else.
const UP:=r"^(?:(?:fly|flying|take|taking|carry|carrying|bring|bringing) me|(?:let's|let us|can we|could we|shall we|i want to|i'd like to|i would like to) (?:go|fly|travel))(?: up)? to clouds ?dale(?: together| with (?:me|you))?(?: "+BALLOON+")?$"
## Up there home and down mean the valley.
const DOWN:=r"^(?:fly|flying|take|taking|carry|carrying|bring|bringing) me (?:(?:back )?(?:home|down)|(?:back )?(?:down )?to (?:the )?(?:ground|valley|town|ponyville|horseville))(?: again)?$"
## What she is told when she cannot take him up to the city. Clouds hold only ponies with wings.
const CLOUDS:={"no_flight":"You have no wings. You cannot carry anypony up to Cloudsdale, and its clouds would not hold you, so you cannot come along either.",
	"already_there":"You are in Cloudsdale already.",
	"not_friends":"You only carry friends on your back, and you two are not that close yet.",
	"something_overhead":"There is something overhead. Walk out into the open with Anon first."}
## "Your place" is her own home, on the ground or in the clouds.
const PLACES:=preload("res://world/companions/adapters/places.gd")
const HER_HOME:=r"^your (?:own )?(?:place|home|house|cloud(?: ?house| ?home|ominium)?)$"
## A carrier who has not moved for STILL seconds is stuck. She lands where she is. When that brings nobody
## down within SET_DOWN seconds both are put back where they took off. Beside the sky city she waits for it to load.
const STILL:=20.
const STILL_CITY:=50.
const SET_DOWN:=12.
var active:Dictionary={}
# Only the transport owner called on this stack may consume this grant.
# A token copied out of history cannot start another ride.
var _boarding:Dictionary={}


static func _plain(words:String,id:String)->String:
	if words.length()>180 or words.contains("\n") or words.contains("\r"):return ""
	var text:=TEXT.normalize(words,NAMES.display_name(id,id.replace("_"," ").capitalize()))
	if text.is_empty():return ""
	text=WORDS._rx(TAIL).sub(text,"").strip_edges()
	return WORDS._rx(LEAD).sub(text,"").strip_edges()


static func _place(name:String)->String:
	if name in ["canterlot","cantertown"]:return "canterlot"
	if name in ["cloudsdale","clouds dale"]:return "cloudsdale"
	if name in ["town","ponyville","horseville","valley"]:return "town"
	if WORDS._has(name,HER_HOME):return PLACES.OWN_HOME
	for key:String in WORDS.LABELS:
		if WORDS._has(name,"^(?:"+WORDS.LABELS[key]+")$"):return key
	return WORDS.DIRECTORY.CITY.exact(name)


static func read(words:String,id:String)->Dictionary:
	if words.is_empty() or words.length()>180 or id.is_empty():return {}
	var skyward:=SKY.city()!=null and WORDS._has(words.to_lower(),r"\bclouds ?dale\b")
	if not skyward and not WORDS._has(words.to_lower(),r"\b(?:fly|take|carry|give|flying|taking|carrying|giving|lift|ride|back|down|balloon|land|stop|cancel|turn|off)\b"):return {}
	var line:=_plain(words,id)
	if line=="":return {}
	if WORDS._has(line,STOP):return {"stop":true}
	if skyward and WORDS._has(line,UP) and (" me " in line or not _has_wings()):
		return {"to":"cloudsdale","via":"balloon" if _pilots(id) or WORDS._has(line,BALLOON) else "back"}
	if WORDS._has(line,DOWN) and _above():
		if not _pilots(id):return {"to":"town","via":"back"}
		# Her balloon waits at the harbour. She casts off once he stands in the basket, never without him.
		return {"stop":true,"home":true} if _in_basket() else {}
	var via:=""
	# Accept the vehicle before or after a named destination. Removing
	# a second or conflicting means of travel would destroy information.
	for kind:String in ["balloon","back"]:
		var text:=BALLOON if kind=="balloon" else r"(?:on your back|piggyback)"
		var marks:=WORDS._rx(" "+text+"(?= |$)").search_all(line)
		if marks.is_empty():continue
		if marks.size()!=1 or via!="":return {}
		var found:RegExMatch=marks[0]
		if not (line.left(found.get_start()).ends_with(" me") or line.left(found.get_start()).ends_with(" ride") or line.left(found.get_start()).ends_with(" lift") or found.get_end()==line.length() or line.substr(found.get_end())==" and back"):return {}
		via=kind
		line=line.left(found.get_start())+line.substr(found.get_end())
	if via=="balloon" and line in ["give me a ride","take me for a ride","give me a lift","take me up"]:
		return {"to":"town","via":"balloon"}
	if line in ["give me a balloon ride","take me for a balloon ride"] and via=="":
		return {"to":"town","via":"balloon"}
	var trip:=WORDS._rx(MOVE).search(line)
	if trip==null:return {}
	var verb:=trip.get_string(1)
	var ride:=trip.get_string(2)
	if (verb in ["give","giving"])==ride.is_empty():return {}
	if ride==" a balloon ride":
		if via!="":return {}
		via="balloon"
	if via=="":
		if not verb in ["fly","flying"]:return {}
		via="balloon" if skyward and _pilots(id) else "back"
	var place:=trip.get_string(4)
	var returns:=trip.get_string(3)!="to" or place.ends_with(" and back")
	place=place.trim_suffix(" and back")
	var key:=_place(place)
	if key=="":return {}
	if via=="balloon" and not key in ["canterlot","cloudsdale","town"]:return {}
	if returns and key in ["canterlot","cloudsdale"]:key+="_airspace"
	elif returns and key!="town":return {}
	# A destination without a landing is a declined transfer. Never turn
	# it into a sightseeing flight without the passenger asking for one.
	return {"to":key,"via":via}


static func _pilots(id:String)->bool:
	return ResourceLoader.exists(DUTY) and id in (load(DUTY) as Script).get_script_constant_map().get("RIDE_PILOTS",[])


## With wings of his own "let's fly there" is an invitation to fly along, not a request to be carried.
static func _has_wings()->bool:
	var tree:=Engine.get_main_loop() as SceneTree
	return tree!=null and FORM.active(tree).get("race","")=="pegasus"


static func _in_basket()->bool:
	var tree:=Engine.get_main_loop() as SceneTree
	return tree!=null and tree.get_nodes_in_group("hot_air_balloons").any(func(ship:Node)->bool:return ship.has_method("holds_player") and ship.holds_player(ship.get("_player")))


static func _above()->bool:
	var tree:=Engine.get_main_loop() as SceneTree
	var eye:=tree.root.get_camera_3d() if tree!=null else null
	return eye!=null and SKY.aloft(eye.global_position)


## The reason in words she can pass on. For the sky city also the ways that stay open to him.
static func _why(id:String,actor:Node,reason:String,to:String)->String:
	var plain:=reason.replace("_"," ")
	if to=="town" and reason=="not_friends" and _above():
		return CLOUDS.not_friends+" The bell at the harbour calls somepony who flies him down, friend or not."
	if to!="cloudsdale":return plain
	var says:=str(CLOUDS.get(reason,plain))
	var city:=CITY.of(actor)
	var word:Node=city.get("hearsay") if city!=null else null
	if is_instance_valid(word) and not reason in ["already_there","something_overhead","come_closer","busy"]:
		says=(says.trim_suffix(".")+". "+str(word.other_ways(id))).strip_edges()
	return says


static func body_of(game:Node)->CharacterBody3D:
	var rider:Node=game.get("player")
	if not is_instance_valid(rider):return null
	if game.get("xr_active")==true:rider=rider.get_node_or_null("Body")
	return rider as CharacterBody3D


static func _provider(service:Node,via:String)->Node:
	var tree:=service.get_tree()
	if via=="balloon":return tree.get_first_node_in_group("day_runner")
	var carriers:=tree.get_nodes_in_group(GROUP)
	if carriers.size()!=1:return null
	var carrier:Node=carriers[0]
	for method:String in ["passenger_refusal","carry_friend","end_passenger","carrying_friend"]:
		if not carrier.has_method(method):return null
	return carrier


static func _on_foot(rider:CharacterBody3D)->bool:
	return rider.is_inside_tree() and not rider.is_queued_for_deletion() and not is_instance_valid(rider.get("seat")) and rider.get("controls_locked")!=true and PLATFORM.owner_of(rider)==null and not PLATFORM.airborne(rider)


## A transfer needs a floor at the other end. The balloon has one in the clouds and none on the mountain.
static func _lands(actor:Node3D,route:Dictionary)->bool:
	if route.to=="canterlot":return route.via!="balloon"
	if route.to!="cloudsdale":return true
	return CITY.of(actor)!=null if route.via!="balloon" else not CHART.harbour(actor).is_empty()


## The balloon chart for a place: its harbour, or the round trip above it.
static func _chart(to:String)->String:
	return CHART.HARBOUR if to=="cloudsdale" else to.trim_suffix("_airspace")


static func _check(service:Node,id:String,route:Dictionary,actor:Node3D,rider:CharacterBody3D,owner:Node)->String:
	if not service.allowed("abilities") or not service.allowed("places") or not service.awake():return "unavailable"
	if not is_instance_valid(actor) or service.actor(id)!=actor or not is_instance_valid(rider) or rider!=body_of(service.game):return "changed_rider"
	if not _on_foot(rider):return "busy"
	if service.interrupted(id,actor) or service.occupied(id) or service.runs.has(id) or service.offers.has(id) or service.glances.has(id):return "busy"
	if actor.global_position.distance_to(rider.global_position)>3.75:return "come_closer"
	if not _lands(actor,route):return "no_city_landing"
	if route.to=="cloudsdale" and CITY.of(actor).floor_at(rider.global_position)!="":return "already_there"
	if not is_instance_valid(owner) or owner.is_queued_for_deletion() or owner!=_provider(service,route.via):return "ride_unavailable"
	if route.via=="balloon":
		if not ResourceLoader.exists(DUTY) or not owner.has_method("work_command") or not owner.has_method("cancel_work"):return "ride_unavailable"
		return load(DUTY).call("ride_refusal",service.get_tree(),id,_chart(route.to))
	return owner.passenger_refusal(actor,rider,route.to)


func offer(service:Node,t:Dictionary,route:Dictionary,menu:Dictionary)->String:
	t.walk={}
	var actor:Node3D=t.actor.get_ref()
	var rider:=body_of(service.game)
	var owner:=_provider(service,route.via)
	var reason:=_check(service,t.id,route,actor,rider,owner)
	if reason!="":
		t.ride_problem="No safe city landing. A separate request for a flight over the city and back is possible." if reason=="no_city_landing" else _why(t.id,actor,reason,route.to)
		return ". No ride now. "+t.ride_problem
	if service.library.blocks.current(t.id).has("give_ride"):return ". Existing private block with this name. No flight."
	t.touch="give_ride"
	t.passage={"pilot":weakref(actor),"owner":weakref(owner),"rider":weakref(rider),"args":route.duplicate()}
	menu.give_ride={"to":[route.to],"via":[route.via]}
	return ". "+summary(route)


static func summary(route:Dictionary)->String:
	if route.via=="balloon" and route.to=="cloudsdale":return "Walk to the balloon, wait for Anon, fly him to the harbour of Cloudsdale, stay in the basket there and fly him home when he is back."
	if route.via=="balloon":return "Walk to the balloon, wait for Anon, take a round trip over "+route.to.trim_suffix("_airspace")+" and land back at the pad."
	if route.to.ends_with("_airspace"):return "Carry Anon on your back over "+route.to.trim_suffix("_airspace")+" and return. No city landing."
	if route.to==PLACES.OWN_HOME:return "Carry Anon on your back to your own home and land at the door. The trip has not happened yet."
	return "Carry Anon on your back to "+route.to.replace("_"," ")+". The trip has not happened yet."


func accept(service:Node,t:Dictionary,args:Dictionary)->String:
	if t.get("direction",false) or not t.has("passage") or not service.enabled or not service.is_inside_tree():return "permission_revoked"
	var issued:Dictionary=t.passage
	if args!=issued.args or t.actor.get_ref()!=issued.pilot.get_ref():return "permission_revoked"
	var id:String=t.id
	var actor:Node3D=issued.pilot.get_ref()
	var owner:Node=issued.owner.get_ref()
	var rider:CharacterBody3D=issued.rider.get_ref()
	var failure:=_check(service,id,args,actor,rider,owner)
	if not failure.is_empty():
		service.trace(id,"give_ride",failure)
		return failure
	var token:="ride_%d_%d_%d"%[service.get_instance_id(),t.epoch,t.nonce]
	var ok:=false
	if args.via=="balloon":
		var reply:Dictionary=load(DUTY).call("request_ride",service.get_tree(),id,_chart(args.to),token)
		ok=reply.get("status")=="accepted"
	else:
		if not _boarding.is_empty():return "busy"
		ok=_board(service,owner,actor,id,rider,args.to,token,false)
	if ok and args.via=="balloon":
		active[id]={"owner":issued.owner,"actor":issued.pilot,"via":args.via,"token":token}
	service.trace(id,"give_ride",("walking_to_balloon" if args.via=="balloon" else "boarded") if ok else "ride_failed")
	return "ok" if ok else "ride_failed"


func _board(service:Node,owner:Node,actor:Node3D,id:String,rider:CharacterBody3D,to:String,token:String,hired:bool)->bool:
	_boarding={"owner":owner,"actor":actor,"rider":rider,"to":to,"token":token}
	var origin:=rider.global_position
	var view:Node3D=service.player()
	if service.game.get("xr_active")==true and is_instance_valid(view):
		origin=Vector3(view.global_position.x,origin.y,view.global_position.z)
	var feet:=actor.global_position
	var ok:bool=owner.carry_friend(actor,rider,to,token,true) if hired else owner.carry_friend(actor,rider,to,token)
	_boarding.clear()
	if ok:active[id]={"owner":weakref(owner),"actor":weakref(actor),"rider":weakref(rider),"via":"back","to":to,"token":token,"feet":feet,"origin":origin}
	return ok


## A provider that can also be called for a ride, without a friendship behind it.
static func for_hire(service:Node)->Node:
	var owner:=_provider(service,"back")
	return owner if owner!=null and owner.get_method_argument_count("carry_friend")>4 else null


## The ride home that the harbour bell brings. Anon asked with the bell and she came for it,
## so there is no reply to wait for. The flight, its landing and its record are those of any ride.
func hire(service:Node,actor:Node3D,id:String,to:String)->String:
	var rider:=body_of(service.game)
	var owner:=for_hire(service)
	if not is_instance_valid(owner):return "ride_unavailable"
	if not is_instance_valid(rider) or not _on_foot(rider) or not _boarding.is_empty() or ongoing(id):return "busy"
	var failure:String=owner.passenger_refusal(actor,rider,to,true)
	if failure!="":return failure
	var ok:=_board(service,owner,actor,id,rider,to,"ride_%d_bell_%d"%[service.get_instance_id(),Time.get_ticks_msec()],true)
	service.trace(id,"harbour_bell","boarded" if ok else "ride_failed")
	return "ok" if ok else "ride_failed"


func ongoing(id:String)->bool:
	if not active.has(id):return false
	var trip:Dictionary=active[id]
	var owner:Node=trip.owner.get_ref()
	var actor:Node3D=trip.actor.get_ref()
	if is_instance_valid(owner):
		if trip.via=="balloon":
			if not owner.work_command(id,trip.token).is_empty():return true
		elif is_instance_valid(actor) and owner.carrying_friend(actor,trip.token):return true
	active.erase(id)
	return false


## The player is on her back, by a spoken ride or by climbing on.
func aloft(id:String,actor:Node3D)->bool:
	return is_instance_valid(actor) and actor.has_meta("player_rider") or active.get(id,{}).get("via")=="back" and ongoing(id)


## He climbed on her back himself (Pegasus Ride). That ride is flown by the ordinary action tags, so for its
## length she answers in plain talk with those tags. A HoofScript plan would take their place and then be refused.
func steered(id:String,actor:Node3D)->bool:
	return is_instance_valid(actor) and actor.has_meta("player_rider") and not ongoing(id)


## While she carries him the flight is what she does. "land" ends the ride at the next safe floor. Any other
## plan is let go without a word: it is no failure and nothing to try again.
func on_the_way(service:Node,id:String,data:Dictionary)->String:
	var landing:bool=data.get("steps",[]).any(func(item:Variant)->bool:return item is Dictionary and item.get("tool")=="land")
	if landing and cancel(id):
		service.trace(id,"land","ending_ride")
		return "ok"
	service.quietly(id,str(data.get("goal","plan")),"carrying")
	return "carrying"


## No ride may leave the two of them hanging in the air.
func tick(service:Node,delta:float)->void:
	for id:String in active.keys():
		var trip:Dictionary=active[id]
		if trip.via!="back" or not ongoing(id):continue
		var at:Vector3=trip.actor.get_ref().global_position
		if not trip.has("at") or at.distance_to(trip.at)>1.5:
			trip.at=at
			trip.still=0.
			continue
		trip.still+=delta
		if trip.get("ending",false):
			if trip.still<SET_DOWN:continue
			service.quietly(id,"ride","set_down")
			cancel(id,true)
		elif trip.still>=(STILL_CITY if trip.to=="cloudsdale" else STILL):
			service.quietly(id,"ride","stuck_landing")
			trip.ending=true
			trip.still=0.
			cancel(id)


func cancel(id:String,reset:=false)->bool:
	if not ongoing(id):return false
	var trip:Dictionary=active[id]
	var owner:Node=trip.owner.get_ref()
	if trip.via=="balloon":
		# A world that is closing takes the day cards with it.
		if owner.is_inside_tree():owner.cancel_work(id,trip.token)
		active.erase(id)
		return true
	if not owner.end_passenger(trip.actor.get_ref(),trip.token,reset):return false
	if reset or not ongoing(id):active.erase(id)
	return true


func clear()->void:
	_boarding.clear()
	for id:String in active.keys():cancel(id,true)
	active.clear()

func boarding(owner:Node,actor:Node,rider:Node,destination:String,key:String)->bool:
	return not key.is_empty() and _boarding=={"owner":owner,"actor":actor,"rider":rider,"to":destination,"token":key}


func checkpoint(rider:Node,actor:Node,id:String)->Dictionary:
	var trip:Dictionary=active.get(id,{})
	if trip.get("via")!="back" or trip.rider.get_ref()!=rider or trip.actor.get_ref()!=actor or not ongoing(id):return {}
	return {"feet":trip.feet,"origin":trip.origin}


func landed(service:Node,owner:Node,actor:Node,id:String,key:String,result:String)->void:
	var trip:Dictionary=active.get(id,{})
	if trip.get("via")!="back" or trip.owner.get_ref()!=owner or trip.actor.get_ref()!=actor or trip.token!=key:return
	active.erase(id)
	if actor is Node3D:preload("res://world/vehicles/disembarkation.gd").begin(actor)
	service.trace(id,"give_ride","arrived" if result=="arrived" else "interrupted")

