extends RefCounted
## Facial expressions for a spoken line: one per sentence at most, and a later sentence may change it
## (dev 2026-11-03: "allow ponies to use multiple facial expressions in a single response").
## Tags are never spoken or remembered.
const NAMES := ["neutral", "happy", "delighted", "silly", "amused", "crookedsmile", "relaxed", "shy", "sad", "annoyed", "angersmug", "suspicious", "angry", "ponyrage", "fearful", "disgusted", "gasp", "surprised", "confused", "ooo", "anticipation", "affectionate", "pain"]
const PROMPT := "Usually leave the face alone. Use [face:NAME] at the start of a sentence only for a change of expression. Greetings, everyday help and thanks need no tag. Happy works for friendly warmth. Faces: neutral, happy, delighted, silly, amused, crookedsmile, relaxed, shy, sad, annoyed, angersmug, suspicious, angry, ponyrage, fearful, disgusted, gasp, surprised, confused, ooo, anticipation, pain. Reserve affectionate for a rare, heartfelt reunion or deep gratitude. A face carries across sentences until changed. Tags are silent. Optional voice: [neutral] [happy] [sad] [angry] [annoyed] [fearful] [surprised] [calm] [shouting]. One optional gesture at the start: [hoofraise] (or [hoofraise:left]/[hoofraise:right]) for emphasis, [excited] for a species-specific flourish, [magic] for a horn glow, [wings:spread] or [wings:flutter] for wings. Use only gestures your body allows."
## Spike's own gestures (wave, cheer, point, shrug, fire, eat) are explained in his prompt only
## (world/ai/prompts/spike.md), so the shared prompt above costs every pony nothing extra.
const GESTURES := ["hoofraise", "magic", "wings", "excited", "wave", "cheer", "point", "shrug", "fire", "eat"]

## Optional bounded lifetimes survive the same private sentence channel as
## the expression. No free text or voice emotion leaks into the pose name.
static func valid_face(value: String) -> bool:
	if value in NAMES or value=="mask" or value=="clear":return true
	if value.length()>24:return false
	var parts:=value.split(" ")
	if parts.size()!=2 or parts[0] not in NAMES:return false
	var suffix:=parts[1].right(1)
	var raw:=parts[1].left(-1)
	if raw.length()>2 or not raw.is_valid_int() or str(int(raw))!=raw:return false
	return int(raw)>=1 and ((suffix=="s" and int(raw)<=60) or (suffix=="t" and int(raw)<=6))


static func plain_face(value:String)->String:
	if value=="mask":return "neutral"
	return value.get_slice(" ",0) if valid_face(value) and value!="clear" else ""


static func parse(text: String) -> Dictionary:
	var regex := RegEx.new()
	regex.compile("(?i)\\[face\\s*:\\s*([^\\]\\r\\n]*)\\]")
	var expression := ""
	for match_value in regex.search_all(text):
		var value := match_value.get_string(1).strip_edges().to_lower()
		if expression.is_empty() and valid_face(value): expression = value
	var gestures := RegEx.new()
	gestures.compile("(?i)\\[\\s*(hoofraise|magic|wings|excited|wave|cheer|point|shrug|fire|eat)\\s*(?::\\s*(left|right|spread|flutter)\\s*)?\\]")
	var gesture := ""
	var found := gestures.search(text)
	if found != null: gesture = found.get_string(1).to_lower() + (":" + found.get_string(2).to_lower() if found.get_string(2) != "" else "")
	var speech := gestures.sub(regex.sub(text, "", true), "", true)
	return {"speech":speech.strip_edges(), "face":expression, "gesture":gesture}

## Faces per sentence of a raw tagged line (split by speech_sentences.gd `split`), in order:
## [{"key": letters of the sentence, "face": NAME}]. A sentence without its own face tag keeps the
## one before it ("" before the first).
static func sentence_faces(sentences: Array[String]) -> Array:
	var regex := RegEx.new()
	regex.compile("(?i)\\[face\\s*:\\s*([^\\]\\r\\n]*)\\]")
	var result: Array = []
	var face := ""
	for sentence: String in sentences:
		for match_value in regex.search_all(sentence):
			var value := match_value.get_string(1).strip_edges().to_lower()
			if valid_face(value):
				face = value
				break
		var key := sentence_key(sentence)
		if not key.is_empty(): result.append({"key": key, "face": face})
	return result

## A model marks a stressed word with stars ("he is a *child*, dear", "A *date*?") as well as
## stage directions ("*sighs* Well..."). The cleaners drop everything between stars, which lost
## the stressed word and left "he is a , dear" (dev 2026-11-11). This takes the stars off a
## stressed word and leaves stage directions for the cleaners: starred words that follow a word
## of the same clause, or one starred word right before "?" or "!".
static var _stressed: RegEx
static func unstar(text: String) -> String:
	if not "*" in text: return text
	if _stressed == null:
		_stressed = RegEx.create_from_string("(?<=[\\p{L}\\p{N}] )\\*{1,2}([^*\\n]{1,40}?)\\*{1,2}(?=[\\s,.!?;:\u2026\u2014-]|$)|\\*{1,2}([\\p{L}'\u2019-]{1,24})\\*{1,2}(?=[?!])")
	return _stressed.sub(text, "$1$2", true)

## A sentence reduced to lower-case letters and digits, without bracket tags or *actions*, so a raw
## sentence and its cleaned spoken copy compare equal.
static func sentence_key(text: String) -> String:
	var tags := RegEx.new()
	tags.compile("\\*[^*]*\\*|\\[[^\\]]*\\]")
	var plain := tags.sub(unstar(text), "", true).to_lower()
	var out := ""
	for c in plain:
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"): out += c
	return out

## The face for one spoken sentence of a line: the first unused entry of `faces` (from
## sentence_faces) at or after `cursor[0]` whose text matches; the cursor moves past it. No match
## keeps `fallback`.
static func face_for(faces: Array, sentence: String, cursor: Array, fallback: String) -> String:
	var key := sentence_key(sentence)
	if key.is_empty(): return fallback
	for i in range(int(cursor[0]), faces.size()):
		var entry: String = faces[i].key
		if entry == key or entry.contains(key) or key.contains(entry):
			cursor[0] = i if entry.length() > key.length() else i + 1
			return str(faces[i].face)
	return fallback
