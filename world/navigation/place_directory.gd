extends RefCounted
## Every place a pony can be asked to go to by name: houses (named after who lives
## there), labelled landmarks, town buildings, painted hot spots and world regions.
## Ids are stable strings the LLM can repeat; `resolve()` turns one into a point.
const HOUSE_KIND := "house"
## The streets of Cloudsdale climb about one metre in this many.
const SKY_GRADE := 3.7
const TOWN_BUILDINGS := {"town_hall": "Horseville Town Hall", "sugarcube_corner": "Sugarcube Corner"}
## A bridge as a place to go is the bank beside its end, not the middle of its deck (Horseville overhaul, 2026-11-22:
## "VERY commonly do I see a pony who looks like she's on her way somewhere, just to stop once she just about reaches
## the half way point of the bridge and then do nothing for a long time": outings, views, sunny and riverside spots
## sent ponies to a bridge's middle to stand there for half an hour). Beside its first end, 2 m on past it and 2.5 m
## to the side, on the ground.
static func beside_bridge(bridge: Node3D) -> Vector3:
	var axis := bridge.global_basis.x; axis.y = 0.0; axis = axis.normalized()
	var side := bridge.global_basis.z; side.y = 0.0; side = side.normalized()
	var half := 0.0
	for mesh: Node in bridge.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = (mesh as MeshInstance3D).global_transform * (mesh as MeshInstance3D).get_aabb()
		for i in 8:
			var corner := box.get_endpoint(i) - bridge.global_position
			half = maxf(half, absf(corner.dot(axis)))
	if half <= 0.0: return bridge.global_position
	var at := bridge.global_position + axis * (half + 2.0) + side * 2.5
	if is_instance_valid(WorldTerrain.instance):
		var h: float = WorldTerrain.instance.height_at(at)
		if is_finite(h): at.y = h
	return at

## The remade town's names for its bridges where the old town's no longer fit (the "Market road bridge" is nowhere
## near the market now: asked to walk to the market, Golden Harvest led Anon onto it).
const BRIDGE_NAMES := {"bridge_01": "South twin bridge", "bridge_02": "North twin bridge", "bridge_04": "Town Hall bridge"}

## Horseville's named places a pony is always told of, however many houses stand nearer (prompt_lines keeps a place in
## the list for each, within 500 m): Horseville overhaul, 2026-11-22: the remade town's houses filled the nearest 20,
## and Purple Smart and Trixie said there was no Hayburger.
const NAMED_PLACES := ["burger_joint_01", "spa_01", "rarityboutique_01", "goldenoaklibrary_01", "schoolhouse_01", "trainstation_01",
	"general_hospital_01", "fountain_01", "cutiemarkcrusaders_clubhouse_01", "appleacres_barned_01", "snazzys_fluttershy_cottage_01",
	"airballoon_01"]
## The river bridges. Their scenery label is the shared word "bridge", which the build step
## leaves out of ai_observable, so they are listed here by node name (tools/rnl_scenery/plan.py).
const BRIDGES := {"bridge_01": "South bridge", "bridge_02": "Market road bridge", "bridge_03": "East bridge", "bridge_04": "Cottage bridge"}
const MARKET_STALL := "Town/Market/kiosk_01_02"
## World-map regions whose homestead stands in the loaded town: asked for by name, a pony walks to
## the homestead, not to the region's map spawn (Sweet Apple Acres' is ~1 km east of the barn the
## Apples live by, so AJ, Apple Bloom and Purple Smart walked the opposite way; player report
## 2026-10-28). "alt" adds the words ponies use for it ("the farm", "the orchard").
## (Horseville overhaul, 2026-11-23 play test: asked to lead him to the barn from the schoolhouse, Apple Bloom ran east
## past Carrot Top's farm toward where the old map had the farm. Its barn is a walk-in home here, "house:...", not a
## landmark, so the region fell back to its world spawn 950 m east: the places are tried in turn, a home at its door.)
const HOMES := preload("res://world/navigation/homesteads.gd")
const REGION_HOMESTEADS := HOMES.SITES
## Scenery that shares one name gets its own (thread 43716663, 2026-11-16: Applesack's "the windmill"
## was the Apples' one, both were labelled "Windmill", and every walk went to Carrot Top's). Keyed by
## scenery id; the place id ("landmark:windmill_01") stays, so saves, day tables and meetings keep it.
## "alt" adds words a pony may use for it; never "farm" (that is Sweet Apple Acres itself, REGION_HOMESTEADS).
## Rollback: QUALIFY_SHARED_NAMES = false.
const LANDMARK_NAMES := {
	"windmill_01": {"label": "Carrot Top's windmill", "alt": "carrot windmill"},
	"windmill_02": {"label": "Sweet Apple Acres windmill", "alt": "apples applesack windmill"}}
