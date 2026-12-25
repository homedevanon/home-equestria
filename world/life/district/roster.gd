extends RefCounted
## Local first. Every appointment below is a public opportunity at a real
## workplace or shop. The model may pick a different offered intersection,
## never a name, arbitrary time, object, invitation or player decision.
const CAFE := "landmark:sugarcube_corner"
const MARKET := "landmark:horseville_market"
const LIMIT := 128
const TIMES := {"delivery":[10.50,11.75,13.25],"lunch":[11.80,12.70,14.05],
	"prepare":[13.95,14.25,15.47],"tea":[15.47,16.,17.20],
	"errand":[9.67,10.50,11.90],"shift":[9.25,10.,11.70],"browse":[11.92,12.90,14.5]}
const SPACES := {"delivery":1,"lunch":2,"prepare":1,"tea":3,"errand":1,"shift":1,"browse":2}
const CLOSED := ["done","missed","cancelled","left"]
const PHASES := ["planned","walking","arrived","done","missed","cancelled","left"]
const PUBLIC_KINDS := ["delivery","lunch","prepare","tea","errand","shift","browse"]
const SYSTEM := """Help a village schedule a few public activities. Numbers identify residents for today only. Each option is a whole linked plan. Times are local hours. Pick one option index per group, starting at 0. Keep useful company and leave time for work. Omit a group for the local choice. Reply only with JSON {"picks":[["bakery",1],["market",0]]}. Never add people or events."""


static func slot(kind: String, people: Array, day: int, delay := 0.) -> Dictionary:
	var window: Array = TIMES[kind]
	var members := {}
	for id: String in people:
		if not id.is_empty() and not members.has(id):
			members[id] = {"phase":"planned","elapsed":0.,"trips":0,"present":false,"left_at":-1.}
	return {"key":"d%d_%s" % [day,kind],"kind":kind,"members":members,
		"place":MARKET if kind in ["errand","browse"] else CAFE,
		"leave":float(window[0])+delay,"at":float(window[1])+delay,"end":float(window[2])+delay,
		"result":"planned","met":false,"food":{}}


static func can_attend(profile: Dictionary, start: float, end: float) -> bool:
	if profile.is_empty() or start < float(profile.get("wake",0.)) or end > float(profile.get("bed",24.)): return false
	for pair in profile.get("fixed",[]):
		if start < float(pair[1]) and end > float(pair[0]):return false
	return true


static func _fits(event: Dictionary, roster: Dictionary) -> bool:
	if event.members.is_empty() or event.members.size() > SPACES[event.kind]:return false
	for id: String in event.members:
		if not can_attend(roster.get(id,{}),event.leave,event.end):return false
	return true


static func _append(events: Array, event: Dictionary, roster: Dictionary) -> bool:
	if not _fits(event,roster): return false
	for prior: Dictionary in events:
		if prior.kind==event.kind:return false
		if event.leave >= prior.end or event.end <= prior.leave:continue
		for id in prior.members:
			if not event.members.has(id):continue
			# A parcel can run into its own lunch window. One seat waits.
			if prior.kind=="delivery" and event.kind=="lunch":continue
			return false
	events.append(event)
	return true


static func _friends(id: String, roster: Dictionary, day: int, except: Array) -> Array:
	var out := []
	if not roster.has(id):return out
	for friend in roster[id].get("friends",[]):
		if friend == id or friend in except or friend in out or not roster.has(friend): continue
		if not id in roster[friend].get("friends",[]) or int(roster[friend].get("route",0))>335: continue
		out.append(friend)
	# A steady weekly pattern with room for exceptions.
	out.sort_custom(func(a: String,b: String) -> bool:
		return absi(hash(id+a+str(day%7))) < absi(hash(id+b+str(day%7))))
	return out


static func _bakery(day: int, roster: Dictionary, roles: Dictionary, n: int) -> Array:
	var farmer: String = roles.get("grower","")
	var host: String = roles.get("baker","")
	var friends := _friends(farmer,roster,day,[host])
	var out := []
	var work := day%4 == 0
	if day%7 != 5: _append(out,slot("shift",[host],day),roster)
	if work and roster.get(farmer,{}).get("supply",true):_append(out,slot("delivery",[farmer],day),roster)
	if day%2 == 0:
		for j in friends.size():
			var second: String = friends[(j+n)%friends.size()]
			if _append(out,slot("lunch",[farmer,second],day,.22*n),roster):break
	var choices:=_friends(host,roster,day,[farmer])
	var special:=[];var others:=[]
	for i in choices.size():
		var friend:String=choices[(i+n)%choices.size()]
		if roster[friend].get("birthday",false) and can_attend(roster[friend],15.47,17.2):special.append(friend)
		else:others.append(friend)
	var celebrate:bool=not special.is_empty() or roster.get(host,{}).get("birthday",false)
	if (work or celebrate) and _append(out,slot("prepare",[host],day),roster):
		var guests := [host]
		for guest:String in special+others:
			if can_attend(roster[guest],15.47,17.2):guests.append(guest)
			if guests.size()==3:break
		if guests.size()<2 or not _append(out,slot("tea",guests,day),roster):out.pop_back()
	return out


