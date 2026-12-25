extends Node
## A small set of shared local plans, tied to DayRunner and the same
## station clock as farm growth. This runner never drives a body directly.
const R := preload("res://world/life/district/roster.gd")
const BOOK := preload("res://world/life/district/day_book.gd")
const FOOD := preload("res://world/life/district/supplies.gd")
const COUNTER := preload("res://world/shop/counter_stand.gd")
const STAFF := preload("res://world/life/day/actions/spa_duty.gd")
const NIGHT := preload("res://world/life/night_rest.gd")
const ESSENCE := preload("res://world/life/essence.gd")
const NAMES := preload("res://world/names/names.gd")
const CHILDREN := preload("res://world/population/pony_population_config.gd").FILLIES
const VIEW := preload("res://world/companions/observations.gd")
const PLACES := preload("res://world/navigation/place_directory.gd")
const TASK := {"delivery":"bring produce to Sugarcube Corner","shift":"open the bakery counter",
	"lunch":"meet a friend for lunch at Sugarcube Corner","prepare":"get the tasting ready for afternoon tea",
	"tea":"meet friends for afternoon tea at Sugarcube Corner","errand":"pick up fresh produce at the market",
	"browse":"take a stroll through the market with a friend"}
const ROLE_SHOPS := {"grower":"sweet-apple-acres:farm:cider","baker":"horseville:sugarcube:bakery"}
const ANNOUNCE := ["shift","delivery","prepare"]
var runner: Node
var game: Node
var service: Node
var context: Node
var cafe: Node3D
var room: Node3D
var seating: Node
var table: Node3D
var roles := {}
var menu := {}
var _epoch := -1
var _day := -1
var _open := false
var _departures := {}
var _running := {}
var _seen := {}
var _due := {}
var _market := Vector3.INF
var _weather: Node
var _room_retry := 0
const KNOWN_DOOR := "errands:shop_floor"
const KNOWN_TABLE := "errands:window_table"
const ORIGINAL_TOP := Vector3(3.2,1.63,1.6)
const KNOWN_EAST := "errands:shop_east"
const KNOWN_MARKET := "errands:produce"


func setup(owner: Node, host: Node) -> void:
	runner = owner
	game = host
	service = host.companions
	context = host.get("world_context")
	_weather = get_tree().get_first_node_in_group("weather")
	if not is_instance_valid(context) or not is_instance_valid(game.mechanics.get("stations")):return
	for role: String in ROLE_SHOPS: roles[role] = FOOD.MARKET.seller_for(ROLE_SHOPS[role])
	if not BOOK.safe_id(roles.baker) or not BOOK.safe_id(roles.grower) or roles.baker == roles.grower:return
	add_to_group("public_day")
	add_to_group("pony_prompt_notes")
	game.mechanics.stations.ticked.connect(_tick)


func data() -> Dictionary:
	return service.transfers.records.get(BOOK.KEY,{}) if is_instance_valid(service) else {}


func ready_today() -> bool:
	return _open and is_instance_valid(service) and service.epoch == _epoch and is_instance_valid(runner) and runner._day_key() == _day and context.get("_read_only") != true


func changed() -> void:
	if is_instance_valid(context): context._changed()


func _wet_at_market() -> bool:
	if not is_instance_valid(_weather): return false
	if _market.is_finite() and _weather.has_method("is_wet_at"): return bool(_weather.is_wet_at(_market))
	return bool(_weather.is_wet())


