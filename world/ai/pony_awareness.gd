extends RefCounted
## Bounded semantic perception from game state, never from guessed mesh names.
const LAYOUT := preload("res://world/world_layout.gd")
const CRADLE_REST := preload("res://world/characters/locomotion/cradle_rest.gd")
const BED_FIT := preload("res://world/life/bed_fit.gd")
const VIEW_RANGE := 24.0
const HEARING_RANGE := 12.0
const MAX_PEERS := 12
const MAX_OBJECTS := 6
const EVENT_LIFETIME := 20.0
## Weather kinds (weather.gd) that reach dialogue; windy and cloudy stay out of it.
const NOTICED_WEATHER := ["mist", "fog", "drizzle", "sunshower", "rain", "storm", "hail", "snow", "gathering", "blizzard"]
const PLACES := preload("res://world/navigation/place_directory.gd")
## Pegasus-only cloud floors (the Cloudominium).
const CLOUD_LAYER := 1 << 18
## Season facts (M-SEA-19, W2-SEAS-H 2026-11-08): one short "Around you" line, only when notable.
const SEASON_WORLD := preload("res://world/life/day/actions/seasonal/season_world.gd")
const DEEP_SNOW := 0.6
const FRESH_SNOW := 0.5
const SNOWMAN_RANGE := 20.0
const PILE_RANGE := 12.0
## Active towns keep the actual warning in the observer’s witness log.
const MIND_YOUR_HEAD := preload("res://world/ai/awareness_events/mind_your_head.gd")
const SKY := preload("res://world/cloudsdale/sky_day.gd")
const INDOORS := preload("res://world/buildings/indoors.gd")
const CAPITAL := preload("res://world/cantertown/footing.gd")
var _observations: Dictionary = {}
var last_ray_count := 0
var held_items: Callable
var nearby: WeakRef


func forget(id: String) -> void:
	_observations.erase(id)


static func point(node: Node3D) -> Vector3:
	return node.listen_point() if node.has_method("listen_point") else node.global_position


static func forward(node: Node3D) -> Vector3:
	if node.has_method("awareness_forward"): return node.awareness_forward()
	return -node.global_basis.z.normalized()


## A new world's directors make new awareness: its ducks and who heard of them start fresh.
func _init() -> void:
	MIND_YOUR_HEAD.reset()

func clear_path(observer: Node3D, target: Vector3, target_node: Node = null) -> bool:
	var origin := point(observer)
	if origin.distance_squared_to(target) < 0.0001: return true
	var excluded: Array[RID] = []
	if observer is CollisionObject3D: excluded.append(observer.get_rid())
	var query := PhysicsRayQueryParameters3D.create(origin, target, 1, excluded)
	last_ray_count += 1
	var hit := observer.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty(): return true
	var collider: Node = hit.get("collider")
	return is_instance_valid(target_node) and (collider == target_node or target_node.is_ancestor_of(collider))


func can_hear(observer: Node3D, source: Node3D, distance: float) -> bool:
	return is_instance_valid(source) and source.is_inside_tree() and point(observer).distance_to(point(source)) <= distance \
		and clear_path(observer, point(source), source)


func visible(observer: Node3D, target: Node3D) -> bool:
	return target.is_visible_in_tree() and sees_peer(observer, target)


## A crowd renderer hiding a model is not an obstruction. Reuse this
## cone, physical eye points, distance and world ray even when AI is off.
func sees_peer(observer: Node3D, target: Node3D) -> bool:
	var direction := point(target) - point(observer)
	return direction.is_finite() and direction.length_squared() <= VIEW_RANGE*VIEW_RANGE \
		and (direction.length() < 0.1 or forward(observer).dot(direction.normalized()) >= -0.25) \
		and clear_path(observer, point(target), target)


## Where something is from the observer's own facing: "ahead", "ahead-left", "left",
## "behind-left", "behind", "behind-right", "right", "ahead-right".
static func bearing(observer: Node3D, target: Vector3) -> String:
	var to := target - point(observer); to.y = 0.0
	if to.length() < 0.3: return "right here"
	var fwd := forward(observer); fwd.y = 0.0
	if fwd.length_squared() < 0.0001: fwd = Vector3.FORWARD
	var angle := rad_to_deg(fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP))
	# Positive angle = counter-clockwise seen from above = to her left.
	var sectors := ["ahead", "ahead-left", "left", "behind-left", "behind", "behind-right", "right", "ahead-right"]
	return sectors[int(floor(fposmod(angle + 22.5, 360.0) / 45.0))]


## Distances as she would say them, not metres.
static func distance_words(metres: float) -> String:
	if metres < 1.6: return "right beside you"
	if metres < 5.0: return "a few steps away"
	if metres < 12.0: return "nearby"
	if metres < 24.0: return "across the way"
	return "far off"


## Height difference words when it matters (more than a body height).
static func height_words(delta: float) -> String:
	if delta > 1.5: return ", higher up"
	if delta < -1.5: return ", lower down"
	return ""


## What a facing direction points at among named things, if anything, within 25 degrees.
static func facing_target(origin: Vector3, direction: Vector3, named: Array) -> String:
	var best := ""
	var best_dot := cos(deg_to_rad(25.0))
	direction.y = 0.0
	if direction.length_squared() < 0.0001: return ""
	direction = direction.normalized()
	for entry: Dictionary in named:
		var to: Vector3 = Vector3(entry.position) - origin; to.y = 0.0
		if to.length() < 0.5: continue
		var dot := direction.dot(to.normalized())
		if dot > best_dot: best_dot = dot; best = str(entry.name)
	return best


