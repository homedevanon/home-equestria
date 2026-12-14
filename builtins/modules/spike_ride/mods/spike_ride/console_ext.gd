extends "res://world/debug/command_console.gd"
## Spike Rides Along in the game's debug console (` key, once Settings > Updates has been pressed five times):
##   ride                       status
##   ride on / ride off         Spike climbs onto Twilight's back / hops down (no asking needed)
##   ride away / ride back      send Spike off (until Twilight's outing with Anon ends, or tomorrow) / let him ride again
##   ride auto on|off           his riding habit
##   ride days <percent>        how many days are "out together" days (his plans wait while he's with her); default 50
##   ride today together|apart  settle today's roll by hand
##   ride judge ai|words        understand talk with the AI model (default) or the old phrase lists
##   ride seat <up> <back>      move his seat, in centimetres (e.g. "ride seat 2 -3"); "ride seat" shows it, "ride seat reset"

const _SR_HELP := "\nride [status] | on | off | away | back | auto on|off | days <percent> | today together|apart | judge ai|words | seat [<up cm> <back cm> | reset] — Spike riding on Twilight's back"


func execute(text: String) -> String:
	var command := text.get_slice(" ", 0).to_lower()
	if command == "help": return str(await super.execute(text)) + _SR_HELP
	if command != "ride": return await super.execute(text)
	var mod: Node = get_tree().get_first_node_in_group("spike_ride_mod") if is_inside_tree() else null
	if mod == null: return "Spike Rides Along isn't running."
	var rest := text.substr(command.length()).strip_edges()
	var action := rest.get_slice(" ", 0).to_lower()
	return str(mod.call("debug", action, rest.substr(action.length()).strip_edges()))
