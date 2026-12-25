extends RefCounted
## Read-only map addresses. Never asks population to assign a home or touches saves.
const DATA := "res://world/ui/named_map_places.json"
const APPEARANCE := preload("res://world/ui/pony_map_data.gd")
const SKY := preload("res://world/cloudsdale/sky_day.gd")
const WAYS := preload("res://world/cloudsdale/ways.gd")
const NAMES := preload("res://world/names/names.gd")
const FADE_FROM := 0.75
const FADE_TO := 1.8
const FONT_SIZE := 16
## Existing physical destinations, sampled only with their live town. No aerial rebuild.
const SHOPS := [
	{"id": "horseville:market:parlour", "name": "Cottage Furnishings", "path": "RNLScenery/Town/Market/tent_friagram_pinkish_01", "at": Vector3(-7.11,-.091,5.17)},
	{"id": "shop:hayburger", "name": "Hayburger", "path": "Hayburger/RestaurantInterior", "at": Vector3.ZERO},
	{"id": "shop:spa", "name": "Day Spa", "path": "RNLScenery/East/Shops/spa_01", "at": Vector3.ZERO},
	{"id": "horseville:market:produce", "name": "Produce market", "path": "RNLScenery/Town/Market/kiosk_01_02", "at": Vector3(0, 0, -1.8)},
	{"id": "horseville:market:goods", "name": "General goods", "path": "RNLScenery/Town/Market/tent_friagram_lightbrown_01", "at": Vector3(0, 0, 8.2)},
]

static func opacity(zoom: float) -> float:
	return smoothstep(FADE_FROM, FADE_TO, zoom)

## The file never changes during a session; the map asks every 2 s while it shows.
static var _document: Variant = null
static var _document_read := false

static func defaults(houses := false) -> Array:
	if not _document_read:
		_document_read = true
		_document = JSON.parse_string(FileAccess.get_file_as_string(DATA)) if FileAccess.file_exists(DATA) else null
	var document: Variant = _document
	var result: Array = []
	if not document is Dictionary: return result
	for row: Dictionary in document.get("places", []):
		if row.kind == "house" and not houses: continue
		result.append({"id": row.id, "name": row.name, "kind": row.kind, "position": Vector2(row.x, row.z), "local_place": true})
	return result

static func sample(reference: Node3D) -> Array:
	if not is_instance_valid(reference) or not reference.is_inside_tree(): return []
	var tree := reference.get_tree()
	var space := reference.get_world_3d()
	var populations: Array = tree.get_nodes_in_group("pony_populations")
	var population: Node
	for candidate: Node in populations:
		if "anchor" in candidate and is_instance_valid(candidate.anchor) and candidate.anchor.get_world_3d() == space:
			population = candidate; break
	var result: Array = []
	for house: Node3D in tree.get_nodes_in_group("house_interiors"):
		if not house.is_inside_tree() or house.get_world_3d() != space or house.is_queued_for_deletion(): continue
		var residents: Array = population.residents_of(house.place_id()) if population != null else []
		var names: Array[String] = []
		var player_home := str(house.get_meta("reserved_for", "")) == "player" or bool(house.get_meta("shared_player_home", false))
		if player_home: names.append("Your")
		for id: String in residents:
			if id != "player": names.append(str(APPEARANCE.appearance(id).name))
		# Generic vacant plots are not named destinations. Authored landmarks remain useful.
		var label: String = house.label()
		if names.is_empty() and (label.begins_with("House ") or house.place_id() == "shop:sugarcube_corner"): continue
		if names.size() == 1: label = "Your home" if player_home else names[0] + "'s home"
		elif names.size() > 1:
			if player_home: label = "Your home · " + " & ".join(names.slice(1))
			else: label = " & ".join(names) + "'s home"
		if house.get_meta("additional_home",false): label = "Your " + str(house.label())
		if house.place_id() == "house:carousel_boutique":
			label = "Charity's Boutique" + (" · " + label if not names.is_empty() else "")
		var at: Vector3 = house.center()
		var row := {"id": house.place_id(), "name": label, "kind": "house", "position": Vector2(at.x, at.z), "local_place": true}
		# A home in the sky city is reached from its own street, not from the land under it.
		var door: Vector3 = WAYS.door_of(at)
		if door.is_finite(): row.merge({"sky": true, "landing": door})
		result.append(row)
	for station:Node3D in tree.get_nodes_in_group("express_village_entry"):
		if station.get_world_3d()!=space or station.is_queued_for_deletion():continue
		var approach:=station.global_position
		result.append({"id":"horseville:station","name":str(station.get_meta("station_name","Station")),
			"kind":"landmark","local_place":true,"landing":approach,
			"position":Vector2(approach.x,approach.z)})
	result.append_array(civic(reference))
	result.append_array(aloft(reference))
	for town: Node3D in tree.get_nodes_in_group("town_roots"):
		if town.get_world_3d() != space: continue
		for spec: Dictionary in SHOPS:
			var anchor := town.get_node_or_null(str(spec.path)) as Node3D
			if anchor == null or anchor.is_queued_for_deletion(): continue
			var at: Vector3 = anchor.to_global(spec.at)
			result.append({"id": spec.id, "name": spec.name, "kind": "shop", "position": Vector2(at.x, at.z), "local_place": true})
		for key: String in ["town_hall", "sugarcube_corner"]:
			var building := town.get_node_or_null(key) as Node3D
			if building == null: continue
			var label := "Town Hall" if key == "town_hall" else "Sugarcube Corner"
			result.append({"id": "landmark:" + key, "name": label, "kind": "landmark", "position": Vector2(building.global_position.x, building.global_position.z), "local_place": true})
	for site:Node3D in tree.get_nodes_in_group("public_berths"):
		if site.get_world_3d()!=space or site.is_queued_for_deletion():continue
		var berth:=site.get_node_or_null("NavigationAnchor") as Node3D
		if not is_instance_valid(berth):continue
		var feet:=berth.global_position
		if not feet.is_finite():continue
		result.append({"id":"horseville:"+str(site.get_meta("ai_id","berth")),"name":str(site.get_meta("ai_label","Landing")),"kind":"landmark","position":Vector2(feet.x,feet.z),"landing":feet,"local_place":true})
	result.sort_custom(func(a: Dictionary, b: Dictionary): return a.id < b.id)
	return result


