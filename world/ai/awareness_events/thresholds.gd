extends RefCounted
## A threshold belongs to a room, never to a camera or a list of visible peers.
## A visit plan gives the traveller a reason to call. Only the resident can
## grant a guest access to a private space, including above a public shop.
const TRAVEL:=preload("res://world/characters/navigation/house_travel.gd")
const TAILOR:=preload("res://world/life/day/actions/tailoring.gd")
const SHOP_HOURS:={"golden_oak":Vector2(8.,19.),"boutique":Vector2(TAILOR.OPEN,TAILOR.CLOSE),
	"sugarcube_bakery":Vector2(6.,21.),"town_hall":Vector2(8.,18.)}
const PLAYER:="player"
const MAX_INVITES:=32
const MAX_DURATION:=180.
var service:Node
var permissions:={}
var hour:=12.
var today:=0
var walk_ins:Array=[]
var meetings:Node
var enabled:=true


func bind(owner:Node)->void:
	service=owner
	update()


func update()->void:
	if not is_instance_valid(service) or not service.is_inside_tree():return
	var tree:=service.get_tree()
	hour=service.hour()
	today=service.day()
	walk_ins=tree.get_nodes_in_group(&"walk_in_interiors")
	if not is_instance_valid(meetings):meetings=tree.get_first_node_in_group(&"appointments")


func resident(id:String,home:Node3D)->bool:
	if not is_instance_valid(home) or id.is_empty() or not home.has_method("place_id"):return false
	var pop:Node=service.game.get("population")
	return is_instance_valid(pop) and pop.get("houses") is Dictionary and pop.houses.get(id,"")==str(home.place_id())


static func urgent(body:Node3D)->bool:
	if not is_instance_valid(body):return false
	var escape:Variant=body.get("water_escape")
	if escape!=null and escape.get("active")==true:return true
	var thrown:Variant=body.get("thrown")
	if thrown!=null and thrown.get("state") in ["airborne","recovering"]:return true
	return body.get_meta("awareness_activity","")=="in_danger"


func friend_of(id:String,other:String)->bool:
	var context:Node=service.game.get("world_context")
	if is_instance_valid(context) and context.get("state") is Dictionary:
		var relationship:Dictionary=context.state.get("relationships",{}).get(id,{}).get(other,{})
		if not relationship.is_empty():
			if float(relationship.get("trust",0.))<-.22 or float(relationship.get("preference",0.))<-.25:return false
			if float(relationship.get("familiarity",0.))>=.2 and float(relationship.get("preference",0.))>=.2:return true
	var life:Node=service.game.get("life")
	if not is_instance_valid(life) or life.get("core")==null:return false
	var people:Dictionary=life.core.state.get("residents",{})
	return float(people.get(id,{}).get("profile",{}).get("friends",{}).get(other,0.))>.05


static func level(home:Node3D,point:Vector3)->String:
	if not is_instance_valid(home):return "street"
	if home.is_in_group(&"walk_in_interiors") and not home.is_in_group(&"house_interiors"):return "floor"
	if home.has_method("awareness_room"):
		var key:Variant=home.awareness_room(point)
		if key is String and not key.is_empty():return key
	var local:=home.to_local(point)
	var plan:Dictionary=home.get_meta("cottage_plan",{})
	if plan.has("loft") and plan.has("reference_scale") and float(plan.reference_scale)>0.:
		var y:float=(local.y-float(home.floor_y))*float(plan.reference_scale)
		if y>=float(plan.loft.height)-.1:return "upper"
	var top:Variant=home.get("loft_y")
	if (top is float or top is int) and top>1.0:
		# Read feet, not ears. A pony on the stairs has not entered the
		# upstairs room yet. Check the landing, not the height of a jump.
		if local.y>=top-.10:
			var interior:Variant=home.get("furniture")
			if interior is Node3D and is_instance_valid(interior) and interior.has_meta("loft_outline"):
				var relative:Vector3=interior.to_local(point)
				if Geometry2D.is_point_in_polygon(Vector2(relative.x,relative.z),interior.get_meta("loft_outline")):return "upper"
			else:return "upper"
		if local.y>.24 and home.get("stair_path") is Array:
			for tread:Vector3 in home.stair_path:
				if local.distance_squared_to(tread)<1.:return "stairs"
	# A walk-in shop or flight of steps can have several floor rectangles
	# for the same room. Additional private wings use the fitted room index.
	if str(home.get("home_kind")) in SHOP_HOURS:return "floor"
	if home.has_method("_room_of") and home.get("floors") is Array and home.floors.size()>1:
		var index:int=home._room_of(point)
		if index>0:return "wing_"+str(index)
	return "floor"


