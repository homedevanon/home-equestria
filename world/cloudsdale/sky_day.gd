extends RefCounted
## A day in the sky city. The ordinary seeded day roll keeps its hours, its lengths and its
## activities. A resident of Cloudsdale has her own places for them, because the valley lies more
## than eight hundred metres down. Her work, the flying practice and the open practice on Saturday come on top,
## like the counters of the capital (world/cantertown/city_day.gd). Commands, promises, meetings,
## custom steps and train trips are never changed.
## With no released city every question here answers no, and no step changes.
const REGION:="cloudsdale"
const PREFIX:="landmark:cloudsdale_"
const GROUP:=&"cloudsdale_city"
## Nothing further than this below the lowest street belongs to the city.
const UNDER_STREETS:=10.
## No city hangs as low as this. It saves the look for one to everybody on the land.
const LAND:=300.
const VISIT:="sky_visit"
const WORK:="sky_work"
## `from`: the row in the art's list whose front the place is reached by, or `at`: a measured point
## on a street. `seats`: the floors whose seats belong to the place. `roof`: cover from the weather.
const SPOTS:={
	"square":{"label":"Cloudsdale Square","at":[-1.1,210.6,12.6],"seats":["rotunda-square","rest_6051f3af"],"roof":false},
	"hall":{"label":"Cloudsdale Hall","from":["public","hall"],"out":1.4,"seats":["hall"],"roof":true},
	"arcade":{"label":"Cloudsdale Arcade","from":["public","arcade"],"out":1.4,"seats":["arcade"],"roof":true},
	"east_belvedere":{"label":"Cloudsdale East Belvedere","from":["public","belvedere-east"],"out":1.6,"seats":[],"roof":false},
	"west_belvedere":{"label":"Cloudsdale West Belvedere","from":["public","belvedere-west"],"out":1.6,"seats":[],"roof":false},
	"market_hall":{"label":"Cloudsdale Market Hall","at":[-40.8,211.,.9],"seats":["market_hall","rest_b994a8d7"],"roof":true},
	"harbour":{"label":"Cloudsdale Harbour","at":[37.4,150.,130.4],"seats":["harbour"],"roof":false},
	"stadium":{"label":"Cloudsdale Stadium","at":[-141.,219.03,-9.05],"seats":[],"roof":false},
	"weather_factory":{"label":"Cloudsdale Weather Factory","at":[-54.,265.,-91.6],"seats":["rest_c2c5bd5b"],"roof":true},
	"pie":{"label":"Pie in the Sky","shop":"pie","from":["shops","pie"],"stand":"arrive","seats":["pie"],"roof":true},
	"pies":{"label":"Cloudsdale pie stall","shop":"market-pies","from":["shops","market-pies"],"stand":"customer","seats":[],"roof":true},
	"sweets":{"label":"Cloudsdale sweet stall","shop":"market-sweets","from":["shops","market-sweets"],"stand":"customer","seats":[],"roof":true},
	"flowers":{"label":"Cloudsdale flower stall","shop":"market-flowers","from":["shops","market-flowers"],"stand":"customer","seats":[],"roof":true},
	"books":{"label":"Cloudsdale book stall","shop":"market-books","from":["shops","market-books"],"stand":"browse-table","seats":[],"roof":true},
	"tent":{"label":"Cloudsdale market tent","shop":"market-tent","from":["shops","market-tent"],"stand":"customer","seats":[],"roof":true},
}
const EATERIES:=["pie","pies","sweets"]
## Opening hours, when the shops themselves do not name any (world/cloudsdale/shops.gd venues()).
const HOURS:={"pie":[9.,20.]}
const USUAL_HOURS:=[9.,18.]
## Weekdays count from Monday, 1 to 7. Every worker has days off.
## Counters and stations only ask for ponies who live here, and nobody is moved for a job.
const DUTIES:={
	"clear_skies":["weather_factory",8.,16.,[1,2,3,4,5]],
	"rainbowshine":["weather_factory",9.,14.,[1,3,5]],
	"cloudchaser":["weather_factory",9.,13.,[2,4,6]],
	"orange_swirl":["sweets",10.,15.,[1,2,4,5,6]],
	"windy_whistles":["pie",11.,15.5,[1,3,4,6,7]],
	"night_glider":["flowers",13.,17.5,[2,3,5,6]],
}
## Fliers who train. They are guests of the stadium: no team, no roster and no office here.
const PRACTICE:={
	"spitfire":[9.5,11.,[1,2,4,5]],
	"soarin":[9.5,11.,[1,2,4,5]],
	"fleetfoot":[9.5,11.,[1,2,4,5]],
	"lightning_dust":[14.,15.25,[1,3,5]],
	"thunderlane":[16.5,17.5,[2,4]],
}
## Saturday afternoon the fliers practise in front of whoever comes to look.
const SHOW:=[6,15.5,16.75]
const FLIERS:=["spitfire","soarin","fleetfoot","lightning_dust","thunderlane"]
## Of the residents who are free on Saturday, this many in a hundred come.
const TURNOUT:=80
const OPEN_AIR:=["square","arcade","harbour","east_belvedere","west_belvedere","market_hall","hall"]
const SITTING:=["square","arcade","harbour","hall","market_hall"]
const PREFER:={
	"soarin":["pie","arcade","square"],"daring_do":["books","west_belvedere","hall"],
	"night_glider":["east_belvedere","west_belvedere","harbour"],"rainbowshine":["flowers","tent","square"],
	"orange_swirl":["sweets","square","market_hall"],"windy_whistles":["harbour","square","arcade"],
	"spitfire":["harbour","hall","square"],"clear_skies":["harbour","arcade","hall"],
}
static var _spots:Dictionary={}

