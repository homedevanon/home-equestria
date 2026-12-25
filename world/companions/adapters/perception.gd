extends "res://world/companions/adapter.gd"
## Bounded scene queries for one observer. Walk the owners' registries
## only on a request. Never expose reflection, paths, arbitrary metadata,
## hidden inventories or another pony's private relationships.
const SURFACES := preload("res://world/companions/surface_query.gd")
const EXPR := preload("res://world/companions/expressions.gd")
const FOOD := preload("res://world/food/food_interaction.gd")
const BOOKS := preload("res://world/companions/book_loans.gd")
const ROLES:=preload("res://world/companions/target_roles.gd")
const LANDMARKS:=preload("res://world/companions/landmarks.gd")
const GROUPS := {"landmark":LANDMARKS.GROUP,"seat":"pony_seats","door":"house_doors","food":"world_food","drink":"world_food",
	"book":"shelf_books","pony":"sim_ponies","instrument":"household_harp","bath":"household_bath",
	"wheel":"household_pottery","towel":"household_towel","piano":"household_piano"}
const EVENTS:=preload("res://world/ai/awareness_events/witness_log.gd")
const NEAREST := 32
const TERMS:=preload("res://world/companions/blocks/query_terms.gd")
const NAMED:=preload("res://world/companions/target_roles.gd").NAMED
const STATIONS:=preload("res://world/mechanics/stations/station_choices.gd")
const SIDES := ["left","right","ahead","behind"]
const PROPS:=preload("res://world/companions/visible_properties.gd")
const SURVEY:=preload("res://world/companions/survey.gd")
var journal:=preload("res://world/companions/findings.gd").new()
var _seen_event:={}

var _food_kinds := {}


## Only actual item IDs from the registered food catalogue. Identifiers
## are matched at lookup, never turned into scene names or asset paths.
func bind(owner:Node)->void:
	super(owner)
	journal.service=owner


func _kinds() -> Array:
	var kinds:=GROUPS.keys()+["player","stove","surface","chair","person","event","held_item","furniture","thing"]
	if _food_kinds.is_empty():
		for item:String in FOOD.CATALOG.ids():
			var slug:=str(FOOD.CATALOG.slug(item)).replace("-","_")
			for key:String in [slug,item]:
				if key in kinds or not EXPR.identifier(key):continue
				_food_kinds[key]=slug
	return kinds+STATIONS.TYPES+_food_kinds.keys()


func tools() -> Dictionary:
	return {"guests":{},"eligible":{"guest":"handle"},"survey":{"?kind":SURVEY.TOPICS+SURVEY.OFFER+["held_item","station","animal"],"?within":Vector2(.25,10.)},
		"watch_event":{"event":EVENTS.TYPES,"?seconds":Vector2(1,120)},
		"find":{"kind":_kinds(),"?called":{"open":[]},"?site":"handle","?within":Vector2(.25,10.),"?near":["here","player"],"?side":SIDES,
			"?where":TERMS.STATES+SIDES+EVENTS.TYPES+["trigger"]},
		"find_surface":{"?kind":SURFACES.KINDS,"?mode":["measure"],"?item":"handle","?fit":SURFACES.SIZES.keys(),"?near":["here","window","kitchen"]},
		"inspect":{"target":"handle"},"subject":{"target":"handle"}}


func results() -> Dictionary:
	return {"guests":"list","eligible":"bool","find":"list","find_surface":"handle","subject":"handle","survey":"list","watch_event":"handle"}


func available(_id: String, _pony: Node3D, _personal: bool) -> Dictionary:
	var menu:=tools()
	if not service.allowed("keepsakes"): menu.erase("find_surface")
	var watch:RefCounted=service.get("neighbours")
	if watch==null or not watch.enabled:
		menu.erase("subject")
		menu.erase("watch_event")
	return menu


func observe(id:String,actor:Node3D,_view:RefCounted)->String:
	return journal.describe(id,actor,service.brain!=null and service.brain._collective)


func restore(_raw:Dictionary)->void:
	journal.observers.clear()
	_seen_event.clear()


static func _point(node:Node3D,kind:String)->Vector3:
	match kind:
		"pony": return node.listen_point() if node.has_method("listen_point") else node.global_position+Vector3.UP*.75
		"door","stove","bath","instrument","piano","wheel","landmark":return node.global_position+Vector3.UP*.75
		"furniture":return node.global_position+Vector3.UP*.37
		"food","seat","towel":return node.global_position+Vector3.UP*.09
	return node.global_position


