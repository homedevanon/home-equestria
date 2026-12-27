extends RefCounted
## Cadence and batch membership only apply to the game's own movement chain.
## Keep external replacement scripts and extensions on their own implementation.

const MOD_LOADER := preload("res://world/modding/mod_loader.gd")
const SIMULATION := preload("res://world/performance/simulation.gd")
static var enabled: bool:
	get: return SIMULATION.enabled
	set(value): SIMULATION.enabled = value

const STOCK := ["res://world/characters/hybrid_mare/hybrid_mare.gd", "res://world/characters/background/background_pony.gd",
	"res://world/characters/princesses/princess_hybrid.gd", "res://world/characters/locomotion/pony_locomotion.gd",
	"res://world/characters/navigation/pony_navigator.gd"]

const _ZECORA := "res://world/characters/zecora/zecora.gd"

## The script and every base is the game's own file (no pack replaced it, no mod extends it).
static func owns_script(script: Script) -> bool:
	if script == null: return false
	while script != null:
		if MOD_LOADER.replaced_scripts.has(script.resource_path) or MOD_LOADER.extensions.has(script):
			return false
		script = script.get_base_script()
	return true

## The navigator registers only when both it and its pony pass this whole-chain check.
static func member(node: Object) -> bool:
	return enabled and _movement_chain(node, false)

## Older native skip paths also duplicate movement code. Check their script
## owners before joining. With --sim-core=off retain the legacy batch rules.
static func allows_batch(node: Object) -> bool:
	return not enabled or _movement_chain(node, true)

static func _movement_chain(node: Object, batch: bool) -> bool:
	if node == null: return false
	var script := node.get_script() as Script
	if not owns_script(script): return false
	while script != null:
		if script.resource_path not in STOCK and not (batch and script.resource_path == _ZECORA): return false
		script = script.get_base_script()
	return true