# ---- the city itself ----

## The released city, loaded or not, or null.
static func city()->Node3D:
	var tree:=Engine.get_main_loop() as SceneTree
	if tree==null:return null
	var found:=tree.get_first_node_in_group(GROUP)
	if found==null:return null
	if not found.is_queued_for_deletion():return found as Node3D
	for other:Node in tree.get_nodes_in_group(GROUP):
		if not other.is_queued_for_deletion():return other as Node3D
	return null

## The part of the city that looks after its residents, once its zone is loaded.
static func life()->Node:
	var here:=city()
	return here.part("life") if here!=null else null

## True for a region whose residents live up here today.
static func home_region(region:String)->bool:
	return region==REGION and city()!=null

## The height where the city's own air begins, wherever the city stands.
static func skyline(here:Node3D)->float:
	if not here.data.has("skyline"):
		var low:=INF
		for level:Dictionary in here.data.floors.values():low=minf(low,level.low)
		here.data["skyline"]=here.data.root.y+low-UNDER_STREETS
	return here.data.skyline

## A point in the air of the city, not on the land under it.
static func aloft(at:Vector3)->bool:
	if not at.is_finite() or at.y<LAND:return false
	var here:=city()
	if here==null or at.y<skyline(here):return false
	var region:=WorldLayout.region(REGION)
	return WorldLayout.footprint(region).grow(120.).has_point(Vector2(at.x,at.z))

## On the map inside the city, but on the land below it.
static func under(at:Vector3)->bool:
	if not at.is_finite():return false
	var here:=city()
	return here!=null and at.y<skyline(here) \
		and WorldLayout.footprint(WorldLayout.region(REGION)).grow(120.).has_point(Vector2(at.x,at.z))

## Metres above the highest or below the lowest floor, 0 in between.
static func off_level(here:Node3D,y:float)->float:
	var low:=INF
	var high:=-INF
	for level:Dictionary in here.data.floors.values():
		low=minf(low,level.low)
		high=maxf(high,level.high)
	var local:float=y-here.data.root.y
	return maxf(maxf(low-local,local-high),0.)

# ---- places ----

static func mine(target:String)->bool:
	return target.begins_with(PREFIX) and SPOTS.has(target.trim_prefix(PREFIX)) and city()!=null

static func key_of(target:String)->String:
	return target.trim_prefix(PREFIX) if target.begins_with(PREFIX) else ""

static func label(target:String)->String:
	return str(SPOTS.get(key_of(target),{}).get("label",target))

static func _vector(raw:Variant)->Vector3:
	return Vector3(raw[0],raw[1],raw[2]) if raw is Array and raw.size()==3 else Vector3.INF