static func _visible(pony: Node3D, node: Node3D, kind: String, within := 10.) -> bool:
	if node==pony or not is_instance_valid(node) or not node.is_inside_tree() or not node.is_visible_in_tree() or node.is_queued_for_deletion():return false
	var eye:Vector3=pony.listen_point() if pony.has_method("listen_point") else pony.global_position+Vector3.UP*.84
	var point:=_point(node,kind)
	if not eye.is_finite() or not point.is_finite() or absf(point.y-eye.y)>2.2 or eye.distance_squared_to(point)>within*within:return false
	var q:=PhysicsRayQueryParameters3D.create(eye,point,1)
	if pony is CollisionObject3D:q.exclude=[pony.get_rid()]
	var hit:=pony.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.collider==node or node.is_ancestor_of(hit.collider) or hit.position.distance_to(point)<.07


## Only a currently visible person. No turning a remembered name,
## room event, profile, or replaced actor into a live target.
func visible_person(actor:Node3D,info:Dictionary)->bool:
	if info.get("kind") not in ["player","pony"] or not is_instance_valid(info.get("node")):return false
	var other:Node3D=info.node
	if info.kind=="player":return visible_anchor(actor,other)
	var id:String=service.controls.resident(other)
	return not id.is_empty() and service.actor(id)==other and _visible(actor,other,"pony")


func visible_anchor(actor:Node3D,focus:Node3D)->bool:
	return focus==service.player() and _visible(actor,focus,"player")


## The exact observation must still be a visible physical target. A
## choice, shipment, sound, place name or offscreen promise is not one.
func visible_focus(run:RefCounted,info:Dictionary)->bool:
	var kind:String=info.get("kind","")
	if kind in ["player","pony"]:return visible_person(run.actor,info)
	if kind in ["","choice","event","batch","site","place"] or not is_instance_valid(info.get("node")):return false
	if not info.node is Node3D or not _visible(run.actor,info.node,kind):return false
	if kind in GROUPS and not info.node.is_in_group(GROUPS[kind]):return false
	return _detail(run,info).get("visible",false)==true