func _venues() -> bool:
	cafe = get_tree().get_first_node_in_group("companion_cafe")
	seating = get_tree().get_first_node_in_group("pony_seating")
	room = cafe.get_parent().get_node_or_null("BakeryRoom") if is_instance_valid(cafe) else null
	_market = PLACES.resolve(get_tree(),R.MARKET)
	var counter: Node3D = game.mechanics.market._live_display(FOOD.SHOPS.errand[0])
	if is_instance_valid(counter):
		var front := counter.global_basis.z
		front.y = 0.
		if front.length_squared()>.01:
			var where := counter.global_position+front.normalized()*1.62
			if is_instance_valid(WorldTerrain.instance):where.y=WorldTerrain.instance.height_at(where)
			if where.is_finite(): _market=where
	if _market.is_finite():
		ESSENCE.remember(runner.population,KNOWN_MARKET,_market)
	else:
		_market=ESSENCE.known(runner.population,KNOWN_MARKET)
	if not is_instance_valid(room) or not is_instance_valid(seating):
		# The other half of the trip still belongs to DayRunner, even
		# while the building and all of its geometry are streamed out.
		_room_retry=Time.get_ticks_msec()+3000
		return ESSENCE.known(runner.population,KNOWN_DOOR).is_finite()
	ESSENCE.remember(runner.population,KNOWN_DOOR,room.global_position)
	ESSENCE.remember(runner.population,KNOWN_EAST,room.to_global(Vector3.RIGHT))
	ESSENCE.remember(runner.population,KNOWN_TABLE,room.to_global(lunch_top()))
	if not is_instance_valid(table):
		table = preload("res://world/life/district/table.gd").new()
		table.name = "AfternoonTea"
		room.add_child(table)
		table.setup(self)
	return true


func _fixed(id: String, day: int) -> Array:
	var busy := []
	if is_instance_valid(service) and service.has_method("duty_window"):
		var reserved:Vector2=service.duty_window(id,day)
		if reserved.y>reserved.x:busy.append([reserved.x,reserved.y])
	var card: Dictionary = runner.cards.get(id,{})
	if card.get("day")==day:
		for i in range(int(card.index),card.steps.size()):
			var step: Dictionary = card.steps[i]
			if step.get("fixed",false) and not step.has("occasion"):
				busy.append([step.start,step.until])
	return busy


func _reserved(id: String) -> bool:
	# The encounter may already have reserved a resident whose body
	# has not streamed in. This outranks both local and proposed plans.
	var story:Node=game.get("encounters")
	return is_instance_valid(story) and story.claimed(id)


func roster(day: int) -> Dictionary:
	var profiles := {}
	var on_call := STAFF.POSTS.keys()
	on_call.append("charity")
	# The market picks its clerks after the morning card roll. An errand
	# must not take an attendant away from a stall or book the backup.
	for display: String in COUNTER.PLAN:
		on_call.append_array(COUNTER.PLAN[display][3])
	var live: Node = runner.population
	var home := PLACES.resolve(get_tree(),R.CAFE)
	if not home.is_finite():home=ESSENCE.known(runner.population,KNOWN_DOOR)
	if not home.is_finite():return profiles
	var life: Node = runner.life()
	if life == null or life.core == null:return profiles
	var calendar:=get_tree().get_first_node_in_group("town_calendar")
	for id: String in live.config.assignments:
		if live.config.assignments[id]!="horseville" or id in CHILDREN or not BOOK.safe_id(id):continue
		if ESSENCE.on_trip(live,id) or _reserved(id):continue
		var resident: Dictionary = life.core.state.residents.get(id,{})
		if resident.is_empty():continue
		var friends := []
		var likes: Dictionary = resident.get("profile",{}).get("friends",{})
		for who: String in likes:
			if float(likes[who])>.05:friends.append(who)
		var here: Vector3 = runner._pony_position(id)
		if not here.is_finite():continue
		var bed:float=runner._scheduled_hours(id,day).x if runner.has_method("_scheduled_hours") else NIGHT.bedtime(id,day).x
		var wake:float=runner._scheduled_hours(id,day-1).y if runner.has_method("_scheduled_hours") else NIGHT.bedtime(id,day-1).y
		var blocked := _fixed(id,day)
		if STAFF.POSTS.has(id):blocked.append([8.,19.])
		elif id=="charity":blocked.append([8.5,17.])
		elif id in on_call:blocked.append([COUNTER.OPEN-.5,COUNTER.CLOSE])
		var birthday:bool=is_instance_valid(calendar) and calendar.has_method("birthday") and calendar.birthday(id,day).get("today",false)
		profiles[id] = {"birthday":birthday,"friends":friends,"fixed":blocked,"bed":bed+24. if bed<12 else bed,
			"wake":wake,"route":roundi(here.distance_to(home)),"shopper":_market.is_finite() and not id in on_call and here.distance_to(_market)<275.}
	if profiles.has(roles.grower):
		profiles[roles.grower].supply = profiles.has(roles.baker) and not FOOD.find_crop(service.transfers.records,roles.grower).is_empty()
	return profiles


