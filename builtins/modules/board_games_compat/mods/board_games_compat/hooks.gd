extends Node
## Board games' two "use" checks, moved out of its whole copy of player/interactor.gd onto the
## game's use hook (Mods.add_use_provider, 2026-12-03). With this the game keeps its own
## interactor.gd (world/modding/hooked_files.json) and every later game fix in it reaches players
## without a compat rebuild. Same order and the same "not while carrying a pony" rule as his copy:
## the box beside an open folding board first, then the Golden Oak game table.

const FOLD := "res://world/minigames/board_games/board_fold.gd"


func _ready() -> void:
	var mods := get_node_or_null("/root/Mods")
	if mods != null and mods.has_method("add_use_provider"):
		mods.call("add_use_provider", "board_games_compat", _use, 50)


func _exit_tree() -> void:
	# Switched off mid-game: the provider must not outlive this node (2026-12-03).
	var mods := get_node_or_null("/root/Mods")
	if mods != null and mods.has_method("remove_use_provider"):
		mods.call("remove_use_provider", _use)


func _use(ctx: Dictionary) -> bool:
	if is_instance_valid(ctx.get("held")): return false
	# board_fold.gd is his file, so it is loaded when used, not at parse time (2026-12-03).
	var fold: Script = load(FOLD) as Script
	if fold != null:
		var board: Variant = fold.call("box_in_view", ctx.tree, ctx.origin, ctx.direction, minf(float(ctx.distance), float(ctx.reach)))
		if board != null: return bool(fold.call("pack_desktop", board))
	var hit: Variant = ctx.get("hit")
	if is_instance_valid(hit) and (hit as Object).has_meta("board_table"):
		var table: Variant = (hit as Object).get_meta("board_table")
		if is_instance_valid(table) and bool((table as Node).call("desktop_begin")): return true
	return false
