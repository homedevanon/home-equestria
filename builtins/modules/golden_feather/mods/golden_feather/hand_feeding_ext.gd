extends "res://world/relationships/hand_feeding.gd"
## The Changeling Amulet held up to a pony who won't take it (only Celestia will): the game's refusal, with words
## of its own (the game's refusal table is a constant).

const _GF_ITEM := "wear:changeling-amulet:0"
const _GF_HER := "it isn't yours to give away, and it is not something you would wear: it plainly belongs to somepony else."
const _GF_LUNA := "it is your sister Celestia's amulet, and disguises are her way, not yours: Anon should give it back to her."


func _decline_wear(pony: Node3D, pony_id: String, id: String, wardrobe: Node) -> void:
	var reason := str(wardrobe.call("refusal", pony_id, id, pony)) if wardrobe.has_method("refusal") else ""
	if id != _GF_ITEM or reason != "gf_amulet":
		super(pony, pony_id, id, wardrobe)
		return
	var identity: Resource = pony.get("identity")
	var name := str(identity.get("display_name")) if identity != null and not str(identity.get("display_name")).is_empty() else pony_id.replace("_", " ").capitalize()
	var bar: Variant = game.inventory.get("hotbar") if is_instance_valid(game.get("inventory")) else null
	if bar is Node and (bar as Node).has_method("set_message"): (bar as Node).call("set_message", "%s won't take the Changeling Amulet: %s" % [name, "it is her sister's: give it back to Princess Celestia." if pony_id == "luna" else "only Princess Celestia will."])
	if pony.has_method("set_action_gaze"): pony.set_action_gaze(game._find_camera(game.player) if game.has_method("_find_camera") else null)
	var mech := _mechanics()
	if mech != null and mech.get("gifts") != null and (mech.gifts as Node).has_method("declined"): mech.gifts.declined(pony, pony_id, id, _GF_LUNA if pony_id == "luna" else _GF_HER)
	print("[gift] %s won't take the Changeling Amulet" % pony_id)
