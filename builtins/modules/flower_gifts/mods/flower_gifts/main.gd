extends Node
## Flower Gifts: bouquets of thirteen kinds of flower the player can buy at the Ponyville market or
## pick from wild patches (around town, by the river behind Fluttershy's cottage, at Saddle Lake, in
## the Everfree and the deserts), plus fallen apple-blossom branches under the Sweet Apple Acres
## trees. Many flowers have seasons (SEASONS_OF). Giving them needs no code here: the items are giftable, so the game's own
## gift system (world/relationships/hand_feeding.gd) handles it. Hold the flowers at a pony's mouth
## in VR, or look at her up close and click on desktop; she keeps them as a belonging.
## The items themselves are data: merge/world/food/definitions.json and merge/world/inventory/item_tags.json.

const MOD := "flower_gifts"
## Every flower: item id -> [bouquet model base name in models/, word for "Pick ...", patch model
## base name]. The held/sold item loads the bouquet's .scn copy (tools/flower_gifts/make_food_scene.gd).
## A wild patch is two models: <base>_patch.glb, the leaves and stems that always stay, with empty
## nodes named FlowerSpot_1, FlowerSpot_2 ... where the flowers grow; and <base>_pickup_patch.glb,
## one flower, copied onto every spot. Picking takes all of a patch's flowers and gives one bouquet;
## they grow back the next day. An empty patch name means the flower has no wild patches.
const FLOWERS := {
	"food:daisies": ["daisies", "daisies", "daisy"],
	"food:tulips": ["tulip", "tulips", "tulip"],
	"food:lavender": ["lavender", "lavender", "lavender"],
	"food:roses": ["roses", "roses", "rose"],
	"food:sunflowers": ["sunflower", "sunflowers", "sunflower"],
	"food:calla-lilies": ["calla_lily", "calla lilies", "calla_lily"],
	"food:marigolds": ["marigolds", "marigolds", "marigold"],
	"food:snapdragons": ["snapdragons", "snapdragons", "snapdragon"],
	"food:starflowers": ["starflower", "starflowers", "starflower"],
	"food:philotheca": ["philotheca", "philotheca", "philotheca"],
	"food:moonflowers": ["moonflowers", "moonflowers", "moonflower"],
	"food:night-blooming-cereus": ["night_blooming_cereus", "night-blooming cereus", "night_blooming_cereus"],
	"food:apple-blossom": ["apple_blossom", "apple blossom", ""],
}
## When each flower grows and is sold (the game's season names). Not listed: all year. Out of season
## a flower's patches are gone altogether and the stall has none.
const SEASONS_OF := {
	"food:sunflowers": ["spring", "summer", "autumn"],
	"food:marigolds": ["spring", "summer", "autumn"],
	"food:calla-lilies": ["spring", "summer"],
	"food:starflowers": ["spring", "summer"],
	"food:apple-blossom": ["spring", "summer"],
	"food:snapdragons": ["spring", "autumn"],
	"food:philotheca": ["winter", "spring"],
	"food:moonflowers": ["summer", "autumn"],
	"food:night-blooming-cereus": ["summer"],
}
## Flowers the stall only restocks once a week, on this weekday (the game's: day 0 is a Sunday,
## world/ai/pony_schedule.gd day_name()). Not listed: restocked every day. A flower coming into
## season is stocked at once, whatever the day.
const SUNDAY := 0
const MONDAY := 1
const RESTOCK_WEEKDAY := {
	"food:moonflowers": MONDAY,
	"food:apple-blossom": MONDAY,
	"food:night-blooming-cereus": MONDAY,
	"food:philotheca": SUNDAY,
	"food:snapdragons": SUNDAY,
}
## Flowers that only open at night (TimeOfDay.is_night(): the sun is down). By day their patches
## show leaves only and cannot be picked.
const NIGHT_ONLY := ["food:moonflowers"]
const SPOT_PREFIX := "FlowerSpot"
const SCENES := "res://mods/flower_gifts/models/%s.scn"
const MODELS := "res://mods/flower_gifts/models/%s.glb"
const FOOD_DISPLAY := preload("res://world/food/food_display.gd")
const HAND_OVER := preload("res://world/mechanics/hand_over.gd")
const FACTS := preload("res://world/mechanics/facts.gd")
const TOWN := "Zones/PonyvilleTown/"

## The market stall: a small table beside the furniture tent (the one with the potted plants).
## STALL_AT is in the tent's own frame.
const STALL_ANCHOR := "RNLScenery/Town/Market/tent_friagram_pinkish_01"
const STALL_AT := Vector3(2.6, 0.0, 7.2)
## The stall sells every flower in season, STALL_COPIES bunches of each, STALL_COLUMNS to a row.
const STALL_COPIES := 2
const STALL_COLUMNS := 6
## A restock or a new season's selection is only set out once the player is this far away, so
## nothing changes (or vanishes from a hoof) in front of them.
const STALL_SWAP_DISTANCE := 25.0
## Tabletop height at its centre, and its lean toward the customer (the price-card side, the
## table's +z), like the market's produce stalls (food_world.gd "tilt"): the back edge is raised.
const STALL_HEIGHT := 0.75
const STALL_TILT := PI / 14.0   # about 13 degrees

