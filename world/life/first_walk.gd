extends RefCounted
## A record of an optional walk. The active journey belongs to the ordinary
## company executor. Only completed, observable steps survive a reload.
const CHAPTER := "first_walk"
const HALL := "landmark:town_hall"
const MARKET := "landmark:horseville_market"
const VISITOR := "celeste"
const HOUSE := preload("res://world/buildings/house_interior.gd")
const NAMES := preload("res://world/names/names.gd")
const DESTINATIONS := preload("res://world/navigation/place_directory.gd")
var game: Node
var visits: Node
var _facts: Node

func bind(host:Node) -> void:
	game=host
	var company:Node=host.get("companions")
	if is_instance_valid(company) and not company.guided_arrival.is_connected(arrived):
		company.guided_arrival.connect(arrived)
	visits=host.get_node_or_null("PrincessVisits")
	if is_instance_valid(visits) and not visits.welcome_arrival.is_connected(greeted):
		visits.welcome_arrival.connect(greeted)
	var sleep:=host.get_tree().get_first_node_in_group("player_sleep")
	if is_instance_valid(sleep) and sleep.has_signal("woke_in_bed") and not sleep.woke_in_bed.is_connected(_woke):
		sleep.woke_in_bed.connect(_woke)
	_facts=host.get_tree().get_first_node_in_group("mechanics_facts")
	if is_instance_valid(_facts) and not _facts.fact_added.is_connected(_pocket):_facts.fact_added.connect(_pocket)

func _open() -> bool:
	if not is_instance_valid(game) or not game.is_inside_tree():return false
	var context:Node=game.get("world_context")
	if not is_instance_valid(context) or context._read_only or game.get("title_active")==true:return false
	var story:Node=game.get("arrival")
	if not is_instance_valid(story) or story.stage()!="done":return false
	var saves:Node=game.get("saves")
	return is_instance_valid(saves) and saves.ready_to_save and not saves.restoring

func progress() -> Dictionary:
	if not _open():return {}
	var page:Variant=game.world_context.state.get(CHAPTER,{})
	return page.duplicate(true) if page is Dictionary else {}

## One opt-in page of local directions. Looking at it changes no promise,
## claim or clock. It disappears when the walk and household errands are over.
func notebook_hint() -> String:
	if not _open():return ""
	return next_stop(progress(),game.arrival.data)

static func next_stop(page: Dictionary, home: Dictionary) -> String:
	if page.is_empty():return ""
	if str(home.get("home","")).is_empty():
		if home.get("home_permit") is Dictionary:
			return "Use the Empty House sign on a vacant home. Walk inside to settle in."
		if page.has("welcome"):
			return "Ask the Princess or the Mayor for a free house permit."
		if page.has("tour"):
			return "For a daytime introduction, ask your guide to take you to the royal welcome at Town Hall."
		return "Ask a friend to show you around town."
	if not page.has("welcome"):return ""
	if home.get("welcome_address") == home.home and not home.get("furnished",false):
		return "Go inside your new home to collect your supplies."
	if not page.has("income"):
		return "For paid work, turn the shift sign and ring the bell inside the Hayburger."
	if not page.has("purchase"):
		return "Ask a friend to show you the market. Check a price tag before picking anything up."
	if not page.has("rest"):
		return "At home, lie down on your bed and pick a time to wake up."
	return ""

func _mark(key:String, row:Dictionary, message:String, present:Array, address:String="") -> bool:
	if not _open():return false
	var page:=progress()
	if page.has(key):return false
	var clock:Node=game.get_node("/root/TimeOfDay")
	row.day=int(clock.day)
	row.hour=float(clock.hours)
	page[key]=row
	var ctx:Node=game.world_context
	ctx.state[CHAPTER]=page
	ctx._changed()
	ctx.record("first_walk",message,present,present,"first_walk_"+key,address)
	if ctx.has_method("save_soon"):ctx.save_soon()
	return true

