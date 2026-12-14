extends "res://world/customization/pony_outfit.gd"
## The Changeling Amulet is no wear for Anon's own pony form: only Celestia and Luna wear it.

static func is_wear(id: String) -> bool:
	return id != "wear:changeling-amulet:0" and super(id)
