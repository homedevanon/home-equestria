extends RefCounted

## Voice Changer: the player's chosen voices, shared by the settings tab and the voice client.
## Kept outside any world, in user://mods/data/voice_changer/voices.json: {"<pony id>": "<voice>"}.
## A voice is a voice server's character id ("custom_male_anonling"), a speaker number ("19"), or another
## pony's id ("rarity"), which borrows everything that pony's voice is made of.

const FILE := "voices.json"
const LONGEST := 80
## What a pony's profile says about its voice; borrowed whole from the pony whose voice is picked.
const VOICE_KEYS := ["tts_speaker_id", "openai_voice", "tts_default_emotion", "tts_style_strength"]

static var voices := {}
static var active := true
static var _loaded := false


static func path() -> String:
	return Mods.data_folder("voice_changer").path_join(FILE)


static func load_file() -> void:
	_loaded = true
	voices = {}
	if not FileAccess.file_exists(path()): return
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(path()))
	if not saved is Dictionary:
		push_warning("[voice_changer] could not read " + path())
		return
	for id: Variant in saved:
		var voice := str(saved[id]).strip_edges().left(LONGEST)
		if id is String and not (id as String).is_empty() and not voice.is_empty(): voices[id] = voice


## Sets a pony's voice ("" puts its own voice back). False when the choice could not be saved.
static func set_voice(id: String, voice: String) -> bool:
	if not _loaded: load_file()
	voice = voice.strip_edges().left(LONGEST)
	if voice.is_empty() or voice == id: voices.erase(id)
	else: voices[id] = voice
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path().get_base_dir()))
	var file := FileAccess.open(path(), FileAccess.WRITE)
	if file == null:
		push_error("[voice_changer] could not save " + path())
		return false
	file.store_string(JSON.stringify(voices, "\t"))
	file.close()
	return true


## The profile to voice a line with: the pony's own, or a copy that carries the chosen voice.
static func apply(profile: Dictionary, client: Node) -> Dictionary:
	if not active: return profile
	if not _loaded: load_file()
	if voices.is_empty(): return profile
	var id := str(profile.get("id", ""))
	var chosen := str(voices.get(id, ""))
	if chosen.is_empty():
		# Feed Your Queen has already put an Anonling's own voice id in place of its id; its tag still names it.
		var tag := str(profile.get("tag", ""))
		if not tag.is_empty() and id == str(profile.get("tts_character_id", "")): chosen = str(voices.get(tag, ""))
	if chosen.is_empty(): return profile
	var changed := profile.duplicate(true)
	# A pony the player gave a voice to speaks with it, even one set to Ponese in its own profile.
	changed.erase("voice_mode")
	changed["voice_status"] = "character voice"
	if chosen.is_valid_int():
		changed["tts_speaker_id"] = int(chosen)
		return changed
	changed["id"] = chosen
	changed["tts_character_id"] = chosen
	var other := pony_profile(client, chosen)
	if other.is_empty():
		if str(client.get("provider")) == "openai": changed["openai_voice"] = chosen
		return changed
	for key: String in VOICE_KEYS:
		if other.has(key): changed[key] = other[key]
		else: changed.erase(key)
	var own_voice := str(other.get("tts_character_id", ""))
	if not own_voice.is_empty():
		changed["id"] = own_voice
		changed["tts_character_id"] = own_voice
	return changed


## A pony's profile, from the world if it is there and from its profile file if not, or {}.
static func pony_profile(from: Node, id: String) -> Dictionary:
	var profile: Variant = present_ponies(from).get(id)
	if profile is Dictionary: return profile
	scan()
	profile = catalog.get(id, {}).get("profile")
	return profile if profile is Dictionary else {}


## Every pony with a profile file, in the game or in a mod, whether or not it is in the world: id -> {"profile", "modded"}.
static var catalog := {}
static var _scanned := false
## Where profile files are looked for, and whether what is found there counts as modded. Mods that write a
## character's profile while the game runs (Queen Chrysalis) keep it in their data folder.
const PLACES := [["res://world/ai/characters", false, 1], ["res://world/characters", false, 4],
	["res://mods", true, 5], ["user://mods/data", true, 4]]
const LARGEST_PROFILE := 16384
const MOST_FILES := 4000


static func scan(again := false) -> void:
	if _scanned and not again: return
	_scanned = true
	catalog = {}
	var budget := [MOST_FILES]
	for place: Array in PLACES: _scan_folder(str(place[0]), bool(place[1]), int(place[2]), budget)


static func _scan_folder(folder: String, modded: bool, depth: int, budget: Array) -> void:
	var dir := DirAccess.open(folder)
	if dir == null: return
	for file: String in dir.get_files():
		if budget[0] <= 0: return
		if file.get_extension() != "json" or file in ["mod.json", "mod.built.json"]: continue
		budget[0] -= 1
		var path := folder.path_join(file)
		var reader := FileAccess.open(path, FileAccess.READ)
		if reader == null or reader.get_length() > LARGEST_PROFILE: continue
		var profile: Variant = JSON.parse_string(reader.get_as_text())
		if not profile is Dictionary or not profile.get("id") is String or (profile.id as String).is_empty(): continue
		if not (profile.has("tts_speaker_id") or profile.has("tts_character_id") or profile.has("chatter_bank") \
				or (profile.has("prompt") and profile.has("name"))): continue
		# A pony's own profile is named after it; a variant of it (a disguise) does not replace it.
		if not catalog.has(profile.id) or file.get_basename() == profile.id:
			catalog[profile.id] = {"profile": profile, "modded": modded}
	if depth <= 0: return
	for sub: String in dir.get_directories():
		if sub.begins_with(".") or sub in ["tests", "licenses", "native"]: continue
		_scan_folder(folder.path_join(sub), modded, depth - 1, budget)


## Every pony there is to list: id -> {"profile", "modded", "present"}. Those in the world, then those only on file.
static func listed_ponies(from: Node) -> Dictionary:
	scan()
	var found := {}
	var present := present_ponies(from)
	for id: String in present:
		var modded := bool(catalog.get(id, {}).get("modded", not _base_actor.has(id)))
		found[id] = {"profile": present[id], "modded": modded, "present": true}
	for id: String in catalog:
		if not found.has(id): found[id] = {"profile": catalog[id].profile, "modded": catalog[id].modded, "present": false}
	return found


## Ids of ponies in the world whose profile file is the game's own, noted by present_ponies.
static var _base_actor := {}


## Every pony the conversation director knows in this world: id -> profile.
static func present_ponies(from: Node) -> Dictionary:
	var found := {}
	if not is_instance_valid(from) or not from.is_inside_tree(): return found
	var director := from.get_tree().get_first_node_in_group("conversation_director")
	var characters: Variant = director.get("characters") if is_instance_valid(director) else null
	if not characters is Dictionary: return found
	for id: Variant in characters:
		var entry: Variant = characters[id]
		var profile: Variant = entry.get("profile") if entry is Dictionary else null
		if not profile is Dictionary: continue
		found[str(id)] = profile
		var actor: Variant = entry.get("node")
		if is_instance_valid(actor) and str(actor.get("ai_profile")).begins_with("res://world/"): _base_actor[str(id)] = true
	return found