## {"pos","yaw"} in the art's frame. The art turns a place's local +Z to the street, and a customer's
## +Z to the counter.
static func spot(key:String)->Dictionary:
	if _spots.has(key):return _spots[key]
	var row:Dictionary=SPOTS.get(key,{})
	var here:=city()
	if row.is_empty() or here==null:return {}
	var found:={"pos":_vector(row.get("at")),"yaw":0.}
	if row.has("from"):
		var art:Dictionary=here.places().get(row.from[0],{}).get(row.from[1],{})
		if art.is_empty():return {}
		var at:Vector3=_vector(art.at.pos)
		var yaw:=deg_to_rad(float(art.at.yaw))
		if row.has("stand"):
			for stand:Dictionary in art.get("stand",[]):
				if str(stand.id).ends_with("/"+str(row.stand)):
					at=_vector(stand.pos)
					yaw=deg_to_rad(float(stand.yaw))
		else:
			at+=Vector3.BACK.rotated(Vector3.UP,yaw)*float(row.out)
		found={"pos":at,"yaw":yaw}
	if not found.pos.is_finite():return {}
	_spots[key]=found
	return found

## Where a place is reached, with or without its zone loaded. The survey of the loaded city wins.
static func point(target:String)->Vector3:
	var key:=key_of(target)
	var here:=city()
	if here==null or not SPOTS.has(key):return Vector3.INF
	var owner_:Node=here.part("life")
	if owner_!=null:
		var proven:Vector3=owner_.reached(key)
		if proven.is_finite():return proven
	var row:=spot(key)
	return here.data.root+row.pos if not row.is_empty() else Vector3.INF

static func facing(key:String)->Vector3:
	var row:=spot(key)
	return Vector3.BACK.rotated(Vector3.UP,row.yaw) if not row.is_empty() else Vector3.INF

## Where somepony works in a shop: the first `service` row of the art.
static func service(key:String)->Dictionary:
	var here:=city()
	var row:Dictionary=SPOTS.get(key,{})
	if here==null or not row.has("shop"):return {}
	var rows:Array=here.places().get("shops",{}).get(row.shop,{}).get("service",[])
	if rows.is_empty():return {}
	var yaw:=deg_to_rad(float(rows[0].yaw))
	return {"at":here.data.root+_vector(rows[0].pos),"face":Vector3.BACK.rotated(Vector3.UP,yaw)}

## What the shops' own owner says about one of them, or {} before it is here.
static func venue(key:String)->Dictionary:
	var here:=city()
	var id:=str(SPOTS.get(key,{}).get("shop",""))
	if here==null or id=="":return {}
	var shops:Node=here.part("shops")
	if shops==null or not shops.has_method("venues"):return {}
	var all:Variant=shops.venues()
	if all is Dictionary:
		var row:Variant=all.get(id,all.get(key))
		return row if row is Dictionary else {}
	if all is Array:
		for row:Variant in all:
			if row is Dictionary and str(row.get("id",row.get("key",""))) in [id,key]:return row
	return {}

static func hours(key:String)->Array:
	var row:=venue(key)
	var own:Variant=row.get("hours")
	if own is Array and own.size()==2:return [float(own[0]),float(own[1])]
	if own is Vector2:return [own.x,own.y]
	return HOURS.get(key,USUAL_HOURS)

# ---- the working week ----

static func weekday(day:int)->int:
	return posmod(day-1,7)+1

const PILOT_DUTY:="res://world/life/day/actions/fly_balloon.gd"

## Work or training before three in the afternoon: she goes to bed in time the night before. So does
## the balloon's pilot, every night: whoever wants to come up here by day counts on her.
static func early(id:String,day:int)->bool:
	if city()==null:return false
	if ResourceLoader.exists(PILOT_DUTY) and id in (load(PILOT_DUTY) as Script).get_script_constant_map().get("RIDE_PILOTS",[]):return true
	var row:Array=DUTIES.get(id,[])
	var drill:Array=PRACTICE.get(id,[])
	return row.size()==4 and float(row[1])<15. and weekday(day) in row[3] or drill.size()==3 and float(drill[0])<15. and weekday(day) in drill[2]

static func due(id:String,day:int,key:String)->bool:
	var row:Array=DUTIES.get(id,[])
	return row.size()==4 and row[0]==key and weekday(day) in row[3]

