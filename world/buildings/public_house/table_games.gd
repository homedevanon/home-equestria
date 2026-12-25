extends RefCounted
## Fits the pub's table games to what the building really has. Each needs its own block of
## measured places in the scene's "fittings"; a building without the block has no such game, and
## nothing in play mentions it or loads it.
const GAMES := {"arm":"arm_table.gd","pool":"pool_table.gd","poker":"poker_table.gd"}


static func fit(room: Node3D, fittings: Dictionary, props: Dictionary) -> void:
	var tables := {}
	for key: String in GAMES:
		if not fittings.has(key): continue
		var script := load("res://world/buildings/public_house/"+str(GAMES[key])) as GDScript
		if script==null or not script.can_instantiate(): continue
		var table: Node3D = script.new()
		table.name = key.capitalize()+"Table"
		match key:
			"arm": table.configure(fittings.arm,room.chairs)
			"pool": table.configure(fittings.pool,props)
			"poker": table.configure(fittings.poker,room.chairs,props)
		tables[key] = table
		room.add_child(table)
	room.set_meta("tables",tables)