## The walk grid intentionally tests the floor contact band. A pony
## asleep on a mattress, raised on a chair or hovering just above it
## still occupies the same room. Only use the interior's volume after
## first giving true walkable floors (including stacked homes) priority.
static func inside(home:Node3D,point:Vector3)->bool:
	if not is_instance_valid(home):return false
	if home.is_in_group(&"house_interiors") and home.get("_ceiling_y")!=null:return home.contains(point,true)
	return home.contains(point)


func at(body:Node3D,point:Vector3)->Node3D:
	if not is_instance_valid(body) or not point.is_finite():return null
	var nav:=body.get_node_or_null("Navigator")
	var home:Node3D
	var local:Array
	if nav!=null and nav.get("house_travel")!=null and point==body.global_position:
		home=nav.house_travel.here(body)
		if home!=null:return home
		local=nav.house_travel._here_near
	else:
		local=TRAVEL.houses(body.get_tree())
		home=TRAVEL._first_containing(local,point)
		if home!=null:return home
	for house:Node3D in local:
		if house.global_position.distance_squared_to(point)>house._reach_squared():continue
		if house.get("_ceiling_y")!=null and inside(house,point):return house
	for venue:Variant in walk_ins:
		if is_instance_valid(venue) and venue is Node3D and venue.has_method("contains") and venue.contains(point):return venue
	return null


static func room_key(home:Node3D,area:String)->String:
	return str(home.get_instance_id())+"."+area if is_instance_valid(home) else "street"


func mode(home:Node3D,area:String)->String:
	if not is_instance_valid(home):return "street"
	if area not in ["floor","stairs"]:return "private"
	if "business_open" in home:return "public" if home.business_open else "closed"
	var kind:String=str(home.get("home_kind"))
	if SHOP_HOURS.has(kind):
		var hours:Vector2=SHOP_HOURS[kind]
		return "public" if hour>=hours.x and hour<hours.y else "closed"
	if home.is_in_group(&"walk_in_interiors") or kind=="barn":return "public"
	return "private"


func _key(guest:String,home:Node3D,area:String)->String:
	return guest+"@"+room_key(home,area)


## Short lived, by body and address. An invitation to a reading room is
## not an invitation upstairs. Only the way in is shared with a guest
## headed up. Neither friendship nor an appointment in town is a key.
func invite(host:String,guest:String,home:Node3D,area:String,seconds:=90.)->bool:
	var owner:Node3D=service.actor(host)
	var body:Node3D=service.actor(guest) if guest!=PLAYER else service.game.get("player")
	if not enabled or host==guest or not is_instance_valid(body) or not is_instance_valid(owner):return false
	if not resident(host,home) or owner.get("sleeping")==true or not is_finite(seconds) or seconds<=0.:return false
	if not inside(home,owner.global_position) or area!=level(home,owner.global_position):return false
	var key:=_key(guest,home,area)
	expire()
	if not permissions.has(key) and permissions.size()>=MAX_INVITES:return false
	permissions[key]={"host":host,"guest":guest,"owner":weakref(owner),"body":weakref(body),"room":weakref(home),
		"area":area,"until":service.now+minf(seconds,MAX_DURATION),"day":today}
	return true


## Only the issuer of a heard call can admit a guest to the room
## she owns and occupies. Sending somebody to a third party grants
## nothing. Preflight does not mutate permissions or move anybody.
func for_call(issuer:String,guest:String,destination:Node3D,direct:bool)->Dictionary:
	if not enabled or not is_instance_valid(destination):return {}
	var home:=at(destination,destination.global_position)
	if not is_instance_valid(home):return {}
	var area:=level(home,destination.global_position)
	var visitor:Node3D=service.actor(guest)
	var crossed:bool=not is_instance_valid(visitor) or not inside(home,visitor.global_position) or level(home,visitor.global_position)!=area
	if expected(guest,home,area) or resident(guest,home):return {"crossing":crossed}
	if direct and destination==service.actor(issuer) and resident(issuer,home) and area!="stairs" and destination.get("sleeping")!=true:
		return {"host":issuer,"guest":guest,"room":home,"area":area,"owner":destination,"crossing":crossed}
	return {"blocked":not may_enter(guest,home,area),"crossing":crossed}


