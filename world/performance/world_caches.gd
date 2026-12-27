extends RefCounted
## Only completed, world-specific products. Game._exit_tree first cancels
## the impostor bake and joins the mesh workers and threaded file reads.
## Leave disk caches and their versioned source scripts untouched.
const NEAR_MESH := preload("res://world/characters/hybrid_mare/hybrid_near_mesh.gd")
const FAR_MESH := preload("res://world/characters/hybrid_mare/hybrid_far_mesh.gd")
const IMPOSTORS := preload("res://world/characters/hybrid_mare/pony_impostors.gd")
const DRAW_SOURCE := preload("res://world/performance/draw_source.gd")

static func release() -> void:
	IMPOSTORS.atlases.clear()
	IMPOSTORS._pose_sums.clear()
	NEAR_MESH.cache.clear()
	FAR_MESH.cache.clear()
	FAR_MESH.eyes_cache.clear()
	FAR_MESH.shadow_cache.clear()
	FAR_MESH._disk_missing.clear()
	DRAW_SOURCE.clear()