## Who is expected behind that counter or at that line at this hour.
static func staff(key:String,day:int,hour:float)->Array[String]:
	var names:Array[String]=[]
	for id:String in DUTIES:
		if due(id,day,key) and hour>=DUTIES[id][1] and hour<DUTIES[id][2]:names.append(id)
	return names

static func _step(action:String,handler:String,key:String,phrase:String,start:float,until:float)->Dictionary:
	return {"action":action,"handler":handler,"target":PREFIX+key,"item":"","reason":"","phrase":phrase,"posture":"stand",
		"minutes":(until-start)*60.,"start":start,"until":until,"night":false,"routine":true,"fixed":true}

static func _duties(id:String,day:int,info:Dictionary)->Array:
	var out:Array=[]
	var wake:=float(info.get("wake",7.))
	var bed:=float(info.get("bed",22.))
	var row:Array=DUTIES.get(id,[])
	if not row.is_empty() and due(id,day,row[0]):
		# She sets off in time for the opening, but never before she is up.
		var from:=maxf(float(row[1])-.4,wake)
		var to:=minf(float(row[2]),bed)
		if to-from>=1.:
			if row[0]=="weather_factory":out.append(_step("sky_shift",WORK,row[0],"work the rainbow line at the {target}",from,to))
			else:out.append(_step("sky_counter",WORK,row[0],"help at the counter at {target}",from,to))
	var idle:=func(start:float,until:float)->bool:
		return start>=wake and until<=bed and out.all(func(s:Dictionary)->bool:return s.until<=start or s.start>=until)
	var drill:Array=PRACTICE.get(id,[])
	if not drill.is_empty() and weekday(day) in drill[2] and idle.call(drill[0],drill[1]):
		out.append(_step("sky_practice",WORK,"stadium","practise flying at {target}",drill[0],drill[1]))
	if weekday(day)==SHOW[0] and idle.call(SHOW[1],SHOW[2]):
		if id in FLIERS:out.append(_step("sky_show",WORK,"stadium","fly at the open practice at {target}",SHOW[1],SHOW[2]))
		elif posmod(hash("%s/%d/open practice"%[id,day]),100)<TURNOUT:
			var seat:=_step("sky_watch",VISIT,"stadium","watch the open practice at {target}",SHOW[1]-.35,SHOW[2])
			seat.posture="sit"
			out.append(seat)
	return out

# ---- her free hours ----

## The place she likes best, for somebody whose home up here is not known.
static func haunt(id:String)->String:
	var liked:Array=PREFER.get(id,OPEN_AIR).filter(func(key:String)->bool:return not SPOTS[key].has("shop"))
	return PREFIX+str(liked[posmod(hash(id),liked.size())])

static func _pick(id:String,hour:float,action:String,roll:int)->String:
	var pool:Array=OPEN_AIR
	match action:
		"eat","eat_hayburger","buy_cider","drink_fountain":pool=["pie","pie","pies","sweets"]
		"buy":pool=["books","tent","flowers","sweets","pies"]
		"stargaze":pool=["east_belvedere","west_belvedere"]
		"read","nap","bench_rest","spa_walk_in":pool=SITTING
		"swim","sunbathe","fish":pool=["harbour","west_belvedere","east_belvedere"]
		"pick_flowers":pool=["flowers","square"]
		_:
			if posmod(roll,3)!=0:pool=PREFER.get(id,OPEN_AIR)
	var key:=str(pool[posmod(roll>>3,pool.size())])
	# Nobody stands before a shut counter. A walk through the square is always open.
	if SPOTS[key].has("shop"):
		var open:=hours(key)
		if hour<open[0] or hour>open[1]-.5:return "square" if hour<21. else "east_belvedere"
	return key

static func _outing(key:String,original:Dictionary)->Dictionary:
	var stop:=original.duplicate()
	var action:=str(original.action)
	stop.target=PREFIX+key
	stop.item=""
	stop.reason=""
	stop.handler=VISIT
	stop.posture=str(original.get("posture","stand"))
	if key in EATERIES and action!="buy":
		stop.action="sky_snack"
		stop.phrase="stop for a bite at {target}"
	elif SPOTS[key].has("shop"):
		stop.action="sky_browse"
		stop.phrase="look at what they have at {target}"
	else:
		stop.action="sky_walk"
		stop.phrase="take a walk to {target}"
		match action:
			"stargaze":stop.phrase="watch the stars from {target}"
			"read":stop.phrase="read a book at {target}"
			"nap","bench_rest":stop.phrase="sit down for a while at {target}"
		if action in ["read","nap","bench_rest"]:stop.posture="sit"
		if key.ends_with("belvedere") and action not in ["stargaze"]:stop.posture="stand"
	return stop

