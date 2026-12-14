extends "res://world/relationships/relationship_runtime.gd"
## Move In With Anon: the game's relationship runtime with two changes. main.gd _adopt gives the world's runtime this
## script as each world is ready, its state carried over (not mod.json "extends": see main.gd).
##
## _home_for_offer(): the game's move-in is Anon moving into his partner's home, so it needs hers: with none, the game
## drops move_in from her offers and refuses his asking and her [agreed: move_in]. When the game's own answer is empty,
## this answers with his house instead (main.gd player_home_for: none if the game has a move-in with the player of its
## own, or he has no house), and then the game's own offer, answer and [agreed: move_in] pass and record his house as
## their shared home (player_bonds.gd shared_home_id). A partner who has a home gets the game's answer untouched: he
## moves into hers. The game's answer is also empty for a pony whose house isn't loaded just now (away from town): she
## has a home, so this leaves that answer empty too (main.gd _has_own_house), and the game offers no move-in there.
##
## _apply_household(): several partners sharing one house with him (see there).
##
## Drop it if the game adds "move in with the player" (main.gd also steps aside on its own when it finds one).

const GROUP := "move_in_with_player"
const SHARED_BED := preload("res://world/relationships/shared_bed.gd")

## The frame the houses of partners no longer about were last looked at (_sweep).
var _swept_frame := -1
## House nodes (by instance id) refurnished once for this many sleepers' beds (sleepers_into).
static var _refurnished := {}


## Every partner who shares a house with him, together. The game's household step (relationship_runtime.gd) gives a
## house to one partner at a time: its player_partner meta, its sleepers its residents and him, and a bed rest
## (PlayerRest) of hers. With two partners of one house (two living with him; or a Mirror Pool copy of a partner, who
## keeps her shared home) the game's step, as of 0.3.1.2, stops at the second: she isn't among its sleepers and has no
## bed of hers. This adds, for every house shared with him: every partner among its sleepers; one choice of who holds
## the house; one bed rest; and its setting again when a partner leaves (_sweep), without refurnishing it each time
## (sleepers_into).
## A house has one bed rest; its partner (who shares the first bed with him, and whom the bed calls first) is the pony
## the house is kept for (reserved_for) if she's a partner, else a partner who's one of its residents, else whoever
## had it, else the first; its sleepers are its residents, him and every partner sharing it; and when one leaves (a
## break-up, another home) it's set again for those who stay, or given back to its residents when none does, as the
## game gives it back. One partner: as the game has it.
## This doesn't need main.gd, and stays with the mod switched off (the runtime keeps this script until the world
## closes).
func _apply_household(id: String) -> void:
	if not is_instance_valid(game) or not is_instance_valid(game.population): return
	_sweep()
	var home_id := str(bonds.record_for(id).shared_home_id)
	var previous: Dictionary = _house_signature.get(id, {})
	if not previous.is_empty() and str(previous.get("id", "")) != home_id:
		_house_signature.erase(id)
		var old_house: Variant = (previous.house as WeakRef).get_ref() if previous.get("house") is WeakRef else null
		if is_instance_valid(old_house): _keep_house(old_house as Node3D, str(previous.id))
	if home_id.is_empty(): return
	var house := _interior(home_id)
	if house == null: return
	if int(previous.get("instance", 0)) != house.get_instance_id():
		_house_signature[id] = {"id": home_id, "house": weakref(house), "instance": house.get_instance_id()}
	_keep_house(house, home_id)


## A partner who's gone without parting where she is (a mirror-pool copy sent back: her body and her record go together)
## has no step of her own to set her house again: once a frame, any house kept for one who isn't about and no longer
## shares it is set again.
func _sweep() -> void:
	var frame := Engine.get_process_frames()
	if frame == _swept_frame: return
	_swept_frame = frame
	for other: String in _house_signature.keys():
		var row: Dictionary = _house_signature[other]
		if actors.has(other) or str(bonds.record_for(other).shared_home_id) == str(row.get("id", "")): continue
		_house_signature.erase(other)
		var house: Variant = (row.house as WeakRef).get_ref() if row.get("house") is WeakRef else null
		if is_instance_valid(house): _keep_house(house as Node3D, str(row.id))


## The partners sharing `place` with him, in the order the bonds keep them: those whose shared home it is and who are in
## this world (on the roster, about now, or about earlier: a mirror-pool copy isn't on the roster).
func partners_of(place: String) -> Array:
	var out: Array = []
	var records: Variant = (bonds.get("data") as Dictionary).get("records", {}) if bonds.get("data") is Dictionary else {}
	if not records is Dictionary: return out
	var available: Dictionary = game.population.get("available") if is_instance_valid(game) and is_instance_valid(game.population) else {}
	for id: String in records:
		if str(((records as Dictionary)[id] as Dictionary).get("shared_home_id", "")) != place: continue
		if available.has(id) or actors.has(id) or _house_signature.has(id): out.append(id)
	return out