## Wild patches: [flower id, world position]. y is only a hint for finding the ground. Each patch
## can be picked once per day; its place in this list is its saved key, so add new ones at the end.
## Daisies grow by Fluttershy's cottage (151, -10). The town ones sit about 2 m beside Ponyville's
## lawn flowerbeds (world/props/ponyville_kit/placements.json, group "lawn").
const PATCHES := [
	["food:daisies", Vector3(157, -20, -3)],
	["food:daisies", Vector3(161, -20, -15)],
	["food:daisies", Vector3(145, -20, 3)],
	["food:daisies", Vector3(155, -20, -23)],
	["food:roses", Vector3(25.0, -12.4, -125.2)],      # rose bed (23.0, -125.2)
	["food:roses", Vector3(168.4, -11.7, -198.4)],     # rose bed (166.4, -198.4)
	["food:roses", Vector3(11.5, -13.0, -230.4)],      # rose bed (9.5, -230.4)
	["food:lavender", Vector3(87.9, -10.8, -250.0)],   # lupins (87.2/88.6, -252)
	["food:lavender", Vector3(54.9, -15.5, -119.5)],   # lupins (54.1/55.7, -117.5)
	["food:lavender", Vector3(160.2, -16.0, -105.6)],  # lupins (159.6/160.9, -103.4)
	["food:tulips", Vector3(14.0, -13.0, -211.0)],     # sunflowers (13.2/14.7, -214)
	["food:tulips", Vector3(101.0, -15.5, -121.0)],    # sunflowers (100.1/102.0, -119)
	["food:tulips", Vector3(183.0, -8.2, -245.2)],     # sunflowers (182.5/183.5, -247.2)
	# Second round, spread over the whole town: each at least ~43 m from every other patch.
	["food:daisies", Vector3(70.4, -6.0, -361.5)],     # daisies (68.4, -361.5)
	["food:daisies", Vector3(193.9, -0.6, -355.2)],    # daisies (191.9, -355.2)
	["food:daisies", Vector3(143.4, -5.5, -303.3)],    # daisies (141.4, -303.3)
	["food:daisies", Vector3(228.4, -9.9, -165.2)],    # daisies (226.4, -165.2)
	["food:roses", Vector3(22.8, -11.4, -285.0)],      # rose bed (20.8, -285.0)
	["food:roses", Vector3(0.5, -15.7, -77.3)],        # rose bed (-1.5, -77.3)
	["food:roses", Vector3(186.0, -13.6, -148.3)],     # rose bed (184.0, -148.3)
	["food:lavender", Vector3(231.3, -14.8, -95.3)],   # lupins (229.3, -95.3)
	["food:lavender", Vector3(115.7, -4.0, -364.5)],   # lupins (113.7, -364.5)
	["food:lavender", Vector3(-16.2, -10.1, -303.4)],  # lupins (-18.2, -303.4)
	["food:tulips", Vector3(64.9, -15.3, -182.7)],     # sunflowers (62.9, -182.7)
	["food:tulips", Vector3(90.0, -14.3, -73.7)],      # sunflowers (88.0, -73.7)
	["food:tulips", Vector3(190.4, -4.0, -308.3)],     # sunflowers (188.4, -308.3)
	# Third round, to 10 of each flower: each at least ~30 m from every other patch.
	["food:daisies", Vector3(-19.2, -7.0, -116.7)],    # daisies (-21.2, -116.7)
	["food:roses", Vector3(-28.0, -12.9, -251.4)],     # rose bed (-30.0, -251.4)
	["food:lavender", Vector3(137.8, -17.5, -75.8)],   # lupins (135.8, -75.8)
	["food:tulips", Vector3(74.5, -9.0, -294.9)],      # sunflowers (72.5, -294.9)
	["food:daisies", Vector3(195.2, -15.6, -94.5)],    # daisies (193.2, -94.5)
	["food:roses", Vector3(151.0, -14.4, -146.6)],     # rose bed (149.0, -146.6)
	["food:lavender", Vector3(47.0, -13.0, -234.2)],   # lupins (45.0, -234.2)
	["food:tulips", Vector3(-26.9, -4.5, -339.3)],     # sunflowers (-28.9, -339.3)
	["food:roses", Vector3(-17.0, -13.4, -195.1)],     # rose bed (-19.0, -195.1)
	["food:lavender", Vector3(217.0, -9.6, -198.2)],   # lupins (215.0, -198.2)
	["food:tulips", Vector3(83.1, -14.9, -148.3)],     # sunflowers (81.1, -148.3)
	["food:roses", Vector3(134.8, -4.5, -339.5)],      # rose bed (132.8, -339.5)
	["food:lavender", Vector3(227.4, 0.4, -352.5)],    # lupins (225.4, -352.5)
	["food:tulips", Vector3(214.7, -16.2, -70.1)],     # sunflowers (212.7, -70.1)
	# Fourth round (v0.2.0), five of each new flower. Marigolds and sunflowers sit beside town lawn
	# flowerbeds; the rest grow where they belong (v0.3.0, measured in game): moonflowers on the river
	# banks south of Fluttershy's cottage toward the woods, calla lilies and philotheca just above the
	# Saddle Lake waterline (y -20; the water fills the lake's east half), starflowers in the Everfree,
	# night-blooming cereus (its patch model is the cactus) in Appleloosa and the San Palomino Desert,
	# snapdragons around the carrot farm windmill on Ponyville's west edge.
	["food:calla-lilies", Vector3(1537.0, -19.7, -547.0)],          # Saddle Lake, west shore
	["food:marigolds", Vector3(212.1, -7.9, -230.1)],             # lupins (210.1, -230.1)
	["food:moonflowers", Vector3(256.0, -21.0, 90.0)],             # river west bank
	["food:night-blooming-cereus", Vector3(820.0, 2.5, 2700.0)], # Appleloosa outskirts
	["food:philotheca", Vector3(1559.0, -19.6, -467.0)],            # Saddle Lake, west shore
	["food:snapdragons", Vector3(-181.0, -6.3, -335.0)],           # by the carrot farm windmill (-190, -335)
	["food:starflowers", Vector3(52.0, 4.0, 560.0)],                # Everfree
	["food:sunflowers", Vector3(87.0, -6.4, -342.6)],             # daisies (85.0, -342.6)
	["food:calla-lilies", Vector3(1565.0, -19.5, -387.0)],          # Saddle Lake, west shore
	["food:marigolds", Vector3(-23.3, -13.4, -228.3)],            # grass tuft (-25.3, -228.3)
	["food:moonflowers", Vector3(292.0, -23.0, 110.0)],            # river east bank
	["food:night-blooming-cereus", Vector3(1100.0, 0.0, 2700.0)], # Appleloosa outskirts
	["food:philotheca", Vector3(1573.0, -19.4, -307.0)],            # Saddle Lake, west shore
	["food:snapdragons", Vector3(-187.7, -6.1, -326.3)],           # by the windmill
	["food:starflowers", Vector3(76.0, 2.0, 700.0)],                # Everfree
	["food:sunflowers", Vector3(-13.0, -8.0, -92.8)],             # grass tuft (-15.0, -92.8)
	["food:calla-lilies", Vector3(1565.0, -19.1, -227.0)],          # Saddle Lake, west shore
	["food:marigolds", Vector3(10.0, -11.0, -137.7)],             # sunflowers (8.0, -137.7)
	["food:moonflowers", Vector3(275.0, -26.0, 130.0)],            # river west bank
	["food:night-blooming-cereus", Vector3(1080.0, 17.0, 2980.0)], # Appleloosa outskirts
	["food:philotheca", Vector3(1563.0, -19.3, -147.0)],            # Saddle Lake, west shore
	["food:snapdragons", Vector3(-197.8, -6.4, -330.5)],           # by the windmill
	["food:starflowers", Vector3(-60.0, -2.5, 780.0)],             # Everfree
	["food:sunflowers", Vector3(105.6, -18.0, -71.3)],            # grass tuft (103.6, -71.3)
	["food:calla-lilies", Vector3(1563.0, -19.3, -67.0)],           # Saddle Lake, west shore
	["food:marigolds", Vector3(40.4, -11.4, -272.6)],             # sunflowers (38.4, -272.6)
	["food:moonflowers", Vector3(302.0, -26.0, 150.0)],            # river east bank
	["food:night-blooming-cereus", Vector3(-3700.0, 5.4, 3800.0)], # San Palomino Desert
	["food:philotheca", Vector3(1737.0, -19.3, -467.0)],            # Saddle Lake, east shore
	["food:snapdragons", Vector3(-196.4, -5.7, -341.4)],           # by the windmill
	["food:starflowers", Vector3(170.0, -5.0, 905.0)],             # Everfree
	["food:sunflowers", Vector3(204.1, 0.3, -362.6)],             # lupins (202.1, -362.6)
	["food:calla-lilies", Vector3(1727.0, -19.2, -347.0)],          # Saddle Lake, east shore
	["food:marigolds", Vector3(157.5, -16.4, -93.7)],             # grass tuft (155.5, -93.7)
	["food:moonflowers", Vector3(266.0, -30.0, 170.0)],            # river west bank
	["food:night-blooming-cereus", Vector3(-3680.0, 2.9, 3700.0)], # San Palomino Desert
	["food:philotheca", Vector3(1719.0, -19.3, -247.0)],            # Saddle Lake, east shore
	["food:snapdragons", Vector3(-185.5, -5.8, -342.8)],           # by the windmill
	["food:starflowers", Vector3(330.0, -3.5, 1060.0)],            # Everfree
	["food:sunflowers", Vector3(219.0, -0.6, -345.2)],            # grass tuft (217.0, -345.2)
	# Fifth round (v0.3.1): fifteen more starflowers in the Everfree's northern part (z 330-570), the
	# side nearest Ponyville; flat clear spots measured in game, about 40 m apart.
	["food:starflowers", Vector3(126.4, -26.4, 455.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(58.4, -28.1, 332.4)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(181.1, -25.9, 410.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(5.1, -27.3, 330.3)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(231.0, -27.8, 495.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(95.4, -28.4, 358.1)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(-64.3, -16.7, 430.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(180.0, -28.0, 480.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(300.2, -30.1, 445.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(60.0, -28.0, 420.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(217.4, -19.4, 545.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(268.9, -28.7, 395.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(330.0, -28.9, 480.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(115.4, -29.0, 400.0)],   # Everfree, near Ponyville
	["food:starflowers", Vector3(0.0, 6.8, 570.0)],   # Everfree, near Ponyville
	# Sixth round (v0.3.2): ten more night-blooming cereus cacti, five on Appleloosa's outskirts (110-300 m
	# from the town centre) and five around the San Palomino station; flat clear spots measured in game.
	["food:night-blooming-cereus", Vector3(1078.5, 0.0, 2838.8)], # Appleloosa outskirts
	["food:night-blooming-cereus", Vector3(1154.0, 0.0, 3035.5)], # Appleloosa outskirts
	["food:night-blooming-cereus", Vector3(1020.3, 0.0, 3103.7)], # Appleloosa outskirts
	["food:night-blooming-cereus", Vector3(924.7, 0.0, 3107.8)], # Appleloosa outskirts
	["food:night-blooming-cereus", Vector3(873.7, 0.0, 2903.4)], # Appleloosa outskirts
	["food:night-blooming-cereus", Vector3(-3587.2, 5.5, 3804.1)], # San Palomino Desert
	["food:night-blooming-cereus", Vector3(-3616.2, 2.2, 3866.3)], # San Palomino Desert
	["food:night-blooming-cereus", Vector3(-3665.5, 5.8, 3909.9)], # San Palomino Desert
	["food:night-blooming-cereus", Vector3(-3782.3, 6.4, 3928.4)], # San Palomino Desert
	["food:night-blooming-cereus", Vector3(-3864.7, 1.9, 3883.7)], # San Palomino Desert
]
## Leaves are cheap and show from far off; the flowers on them only closer in. Both fade out over
## the last FADE_MARGIN metres instead of popping (Godot's visibility range, no per-frame script).
const LEAVES_SHOW_DISTANCE := 50.0
const FLOWERS_SHOW_DISTANCE := 35.0
const FADE_MARGIN := 2.0

## Fallen apple-blossom branches: in season (SEASONS_OF), under about one in three Sweet Apple Acres
## trees (world/props/ponyville/farm_dressing.gd), a little out from the trunk. Picking one takes
## the whole branch and gives a bouquet; it is back the next day while the season lasts.
const BRANCH_MODEL := "apple_blossom_pickup"
const BRANCH_ID := "food:apple-blossom"
const BRANCH_SHARE := 0.35
const BRANCH_MAX := 16
const BRANCH_FROM_TRUNK := Vector2(0.9, 1.6)
const BRANCH_SHOW_DISTANCE := 40.0

const DESKTOP_REACH := 2.2
const DESKTOP_AIM := 0.4
const VR_REACH := 0.45

## The grab router (world/inventory/grab_router.gd) only asks providers whose `inventory` is the
## player's.
var inventory: Node
var _game: Node
var _stall: Node3D
## What the stall on the table was set out for (_stall_key()); a different one means a restock or a
## season change is waiting to be set out.
var _stall_built_for := ""
var _stall_empty: Dictionary = {}   # flower id -> empty slots on the table as last counted
## Everything pickable: patches by index in PATCHES, then branches by "apple:<tree id>". Each is a
## Node3D with metas "save_key", "flower_id", "point" (where a hoof reaches) and, for patches,
## "blooms" (the flower copies that hide once picked).
var _patches: Dictionary = {}
var _branches: Dictionary = {}
var _branches_built := false
var _scenes: Dictionary = {}    # model name -> PackedScene
var _season := ""
var _night := false
var _retry := 0.0


func _ready() -> void:
	add_to_group("grab_providers")
	add_to_group("interaction_hint_sources")
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_physics_process(false)
	# Switched on mid-game: the world is already loaded.
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_clear()
	_game = game
	inventory = game.get("inventory") as Node
	_retry = 0.0
	set_physics_process(true)


func _on_closed(_game_node: Node) -> void:
	_clear()
	_game = null
	inventory = null
	set_physics_process(false)


func _exit_tree() -> void:
	_clear()


func _clear() -> void:
	if is_instance_valid(_stall): _stall.queue_free()
	_stall = null
	_stall_built_for = ""
	for node: Variant in _patches.values() + _branches.values():
		if is_instance_valid(node): (node as Node).queue_free()
	_patches.clear()
	_branches.clear()
	_branches_built = false
	_season = ""
	_night = false


func _state() -> Dictionary:
	return Mods.state(MOD)


func _today() -> int:
	return int(FACTS.clock().day)


## Once a second: build what is missing (shops and ground stream in), and catch a new day, season,
## nightfall or dawn.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_retry -= delta
	if _retry > 0.0: return
	_retry = 1.0
	var season := _current_season()
	var night := _is_night()
	var changed := season != _season or night != _night
	_season = season
	_night = night
	_update_stock(_today())
	if is_instance_valid(_stall) and _stall_built_for != _stall_key() and _player_away_from(_stall): _take_down_stall()
	if not is_instance_valid(_stall): _place_stall()
	if _patches.size() < PATCHES.size(): _place_patches()
	if not _branches_built: _place_branches()
	if changed:
		for node: Variant in _pickables(): _refresh(node as Node3D)
	_new_day_check()


func _ground(x: float, z: float, near_y: float) -> Variant:
	var space := (_game as Node3D).get_world_3d().direct_space_state if _game is Node3D else get_viewport().get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, near_y + 60.0, z), Vector3(x, near_y - 60.0, z), 1)
	var hit := space.intersect_ray(query)
	return null if hit.is_empty() else (hit.position as Vector3).y


## The season name, as the game's stations find it (world/mechanics/stations/stations.gd season()):
## the town calendar's, else the weather's.
func _current_season() -> String:
	var calendar := get_tree().get_first_node_in_group("town_calendar")
	if calendar != null and calendar.has_method("season_name"): return str(calendar.call("season_name"))
	var weather := get_tree().get_first_node_in_group("weather")
	if weather != null: return str(weather.get("season"))
	return ""


func _is_night() -> bool:
	var clock := get_node_or_null("/root/TimeOfDay")
	return clock != null and clock.has_method("is_night") and bool(clock.call("is_night"))


## Whether `id` grows and sells this season. With no season known (no calendar or weather), all do.
func _in_season(id: String) -> bool:
	return _season.is_empty() or not SEASONS_OF.has(id) or _season in SEASONS_OF[id]


func _player_away_from(node: Node3D) -> bool:
	var camera := get_viewport().get_camera_3d()
	return camera == null or camera.global_position.distance_to(node.global_position) > STALL_SWAP_DISTANCE


# --- market stall ------------------------------------------------------------------------------

func _place_stall() -> void:
	var anchor := _game.get_node_or_null(TOWN + STALL_ANCHOR) as Node3D
	if anchor == null or not anchor.is_inside_tree(): return
	var at := anchor.to_global(STALL_AT)
	var ground: Variant = _ground(at.x, at.z, at.y)
	if ground == null: return   # terrain collision not streamed in yet
	var stocked := _stall_ids()
	if stocked.is_empty(): return
	var display: Node3D = FOOD_DISPLAY.new()
	display.name = "FlowerGiftsStall"
	display.display_id = "mod:flower_gifts:stall"
	display.category_label = "Flowers"
	display.item_ids = stocked
	display.copies_per_item = STALL_COPIES
	display.columns = mini(stocked.size(), STALL_COLUMNS)
	display.for_sale = true
	display.build_surface = true
	# Bunches already sold since each flower's last restock stay off the table: the display's own
	# "taken" keys ("<slot>:<id>", slots id by id, STALL_COPIES each) for the missing ones.
	var stock: Dictionary = _state().get("stock", {})
	var taken: Array = []
	for position in stocked.size():
		var id := stocked[position]
		for copy in range(int(stock.get(id, STALL_COPIES)), STALL_COPIES):
			taken.append("%d:%s" % [position * STALL_COPIES + copy, id])
	display.restore_stock({"display_id": display.display_id, "taken": taken})
	_stall_empty = _empty_slots(taken)
	display.top_level = true
	var facing := Basis(Vector3.UP, anchor.global_rotation.y) * Basis(Vector3.RIGHT, STALL_TILT)
	display.transform = Transform3D(facing, Vector3(at.x, float(ground) + STALL_HEIGHT, at.z))
	display.stock_changed.connect(_on_stall_changed)
	anchor.add_child(display)
	display.populate()   # builds the tabletop now, so the legs can find it
	_stall_legs(display)
	_stall = display
	_stall_built_for = _stall_key()


## The old table goes; the next pass sets out the new stock. What was left on it is still counted
## in the saved stock, so nothing unsold is lost.
func _take_down_stall() -> void:
	_stall.queue_free()
	_stall = null


## Four legs from the tabletop's corners straight down to the ground (the game's own shop tables
## get theirs in shop_world.gd _legs; food displays have none).
func _stall_legs(display: Node3D) -> void:
	var surface := display.get_node_or_null("FoodDisplaySurface") as StaticBody3D
	if surface == null: return
	var size: Vector3 = ((surface.get_child(0) as CollisionShape3D).shape as BoxShape3D).size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("795836")
	material.roughness = 0.9
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			# The underside corner, a little in from the edge.
			var foot: Vector3 = surface.global_transform * Vector3(x * (size.x * 0.5 - 0.06), -size.y * 0.5, z * (size.z * 0.5 - 0.06))
			var ground: Variant = _ground(foot.x, foot.z, foot.y)
			var floor_y: float = float(ground) if ground != null else foot.y - STALL_HEIGHT
			var length := foot.y - floor_y
			if length <= 0.01: continue
			var leg := MeshInstance3D.new()
			leg.name = "FlowerStallLeg"
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.05, length, 0.05)
			mesh.material = material
			leg.mesh = mesh
			leg.top_level = true
			display.add_child(leg)
			leg.global_position = Vector3(foot.x, (foot.y + floor_y) * 0.5, foot.z)


## Every flower in season whose model is in place, in FLOWERS order.
func _stall_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for id: String in FLOWERS:
		if _in_season(id) and ResourceLoader.exists(SCENES % FLOWERS[id][0]): ids.append(id)
	return ids


## What the table should show: which flowers, and when each was last restocked. Sales do not change
## it (they are already off the table); a restock or a season change does.
func _stall_key() -> String:
	return "%s|%s" % [_stall_ids(), _state().get("restocked", {})]


## Restocks the saved stock (state "stock": id -> bunches left, "restocked": id -> day): every flower
## in season gets STALL_COPIES on its restock day (every day, or its RESTOCK_WEEKDAY) and on the day it
## comes into season; a flower out of season is dropped, so it comes back fresh.
func _update_stock(today: int) -> void:
	var state := _state()
	if state.is_empty(): return   # no world save open
	state.erase("stall"); state.erase("stall_day")   # v0.2.0's rotating stall
	if not state.get("stock") is Dictionary: state["stock"] = {}
	if not state.get("restocked") is Dictionary: state["restocked"] = {}
	var stock: Dictionary = state.stock
	var restocked: Dictionary = state.restocked
	var changed := false
	for id: String in FLOWERS:
		if not _in_season(id):
			if stock.has(id) or restocked.has(id):
				stock.erase(id); restocked.erase(id); changed = true
			continue
		var weekday: int = int(RESTOCK_WEEKDAY.get(id, -1))
		var restock_day := weekday < 0 or posmod(today, 7) == weekday
		if not stock.has(id) or (restock_day and int(restocked.get(id, -1)) != today):
			stock[id] = STALL_COPIES
			restocked[id] = today
			changed = true
	if changed: Mods.save_changed()


## A bunch was bought: take it off the saved stock. Counted as the change in the display's empty
## slots, so a restock that came in while the player stood at the table is not undone.
func _on_stall_changed(snapshot: Dictionary) -> void:
	var stock: Variant = _state().get("stock")
	if not stock is Dictionary: return
	var empty := _empty_slots(snapshot.get("taken", []))
	for id: String in empty:
		var bought := int(empty[id]) - int(_stall_empty.get(id, 0))
		if bought > 0: stock[id] = maxi(0, int(stock.get(id, STALL_COPIES)) - bought)
	_stall_empty = empty
	Mods.save_changed()


## Empty slots per flower id, from display "taken" keys ("<slot>:food:<name>").
static func _empty_slots(keys: Array) -> Dictionary:
	var counts := {}
	for key: Variant in keys:
		var id := str(key).substr(str(key).find(":") + 1)
		counts[id] = int(counts.get(id, 0)) + 1
	return counts


## A new day: picked patches and branches grow again. (The stall swaps itself in _physics_process.)
func _new_day_check() -> void:
	var day := _today()
	var last: int = int(_state().get("day", -1))
	if last == day: return
	_state()["day"] = day
	for node: Variant in _patches.values() + _branches.values(): _refresh(node as Node3D)
	Mods.save_changed()


# --- wild patches ------------------------------------------------------------------------------

func _scene(model: String) -> PackedScene:
	if not _scenes.has(model):
		var path := MODELS % model
		_scenes[model] = load(path) as PackedScene if ResourceLoader.exists(path) else null
		if _scenes[model] == null: push_warning("[flower_gifts] no model at %s" % path)
	return _scenes[model]


## Builds every patch not built yet whose ground has loaded; the rest wait for the next pass.
func _place_patches() -> void:
	for index in PATCHES.size():
		if _patches.has(index): continue
		var id: String = PATCHES[index][0]
		var spot: Vector3 = PATCHES[index][1]
		var base: String = FLOWERS[id][2]
		var leaves_scene: PackedScene = _scene(base + "_patch") if not base.is_empty() else null
		var flower_scene: PackedScene = _scene(base + "_pickup_patch") if not base.is_empty() else null
		if leaves_scene == null or flower_scene == null:
			_patches[index] = null   # no model: never retried
			continue
		var ground: Variant = _ground(spot.x, spot.z, spot.y)
		if ground == null: continue   # this patch's ground is not streamed in yet
		var patch := Node3D.new()
		patch.name = "FlowerPatch%d" % index
		patch.set_meta("save_key", str(index))
		patch.set_meta("flower_id", id)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("%s:%d" % [MOD, index])
		# The leaves, turned and sized a little differently at each spot, with a flower on each spot.
		var leaves: Node3D = leaves_scene.instantiate()
		leaves.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.9, 1.1)), Vector3.ZERO)
		_near_only(leaves, LEAVES_SHOW_DISTANCE)
		var blooms: Array[Node3D] = []
		for spot_node: Node in leaves.find_children(SPOT_PREFIX + "*", "Node3D", true, false):
			var bloom: Node3D = flower_scene.instantiate()
			bloom.name = "Bloom"
			_near_only(bloom, FLOWERS_SHOW_DISTANCE)
			spot_node.add_child(bloom)
			blooms.append(bloom)
		if blooms.is_empty(): push_warning("[flower_gifts] %s_patch has no %s_ nodes" % [base, SPOT_PREFIX])
		patch.add_child(leaves)
		patch.set_meta("blooms", blooms)
		add_child(patch)
		patch.global_position = Vector3(spot.x, float(ground), spot.z)
		# A hoof reaches for the middle of the flowers: sunflowers and moonflowers grow tall, and a
		# calla lily or starflower is a whole stem standing on a spot at ground level.
		patch.set_meta("point", _middle(blooms, patch.global_position + Vector3.UP * 0.15))
		_patches[index] = patch
		_refresh(patch)


## The centre of all the meshes under `nodes`, in world space; `fallback` when there are none.
static func _middle(nodes: Array, fallback: Vector3) -> Vector3:
	var box := AABB()
	var first := true
	for node: Node in nodes:
		for mesh: Node in node.find_children("*", "MeshInstance3D", true, false):
			var part: AABB = (mesh as MeshInstance3D).global_transform * (mesh as MeshInstance3D).get_aabb()
			box = part if first else box.merge(part)
			first = false
	return fallback if first else box.get_center()


## Every mesh under `node` stops drawing beyond `distance` from the camera, fading out over the
## last FADE_MARGIN metres.
static func _near_only(node: Node, distance: float) -> void:
	if node is GeometryInstance3D:
		var mesh := node as GeometryInstance3D
		mesh.visibility_range_end = distance
		mesh.visibility_range_end_margin = FADE_MARGIN
		mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child: Node in node.get_children():
		_near_only(child, distance)


# --- apple-blossom branches ----------------------------------------------------------------------

## Once the orchard is built, lays a branch under a fixed share of its trees (the same trees every
## game, chosen by tree id; trees the player plants later get none).
func _place_branches() -> void:
	var orchard := get_tree().get_first_node_in_group("apple_orchards")
	if orchard == null: return
	var trees: Variant = orchard.get("orchard_trees")
	if not trees is Array or (trees as Array).is_empty(): return
	var scene := _scene(BRANCH_MODEL)
	_branches_built = true
	if scene == null: return
	# The chosen trees, then every n-th of them when there are more than BRANCH_MAX, so the
	# branches spread over the whole orchard rather than filling its first rows.
	var chosen: Array[Dictionary] = []
	for tree: Dictionary in trees:
		var tree_id := str(tree.get("id", ""))
		if tree_id.is_empty() or not (tree.get("position", Vector3.INF) as Vector3).is_finite(): continue
		var pick := RandomNumberGenerator.new()
		pick.seed = hash("%s:branch:%s" % [MOD, tree_id])
		if pick.randf() < BRANCH_SHARE: chosen.append(tree)
	var step := maxf(1.0, float(chosen.size()) / BRANCH_MAX)
	for n in mini(chosen.size(), BRANCH_MAX):
		var tree: Dictionary = chosen[int(n * step)]
		var tree_id := str(tree.id)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("%s:branch:%s:place" % [MOD, tree_id])
		var trunk: Vector3 = tree.position
		var angle := rng.randf() * TAU
		var out := rng.randf_range(BRANCH_FROM_TRUNK.x, BRANCH_FROM_TRUNK.y)
		var at := trunk + Vector3(cos(angle), 0.0, sin(angle)) * out
		var ground: Variant = _ground(at.x, at.z, trunk.y)
		if ground == null: continue
		var branch := Node3D.new()
		branch.name = "AppleBlossomBranch_" + tree_id.replace(":", "_")
		branch.set_meta("save_key", "apple:" + tree_id)
		branch.set_meta("flower_id", BRANCH_ID)
		var model: Node3D = scene.instantiate()
		model.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.9, 1.1)), Vector3.ZERO)
		_near_only(model, BRANCH_SHOW_DISTANCE)
		branch.add_child(model)
		add_child(branch)
		branch.global_position = Vector3(at.x, float(ground), at.z)
		branch.set_meta("point", _middle([model], branch.global_position + Vector3.UP * 0.15))
		_branches[tree_id] = branch
		_refresh(branch)


# --- picking -------------------------------------------------------------------------------------

func _picked_today(node: Node3D) -> bool:
	var picked: Variant = _state().get("picked")
	if not picked is Dictionary: return false
	return int((picked as Dictionary).get(str(node.get_meta("save_key")), -1)) == _today()


## Whether there is anything to pick here right now: in season, not picked today, and for a
## night-only flower, after dark.
func _has_flowers(node: Node3D) -> bool:
	var id := str(node.get_meta("flower_id"))
	if not _in_season(id) or _picked_today(node): return false
	return _night or not id in NIGHT_ONLY


## Out of season a patch is gone altogether; in season its leaves stay and its flowers come and go
## (picked, or a night flower by day). A branch is either there or not.
func _refresh(node: Node3D) -> void:
	if not is_instance_valid(node): return
	var showing := _has_flowers(node)
	if node.has_meta("blooms"):
		node.visible = _in_season(str(node.get_meta("flower_id")))
		for bloom: Node3D in node.get_meta("blooms"): bloom.visible = showing
	else:
		node.visible = showing


func _pickable(node: Variant) -> bool:
	return is_instance_valid(node) and (node as Node3D).is_inside_tree() and _has_flowers(node as Node3D)


func _pickables() -> Array:
	return _patches.values() + _branches.values()


func _word(node: Node3D) -> String:
	return str(FLOWERS[str(node.get_meta("flower_id"))][1])


## Picks a bunch into `side`'s hand (or the briefcase). False when there is no room.
func _pick(node: Node3D, side: String) -> bool:
	if not _pickable(node) or not is_instance_valid(inventory): return false
	var where := HAND_OVER.give_to_anon(inventory, str(node.get_meta("flower_id")), side)
	if where.is_empty(): return false
	var picked: Variant = _state().get("picked")
	if not picked is Dictionary:
		picked = {}
		_state()["picked"] = picked
	(picked as Dictionary)[str(node.get_meta("save_key"))] = _today()
	Mods.save_changed()
	_refresh(node)
	if inventory.has_method("_haptic"): inventory.call("_haptic", side)
	return true


func _available() -> bool:
	if not is_instance_valid(inventory) or _pickables().is_empty(): return false
	var body: Variant = inventory.get("player_body")
	if not is_instance_valid(body) or bool((body as Node).get("controls_locked")): return false
	if inventory.has_method("_quick_blocked") and bool(inventory.call("_quick_blocked")): return false
	return true


func _point(node: Node3D) -> Vector3:
	return node.get_meta("point", node.global_position + Vector3.UP * 0.15)


# --- desktop: look at a patch and click or press E ----------------------------------------------

func _desktop_target() -> Node3D:
	if not _available() or not bool(inventory.get("_desktop")) or bool(inventory.call("hand_busy", "desktop")): return null
	var camera: Camera3D = inventory.get("camera") as Camera3D
	if camera == null: return null
	var forward := -camera.global_basis.z
	var best: Node3D = null
	var best_off := DESKTOP_AIM
	for node: Variant in _pickables():
		if not _pickable(node): continue
		var to := _point(node as Node3D) - camera.global_position
		var along := to.dot(forward)
		if along <= 0.0 or to.length() > DESKTOP_REACH: continue
		var off := (to - forward * along).length()
		if off < best_off: best = node as Node3D; best_off = off
	return best


func interaction_hint() -> Dictionary:
	if not is_instance_valid(inventory) or not bool(inventory.get("_desktop")): return {}
	var node := _desktop_target()
	if node == null: return {}
	return {"target": node, "point": _point(node), "text": "Click / E · Pick " + _word(node), "outline": null}


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	pressed = pressed or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E)
	if not pressed: return
	var node := _desktop_target()
	if node != null and _pick(node, "desktop"): get_viewport().set_input_as_handled()


# --- VR: reach into a patch and squeeze the grip ------------------------------------------------

func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if not _available() or bool(inventory.get("_desktop")): return {}
	if not bool(sample.get("active", false)): return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var from: Vector3 = sample.get("grip_position", pose.origin)
	if not from.is_finite(): return {}
	var best := {}
	var gap := VR_REACH
	for node: Variant in _pickables():
		if not _pickable(node): continue
		var distance := from.distance_to(_point(node as Node3D))
		if distance < gap:
			gap = distance
			best = {"target": node, "point": _point(node as Node3D), "distance": distance, "text": side.capitalize() + " grip · Pick " + _word(node as Node3D)}
	return best


func grab_take(side: String, offer: Dictionary, _sample: Dictionary) -> bool:
	return _pick(offer.get("target") as Node3D, side)