const QUALIFY_SHARED_NAMES := true
## Two landmarks still sharing a name (a mod's objects, say) farther apart than this are told apart by
## the nearest uniquely named place ("TV by Flustershy's cottage"); closer ones are one place.
const SAME_PLACE_M := 25.0
static var _cache: Array = []
static var _by_id: Dictionary = {}
static var _stamp := -INF
static var _tree_id := 0

static func _pretty(id: String) -> String:
	return id.replace("_", " ").capitalize()

## Cached scene anchors must still belong to this live tree. Regions have no anchor.
static func _live_entry(entry: Dictionary, tree: SceneTree) -> bool:
	if not entry.has("node"): return true
	var node: Node = entry.node if is_instance_valid(entry.node) else null
	return node != null and node.is_inside_tree() and node.get_tree() == tree and not node.is_queued_for_deletion()

## All known places, rebuilt at most every 10 s; unloaded anchors expire immediately.
static func entries(tree: SceneTree) -> Array:
	_refresh_index(tree)
	return _cache.filter(func(e): return _live_entry(e, tree))

static func _refresh_index(tree: SceneTree) -> void:
	var now := Time.get_ticks_msec() * .001
	if tree.get_instance_id() == _tree_id and now - _stamp < 10.0 and not _cache.is_empty(): return
	_tree_id = tree.get_instance_id()
	_stamp = now
	var out: Array = []
	var population: Node = tree.get_first_node_in_group("pony_populations")
	for home: Node3D in tree.get_nodes_in_group("house_interiors"):
		if not home.is_inside_tree(): continue
		var names: Array = []
		var residents:=PackedStringArray()
		if population != null and population.has_method("residents_of"):
			for id in population.residents_of(home.place_id()):
				var person:=_pretty(str(id))
				names.append(person.split(" ")[0])
				residents.append(person)
		# The player's own house (arrival_story.gd home, or a partner's he shares) is Anon's.
		var player_home := str(home.get_meta("reserved_for", "")) == "player" or bool(home.get_meta("shared_player_home", false))
		var other := bool(home.get_meta("additional_home",false))
		if other: player_home = false
		if player_home:
			names.push_front("Anon")
			residents.insert(0,"Anon")
		var label: String = home.label() if names.is_empty() else " and ".join(names) + "'s house"
		if other: label = "Anon’s " + str(home.label())
		# "alt" keeps the building's own name (Golden Oak Library) for free-form names.
		# Keep short navigation text. Name resolution also needs the
		# full resident name to disambiguate one house from another.
		var lookup:String=label if residents.is_empty() else " and ".join(residents)+"'s house"
		out.append({"id": home.place_id(), "label": label, "lookup":lookup, "alt": home.label() + (" player home" if player_home else ""), "kind": HOUSE_KIND, "position": home.center(), "node": home, "player_home": player_home})
	# Every node with a walk-in home below it, found from the homes upward. The first home of the group wins,
	# as when each landmark asked for each of the 120 homes whether it stands inside it.
	var walk_in := {}
	for home: Node in tree.get_nodes_in_group("house_interiors"):
		if not home is Node3D or not home.has_method("place_id"): continue
		var above := home.get_parent()
		while above != null and not walk_in.has(above):
			walk_in[above] = home
			above = above.get_parent()
	var seen := {}
	for node: Node in tree.get_nodes_in_group("ai_observable"):
		if not node is Node3D or not node.is_inside_tree(): continue
		var id := str(node.get_meta("ai_id", ""))
		var label := str(node.get_meta("ai_label", ""))
		if id.is_empty() or label.is_empty(): continue
		seen[label] = int(seen.get(label, 0)) + 1
		# A walk-in building (the Day Spa) names where to meet with a NavigationAnchor child.
		var anchor := node.get_node_or_null("NavigationAnchor") as Node3D
		var at: Vector3 = anchor.global_position if anchor != null and anchor.is_inside_tree() else (node as Node3D).global_position
		if id.begins_with("bridge_"):
			at = beside_bridge(node as Node3D)
			label = str(BRIDGE_NAMES.get(id, label))
		var place := {"id": "landmark:" + id, "label": label, "kind": "landmark", "position": at, "node": node,
			"town_destination": id in NAMED_PLACES}
		var own: Dictionary = LANDMARK_NAMES.get(id, {}) if QUALIFY_SHARED_NAMES else {}
		# Its height is measured on a street in the sky. The land map must not move it.
		if node.get_meta("exact_place", false):
			place.exact = true
			place.town_destination = true
		if not own.is_empty():
			place.label = str(own.label); place.alt = str(own.alt); place.shared_label = label
		# Horseville overhaul (2026-11-23 play test): meeting at the Hayburger is on the street beside its front door,
		# where its customers leave (hayburger_runtime.gd DeparturePoint), not a spot probed out from the middle of
		# the building toward whoever asks (that put it against the side walls: "Search budget reached" 2.6 m short)
		if id == "burger_joint_01":
			var customers: Node = tree.get_first_node_in_group("hayburger_customers")
			var markers: Variant = customers.get("_markers") if customers != null else null
			var departure: Node3D = (markers as Dictionary).get("DeparturePoint") as Node3D if markers is Dictionary else null
			if is_instance_valid(departure) and departure.is_inside_tree() and departure.global_position.distance_to(at) < 20.0:
				place.position = departure.global_position; place.open_ground = true
		# Horseville overhaul (2026-11-23 play test: asked to lead him into Flustershy's cottage, Applesack took him to its
		# door and no further): a landmark with a walk-in home is its front door; going in is that home's place.
		if walk_in.has(node): place.inside_id = str(walk_in[node].place_id())
		out.append(place)
	# Homes in the sky city that nopony has moved into: reached at the door, at their own height.
	for home: Dictionary in preload("res://world/cloudsdale/ways.gd").homes(tree):
		out.append({"id": "landmark:" + home.id, "label": home.label, "kind": "landmark", "position": home.at, "node": home.node, "exact": true})
	# Generic repeated labels (benches, lamps, fair tents) are not destinations.
	out = out.filter(func(e): return e.kind != "landmark" or int(seen.get(e.get("shared_label", e.label), 0)) <= 2)
	if QUALIFY_SHARED_NAMES: _qualify_shared(out)
	for town: Node in tree.get_nodes_in_group("town_roots"):
		for key in TOWN_BUILDINGS:
			var building := town.get_node_or_null(key) as Node3D
			if building != null:
				var interior: Node3D = building.get_node_or_null("HouseInterior") if key == "sugarcube_corner" else null
				var destination: Vector3 = interior.center() if interior != null else building.global_position
				var anchor := building.get_node_or_null("NavigationAnchor") as Node3D
				if interior == null and anchor != null: destination = anchor.global_position
				out.append({"id": "landmark:" + key, "label": TOWN_BUILDINGS[key], "kind": "landmark", "position": destination, "node": building,
					"interior_goal": interior != null, "town_destination": true})
		var scenery := town.get_node_or_null("RNLScenery")
		if scenery != null:
			var market := scenery.get_node_or_null(MARKET_STALL) as Node3D
			if market != null and not market.is_queued_for_deletion():
				# Meet in the customer aisle, not inside a counter or tent.
				out.append({"id":"landmark:horseville_market", "label":"Horseville Market", "kind":"landmark",
					"position":market.to_global(Vector3(0, 0, -4)), "node":market, "open_ground":true, "town_destination":true})
			var books:=scenery.get_node_or_null("Town/Market/Bookshop") as Node3D
			if is_instance_valid(books) and not books.is_queued_for_deletion():
				out.append({"id":"landmark:bookshop","label":"Bookshop","kind":"landmark",
					"position":books.to_global(Vector3(0,0,2.03)),"node":books,"open_ground":true,"town_destination":true})
			for key in BRIDGES:
				var bridge := scenery.get_node_or_null("Bridges/" + key) as Node3D
				if bridge != null: out.append({"id": "landmark:" + key, "label": str(BRIDGE_NAMES.get(key, BRIDGES[key])), "kind": "landmark", "position": beside_bridge(bridge), "node": bridge})
	# The hot-air balloon (world/vehicles/balloon/balloon.gd) while it rests on the ground: meet in
	# front of its ramp. Aloft it is no destination (dev 2026-10-15: Blue Fast proposed the balloon and
	# had no place to walk to).
	for balloon: Node in tree.get_nodes_in_group("hot_air_balloons"):
		if balloon is Node3D and balloon.is_inside_tree() and bool(balloon.get("landed")):
			# Moored at the harbour in the sky city it keeps its height: no meeting point in the valley below.
			var moored: bool = preload("res://world/cloudsdale/sky_day.gd").aloft((balloon as Node3D).global_position)
			out.append({"id": "landmark:balloon", "label": "Hot-air balloon", "kind": "landmark",
				"position": (balloon as Node3D).to_global(Vector3(0, 0, -3.6)), "node": balloon, "open_ground": not moored, "exact": moored})
			break
	var approaches:=HOMES.approaches(out)
	for r: Dictionary in WorldLayout.regions():
		if int(r.get("phase", 0)) >= 7: continue
		# WorldLayout.spawn(), center() of this very record; by id they walked the 48 regions four times each.
		var middle: Array = r.center
		var spot: Array = r.get("spawn", [])
		var at := Vector3(float(spot[0]), float(middle[1]), float(spot[1])) if spot.size() >= 2 else Vector3(float(middle[0]), float(middle[1]), float(middle[2]))
		var entry := {"id": "region:" + str(r.id), "label": str(r.get("name", r.id)), "kind": "region:" + str(r.get("kind", "")), "position": at}
		var homestead: Dictionary = REGION_HOMESTEADS.get(str(r.id), {})
		if not homestead.is_empty():
			entry.alt = str(homestead.alt)
			if approaches.has(r.id):entry.position=approaches[r.id]
		out.append(entry)
	_cache = out.filter(func(e): return _live_entry(e, tree))
	_by_id.clear()
	for entry: Dictionary in _cache:
		_by_id.get_or_add(entry.id, []).append(entry)