static func place_at(position: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_distance := INF
	var best_area := INF
	for region: Dictionary in LAYOUT.regions():
		if bool(region.get("future_island", false)): continue
		var distance := LAYOUT.distance_to(region, position)
		# Floating cities cannot claim the ground directly beneath them.
		if region.get("kind", "") == "sky_city" or region.get("id", "") == "cloudsdale":
			# The city itself says how high its streets go. The number in the layout is for its middle.
			var city: Node3D = SKY.city() if region.get("id", "") == SKY.REGION else null
			distance = maxf(distance, SKY.off_level(city, position.y) - 25.0 if city != null else absf(position.y - float(region.get("elevation", region.center[1]))) - 100.0)
		var area := LAYOUT.footprint(region).get_area()
		if distance < best_distance or (is_equal_approx(distance, best_distance) and area < best_area):
			best_distance = distance
			best_area = area
			best = {"id": region.id, "name": region.name, "distance": distance,
				"inside": distance <= 0.0, "kind": region.get("kind", ""), "zone": region.get("zone", "")}
	return best


## Standing in a house door's passage (dev 2026-10-06: a pony blocking a doorway should
## know it, so the AI can move her aside).
static func in_doorway(observer: Node3D) -> bool:
	for door: Node in observer.get_tree().get_nodes_in_group("house_doors"):
		if not door is Node3D or not door.has_method("navigation_world_box"): continue
		if (door as Node3D).global_position.distance_squared_to(observer.global_position) > 9.0: continue
		var box: AABB = door.navigation_world_box()
		if box.size != Vector3.ZERO and box.grow(0.3).has_point(observer.global_position + Vector3.UP * .2): return true
	return false

## The player's rig body (desktop, seated VR or room-scale "Body") from his head/camera: the node
## that owns `seat` (desktop_player.gd, xr_grounded_body.gd), or null.
static func player_body(head: Node) -> Node:
	var node := head
	for i in 5:
		if node == null: return null
		if "seat" in node: return node
		var body := node.get_node_or_null("Body")
		if body != null and "seat" in body: return body
		node = node.get_parent()
	return null


## How the player rests, from the game's own seat state: "lying in bed", "sitting on the couch",
## "lying on the grass", "sitting on the ground"... or "" when he is on his feet. Furniture is
## named only here, while he is on it (M-AI-03).
static func player_posture(head: Node) -> String:
	var body := player_body(head)
	if body == null: return ""
	var seat_value: Variant = body.get("seat")
	if is_instance_valid(seat_value) and seat_value is Node3D:
		var lying: bool = body.has_meta("couch_sleeping") and body.get_meta("couch_sleeping") == true
		return seat_words(seat_value as Node3D, lying)
	var surface: Variant = body.get_meta("shared_nap_surface") if body.has_meta("shared_nap_surface") else null
	if is_instance_valid(surface) and (surface as Object).has_method("rest_word"):
		return "lying on the " + str(surface.call("rest_word"))
	var driver: Variant = body.get("form_driver")
	if is_instance_valid(driver) and (driver as Object).has_method("ground_posture"):
		# On a mattress without its seat (thread fix "beds": in bed together she said they lay on the floor).
		match str(driver.call("ground_posture")):
			"sit": return "sitting on a bed" if BED_FIT.player_on_bed(body) else "sitting on the ground"
			"lie_down": return "lying in bed" if BED_FIT.player_on_bed(body) else "lying on the ground"
	return ""

## Sitting or lying on one seat, named from its furniture: "lying in bed", "sitting on the couch",
## "sitting on a wooden bench", "sitting on the floor", or "sitting on a seat".
static func seat_words(seat: Node3D, lying: bool) -> String:
	var pose := "lying" if lying else "sitting"
	var furniture: Variant = seat.get_meta("couch") if seat.has_meta("couch") else null
	var rest := str(furniture.call("rest_word")) if is_instance_valid(furniture) and (furniture as Object).has_method("rest_word") else ""
	if rest == "bed": return "lying in bed" if lying else "sitting on the bed"
	if not rest.is_empty(): return pose + " on the " + rest
	var node: Node = seat
	for i in 3:
		if node == null: break
		if node.has_meta("ai_label"):
			var label := str(node.get_meta("ai_label")).strip_edges().left(60)
			if label.is_empty(): break
			var lower := label.to_lower()
			var plain := lower.begins_with("a ") or lower.begins_with("an ") or lower.begins_with("the ") or label[0] != lower[0]
			return pose + (" on " if plain else " on the ") + label
		node = node.get_parent()
	if seat.has_meta("floor_sit") and seat.get_meta("floor_sit") == true: return pose + " on the floor"
	return "lying down" if lying else "sitting on a seat"

## How she herself rests when she is not on her feet (player bug board #52: her prompt only said
## "at rest"): "sitting", "lying down", or on the seat she holds, "sitting on the couch". "" standing.
static func own_posture(observer: Node3D) -> String:
	if not observer.has_method("posture_status"): return ""
	var status: Dictionary = observer.posture_status()
	var kind := str(status.get("kind", "stand"))
	if kind not in ["sit", "lie_down"]: return ""
	var lying := kind == "lie_down"
	# seating.gd marks a pony it seats and the seat she holds (meta "occupant").
	if observer.has_meta("seating") and observer.is_inside_tree():
		var seating: Node = observer.get_tree().get_first_node_in_group("pony_seating")
		var seats: Variant = seating.get("seats") if seating != null else null
		if seats is Array:
			for seat: Variant in seats:
				if not is_instance_valid(seat) or not seat is Node3D or not (seat as Node3D).has_meta("occupant"): continue
				if is_same((seat as Node3D).get_meta("occupant"), observer):
					var how: String = seating.manner(observer) if not lying and seating.has_method("manner") else ""
					return seat_words(seat as Node3D, lying) + (" " + how if how != "" else "")
	return "lying down" if lying else "sitting"


func _train(id: String, observer: Node3D) -> String:
	if observer.has_meta("express_passenger"):
		var coach: Variant = observer.get_meta("express_passenger")
		if is_instance_valid(coach): return coach.situation(observer)
	if not observer.is_inside_tree(): return ""
	var line := observer.get_tree().get_first_node_in_group("express_service")
	if line == null or not line.has_method("on_trip") or not line.on_trip(id): return ""
	return line.situation(observer,id)


func sample(id: String, observer: Node3D, characters: Dictionary, player: Node3D, now: float, hearing_range := HEARING_RANGE, include_present := false) -> Dictionary:
	last_ray_count = 0
	var position := observer.global_position
	var sample := {"place": place_at(position), "visible": [], "present": [], "audible": [], "objects": [],
		"held": observer.is_held() if observer.has_method("is_held") else false,
		"moving": observer.velocity.length() > 0.12 if observer is CharacterBody3D else false,
		"hoof_held": observer.is_hoof_held() if observer.has_method("is_hoof_held") else false,
		"hoofholds": observer.hoofhold_count() if observer.has_method("hoofhold_count") else 0,
		"boops": observer.boop_count() if observer.has_method("boop_count") else 0,
		"returned_boops":observer.returned_boops() if observer.has_method("returned_boops") else 0,
		"pets": observer.pet_count() if observer.has_method("pet_count") else 0,
		"kisses": observer.kiss_count() if observer.has_method("kiss_count") else 0,
		"player_distance": INF, "player_visible": false, "player_audible": false,
		"cover": "Indoor/outdoor status is unknown.", "events": [], "landmarks": [],
		"asleep": observer.get("sleeping") == true,
		"cradle": CRADLE_REST.situation(observer),
		"express": _train(id,observer),
		"riding": observer.has_meta("balloon_passenger"),
		# Flying it herself (world/vehicles/balloon/pony_pilot.gd), with or without Anon aboard.
		"piloting": observer.has_meta("balloon_pilot"),
		"anon_aboard": observer.has_meta("balloon_passenger") and is_instance_valid(observer.get_meta("balloon_passenger")) and observer.get_meta("balloon_passenger").has_method("holds_player") and bool(observer.get_meta("balloon_passenger").holds_player(observer.get_meta("balloon_passenger").get("_player"))),
		"aloft": observer.has_meta("balloon_passenger") and is_instance_valid(observer.get_meta("balloon_passenger")) and not bool(observer.get_meta("balloon_passenger").get("landed"))}
	var previous: Dictionary = _observations.get(id, {})
	var named: Array = []
	if is_instance_valid(player) and player.is_inside_tree():
		sample.player_distance = point(observer).distance_to(point(player))
		sample.player_visible = visible(observer, player)
		sample.player_audible = can_hear(observer, player, hearing_range)
		sample.player_bearing = bearing(observer, point(player))
		sample.player_height = point(player).y - point(observer).y
		# Player motion from the last sample: toward, away, still, and how fast.
		var last_position: Vector3 = previous.get("player_position", Vector3.INF)
		var last_time: float = float(previous.get("time", now))
		sample.player_position = point(player)
		sample.player_speed = 0.0
		sample.player_closing = 0.0
		if last_position.is_finite() and now - last_time > 0.05 and now - last_time < 30.0:
			var moved := point(player) - last_position; moved.y = 0.0
			sample.player_speed = moved.length() / (now - last_time)
			sample.player_closing = (float(previous.get("player_distance", sample.player_distance)) - sample.player_distance) / (now - last_time)
		# Where the player is looking: at her, at something named, or away.
		var to_her := point(observer) - point(player); to_her.y = 0.0
		var gaze := -player.global_basis.z; gaze.y = 0.0
		sample.player_looking_at_you = to_her.length() > 0.2 and gaze.length_squared() > 0.0001 and gaze.normalized().dot(to_her.normalized()) > 0.8
		# Seen sitting or lying (and on what), it replaces his motion words (player bug board #52).
		# Heard close by and unobstructed, his voice tells her too: facing away from the bed he lay in,
		# she was told he was "standing still" and answered "you are still standing".
		sample.player_posture = player_posture(player) if sample.player_visible or sample.player_audible else ""
	sample.own_posture = own_posture(observer)
	# Read current hands for each observation. Never carry an earlier held item into
	# a later prompt, and never infer an unseen item merely from hearing the player.
	sample.player_items = []
	if sample.player_visible and held_items.is_valid():
		var current: Array = held_items.call()
		for entry: Dictionary in current:
			var item: Node3D = entry.get("node") as Node3D
			if is_instance_valid(item) and item.is_inside_tree() and not item.is_queued_for_deletion() and visible(observer, item):
				sample.player_items.append({"id":str(entry.get("id", "")), "name":str(entry.get("name", "an object")), "hand":str(entry.get("hand", ""))})
	sample.time = now
	var navigator := observer.get_node_or_null("Navigator")
	if navigator != null and navigator.has_method("awareness_places"):
		sample.landmarks = navigator.awareness_places()
		for landmark: Dictionary in sample.landmarks:
			if navigator.has_method("command_location"):
				var where: Vector3 = PLACES.resolve(observer.get_tree(), str(landmark.id))
				if not where.is_finite(): where = navigator.command_location(str(landmark.id))
				if where.is_finite():
					landmark.bearing = bearing(observer, where)
					named.append({"name": landmark.name, "position": where})
	# Ground under her hooves from the walk grid: water, a road or path, slope.
	sample.ground = ""
	var service: Variant = navigator.get("_service") if navigator != null else null
	if is_instance_valid(service) and "grid" in service:
		var data: Dictionary = service.grid.snapshot()
		var column: Vector2i = WalkGrid.column(position)
		for span in WalkGrid.SPANS:
			var cell: Dictionary = WalkGrid.sample(data, Vector3i(column.x, span, column.y))
			if cell.is_empty() or absf(float(cell.height) - position.y) > 1.0: continue
			var words: PackedStringArray = []
			if float(cell.get("water", 0.0)) > 0.05: words.append("standing in water")
			elif float(cell.get("trail", 0.0)) > 0.5: words.append("on a road or path")
			else: words.append("on open ground")
			if float(cell.get("slope", 0.0)) > 12.0: words.append("on a slope")
			sample.ground = ", ".join(words)
			break
	# Sky and light.
	var clock: Node = observer.get_node_or_null("/root/TimeOfDay")
	if clock != null and clock.has_method("daylight"):
		var daylight: float = clock.daylight()
		var golden: float = clock.golden_amount() if clock.has_method("golden_amount") else 0.0
		if daylight < 0.05:
			var moon: float = clock.moon_lit_fraction() if clock.has_method("moon_lit_fraction") else 0.5
			sample.sky = "night, " + ("bright moonlight" if moon > 0.6 else ("a thin moon" if moon > 0.15 else "dark, no moon"))
		elif daylight < 0.5: sample.sky = "twilight, the light is going" if float(clock.hours) > 12.0 else "dawn, the light is coming up"
		elif golden > 0.4: sample.sky = "golden low sun"
		else: sample.sky = "full daylight"
	var weather: Node = observer.get_tree().get_first_node_in_group("weather") if observer.is_inside_tree() else null
	# Only weather Anon plainly sees or feels: windy and cloudy spells made every chat about gusts.
	if weather != null and weather.kind in NOTICED_WEATHER:
		var local: String = weather.describe_at(position) if weather.has_method("describe_at") else weather.describe()
		if not local.is_empty():
			sample.sky = (str(sample.get("sky", "")) + ", " if sample.has("sky") else "") + local
	if weather != null and weather.has_method("describe_season"):
		sample.season = weather.describe_season()
	var candidates: Array = []
	for other_id in characters:
		if other_id == id: continue
		var other: Variant = characters[other_id].node
		if not is_instance_valid(other) or not other.is_inside_tree(): continue
		var distance := point(observer).distance_to(point(other))
		if distance <= VIEW_RANGE:
			candidates.append({"id": other_id, "node": other, "distance": distance,
				"name": characters[other_id].profile.get("name", other_id)})
	candidates.sort_custom(func(a, b): return a.distance < b.distance)
	for candidate: Dictionary in candidates.slice(0, MAX_PEERS):
		var other: Node3D = candidate.node
		# Silent company still exists behind your shoulder. Ignore the view cone while
		# retaining acoustic obstruction and distance; do not infer company across walls.
		var seen := visible(observer, other)
		var nearby: bool = include_present and candidate.distance <= 5.0
		var heard: bool = candidate.distance <= hearing_range and (seen or ((nearby or (other.has_method("is_speaking") and other.is_speaking())) and can_hear(observer, other, hearing_range)))
		var near: bool = nearby and (seen or heard)
		if near: sample.present.append({"id": candidate.id, "name": candidate.name, "distance": candidate.distance, "bearing": bearing(observer, point(other))})
		if seen:
			sample.visible.append({"id": candidate.id, "name": candidate.name, "distance": candidate.distance, "bearing": bearing(observer, point(other))})
			named.append({"name": candidate.name, "position": point(other)})
		if other.has_method("is_speaking") and other.is_speaking() and heard:
			sample.audible.append(candidate.name)
	# Optional explicitly named objects: no mesh-name guessing, no tree traversal.
	var objects: Array = []
	for object in observer.get_tree().get_nodes_in_group("ai_observable"):
		if is_instance_valid(object) and object is Node3D and object.has_meta("ai_label"):
			var distance := point(observer).distance_to(point(object))
			if distance <= VIEW_RANGE: objects.append({"node": object, "distance": distance})
	objects.sort_custom(func(a, b): return a.distance < b.distance)
	for object in objects.slice(0, MAX_OBJECTS):
		if visible(observer, object.node):
			sample.objects.append({"id": str(object.node.get_meta("ai_id", "")), "name": str(object.node.get_meta("ai_label")).left(80), "distance": object.distance, "bearing": bearing(observer, point(object.node))})
			named.append({"name": str(object.node.get_meta("ai_label")).left(80), "position": point(object.node)})
	# What she faces, and what the player faces, among the named things around.
	sample.facing = facing_target(point(observer), forward(observer), named)
	sample.player_facing = ""
	if is_instance_valid(player) and player.is_inside_tree():
		sample.player_facing = facing_target(point(player), -player.global_basis.z, named)
	# Cover is a physical observation, not proof of being inside a building.
	var roof := PhysicsRayQueryParameters3D.create(point(observer) + Vector3.UP * .15, point(observer) + Vector3.UP * 8.0, 1)
	last_ray_count += 1
	if not observer.get_world_3d().direct_space_state.intersect_ray(roof).is_empty():
		sample.cover = "There is nearby cover overhead; this alone does not establish being indoors."
	sample.doorway = in_doorway(observer)
	# Any room, home or public, up to its ceiling (player reports on v0.5.1: at a table in Joe's Donuts she was told
	# she stood on top of it, and all of the capital was "a structure" hundreds of metres up).
	var room: Dictionary = INDOORS.at(observer.get_tree(), position, _own_body(observer))
	sample["space_type"]="LAND" if room.is_empty() else "HOUSE"
	if not room.is_empty():
		sample["house_id"]=room.id
		var house_name: Dictionary = PLACES.find(observer.get_tree(), room.id)
		sample.cover="HOUSE: inside "+str(house_name.get("label", room.name))+". Use its doorway to enter or leave; walls are solid."
		sample.ground="on the house floor"
	else:
		sample.footing = footing(observer, position)
		var around := season_note(observer.get_tree(), position)
		if not around.is_empty(): sample.season_note = around
	# Lying in a bed she is told so, and whose, and whether Anon lies there with her; just up out of
	# one, that too (thread fix "beds", post 43717764 and board #304: in bed together, or up beside
	# it after waking, she believed she was on the floor). Any bed: house, cloud home or wagon.
	var in_bed := BED_FIT.lying_words(observer)
	if in_bed.is_empty() and not sample.held: in_bed = BED_FIT.left_bed_words(observer)
	if not in_bed.is_empty(): sample.ground = in_bed
	sample.bed_words = not in_bed.is_empty()
	# In one bed with him she feels him there even facing away: he is present, and how he lies.
	if (in_bed.ends_with("beside Anon") or in_bed.ends_with("on Anon")) and is_instance_valid(player) and player.is_inside_tree():
		sample.player_visible = true
		sample.player_audible = true
		sample.player_posture = player_posture(player)
	# how she rests and on what (Horseville overhaul, 2026-11-21: Lyra sat on the bench by the fountain and said she sat
	# on the grass: her prompt only said what ground she stood over); and a free seat near her
	sample.rest = rest_words(observer)
	sample.seat_near = seat_near(observer)
	# Luna's dream (world/life/luna_dream.gd, player report 2026-10-25): the moon stands far above
	# the world, so the town's region, weather, landmarks and "metres above the ground" footing
	# told her Anon was not on the moon. Only a pony inside the dream's MoonDream scene gets this.
	var dream: Node = observer.get_tree().get_first_node_in_group("luna_dream")
	var on_moon := false
	var up: Node = observer.get_parent()
	while up != null and not on_moon:
		on_moon = str(up.name) == "MoonDream"; up = up.get_parent()
	if dream != null and dream.get("active") == true and on_moon:
		sample.dream = true; sample.place = {}; sample.footing = ""; sample.landmarks = []
		sample.cover = "Indoor/outdoor status is unknown."; sample.space_type = "MOON"
		sample.ground = "on the moon's grey, cratered dust"
		sample.sky = "the black sky of space, full of stars; no air, wind or weather here"
		sample.erase("season")
		sample.erase("season_note")
	# A quick lift (Horseville overhaul, 2026-11-21: "if you pick her up only for a second, then her AI wouldn't be told
	# about it", to set a pony stuck on a step back on her way without her complaining): she counts as held only once
	# Anon has held her QUIET_LIFT seconds; a lift shorter than that, however often, is never told to her. (Carrying
	# her 1.5 m away still is, by carry_reaction.gd.)
	var lifted: bool = bool(sample.held)
	sample["held_since"] = float(previous.get("held_since", now)) if lifted and bool(previous.get("lifted", false)) else now
	sample["lifted"] = lifted
	sample.held = lifted and now - float(sample.held_since) >= QUIET_LIFT
	var events: Array = previous.get("events", []).filter(func(event): return now - event.time < EVENT_LIFETIME)
	# Recent events are timed in real seconds; a sleep skips game hours in a few of them (player bug
	# board #36: a pickup before a full day's sleep read as "18 s ago"). A jump forgets them.
	var day_clock: Node = observer.get_node_or_null("/root/TimeOfDay")
	sample["clock"] = float(day_clock.day) * 24.0 + float(day_clock.hours) if day_clock != null else 0.0
	if float(sample.clock) - float(previous.get("clock", sample.clock)) >= 1.0: events = []
	if not previous.is_empty():
		if sample.held != previous.held: events.append({"time": now, "text": "The player picked you up." if sample.held else "The player put you down."})
		if sample.hoofholds > previous.get("hoofholds",0): events.append({"time":now,"text":"The player took hold of your hoof."})
		if previous.get("hoof_held",false) and not sample.hoof_held: events.append({"time":now,"text":"The player released your hoof."})
		if sample.returned_boops>previous.get("returned_boops",0):
			events.append({"time":now,"text":"After the player booped you, you tapped the offered fingertip with a front hoof."})
		if sample.boops > previous.boops: events.append({"time": now, "text": "The player booped your nose."})
		if sample.pets > previous.get("pets", 0): events.append({"time": now, "text": "The player petted your %s." % (observer.pet_region() if observer.has_method("pet_region") and observer.pet_region() != "" else "coat")})
		if sample.kisses > previous.kisses: events.append({"time": now, "text": "The player kissed your face."})
		if sample.place.get("id") != previous.place.get("id") or sample.place.get("inside") != previous.place.get("inside"):
			events.append({"time": now, "text": "Your surroundings have changed. Go by the description below."})
		var before: Array = previous.visible.map(func(peer): return peer.id)
		for peer: Dictionary in sample.visible:
			if peer.id not in before: events.append({"time": now, "text": "%s came into view." % peer.name})
		var after: Array = sample.visible.map(func(peer): return peer.id)
		for peer: Dictionary in previous.visible:
			if peer.id not in after: events.append({"time": now, "text": "%s went out of view (location unknown)." % peer.name})
	# Use the legacy sight event only for a standalone director. Avoid
	# a second hit, or sharing a warning with someone who came by later.
	if (nearby==null or nearby.get_ref()==null) and in_bed.is_empty() and not on_moon:
		var overhead:Dictionary=MIND_YOUR_HEAD.event_for(id,observer,player,now,bool(sample.player_visible))
		if not overhead.is_empty():events.append(overhead)
	sample.events = events.slice(maxi(0, events.size() - 6))
	_observations[id] = sample
	return sample


## How she rests and on what, from the game's own state: "sitting on a bench", "lying on the couch", "lying in bed",
## "sitting on the ground"... or "" when she is on her feet. The seat's name comes from its furniture (a couch's or
## bed's rest_word) or the prop it belongs to.
static func rest_words(observer: Node3D) -> String:
	if not is_instance_valid(observer) or not observer.has_method("posture_status"): return ""
	var kind := str(observer.posture_status().get("kind", "stand"))
	var lying := kind == "lie_down"
	var pose := "lying" if lying else "sitting"
	var seating: Node = observer.get_tree().get_first_node_in_group("pony_seating") if observer.is_inside_tree() else null
	var seat: Node3D = seating.call("seat_of", observer) if seating != null and seating.has_method("seat_of") else null
	if seat != null:
		var furniture: Variant = seat.get_meta("couch") if seat.has_meta("couch") else null
		var word := str(furniture.call("rest_word")) if is_instance_valid(furniture) and (furniture as Object).has_method("rest_word") else ""
		if word == "bed": return "lying in bed" if lying else "sitting on the bed"
		if not word.is_empty(): return pose + " on the " + word
		if seat.get_meta("floor_sit", false): return pose + " on the floor"
		return pose + " on " + seat_name(seat)
	if kind == "stand" and not observer.has_meta("seated"): return ""
	if observer.get("sleeping") == true: return ""        # (asleep in bed: told elsewhere)
	if observer.has_meta("seated"): return pose + " on a seat"
	return pose + (" on the ground" if INDOORS.at(observer.get_tree(), observer.global_position, _own_body(observer)).is_empty() else " on the floor")


static func _own_body(observer: Node3D) -> Array[RID]:
	var own: Array[RID] = []
	if observer is CollisionObject3D: own.append(observer.get_rid())
	return own


## A seat's name from the prop it belongs to: "a bench", "a picnic table's bench", "a chair", "a tree stump"...
static func seat_name(seat: Node3D) -> String:
	var node: Node = seat
	for i in 4:
		if node == null: break
		if node.has_meta("ai_label") and str(node.get_meta("ai_label")).strip_edges() != "":
			var label := str(node.get_meta("ai_label")).strip_edges().left(60)
			var lower := label.to_lower()
			return label if lower.begins_with("a ") or lower.begins_with("an ") or lower.begins_with("the ") else "the " + label
		var name := (str(node.name) + " " + str(node.get_meta("kit_spot_id", "")) + " " + str(node.scene_file_path.get_file())).to_lower()
		for pair: Array in [["picnic", "a picnic table's bench"], ["table", "a table's bench"], ["bench", "a bench"], ["stump", "a tree stump"],
				["chair", "a chair"], ["stool", "a stool"], ["sofa", "the sofa"], ["couch", "the couch"]]:
			if name.contains(pair[0]): return pair[1]
		node = node.get_parent()
	return "a seat"


## The nearest free seat within 8 m she could sit on, in words ("a bench about 3 m away"), or "".
static func seat_near(observer: Node3D) -> String:
	if not is_instance_valid(observer) or not observer.is_inside_tree(): return ""
	var seating: Node = observer.get_tree().get_first_node_in_group("pony_seating")
	if seating == null or not seating.has_method("free_seat_near") or not seating.has_method("seat_of") or seating.call("seat_of", observer) != null: return ""
	var seat: Node3D = seating.call("free_seat_near", observer.global_position, 8.0, observer)
	if seat == null: return ""
	return "%s about %d m away" % [seat_name(seat), maxi(1, roundi(seat.global_position.distance_to(observer.global_position)))]


## Seconds a pony may be lifted without being told she was picked up (see the quick lift in sample()).
const QUIET_LIFT := 1.0


## What she physically stands on when it is not the open ground: a roof, a bridge,
## a cloud house, a prop. Read from the collider under her hooves, never guessed.
func footing(observer: Node3D, position: Vector3) -> String:
	var excluded := _own_body(observer)
	var query := PhysicsRayQueryParameters3D.create(position + Vector3.UP * .4, position - Vector3.UP * 1.5, 1 | CLOUD_LAYER, excluded)
	last_ray_count += 1
	var hit := observer.get_world_3d().direct_space_state.intersect_ray(query)
	var ground := NAN
	if is_instance_valid(WorldTerrain.instance): ground = WorldTerrain.instance.height_at(position)
	var height: float = position.y - ground if is_finite(ground) else 0.0
	var below := "ground"
	var collider: Object = hit.get("collider")
	if not hit.is_empty() and (collider == null or collider.is_class("Terrain3D")): return ""
	# The capital's paving lies far above the height field: it is the ground there, and heights count from it.
	var capital := CAPITAL.city(observer.get_tree(), position)
	if capital != null:
		if not hit.is_empty() and CAPITAL.is_floor(capital, hit): return ""
		var paving := CAPITAL.street(capital, position, hit, excluded)
		if is_finite(paving):
			height = position.y - paving
			below = "street"
	if hit.is_empty():
		return "in mid-air, about %d m above the %s" % [roundi(height), below] if height > 2.0 else ""
	var street := SKY.words(position)
	if street != "":
		var cloud: bool = collider is CollisionObject3D and (collider as CollisionObject3D).collision_layer & CLOUD_LAYER
		return "%s, high in the sky about %d m above the land. The floor here is %s" % [street, roundi(height), "cloud, and a pony without wings falls through it" if cloud else "stone"]
	var what := ""
	var node := collider as Node
	for i in 10:
		if node == null: break
		# The balloon's basket floor is not the "top of" the balloon (play test 2026-11-16).
		if node.is_in_group("hot_air_balloons"):
			return "in the basket of the hot-air balloon, about %d m above the ground" % roundi(height) if height > 2.0 else "in the basket of the hot-air balloon"
		var interior := node.get_node_or_null("HouseInterior")
		if interior != null:
			what = "the roof of " + str(PLACES.find(observer.get_tree(), interior.place_id()).get("label", "a house"))
			break
		if node.has_meta("ai_label"):
			what = str(node.get_meta("ai_label")); break
		# The floor of a walk-in venue up its own steps (the spa, 1.7 m above the street) is not
		# its roof: ponies inside said they were stuck "on the spa roof" (game log 2026-10-29).
		if node.has_method("is_inside") and node.is_inside(position): return ""
		if str(node.name) in PLACES.TOWN_BUILDINGS:
			what = "the roof of " + str(PLACES.TOWN_BUILDINGS[str(node.name)]); break
		if capital != null and node.has_meta("house"):
			what = "the roof of a house"; break
		node = node.get_parent()
	if collider is CollisionObject3D and (collider as CollisionObject3D).collision_layer & CLOUD_LAYER:
		return "on the clouds of %s, high in the sky about %d m above the ground; only a pegasus can stand here" % [what if what != "" else "a cloud house", roundi(height)]
	if what.to_lower().contains("bridge"):
		return "on %s, %d m above the ground below" % [what, maxi(1, roundi(height))]
	if height < 1.2: return "on " + what if what != "" and not what.begins_with("the roof") else ""
	if what == "": what = "a structure"
	elif not what.begins_with("the roof"): what = "top of " + what
	return "ON %s, about %d m above the %s" % [what, roundi(height), below]


## The player may explicitly name or address another participant.
## Inside a private room, an earlier street conversation is not enough.
func implicit_listener(first: String, other: String) -> bool:
	var watch: RefCounted = nearby.get_ref() if nearby != null else null
	return watch == null or not watch.enabled or watch.shared_chat(first, other)


func remember_listeners(ids: Array) -> void:
	var watch: RefCounted = nearby.get_ref() if nearby != null else null
	if watch != null and watch.enabled: watch.chat_here(ids)


func social_note(id: String, observer: Node3D) -> String:
	var watch: RefCounted = nearby.get_ref() if nearby != null else null
	if watch == null or not watch.enabled: return ""
	return watch.book.describe(id, observer)


func describe(sample: Dictionary, player_name: String, now: float) -> PackedStringArray:
	var lines := PackedStringArray()
	var place: Dictionary = sample.place
	if sample.get("dream", false): lines.append("- Place: the moon's surface, in Anon's dream. You walk in dreams and drew his mind up here while his body sleeps safely in bed. Never deny that you are really on the moon, and do not send him to bed. He wakes when he wants.")
	elif place.is_empty(): lines.append("- Place: unknown.")
	elif place.inside: lines.append("- Place: within the mapped %s region (%s)." % [place.name, place.kind])
	else: lines.append("- Place: between mapped regions, about %.0f m from the edge of %s; not at that destination." % [place.distance, place.name])
	# Landmarks appear once, with their bearing, in "Nearby places" below (they were listed twice).
	# An unknown cover carries no decision value and is left out.
	if str(sample.cover) != "Indoor/outdoor status is unknown.": lines.append("- " + sample.cover)
	if not str(sample.get("express", "")).is_empty():
		lines.append("- " + sample.express)
	if sample.get("doorway", false):
		# The older wording ("if someone needs to get through") had ponies hearing knocks at the door
		# in every indoor chat (2026-10-28 player report). Nobody is at the door unless an event says so.
		lines.append("- You are standing in a doorway. Use [step: aside] to move if somepony walks up to pass. Otherwise, nobody is at the door.")
	if sample.get("piloting", false):
		# Her own flight (play test 2026-11-16): she is the pilot, Anon at most a passenger.
		lines.append("- You are flying Horseville's hot-air balloon yourself, standing at the helm in its basket; you look after this balloon. " + ("It is up in the air; you will bring it back down onto its pad yourself." if sample.get("aloft", false) else "It is resting on the ground at its pad.") + (" Anon is aboard as your passenger." if sample.get("anon_aboard", false) else ""))
	elif sample.get("riding", false):
		lines.append("- You are in the basket of Anon's hot-air balloon, riding with him. " + ("It is up in the air, drifting over Equestria. You can step off once it lands and the gate opens." if sample.get("aloft", false) else "It is resting on the ground with the gate open."))
	if sample.get("asleep", false):
		if sample.get("cradle", "") == "asleep": lines.append(CRADLE_REST.ASLEEP_LINE)
		else: lines.append("- It is night and you were fast asleep, " + ("lying in bed" if str(sample.get("ground", "")).begins_with("lying in") else "lying down") + " with your eyes shut. A voice has barely woken you up. You're drowsy and yawning, and you'd rather go back to sleep. Stay in bed unless you decide to get up, in which case call wake_up().")
	if str(sample.get("footing", "")) != "":
		lines.append("- Where you stand: %s. Never deny being up here, and do not make up any ladder, stairs, or other way down unless it is listed here." % sample.footing)
	# Bridal carried (cradle_rest.gd), she knows how she is being held.
	var cradled: bool = sample.get("cradle", "") in ["cradled", "drowsy"]
	var body := (CRADLE_REST.BODY_WORDS if cradled else "being held in the player's arms right now") if sample.held else ("moving" if sample.moving else "at rest")
	# Sitting or lying, she is told how and on what (board #52); her bed words already say "lying in".
	var resting := str(sample.get("own_posture", ""))
	# (Horseville overhaul, rest_words(): the seat's own name, "sitting on a bench", where the game's words name none)
	var rest := str(sample.get("rest", ""))
	if resting in ["sitting", "lying down", "sitting on a seat"] and not rest.is_empty(): resting = rest
	if not sample.held and not sample.moving and not resting.is_empty() and not str(sample.get("ground", "")).begins_with("lying"): body = resting
	# (the ground under her is not where she is when she is up on a seat or couch; her bed words always stay)
	var up_on_seat := rest.contains(" on ") and not rest.ends_with("on the ground") and not rest.ends_with("on the floor")
	if str(sample.get("ground", "")) != "" and (not up_on_seat or bool(sample.get("bed_words", false))): body += ", " + str(sample.ground)
	if str(sample.get("facing", "")) != "": body += ", facing " + str(sample.facing)
	lines.append("- Your body: %s." % body)
	if rest.contains(" on ") and not rest.ends_with("ground") and not rest.ends_with("floor"):
		lines.append("- You are %s right now. This is certain: never say you are on the ground or the grass." % rest)
	elif str(sample.get("seat_near", "")) != "" and not sample.held:
		lines.append("- Seat near you: %s (sit_on_seat sits you on it)." % sample.seat_near)
	if sample.get("cradle", "") == "drowsy": lines.append(CRADLE_REST.DROWSY_LINE)
	if str(sample.get("sky", "")) != "": lines.append("- Light: %s." % sample.sky)
	if str(sample.get("season_note", "")) != "": lines.append("- Around you: %s." % sample.season_note)
	if sample.player_visible or sample.player_audible:
		var motion := str(sample.get("player_posture", ""))
		var speed: float = float(sample.get("player_speed", 0.0))
		var closing: float = float(sample.get("player_closing", 0.0))
		if not motion.is_empty(): pass
		elif speed > 4.5: motion = "running " + ("toward you" if closing > 1.0 else ("away from you" if closing < -1.0 else "past you"))
		elif speed > 0.4: motion = "walking " + ("toward you" if closing > 0.3 else ("away from you" if closing < -0.3 else "past you"))
		elif sample.player_visible: motion = "standing still"
		var gaze := "looking at you" if sample.get("player_looking_at_you", false) else ("looking at " + str(sample.player_facing) if str(sample.get("player_facing", "")) != "" else "looking elsewhere")
		# Both flags true is the usual case and needs no words (2026-10-22 token diet).
		var reach := "" if sample.player_visible and sample.player_audible else (" Heard, not seen." if sample.player_audible else " Seen, but not within unobstructed speaking range.")
		# Unseen, his stance and gaze are not claimed (board #52: a pony facing away from his bed was
		# told he stood still); seen, the line is as before.
		var parts := PackedStringArray([str(sample.get("player_bearing", "nearby")), distance_words(sample.player_distance) + height_words(float(sample.get("player_height", 0.0)))])
		if not motion.is_empty(): parts.append(motion)
		if sample.player_visible: parts.append(gaze)
		lines.append("- The player (%s) is %s.%s" % [player_name, ", ".join(parts), reach])
	else: lines.append("- The player is not currently seen or within unobstructed speaking range; do not claim to know their position.")
	if sample.player_visible:
		var carried := PackedStringArray()
		for item: Dictionary in sample.get("player_items", []):
			var hand := str(item.get("hand", ""))
			var where := " in the " + hand + " hand" if hand in ["left", "right"] else ""
			carried.append(str(item.name) + where)
		if not carried.is_empty(): lines.append("- Items the player visibly holds now (seen, not stored inventory or proof of a gift): " + "; ".join(carried) + ".")
	var peers := PackedStringArray()
	for peer: Dictionary in sample.visible: peers.append("%s (%s, %s)" % [peer.name, peer.get("bearing", "nearby"), distance_words(peer.distance)])
	lines.append("- Other ponies currently visible: " + (", ".join(peers) if not peers.is_empty() else "none detected"))
	var present := PackedStringArray()
	var seen_ids: Array = sample.visible.map(func(peer): return peer.get("id", peer.name))
	for peer: Dictionary in sample.get("present", []):
		if peer.get("id", peer.name) in seen_ids: continue # already listed as visible: right here
		present.append("%s (%s, %s)" % [peer.name, peer.get("bearing", "nearby"), distance_words(peer.distance)])
	if not present.is_empty(): lines.append("- Also physically right here with you, including behind you: " + ", ".join(present) + ". Do not ask where one of these ponies is or act like she is absent.")
	if not sample.audible.is_empty(): lines.append("- Currently audible voices: " + ", ".join(sample.audible))
	for object: Dictionary in sample.objects: lines.append("- Visible object: %s (%s, %s)." % [object.name, object.get("bearing", "nearby"), distance_words(object.distance)])
	if not sample.get("landmarks", []).is_empty():
		var spots: PackedStringArray = []
		for landmark: Dictionary in sample.landmarks:
			spots.append("%s (%s, %s)" % [landmark.name, landmark.get("bearing", "somewhere"), distance_words(float(landmark.distance))])
		lines.append("- Nearby places: " + ", ".join(spots) + ". Directions are from where you face.")
	if sample.get("hoof_held",false): lines.append("- The player holds one of your hooves while you stand on the others.")
	for event: Dictionary in sample.events: lines.append("- %.0f s ago: %s" % [maxf(0.0, now - event.time), event.text])
	return lines


## Outdoors only, and only what stands out: fresh or deep snow where she is, a snowman Anon built
## close by (W2-SEAS-F snowmen: group "snowmen", `by` == "player"), leaf piles round her
## in autumn (W2-SEAS-E LeafPiles.piles_near(at, radius)). "" most of the time. A few node
## reads per sample (10 Hz round robin, only while Anon is about); no rays.
static func season_note(tree: SceneTree, at: Vector3) -> String:
	var seasons := SEASON_WORLD.state(tree)
	if seasons == null: return ""
	var facts := PackedStringArray()
	var snow := SEASON_WORLD.snow_here(tree, at)
	if snow >= 0.3 and SEASON_WORLD.amount(tree, "snow_fresh") >= FRESH_SNOW: facts.append("fresh snow on the ground")
	elif snow >= DEEP_SNOW: facts.append("deep snow on the ground")
	if SEASON_WORLD.player_snowman(tree, at, SNOWMAN_RANGE).is_finite(): facts.append("a snowman Anon built nearby")
	if SEASON_WORLD.amount(tree, "leaf_litter") > 0.0:
		var piles := SEASON_WORLD.feature(tree, "LeafPiles", "leaf_piles")
		var near: Variant = piles.call("piles_near", at, PILE_RANGE) if piles != null and piles.has_method("piles_near") else []
		if near is Array and not (near as Array).is_empty():
			facts.append("piles of fallen leaves")
	return "; ".join(facts)
