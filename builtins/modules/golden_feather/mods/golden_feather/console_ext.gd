extends "res://world/debug/command_console.gd"
## Golden Feather in the game's debug console (` key, once Settings > Updates has been pressed five times):
##   goldenfeather tell <pony>    the pony knows the secret, as if Anon had told her and she believed him
##   goldenfeather forget <pony>  the pony no longer knows (nor doubts)
##   goldenfeather who            who knows, and who heard it but doubts
##   goldenfeather reveal         she becomes Princess Celestia now (in the flame)
##   goldenfeather disguise       she becomes Golden Feather now (in the flame)
##   goldenfeather amulet [celestia|anon]  where the Changeling Amulet is / move it there now
##   goldenfeather visit          she comes to visit as Golden Feather now, until sunset (Anon can't call her by words)
## "gf" works in place of "goldenfeather". Every other command is the game's own.

const GF_HELP := "\ngoldenfeather tell <pony> — that pony knows Golden Feather is Celestia (as if Anon convinced her)\ngoldenfeather forget <pony> — she no longer knows\ngoldenfeather who — who knows, who doubts\ngoldenfeather reveal | disguise — she changes form now\ngoldenfeather amulet [celestia|anon] — where the Changeling Amulet is, or move it\ngoldenfeather visit — she comes to visit as Golden Feather now, until sunset (gf works too)"


func execute(text: String) -> String:
	var command := text.get_slice(" ", 0).to_lower()
	if command == "help": return str(await super.execute(text)) + GF_HELP
	if command not in ["goldenfeather", "gf"]: return await super.execute(text)
	var mod: Node = get_tree().get_first_node_in_group("golden_feather_mod") if is_inside_tree() else null
	if mod == null: return "Golden Feather isn't running."
	var rest := text.substr(command.length()).strip_edges()
	var action := rest.get_slice(" ", 0).to_lower()
	var who := rest.substr(action.length()).strip_edges()
	match action:
		"who", "":
			return str(mod.call("debug_who"))
		"reveal", "celestia":
			return str(mod.call("debug_change", false))
		"disguise", "golden":
			return str(mod.call("debug_change", true))
		"visit":
			return str(mod.call("debug_visit"))
		"amulet":
			var amulet: Variant = mod.get("amulet")
			if not amulet is Node: return "The Changeling Amulet isn't running."
			if who.is_empty(): return str((amulet as Node).call("status"))
			return str((amulet as Node).call("debug_move", who.to_lower()))
		"tell", "forget":
			if who.is_empty(): return "Usage: goldenfeather %s <pony id or name>" % action
			var id := resolve_pony(who)
			if id.is_empty():
				var near := nearest_ponies(who)
				return "No pony called '%s'.%s" % [who, (" Did you mean: " + ", ".join(near) + "?") if not near.is_empty() else ""]
			return str(mod.call("debug_" + action, id, CATALOGUE.pony_name(id)))
	return "Usage: goldenfeather tell|forget <pony>, goldenfeather reveal|disguise, goldenfeather amulet [celestia|anon], goldenfeather visit, or goldenfeather who"
