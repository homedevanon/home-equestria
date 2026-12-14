extends Node
## Story Summary's connection to the game's AI provider.
##
## Wraps the game's own LLM client (world/ai/llm_client.gd) in a node of its own,
## so write-ups never block dialogue. Uses the provider and model from the game's
## AI Settings. Every call's token usage is returned to the caller and also
## written to the game's usage log under the kind "story_summary".

const LLM := preload("res://world/ai/llm_client.gd")
const CONFIG := preload("res://world/ai/ai_config.gd")
const PURPOSE := "story_summary"
const REASONING_ROOM := 4096

var mod: Node
var _llm: Node
var _provider := ""
var _model := ""


func setup(main: Node) -> void:
	mod = main
	if _llm == null:
		_llm = LLM.new()
		_llm.name = "StorySummaryLlm"
		_llm.status_path = ""
		add_child(_llm)


## Empty when write-ups can run; otherwise a sentence saying why not.
func not_ready_reason() -> String:
	var config: RefCounted = CONFIG.load_config()
	if config == null or not CONFIG.ai_enabled(config):
		return "AI is switched off in the game's AI Settings."
	var section: Dictionary = config.section("llm")
	if str(section.get("base_url", "")).strip_edges().is_empty() or str(section.get("model", "")).strip_edges().is_empty():
		return "Set your dialogue provider and model in Settings > AI Settings first."
	return ""


## "provider · model" as configured in the game, for the cost warning.
func model_label() -> String:
	var config: RefCounted = CONFIG.load_config()
	if config == null:
		return "unknown model"
	var section: Dictionary = config.section("llm")
	var provider := str(section.get("provider", "")).strip_edges()
	var model := str(section.get("model", "")).strip_edges()
	if model.is_empty():
		return "no model set"
	return (provider + " · " + model) if not provider.is_empty() else model


func busy() -> bool:
	return _llm != null and bool(_llm.get("busy"))


## Sends one request. `on_done` is called as (text: String, error: String,
## usage: Dictionary) with usage = {input, output, cached, reasoning, estimated}.
## Returns false when the request could not start (AI off, or already busy).
func request(system: String, user: String, output_tokens: int, on_done: Callable) -> bool:
	if _llm == null or busy():
		return false
	var config: RefCounted = CONFIG.load_config()
	if config == null or not CONFIG.ai_enabled(config):
		return false
	var section: Dictionary = config.section("llm")
	if str(section.get("base_url", "")).strip_edges().is_empty() or str(section.get("model", "")).strip_edges().is_empty():
		return false
	_llm.configure(section)
	_llm.max_tokens = maxi(output_tokens, 400)
	var sent_chars := system.length() + user.length()
	return _llm.complete_limited(system, [{"role": "user", "content": user}],
		_on_done.bind(on_done, sent_chars),
		{"output_tokens": output_tokens, "reasoning_room": REASONING_ROOM, "purpose": PURPOSE})


func cancel() -> void:
	if _llm != null and _llm.has_method("cancel"):
		_llm.cancel()


func _on_done(text: String, error: String, on_done: Callable, sent_chars: int) -> void:
	var raw: Dictionary = (_llm.get("last_usage") as Dictionary).duplicate() if _llm.get("last_usage") is Dictionary else {}
	var usage := normalize(raw, sent_chars, text.length())
	if not raw.is_empty():
		_record_in_game(raw)
	if on_done.is_valid():
		on_done.call(text, error, usage)


## Provider usage (OpenAI, Anthropic or Gemini key names, as the game's client
## reports them) -> {input, output, cached, reasoning, estimated}. With no
## report, estimates from character counts and sets estimated = true.
static func normalize(raw: Dictionary, sent_chars: int, reply_chars: int) -> Dictionary:
	if raw.is_empty():
		return {"input": sent_chars / 4, "output": reply_chars / 4, "cached": 0, "reasoning": 0, "estimated": true}
	var input := 0
	if raw.has("prompt_tokens"):
		input = int(raw.prompt_tokens)
	else:
		input = int(raw.get("input_tokens", 0)) + int(raw.get("cache_read_input_tokens", 0)) + int(raw.get("cache_creation_input_tokens", 0))
	var output := int(raw.get("completion_tokens", raw.get("output_tokens", 0)))
	var cached := int(raw.get("cache_read_input_tokens", raw.get("cached_tokens", 0)))
	var reasoning := int(raw.get("reasoning_tokens", 0))
	return {"input": input, "output": output, "cached": cached, "reasoning": reasoning, "estimated": false}


## Adds the call to the game's own usage log (story_memory.record_usage), so it
## appears in the game's AI usage totals under "story_summary".
func _record_in_game(raw: Dictionary) -> void:
	var game: Node = mod.get("game") if mod != null else null
	if not is_instance_valid(game) or game.get("world_context") == null:
		return
	var story: Variant = game.world_context.get("story")
	if story != null and story.has_method("record_usage"):
		story.record_usage(PURPOSE, raw)