func arrived(id:String,actor:Node3D,place:String,purpose:String,departure:Vector3)->void:
	if not _open() or place not in [HALL,MARKET] or not departure.is_finite():return
	var company:Node=game.companions
	if not is_instance_valid(actor) or not actor.is_inside_tree() or company.actor(id)!=actor or not company.paired(id):return
	var camera:Node3D=company.player()
	if not is_instance_valid(camera) or not camera.is_inside_tree() or actor.get("sleeping")==true:return
	if camera.global_position.distance_to(actor.global_position)>6.25:return
	var spot:=DESTINATIONS.find(game.get_tree(),place)
	if spot.is_empty() or not is_instance_valid(spot.get("node")):return
	var at:Vector3=spot.position
	var player:Vector3=camera.global_position
	var party:=actor.global_position
	var room:Node3D=null
	if place==HALL:
		room=spot.node.get_node_or_null("HouseInterior")
		if not is_instance_valid(room):return
		if room.contains(party)!=room.contains(player):return
		if not room.contains(player):at=room.outside()
	if party.distance_to(at)>7. or player.distance_to(at)>7.25:return
	var meters:=Vector2(party.x-departure.x,party.z-departure.z).length()
	var walked:=meters>=2.0
	var pair:=[id,"player"]
	var me:=NAMES.display_name(id,id.replace("_"," ").capitalize())
	if place==MARKET:
		if walked and (purpose=="supplies" or not progress().is_empty()):
			if _mark("market",{"by":id,"place":place},me+" showed Anon the produce market. They reached the stalls together.",pair,place):
				company.hint.emit(id,"Check the tag, then pick up to buy.")
		return
	if walked and (purpose in ["tour","welcome"] or bool(game.arrival.data.get("shelter_explained",false))):
		if _mark("tour",{"by":id,"place":place},me+" and Anon walked to Town Hall together.",pair,place) and purpose!="welcome":
			company.hint.emit(id,"Ask the Mayor about a free house.")
	if purpose!="welcome":return
	if progress().has("welcome"):
		company.hint.emit(id,"Ask the Mayor about a home.")
		return
	var why:String="The welcome is unavailable today."
	if is_instance_valid(visits):why=visits.request_welcome(room,id)
	if not why.is_empty():
		company.hint.emit(id,why)
	else:
		company.hint.emit(id,"The Princess is on her way.")

func greeted(actor:Node3D, room:Node3D) -> void:
	if not _open() or not is_instance_valid(actor) or not is_instance_valid(room):return
	var name:=NAMES.display_name(VISITOR,"the Princess")
	# Her arrival is visible. Only the director can record what she actually said.
	if _mark("welcome",{"by":VISITOR,"place":HALL,"first_home":game.arrival.can_grant_home()},name+" met Anon at Town Hall for a welcome.",[VISITOR,"player"],HALL):
		if game.arrival.can_grant_home():game.companions.hint.emit(VISITOR,"Ask about a free house permit.")

func _pocket(row:Dictionary) -> void:
	if row.get("actor")!="player" and row.get("target")!="player":return
	if not _open() or _facts.context!=game.world_context or progress().is_empty():return
	var number:=int(row.get("amount",0))
	var receipt:={"receipt":str(row.id),"amount":number,"item":str(row.get("item",""))}
	if row.type=="bought" and row.actor=="player" and number>0:
		_mark("purchase",receipt,"Anon bought an item for %d bits."%number,["player"])
	elif row.type=="paid" and row.target=="player" and number>0 and not (row.actor=="town" and row.ref=="reward"):
		_mark("income",receipt,"Anon received %d bits."%number,["player"])
	elif row.actor=="player" and row.type in ["attended","caught","harvested","worked","made"]:
		receipt.kind=row.type
		_mark("activity",receipt,"Anon took part in a local activity.",["player"])

func _woke(hours:float)->void:
	if not _open() or progress().is_empty() or hours<=0.:return
	var eye:Node3D=game.companions.player()
	if not is_instance_valid(eye):return
	var home:Node3D=HOUSE.at(game.get_tree(),eye.global_position)
	if not is_instance_valid(home) or home.place_id()!=game.arrival.data.get("home",""):return
	_mark("rest",{"place":home.place_id(),"hours":hours},"Anon woke at home after %.1f hours of sleep."%hours,["player"],home.place_id())
