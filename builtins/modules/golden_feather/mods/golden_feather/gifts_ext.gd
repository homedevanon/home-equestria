extends "res://world/mechanics/gifts/gifts.gd"
## The Changeling Amulet among what a princess could hand Anon (the game's own [give: ...] action), only when amulet.gd
## says she may: Celestia when Anon knows her secret, is her Kindred Soul and asked for it; Luna whenever she has it.

const _GF_AMULET := preload("res://mods/golden_feather/amulet.gd")


func _gf() -> Node:
	return _GF_AMULET.find(get_tree()) if is_inside_tree() else null


func givables(pony_id: String) -> Array[Dictionary]:
	var rows := super(pony_id)
	var amulet := _gf()
	if amulet != null and bool(amulet.call("givable", pony_id)):
		for row: Dictionary in rows:
			if str(row.id) == _GF_AMULET.ITEM: return rows
		rows.append({"id": _GF_AMULET.ITEM, "source": "carried", "ref": ""})
	return rows


func give_to_anon(pony_id: String, pony: Node3D, item_id: String) -> Dictionary:
	var result := super(pony_id, pony, item_id)
	if ITEM_CATALOG.canonical(item_id) == _GF_AMULET.ITEM and str(result.get("status", "")) == "completed":
		var amulet := _gf()
		if amulet != null: amulet.call("gave_to_anon", pony_id)
	return result