func _detail(run: RefCounted, info: Dictionary) -> Dictionary:
	if info.is_empty() or not info.node is Node3D:return {}
	if info.kind=="site":return service.promises.report_site(run,info)
	if info.kind in STATIONS.TYPES+["choice"]:
		return service.adapters.stations.report(run,info) if service.allowed("stations") else {}
	if info.kind=="event":
		var row:=_event(run,info)
		if row.is_empty():return {}
		var subject:Node3D=service.neighbours.visible_subject(run.id,run.actor,row)
		return service.neighbours.book.report(row,is_instance_valid(subject))
	var actor:Node3D=run.actor
	var node:Node3D=info.node
	var kind:String=info.kind
	if kind in ["surface","measurement"]:return SURFACES.inspect(run,info)
	if kind=="loan":
		if not service.allowed("reading") or not service.adapters.reading.cover.matches(run,info):return {}
		if info.data.placed and not _visible(actor,node,kind):return {}
		var receipt:Dictionary=service.adapters.reading.copies.loan(run.id)
		var owner:="library" if str(receipt.shelf).begins_with("golden_oak:") else "home"
		return {"kind":"book","owner":owner,"borrowed":true,"held":not info.data.placed,
			"state":"placed" if info.data.placed else "carried","visible":true,
			"distance":snappedf(actor.global_position.distance_to(node.global_position),.1)}
	if kind=="vase" and node==actor and service.allowed("keepsakes"):
		var row:Dictionary=service.adapters.keepsakes.display.entry(run.id,info.data.get("serial",""))
		if row.is_empty() or row.get("id")!=info.data.get("item"):return {}
		var carrying:bool=service.adapters.keepsakes.display.held.get(run.id)==row.id
		return {"kind":"vase","owner":"self","mine":true,"held":carrying,"state":"held" if carrying else "displayed" if row.has("pose") else "stored"}
	if not _visible(actor,node,kind):return {}
	if info.data.has("at") and not node.global_position.is_equal_approx(info.data.at):return {}
	var offset:=node.global_position-actor.global_position
	var d:=offset.length()
	var side:=offset.dot(actor.global_basis.x.normalized())
	var report:={"kind":kind,"visible":true,"distance":snappedf(d,.1),"reachable":d<2.,
		"side":"left" if side<-.35 else "right" if side>.35 else "ahead" if offset.dot(actor.global_basis.z)<0. else "behind"}
	match kind:
		"seat":
			if not service.allowed("places") or service.adapters.places._host()==null:return {}
			report.free=service.adapters.places._free(node,actor) and service.adapters.places._headroom(node)
			report.occupied=node.has_meta("occupant") and is_instance_valid(node.get_meta("occupant"))
			report.paired=info.data.has("other") and is_instance_valid(info.data.other.get_ref())
			if report.paired and not service.adapters.places._free(info.data.other.get_ref(),actor):report.free=false
			report.type="floor" if node.get_meta("floor_sit",false) else "chair"
		"player":
			if node!=service.player():return {}
			report.awake=service.awake()
			PROPS.describe_player(service,actor,node,self,report)
		"held_item":
			var same:=false
			for part:Dictionary in PROPS.held(service,actor,self,service.player()):
				if part.node==node and part.data==info.data:same=true
			if not same:return {}
			report.held=true
			report.holder="player"
			report.type=info.data.type
			report.hand=info.data.hand
		"landmark":
			var label:=LANDMARKS.label(node)
			if label=="" or info.data.get("type")!=label:return {}
			report.type=label
		"furniture":
			var type:=SURVEY.furnishing(node)
			if type.is_empty() or type!=info.data.get("type"):return {}
			report.type=type
			var house:Node3D=service.home(run.id)
			if is_instance_valid(house) and house.is_ancestor_of(node):report.owner="home"
		"door":
			if not node.has_method("opening_angle"): return {}
			report.open=absf(node.opening_angle())>.3
			report.held=is_instance_valid(node.get("holder"))
			report.free=not report.held
			if node.get("locked") is bool:report.locked=node.locked
			report.state="open" if report.open else "shut"
		"book","copy":
			if not service.allowed("reading") or not service.adapters.reading.copies._access(run.id,node) or not service.adapters.reading.copies.valid(node,info.data):return {}
			report.kind="book"
			report.free=true
			report.open=node.get_meta("display_open",false)==true
			report.owner="library" if str(info.data.shelf).begins_with("golden_oak:") else "home"
		"food":
			var item:=str(node.get_meta("item_id",""))
			if not FOOD.has(item) or item!=info.data.get("item") or not node.is_in_group("world_food"):return {}
			report.type=FOOD.CATALOG.slug(item).replace("-","_")
			report.edible=FOOD.CATALOG.can_consume(item)
			report.drink=FOOD.is_drink(item)
			report.empty=FOOD.CATALOG.is_empty_container(item)
			report.for_sale=node.get_meta("food_for_sale",false)==true
			report.bites=int(node.get_meta("food_bites",0))
			report.held=node.has_meta("token")
			if report.for_sale:
				report.owner="shop"
				report.price=FOOD.CATALOG.price_bits(item)
				var ui:Node=game.get("inventory")
				if is_instance_valid(ui) and is_instance_valid(game.get("mechanics")):
					report.price=FOOD.MARKET.live_price(ui,FOOD._display_id(node),item,report.price)
			elif report.held:
				var inventory:Node=game.get("inventory")
				if is_instance_valid(inventory) and inventory.get("held") is Dictionary and node in inventory.held.values():
					report.holder="player"
		"pony":
			var who:String=service.controls.resident(node)
			if EXPR.identifier(who):report.who=who
			var home:Node3D=service.neighbours.access.at(node,node.global_position) if node is CharacterBody3D else null
			var activity:String=service.neighbours._activity(who,node,home)
			if not activity.is_empty():report.activity=activity
			report.awake=node.get("sleeping")!=true
			report.held=node.get("_held")==true
			report.state="seated" if node.has_meta("seated") else "resting" if not report.awake else "moving" if float(node.get("actual_speed") if node.get("actual_speed")!=null else 0.)>.1 else "still"
		"stove":
			if not service.allowed("kitchen") or service.adapters.kitchen._stove(run.id,actor)!=node:return {}
			report.free=not node.has_meta("companion_pan")
			report.occupied=not report.free
		"held_vase":
			if not service.allowed("keepsakes"):return {}
			var current:Dictionary=service.adapters.keepsakes._held(run.id,actor)
			if current.get("body")!=node or current.get("token")!=info.data.get("token"):return {}
			report.held=true
			report.owner="player"
	return report


