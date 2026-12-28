extends RefCounted
## Reuse the seeded activity and time of a vanilla day roll. A resident of
## the capital has her own set of public places for that activity. This
## never reroutes commands, promises, custom destinations or train trips.
const REGION := "cantertown"
const PREFIX := "landmark:cantertown_"
const OUTINGS := {
	"go_to":"go_to", "read":"go_to", "eat":"go_to", "buy":"shop",
	"eat_hayburger":"eat_at_hayburger", "spa_walk_in":"spa_walk_in", "stargaze":"go_to",
	"nap":"go_to", "fish":"fish_at_dock", "buy_cider":"shop", "bench_rest":"bench_rest",
	# The valley's river, fountains, meadows and ice are a train ride away.
	"drink_fountain":"drink_at_fountain", "swim":"seasonal/swim", "sunbathe":"seasonal/sunbathe",
	"snow_play":"seasonal/snow_play", "build_snowman":"seasonal/build_snowman", "skate":"seasonal/skate",
	"rake_leaves":"seasonal/rake_leaves", "pick_flowers":"seasonal/pick_flowers"
}
const VALLEY := [
	"landmark:fountain_01", "landmark:bridge_01", "landmark:bridge_02", "landmark:bridge_03",
	"landmark:schoolhouse_theatre_01", "landmark:windmill_01", "landmark:windmill_02",
	"landmark:trainstation_01", "landmark:airballoon_01", "landmark:spa_01",
	"landmark:goldenoaklibrary_01", "landmark:town_hall", "landmark:appleacres_barned_01",
	"landmark:kiosk_01_01", "landmark:kiosk_02_01", "landmark:rarityboutique_01",
	"landmark:sugarcube_corner", "landmark:horseville_market", "landmark:cloudsdale_hotdogstand_01",
	"landmark:burger_joint_01", "station:fishing_dock", "job:cider_stand", "spot:bench"
]
# Local feet, measured on the open side of each furnished counter.
# The tea room is shallow. Keep the two ends apart and the door clear.
const DESKS := {
	"donuts":["cantertown:joes:diner", "Joe’s Donuts", Vector2(1.82, .35), Vector2(4.049, -.95)],
	"cafe":["cantertown:cafe:breakfast", "Little Hooves", Vector2(-.73,-.98), Vector2(1.28,-.99)],
	"dining":["cantertown:tea:service", "The Tea Garden", Vector2(-.84,-3.01), Vector2(1.22,-3.01)],
	"boutique":["cantertown:carousel:formal", "Cantertown Carousel", Vector2(-.73,-1.84), Vector2(1.33,-1.84)],
	"hat":["cantertown:milliner:crowns", "The Hat Stand", Vector2(-.62,-.39)],
	"gem":["cantertown:jewel:case", "Jewel Box", Vector2(.56,-.81)],
	"post":["cantertown:post:paper", "Royal Post", Vector2(-2.62,-.98)],
	"pets":["cantertown:pets:care", "Pet Shop", Vector2(.55,-.42)],
	"salon":["cantertown:salon:finishing", "Mane Salon", Vector2(1.38,-1.25)],
}
# Opening windows here determine when a resident helps out. Players can
# still shop at the self-service displays at any hour. No change of owner.
const DUTIES := {
	"sunny_rays":["cafe",8.5,12.,[1,3,4,6,7]],
	"sugar_belle":["donuts",10.,14.5,[1,2,3,5,6]],
	"janine_manewitz":["boutique",11.,16.,[2,3,4,6,7]],
	"twinkleshine":["dining",14.,18.,[1,2,4,5,7]]
}
const INDOORS := {
	"library":[Vector2(-3.82,-1.53), Vector2(3.84,-1.42)],
	"museum":[Vector2(-1.94,-1.15), Vector2(2.03,-.97)],
	"school":[Vector2(-2.05,.17), Vector2(2.27,.27)]
}
const PREFER := {
	"moon_dancer":["library","school","library"], "night_light":["library","museum"],
	"twilight_velvet":["garden","museum"], "lyrica_lilac":["music","pavilion"],
	"beauty_brass":["music","pavilion"], "coloratura":["music","garden"],
	"cloudy_quartz":["museum","garden"], "ms_harshwhinny":["school","guard"],
	"shining_armor":["guard","arch"], "compass_star":["dome","museum"],
	"luna":["dome","pavilion"], "prince_blueblood":["garden","labyrinth"]
}
const EATERIES := ["cafe","dining","donuts"]
const SHOPS := ["hat","gem","pets","salon","boutique","post"]
const WALK := ["garden","pavilion","labyrinth","arch","music","dome","guard"]

