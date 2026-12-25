extends RefCounted
## The address book outlives streamed rooms. Assign real, unclaimed beds
## from the authored floor plans, preserving compatible saved households.
const REGION := "cantertown"
const PREFIX := REGION + ":"
const PLAN := "res://world/cantertown/plots.json"
const ROUTES := "res://world/cantertown/residential_access.json"
const FAMILIES := preload("res://world/population/pony_households.gd")
static var _capacity := {}
static var _plans := {}
static var _addresses := {}

static func _read() -> void:
	if not _capacity.is_empty(): return
	var book: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PLAN))
	_plans = JSON.parse_string(FileAccess.get_file_as_string(ROUTES))
	for row: Dictionary in book.homes:
		var design := str(row.key)
		if not _plans.has(design) or _plans[design].beds.is_empty(): continue
		_capacity[row.id] = _plans[design].beds.size()
		_addresses[row.id] = row

static func plan(design: String) -> Dictionary:
	_read()
	return _plans.get(design, {})

static func address(place: String) -> Dictionary:
	_read()
	return _addresses.get(place, {})

static func space(place: String) -> int:
	_read()
	return int(_capacity.get(place, 0))

## `waiting`: residents missing for this session only; their addresses stay theirs.
static func assign(ids: Array, saved: Dictionary, waiting: Dictionary = {}) -> bool:
	_read()
	var residents := {}
	var groups := {}
	for id: String in ids:
		residents[id] = true
		var family := FAMILIES.bedtime_key(id)
		if not groups.has(family): groups[family] = []
		groups[family].append(id)
	var taken := {}
	var assigned := {}
	var order: Array = groups.keys()
	order.sort_custom(func(a: String, b: String) -> bool:
		if groups[a].size() != groups[b].size(): return groups[a].size() > groups[b].size()
		return a < b)
	# Reserve every suitable existing home before offering a vacant one.
	for group: String in order:
		var members: Array = groups[group]
		members.sort()
		for id: String in members:
			var house := str(saved.get(id, ""))
			if taken.has(house) or space(house) < members.size(): continue
			taken[house] = true
			assigned[group] = house
			break
	for id: String in waiting:
		if str(saved.get(id, "")).begins_with(PREFIX): taken[str(saved[id])] = true
	var streets := _capacity.keys()
	streets.sort()
	for group: String in order:
		if assigned.has(group): continue
		var members: Array = groups[group]
		var start := posmod(group.hash(), streets.size())
		var choice := ""
		var spare := 100
		for j in streets.size():
			var house: String = streets[(start + j) % streets.size()]
			if taken.has(house): continue
			var extra := space(house) - members.size()
			if extra < 0 or extra >= spare: continue
			choice = house
			spare = extra
			if spare == 0: break
		if choice.is_empty():
			push_warning("[homes] No available home for a household of %d" % members.size())
			continue
		taken[choice] = true
		assigned[group] = choice
	var changed := false
	for id: String in saved.keys():
		if str(saved[id]).begins_with(PREFIX) and not residents.has(id) and not waiting.has(id):
			saved.erase(id)
			changed = true
	for group: String in assigned:
		for id: String in groups[group]:
			if saved.get(id) != assigned[group]:
				saved[id] = assigned[group]
				changed = true
	return changed
