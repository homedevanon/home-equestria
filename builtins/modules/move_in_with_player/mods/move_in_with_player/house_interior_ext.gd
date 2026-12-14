extends "res://world/buildings/house_interior.gd"
## Move In With Anon: the game's house, with one change. main.gd _adopt_door gives his house this script once somepony
## lives with him, its state carried over (not mod.json "extends": see main.gd).
##
## fits(): the game lets a pony walk through a house's door only if she fits it, her width against the door's and her
## height against 0.20 of the house's scale less a margin (house_interior.gd fits; house_travel.gd asks it as she
## comes and as she leaves). Half of Ponyville's plots have doors lower than Celestia needs. Living with him in one,
## she couldn't come in while he watched (the game's night put her in bed once he looked away) and couldn't walk out
## in the morning. Where the game's answer is no, two more are asked, each the game's own rule on a copy of the
## profile that clears any height, so a pony's width is still the game's to judge:
## - the way out, asked of this house alone, with no mod needed: the profile is the body of a pony who stands inside
##   this house now (_stands_inside). Whoever is in may walk out, whatever she is to him by now: in the second after a
##   break-up she is off the mod's lists and still indoors, and with the mod switched off the house keeps this script
##   until the world closes and finds no mod to ask (0.1.3 left her shut in until he was 30 m off and looking away,
##   when the game takes a resident who has moved away). It lets nopony in.
## - in and out, asked of the mod (main.gd door_profile): the profile is the body, as it is now, of a pony who lives
##   or sleeps in this house through it.
## Everypony else gets the game's answer.

const GROUP := "move_in_with_player"


func fits(profile: Resource) -> bool:
	if super(profile): return true
	if _stands_inside(profile): return super(_any_height(profile))
	var mod: Node = get_tree().get_first_node_in_group(GROUP) if is_inside_tree() else null
	if mod == null or not mod.has_method("door_profile"): return false
	var lowered: Variant = mod.call("door_profile", self, profile)
	return lowered is Resource and super(lowered as Resource)


## Whether `profile` is the walking profile of a body that stands inside this house now. A pony's profile is her
## body's own object (pony_locomotion.gd makes one for each body), so her body is the one among the game's ponies
## (game.gd mares) that holds this very object; and inside is this house's own test of a point (contains), asked of
## where she stands: the test by which the game takes the house she sets out from (house_travel.gd here).
func _stands_inside(profile: Resource) -> bool:
	if profile == null or not is_inside_tree(): return false
	var game: Variant = Mods.get("game")
	var ponies: Variant = (game as Object).get("mares") if game is Object and is_instance_valid(game) else null
	if not ponies is Array: return false
	for pony: Variant in (ponies as Array):
		if not is_instance_valid(pony) or not pony is Node3D or (pony as Object).get("profile") != profile: continue
		return (pony as Node3D).is_inside_tree() and contains((pony as Node3D).global_position)
	return false


## A copy of `profile` that clears any height: its width stays as it is.
static func _any_height(profile: Resource) -> Resource:
	var lowered := profile.duplicate()
	lowered.set("clearance", 0.0)
	return lowered
