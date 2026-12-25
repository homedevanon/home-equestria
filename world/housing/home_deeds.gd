extends RefCounted
## A permit replaces the primary home. A sale adds a separate address in
## the same checkpoint as the payment. Never keep Node references in a deed.
const CASH := preload("res://world/mechanics/ledger.gd")
const STORE := preload("res://world/inventory/inventory_store.gd")
const PRICE := 250
const MAX_HOMES := 32
const KEY := "extra_homes"
const MARK := "additional_home"

static func plot(house: Node3D) -> String:
	if not is_instance_valid(house) or not house.is_inside_tree() or house.is_queued_for_deletion(): return ""
	var parent := house.get_parent()
	if parent == null or not str(parent.name).begins_with("plot_") or parent.get_parent() == null or str(parent.get_parent().name) != "HorsevilleTown": return ""
	if not house.has_method("place_id") or (house.has_method("sky_home") and house.sky_home()): return ""
	var place: String = house.place_id()
	return place if place.begins_with("house:") else ""

static func recorded(house: Node3D, deeds: Dictionary) -> bool:
	var place := plot(house)
	var row: Variant = deeds.get(place)
	if place.is_empty() or not row is Dictionary: return false
	var name := str(house.get_parent().name)
	var id: Variant = row.get("plot")
	var bits: Variant = row.get("bits")
	return id is String and (name == id or name == id + "_home") and (bits is float or bits is int) and is_finite(bits) and bits > 0 and bits == int(bits) and bits <= 999999

static func saved(host: Node) -> Dictionary:
	var context: Node = host.get("world_context") as Node if is_instance_valid(host) else null
	if not is_instance_valid(context) or not context.get("state") is Dictionary: return {}
	var a: Variant = context.state.get("arrival")
	if not a is Dictionary or str(a.get("home","")).is_empty(): return {}
	var d: Variant = a.get(KEY)
	return d if d is Dictionary and d.size() <= MAX_HOMES else {}

static func reserve(town: Array, deeds: Dictionary) -> void:
	for home: Node3D in town:
		if not is_instance_valid(home): continue
		if not deeds.is_empty() and recorded(home,deeds):
			if not home.has_meta("reserved_for") or home.get_meta(MARK,false):
				home.set_meta("reserved_for","player")
				home.set_meta(MARK,true)
		elif home.has_meta(MARK):
			home.remove_meta(MARK)
			if str(home.get_meta("reserved_for",""))=="player": home.remove_meta("reserved_for")

static func available(story: Node, house: Node3D) -> bool:
	if not is_instance_valid(story) or not story.has_method("_alive") or not story._alive(): return false
	var a: Dictionary = story.data
	var id := plot(house)
	if id.is_empty() or a.get("home_permit") is Dictionary or str(a.get("home","")).is_empty() or a.home == id: return false
	var deeds: Variant = a.get(KEY,{})
	if not deeds is Dictionary or deeds.size() >= MAX_HOMES or deeds.has(id): return false
	return story._empty(house)

static func purchase(story: Node, house: Node3D, quote: Dictionary) -> String:
	if not available(story,house): return "This home is no longer available."
	var game: Node = story.game
	var place := plot(house)
	if quote.get("place") != place or quote.get("price") != PRICE or quote.get("house") != house.get_instance_id() or quote.get("story") != story.get_instance_id() or quote.get("home") != story.data.home or Time.get_ticks_msec() > int(quote.get("until",0)): return "Check the sign again."
	var receipt: String = quote.receipt
	if CASH.receipt_done(game,receipt): return "Check your deeds."
	var staged := {}
	var settle := func(stage: Callable) -> String:
		var build := func(doc: Dictionary) -> String:
			if not doc.get("context") is Dictionary or not doc.get("inventory") is Dictionary or not doc.context.get("arrival") is Dictionary: return "save_failed"
			if doc.context.arrival != story.data or not available(story,house) or plot(house) != place: return "changed"
			if doc.inventory.bits != CASH.balance(game,CASH.PLAYER) or doc.inventory.bits < PRICE: return "changed"
			doc.inventory.bits -= PRICE
			if not STORE.valid_document(doc.inventory): return "save_failed"
			var deeds: Dictionary = doc.context.arrival.get(KEY,{})
			deeds[place] = {"plot":str(house.get_parent().name),"bits":PRICE}
			doc.context.arrival[KEY] = deeds
			stage.call(doc.context)
			staged.wallet = doc.inventory
			staged.deeds = deeds
			return ""
		var error: String = game.saves.commit_companion(build)
		if not error.is_empty(): return "Couldn’t save the deed. No charge."
		story.data[KEY] = staged.deeds.duplicate(true)
		story._save()
		game.population.reassign_houses()
		if story.has_method("remember_extra_home"): story.remember_extra_home(house)
		game.inventory.inventory.publish_checkpoint(staged.wallet)
		return ""
	return CASH.transfer(game,CASH.PLAYER,CASH.TOWN,PRICE,"sale",{"item":place,"receipt":receipt,"town_settlement":settle})