## Landmarks that still share a name and stand apart get the nearest uniquely named place in their
## label ("Windmill by Carrot's house"), so each name the AI may say is one place. Runs on the 10 s
## rebuild only. Places within SAME_PLACE_M of each other (a landmark and its own building) stay one.
static func _qualify_shared(out: Array) -> void:
	var groups := {}
	var keys := {}
	for e: Dictionary in out:
		var key := "".join(name_words(str(e.label)))
		keys[key] = int(keys.get(key, 0)) + 1
		if e.kind == "landmark": groups.get_or_add(key, []).append(e)
	# The places whose name nothing else has. A member of a group below shares its name, so none is in here.
	var unique: Array = []
	for e: Dictionary in out:
		if e.kind in ["landmark", HOUSE_KIND] and int(keys["".join(name_words(str(e.label)))]) == 1: unique.append(e)
	for key: String in groups:
		var group: Array = groups[key]
		if group.size() < 2: continue
		var apart := false
		for e: Dictionary in group:
			if Vector3(e.position).distance_to(Vector3(group[0].position)) > SAME_PLACE_M: apart = true
		if not apart: continue
		var used := {}
		for e: Dictionary in group:
			var near := ""
			var best := INF
			for other: Dictionary in unique:
				var d := Vector3(other.position).distance_to(Vector3(e.position))
				if d < best: best = d; near = str(other.label)
			e.shared_label = e.get("shared_label", e.label)
			var named := "%s by %s" % [e.label, near] if not near.is_empty() else ""
			# Both nearest the same neighbour: numbered instead, so the names still differ.
			if named.is_empty() or used.has(named): named = "%s %d" % [e.label, group.find(e) + 1]
			used[named] = true
			e.label = named