func _candidates(run:RefCounted,kind:String,centre:Vector3,limit:float)->Array:
	var ranked: Array=[]
	var group:String=GROUPS.get(kind,"")
	var nodes: Array=[]
	if kind=="player": nodes=[service.player()]
	elif kind=="stove" and service.allowed("kitchen"):nodes=[service.adapters.kitchen._stove(run.id,run.actor)]
	elif kind=="furniture":
		for category:String in ["house_furniture","companion_surfaces"]:
			nodes.append_array(service.get_tree().get_nodes_in_group(category))
	elif not group.is_empty(): nodes=service.get_tree().get_nodes_in_group(group)
	var cutoff:=limit*limit
	for node in nodes:
		if not is_instance_valid(node) or not node is Node3D or node==run.actor or not node.is_inside_tree():continue
		var d:float=node.global_position.distance_squared_to(centre)
		if d>cutoff: continue
		if kind=="drink" and not FOOD.is_drink(str(node.get_meta("item_id",""))):continue
		var i:=ranked.size()
		while i>0 and ranked[i-1].distance>d:i-=1
		if i>=NEAREST:continue
		ranked.insert(i,{"node":node,"distance":d})
		if ranked.size()>NEAREST:ranked.pop_back()
		if ranked.size()==NEAREST:cutoff=ranked[-1].distance
	return ranked


func _candidate(run: RefCounted, node: Node3D, kind: String) -> Dictionary:
	var data:Dictionary={}
	if not _visible(run.actor,node,kind):return {}
	match kind:
		"landmark":
			var label:=LANDMARKS.label(node)
			if label=="":return {}
			data={"at":node.global_position,"type":label}
		"furniture":
			var type:=SURVEY.furnishing(node)
			if type=="":return {}
			data={"type":type,"at":node.global_position}
		"seat":
			if not service.allowed("places"):return {}
			var seats:Node=service.adapters.places._host()
			if seats==null or node not in seats.seats or node.has_meta("bed") or node.has_meta("express_seat"):return {}
			data={"at":node.global_position,"front":seats._front(node)}
		"door":
			if not service.allowed("places") or not node.has_method("request_passage") or not node.has_method("opening_angle"):return {}
			var parent:=node.get_parent_node_3d()
			if parent==null:return {}
			var normal:=parent.global_basis.z.normalized()
			var at:=node.global_position
			var side:=signf((run.actor.global_position-at).dot(normal))
			data={"normal":normal,"front":at+normal*side*.82,"at":at}
		"book":
			if not service.allowed("reading"):return {}
			var copies:RefCounted=service.adapters.reading.copies
			var item:=str(node.get_meta("item_id",""))
			if not copies._access(run.id,node) or not BOOKS.listed(node,item):return {}
			var front:Vector3=copies.stance(node,run.actor)
			if not front.is_finite():return {}
			data={"item":item,"front":front,"at":node.global_position,"shelf":str(node.get_meta("shelf_key","")),"generation":int(node.get_meta("shelf_generation",0))}
			kind="copy"
		"food":data.item=str(node.get_meta("item_id",""))
	if kind in ROLES.PROPS and service.allowed("stations"):
		var registration:Dictionary=service.adapters.stations.attachment(run,node)
		if not registration.is_empty():data.interaction=registration
	return {"node":node,"kind":kind,"data":data}


