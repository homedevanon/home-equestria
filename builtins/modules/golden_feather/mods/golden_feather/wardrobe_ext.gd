extends "res://world/characters/accessories/pony_wardrobe.gd"
## The Changeling Amulet in the game's pony wardrobe (amulet.gd): only Celestia accepts it (Luna too before 0.6.10); giving it moves the
## one amulet to her; she wears it while she holds it (unless she took it off); Celestia can't take it off while she is
## Golden Feather. Every other kind of wear is the game's own.

const _GF_AMULET := preload("res://mods/golden_feather/amulet.gd")
const _GF_REFUSED := "gf_amulet"


func _gf() -> Node:
	return _GF_AMULET.find(get_tree()) if is_inside_tree() else null


func refusal(pony_id: String, item_id: String, pony: Node3D = null) -> String:
	if item_id != _GF_AMULET.ITEM: return super(pony_id, item_id, pony)
	if pony_id not in _GF_AMULET.TAKERS: return _GF_REFUSED
	if pony != null and _GF_AMULET.scene_for(pony.get("skeleton") as Skeleton3D) == null: return "body"
	return ""


func give(pony_id: String, item_id: String, pony: Node3D = null) -> bool:
	if item_id != _GF_AMULET.ITEM: return super(pony_id, item_id, pony)
	if not can_give(pony_id, item_id, pony): return false
	var off: Array = taken_off().get(pony_id, [])
	off.erase(_GF_AMULET.KIND)
	if off.is_empty(): taken_off().erase(pony_id)
	var amulet := _gf()
	if amulet != null: amulet.call("received", pony_id)
	if game != null and game.world_context.has_method("_changed"): game.world_context._changed()
	return true


func wanted(id: String, season: String) -> Dictionary:
	var result := super(id, season)
	var amulet := _gf()
	if amulet == null or id not in _GF_AMULET.WEARERS: return result
	var golden := false
	var holder: Variant = amulet.get("mod")
	if holder is Node: golden = bool((holder as Node).get("disguised"))
	if bool(amulet.call("shows_on", id, golden)):
		for kind: String in result.keys():
			if FITTED.slot(kind) == "neck": result.erase(kind)
		result[_GF_AMULET.KIND] = 0
	return result


## Taking it off: the game's own (put away, on again when asked), except Celestia while she is Golden Feather.
func set_worn(id: String, spoken: String, on: bool) -> String:
	if not on and id == "celestia":
		var amulet := _gf()
		var holder: Variant = amulet.get("mod") if amulet != null else null
		if holder is Node and bool((holder as Node).get("disguised")) and match_item(spoken, [_GF_AMULET.KIND]).has(_GF_AMULET.KIND):
			return ""
	var changed := super(id, spoken, on)
	# 0.6.12 (user's rule): Celestia only ever takes the amulet off to give it to Anon, so her taking it off (horn magic,
	# gone from her neck) IS the hand-over. In game her model used the take-off action, not [give: ...], and nothing
	# reached Anon.
	if not on and id == "celestia" and _GF_AMULET.KIND in changed:
		var amulet := _gf()
		if amulet != null and str(amulet.call("holder")) == "celestia":
			print("[golden_feather] Celestia took the Changeling Amulet off: she hands it to Anon")
			amulet.call_deferred("hand_over", "celestia", "taking it off", true)
	return changed.replace(_GF_AMULET.KIND, "the Changeling Amulet")


func _attach(pony: Node3D, kind: String, colour: Color) -> void:
	if kind == _GF_AMULET.KIND:
		_GF_AMULET.attach(pony)
		return
	super(pony, kind, colour)


static func match_item(spoken: String, among: Array) -> Array:
	var found := super(spoken, among)
	var word := spoken.strip_edges().to_lower()
	if _GF_AMULET.KIND in among and not found.has(_GF_AMULET.KIND):
		if "amulet" in word or "pendant" in word or "necklace" in word: found.append(_GF_AMULET.KIND)
	return found


static func situation_line(pony: Node) -> String:
	var line := super(pony)
	var wearing := false
	for piece: Node in pony.find_children("Wear_" + _GF_AMULET.KIND, "", true, false):
		if not piece.is_queued_for_deletion(): wearing = true
	if not wearing: return line
	var identity: Resource = pony.get("identity")
	var item := _GF_AMULET.worn_line(str(identity.get("id")) if identity != null else "")
	if line.begins_with("- You aren't wearing"):
		return "- Right now you are wearing %s. You know you have this on, so any talk about your pendant or necklace can be about it." % item
	return line.replace("- Right now you are wearing ", "- Right now you are wearing %s, " % item)
