extends Node

const BASE_ID := "snowpity_base"
const MARE_PREFIX := "snowpity_mare_"
const FILLY_PREFIX := "snowpity_filly_"
const TRIGGERS := ["snowpity", "snow pity", "snowpitty", "snow pitty", "snow-pity"]
const GROUP_ONE := [
	"It's rude to ask about it!",
	"It's different for every mare.",
	"It's not what it sounds like.",
	"It's not something we talk about.",
	"It's a little embarrassing.",
	"It's none of Anon's business.",
	"It's a long story.",
	"It's mostly decorative.",
	"It's been behaving lately.",
]
const MOOD_ONE := {
	"happy": 7,
	"amused": 8,
	"relaxed": 1,
	"shy": 4,
	"sad": 6,
	"annoyed": 0,
	"angry": 5,
	"surprised": 2,
	"confused": 3,
}
const DEFAULTS := {
	"aloe": 3,
	"amethyst_star": 6,
	"angel_wings": 8,
	"apple_bumpkin": 6,
	"applejack": 5,
	"banana_fluff": 1,
	"beauty_brass": 8,
	"berry_punch": 8,
	"blossomforth": 4,
	"blue_bobbin": 7,
	"caramel_apple": 1,
	"celestia": 7,
	"cheerilee": 1,
	"cherry_berry": 8,
	"cherry_spices": 3,
	"clear_skies": 1,
	"clear_sky": 8,
	"cloud_kicker": 8,
	"cloudchaser": 8,
	"cloudy_quartz": 5,
	"coco_pommel": 4,
	"coloratura": 6,
	"daisy": 6,
	"daring_do": 2,
	"derpy_hooves": 4,
	"diamond_mint": 7,
	"dr_fauna": 1,
	"fiddly_twang": 6,
	"fleetfoot": 8,
	"flitter": 6,
	"florina_tart": 3,
	"fluttershy": 4,
	"golden_harvest": 1,
	"helia": 3,
	"janine_manewitz": 5,
	"lemon_hearts": 6,
	"lemony_gem": 7,
	"lighthoof": 8,
	"lightning_dust": 0,
	"lilac_links": 1,
	"lily_lace": 7,
	"lily_valley": 7,
	"limestone_pie": 5,
	"lotus_blossom": 3,
	"luna": 2,
	"luster_dawn": 1,
	"lyra_heartstrings": 8,
	"lyrica_lilac": 6,
	"marble_pie": 4,
	"maud_pie": 3,
	"mayor_mare": 5,
	"meadow_flower": 1,
	"merry_may": 8,
	"minuette": 6,
	"misty_fly": 8,
	"moon_dancer": 3,
	"mrs_shy": 4,
	"ms_harshwhinny": 5,
	"night_glider": 5,
	"nurse_redheart": 1,
	"octavia_melody": 3,
	"orange_swirl": 1,
	"peachy_sweet": 1,
	"perfect_pie": 8,
	"photo_finish": 7,
	"pinkie_pie": 8,
	"pinny_lane": 8,
	"prim_hemline": 7,
	"rainbow_dash": 8,
	"rainbowshine": 7,
	"rarity": 7,
	"raven_inkwell": 5,
	"red_gala": 7,
	"roseluck": 6,
	"royal_ribbon": 7,
	"saffron_masala": 1,
	"sassaflash": 0,
	"sea_swirl": 6,
	"shimmy_shake": 8,
	"shoeshine": 1,
	"silver_spanner": 5,
	"somnambula": 6,
	"spitfire": 0,
	"sprinkle_medley": 6,
	"starlight_glimmer": 2,
	"stellar_flare": 4,
	"strawberry_sunrise": 0,
	"sugar_belle": 5,
	"sunny_rays": 8,
	"sunset_shimmer": 2,
	"sunshower": 1,
	"sunshower_raindrops": 3,
	"suri_polomare": 5,
	"surprise": 8,
	"sweetie_drops": 3,
	"tempest_shadow": 2,
	"tree_hugger": 1,
	"trixie": 0,
	"twilight_sparkle": 1,
	"twilight_velvet": 6,
	"twinkleshine": 3,
	"twist": 4,
	"vapor_trail": 8,
	"vinyl_scratch": 3,
	"white_lightning": 8,
	"wild_fire": 0,
	"windy_whistles": 6,
	"zecora": 2,
}
const FILLY_LINE := "Your snowpity: You are not sure what it is yet."
const SCAN_SECONDS := 15.0

var _context
var _game
var _impressions
var _scan_timer: Timer
var _fillies: Dictionary = {}
var _installed: Dictionary = {}


func _ready() -> void:
	Mods.world_ready.connect(_on_world_ready)
	Mods.world_closed.connect(_on_world_closed)
	_scan_timer = Timer.new()
	_scan_timer.wait_time = SCAN_SECONDS
	_scan_timer.timeout.connect(_scan)
	add_child(_scan_timer)
	if is_instance_valid(Mods.game):
		_on_world_ready.call_deferred(Mods.game)


func _exit_tree() -> void:
	_cleanup()