func _start(day: int) -> bool:
	_open = false
	if day < 0 or not _venues(): return false
	var records: Dictionary = service.transfers.records
	var row := data()
	if records.has(BOOK.KEY) and not BOOK.valid(row):
		_day = day
		_epoch = service.epoch
		push_warning("Unrecognised neighbourhood state. Keeping the original record and local day cards.")
		return false
	var history := []
	_running.clear()
	_seen.clear()
	_due.clear()
	_departures.clear()
	menu = {}
	if row.get("day") != day:
		var people := roster(day)
		if people.is_empty():return false
		if not row.is_empty():
			history = row.history
			history.append(BOOK.end_day(records,row))
			while history.size()>7:history.pop_front()
		menu = R.build(day,people,roles)
		row = BOOK.make(menu,roles)
		row.history = history
		records[BOOK.KEY] = row
		changed()
	else:
		if row.batch=="pending": row.batch="local"
		for event: Dictionary in row.events.values():
			for m: Dictionary in event.members.values():
				m.present = false
				if m.phase in ["walking","arrived"]:
					m.phase="planned"
					m.trips=0
	_epoch = service.epoch
	_day = day
	_open = true
	if is_instance_valid(table):table.reset()
	return true


func _tick(_at: float) -> void:
	if not is_inside_tree() or not is_instance_valid(runner) or not is_instance_valid(service):return
	if not is_instance_valid(game.get("saves")) or not game.saves.ready_to_save or game.saves.restoring or game.saves.busy:return
	if not is_instance_valid(runner.clock) or runner.cards.is_empty() or context.get("_read_only")==true:return
	var day: int = runner._day_key()
	if _epoch != service.epoch or _day != day:
		if not _start(day):return
	if not _open:return
	if (not is_instance_valid(room) or not is_instance_valid(table)) and Time.get_ticks_msec()>=_room_retry:
		_venues()
	var row := data()
	var hour: float = runner._card_hours()
	if hour<9.2 and not row.has("asked") and is_instance_valid(service.brain): service.brain.morning(self)
	if BOOK.changes(row,hour):changed()
	for event: Dictionary in row.events.values():
		if hour < event.leave or event.get("ended",false):continue
		if hour>=event.end:
			if not event.get("ended",false):
				BOOK.close(service.transfers.records,row,event)
				event.ended=true
				changed()
			continue
		# A story or journey may have started after the morning roll.
		# Settle the conflict before sending anyone to meet an absent friend.
		if not event.met:
			for who:String in event.members:
				if event.members[who].phase in R.CLOSED:continue
				if _reserved(who) or ESSENCE.on_trip(runner.population,who):
					BOOK.unavailable(service.transfers.records,row,event,who)
					changed()
					if event.get("ended",false):break
		if event.get("ended",false):continue
		for id: String in event.members:
			_advance(row,event,id,hour)
		if event.kind in ["lunch","browse"] and not event.met and event.members.values().any(func(m: Dictionary) -> bool:return m.phase in R.CLOSED):
			event.result="cancelled"
			BOOK.close(service.transfers.records,row,event)
			event.ended=true
			changed()
		if event.kind=="tea": _player(row,event,hour)
	if is_instance_valid(table):table.display(row,hour)


