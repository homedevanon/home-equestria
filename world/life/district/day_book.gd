extends RefCounted
## One public day in one world's transaction records. Membership phases and
## real elapsed seconds follow a resident across the streaming boundary.
const R := preload("res://world/life/district/roster.gd")
const FOOD := preload("res://world/life/district/supplies.gd")
const KEY := "neighbourhood"
const MEALS := ["tea","lunch"]
const WAIT := {"delivery":2.,"prepare":12.,"lunch":23.,"tea":34.,"shift":50.,"errand":2.,"browse":17.}
const RESULTS := ["planned","open","met","done","late","cancelled","missed","closed","no_stock","no_show","substitute"]
const INVITES := ["none","asked","yes","no","visited","missed","lapsed"]


static func make(menu: Dictionary, roles: Dictionary) -> Dictionary:
	var day := R.local(menu)
	day.host = roles.baker
	day.grower = roles.grower
	day.history = []
	day.player_seen = false
	day.activity = {}
	return day


static func valid(row: Dictionary) -> bool:
	if row.get("version")!=1 or not _int(row.get("day"),0,10000000) or row.get("player") not in INVITES:return false
	if not safe_id(row.get("host")) or not safe_id(row.get("grower")) or row.host==row.grower:return false
	if row.get("batch") not in ["local","pending","selected"]:return false
	if not _int(row.get("included"),0,R.LIMIT) or not _int(row.get("omitted"),0,1000000):return false
	if not row.get("asked",false) is bool:return false
	for field in ["events","notices","chosen","parcel","dish","activity"]:
		if not row.get(field) is Dictionary:return false
	if not row.get("history") is Array or row.history.size()>7 or not row.get("player_seen") is bool:return false
	if not row.parcel.is_empty():
		if row.parcel.get("from")!=row.grower or row.parcel.get("to")!=row.host or not FOOD.SUPPLY.has(row.parcel.get("item")):return false
		if row.parcel.get("state") not in ["delivered","carried","returned"]:return false
	if not row.dish.is_empty():
		if row.dish.get("where") not in ["counter","table","kitchen","player","eaten"] or not row.dish.get("recipe") is String:return false
		var recipe: Dictionary = FOOD.RECIPE.named(row.dish.recipe)
		if recipe.is_empty() or recipe.output!=row.dish.get("id") or row.dish.get("batch")!="supper_"+str(int(row.day)):return false
		if not _finite(row.dish.get("made"),0.,240000024.):return false
	for name in row.events:
		if name not in R.PUBLIC_KINDS or not row.events[name] is Dictionary:return false
		var e: Dictionary = row.events[name]
		if e.get("kind")!=name or e.get("key")!="d%d_%s"%[int(row.day),name]:return false
		if not e.get("members") is Dictionary or e.members.is_empty() or e.members.size()>R.SPACES[name]:return false
		if e.get("place")!=(R.MARKET if name in ["errand","browse"] else R.CAFE):return false
		if not e.get("food") is Dictionary or not e.get("met") is bool or e.get("result") not in RESULTS:return false
		if not _finite(e.get("leave"),5.,20.) or not _finite(e.get("at"),e.leave,21.) or not _finite(e.get("end"),e.at,22.):return false
		if not e.get("ended",false) is bool:return false
		if name in ["delivery","lunch"] and not e.members.has(row.grower):return false
		if name in ["lunch","tea","browse"] and e.members.size()<2:return false
		if name in ["shift","tea","prepare"] and not e.members.has(row.host):return false
		for id in e.members:
			if not safe_id(id) or not e.members[id] is Dictionary: return false
			var m: Dictionary = e.members[id]
			if not m.get("joined",false) is bool:return false
			if m.get("phase") not in R.PHASES or not m.get("present") is bool or not _int(m.get("trips"),0,8):return false
			if not _finite(m.get("elapsed"),0.,36000.) or not _finite(m.get("left_at"),-1.,30.):return false
		for id in e.food:
			if not e.members.has(id) or not e.food[id] is Dictionary or not e.food[id].get("id") is String:return false
			if not FOOD.FOOD.can_consume(e.food[id].id):return false
	if not row.parcel.is_empty() and not row.events.has("delivery"):return false
	if row.events.has("tea")!=row.events.has("prepare"):return false
	if not row.dish.is_empty() and not row.events.has("tea"):return false
	if row.dish.get("where") in ["table","player"] and not row.events.tea.met:return false
	# A valid event cannot reserve the same body at two destinations.
	for name in row.events:
		var e: Dictionary=row.events[name]
		for other in row.events:
			if name==other or name in ["delivery","lunch"] and other in ["delivery","lunch"]:continue
			var peer: Dictionary=row.events[other]
			if peer.leave>=e.end or peer.end<=e.leave:continue
			for id in e.members:
				if peer.members.has(id):return false
	return true