static func find(tree: SceneTree, id: String) -> Dictionary:
	_refresh_index(tree)
	for e: Dictionary in _by_id.get(id, []):
		if _live_entry(e, tree): return e
	return {}

## Words of a place name, lower case, without punctuation, possessives or filler words.
const NAME_FILLER := ["the", "a", "an", "to", "at", "of", "in", "on", "by", "near", "my", "your", "our", "her", "his", "s", "place", "landmark", "region"]
## The answer depends on the text alone. Kept, because the 10 s rebuild and every model tag ask for the
## same few hundred names again, letter by letter. Callers only read it.
static var _words: Dictionary = {}
static func name_words(text: String) -> PackedStringArray:
	var known: Variant = _words.get(text)
	if known != null: return known
	var clean := ""
	for c: String in text.to_lower().replace("'s", "").replace("’s", ""):
		clean += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") else " "
	var words := PackedStringArray()
	for word: String in clean.split(" ", false):
		if word not in NAME_FILLER: words.append(word)
	if _words.size() >= 1024: _words.clear()
	_words[text] = words
	return words

## A possessive name has two parts. The person alone is never an
## address. Prefer a matching owner, otherwise allow a single named
## public landmark such as the town's balloon, never another's property.
static func _qualified_destination(raw:String)->Dictionary:
	var text:=raw.to_lower().replace("’","'").replace("_"," ").strip_edges()
	var pivot:=text.find("'s ")
	if pivot<=0:return {}
	var owner:=name_words(text.left(pivot))
	var tail:=text.substr(pivot+3).strip_edges()
	var noun:=name_words(tail)
	if owner.is_empty() or noun.is_empty():return {}
	return {"owner":owner,"noun":noun,"nested":tail.contains("'s ")}