func _active(id: String,key: String) -> bool:
	var card: Dictionary = runner.cards.get(id,{})
	if card.get("day") != _day or card.index>=card.steps.size():return false
	return card.steps[card.index].get("occasion")==key


func _advance(row: Dictionary,e: Dictionary,id: String, hour: float) -> void:
	var m: Dictionary = e.members[id]
	if not BOOK.permission(row,e,id,hour):return
	if m.phase in ["walking","arrived"]:
		if _active(id,e.key):
			if m.present and Time.get_ticks_msec()-int(_seen.get(id,0))>2600:m.present=false
			return
		# An interrupted actor may rejoin under her own name. A missed
		# delivery returns its one parcel instead of creating another.
		m.phase="planned"
		m.present=false
		_due[id]=Time.get_ticks_msec()+6000
		changed()
		return
	if Time.get_ticks_msec()<int(_due.get(id,0)):return
	_due[id]=Time.get_ticks_msec()+1800
	if m.trips>=3 or e.end-hour<.06 or not runner.population.config.assignments.has(id):
		m.phase="missed"
		if e.kind=="delivery": FOOD.give(service.transfers.records,row,false)
		changed()
		return
	# Wait out a squall indoors. An errand already underway can finish,
	# and the shop does not gain extra hours because of the delay.
	if e.place==R.MARKET:
		if not is_instance_valid(_weather):_weather=get_tree().get_first_node_in_group("weather")
		if BOOK.wait_for_clear(e,_wet_at_market()):return
	if not approach(e.key,id).is_finite():return
	if e.place==R.CAFE and not is_instance_valid(cafe) and not ESSENCE.unloaded(runner.population,id):return
	if service.occupied(id) or service.offers.has(id):return
	if service.paired(id) or runner._talking(id):
		if not _part(row,e,id,hour):return
	if service.runs.has(id) or not runner.can_inject(id,true):return
	for pair in _fixed(id,_day):
		if float(pair[0]) < e.end and float(pair[1]) > hour:return
	var body: Node3D = service.actor(id)
	if body!=null:
		if service.interrupted(id,body) or body.has_meta("seating") or body.has_meta("spa_client"):return
	else:
		var ghost := ESSENCE.record(runner.population,id)
		if ghost.is_empty() or ghost.get("asleep",false) or ghost.get("paused",false):return
	if e.kind=="delivery" and not FOOD.pack(service.transfers.records,row,id):
		m.phase="missed"
		e.result="no_stock"
		changed()
		return
	var step := {"handler":"town_errand","action":"town_errand","target":e.place,
		"occasion":e.key,"phrase":TASK[e.kind],"posture":"stand","hours":e.end-hour,
		"minutes":(e.end-hour)*60.,"ai":_departures.get(id,{}).get("key")==e.key}
	# Admission and starting the walk can be several frames apart. A
	# full room costs time, never a failed trip. Don't interrupt the
	# old activity or displace another visitor to get through the door.
	var booking: bool = e.place == R.CAFE and is_instance_valid(body)
	if booking and not cafe.request_visit(body):return
	if not runner.inject_now(id,step):
		if booking:cafe.release_visit(body)
		return
	var card: Dictionary = runner.cards[id]
	card.steps[card.index].until=e.end
	m.phase="walking"
	m.trips=int(m.trips)+1
	_running[id]=e.key
	changed()


