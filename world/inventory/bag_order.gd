extends RefCounted
## One ledger transaction per gesture. Moving a stack moves its equipped
## references, never the items in the player's hands or out in the world.
## Use the store’s catalogue for both ordering and transfer capacity.
const TABS := ["All", "Food", "Tools", "Home", "Keepsakes", "Gifts"]
const ICONS := ["archive", "apple", "gear", "home", "book", "gem"]
var _store: RefCounted
var _undo := {}
var focus := -1
var note := ""

func _init(store: RefCounted) -> void:
	_store = store
	store.changed.connect(clear)

func clear() -> void:
	# Including eating, a purchase, loading another save, or a controller grab.
	_undo = {}
	note = ""

func can_undo() -> bool:
	return not _undo.is_empty() and _store.writable

func category(id: String) -> int:
	var tags: PackedStringArray = _store.CATALOG.tags(id)
	for t in ["food","fish","edible","ingredient","drink"]:
		if t in tags: return 1
	for t in ["book","letter","stationery","art","collectible"]:
		if t in tags: return 4
	if id in ["notebook","photo-journal"]: return 4
	for t in ["tool","plantable","container"]:
		if t in tags: return 2
	for t in ["home_good","wall_good","plant","fabric"]:
		if t in tags: return 3
	if "giftable" in tags: return 5
	return 2

func matches(id: String, tab: int) -> bool:
	if tab == 0: return true
	if tab == 5: return _store.CATALOG.has_tag(id,"giftable")
	return category(id) == tab

static func _compatible(a: Dictionary, b: Dictionary, catalog: Script) -> bool:
	# Bespoke portions, notes and future item state must stay independent.
	return a.size() == 2 and b.size() == 2 and a.id == b.id and catalog.stack(a.id)>1

static func _relocate(loans: Dictionary, changes: Dictionary) -> void:
	for row: Dictionary in loans.values():
		if row.get("equipped",false) and changes.has(int(row.slot)):
			row.slot = changes[int(row.slot)]

static func transfer(store: RefCounted, source: int, target: int) -> bool:
	if source == target or source<0 or target<0 or source>=store.slots.size() or target>=store.slots.size():
		return false
	var next: Array = store.slots.duplicate(true)
	var a: Dictionary = next[source]
	var b: Dictionary = next[target]
	if a.is_empty(): return false
	var checked: Dictionary = store.loans.duplicate(true)
	if _compatible(a,b,store.CATALOG):
		var amount := mini(int(a.count),store.CATALOG.stack(a.id)-int(b.count))
		if amount<=0: return false
		a.count -= amount
		b.count += amount
		# Fill with unreserved units first. If the remaining stack is
		# smaller than the number held, follow just the units that moved.
		var stay := int(a.count)
		for entry: Dictionary in checked.values():
			if entry.get("equipped",false) and int(entry.slot)==source:
				if stay>0: stay -= 1
				else: entry.slot = target
		if a.count==0: next[source] = {}
	else:
		next[source] = b
		next[target] = a
		_relocate(checked,{source:target,target:source})
	return store._commit(next,checked)

func _before(source: int) -> Dictionary:
	return {"slots":_store.slots.duplicate(true),"loans":_store.loans.duplicate(true),"focus":source}

func _done(before: Dictionary, after: int, label: String) -> bool:
	_undo = before
	focus = after
	note = label
	return true

func move(source: int, target: int) -> bool:
	var before := _before(source)
	if not transfer(_store,source,target): return false
	return _done(before,target,"Moved")

func split(index: int, quick: int) -> bool:
	if index<0 or index>=_store.slots.size(): return false
	var before := _before(index)
	var slots: Array = _store.slots.duplicate(true)
	var row: Dictionary = slots[index]
	if row.is_empty() or row.size()!=2 or row.count<2: return false
	var amount := mini(int(row.count)/2,_store.available(index))
	if amount<=0: return false
	# Prefer a regular space. No automatic change to a quick pocket.
	for i in range(quick,slots.size()):
		if not slots[i].is_empty(): continue
		slots[i] = {"id":row.id,"count":amount}
		row.count -= amount
		if not _store._commit(slots,_store.loans): return false
		return _done(before,i,"Stack split")
	return false

func tidy(quick: int, selected: int) -> bool:
	var before := _before(selected)
	var rows: Array[Dictionary] = []
	for i in range(quick,_store.slots.size()):
		var slot: Dictionary = _store.slots[i]
		if slot.is_empty(): continue
		var id := str(slot.id)
		var label := str(_store.CATALOG.definition(id).get("name",id))
		rows.append({"slot":slot.duplicate(true),"old":i,"key":"%d/%s/%s/%d/%02d"%[category(id),label.to_lower(),id,int(slot.size()!=2),i]})
	rows.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.key<b.key)
	var slots: Array = _store.slots.duplicate(true)
	var checked: Dictionary = _store.loans.duplicate(true)
	var dest := quick
	var remap := {}
	for row in rows:
		var item: Dictionary = row.slot
		if dest>quick and _compatible(item,slots[dest-1],_store.CATALOG):
			var previous: Dictionary = slots[dest-1]
			var room: int = _store.CATALOG.stack(item.id)-int(previous.count)
			# A partial merge must leave the original equipped units together.
			var moved := int(item.count) if room>=int(item.count) else mini(room,_store.available(row.old))
			previous.count += moved
			item.count -= moved
			if item.count==0:
				remap[row.old] = dest-1
				continue
		remap[row.old] = dest
		slots[dest] = item
		dest += 1
	for i in range(dest,slots.size()): slots[i] = {}
	if slots==_store.slots:
		focus = selected
		note = "Already tidy"
		return true
	_relocate(checked,remap)
	if not _store._commit(slots,checked): return false
	return _done(before,int(remap.get(selected,selected)),"Bag sorted")

func undo() -> bool:
	if not can_undo(): return false
	var before := _undo
	if not _store._commit(before.slots,before.loans): return false
	focus = before.focus
	note = "Undone"
	return true