static func safe_id(id: Variant) -> bool:
	return id is String and not id.is_empty() and id.length()<=64 and id!="player" and id.is_valid_identifier()


static func _int(n: Variant, a: int, b: int) -> bool:
	return _finite(n,a,b) and n==int(n)


static func _finite(n: Variant, a: float, b: float) -> bool:
	return (n is int or n is float) and is_finite(float(n)) and n>=a and n<=b


static func members_here(e: Dictionary) -> Array:
	var who := []
	for id in e.members:
		if e.members[id].present and e.members[id].phase=="arrived":who.append(id)
	return who


static func wait_for_clear(e: Dictionary, wet: bool) -> bool:
	if not wet or e.place!=R.MARKET:return false
	for m: Dictionary in e.members.values():
		if m.trips>0:return false
	return true


static func permission(row: Dictionary, e: Dictionary, id: String, time: float) -> bool:
	if time < e.leave or time >= e.end or not e.members.has(id) or e.members[id].phase in R.CLOSED:return false
	if e.kind=="lunch" and id==row.grower and row.events.has("delivery"):
		var delivery: Dictionary = row.events.delivery
		if time < delivery.end and delivery.result=="planned" and delivery.members[id].phase not in R.CLOSED:return false
	return true


static func unavailable(records:Dictionary, row:Dictionary, e:Dictionary, id:String)->void:
	if e.met or e.get("ended",false) or not e.members.has(id) or e.members[id].phase in R.CLOSED:return
	e.members[id].phase="cancelled"
	e.members[id].present=false
	if e.kind=="tea" and id!=row.host:
		var remaining:=0
		for guest:Dictionary in e.members.values():
			if guest.phase not in R.CLOSED:remaining+=1
		if remaining>=2:return
	e.result="cancelled"
	close(records,row,e)
	e.ended=true


static func close(records: Dictionary, row: Dictionary, e: Dictionary) -> void:
	for id in e.members:
		var m: Dictionary = e.members[id]
		if m.phase in R.CLOSED: continue
		m.phase = "done" if e.met and m.phase=="arrived" and m.get("joined",false) else "missed"
		m.present = false
	if e.kind=="delivery" and e.result!="done": FOOD.give(records,row,false)
	if e.kind=="tea":
		if row.player=="yes":row.player = "missed" if e.met else "lapsed"
		elif row.player=="asked":row.player = "lapsed"
		FOOD.leftover(records,row)
	if e.result in ["planned","late","open","met"]:
		e.result = "done" if e.met else "missed"
		if e.kind in MEALS and not e.met:e.result="no_show"


static func end_day(records: Dictionary, row: Dictionary) -> Dictionary:
	var history := {"day":row.day,"player":row.player,"events":{}}
	for key in row.events:
		var e: Dictionary = row.events[key]
		close(records,row,e)
		var present := []
		for id in e.members:
			if e.members[id].phase == "done":present.append(id)
		history.events[key] = {"result":e.result,"people":present}
	history.player = row.player
	return history


static func changes(row: Dictionary, hour: float) -> bool:
	# Once per day, move a late lunch a little instead of waiting forever.
	if not row.events.has("lunch") or not row.events.has("delivery"):return false
	var lunch: Dictionary = row.events.lunch
	var job: Dictionary = row.events.delivery
	if lunch.result!="planned" or job.result!="planned" or hour<lunch.at or hour>=job.end:return false
	lunch.result="late"
	lunch.at=minf(job.end+.05,lunch.at+.46)
	return true
