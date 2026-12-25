extends RefCounted
## A domain supplies a mutator for detached state. Nothing it edits is
## published before GameSaves has durably written the whole world.
const BOOKS := preload("res://world/books/book_library.gd")
const STORE := preload("res://world/inventory/inventory_store.gd")
const CODE := preload("res://world/pottery/vase_code.gd")
const ART := preload("res://world/pottery/vase_store.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const GOODS := preload("res://world/mechanics/gifts/belongings.gd")
const KEY := GOODS.STATE_KEY
const LIMIT := 256
var records := {}
var receipts := {}
var last := ""
var service: Node

static func key() -> String:
	return Crypto.new().generate_random_bytes(12).hex_encode()

func checkpoint() -> Dictionary:
	return {"records":records.duplicate(true),"receipts":receipts.duplicate(true)}

func restore(raw: Variant) -> void:
	records.clear()
	receipts.clear()
	last = ""
	if not raw is Dictionary: return
	if raw.get("records") is Dictionary:
		for domain in raw.records:
			if domain is String and raw.records[domain] is Dictionary: records[domain] = raw.records[domain].duplicate(true)
	if raw.get("receipts") is Dictionary:
		for receipt in raw.receipts:
			if receipt is String and receipt.length()==24 and receipt.is_valid_hex_number(false) and raw.receipts[receipt] is String:
				receipts[receipt] = raw.receipts[receipt].left(48)
				if receipts.size() >= LIMIT: break

## The ID originates here or in a pending op. It never comes from generated text.
func commit(receipt: String, kind: String, prepare: Callable, shelf_change := Callable(), clear_pin := "", stock_change := Callable(), stock_owner := "food") -> String:
	if receipts.has(receipt): return "already_done"
	var game: Node = service.game
	var saves: Node = game.get("saves")
	var context: Node = game.get("world_context")
	var ui: Node = game.get("inventory")
	if not is_instance_valid(saves) or not is_instance_valid(context) or not is_instance_valid(ui) or context.get("_read_only")==true: return "save_failed"
	var store: RefCounted = ui.get("inventory")
	if store == null or not store.writable or not saves.has_method("commit_companion"): return "save_failed"
	if saves.busy or saves.restoring: return "busy"
	var staged: Dictionary = {}
	var build := func(doc: Dictionary) -> String:
		if not doc.get("companions") is Dictionary or not doc.get("inventory") is Dictionary or not doc.get("context") is Dictionary: return "save_failed"
		var next: Dictionary = doc.companions.transfers
		if next.receipts.has(receipt): return "already_done"
		var copy := STORE.new()
		copy.slots = doc.inventory.slots.duplicate(true)
		copy.loans = doc.inventory.checked_out.duplicate(true)
		copy.bits = int(doc.inventory.bits)
		copy.parked = doc.inventory.get("parked",[]).duplicate(true)
		copy.tailoring = doc.inventory.get("tailoring",{}).duplicate(true)
		var result: Variant = prepare.call(next.records,doc.context,copy)
		if not result is String: return "save_failed"
		if not result.is_empty(): return result
		if shelf_change.is_valid():
			if not doc.get("books") is Dictionary or not doc.books.get("shelves") is Dictionary: return "save_failed"
			var shelf_error: Variant = shelf_change.call(doc.books.shelves)
			if not shelf_error is String: return "save_failed"
			if not shelf_error.is_empty(): return shelf_error
			if not BOOKS.valid_state(doc.books): return "save_failed"
			staged.books = doc.books
		if stock_change.is_valid():
			# The live display is untouched while the save owner writes the
			# inventory, purses, receipt and this exact set of missing slots.
			if stock_owner not in ["food","shops"] or not doc.get(stock_owner) is Dictionary:return "save_failed"
			var issue:Variant=stock_change.call(doc[stock_owner])
			if not issue is String:return "save_failed"
			if issue!="":return issue
			if stock_owner=="food":
				if not preload("res://world/food/food_world.gd").valid_snapshot(doc.food):return "save_failed"
			elif not preload("res://world/shop/shop_world.gd").valid_snapshot(doc.shops):return "save_failed"
		if not clear_pin.is_empty():
			var meals: Dictionary=doc.get("needs",{}).get("meals",{})
			if meals.get("list")==clear_pin: meals.erase("list")
		var inventory: Dictionary = copy.document()
		if not STORE.valid_document(inventory): return "save_failed"
		if doc.inventory != inventory:
			doc.inventory = inventory
			staged.inventory = inventory
		if doc.context.get(KEY,{}) != context.state.get(KEY,{}):
			staged.belongings = doc.context[KEY]
		next.receipts[receipt] = kind
		while next.receipts.size() > LIMIT: next.receipts.erase(next.receipts.keys()[0])
		staged.transfers = next
		return ""
	var result: String = saves.commit_companion(build)
	if not result.is_empty(): return result
	if staged.is_empty(): return "save_failed"
	var previous: Dictionary = context.state.get(KEY,{})
	records = staged.transfers.records
	receipts = staged.transfers.receipts
	last = receipt
	if staged.has("belongings"):
		var mech: Node = game.get("mechanics")
		if mech != null and is_instance_valid(mech.get("belongings")):
			for id in previous:
				if previous[id] == staged.belongings.get(id): continue
				if not previous[id] is Array: continue
				for entry in previous[id]:
					if entry is Dictionary and not entry in staged.belongings.get(id,[]): mech.belongings._free_node(id,entry)
		context.state[KEY] = staged.belongings
		context._changed()
	if staged.has("books"): BOOKS.publish_checkout(staged.books)
	if staged.has("inventory"): store.publish_checkpoint(staged.inventory)
	return ""

## Only a piece held out to the recipient can change hands. A look,
## a matching fabric, or the same slot after a swap conveys no authority.
func give_piece(id:String,side:String,item:Node,receipt:String)->String:
	var ui:Node=service.game.get("inventory")
	if not is_instance_valid(ui) or not is_instance_valid(item) or not item.is_inside_tree() or ui.held.get(side)!=item:return "target_changed"
	var article:=str(item.get_meta("item_id",""))
	var token:=str(item.get_meta("token",""))
	if not CATALOG.SEWN.valid(article) or article in CATALOG.SEWN.STOCK:return "wrong_item"
	if not service.willing(id):return "declined"
	var stage:=func(logs:Dictionary,state:Dictionary,bag:RefCounted)->String:
		if ui.held.get(side)!=item or bag.loans.get(token,{}).get("id")!=article:return "target_changed"
		if not STORE.RAIL.world_unique(bag.document(),state):return "conflict"
		if not bag.consume(token):return "save_failed"
		if add(state,id,article,"player",service.day()).is_empty():return "no_space"
		logs.get_or_add("gift_reactions",{})[receipt]={"owner":id,"item":article}
		if not STORE.RAIL.world_unique(bag.document(),state):return "conflict"
		return ""
	return commit(receipt,"gift",stage)


func return_piece(id:String,item:String,receipt:String)->Dictionary:
	if not CATALOG.SEWN.valid(item) or item in CATALOG.SEWN.STOCK:return {"error":"wrong_item"}
	var granted:={}
	var stage:=func(logs:Dictionary,state:Dictionary,bag:RefCounted)->String:
		if not STORE.RAIL.world_unique(bag.document(),state):return "conflict"
		var list:=rows(state,id)
		var index:=list.find_custom(func(row:Variant)->bool:return row is Dictionary and row.get("id")==item)
		if index<0:return "missing_item"
		list.remove_at(index)
		granted.slot=bag.grant(item,1)
		if granted.slot<0:return "no_space"
		var pending:Dictionary=logs.get("gift_reactions",{})
		for key:String in pending.keys():
			if pending[key] is Dictionary and pending[key].get("item")==item:pending.erase(key)
		if not STORE.RAIL.world_unique(bag.document(),state):return "conflict"
		return ""
	var error:=commit(receipt,"received",stage)
	if error!="":return {"error":error}
	var hand:=preload("res://world/mechanics/hand_over.gd")
	return {"error":"","where":hand.take_granted(service.game.inventory,granted.slot)}


static func rows(state: Dictionary, id: String) -> Array:
	if not state.get(KEY) is Dictionary: state[KEY] = {}
	if not state[KEY].get(id) is Array: state[KEY][id] = []
	return state[KEY][id]

static func instance(item: String) -> String:
	return item.get_slice(":",2) if CODE.valid(item) else ""

static func valid_art(item: String) -> bool:
	return CODE.valid(item) and (CODE.glaze(item).is_empty() or ART.read(item) != null)

static func owned_count(state: Dictionary, store: RefCounted, item: String, records := {}) -> int:
	var serial := instance(item)
	if serial.is_empty(): return 0
	var n := 0
	for slot in store.slots:
		if slot is Dictionary and instance(str(slot.get("id",""))) == serial: n += int(slot.get("count",0))
	for loan in store.loans.values():
		if loan is Dictionary and not loan.get("equipped",false) and instance(str(loan.get("id",""))) == serial: n += 1
	for row in records.get("custody",{}).values():
		if row is Dictionary and instance(str(row.get("item","")))==serial: n += 1
	for parked in store.parked:
		if parked is Dictionary and instance(str(parked.get("id","")))==serial: n += int(parked.get("count",1))
	if state.get(KEY) is Dictionary:
		for list in state[KEY].values():
			if not list is Array: continue
			for row in list:
				if row is Dictionary and instance(str(row.get("id",""))) == serial: n += 1
	return n

static func add(state: Dictionary, owner: String, item: String, giver: String, day: int) -> Dictionary:
	var list := rows(state,owner)
	if list.size()>=GOODS.MAX_PER_PONY or not CATALOG.has(item): return {}
	var n := 0
	for row in list:
		if row is Dictionary: n=maxi(n,int(row.get("n",0)))
	var entry := {"id":item,"from":giver,"value":CATALOG.value(item),"day":day,"n":n+1,"home":""}
	list.append(entry)
	return entry