func grant_call(offer:Dictionary)->bool:
	if not offer.has("host"):return not offer.get("blocked",false)
	if offer.owner!=service.actor(offer.host):return false
	if not invite(offer.host,offer.guest,offer.room,offer.area,120.):return false
	offer.grant_key=_key(offer.guest,offer.room,offer.area)
	offer.grant=permissions[offer.grant_key]
	return true


## A cancelled call can only undo its own short-lived invitation. A
## subsequent invitation for the same address is a distinct dictionary.
func revoke_call(offer:Dictionary)->void:
	if offer.has("grant_key") and is_same(permissions.get(offer.grant_key),offer.get("grant")):
		permissions.erase(offer.grant_key)


func call_still_allowed(guest:String,destination:Node3D)->bool:
	if not enabled:return true
	if not is_instance_valid(destination) or not destination.is_inside_tree():return false
	var home:=at(destination,destination.global_position)
	return may_enter(guest,home,level(home,destination.global_position))


func withdraw(host:String,guest:String)->void:
	for key:String in permissions.keys():
		var info:Dictionary=permissions[key]
		if info.host==host and info.guest==guest:permissions.erase(key)


func _valid(info:Dictionary)->bool:
	if info.is_empty() or info.until<=service.now or info.day!=today:return false
	var owner:Node3D=info.owner.get_ref()
	var body:Node3D=info.body.get_ref()
	var home:Node3D=info.room.get_ref()
	if not is_instance_valid(owner) or not is_instance_valid(body) or not is_instance_valid(home):return false
	if owner!=service.actor(info.host) or owner.get("sleeping")==true or not resident(info.host,home):return false
	if not body.is_inside_tree() or not home.is_inside_tree() or not inside(home,owner.global_position):return false
	if level(home,owner.global_position)!=info.area:return false
	return body==(service.game.get("player") if info.guest==PLAYER else service.actor(info.guest))


func expire()->void:
	for key:String in permissions.keys():
		if not _valid(permissions[key]):permissions.erase(key)


func expected(guest:String,home:Node3D,area:String,host:="")->bool:
	if not enabled or not is_instance_valid(home):return false
	var info:Dictionary=permissions.get(_key(guest,home,area),{})
	if not info.is_empty() and (host.is_empty() or info.host==host) and _valid(info):return true
	# Appointments currently describe a meeting with the player by the
	# front door. It explains the arrival, never a visit to a bedroom.
	if guest!=PLAYER or area!="floor" or host.is_empty() or not resident(host,home):return false
	if not is_instance_valid(meetings) or not meetings.has_method("open_for"):return false
	var row:Dictionary=meetings.open_for(host)
	return not row.is_empty() and row.get("place")==home.place_id() and row.get("day")==today and hour>=float(row.hour)-.75 and hour<float(row.hour)+1.


func may_enter(id:String,home:Node3D,area:String)->bool:
	if not enabled or not is_instance_valid(home) or mode(home,area)=="public" or resident(id,home):return true
	if expected(id,home,area):return true
	if area in ["floor","stairs"]:
		for row:Dictionary in permissions.values():
			if row.guest==id and row.room.get_ref()==home and _valid(row):return true
	return false


func reason(host:String,other:String,home:Node3D,area:String)->String:
	if not is_instance_valid(home):return "passing"
	if resident(other,home):return "returning"
	if expected(other,home,area,host):return "expected"
	var access:=mode(home,area)
	if access=="public":return "customer"
	if not resident(host,home):return "present"
	# If another member of the household authorized entry, no accusation
	# and no disclosure of their arrangements.
	if may_enter(other,home,area):return "present"
	return "after_hours" if access=="closed" else "unexpected"

