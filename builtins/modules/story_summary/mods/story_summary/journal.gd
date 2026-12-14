extends RefCounted
## Read-only helpers over the game's story journal (world/ai/memory/story_store.gd).
## The store is a SQLite wrapper; `_rows(sql, bindings)` is its query helper.


## Rows after `after_id` (all kinds except the game's private "brain" notes),
## oldest first, at most `limit`.
static func rows_after(store: Object, after_id: int, limit: int) -> Array:
	if store == null:
		return []
	return store.lines_after(after_id, limit)


## line id -> Array of pony ids that heard it, for ids in [low, high].
static func witnesses(store: Object, low: int, high: int) -> Dictionary:
	var out := {}
	if store == null or high < low:
		return out
	for entry: Dictionary in store._rows("SELECT line, pony FROM witnesses WHERE line >= ? AND line <= ?;", [low, high]):
		var line := int(entry.get("line", 0))
		var pony := str(entry.get("pony", ""))
		if pony.is_empty() or pony in ["player", "none"]:
			continue
		if not out.has(line):
			out[line] = []
		if not pony in out[line]:
			(out[line] as Array).append(pony)
	return out


## Full rows for the given line ids, oldest first.
static func rows_by_ids(store: Object, ids: Array) -> Array:
	if store == null or ids.is_empty():
		return []
	var out: Array = []
	# SQLite limits bound parameters; query in slices.
	var step := 200
	for i in range(0, ids.size(), step):
		var part: Array = ids.slice(i, i + step)
		var marks := ",".join(part.map(func (_x: Variant) -> String: return "?"))
		out.append_array(store._rows("SELECT * FROM lines WHERE id IN (%s) ORDER BY id;" % marks, part))
	out.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return int(a.id) < int(b.id))
	return out


static func last_id(store: Object) -> int:
	return int(store.last_line_id()) if store != null else 0


## Number of "say" lines with id <= through.
static func say_count(store: Object, through: int) -> int:
	if store == null:
		return 0
	var rows: Array = store._rows("SELECT COUNT(*) AS n FROM lines WHERE kind = 'say' AND id <= ?;", [through])
	return int(rows[0].n) if not rows.is_empty() and rows[0].n != null else 0