func _on_world_ready(game: Node) -> void:
	if not is_instance_valid(game) or not game.is_inside_tree():
		return
	if _game == game and is_instance_valid(_context):
		return
	var context: Variant = game.get("world_context")
	if not is_instance_valid(context):
		return
	_game = game
	_context = context
	if _context.has_signal("reopened") and not _context.reopened.is_connected(_on_reopened):
		_context.reopened.connect(_on_reopened)
	var impressions: Variant = _context.get("impressions")
	if is_instance_valid(impressions) and impressions.has_signal("changed"):
		_impressions = impressions
		if not _impressions.changed.is_connected(_on_impressions_changed):
			_impressions.changed.connect(_on_impressions_changed)
	_scan()
	_ensure_timer()


func _on_world_closed(_closed_game: Node) -> void:
	_cleanup()


func _on_reopened(_world_id: String) -> void:
	if not is_instance_valid(_context):
		return
	_installed.clear()
	for raw_id: Variant in _fillies.keys():
		_install_filly(str(raw_id))
	_scan()
	_ensure_timer()


func _on_impressions_changed(id: String) -> void:
	_refresh_mare(id)


func _scan() -> void:
	if not is_instance_valid(_context) or not is_instance_valid(_game):
		return
	var director: Variant = _game.get("director")
	if not is_instance_valid(director):
		return
	var characters: Variant = director.get("characters")
	if not characters is Dictionary:
		return
	var viewers: Array[String] = []
	for raw_id: Variant in characters:
		var id := str(raw_id)
		if id.begins_with("anon_pony_"):
			continue
		var slot: Variant = characters[raw_id]
		if not slot is Dictionary:
			continue
		var node: Variant = slot.get("node")
		if not is_instance_valid(node):
			continue
		var identity: Variant = node.get("identity")
		if identity == null:
			continue
		var filly := bool(identity.get("filly"))
		var stallion := bool(identity.get("stallion"))
		viewers.append(id)
		if filly and stallion:
			if _fillies.has(id):
				_fillies.erase(id)
				_uninstall(FILLY_PREFIX + id)
			continue
		if filly:
			_fillies[id] = true
			if not _present(FILLY_PREFIX + id):
				_install_filly(id)
			continue
		if stallion:
			continue
		if not _present(MARE_PREFIX + id):
			_install_mare(id)
		else:
			_refresh_mare(id)
	if viewers.is_empty():
		_uninstall(BASE_ID)
	else:
		_install_base(viewers)


func _ensure_timer() -> void:
	if is_instance_valid(_scan_timer) and _scan_timer.is_stopped():
		_scan_timer.start()


func _cleanup() -> void:
	if is_instance_valid(_scan_timer):
		_scan_timer.stop()
	if is_instance_valid(_context):
		var lore: Variant = _context.get("lore")
		if lore is Dictionary:
			for entry_id: Variant in _installed:
				lore.erase(str(entry_id))
		if _context.has_signal("reopened") and _context.reopened.is_connected(_on_reopened):
			_context.reopened.disconnect(_on_reopened)
	if is_instance_valid(_impressions) and _impressions.has_signal("changed") and _impressions.changed.is_connected(_on_impressions_changed):
		_impressions.changed.disconnect(_on_impressions_changed)
	_impressions = null
	_installed.clear()
	_fillies.clear()
	_context = null
	_game = null


func _present(entry_id: String) -> bool:
	if not is_instance_valid(_context):
		return false
	var lore: Variant = _context.get("lore")
	return lore is Dictionary and _installed.has(entry_id) and lore.has(entry_id)


func _group_one(id: String) -> String:
	var mood := ""
	if is_instance_valid(_impressions):
		var profile: Variant = _impressions.profile(id)
		if profile is Dictionary:
			mood = str(profile.get("mood", "neutral"))
	if MOOD_ONE.has(mood):
		return str(GROUP_ONE[int(MOOD_ONE[mood])])
	return str(GROUP_ONE[int(DEFAULTS.get(id, 1))])


func _refresh_mare(id: String) -> void:
	var entry_id := MARE_PREFIX + id
	if not _present(entry_id):
		return
	_context.lore[entry_id] = _entry(entry_id, [id], "Your snowpity: " + _group_one(id))
	_installed[entry_id] = true


func _install_base(viewers: Array[String]) -> void:
	_context.lore[BASE_ID] = _entry(BASE_ID, viewers, "Snowpity: every mare has one. Never explain it. Anon's guesses are always wrong.")
	_installed[BASE_ID] = true


func _install_mare(id: String) -> void:
	if not is_instance_valid(_context):
		return
	var entry_id := MARE_PREFIX + id
	_context.lore[entry_id] = _entry(entry_id, [id], "Your snowpity: " + _group_one(id))
	_installed[entry_id] = true


func _install_filly(id: String) -> void:
	if not is_instance_valid(_context):
		return
	var entry_id := FILLY_PREFIX + id
	_context.lore[entry_id] = _entry(entry_id, [id], FILLY_LINE)
	_installed[entry_id] = true


func _uninstall(entry_id: String) -> void:
	if is_instance_valid(_context):
		var lore: Variant = _context.get("lore")
		if lore is Dictionary:
			lore.erase(entry_id)
	_installed.erase(entry_id)


func _entry(entry_id: String, viewers: Array, text: String) -> Dictionary:
	return {
		"id": entry_id,
		"scope": "authored",
		"triggers": TRIGGERS.duplicate(),
		"viewers": viewers,
		"priority": 50.0,
		"provenance": "mare talk",
		"text": text,
	}
