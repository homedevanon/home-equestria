extends RefCounted
## The whole district shares these three plants and three spans. Time is
## charged once when a growing day ends, even if it ended during a rest.
const NAMES := ["Daisy","Poppy","Bluebell"]
const BLOOMS := ["Daisy","Poppy","Bell"]
const ITEMS := ["garden-daisy","garden-poppy","garden-bluebell"]
const N := 3
const DOSES:=3
# All three perennials survive a neglected garden. A well watered
# daisy keeps pace all season. Poppies prefer summer, bluebells spring.
const WATERED := {"spring":[3,2,3],"summer":[3,3,2],"autumn":[3,2,2],"winter":[0,0,0]}
const RIPE := 6
const GOOD := 2
const READY := 1
const LOOSE := 0


static func seed(day: int) -> Dictionary:
	return {"version":1,"day":day,"water_left":DOSES,"can_shared":true,"pump_ready":true,"progress":[6,3,0],"wet":[false,false,false],
		"frost":false,"rails":[0,0,0],"since":day,"wear":-1,"cycle":0,"last_duty":-1,
		"last_help":"","last_water":"","picked":0}


static func valid(row: Dictionary) -> bool:
	if row.get("version") != 1 or not row.get("frost") is bool: return false
	if row.has("season") and (not row.season is String or not WATERED.has(row.season)):return false
	# The original can was always refilled after each use. The first
	# explicit refill or pour upgrades that old, still valid record.
	if not _integer(row.get("water_left",DOSES),0,DOSES):return false
	if not row.get("can_shared",true) is bool or not row.get("pump_ready",true) is bool:return false
	for field in ["day","since","wear","cycle","last_duty","picked"]:
		if not _integer(row.get(field),-1,2147483647): return false
	for field in ["progress","wet","rails"]:
		if not row.get(field) is Array or row[field].size() != N: return false
	for i in N:
		if not _integer(row.progress[i],0,RIPE) or not row.wet[i] is bool: return false
		if not _integer(row.rails[i],LOOSE,GOOD): return false
	return true


static func _integer(n: Variant, low: int, high: int) -> bool:
	return (n is int or n is float) and n >= low and n <= high and int(n) == n


static func growth(row: Dictionary, i: int) -> String:
	if row.progress[i] >= RIPE: return BLOOMS[i]
	return "Bud" if row.progress[i] >= 3 else "Shoot"


static func needs_water(row:Dictionary,i:int)->bool:
	return i>=0 and i<N and not row.frost and not row.wet[i] and row.progress[i]<RIPE


static func source_ready(row:Dictionary)->bool:
	return not row.frost and row.get("pump_ready",true)==true


static func fill(row:Dictionary)->bool:
	if not source_ready(row) or int(row.get("water_left",DOSES))>=DOSES:return false
	row.water_left=DOSES
	return true


static func pour(row:Dictionary,i:int,who:String)->bool:
	var amount:=int(row.get("water_left",DOSES))
	if amount<1 or not water(row,i,who):return false
	row.water_left=amount-1
	return true


static func water(row: Dictionary, i: int, who: String) -> bool:
	if not needs_water(row,i):return false
	row.wet[i] = true
	row.last_water = who
	return true


static func pick(row: Dictionary, i: int) -> bool:
	if i < 0 or i >= N or row.progress[i] < RIPE: return false
	row.progress[i] = 0
	row.wet[i] = false
	row.picked = int(row.picked) + 1
	return true


static func fix(row: Dictionary, i: int, who: String) -> bool:
	if i < 0 or i >= N or row.rails[i] == GOOD: return false
	row.rails[i] = GOOD
	row.last_help = who
	if complete(row): row.wear = int(row.day) + 5 + int(row.cycle) % 4
	return true


static func complete(row: Dictionary) -> bool:
	return row.rails.all(func(stage: Variant) -> bool: return stage == GOOD)


## Stop once six dry growing days would ripen any bed. A skipped
## winter contributes no growth. Jump across its remaining days using
## the same calendar as the rest of the farm, even on a long absence.
static func _dry_days(start:int,end:int,frost:bool,calendar:Node)->int:
	if start>=end:return 0
	if not is_instance_valid(calendar) or not calendar.has_method("day_into_season") or not calendar.has_method("season_name") or not calendar.has_method("season_days"):
		return 0 if frost else mini(RIPE,end-start)
	var credits:=0
	for _span in RIPE*2+2:
		if start>=end or credits>=RIPE:break
		var left:=maxi(1,int(calendar.season_days())-int(calendar.day_into_season(start)))
		var width:=mini(end-start,left)
		if str(calendar.season_name(start))!="winter":credits+=width
		start+=width
	return mini(credits,RIPE)


static func watered_growth(row:Dictionary,i:int)->int:
	if row.frost:return 0
	var season:String=row.get("season","")
	# Older saves have no record of the season just ending. Give them
	# their original first day and start recording seasons from today.
	return int(WATERED[season][i]) if WATERED.has(season) else 3


static func advance(row: Dictionary, day: int, frost: bool, rain: bool, season:="", calendar:Node=null) -> void:
	var elapsed := maxi(0,day-int(row.day))
	if elapsed > 0:
		var later:=_dry_days(int(row.day)+1,day,frost,calendar)
		for i in N:
			var first := 0 if row.frost else (watered_growth(row,i) if row.wet[i] else 1)
			row.progress[i] = mini(RIPE,int(row.progress[i])+first+later)
			row.wet[i] = false
		row.day = day
		# The family finishes unattended jobs overnight. A loaded
		# day worker may already have done all or part of the work.
		if not complete(row) and day > int(row.since):
			for i in N: fix(row,i,"farm")
		if row.wear >= 0 and day >= row.wear:
			row.cycle = int(row.cycle)+1
			row.rails[int(row.cycle)%N] = LOOSE
			row.since = day
			row.wear = -1
	if WATERED.has(season):row.season=season
	elif row.has("season") and (row.season=="winter")!=frost:row.erase("season")
	row.frost = frost
	if rain:
		for i in N: water(row,i,"weather")
