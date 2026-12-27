extends RefCounted
## A timetable or a request for directions needs the pilots, not a flight controller.
const RIDE_PILOTS := ["cherry_berry"]
const DUTY := "res://world/life/day/actions/fly_balloon.gd"
const MODS := preload("res://world/modding/mod_loader.gd")

static func available() -> Array:
	if not ResourceLoader.exists(DUTY): return []
	var replacement := MODS.replacement_script(DUTY)
	if replacement != null:
		return replacement.get_script_constant_map().get("RIDE_PILOTS", [])
	return RIDE_PILOTS
