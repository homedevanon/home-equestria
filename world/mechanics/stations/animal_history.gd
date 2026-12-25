extends RefCounted
## Data for an explicitly registered individual. Scenery, species names and
## a matching address never establish identity. No reads from older domains.
const DOMAIN := "registered_animal_care"
const TIN := "goods:treat-tin"
const BOWL := "goods:pet-bowl"
const BRUSH := "goods:grooming-brush"
const TOOLS := {"reward":TIN,"serve":BOWL,"brush":BRUSH}
const STAMP := {"reward":"lesson","serve":"meal","brush":"brush"}
const HELPINGS := 3
const LESSONS := 3
const LAST_DAY := 2147483647


static func _whole(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= low and value <= high and int(value) == value


## Return detached data only. An absent record is new. An unreadable
## record, changed owner or different course needs an explicit decision.
static func read(records: Dictionary, id: String, identity: String) -> Dictionary:
	var domain: Variant = records.get(DOMAIN,{})
	if not domain is Dictionary: return {}
	if not domain.has(id):
		return {"version":1,"identity":identity,"meal":-1,"brush":-1,"lesson":-1,"lessons":0}
	var row: Variant = domain[id]
	if not row is Dictionary or not _whole(row.get("version"),1,1) or row.get("identity") != identity: return {}
	if not _whole(row.get("lessons"),0,LESSONS): return {}
	for key: String in STAMP.values():
		if not _whole(row.get(key),-1,LAST_DAY): return {}
	if (row.lessons == 0) != (row.lesson < 0) or row.lessons > row.lesson+1: return {}
	return row.duplicate(true)


static func ready(row: Dictionary, action: String, day: int) -> String:
	if row.is_empty() or not STAMP.has(action) or day < 0 or day > LAST_DAY: return "unavailable"
	if action == "reward" and row.lessons >= LESSONS: return "learned"
	if row[STAMP[action]] >= day: return "rest"
	return ""


static func remaining(item: Dictionary) -> int:
	if item.get("id") != TIN or not _whole(item.get("bites",0),0,HELPINGS-1): return 0
	return HELPINGS-int(item.get("bites",0))


## A held tin is reserved. Only a single stowed tin can be selected
## implicitly. Explicit case selections still have to be available.
static func supply(bag: RefCounted, chosen := -1) -> int:
	var found := -1
	for i: int in bag.slots.size():
		if chosen >= 0 and chosen != i: continue
		if bag.slots[i].get("id") != TIN or bag.available(i) <= 0: continue
		if found >= 0: return -2
		found = i
	return found


static func _spend(bag: RefCounted, token: String) -> String:
	var count := remaining(bag.loans.get(token,{}))
	if count <= 0: return "empty"
	var ok: bool = bag.consume(token) if count == 1 else bag.set_bites(token,HELPINGS-count+1)
	return "" if ok else "save_failed"


## Called only inside the normal detached companion transaction. In
## particular, never consume a bowl, borrow a held tin or commit a reward
## independently of its lesson.
static func stage(records: Dictionary, bag: RefCounted, participant: Dictionary, action: String, day: int, token: String, slot: int) -> String:
	var row := read(records,participant.id,participant.identity)
	var error := ready(row,action,day)
	if error != "": return error
	if bag.loans.get(token,{}).get("id") != TOOLS[action]: return "target_changed"
	if action == "reward":
		error = _spend(bag,token)
		if error != "": return error
		row.lessons = int(row.lessons)+1
	elif action == "serve":
		if slot < 0 or supply(bag,slot) != slot: return "target_changed"
		var borrowed: String = bag.take(slot)
		if borrowed.is_empty(): return "empty"
		error = _spend(bag,borrowed)
		if error != "": return error
		if bag.loans.has(borrowed) and not bag.put(borrowed,slot): return "save_failed"
	row[STAMP[action]] = day
	records.get_or_add(DOMAIN,{})[participant.id] = row
	return ""
