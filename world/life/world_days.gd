extends RefCounted
## The player's day counter (2026-11-21 play test: "Why does starting a new game show Day 35? ... whatever day I start
## on should always be day 0"), and the day of the week beside it.
##
## Why Day 35: a new world does not start its clock at 0. The dev put every new world in late summer (title_screen.gd
## _start_new_game, decision D-01, 2026-11-08: "so autumn and winter arrive in the first sessions"): with 20-day
## seasons (spring 0-19, summer 20-39 ...) its clock starts on day 34, the last third of summer, and the watch showed
## the clock's day + 1. The clock's day number itself stays as it is: the seasons, the town's events and the ponies'
## week all run on it.
##
## The clock owns the origin, including a legitimate zero. The old world_start_day
## heuristic is retained only for callers without a modern clock.
##
## The week: the game's own (day_planner.gd DAYS, day 0 a Sunday), which decides school days and the ponies' weekly
## schedules, so the watch's "Sat" is a day with no school.

const KEY := "world_start_day"
const SHORT := ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
## New worlds have started in late summer since the game's build 0.3.1-maredev of 2026-11-12; a world made before it
## began on day 0, however far its clock has run since (1.0.1 player report: a world played from Day 1 to Day 53 showed
## "Day 19", taken for one begun in late summer). A world's id carries the date it was made ("world-2026-11-04-...");
## an id without one is older still.
const LATE_START_SINCE := "2026-11-12"


## Whether the world `world_id` was made before new worlds started in late summer (it began on day 0).
static func began_at_zero(world_id: String) -> bool:
	var parts := world_id.split("-")
	if parts.size() < 4 or parts[0] != "world" or not parts[1].is_valid_int(): return true
	return "%s-%s-%s" % [parts[1], parts[2], parts[3]] < LATE_START_SINCE


## The day the world began (on the game's clock).
static func start_day(tree: SceneTree, clock_day: int) -> int:
	var clock: Node = tree.root.get_node_or_null("TimeOfDay") if tree != null else null
	if clock != null and "first_day" in clock: return int(clock.get("first_day"))
	var seasons: Node = tree.get_first_node_in_group("season_state") if tree != null else null
	var context: Variant = seasons.get("context") if seasons != null else null
	var state: Variant = (context as Object).get("state") if context is Object and is_instance_valid(context) else null
	var world_id := str((context as Object).get("world_id")) if context is Object and is_instance_valid(context) else ""
	if not world_id.is_empty() and began_at_zero(world_id):
		# (also over a late-summer start this counter guessed and kept for it in 1.0 and 1.0.1)
		if state is Dictionary and int((state as Dictionary).get(KEY, 0)) != 0 and not bool((context as Object).get("_read_only")):
			(state as Dictionary)[KEY] = 0
		return 0
	if state is Dictionary and (state as Dictionary).get(KEY) != null:
		return int((state as Dictionary)[KEY])
	var days := 20
	var settings: Node = tree.root.get_node_or_null("Settings") if tree != null else null
	if settings != null and settings.has_method("season_days"): days = maxi(1, int(settings.call("season_days")))
	var late_summer := days + mini(days - 1, ceili(2.0 * days / 3.0))      # (title_screen.gd late_summer_day)
	var start := late_summer if clock_day >= late_summer else 0
	if state is Dictionary and not bool((context as Object).get("_read_only")):
		(state as Dictionary)[KEY] = start
	return start


## Player-facing dates for live pages. Calendar keys stay absolute in the records.
static func player_day(calendar_day: int = -1) -> int:
	var tree := Engine.get_main_loop() as SceneTree
	var clock: Node = tree.root.get_node_or_null("TimeOfDay") if tree != null else null
	if clock != null and clock.has_method("day_number"): return int(clock.call("day_number", calendar_day))
	return maxi(1, calendar_day + 1)


## "Day 3 · Wed": the days since the world began (Day 1 its first: 2026-11-22, "it'd make more sense if your first day
## in Horseville was called day 1, rather than 0"), and the day of the week.
static func label(tree: SceneTree, clock_day: int) -> String:
	var clock: Node = tree.root.get_node_or_null("TimeOfDay") if tree != null else null
	var number: int = int(clock.call("day_number", clock_day)) if clock != null and clock.has_method("day_number") else clock_day + 1
	return "Day %d · %s" % [number, SHORT[posmod(clock_day, SHORT.size())]]
