extends Node

## Voice Changer: lets the player give any pony another voice from Settings, with no pack to rebuild.
## The choices live in store.gd; ext/tts_client.gd applies them to each line just before it is voiced.

const VOICES := preload("res://mods/voice_changer/store.gd")
const UI := preload("res://mods/voice_changer/settings_ui.gd")


func _ready() -> void:
	VOICES.active = true
	VOICES.load_file()
	var ui := UI.new()
	ui.name = "VoiceChangerSettings"
	add_child(ui)


func _exit_tree() -> void:
	# The voice client keeps its extension until the game restarts; this makes it pass lines through untouched.
	VOICES.active = false