## Can this step be done where she lives, as it was rolled?
static func _near_home(step:Dictionary,info:Dictionary)->bool:
	var target:=str(step.get("target",""))
	if step.handler=="joyride" or target in ["","home"] or mine(target):return true
	if step.handler=="visit":return info.get("residences",{}).get(target,"")==REGION
	# Every landmark, spot and work station of the ordinary tables is down in the valley.
	return not target.contains(":")

static func local(id:String,day:int,info:Dictionary,steps:Array)->Array:
	# Someone without wings never gets a step on the clouds.
	if info.get("region","")!=REGION or not info.get("wings",false) or city()==null:return steps
	var duties:=_duties(id,day,info)
	var out:Array=[]
	for i:int in steps.size():
		var step:Dictionary=steps[i]
		var hers:bool=step.get("routine",false) or step.get("fixed",false) or step.get("injected",false)
		if hers:
			# A meeting or another promise keeps its hour. Work gives way to it.
			duties=duties.filter(func(d:Dictionary)->bool:return d.until<=step.start or d.start>=step.until)
			out.append(step)
			continue
		if _near_home(step,info):
			out.append(step)
			continue
		var roll:=absi(hash("cloudsdale/%s/%d/%d"%[id,day,i]))
		if step.handler=="visit":
			var friend:=_friend(id,info,roll)
			if friend!="" and posmod(roll,5)<3:
				var tea:=step.duplicate()
				tea.action="visit"
				tea.target=friend
				tea.reason=""
				tea.phrase="visit {target}"
				out.append(tea)
				continue
		out.append(_outing(_pick(id,step.start,str(step.action),roll),step))
	for duty:Dictionary in duties:
		out=out.filter(func(s:Dictionary)->bool:return s.start>=duty.until or s.until<=duty.start or s.get("fixed",false))
	out.append_array(duties)
	out.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.start<b.start)
	return out

## A friend who lives up here. Somepony she likes comes first, else a neighbour.
static func _friend(id:String,info:Dictionary,roll:int)->String:
	var homes:Dictionary=info.get("residences",{})
	for pool:Array in [info.get("friends",[]),homes.keys()]:
		var here:Array=pool.filter(func(p:Variant)->bool:return str(p)!=id and homes.get(p,"")==REGION)
		here.sort()
		if not here.is_empty():return str(here[posmod(roll>>5,here.size())])
	return ""

# ---- what a pony can say ----

## The words of the schedules for places up here (world/ai/characters/LOCATION_IDS.md).
const STAGE:={"cloudsdale_race_track":"stadium"}
const FAMILY:={"flustershy_parents_home":"her parents’ house in Cloudsdale","blue_fast_parents_home":"her parents’ house in Cloudsdale"}

static func stage(location:String)->String:
	if city()==null:return ""
	if FAMILY.has(location):return FAMILY[location]
	return label(PREFIX+STAGE[location]) if STAGE.has(location) else ""

## Where somebody in the city stands, in plain words, or "" outside it.
static func words(at:Vector3)->String:
	if not aloft(at):return ""
	var here:=city()
	var level:=str(here.floor_at(at))
	if level=="":return ""
	var best:=""
	var gap:=26.
	for key:String in SPOTS:
		var row:=spot(key)
		if row.is_empty():continue
		if level in SPOTS[key].seats or level==str(SPOTS[key].get("shop","")):return "at "+str(SPOTS[key].label)
		var d:float=(here.data.root+row.pos).distance_to(at)
		if d<gap:
			gap=d
			best=str(SPOTS[key].label)
	if gap<9.:return "at "+best
	if level.begins_with("home-") or level=="shy_home":return "at a home on the clouds of Cloudsdale"
	return "on a cloud street of Cloudsdale"+(" near "+best if best!="" else "")
