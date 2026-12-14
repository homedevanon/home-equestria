extends "res://world/ai/tts_client.gd"

## Voice Changer: the pony's profile is swapped for one carrying the player's chosen voice just before the line is
## voiced. Everything the game decides from the profile before this point (who speaks, who hears) is untouched.

const VOICES := preload("res://mods/voice_changer/store.gd")


func synthesize_profile(text: String, profile: Dictionary, emotion: String, on_done: Callable) -> bool:
	return super(text, VOICES.apply(profile, self), emotion, on_done)