func _part(row: Dictionary,e: Dictionary,id: String,hour: float) -> bool:
	if e.kind not in ANNOUNCE:return false
	if service.paired(id) and service.members[id].mode not in ["follow","together"]:return false
	if service.runs.has(id) or service.offers.has(id) or service._tickets.has(id):return false
	var d:Node=game.get("director")
	if d!=null and d.has_method("participant_busy"):
		if d.participant_busy(id) or d.get("speech")!=null and d.speech.state=="hearing":return false
		if d.get("group")!=null and d.group.active() and id in d.group.members:return false
	var pending:Dictionary=_departures.get(id,{})
	if pending.get("key")!=e.key:
		pending={"key":e.key,"at":Time.get_ticks_msec()+4500,"spoke":false}
		_departures[id]=pending
		if not row.notices.has(id) and VIEW.near(service.actor(id),service.player(),5.):
			row.notices[id]=e.key
			var reason:String={"shift":"open the bakery counter","delivery":"drop off some produce","prepare":"set up for afternoon tea"}[e.kind]
			# One goodbye, only to somebody already in the conversation.
			if d!=null and d.has_method("request_farewell") and d.engaged(id) and service.brain.mode=="full" and service.brain.may_interrupt():
				pending.spoke=d.request_farewell(id,"You are due at Sugarcube Corner to "+reason+". Tell Anon where to find you.")
				if pending.spoke:service.brain.count_interrupt()
			if not pending.spoke:
				service.hint.emit(id,"Heading to Sugarcube Corner to "+reason+".")
			changed()
		return false
	if Time.get_ticks_msec()<int(pending.at) or hour>=e.end:return false
	# If she explicitly chose to stay, respect her decision this shift.
	if pending.spoke and d!=null and d.characters.has(id):
		var entry:Dictionary=d.characters[id]
		if entry.has("kept_on") and entry.get("chat_since")==entry.kept_on:return false
	if service.paired(id):service.withdraw(id,"shift")
	if d!=null and d.has_method("_release") and runner._talking(id):d._release(id)
	return true


func occasion(key: String) -> Dictionary:
	if not ready_today():return {}
	var kind := key.get_slice("_",1)
	var event: Dictionary = data().events.get(kind,{})
	return event if event.get("key")==key else {}


func current(key: String,id: String) -> bool:
	var e := occasion(key)
	if e.is_empty() or not e.members.has(id) or not _active(id,key):return false
	var hour:float=runner._card_hours()
	# Finish setting the table between baking and service. Keep the existing
	# shift while she is still here. Do not reassign it after an interruption.
	if e.kind=="prepare" and e.members[id].phase=="done":return hour>=e.at and hour<e.end
	return BOOK.permission(data(),e,id,hour) and e.members[id].phase in ["walking","arrived"]


## Older town packs keep their existing placements.
func lunch_top() -> Vector3:
	if not is_instance_valid(room): return ORIGINAL_TOP
	return room.get_meta("second_table_center", ORIGINAL_TOP)


func approach(key: String,id: String) -> Vector3:
	var e := occasion(key)
	if e.is_empty() or not e.members.has(id):return Vector3.INF
	if e.place==R.MARKET:
		if e.kind=="browse":
			var road:=PLACES.resolve(get_tree(),R.MARKET)
			if road.is_finite():return road + Vector3.LEFT*(1.55 if e.members.keys()[0]==id else -1.55)
		return _market
	var local := Vector3(-1.13,.9,.26)
	match e.kind:
		# The authored route round the east end of the counter leads
		# here. Stay clear of the first rising step of the tower.
		"shift","prepare":
			var body:Node3D=service.actor(id)
			var fitting:bool=body==null or body.get("profile")==null or float(body.profile.radius)<=.56
			# Low heads disappear behind the middle display. Meet customers
			# at the open end, then use the back aisle for the bake.
			local=Vector3(4.33,.9,-2.10) if e.kind=="shift" else Vector3(2.56,.9,-2.24)
			if not fitting:local=Vector3(-1.47,.9,.78)
		"lunch","tea":
			var names: Array = e.members.keys()
			names.sort()
			var place := names.find(id)
			# Enter the aisle on the same side as the reserved seat.
			# Keep the first seated body out of the next pony's route.
			if e.kind=="lunch":
				local = [Vector3(1.84,.9,1.79),Vector3(2.53,.9,.53)][place]
				local += lunch_top() - ORIGINAL_TOP
			else:
				local = [Vector3(-3.1,.9,.58),Vector3(-2.25,.9,1.72),Vector3(-4.88,.9,2.6)][place]
	if is_instance_valid(room):return room.to_global(local)
	var base:=ESSENCE.known(runner.population,KNOWN_DOOR)
	var east:=ESSENCE.known(runner.population,KNOWN_EAST)
	if not base.is_finite() or not east.is_finite():return Vector3.INF
	var x:Vector3=east-base
	if x.length_squared()<.95 or x.length_squared()>1.05 or absf(x.y)>.01:return Vector3.INF
	if e.kind=="lunch":
		var known := ESSENCE.known(runner.population,KNOWN_TABLE)
		if known.is_finite():
			base = known
			local -= ORIGINAL_TOP
	return base + x*local.x + Vector3.UP*local.y + x.cross(Vector3.UP)*local.z


