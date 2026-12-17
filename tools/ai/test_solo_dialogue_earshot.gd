extends SceneTree
## Complete a voice turn after the player aimed at a pony whose group earshot ray is blocked.

class Listener extends Node3D:
	func listen_point() -> Vector3: return global_position

class BlockedEarshot extends "res://world/ai/pony_awareness.gd":
	func can_hear(_observer: Node3D, _source: Node3D, _distance: float) -> bool: return false

class ReplyRecorder extends Node:
	var busy := false
	var requests: Array = []

	func complete_limited(_prompt: String, messages: Array, _done: Callable, _limits: Dictionary) -> bool:
		requests.append(messages)
		return true

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	# Load after autoloads mount the game's scripts when this test runs against an export.
	var fixture := GDScript.new()
	fixture.source_code = """
extends "res://world/ai/conversation_director.gd"
func _ready() -> void: pass
func system_prompt(_id: String) -> String: return ""
"""
	if fixture.reload() != OK:
		quit(1)
		return
	var director: Node = fixture.new()
	director.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(director)
	director.config = director.CONFIG.load_config([])
	director.awareness = BlockedEarshot.new()
	director.player_head = Camera3D.new()
	director.add_child(director.player_head)
	var pony := Listener.new()
	director.add_child(pony)
	pony.position = Vector3.FORWARD
	director.characters.starlight_glimmer = {"node":pony, "profile":{}, "history":[], "heard":[]}
	director._aim_start = {"id":"starlight_glimmer", "at":director._now(), "firm":true}
	var recorder := ReplyRecorder.new()
	director.llm = recorder
	director.add_child(recorder)
	director.hud = director.HUD.new()
	director.add_child(director.hud)
	# Leave the microphone outside the tree so the test never opens an input device.
	director.speech = director.SPEECH.new()
	director.speech.set_muted(true)
	director.state = "transcribing"
	director.hud.set_state("thinking", "transcribing 1.8 s...")

	var question := "Which book should we read?"
	director._on_stt_completed(HTTPRequest.RESULT_SUCCESS, 200, [], JSON.stringify({"text":question}).to_utf8_buffer())
	var caption_ok: bool = director.state == "thinking" and director.hud.detail == "You: " + question
	var mic_ok: bool = not director.speech.muted
	var reply_ok: bool = director._current == "starlight_glimmer" and recorder.requests.size() == 1 \
		and recorder.requests[0].back().content == question
	print("Solo dialogue after blocked earshot: caption=", caption_ok, " mic=", mic_ok, " reply=", reply_ok)
	director.speech.free()
	director.free()
	quit(0 if caption_ok and mic_ok and reply_ok else 1)