## `house` (`place`) set for the partners sharing it, written only where it differs (every second, for each of them).
func _keep_house(house: Node3D, place: String) -> void:
	var partners := partners_of(place)
	var rest := _bed_rest(house)
	var residents: Array = game.population.residents_of(place)
	if partners.is_empty():
		if house.has_meta("player_partner") or house.has_meta("shared_player_home") or rest != null:
			house.remove_meta("shared_player_home")
			house.remove_meta("player_partner")
			house.set_sleepers(residents)
			if rest != null: rest.queue_free()
		return
	var holder := str(house.get_meta("player_partner", ""))
	var owner := str(house.get_meta("reserved_for", ""))
	var living := partners.filter(func(partner: String) -> bool: return partner in residents)
	if owner in partners: holder = owner
	elif not living.is_empty() and holder not in living: holder = str(living[0])
	elif holder not in partners: holder = str(partners[0])
	var sleepers := residents.duplicate()
	if "player" not in sleepers: sleepers.append("player")
	for partner: String in partners:
		if partner not in sleepers: sleepers.append(partner)
	var moved := str(house.get_meta("player_partner", "")) != holder or not bool(house.get_meta("shared_player_home", false))
	if moved:
		house.set_meta("shared_player_home", true)
		house.set_meta("player_partner", holder)
	var have: Variant = house.get("_sleepers")
	if moved or (have is Array and not _same(have as Array, sleepers)): sleepers_into(house, sleepers)
	if rest == null:
		rest = SHARED_BED.new()
		rest.name = "PlayerRest"
		rest.set("house", house)
		rest.set("runtime", self)
		rest.set("partner_id", holder)
		house.add_child(rest)
	elif str(rest.get("partner_id")) != holder: rest.set("partner_id", holder)


## `house`'s sleepers set to `sleepers`. The game refurnishes a furnished house whose new list needs more beds than it
## has (house_interior.gd set_sleepers), and the population sets every house's sleepers back to its residents whenever
## the houses about change, so a house too small for its partners' last bed would be refurnished every time. Once a
## house node was tried for that many beds, the list is written as set_sleepers orders it, without the refurnish: a
## bed still missing is made when it's needed (house_beds.gd ensure_bed). By the node, not the place: the same house
## streamed in again, or in another loaded save, is a new node furnished for its residents alone, and gets its own
## refurnish.
static func sleepers_into(house: Node3D, sleepers: Array) -> void:
	var beds := (sleepers.size() + 1) / 2
	var extra: Variant = house.get("_extra_beds")
	var have := 1 + ((extra as Array).size() if extra is Array else 0)
	var node := house.get_instance_id()
	if bool(house.get("_furnished")) and beds > have:
		if int(_refurnished.get(node, 0)) >= beds:
			var ordered := sleepers.duplicate()
			ordered.sort()
			var partner := str(house.get_meta("player_partner", ""))
			if "player" in ordered and partner in ordered:
				ordered.erase("player")
				ordered.erase(partner)
				ordered.push_front(partner)
				ordered.push_front("player")
			house.set("_sleepers", ordered)
			return
		for gone: Variant in _refurnished.keys():
			if not is_instance_id_valid(int(gone)): _refurnished.erase(gone)
		_refurnished[node] = beds
	house.call("set_sleepers", sleepers)


## The house's shared-home bed rest (the game's PlayerRest); any more of them (the game's own step left one a second
## while two partners traded the house) are freed.
func _bed_rest(house: Node3D) -> Node:
	var kept: Node = null
	for child: Node in house.get_children():
		if child.get_script() != SHARED_BED or child.is_queued_for_deletion() or child.get("house") != house: continue
		if kept == null: kept = child
		else: child.queue_free()
	return kept


func _interior(place: String) -> Node3D:
	for node: Node in get_tree().get_nodes_in_group("house_interiors"):
		if node is Node3D and node.has_method("place_id") and str(node.call("place_id")) == place: return node as Node3D
	return null


static func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size(): return false
	for item: Variant in b:
		if not a.has(item): return false
	return true


func _home_for_offer(id: String) -> String:
	var own: String = super(id)
	if not own.is_empty() or not is_inside_tree(): return own
	var mod: Node = get_tree().get_first_node_in_group(GROUP)
	return str(mod.call("player_home_for", id)) if mod != null else own