func _player(row: Dictionary,e: Dictionary,hour: float) -> void:
	if not is_instance_valid(cafe) or not is_instance_valid(table):return
	if not e.met or hour<e.at or not service.awake() or not is_instance_valid(service.player()):return
	var player: Node3D=service.player()
	if not cafe.contains(player.global_position) or player.global_position.distance_to(table.global_position)>3.:return
	if row.player_seen or row.player=="no":return
	var present := BOOK.members_here(e)
	if present.is_empty():return
	row.player_seen=true
	if row.player=="yes":row.player="visited"
	context.record("day","Anon visited afternoon tea at Sugarcube Corner.",present,present,"attend_"+e.key)
	changed()


func prompt_note(id: String) -> String:
	if not ready_today() or _reserved(id):return ""
	var hour: float = runner._card_hours()
	var notes := PackedStringArray()
	var row := data()
	for e: Dictionary in row.events.values():
		if not e.members.has(id) or hour >= e.end or e.members[id].phase in R.CLOSED:continue
		var label: String = TASK[e.kind]
		if e.kind=="tea" and not birthday_guest(e.members.keys(),row.day).is_empty():label="birthday tea at Sugarcube Corner"
		if e.kind=="lunch":
			var peers: Array = e.members.keys()
			peers.erase(id)
			if not peers.is_empty(): label="lunch with "+NAMES.display_name(peers[0],"a friend")+" at Sugarcube Corner"
		if e.result=="late": label+=" (running late)"
		if e.place==R.MARKET and hour>=e.leave and BOOK.wait_for_clear(e,_wet_at_market()):
			label+=" (waiting for the weather to ease)"
		if hour >= e.leave-.25 and e.kind in ANNOUNCE and e.members[id].phase=="planned":label+=". If we are talking, mention where you are going"
		notes.append("%s · %s"%[runner._clock(e.at),label])
		if notes.size()==2:break
	return "" if notes.is_empty() else ("Your plans today · "+". ".join(notes)).left(206)


