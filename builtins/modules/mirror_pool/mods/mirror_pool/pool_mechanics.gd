extends RefCounted
## The copies and the game's trading (world/mechanics: gifts, belongings, purses, favours; first seen in
## the 0.1.1.1 playtest, and nothing here does anything in a game without it). A copy has what the one she
## came from has (a roleplay game, not a balanced economy): the bits in her purse (ledger.gd
## pony_wallets), her belongings (belongings.gd pony_belongings; set out in no house, as a copy has no
## home of her own), and her tastes (gifts.gd tastes(), a table it reads once a session from tastes.json
## by pony id, so given again each session). The day's gift tally and signature gift start fresh, and her
## favours are her own. Sent back, all of hers goes with her and any favour she asked is called off. The
## game's state keys are its own; this writes them only where the game has them.

const LEDGER := "res://world/mechanics/ledger.gd"
const GIFTS := "res://world/mechanics/gifts/gifts.gd"
const PURSES := "pony_wallets"
const BELONGINGS := "pony_belongings"
## Hers alone, by her id: gone with her.
const HERS := ["pony_wallets", "pony_belongings", "gift_log", "signature_given"]
const ASKS := "mechanics_asks"
## Where a belonging stood in its owner's house (belongings.gd _show): not a copy's.
const HOUSE_KEYS := ["home", "pose", "no_spot"]
const CALLED_OFF := "She went back into the mirror pool."


static func present() -> bool:
	return ResourceLoader.exists(LEDGER) and ResourceLoader.exists(GIFTS)


## `to`, a new copy of `from` (whose first original is `original`), has what `from` has.
static func share(context: Node, from: String, to: String, original: String) -> void:
	if not present() or not _writable(context): return
	var state: Dictionary = context.state
	if not state.get(PURSES) is Dictionary: state[PURSES] = {}
	var ledger: Variant = load(LEDGER)
	(state[PURSES] as Dictionary)[to] = int(ledger.purse(context, from))
	var block: Variant = state.get(BELONGINGS)
	if block is Dictionary and (block as Dictionary).get(from) is Array:
		var rows: Array = []
		for row: Variant in (block as Dictionary)[from]:
			if not row is Dictionary: continue
			var kept := (row as Dictionary).duplicate(true)
			for key: String in HOUSE_KEYS: kept.erase(key)
			kept["home"] = ""
			rows.append(kept)
		(block as Dictionary)[to] = rows
	share_tastes(original, to)
	context._changed()


## Her tastes as `original` has them, for this session.
static func share_tastes(original: String, to: String) -> void:
	if not ResourceLoader.exists(GIFTS): return
	var table: Variant = _tastes()
	if table is Dictionary and (table as Dictionary).get(original) is Dictionary:
		(table as Dictionary)[to] = ((table as Dictionary)[original] as Dictionary).duplicate(true)


## At a world's load: every kept copy's tastes, and the purse and belongings of a copy made before the
## game had them (rows: pool_clones.gd rows()). What a copy no longer in the list had goes.
static func load_world(context: Node, rows: Dictionary) -> void:
	if not present() or not _writable(context): return
	for id: String in rows:
		var row: Dictionary = rows[id]
		var original := str(row.get("of", ""))
		if original == "": continue
		var wallets: Variant = context.state.get(PURSES)
		if not (wallets is Dictionary and (wallets as Dictionary).has(id)):
			share(context, original, id, original)
		else:
			share_tastes(original, id)
	var copy_id := RegEx.create_from_string("_copy_[0-9]+$")
	var tidied := false
	for key: String in HERS:
		var table: Variant = context.state.get(key)
		if not table is Dictionary: continue
		for id: Variant in (table as Dictionary).keys():
			if copy_id.search(str(id)) != null and not rows.has(str(id)):
				(table as Dictionary).erase(id)
				tidied = true
	if tidied: context._changed()


## Sent back: what was hers goes with her, and any favour she asked of the player is called off.
static func forget(context: Node, tree: SceneTree, id: String) -> void:
	if not present() or not _writable(context): return
	for key: String in HERS:
		if context.state.get(key) is Dictionary: (context.state[key] as Dictionary).erase(id)
	var asks: Node = tree.get_first_node_in_group(ASKS) if tree != null else null
	if asks != null and asks.has_method("open_rows") and asks.has_method("cancel"):
		for row: Variant in asks.call("open_rows"):
			if row is Dictionary and str((row as Dictionary).get("from", "")) == id:
				asks.call("cancel", str((row as Dictionary).get("id", "")), CALLED_OFF)
	var table: Variant = _tastes()
	if table is Dictionary: (table as Dictionary).erase(id)
	context._changed()


## gifts.gd's table of tastes by pony id (its static tastes(): the same Dictionary every call).
static func _tastes() -> Variant:
	var gifts: Variant = load(GIFTS)
	return gifts.tastes() if gifts != null else null


static func _writable(context: Node) -> bool:
	return is_instance_valid(context) and not bool(context.get("_read_only")) and context.get("state") is Dictionary