static func _market(day: int,roster: Dictionary,roles: Dictionary,exclude: Array,n: int) -> Array:
	var out := []
	var candidates := roster.keys()
	candidates.sort()
	var shoppers := []
	var spares := []
	for id: String in candidates:
		if id in exclude or id in roles.values():continue
		if not roster[id].get("shopper",true):continue
		var route := int(roster[id].get("route",0))
		if route > 335:continue
		if not can_attend(roster[id],9.67,11.90): continue
		if absi(hash(id+"market"))%4==day%4:shoppers.append(id)
		else:spares.append(id)
	if shoppers.size()<2:shoppers.append_array(spares)
	if shoppers.is_empty():return out
	for j in shoppers.size():
		var id: String = shoppers[(j+day*3+n)%shoppers.size()]
		if _append(out,slot("errand",[id],day),roster):break
	if day%3==1:
		for id: String in shoppers:
			if not out.is_empty() and out[0].members.has(id):continue
			var friends := _friends(id,roster,day,exclude+roles.values())
			if friends.is_empty():continue
			if _append(out,slot("browse",[id,friends[n%friends.size()]],day),roster):break
	return out


## Only complete alternatives go on the board. Distinct groups never
## compete for a resident. No internal character IDs enter the wire.
static func build(day: int, roster: Dictionary, roles: Dictionary) -> Dictionary:
	var menu := {"day":day,"groups":{},"included":[],"omitted":0}
	var priority := []
	for group in ["bakery","market"]:
		var choices := []
		var used := []
		for i in 2:
			var plan := _bakery(day,roster,roles,i) if group=="bakery" else _market(day,roster,roles,priority,i)
			if plan.is_empty() or plan in choices:continue
			if i>0 and not choices.is_empty() and plan.size()!=choices[0].size(): continue
			choices.append(plan)
			for event: Dictionary in plan:
				for id: String in event.members:
					if not id in used:used.append(id)
		if choices.is_empty():continue
		menu.groups[group] = choices
		priority.append_array(used)
	var extra := roster.keys()
	extra.sort()
	for who in priority:
		if not who in menu.included: menu.included.append(who)
	for i in extra.size():
		if menu.included.size() >= LIMIT:break
		var id: String = extra[(day*23+i)%extra.size()]
		if id not in menu.included:menu.included.append(id)
	menu.omitted = roster.size()-menu.included.size()
	return menu


static func packet(menu: Dictionary, roles: Dictionary) -> String:
	var roles_by_number := {}
	for name in ["baker","grower"]:
		var n: int = menu.included.find(roles.get(name,""))
		if n>=0: roles_by_number[name]=n+1
	var groups := {}
	for key in menu.groups:
		var choices := []
		for plan in menu.groups[key]:
			var option := []
			for event in plan:
				var people := []
				for id in event.members:people.append(menu.included.find(id)+1)
				option.append([event.kind,snappedf(event.at,.01),people])
			choices.append(option)
		groups[key] = choices
	# One public character per resident in number order. Identical local
	# days stay compressed. No names, home districts or private reasons.
	var roster := ""
	for i in menu.included.size():
		var who: String = menu.included[i]
		var role := "-"
		for group in menu.groups:
			for event: Dictionary in menu.groups[group][0]:
				if event.members.has(who): role = "B" if group=="bakery" else "M"
		roster += role
	var note := {"included":menu.included.size(),"omitted":menu.omitted,"roles":roles_by_number,
		"options":groups,"local":roster,"legend":"1-based. B bakery, M market, - keep ordinary plans. Each event is [kind,hour,people]."}
	return JSON.stringify(note)


## Repeated, inconsistent or unavailable choices invalidate their own
## linked group. Other valid groups can still use their chosen alternative.
static func decode(menu: Dictionary, raw: String) -> Dictionary:
	if raw.to_utf8_buffer().size()>1536: return {}
	var parsed := JSON.new()
	if parsed.parse(raw)!=OK:return {}
	var msg: Variant = parsed.data
	if not msg is Dictionary or msg.size()!=1 or not msg.get("picks") is Array or msg.picks.size()>6: return {}
	var chosen := {}
	var bad := {}
	for pair: Variant in msg.picks:
		if not pair is Array or pair.is_empty() or not pair[0] is String or not menu.groups.has(pair[0]): continue
		var key: String = pair[0]
		if pair.size()!=2 or chosen.has(key) or not (pair[1] is int or pair[1] is float):
			bad[key]=true
			continue
		var i := float(pair[1])
		if not is_finite(i) or i!=floorf(i) or i<0 or i>=menu.groups[key].size():
			bad[key]=true
			continue
		chosen[key] = int(i)
	for key in bad:chosen.erase(key)
	return chosen


static func local(menu: Dictionary) -> Dictionary:
	var events := {}
	for group in menu.groups:
		for event: Dictionary in menu.groups[group][0]:
			events[event.kind] = event.duplicate(true)
	return {"version":1,"day":menu.day,"events":events,"player":"none","batch":"local","chosen":{},
		"included":menu.included.size(),"omitted":menu.omitted,"parcel":{},"dish":{},"notices":{}}


static func apply(menu: Dictionary, row: Dictionary, current: Dictionary, picks: Dictionary, hour: float) -> bool:
	if row.day != menu.day or row.batch != "pending":return false
	row.batch = "local"
	for group in menu.groups:
		if not picks.has(group) or not picks[group] is int or picks[group]<0 or picks[group]>=menu.groups[group].size():continue
		var option: Array = menu.groups[group][picks[group]]
		var safe := true
		for old: Dictionary in menu.groups[group][0]:
			if not row.events.has(old.kind) or row.events[old.kind] != old or hour >= old.leave:safe=false
		for event: Dictionary in option:
			if hour >= event.leave or not _fits(event,current):safe=false
			if event.kind=="delivery" and not current.get(event.members.keys()[0],{}).get("supply",true):safe=false
		if not safe:continue
		for old: Dictionary in menu.groups[group][0]:row.events.erase(old.kind)
		for event: Dictionary in option:row.events[event.kind]=event.duplicate(true)
		row.chosen[group]=picks[group]
	if row.chosen.is_empty():return false
	row.batch = "selected"
	return true