## Local, present occupants of the shared floor. Exclude the observer,
## private rooms on another storey, unloaded bodies and the street.
## No search calls a waking method. The player counts once at their feet.
## One household query. Revalidation returns identities without minting
## new handles. Both ordinary and guest queries require current sight.
func _people(run:RefCounted,args:Dictionary,guests:=false,identify:=false)->Dictionary:
	var where:String=args.get("where","")
	if where not in ["","awake"] or args.get("near","here") not in ["here","home"]:return fail("bad_arguments")
	var home:Node3D=service.home(run.id)
	if not is_instance_valid(home) or not home.has_method("contains") or not home.contains(run.actor.global_position+Vector3.UP*.1):return fail("away")
	var people:=[]
	var player:Node3D=service.player()
	var limit:float=args.get("within",INF)
	var present:={}
	var population:Node=game.get("population")
	if not is_instance_valid(population) or not population.get("live") is Dictionary:return fail("unavailable")
	var bodies:={}
	if is_instance_valid(player):bodies[player]="player"
	for id in population.live:
		if not id is String or id==run.id:continue
		var member:Node3D=service.actor(id)
		if is_instance_valid(member) and not bodies.has(member):bodies[member]=id
	for other:Node3D in bodies:
		if not is_instance_valid(other) or not other.is_inside_tree() or other==run.actor or other.is_queued_for_deletion() or present.has(other):continue
		present[other]=true
		var feet:=other.global_position
		if other==player:
			var body:Node3D=game.get("player")
			if is_instance_valid(body) and body!=player:feet.y=body.global_position.y
			elif player is Camera3D or player==body:feet.y-=1.5
			if where=="awake" and not service.awake():continue
		elif where=="awake" and other.get("sleeping")!=false:continue
		if absf(feet.y-run.actor.global_position.y)>1.12 or not home.contains(feet+Vector3.UP*.1):continue
		if feet.distance_to(run.actor.global_position)>limit:continue
		var kind:="player" if other==player else "pony"
		if not _visible(run.actor,other,kind):continue
		if people.size()>=VIEW.LIMIT:return fail("too_many")
		if identify:
			people.append([bodies[other],other.get_instance_id()])
			continue
		var ref:String=run.view.issue(kind,other,{"guest":bodies[other]} if guests else {})
		if ref.is_empty():return fail("limit")
		people.append(ref)
	return ok(people,"people_"+str(people.size()))


## Check the entire set for a group cook. Someone leaving and someone
## else entering is a change even when the count remains the same.
func current_guests(run:RefCounted,refs:Array,entire:bool)->bool:
	if refs.is_empty() or refs.size()>VIEW.LIMIT or not service.allowed("perception"):return false
	var now:=_people(run,{"where":"awake"},true,true)
	if now.status!="ok" or entire and now.value.size()!=refs.size():return false
	for ref:Variant in refs:
		if not ref is String:return false
		var person:Dictionary=run.view.resolve(ref)
		if person.is_empty() or not person.data.has("guest"):return false
		var row:=[person.data.guest,person.node.get_instance_id()]
		if row not in now.value:return false
		now.value.erase(row)
	return true


## Event handles point to this observer. Only subject() can produce a
## usable actor handle, and only after checking sight again at that moment.
func _event(run:RefCounted,info:Dictionary)->Dictionary:
	if info.is_empty() or info.node!=run.actor or info.data.get("owner")!=run.id:return {}
	if not service.neighbours.enabled:return {}
	return service.neighbours.book.lookup(run.id,run.actor,info.data.serial)


func _events(run:RefCounted,args:Dictionary)->Dictionary:
	if args.get("near","here")!="here" or args.has("within"):return fail("bad_arguments")
	var match_kind:String=args.get("where","")
	if match_kind=="trigger":
		if not service.neighbours.enabled or run.get("stimulus")==null or run.stimulus<=0:return fail("none_seen")
		var specific:Dictionary=service.neighbours.book.lookup(run.id,run.actor,run.stimulus)
		if specific.is_empty():return fail("target_changed")
		var ref:String=run.view.issue("event",run.actor,{"owner":run.id,"serial":specific.serial})
		if ref.is_empty():return fail("limit")
		return ok([ref],"observed_"+str(specific.kind))
	if not match_kind.is_empty() and not match_kind in EVENTS.TYPES:return fail("bad_arguments")
	var found:=[]
	if service.neighbours.enabled:
		for row:Dictionary in service.neighbours.book.recent(run.id,run.actor):
			if match_kind!="" and row.kind!=match_kind:continue
			var token:String=run.view.issue("event",run.actor,{"owner":run.id,"serial":row.serial})
			if token.is_empty():return fail("limit")
			found.append(token)
	return ok(found,"recent" if not found.is_empty() else "none_seen")


static func _matches(details:Dictionary,where:String,side:String)->bool:
	if not side.is_empty() and details.get("side")!=side:return false
	if where in SIDES:return details.get("side")==where
	return where.is_empty() or details.get(where)==true


static func _called(details:Dictionary,word:String)->bool:
	if word.is_empty():return true
	if details.get("kind")=="landmark":word=LANDMARKS.ALIASES.get(word,word)
	return ["kind","type","item","name"].any(func(k:String)->bool:return details.get(k) is String and EXPR.same(details[k],word))


