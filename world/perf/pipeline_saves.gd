extends RefCounted
## Godot 4.5 writes its pipeline cache (user://vulkan/pipelines...cache) while the game is played. After
## every 3 MB of new pipelines a worker copies and hashes the WHOLE cache and keeps the lock that drawing
## needs, so the picture stands still for as long as that takes (RenderingDevice::_update_pipeline_cache,
## _save_pipeline_cache). With a grown cache that was 0.4 to 0.9 s, again and again in every new place.
## So the cache is not written in play. The engine always writes it when the game closes, and once more
## behind the loading cover, where most pipelines are made (world/game_loading.gd): a game that crashes
## later loses only what it built since then.
const CHUNK := "rendering/rendering_device/pipeline_cache/save_chunk_size_mb"
const NEVER := 1048576.0
static var _usual := -1.0


static func hold() -> void:
	# Android ends an app without closing it. There the cache is written as it grows.
	if OS.has_feature("mobile"): return
	if _usual < 0.0: _usual = float(ProjectSettings.get_setting(CHUNK, 3.0))
	ProjectSettings.set_setting(CHUNK, NEVER)


static func allow() -> void:
	if _usual >= 0.0: ProjectSettings.set_setting(CHUNK, _usual)