func attend(key: String, id: String, dt: float, at: Vector3, actor: Node3D) -> String:
	if not current(key,id) or not at.is_finite() or not is_finite(dt) or dt<=0.:return "failed"
	if game.saves.busy or game.saves.restoring:return "running"
	var row := data()
	var e := occasion(key)
	var m: Dictionary = e.members[id]
	var hour: float = runner._card_hours()
	var goal := approach(key,id)
	if not goal.is_finite():return "failed"
	if is_instance_valid(actor):
		if service.actor(id)!=actor or service.interrupted(id,actor) or actor.get_node("Navigator").command_owner!="day:"+id:return "failed"
		if e.place==R.CAFE and (not is_instance_valid(cafe) or not cafe.contains(at)):return "failed"
	elif not ESSENCE.unloaded(runner.population,id):return "failed"
	if Vector2(at.x-goal.x,at.z-goal.z).length() > (4.1 if e.place==R.MARKET else 3.6):return "failed"
	if e.place==R.MARKET and not COUNTER.is_open(hour):return "running" if hour<COUNTER.OPEN else "failed"
	if e.kind=="prepare" and m.phase=="done":return "running"
	if m.phase!="arrived":
		m.phase="arrived"
		changed()
	m.present=true
	_seen[id] = Time.get_ticks_msec()
	var guests := BOOK.members_here(e)
	if e.kind in BOOK.MEALS or e.kind=="browse":
		if hour<e.at:return "running"
		if not e.met:
			if guests.size()<2 or (e.kind=="tea" and row.host not in guests):return "running"
			e.met=true
			e.result="met"
			e.began=hour
			if e.kind=="tea" and row.dish.get("where")=="counter":row.dish.where="table"
			var shared := "Two friends browsed the market together."
			if e.kind=="lunch":shared="We met for lunch at Sugarcube Corner."
			if e.kind=="tea":
				var who:=birthday_guest(guests,row.day)
				shared="We met for afternoon tea at Sugarcube Corner." if who=="" else "We met for "+NAMES.display_name(who,"a friend")+"'s birthday tea at Sugarcube Corner."
			context.shared_event("shared_outing",guests,e.key,shared)
			changed()
		if not m.get("joined",false):
			# Walking in after everyone has left is not meeting them.
			if guests.size()<2 or (e.kind=="tea" and row.host not in guests):
				m.phase="missed"
				m.present=false
				changed()
				return "failed"
			m.joined=true
			if e.kind=="lunch" and not e.food.has(id):FOOD.purchase(game,service.transfers.records,e,id)
			changed()
		# Stay for the advertised gathering even when the window is quiet.
		if e.kind=="tea" and hour<e.at+.64:return "running"
	elif e.kind=="shift":
		if hour<e.at+.6:return "running"
	elif e.kind in ["errand","prepare"] and hour<e.at:
		return "running"
	m.elapsed = minf(36000.,float(m.elapsed)+minf(dt,1.))
	if m.elapsed < BOOK.WAIT[e.kind]:return "running"
	var ok := true
	var note := ""
	match str(e.kind):
		"delivery":
			ok=FOOD.give(service.transfers.records,row,true)
			if ok:note="Delivered "+FOOD.MARKET.phrase(row.parcel.item)+" to Sugarcube Corner."
		"errand":
			var item := FOOD.purchase(game,service.transfers.records,e,id)
			ok=not item.is_empty()
			if ok:note="Picked up "+FOOD.MARKET.phrase(item)+" at the market for later."
		"prepare":
			ok=FOOD.bake(service.transfers.records,row,game.mechanics.clock_hours())
			if ok:
				note="Prepared "+FOOD.MARKET.phrase(row.dish.id)+" for afternoon tea."
				if row.parcel.get("state")!="delivered" or FOOD.SUPPLY.get(row.parcel.item)!=row.dish.recipe:
					e.result="substitute"
					note+=" Used the ingredients already on the shelf."
			else:note="There was not enough left to bake today. Friends can still drop by."
		"lunch":
			if e.food.has(id):note="Ate "+FOOD.MARKET.phrase(e.food[id].id)+" at lunch."
		"shift":note="Opened the counter at Sugarcube Corner."
	if not note.is_empty():context.record("day",note,[id],[id],e.key+"_"+id)
	m.phase="done" if ok else "missed"
	m.present=false
	m.left_at=hour
	if e.result=="planned":e.result="done" if ok else "no_stock"
	if e.kind=="delivery" and not ok:FOOD.give(service.transfers.records,row,false)
	_running.erase(id)
	changed()
	if ok and e.kind=="prepare" and row.events.has("tea"):return "running"
	return "made" if ok else "failed"

func birthday_guest(ids:Array,day:int)->String:
	var calendar:=get_tree().get_first_node_in_group("town_calendar") if is_inside_tree() else null
	if not is_instance_valid(calendar) or not calendar.has_method("celebrant"):return ""
	return calendar.celebrant(ids,day)