## Every match passes the same sight, range and permission checks as a
## search by kind. A name nothing visible has is simply not found.
func _by_name(run:RefCounted,args:Dictionary)->Dictionary:
	var centre:Node3D=service.player() if args.get("near")=="player" else run.actor
	if centre==null or not args.has("called"):return fail("bad_arguments")
	var found:=[]
	for source:String in NAMED:
		var query:=args.duplicate()
		query.kind=source
		var part:=_find(run,query)
		if part.status!="ok":continue
		for tag:String in part.value:
			var info:Dictionary=run.view.resolve(tag)
			if not info.is_empty():found.append([info.node.global_position.distance_to(centre.global_position),tag])
	found.sort_custom(func(a:Array,b:Array)->bool:return a[0]<b[0])
	return ok(found.slice(0,VIEW.LIMIT).map(func(x:Array)->String:return x[1]),"found" if not found.is_empty() else "none_seen")


func _find(run: RefCounted, args: Dictionary) -> Dictionary:
	var kind:String=args.kind
	if kind=="thing":return _by_name(run,args)
	var called:String=args.get("called","")
	var side:String=args.get("side","")
	if side!="" and (kind in ["event","person"] or args.get("where","") in SIDES):return fail("bad_arguments")
	if kind=="event":return _events(run,args)
	if args.get("where","") in EVENTS.TYPES:return fail("bad_arguments")
	if kind=="person":return _people(run,args)
	var subtype:String=_food_kinds.get(kind,"")
	if not subtype.is_empty():kind="food"
	if kind=="chair":kind="seat"
	var where:String=args.get("where","")
	var limit:float=args.get("within",6.)
	var centre:Node3D=service.player() if args.get("near")=="player" else run.actor
	if centre==null:return fail("target_changed")
	var tags: Array=[]
	if kind in STATIONS.TYPES:
		if not service.allowed("stations"):return fail("unavailable")
		var scope:Dictionary=run.view.resolve(args.site,"site") if args.has("site") else {}
		if (args.has("site") or run.origin=="promise") and scope.is_empty():return fail("permission_revoked")
		for item:Dictionary in service.adapters.stations.nearby(run,kind,centre.global_position,limit,scope):
			if (where!="" or side!="" or called!="") and not (_matches(_detail(run,item),where,side) and _called(_detail(run,item),called)):continue
			var tag:String=run.view.issue(item.kind,item.node,item.data)
			if tag=="":return fail("limit")
			tags.append(tag)
		if run.origin=="promise" and tags.is_empty():service.promises.missing(run,kind)
	elif kind=="held_item":
		for item:Dictionary in PROPS.held(service,run.actor,self,service.player()):
			if item.node.global_position.distance_to(centre.global_position)>limit:continue
			if (where!="" or side!="" or called!="") and not (_matches(_detail(run,item),where,side) and _called(_detail(run,item),called)):continue
			var tag:String=run.view.issue(item.kind,item.node,item.data)
			if tag.is_empty():return fail("limit")
			tags.append(tag)
	elif kind=="surface":
		var found:Dictionary=SURFACES.query(run,{},true)
		for tag:String in found.get("handles",[]):
			var info:Dictionary=run.view.resolve(tag)
			if not info.is_empty() and centre.global_position.distance_to(info.data.top)<=limit and (where.is_empty() and side.is_empty() or _matches(_detail(run,info),where,side)):tags.append(tag)
	else:
		for row:Dictionary in _candidates(run,kind,centre.global_position,limit):
			var info:=_candidate(run,row.node,"food" if kind=="drink" else kind)
			if info.is_empty():continue
			if not where.is_empty() or not side.is_empty() or not subtype.is_empty() or called!="" or args.kind=="chair":
				var details:=_detail(run,info)
				if not _called(details,called):continue
				if not subtype.is_empty() and subtype!=details.get("type"):continue
				if args.kind=="chair" and details.get("type")!="chair":continue
				if not _matches(details,where,side):continue
			var tag:String=run.view.issue(info.kind,row.node,info.data)
			if tag.is_empty():return fail("limit")
			tags.append(tag)
			if tags.size()>=VIEW.LIMIT:break
	return ok(tags,"found" if not tags.is_empty() else "none_seen")