static func _matches_words(words:PackedStringArray,bag:PackedStringArray)->bool:
	var matches:=true
	for word:String in words:
		if not word in bag:
			matches=false
			break
	if matches:return true
	# Permit split names such as Sugar Cube without matching an
	# arbitrary substring of a different name.
	var compact:="".join(words)
	if compact.length()<5:return false
	for start in bag.size():
		if not compact.begins_with(bag[start]):continue
		var found:=""
		for i in range(start,bag.size()):
			found+=bag[i]
			if found==compact:return true
			if not compact.begins_with(found):break
	return false


static func _matches_qualified(q:Dictionary,key:String,label:String,bag:PackedStringArray)->bool:
	if q.nested or not _matches_words(q.noun,bag):return false
	var named:=_qualified_destination(label)
	if not named.is_empty():
		for resident:String in " ".join(named.owner).split(" and ",false):
			if _matches_words(q.owner,resident.split(" ",false)):return true
		return false
	if _matches_words(q.owner,bag):return true
	if not key.begins_with("landmark:"):return false
	var slug:="".join(name_words(key.trim_prefix("landmark:")))
	var noun:="".join(q.noun)
	return noun==slug or noun=="".join(name_words(label))


## The listed place id a free-form name means, or "" (dev 2026-10-15: models write
## [go_to: Sugarcube Corner] or [go_to: balloon] instead of the exact id, and the tag was dropped
## while she still said "let's go"). `labels` maps id -> label text. A word few places share
## ("balloon") outweighs a common one ("horseville"); at least half the name's words must match
## unless the whole name matches run together ("sugar cube corner").
## `refuse_ambiguous` (model tags, pony_action_schema.gd validate): a name that fits two differently
## named landmarks equally ("windmill" for Carrot Top's and Sweet Apple Acres) is "" instead of the
## first one listed, so she is asked which one she means. Ties among regions and houses keep the first
## listed as before ("the farm" stays Sweet Apple Acres, not far-off Rock Farm). Other callers keep the first.
static func match_name(raw: String, ids: Array, labels: Dictionary, refuse_ambiguous := false) -> String:
	var wanted := raw.strip_edges()
	if wanted in ids: return wanted
	var lowered := wanted.to_lower().replace(" ", "_")
	for prefix: String in ["", "landmark:", "region:"]:
		if prefix + lowered in ids: return prefix + lowered
	var words := name_words(lowered.trim_prefix("landmark:").trim_prefix("region:").replace("_", " "))
	if words.is_empty(): return ""
	var compact := "".join(words)
	var qualified:=_qualified_destination(wanted)
	var bags := {}
	var shared := {}
	for id: Variant in ids:
		var key := str(id)
		var text := str(labels.get(key, ""))
		# House ids are coordinates; their words come from the label only.
		if not key.begins_with(HOUSE_KIND + ":"): text += " " + key.get_slice(":", key.get_slice_count(":") - 1).replace("_", " ")
		var bag := name_words(text)
		bags[key] = bag
		var seen := {}
		for word: String in bag:
			if seen.has(word): continue
			seen[word] = true
			shared[word] = int(shared.get(word, 0)) + 1
	var best := ""
	var best_score := 0.0
	var rival := ""
	for key: String in bags:
		var bag: PackedStringArray = bags[key]
		var score := 0.0
		var matched := 0
		for word: String in words:
			if bag.has(word):
				score += 1.0 / float(shared.get(word, 1)); matched += 1
		var label:=str(labels.get(key,""))
		var label_compact := "".join(name_words(label))
		if not label_compact.is_empty() and compact == label_compact: score += 10.0
		elif not qualified.is_empty():
			if not _matches_qualified(qualified,key,label,bag):continue
			score+=.5
		elif matched * 2 < words.size():
			if compact.length() < 5 or not (compact in "".join(bag)): continue
			score += .5
		if score <= 0.0: continue
		# Ties go to a landmark over a house named after its residents.
		if not key.begins_with(HOUSE_KIND + ":"): score += .01
		if score > best_score + .001: best = key; best_score = score; rival = ""
		elif absf(score - best_score) <= .001 and key.begins_with("landmark:") and not _same_name(labels, key, best): rival = key
	if refuse_ambiguous and not rival.is_empty() and best.begins_with("landmark:"): return ""
	return best

