extends "res://world/population/pony_population.gd"
## Move In With Anon: the game's population with two changes. main.gd _adopt gives the world's population this script, its
## state carried over (not mod.json "extends": see main.gd): as the game makes it when somepony lives with him already
## (so the game's first house pass is this one), else as the world is ready.
##
## _assign_houses(): the game houses Ponyville's residents and keeps a reserved house (his) for its owner alone, so a
## partner who moved in with him would be taken out of his house again and given an empty one of her own. Partners
## living with him as residents (main.gd listed_partners: his house, by the game's shared home) are kept off the game's
## lists for its pass, then listed in his house: their home, their bed and their name on it ("Anon and Celestia's
## house") are the game's from there. Partners living with him as sleepers only (main.gd sleeper_partners) are kept off
## its lists too and listed nowhere: their own mod may put them on his town's roster for a resident's day there, and
## the pass would give them a house of their own and its name. With none living with him it's the game's pass
## untouched.
##
## home_house(): a partner living with him as a sleeper only (a character another mod keeps off the roster) is on no
## roster, so the game knows no home of hers. From 0.3.1 its night sends a pony about with no home to a vacant house
## nearby or out on the grass at her bedtime (night_rest.gd _guest_house, _sleep_out), and its own [go_to_bed] goes
## there too, so she would leave his house at night. Her home is his house: among its sleepers, her bed theirs, the
## game's night walks her to it, or to join him if he's in it first (_anon_in_bed). Everything else that asks where she
## lives (the living world's memory of it, bad weather, a pony stuck a day, her belongings) finds his house too.
## Everypony else's is the game's answer.

const GROUP := "move_in_with_player"


func _assign_houses() -> void:
	var mod: Node = get_tree().get_first_node_in_group(GROUP) if is_inside_tree() else null
	var partners: Dictionary = mod.call("listed_partners") if mod != null else {}
	var sleepers: Dictionary = mod.call("sleeper_partners") if mod != null and mod.has_method("sleeper_partners") else {}
	if partners.is_empty() and sleepers.is_empty():
		super()
		return
	# Off its lists for the game's pass, which then takes any house it gave them before (residents are listed again
	# below): the pass reads a copy of the roster without them. The roster itself isn't touched. Until 0.1.2 they were
	# taken out of it and put back, which moved them to its end, and a walk over the roster that stood at one of them
	# just then ended there (a `for` over a Dictionary goes on from its key's place; the living world's _sync_roster
	# asks for every pony's house as it walks, and from 0.1.2 this pass runs inside that walk as a world is made).
	var roster: Dictionary = config.assignments
	var without := roster.duplicate()
	for id: String in partners.keys() + sleepers.keys(): without.erase(id)
	config.assignments = without
	super()
	config.assignments = roster
	for id: String in partners:
		if str(houses.get(id, "")) != str(partners[id]):
			houses[id] = partners[id]
			_houses_version += 1


func home_house(id: String) -> Node3D:
	var house: Node3D = super(id)
	if house != null or not is_inside_tree(): return house
	var mod: Node = get_tree().get_first_node_in_group(GROUP)
	if mod == null or not mod.has_method("sleeper_home"): return null
	return mod.call("sleeper_home", id) as Node3D