## Read a safe packet into both the current typed report and this
## observer's short memory. Reporting never takes a world lease.
func finding(run:RefCounted,info:Dictionary)->Dictionary:
	var observed:=_detail(run,info)
	if observed.is_empty():return {}
	if run.origin=="promise" and observed.get("kind")=="water_source" and observed.get("available")==false:run.findings.dry_pump=true
	PROPS.actions(service,info.kind,observed)
	if info.kind=="furniture" and service.handlers.get("find_surface")==self and service.allowed("perception") and SURFACES.can_measure(run.actor,info.node,observed.type):
		observed.affords="find_surface"
	var safe:=EXPR.project("",observed)
	safe.erase("ref")
	return journal.record(run,info,safe)


func _listen(run:RefCounted,op:Dictionary)->Dictionary:
	if not service.neighbours.enabled or run.actor.get("sleeping")==true:return fail("unavailable")
	var book:RefCounted=service.neighbours.book
	if book._serial==op.cursor:return pending()
	for row:Dictionary in book.recent(run.id,run.actor):
		if row.serial<=op.cursor or row.kind!=op.args.event or row.serial<=int(_seen_event.get(run.id,0)):continue
		var ref:String=run.view.issue("event",run.actor,{"owner":run.id,"serial":row.serial})
		if ref.is_empty():return fail("limit")
		_seen_event[run.id]=row.serial
		if _seen_event.size()>64:_seen_event.erase(_seen_event.keys().front())
		return ok(ref,"observed_"+str(row.kind))
	op.cursor=book._serial
	return pending()


func poll(run:RefCounted,op:Dictionary)->Dictionary:
	if op.tool=="watch_event":return _listen(run,op)
	return fail("unavailable")


func start(run:RefCounted,op:Dictionary)->Dictionary:
	if op.tool=="guests":return _people(run,{"where":"awake"},true)
	if op.tool=="eligible":return ok(current_guests(run,[op.args.guest],false),"checked")
	if op.tool=="survey":return SURVEY.around(self,run,op.args)
	if op.tool=="watch_event":
		op.cursor=service.neighbours.book._serial
		op.deadline=service.now+float(op.args.get("seconds",15.))
		return _listen(run,op)
	if op.tool=="find":
		var result:=_find(run,op.args)
		# A read-only search is already an observation. Publish only
		# the slice actually selected, through the ordinary sight,
		# redaction, change tracking and observer-specific size bounds.
		if run.observing and result.get("status")=="ok" and result.get("value") is Array:
			for ref:String in result.value:
				var info:Dictionary=run.view.resolve(ref)
				if not info.is_empty():finding(run,info)
				if op.get("nearest",false):break
		return result
	if op.tool=="find_surface":
		if op.args.has("fit") and op.args.has("item"):return fail("bad_arguments")
		var found:=SURFACES.query(run,op.args,false)
		var choices:Array=found.get("handles",[])
		if choices.is_empty():return fail(found.reason)
		# Asking for an explicit measurement already produced a finding,
		# even if the program never binds it to a name or moves an item.
		if run.observing and op.args.get("mode")=="measure":
			finding(run,run.view.resolve(choices[0]))
		return ok(choices[0],found.reason)
	if op.tool=="subject":
		var event:=_event(run,run.view.resolve(op.args.target,"event"))
		var who:Node3D=service.neighbours.visible_subject(run.id,run.actor,event)
		if not is_instance_valid(who):return fail("out_of_sight")
		var result:String=run.view.issue("player" if event.other=="player" else "pony",who)
		return fail("limit") if result.is_empty() else ok(result,"seen")
	if op.tool!="inspect":return fail("unavailable")
	var info:Dictionary=run.view.resolve(op.args.target)
	if info.is_empty():return fail("target_changed")
	if op.get("listed",false):
		if info.kind!="choice" or not service.allowed("stations"):return fail("permission_revoked")
		if not info.data.has("listed"):return fail("target_changed")
		var saved:=ok(op.args.target,"listed_choice")
		saved.report=EXPR.project(op.args.target,info.data.listed)
		return saved
	var report:=finding(run,info)
	if report.is_empty():return fail("out_of_sight")
	var safe:=EXPR.project(op.args.target,report)
	var answer:=ok(op.args.target,"observed_"+str(info.kind))
	answer.report=safe
	return answer
