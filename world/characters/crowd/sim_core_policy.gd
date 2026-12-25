extends RefCounted
## Sim core switch and ownership (CPU pass 2026-12-07). Lives here, not in pony_locomotion.gd: mod packs
## (Horseville Overhaul's compat pack among them) replace whole pony scripts, and a script that
## referenced a switch defined in a replaced file stopped compiling.
##
## A pony takes part in the sim core's extras (the native navigator cadence) only when every script of
## her body and navigator chains is the game's own: not replaced by a pack, not a mod's extension. A
## pony that is not owned still joins the crowd batch exactly as before; she only skips the extras.
## Rollback for a run: `--sim-core=off`.

const MOD_LOADER := preload("res://world/modding/mod_loader.gd")
const SIMULATION := preload("res://world/performance/simulation.gd")
static var enabled: bool:
	get: return SIMULATION.enabled
	set(value): SIMULATION.enabled = value

const STOCK := ["res://world/characters/hybrid_mare/hybrid_mare.gd", "res://world/characters/background/background_pony.gd",
	"res://world/characters/princesses/princess_hybrid.gd", "res://world/characters/locomotion/pony_locomotion.gd",
	"res://world/characters/navigation/pony_navigator.gd"]

## The script and every base is the game's own file (no pack replaced it, no mod extends it).
static func owns_script(script: Script) -> bool:
	if script == null: return false
	while script != null:
		if MOD_LOADER.replaced_scripts.has(script.resource_path) or MOD_LOADER.extensions.has(script):
			return false
		script = script.get_base_script()
	return true

## A body or navigator the sim core may own: switch on, stock script chain, nothing replaced.
static func member(node: Object) -> bool:
	if not enabled or node == null: return false
	var script := node.get_script() as Script
	if not owns_script(script): return false
	while script != null:
		if script.resource_path not in STOCK: return false
		script = script.get_base_script()
	return true
