extends "res://world/ai/llm_client.gd"
## Anon Name: every "Anon" in a request that carries the name line becomes the name.
##
## build_request is the one place all prompts pass through, after the player's edited prompts
## (Settings -> Prompts) and personas were swapped in, so custom prompts are covered too. main.gd puts
## an invisible marker (U+200B) after the Anon of its own line "Anon's name is <Name>, ..." and gives
## that line only to ponies who know the name (Friend or closer, or told). A request without the line
## is left alone: a pony who does not know the name keeps hearing "Anon".
## Whole words only: "Anonmare", "anonymous" and "anon_day" stay as they are.

const ID := "anon_name"
const MARK := "\u200b"
const MARK_ESCAPED := "\\u200b"
const IMAGE_SLOT := "\u0001ANON_NAME_IMAGE\u0001"

var _anon_word: RegEx


func build_request(system: String, messages: Array, limits: Dictionary = {}) -> Dictionary:
	var request: Dictionary = super(system, messages, limits)
	var body: Variant = request.get("body")
	if not body is String: return request
	var text: String = body
	if not (text.contains("Anon" + MARK) or text.contains("Anon" + MARK_ESCAPED)): return request
	var anon_name: String = str(Mods.state(ID).get("name", "")).strip_edges()
	# The picture of a photo request is base64 text: keep it out of the search.
	var picture: String = str(limits.get("image_jpeg", ""))
	if not picture.is_empty(): text = text.replace(picture, IMAGE_SLOT)
	if not anon_name.is_empty() and anon_name != "Anon": text = _rename(text, anon_name)
	text = text.replace(MARK, "").replace(MARK_ESCAPED, "")
	if not picture.is_empty(): text = text.replace(IMAGE_SLOT, picture)
	request["body"] = text
	return request


## `text` is JSON: "\n" is a backslash and an n there, so a word after one still starts a word.
func _rename(text: String, anon_name: String) -> String:
	if _anon_word == null:
		_anon_word = RegEx.new()
		_anon_word.compile("(?i)(?:(?<![\\p{L}\\p{N}_])|(?<=\\\\[nrt]))anon(?![\\p{L}\\p{N}_]|\\x{200B}|\\\\u200b)")
	var json_name: String = JSON.stringify(anon_name)
	json_name = json_name.substr(1, json_name.length() - 2)
	var out := ""
	var at := 0
	for found: RegExMatch in _anon_word.search_all(text):
		out += text.substr(at, found.get_start() - at) + json_name
		at = found.get_end()
	return out + text.substr(at)