## Two ids named alike: one label is the other's start (the Town Hall's building and its interior,
## "Horseville Town Hall" and "Horseville Town Hall" + its alt words; coordinator _place_labels joins
## label and alt into one string).
static func _same_name(labels: Dictionary, a: String, b: String) -> bool:
	var one := "".join(name_words(str(labels.get(a, a))))
	var two := "".join(name_words(str(labels.get(b, b))))
	return one.begins_with(two) or two.begins_with(one)

## The places a name fits equally well, when it fits more than one differently named place (for the
## "which one?" repair); empty when it is one place or none.
static func ambiguous_names(raw: String, ids: Array, labels: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	if not match_name(raw, ids, labels, true).is_empty() or match_name(raw, ids, labels).is_empty(): return out
	for id: Variant in ids:
		var key := str(id)
		var alone := {key: labels.get(key, "")}
		if not match_name(raw, [key], alone).is_empty(): out.append(key)
	return out

## A standable point for the place. Houses go inside (house travel handles the door);
## landmarks and regions give their position, height from the terrain when unknown.
static func resolve(tree: SceneTree, id: String) -> Vector3:
	var e := find(tree, id)
	if e.is_empty(): return Vector3.INF
	if e.kind == HOUSE_KIND and is_instance_valid(e.get("node")): return e.node.center()
	if id.begins_with("region:"):
		var entry := WorldLayout.raised_arrival(id.trim_prefix("region:"))
		if entry.is_finite(): return entry
	var at: Vector3 = e.position
	if is_instance_valid(WorldTerrain.instance) and (e.kind.begins_with("region") or not e.has("node") or e.get("open_ground", false)):
		var h: float = WorldTerrain.instance.height_at(at)
		if is_finite(h): at.y = h
	return at

## Closest places first, plus every region; each line is "id = label (kind, ~N m)".
## The way an offset points on the map, in words: "north" (-z), "south-east" ...
static func compass(offset: Vector3) -> String:
	var names := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	return names[posmod(roundi(atan2(offset.x, -offset.z) / (PI / 4.0)), 8)]


static func prompt_lines(tree: SceneTree, from: Vector3, local_limit := 30) -> Array:
	var local: Array = []
	var regions: Array = []
	var home_lines: Array = []
	for e: Dictionary in entries(tree):
		# A street in the sky is not near anypony on the land straight below it.
		if not e.kind.begins_with("region") and preload("res://world/cloudsdale/sky_day.gd").aloft(e.position) != preload("res://world/cloudsdale/sky_day.gd").aloft(from): continue
		var distance := Vector2(e.position.x - from.x, e.position.z - from.z).length()
		# In the sky city two streets can lie over each other: count the walk up or down as well.
		if e.get("exact", false) or e.kind == HOUSE_KIND and preload("res://world/cloudsdale/sky_day.gd").aloft(from): distance = maxf(distance, absf(e.position.y - from.y) * SKY_GRADE)
		# a named town place far off says which way it lies (2026-11-22: asked for the Hayburger, Trixie and Flustershy
		# both said it was "just past the fountain", which it is not: the list gave no direction)
		var where := ", %s of you" % compass(e.position - from) if bool(e.get("town_destination", false)) and distance > 40.0 else ""
		var line := "%s = %s%s (%s, ~%d m)" % [e.id, e.label, where, e.kind, roundi(distance)]
		if e.has("inside_id"): line += "; this is its front door, to go inside use %s" % e.inside_id
		if e.kind.begins_with("region"): regions.append([distance, line])
		else: local.append([distance, line, bool(e.get("town_destination", false)) and distance <= 500.0])
		if bool(e.get("player_home", false)): home_lines.append(line)
	local.sort_custom(func(a, b): return a[0] < b[0])
	regions.sort_custom(func(a, b): return a[0] < b[0])
	var selected: Array = local.slice(0, maxi(0, local_limit))
	# A dense ring of houses must not hide a named town destination from a guide.
	# Reserve its place within the existing budget, replacing the farthest ordinary
	# entry; keep the final list in distance order and preserve actual home names.
	for entry: Array in local:
		if not entry[2] or entry in selected: continue
		for index in range(selected.size() - 1, -1, -1):
			if not selected[index][2]:
				selected[index] = entry
				break
	selected.sort_custom(func(a, b): return a[0] < b[0])
	var near: Array = selected.map(func(x): return x[1])
	# Anon's own house is always listed, however far: "go to Anon's house" must name a real place.
	for line: String in home_lines:
		if line not in near: near.append(line)
	return near + regions.slice(0, local_limit * 2).map(func(x): return x[1])