static func due(id: String, day: int, room: String) -> bool:
	var row: Array = DUTIES.get(id, [])
	return row.size() == 4 and row[0] == room and (posmod(day - 1, 7) + 1) in row[3]

## Somepony expected behind a counter later today does not leave town for the day.
static func rostered(id: String, day: int, hour: float) -> bool:
	var row: Array = DUTIES.get(id, [])
	return row.size() == 4 and hour < float(row[2]) and due(id, day, row[0])

static func _shift(id: String, day: int, info: Dictionary) -> Dictionary:
	var row: Array = DUTIES.get(id, [])
	if row.is_empty() or not due(id, day, row[0]) or info.get("filly", false): return {}
	var start := maxf(float(row[1]) - .47, float(info.get("wake", 7.0)))
	var end := minf(float(row[2]), float(info.get("bed", 22.0)))
	if end - start < 1.0: return {}
	return {"action":"city_shift", "target":PREFIX + str(row[0]), "handler":"city_visit",
		"phrase":"help at the counter at {target}", "posture":"stand", "minutes":(end-start)*60.,
		"start":start, "until":end, "item":"", "reason":"", "night":false, "routine":true, "fixed":true}

static func _pick(id: String, hour: float, kind: String, seed_value: int) -> String:
	var pool: Array = WALK
	match kind:
		"eat", "buy_cider", "eat_hayburger":
			if hour < 12.: pool = ["cafe","cafe","donuts"]
			elif hour < 18.: pool = ["donuts","dining","dining"]
			else: pool = ["donuts","dining"]
		"buy": pool = SHOPS
		"spa_walk_in": pool = ["salon"]
		"read": pool = ["library","library","school"]
		"stargaze": pool = ["dome","pavilion"]
		"nap", "bench_rest", "fish", "swim", "sunbathe", "snow_play", "build_snowman", "skate", "rake_leaves", "pick_flowers":
			pool = ["garden","pavilion"]
		"drink_fountain": pool = ["cafe","dining"] if hour < 12. else ["dining","donuts"]
		_:
			if posmod(seed_value, 3) != 0: pool = PREFER.get(id, ["library","garden","museum","school","music"])
	return pool[posmod(seed_value >> 3, pool.size())]

static func _outing(key: String, original: Dictionary) -> Dictionary:
	var stop := original.duplicate()
	stop.target = PREFIX + key
	stop.item = ""
	stop.reason = ""
	stop.posture = "stand"
	if key in DESKS or key in INDOORS:
		stop.handler = "city_visit"
		stop.action = "city_visit"
		stop.phrase = "look around {target}"
		if key in EATERIES:
			stop.action = "city_snack"
			stop.phrase = "stop for refreshments at {target}"
		elif key in SHOPS:
			stop.phrase = "browse the counter at {target}"
		elif key == "library": stop.phrase = "spend some time among the books at {target}"
		elif key == "museum": stop.phrase = "look at the exhibits at {target}"
	else:
		stop.action = "go_to"
		stop.handler = "go_to"
		stop.phrase = "take a walk to {target}"
	return stop

static func local(id: String, day: int, info: Dictionary, steps: Array) -> Array:
	if info.get("region", "") != REGION: return steps
	var duty := _shift(id, day, info)
	var out := []
	for i in steps.size():
		var step: Dictionary = steps[i]
		var adjustable: bool = not step.get("routine", false) and not step.get("fixed", false) and not step.get("injected", false)
		var overlaps := not duty.is_empty() and float(step.start) < float(duty.until) and float(step.until) > float(duty.start)
		var familiar: bool = adjustable and OUTINGS.get(step.action, "") == step.handler \
			and (step.target in VALLEY or str(step.target).begins_with("landmark:bridge_") or str(step.target).begins_with("landmark:fountain_"))
		var travelling: bool = adjustable and step.handler == "visit" and step.action in ["visit","visit_dash"] \
			and info.get("residences", {}).get(step.target, REGION) != REGION
		if not familiar and not travelling:
			# An optional hour with a book at home gives way to her shift.
			if overlaps and adjustable and step.action == "read" and str(step.target) == "home": continue
			# Do not displace a mod activity, home routine or meeting.
			if overlaps: duty = {}
			out.append(step)
			continue
		var seed_value := hash("cantertown/%s/%d/%d" % [id, day, i])
		var choice := _pick(id, step.start, step.action, seed_value)
		out.append(_outing(choice, step))
	if duty.is_empty(): return out
	var assigned := []
	for step: Dictionary in out:
		if float(step.start) >= float(duty.until) or float(step.until) <= float(duty.start):
			assigned.append(step)
	assigned.append(duty)
	assigned.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.start < b.start)
	return assigned