## Only surveyed public arrivals in the current world. Never scan housing or residents for the visitor desk.
static func civic(reference:Node3D)->Array:
	var result:Array=[]
	if not is_instance_valid(reference) or not reference.is_inside_tree():return result
	var tree:=reference.get_tree()
	var space:=reference.get_world_3d()
	# The Crown has more than one walkable level over the same patch of mountain.
	for entry: Node3D in tree.get_nodes_in_group("cantertown_arrivals"):
		if entry.get_world_3d()!=space or entry.is_queued_for_deletion() or entry.get_parent().is_queued_for_deletion(): continue
		var key := str(entry.get_meta("city_place"))
		var label := str(entry.get_parent().get_meta("ai_label"))
		var where := entry.global_position
		if not where.is_finite() or key.is_empty() or label.is_empty():continue
		var shop := key in ["cafe","donuts","pets","boutique","gem","hat","salon","produce","inn","dining"]
		result.append({"id":"cantertown:place:"+key,"name":label,"local_place":true,
			"kind":"shop" if shop else "landmark","position":Vector2(where.x,where.z),"landing":where})
	return result

## The public places of the loaded sky city, each on its own street. `sky` rows have a real height in
## `landing`: the land below has other places at the same spot of the map.
static func aloft(reference: Node3D) -> Array:
	var result: Array = []
	if not is_instance_valid(WAYS.here) or WAYS.here.body.get_world_3d() != reference.get_world_3d(): return result
	for key: String in SKY.SPOTS:
		var at: Vector3 = SKY.point(SKY.PREFIX + key)
		if not at.is_finite(): continue
		result.append({"id": "cloudsdale:place:" + key, "name": str(SKY.SPOTS[key].label), "local_place": true, "sky": true,
			"kind": "shop" if SKY.SPOTS[key].has("shop") else "landmark", "position": Vector2(at.x, at.z), "landing": at})
	return result

## What the maps say about a chosen place in the sky city: the way on foot when he stands up there,
## else how far off it is. `way` is WAYS.guide() from him to the place.
static func sky_words(row: Dictionary, from: Vector3, way: Dictionary) -> String:
	var name_tag: String = NAMES.rename_text(str(row.name))
	var to: Vector3 = row.landing
	if way.is_empty():
		var offset := Vector2(to.x - from.x, to.z - from.z)
		var metres := offset.length()
		var far := "%.1f km" % (metres / 1000.0) if metres >= 1000.0 else "%d m" % roundi(metres)
		return ("%s %s" % [far, bearing(offset)]).strip_edges() + ", up in the sky  ·  " + name_tag
	# Up here the city's own name says nothing new, and the small map has one short line.
	var short := str(row.name).trim_prefix("Cloudsdale ").trim_suffix(" in Cloudsdale")
	name_tag = NAMES.rename_text(short.left(1).to_upper() + short.substr(1))
	if way.metres < 6.0: return "You are here  ·  " + name_tag
	var turn: Vector3 = way.turn
	var words := ("%d m %s" % [roundi(way.metres), bearing(Vector2(turn.x - from.x, turn.z - from.z))]).strip_edges()
	if absf(way.climb) >= 2.0: words += ", %d m %s" % [roundi(absf(way.climb)), "up" if way.climb > 0.0 else "down"]
	return words + "  ·  " + name_tag

## The marker of the sky city itself, seen from the land: who takes him up. "" for every other marker.
static func way_up(marker_id: String, from: Vector3) -> String:
	if marker_id != SKY.REGION or SKY.city() == null or SKY.aloft(from): return ""
	var word: Node = SKY.city().get("hearsay")
	return str(word.map_words(NAMES)) if is_instance_valid(word) else ""

## Horizontal bearing on the ordinary north-up map. Height is separate.
static func bearing(delta:Vector2)->String:
	if delta.length_squared()<.25:return ""
	var octant:=posmod(roundi(atan2(delta.x,-delta.y)*4./PI),8)
	return ["N","NE","E","SE","S","SW","W","NW"][octant]

