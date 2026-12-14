extends "res://world/ai/world_context.gd"
## Golden Feather over the world's context: the game picks the world facts and past events a pony is given partly by
## the ids of the ponies it can see, and Golden Feather's id is Celestia's. While she is Golden Feather, a pony who sees
## her sees "golden_feather" there, so Celestia's own facts don't come up for everypony who looks at a pegasus. Her own
## view is unchanged.


func lore_for(observer: String, topics: String, visible_ids: Array = [], place := "", budget := 1200, audience: Array = []) -> String:
	return super(observer, topics, _gf_seen(observer, visible_ids), place, budget, audience)


func context_for(observer: String, topics: String, visible_ids: Array = [], place := "", budget := 3200, audience: Array = []) -> String:
	return super(observer, topics, _gf_seen(observer, visible_ids), place, budget, audience)


func _gf_seen(observer: String, visible_ids: Array) -> Array:
	if observer == "celestia" or not "celestia" in visible_ids: return visible_ids
	var mod: Node = get_tree().get_first_node_in_group("golden_feather_mod") if is_inside_tree() else null
	if mod == null or not bool(mod.get("disguised")): return visible_ids
	return visible_ids.map(func(id: Variant) -> Variant: return "golden_feather" if str(id) == "celestia" else id)
