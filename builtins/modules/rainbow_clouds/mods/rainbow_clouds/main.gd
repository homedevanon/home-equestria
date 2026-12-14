extends Node
## Rainbow Dash's Rain Clouds. Now and then (any season) Rainbow Dash has hurt a wing and can't fly
## for a while, and fifteen rain clouds have settled over Ponyville, drizzling on the streets. She
## writes Anon a letter (a favour, reward "thanks", so the game never pays on its own) and waits on
## the ground by the carrot farm windmill, west of town, with her orgone cloudbuster (the user's
## models: a wooden tripod and a bucket buster that tilts on it).
##   - Anon takes the cloudbuster (it goes under his arm), carries it under a cloud and sets it down;
##   - he aims it (the mouse turns the yoke and tilts the buster; VR: the head) and fires: three
##     hits shrink a cloud and burst it, and its rain stops;
##   - when every cloud is gone Dash is told and offers him a few bits from her own purse; her AI
##     only pays ([pay_player]) if he accepts. If the favour runs out first the clouds drift off.
## While the favour is open Dash cannot fly (her identity's can_fly is switched off and restored).
## The favour's notebook words come from merge/world/mechanics/data/events.json.

const MOD := "rainbow_clouds"
const MODELS := "res://mods/rainbow_clouds/models/%s.scn"   # baked by tools/rainbow_clouds/bake.gd
const DASH := "rainbow_dash"
const FAVOUR := "event:rainbow_clouds"
const FAVOUR_WHY := "her wing is hurt and the rain clouds over Ponyville need clearing"
const FAVOUR_HOURS := 24.0
## What she offers when it is done, at most (less if her purse is lighter).
const OFFER_BITS := 10

## When she asks: any season, on a day that rolls under ASK_CHANCE, at least COOLDOWN_DAYS after
## the last time, from ASK_HOUR in the morning.
const ASK_CHANCE := 0.2         # user 2026-11-17: 20% (was 25%)
const COOLDOWN_DAYS := 6
const ASK_HOUR := 7.0

## Dash waits east of the carrot farm windmill ("windmill_01" at -190,-6.9,-335, door at -180.3,-335),
## the cloudbuster standing beside her. y is a hint (the ground decides).
const WAIT_AT := Vector3(-175.5, -6.6, -331.5)
const BUSTER_HOME := Vector3(-175.0, -6.6, -336.0)
const BUSTER_HOME_YAW := PI * 0.5      # its front (+Z) toward town, east
const TOWN := Vector3(100.0, -12.0, -200.0)

## The game's bundled Ponyville Overhaul (0.3.2, on by default) remakes the town: the carrot farm
## windmill stands EAST of town at (309.6, -199.0), its door at (307.55, -191.36) facing south-south-west
## (user 2026-11-27: Dash waited at the old spot). Same places in the door's frame as above (4.8 m out,
## 3.6 m to the side; the buster 5.3 m out), the buster facing the town hall (135.5, -175.9).
## A switched-off overhaul is not mounted at all, so its migration script tells too.
const OVERHAUL := "ponyville_overhaul"
const OVERHAUL_MARK := "res://world/towns/ponyville/overhaul_migration.gd"
const OV_WAIT_AT := Vector3(302.9, -12.0, -187.7)
const OV_BUSTER_HOME := Vector3(307.1, -12.0, -186.0)
const OV_BUSTER_HOME_YAW := -1.512
const OV_TOWN := Vector3(135.5, -12.0, -175.9)
## Cloud spots over the remade town: 25 of its garden mailboxes (each by a house on its street, within
## 170 m of the town hall), farthest-point picked. Index = save key: never reorder, only append.
const OV_SPOTS := [
	Vector2(118, -205), Vector2(250, -71), Vector2(-6, -117), Vector2(203, -326), Vector2(0, -278),
	Vector2(163, -109), Vector2(98, -293), Vector2(-32, -201), Vector2(81, -110), Vector2(196, -186),
	Vector2(171, -260), Vector2(52, -178), Vector2(70, -240), Vector2(147, -322), Vector2(20, -233),
	Vector2(53, -285), Vector2(116, -250), Vector2(37, -135), Vector2(-5, -168), Vector2(210, -276),
	Vector2(96, -170), Vector2(175, -299), Vector2(10, -200), Vector2(172, -227), Vector2(226, -305),
]

## Where clouds may hang over Ponyville (x, z): streets, junctions, the market and the squares. Each
## favour picks CLOUD_COUNT of them, spread out. Index = save key: never reorder, only append.
const SPOTS := [
	Vector2(-29, -256), Vector2(2, -232), Vector2(29, -224), Vector2(-41, -228), Vector2(-26, -188),
	Vector2(-22, -168), Vector2(22, -160), Vector2(22, -122), Vector2(-12, -110), Vector2(58, -190),
	Vector2(98, -226), Vector2(114, -204), Vector2(122, -152), Vector2(110, -125), Vector2(158, -200),
	Vector2(150, -240), Vector2(197, -212), Vector2(228, -205), Vector2(230, -130), Vector2(247, -172),
	Vector2(72, -140), Vector2(-50, -284), Vector2(76, -262), Vector2(45, -232), Vector2(270, -122),
]
const CLOUD_COUNT := 15
const CLOUD_MODELS := ["cloud_a", "cloud_b", "cloud_c"]
const CLOUD_HEIGHT := 24.0          # middle of the cloud above the street (user 2026-11-17: higher; was 14)
const CLOUD_CLEARANCE := 8.0        # ... and at least this far above any roof under it
const CLOUD_SHOW := 900.0
const CLOUD_ALPHA := 0.5            # user 2026-11-17: 50% transparent (80% was too clear)
const RAIN_SHOW := 160.0
const RAIN_SPEED := 11.0
const RAIN_COLOR := Color(0.78, 0.84, 0.95, 0.38)
## Hits to burst a cloud and its size after each (user 2026-11-17: several shots).
const HITS := 3
const SIZES := [1.0, 0.78, 0.58]

## The cloudbuster: tripod.scn (Tripod_Yoke turns, BusterMount is the tilt hinge) and buster.scn
## (its mesh "CloudBuster" sits AXLE above the buster's root, pipes along +Y, Muzzle at the tips).
const AXLE := 0.22
const TILT_MIN := deg_to_rad(-35.0)  # elevation: down to 35 deg below the horizon (user 2026-11-17: aim down)
const TILT_MAX := deg_to_rad(90.0)
const CARRY_SCALE := 0.55
## Under his right arm, in the camera's frame (desktop) or the head's flat frame (VR): pipes forward
## and a little down, the folded legs behind him.
const CARRY_DESKTOP := Vector3(0.3, -0.3, 0.22)
const CARRY_VR := Vector3(0.28, -0.72, 0.5)
const CARRY_DIP := deg_to_rad(10.0)
const PLACE_AHEAD := 1.4
const SHOT_SPEED := 45.0
const SHOT_RANGE := 80.0
const SHOT_EVERY := 0.7
const SHOT_COLOR := Color(1.0, 1.0, 1.0)     # user 2026-11-17: a white ring
const SCOPE_FOV := 22.0                    # degrees, looking down the scope (zoomed in)
const PONY_HIT_COOLDOWN := 6.0             # seconds before the same pony talks about another hit
const RING_GROWTH := 0.06                  # the ring widens by this much per metre flown
const GONE_AFTER := 40.0            # a left-behind cloudbuster goes home once Anon is this far away

const REACH := 3.4                  # desktop, from the camera to the cloudbuster
const AIM := 0.4
const VR_REACH := 0.55

const FX := preload("res://world/events/trixie_show/show_fx.gd")
const SOUNDS := preload("res://world/audio/interaction_sounds.gd")
const FACTS := preload("res://world/mechanics/facts.gd")
const ASKS := preload("res://world/mechanics/asks/asks.gd")
const LEDGER := preload("res://world/mechanics/ledger.gd")
const DEV := preload("res://world/dev_tools.gd")
const ESSENCE := preload("res://world/life/essence.gd")
const LIFE_CORE := preload("res://world/life/living_world.gd")
const LETTER_POST := preload("res://world/letters/letter_post.gd")
const LETTER_STORE := preload("res://world/letters/letter_store.gd")
const SOUND_EVENTS := {
	"cloudbuster_shot": {"streams": [preload("res://world/audio/designed/flight/takeoff.res")], "volume_db": -12.0, "distance": 40.0, "priority": 2, "concurrency": 3, "pitch_min": 1.7, "pitch_max": 2.0},
	"cloudbuster_pop": {"streams": [preload("res://world/events/trixie_show/sounds/firework_burst_01.ogg"), preload("res://world/events/trixie_show/sounds/firework_burst_03.ogg")],
		"volume_db": -14.0, "distance": 120.0, "priority": 2, "concurrency": 2, "pitch_min": 0.45, "pitch_max": 0.55},
	"cloudbuster_hit": {"streams": [preload("res://world/audio/designed/flight/wing_01.res"), preload("res://world/audio/designed/flight/wing_02.res")],
		"volume_db": -8.0, "distance": 90.0, "priority": 1, "concurrency": 3, "pitch_min": 0.5, "pitch_max": 0.7},
}

## Dash waits from the letter until the last cloud is gone (or the favour runs out); RELEASE_AFTER
## seconds later she goes back to her day.
const OWNER := "rainbow_clouds:"
const ENCOUNTER := "rainbow_clouds:%s"
const RELEASE_AFTER := 45.0
const WAIT_REASON := "Waiting by the carrot farm windmill for Anon's help with the rain clouds (her wing is hurt, she can't fly)"
const LETTER_TEXT := "Anon!\nOkay, so I kinda hurt my wing. It's NOT a big deal, but I'm grounded for a while, and there's a whole bunch of rain clouds parked over Ponyville that I'm supposed to clear. Meet me by the windmill at the carrot farm, west of town. I've got a plan!\n- Rainbow Dash"
const ENCOUNTER_KNOWS := "You hurt one of your wings (a stunt that went wrong; you play it down, it's nothing, you'll be back in the air in no time) and you can't fly for a while. Fifteen rain clouds have settled over Ponyville and drizzle on the streets, and clearing them is your job. You wrote Anon a letter asking him to meet you by the carrot farm windmill, west of town, saying you have a plan. The plan: your orgone cloudbuster, a white bucket full of copper pipes on a wooden tripod. When he comes, or asks what you need, explain it, all confident: he takes the cloudbuster (it tucks under his arm), carries it into town under a rain cloud, sets it down, aims it up at the cloud and fires. Three good blasts and a cloud bursts and stops raining. All fifteen have to go. You hate admitting you can't do it yourself. You can't fly at all right now: never offer to fly."
const WAITING_KNOWS := "Right now you wait by the windmill with the cloudbuster standing beside you, for Anon to come."
const TAGGING_KNOWS := "Anon has come, and now you walk along with him through Ponyville (on hoof, because of your wing) while he clears the clouds: cheer him on, point out clouds he missed, coach his aim like a weather pro, and get a little impatient if he dawdles. When he stops to aim, you stand back and watch."
## Dash tags along: this far behind and out of his sight she catches up at once; the offer of bits
## gives up waiting for her to be near him after PAY_GIVE_UP seconds (she says it at their next chat).
const CATCH_UP := 45.0
const PAY_GIVE_UP := 900.0

## The grab router (world/inventory/grab_router.gd) only asks providers whose `inventory` is the player's.
var inventory: Node
var _game: Node
var _root: Node3D                 # every node this mod places
var _clouds: Array = []           # per state cloud row: {"node", "mesh", "rain", "box": AABB, "base": Vector3, "settled"}
var _rig: Node3D                  # the whole cloudbuster (top level)
var _yoke: Node3D
var _tilt: Node3D                 # under BusterMount: the buster turns about its axle here
var _muzzle: Node3D
var _eyepiece: Node3D             # the scope's eye point (user 2026-11-17), on the buster's top (-Z) side
var _scoped := false              # looking down the scope (desktop)
var _cam_before := {}             # the camera as it was before scoping: transform, fov, near
var _pony_hits := {}              # pony id -> when she last had something to say about a ring
var _solid: StaticBody3D
var _yaw := 0.0                   # aim, world
var _elev := deg_to_rad(60.0)
var _aiming := false
var _body: CharacterBody3D
var _camera: Camera3D
var _was_locked := false
var _label: Label3D
var _cross: Label3D
var _shot_wait := 0.0
var _shots: Array = []            # {"node", "from", "dir", "travel", "left", "cloud"}
var _retry := 0.0
var _release_in := -1.0
var _bob := 0.0
var _vr_grip_was := false
var _vr_trigger_was := false
var _dash_flight := {}            # identity -> can_fly before we grounded her


func _ready() -> void:
	process_priority = 100     # after the player rig, so the scope view is the last word on the camera
	add_to_group("grab_providers")
	add_to_group("interaction_hint_sources")
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_physics_process(false)
	set_process(false)
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_clear()
	_game = game
	inventory = game.get("inventory") as Node
	_retry = 0.0
	set_physics_process(true)
	set_process(true)


func _on_closed(_game_node: Node) -> void:
	_clear()
	_game = null
	inventory = null
	set_physics_process(false)
	set_process(false)


func _exit_tree() -> void:
	# Switched off mid-game: Dash gets her day (and her wings) back.
	if is_instance_valid(_game) and _game.is_inside_tree(): _release_dash()
	_clear()


func _clear() -> void:
	_stop_aim()
	_restore_flight()
	if is_instance_valid(_root): _root.queue_free()
	_root = null
	_clouds = []
	_rig = null
	_yoke = null
	_tilt = null
	_muzzle = null
	_solid = null
	_shots = []


func _state() -> Dictionary:
	return Mods.state(MOD)


func _today() -> int:
	return int(FACTS.clock().day)


func _hours() -> float:
	return float(FACTS.clock().hours)


func _active() -> bool:
	return bool(_state().get("active", false))


## The day's clouds: [spot index, model index, yaw, hits] each.
func _cloud_rows() -> Array:
	var state := _state()
	if not state.get("clouds") is Array: state["clouds"] = []
	return state.clouds


## Where the cloudbuster is: {"where": "home"/"carried"/"ground"/"gone", "x", "y", "z", "yaw"}.
func _buster() -> Dictionary:
	var state := _state()
	if not state.get("buster") is Dictionary: state["buster"] = {"where": "gone"}
	return state.buster


# --- per tick -------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	# Nothing is touched while the game is still loading (twilight_library 0.1.0 crashed there).
	if _game.get_node_or_null("LoadingCover") != null: return
	if is_instance_valid(_root): _tick_shots(delta)
	if _aiming: _tick_aim(delta)
	_shot_wait = maxf(_shot_wait - delta, 0.0)
	_retry -= delta
	if _retry > 0.0: return
	_retry = 1.0
	if not is_instance_valid(_root):
		_root = Node3D.new()
		_root.name = "RainbowClouds"
		add_child(_root)
		SOUNDS.register_catalogue(_root, SOUND_EVENTS)
	_roll_day()
	_start_if_due()
	_check_favour()
	_keep_clouds()
	_keep_buster()
	_keep_dash()


func _process(delta: float) -> void:
	if not is_instance_valid(_root): return
	_bob += delta
	for row: Dictionary in _clouds:
		var node := _live(row, "node") as Node3D
		if not is_instance_valid(node) or not node.visible: continue
		var phase := float(row.get("phase", 0.0))
		node.global_position = (row.base as Vector3) + Vector3(sin(_bob * 0.21 + phase) * 0.6, sin(_bob * 0.37 + phase) * 0.25, cos(_bob * 0.17 + phase) * 0.6)
	if str(_buster().get("where", "")) == "carried": _hold_rig()
	if _scoped:
		_place_scope_camera()
		return
	if _aiming and not _camera_free_desktop(): return
	if _aiming: _place_camera_if_free()


func _terrain_y(at: Vector3) -> Variant:
	var height := WorldTerrain.instance.height_at(at) if is_instance_valid(WorldTerrain.instance) else NAN
	return height if is_finite(height) else null


# --- the day's roll and the favour --------------------------------------------------------------------

func _roll_day() -> void:
	var today := _today()
	if int(_state().get("rolled_day", -1)) == today or _hours() < ASK_HOUR: return
	_state()["rolled_day"] = today
	var since := today - int(_state().get("last_ask", -1000))
	if not _active() and since >= COOLDOWN_DAYS and _friends_with_anon(DASH) and randf() < ASK_CHANCE:
		_state()["due_day"] = today
		print("[rainbow_clouds] Rainbow Dash asks today (day %d)" % today)
	Mods.save_changed()


## Starts the favour once it is in the notebook. She may already have another favour open; then it
## waits, but only for today.
func _start_if_due() -> void:
	if not _state().has("due_day"): return
	if int(_state().due_day) != _today():
		_state().erase("due_day")
		Mods.save_changed()
		return
	if _active(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var made := _ask_dash(asks)
	if bool(made.get("ok", false)): _begin(str(made.id))


func _ask_dash(asks: Node) -> Dictionary:
	var made: Dictionary = asks.create(DASH, FAVOUR, "thanks", FAVOUR_WHY, "letter", FAVOUR_HOURS)
	if bool(made.get("ok", false)): _send_letter()
	return made


## Her note goes into the post due now: Derpy drops it in Anon's mailbox, or swoops in and hands it
## to him while he has no home (world/letters/courier/letter_courier.gd).
func _send_letter() -> void:
	var post := LETTER_POST.find(get_tree())
	if post == null:
		push_warning("[rainbow_clouds] no letter post; Rainbow Dash's letter was not sent")
		return
	var now := float(post.call("_now"))
	var id := LETTER_STORE.create(post.call("_context"), {"kind": "note", "from": DASH, "to": "player", "stationery": "plain",
		"status": "scheduled", "text": _directions(LETTER_TEXT), "written_at": now, "due_at": now,
		"gist": "her wing is hurt and she's grounded; asking him to meet her by the carrot farm windmill to help clear the rain clouds over Ponyville", "ai": "fallback"})
	if id.is_empty(): return
	var context: Variant = post.call("_context")
	if context != null and (context as Node).has_method("record"):
		(context as Node).call("record", "letter_to_anon", "You wrote Anon a letter: your wing is hurt, you're grounded, and he should meet you by the carrot farm windmill to help clear the rain clouds over Ponyville.",
			[DASH], [DASH, "player"], "note:" + id)
	var courier: Variant = post.call("_courier")
	if courier != null: (courier as Node).call("schedule_drop", id, now)
	print("[rainbow_clouds] Rainbow Dash sent Anon a letter (%s)" % id)


func _begin(ask_id: String) -> void:
	var state := _state()
	state.erase("due_day")
	state["active"] = true
	state["ask_id"] = ask_id
	state["last_ask"] = _today()
	state["clouds"] = _pick_clouds()
	state["tagging"] = false
	state.erase("pay_note")
	state.erase("pay_wait")
	# The cloudbuster waits by Dash (unless Anon still has it from last time).
	if str(_buster().get("where", "gone")) in ["gone", "home"]: state["buster"] = {"where": "home"}
	Mods.save_changed()
	_drop_clouds()
	print("[rainbow_clouds] %d rain clouds over Ponyville; favour %s" % [_cloud_rows().size(), ask_id])


## CLOUD_COUNT spots, each as far as can be from the ones already chosen (the first at random).
func _pick_clouds() -> Array:
	var free: Array = range(_spots().size())
	free.shuffle()
	var chosen: Array = [free.pop_back()]
	while chosen.size() < mini(CLOUD_COUNT, _spots().size()):
		var best := -1
		var best_gap := -1.0
		for index: int in free:
			var gap := INF
			for other: int in chosen: gap = minf(gap, (_spots()[index] as Vector2).distance_to(_spots()[other]))
			gap *= randf_range(0.8, 1.2)     # not always the same pattern
			if gap > best_gap:
				best = index
				best_gap = gap
		free.erase(best)
		chosen.append(best)
	var rows: Array = []
	for index: int in chosen: rows.append([index, randi() % CLOUD_MODELS.size(), randf() * TAU, 0])
	return rows


## The favour gone from the notebook without Anon finishing (expired, cancelled): the clouds that
## are left drift off.
func _check_favour() -> void:
	if not _active(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var id := str(_state().get("ask_id", ""))
	for row: Dictionary in asks.open_rows():
		if str(row.id) == id: return
	_end()
	for index in _clouds.size(): _vanish(index, false)
	_put_buster_away()
	print("[rainbow_clouds] the favour closed without Anon finishing; the clouds drift off")


func _end() -> void:
	var state := _state()
	state["active"] = false
	state.erase("ask_id")
	state["clouds"] = []
	Mods.save_changed()


func _cleared() -> int:
	var count := 0
	for row: Array in _cloud_rows():
		if int(row[3]) >= HITS: count += 1
	return count


## Every cloud is gone: the favour is done (for her thanks, no automatic payment) and Dash hears it
## and offers to pay him.
func _done() -> void:
	var asks := ASKS.of(get_tree())
	var id := str(_state().get("ask_id", ""))
	_end()
	_release_in = RELEASE_AFTER
	if asks != null and not id.is_empty():
		var closed: Dictionary = asks._close(id, "done")
		if not closed.is_empty(): closed["outcome"] = "Anon cleared all fifteen rain clouds over Ponyville with the cloudbuster."
		var impressions: Variant = asks.context.get("impressions") if is_instance_valid(asks.context) else null
		if is_instance_valid(impressions): impressions.commit(DASH, {"friendship": 2}, "ask:" + id)
		if is_instance_valid(asks.facts):
			asks.facts.add("ask_done", {"actor": "player", "target": DASH, "ref": id},
				"Anon cleared the rain clouds over Ponyville for Rainbow Dash while her wing heals.", [DASH, "player"])
	_offer_pay(asks)
	_put_buster_away()
	print("[rainbow_clouds] Anon cleared every cloud")


func _offer_pay(asks: Node) -> void:
	var director: Variant = _game.get("director")
	if not is_instance_valid(director) or not (director as Node).has_method("told_paid"): return
	var purse := LEDGER.purse(asks.context, DASH) if asks != null and is_instance_valid(asks.context) else OFFER_BITS
	var offer := mini(OFFER_BITS, purse)
	var note := "Anon just blasted the last of the fifteen rain clouds over Ponyville with your cloudbuster, the favour you asked him while your wing heals. The sky is clear."
	if offer > 0:
		note += (" Thank him (in your own cool way, it was awesome) and offer him %d bits for the help. Only hand them over with [pay_player: %d]" +
			" if he accepts; if he turns the money down, respect that and do not pay him.") % [offer, offer]
	else:
		note += " Thank him; your purse is empty, so you cannot pay him today."
	# Said once she is near him (_deliver_pay): told from afar, the director only keeps it for later.
	_state()["pay_note"] = note
	_state()["pay_wait"] = 0.0
	Mods.save_changed()


# --- the clouds -----------------------------------------------------------------------------------

## Builds today's clouds (once the terrain under each answers) and settles their height over the
## roofs once Anon comes near enough for the town's buildings to be there.
func _keep_clouds() -> void:
	var rows := _cloud_rows()
	if rows.is_empty():
		return
	if _clouds.size() != rows.size(): _drop_clouds()
	var eye := _eye()
	for index in rows.size():
		var row: Array = rows[index]
		if int(row[3]) >= HITS: continue
		var cloud: Dictionary = _clouds[index]
		if not is_instance_valid(cloud.get("node")):
			if not _build_cloud(index): continue
			cloud = _clouds[index]
		if not bool(cloud.get("settled", false)) and eye.is_finite() and Vector2(eye.x - (cloud.base as Vector3).x, eye.z - (cloud.base as Vector3).z).length() < 180.0:
			_settle(index)
		_update_rain(index)


## Throws away every cloud node (they are rebuilt from the state).
func _drop_clouds() -> void:
	for cloud: Dictionary in _clouds:
		for key: String in ["node", "rain"]:
			if is_instance_valid(cloud.get(key)): (cloud[key] as Node).queue_free()
	_clouds = []
	for i in _cloud_rows().size(): _clouds.append({})


func _build_cloud(index: int) -> bool:
	var row: Array = _cloud_rows()[index]
	var spot: Vector2 = _spots()[int(row[0]) % _spots().size()]
	var ground: Variant = _terrain_y(Vector3(spot.x, 0.0, spot.y))
	if ground == null: return false
	var scene := load(MODELS % CLOUD_MODELS[int(row[1]) % CLOUD_MODELS.size()]) as PackedScene
	if scene == null: return false
	var node := Node3D.new()
	node.name = "RainCloud_%d" % index
	_root.add_child(node)
	var model: Node3D = scene.instantiate()
	node.add_child(model)
	var mesh := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	_far_fade(model, CLOUD_SHOW)
	var look := _see_through(mesh)
	var base := Vector3(spot.x, float(ground) + CLOUD_HEIGHT, spot.y)
	var size: float = SIZES[clampi(int(row[3]), 0, SIZES.size() - 1)]
	node.global_transform = Transform3D(Basis(Vector3.UP, float(row[2])).scaled(Vector3.ONE * size), base)
	var box := mesh.get_aabb()
	var rain := _make_rain(box)
	node.add_child(rain)
	_clouds[index] = {"node": node, "mesh": mesh, "look": look, "rain": rain, "box": box, "base": base, "settled": false, "phase": float(index) * 1.7, "ground": float(ground)}
	return true


## The cloud's own see-through copy of its material (CLOUD_ALPHA). The depth pre-pass draws only
## the nearest surface, so the overlapping puffs inside read as one soft cloud, not as seams.
func _see_through(mesh: MeshInstance3D) -> StandardMaterial3D:
	var source := mesh.get_active_material(0) as StandardMaterial3D
	var look := (source.duplicate() if source != null else StandardMaterial3D.new()) as StandardMaterial3D
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	var colour := look.albedo_color
	colour.a = CLOUD_ALPHA
	look.albedo_color = colour
	mesh.material_override = look
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return look


## Fades a cloud's material from its alpha to nothing over `seconds`.
static func _fade_look(tween: Tween, look: Variant, seconds: float) -> void:
	if not look is StandardMaterial3D: return
	var mat := look as StandardMaterial3D
	var clear := mat.albedo_color
	clear.a = 0.0
	tween.parallel().tween_property(mat, "albedo_color", clear, seconds)


## The cloud rises until it clears every roof under it by CLOUD_CLEARANCE.
func _settle(index: int) -> void:
	var cloud: Dictionary = _clouds[index]
	cloud["settled"] = true
	var node: Node3D = cloud.node
	var box: AABB = cloud.box
	var space := node.get_world_3d().direct_space_state
	var base: Vector3 = cloud.base
	var top := float(cloud.ground)
	var half := box.size * 0.4
	for corner: Vector3 in [Vector3.ZERO, Vector3(half.x, 0, half.z), Vector3(-half.x, 0, half.z), Vector3(half.x, 0, -half.z), Vector3(-half.x, 0, -half.z)]:
		var at := base + node.global_basis * corner
		var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, float(cloud.ground) + 80.0, at.z), Vector3(at.x, float(cloud.ground) - 2.0, at.z))
		var hit := space.intersect_ray(query)
		if not hit.is_empty(): top = maxf(top, (hit.position as Vector3).y)
	var low := top + CLOUD_CLEARANCE - box.position.y * node.global_basis.get_scale().y
	base.y = clampf(maxf(base.y, low), float(cloud.ground) + CLOUD_HEIGHT, float(cloud.ground) + 45.0)
	cloud["base"] = base
	_fit_rain(index)


func _make_rain(box: AABB) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Rain"
	p.amount = maxi(60, int(500 * FX.scale()))
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_range_end = RAIN_SHOW
	p.visibility_range_end_margin = 10.0
	p.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(box.size.x * 0.36, 0.1, box.size.z * 0.36)
	m.direction = Vector3.DOWN
	m.spread = 3.0
	m.initial_velocity_min = RAIN_SPEED * 0.9
	m.initial_velocity_max = RAIN_SPEED * 1.1
	m.gravity = Vector3.ZERO
	m.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	p.process_material = m
	var streak := QuadMesh.new()
	streak.size = Vector2(0.014, 0.6)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = RAIN_COLOR
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	streak.material = mat
	p.draw_pass_1 = streak
	p.position = Vector3(box.get_center().x, box.position.y + 0.3, box.get_center().z)
	p.lifetime = CLOUD_HEIGHT / RAIN_SPEED
	p.visibility_aabb = AABB(Vector3(-box.size.x, -40.0, -box.size.z), Vector3(box.size.x * 2.0, 42.0, box.size.z * 2.0))
	return p


## Rain lives just long enough to reach the street under the cloud.
func _fit_rain(index: int) -> void:
	var cloud: Dictionary = _clouds[index]
	var rain := _live(cloud, "rain") as GPUParticles3D
	if not is_instance_valid(rain): return
	var fall := maxf((cloud.base as Vector3).y - float(cloud.ground) - 1.0, 2.0)
	rain.lifetime = fall / RAIN_SPEED
	rain.visibility_aabb = AABB(Vector3(-15, -fall - 4.0, -15), Vector3(30, fall + 6.0, 30))


## Drops take the sky's light (the game's rain does the same, so they don't glow at night).
func _update_rain(index: int) -> void:
	var rain := _live(_clouds[index], "rain") as GPUParticles3D
	if not is_instance_valid(rain): return
	var level := 1.0
	var weather := get_tree().get_first_node_in_group("weather")
	if weather != null and weather.has_method("_sky_light"): level = float(weather.call("_sky_light"))
	var mat := (rain.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	var want := Color(RAIN_COLOR.r * level, RAIN_COLOR.g * level, RAIN_COLOR.b * level, RAIN_COLOR.a)
	if mat.albedo_color != want: mat.albedo_color = want


## Where a ray from `from` along `dir` (unit) first meets cloud `index`'s body (an ellipsoid inside
## its mesh box), as a distance, or INF.
func _ray_cloud(index: int, from: Vector3, dir: Vector3) -> float:
	var cloud: Dictionary = _clouds[index]
	var node := _live(cloud, "node") as Node3D
	if not is_instance_valid(node) or not node.visible or bool(cloud.get("gone", false)): return INF
	var box: AABB = cloud.box
	var half := box.size * 0.42
	var inv := node.global_transform.affine_inverse()
	var o := (inv * from - box.get_center()) / half
	var d := (inv.basis * dir) / half
	var a := d.dot(d)
	var b := 2.0 * o.dot(d)
	var c := o.dot(o) - 1.0
	var disc := b * b - 4.0 * a * c
	if disc < 0.0 or a <= 0.0: return INF
	var t := (-b - sqrt(disc)) / (2.0 * a)
	if t < 0.0: t = (-b + sqrt(disc)) / (2.0 * a)
	return t if t >= 0.0 else INF


## The first cloud along the ray: [index, distance] or [-1, INF].
func _first_cloud(from: Vector3, dir: Vector3) -> Array:
	var best := -1
	var best_t := INF
	var rows := _cloud_rows()
	for index in mini(_clouds.size(), rows.size()):
		if int(rows[index][3]) >= HITS: continue
		var t := _ray_cloud(index, from, dir)
		if t < best_t:
			best = index
			best_t = t
	return [best, best_t]


## A blast lands on cloud `index`: it shrinks, and the last blast bursts it.
func _hit(index: int, at: Vector3) -> void:
	var rows := _cloud_rows()
	if index >= rows.size() or int(rows[index][3]) >= HITS: return
	rows[index][3] = int(rows[index][3]) + 1
	Mods.save_changed()
	var hits := int(rows[index][3])
	FX.puff(_root, at, Color(0.55, 0.57, 0.62), 2.2)
	SOUNDS.play_at(_root, "cloudbuster_hit", at)
	if hits >= HITS:
		_vanish(index, true)
		print("[rainbow_clouds] cloud %d burst (%d/%d)" % [index, _cleared(), rows.size()])
		if _active() and _cleared() >= rows.size(): _done()
		return
	var node := _live(_clouds[index], "node") as Node3D if index < _clouds.size() else null
	if is_instance_valid(node):
		var size: float = SIZES[mini(hits, SIZES.size() - 1)]
		var tween := node.create_tween()
		tween.tween_method(func(s: float) -> void: _scale_cloud(node, s), node.global_basis.get_scale().x, size, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var rain := _live(_clouds[index], "rain") as GPUParticles3D
		if is_instance_valid(rain): rain.amount_ratio = size
	print("[rainbow_clouds] cloud %d hit (%d/%d)" % [index, hits, HITS])


static func _scale_cloud(node: Node3D, size: float) -> void:
	if not is_instance_valid(node): return
	var yaw := atan2(node.global_basis.z.x, node.global_basis.z.z)
	node.global_basis = Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size)


## The cloud bursts (or, `burst` false, drifts off and fades) and its rain stops.
func _vanish(index: int, burst: bool) -> void:
	if index >= _clouds.size(): return
	var cloud: Dictionary = _clouds[index]
	cloud["gone"] = true
	var node := _live(cloud, "node") as Node3D
	var rain := _live(cloud, "rain") as GPUParticles3D
	if is_instance_valid(rain): rain.emitting = false
	if not is_instance_valid(node): return
	var from := node.global_basis.get_scale().x
	var tween := node.create_tween()
	if burst:
		var box: AABB = cloud.box
		for i in 6:
			var local := box.get_center() + Vector3(randf_range(-0.35, 0.35) * box.size.x, randf_range(-0.2, 0.3) * box.size.y, randf_range(-0.35, 0.35) * box.size.z)
			FX.puff(_root, node.global_transform * local, Color(0.75, 0.77, 0.82), 3.0)
		SOUNDS.play_at(_root, "cloudbuster_pop", node.global_position)
		tween.tween_method(func(s: float) -> void: _scale_cloud(node, s), from, from * 1.15, 0.12)
		tween.tween_method(func(s: float) -> void: _scale_cloud(node, s), from * 1.15, 0.02, 0.35).set_ease(Tween.EASE_IN)
		_fade_look(tween, cloud.get("look"), 0.35)
	else:
		tween.tween_method(func(s: float) -> void: _scale_cloud(node, s), from, 0.02, 6.0)
		_fade_look(tween, cloud.get("look"), 6.0)
	tween.tween_callback(node.queue_free)


# --- the cloudbuster ------------------------------------------------------------------------------

## Builds the cloudbuster where the state says, shows or hides it, and sends a left-behind one home.
func _keep_buster() -> void:
	var b := _buster()
	var where := str(b.get("where", "gone"))
	# The favour is over and Anon walked away from it: it goes back to Dash's (out of the world).
	if not _active() and where in ["home", "ground"]:
		var eye := _eye()
		var at := _rig.global_position if is_instance_valid(_rig) else Vector3.INF
		var far := not eye.is_finite() or not at.is_finite() or eye.distance_to(at) > GONE_AFTER
		if where == "home" or (far and not _aiming):
			_stop_aim()
			_state()["buster"] = {"where": "gone"}
			Mods.save_changed()
			where = "gone"
	if where == "gone":
		if is_instance_valid(_rig): _rig.queue_free()
		_rig = null
		if is_instance_valid(_solid): _solid.queue_free()
		_solid = null
		return
	if not is_instance_valid(_rig) and not _build_rig(): return
	match where:
		"home":
			var home := _buster_home()
			var y: Variant = _terrain_y(home)
			if y == null: return
			_stand_rig(Vector3(home.x, _ground_at(Vector3(home.x, float(y), home.z)).y, home.z), OV_BUSTER_HOME_YAW if _overhaul() else BUSTER_HOME_YAW)
		"ground":
			_stand_rig(Vector3(float(b.get("x", 0.0)), float(b.get("y", 0.0)), float(b.get("z", 0.0))), float(b.get("yaw", 0.0)))
		"carried":
			_carry_rig()


func _build_rig() -> bool:
	var tripod_scene := load(MODELS % "tripod") as PackedScene
	var buster_scene := load(MODELS % "buster") as PackedScene
	if tripod_scene == null or buster_scene == null:
		push_warning("[rainbow_clouds] missing cloudbuster models")
		return false
	_rig = Node3D.new()
	_rig.name = "Cloudbuster"
	_rig.top_level = true
	_root.add_child(_rig)
	var tripod: Node3D = tripod_scene.instantiate()
	_rig.add_child(tripod)
	_yoke = tripod.find_child("Tripod_Yoke", true, false) as Node3D
	var mount := tripod.find_child("BusterMount", true, false) as Node3D
	if _yoke == null or mount == null:
		push_warning("[rainbow_clouds] tripod.scn has no Tripod_Yoke / BusterMount")
		return false
	_tilt = Node3D.new()
	_tilt.name = "Tilt"
	mount.add_child(_tilt)
	var buster: Node3D = buster_scene.instantiate()
	_tilt.add_child(buster)
	buster.position = Vector3(0.0, -AXLE, 0.0)
	_muzzle = buster.find_child("Muzzle", true, false) as Node3D
	_eyepiece = buster.find_child("Eyepiece", true, false) as Node3D
	_far_fade(_rig, 250.0)
	_set_aim_pose(0.0, TILT_MAX)
	return true


## The yoke turns to `yaw` (world) and the buster tilts to `elev` above the horizon.
func _set_aim_pose(yaw: float, elev: float) -> void:
	if not is_instance_valid(_yoke) or not is_instance_valid(_tilt): return
	var rig_yaw := atan2(_rig.global_basis.z.x, _rig.global_basis.z.z)
	_yoke.rotation = Vector3(0.0, yaw - rig_yaw, 0.0)
	_tilt.rotation = Vector3(PI * 0.5 - clampf(elev, TILT_MIN, TILT_MAX), 0.0, 0.0)


func _stand_rig(at: Vector3, yaw: float) -> void:
	_rig.visible = true
	var want := Transform3D(Basis(Vector3.UP, yaw), at)
	if not _rig.global_transform.is_equal_approx(want) and not _aiming:
		_rig.global_transform = want
		_set_aim_pose(yaw, TILT_MAX)
	_set_shadows(true)
	if not is_instance_valid(_solid):
		_solid = StaticBody3D.new()
		_solid.name = "CloudbusterSolid"
		_solid.collision_mask = 0
		var shape := CollisionShape3D.new()
		var cylinder := CylinderShape3D.new()
		cylinder.radius = 0.32
		cylinder.height = 1.9
		shape.shape = cylinder
		shape.position = Vector3(0.0, 0.95, 0.0)
		_solid.add_child(shape)
		_root.add_child(_solid)
	_solid.global_position = at


func _carry_rig() -> void:
	if is_instance_valid(_solid): _solid.queue_free()
	_solid = null
	_set_shadows(false)
	_hold_rig()


## Under his arm: pipes forward and a little down, folded legs behind.
func _hold_rig() -> void:
	if not is_instance_valid(_rig) or not is_instance_valid(inventory): return
	var camera := inventory.get("camera") as Camera3D
	if camera == null: return
	if is_instance_valid(_yoke): _yoke.rotation = Vector3.ZERO
	if is_instance_valid(_tilt): _tilt.rotation = Vector3.ZERO
	var lay := Basis(Vector3.RIGHT, -PI * 0.5 - CARRY_DIP)     # +Y (the pipes) forward (-Z), dipped
	var frame: Transform3D
	var offset := CARRY_DESKTOP
	if bool(inventory.get("_desktop")):
		frame = camera.global_transform.orthonormalized()
	else:
		var forward := -camera.global_basis.z
		var yaw := atan2(-forward.x, -forward.z)
		frame = Transform3D(Basis(Vector3.UP, yaw), camera.global_position)
		offset = CARRY_VR
	_rig.global_transform = frame * Transform3D(lay.scaled(Vector3.ONE * CARRY_SCALE), offset)
	_rig.visible = true


func _set_shadows(on: bool) -> void:
	if not is_instance_valid(_rig): return
	for node: Node in _rig.find_children("*", "GeometryInstance3D", true, false):
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The top of what is really under `at` (collision first, the terrain if nothing answers).
func _ground_at(at: Vector3) -> Vector3:
	if not is_instance_valid(_root) or not _root.is_inside_tree(): return at
	var space := _root.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3.0, at - Vector3.UP * 6.0)
	var skip: Array[RID] = []
	if is_instance_valid(_solid): skip.append(_solid.get_rid())
	var body := inventory.get("player_body") as CollisionObject3D if is_instance_valid(inventory) else null
	if body != null: skip.append(body.get_rid())
	query.exclude = skip
	var hit := space.intersect_ray(query)
	if not hit.is_empty(): return hit.position
	var y: Variant = _terrain_y(at)
	return Vector3(at.x, float(y), at.z) if y != null else at


## Anon takes it under his arm.
func _take() -> bool:
	if not is_instance_valid(_rig) or str(_buster().get("where", "")) not in ["home", "ground"]: return false
	_stop_aim()
	_state()["buster"] = {"where": "carried"}
	Mods.save_changed()
	_start_tagging()
	SOUNDS.play_at(_root, "impact", _rig.global_position)
	_carry_rig()
	print("[rainbow_clouds] Anon picks up the cloudbuster")
	return true


## Where it would stand if set down now: on the ground PLACE_AHEAD in front of him, or INF when
## there is no fair spot (a wall in the way, a drop, a steep slope).
func _place_spot() -> Vector3:
	var body := inventory.get("player_body") as Node3D if is_instance_valid(inventory) else null
	var camera := inventory.get("camera") as Camera3D if is_instance_valid(inventory) else null
	if body == null or camera == null: return Vector3.INF
	var forward := -camera.global_basis.z
	forward.y = 0.0
	if forward.length() < 0.05: return Vector3.INF
	forward = forward.normalized()
	var feet := body.global_position
	var at := feet + forward * PLACE_AHEAD
	var space := _root.get_world_3d().direct_space_state
	# Nothing between his chest and the spot.
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 1.0, at + Vector3.UP * 1.0)
	var skip: Array[RID] = []
	if body is CollisionObject3D: skip.append((body as CollisionObject3D).get_rid())
	query.exclude = skip
	if not space.intersect_ray(query).is_empty(): return Vector3.INF
	var ground := _ground_at(at + Vector3.UP * 0.5)
	if absf(ground.y - feet.y) > 1.0: return Vector3.INF
	return ground


func _set_down() -> bool:
	if str(_buster().get("where", "")) != "carried": return false
	var spot := _place_spot()
	if not spot.is_finite(): return false
	var camera := inventory.get("camera") as Camera3D
	var forward := -camera.global_basis.z
	var yaw := atan2(forward.x, forward.z)
	_state()["buster"] = {"where": "ground", "x": spot.x, "y": spot.y, "z": spot.z, "yaw": yaw}
	Mods.save_changed()
	_stand_rig(spot, yaw)
	_set_aim_pose(yaw, TILT_MAX)
	SOUNDS.play_at(_root, "impact", spot)
	print("[rainbow_clouds] Anon sets the cloudbuster down at %s" % spot)
	return true


func _standing() -> bool:
	return is_instance_valid(_rig) and str(_buster().get("where", "")) in ["home", "ground"]


func _bucket_point() -> Vector3:
	return _rig.global_transform * Vector3(0.0, 1.95, 0.0) if is_instance_valid(_rig) else Vector3.INF


func _legs_point() -> Vector3:
	return _rig.global_transform * Vector3(0.0, 1.1, 0.0) if is_instance_valid(_rig) else Vector3.INF


# --- aiming and firing ----------------------------------------------------------------------------

func _start_aim() -> bool:
	if not _standing() or _aiming or not _available(): return false
	_body = inventory.get("player_body") as CharacterBody3D
	_camera = inventory.get("camera") as Camera3D
	if _body == null or _camera == null: return false
	_was_locked = bool(_body.get("controls_locked"))
	_body.set("controls_locked", true)
	_body.velocity = Vector3.ZERO
	var forward := -_camera.global_basis.z
	_yaw = atan2(forward.x, forward.z)
	_elev = clampf(asin(clampf(forward.y, -1.0, 1.0)), deg_to_rad(-75.0), deg_to_rad(88.0))
	_aiming = true
	_make_aim_helpers()
	print("[rainbow_clouds] Anon aims the cloudbuster")
	return true


func _stop_aim() -> void:
	if not _aiming: return
	_unscope()
	_aiming = false
	if is_instance_valid(_body): _body.set("controls_locked", _was_locked)
	for node: Node in [_label, _cross]:
		if is_instance_valid(node): node.queue_free()
	_label = null
	_cross = null


## Each tick while aiming: the buster points where his view points, at what his view meets.
func _tick_aim(delta: float) -> void:
	if not is_instance_valid(_body) or not is_instance_valid(_camera) or not _standing():
		_stop_aim()
		return
	_vr_aim(delta)
	if _scoped:
		# Through the scope the mouse turns the buster itself; the view rides along at the eyepiece.
		_set_aim_pose(_yaw, _elev)
		var ray := _muzzle_ray()
		_update_label(int(_first_cloud(ray[0], ray[1])[0]))
		return
	var eye := _camera.global_position
	var look := -_camera.global_basis.z
	var aim := _first_cloud(eye, look)
	var target := eye + look * (float(aim[1]) if int(aim[0]) >= 0 else 60.0)
	var pivot := _yoke.global_position + Vector3.UP * 0.33
	var dir := (target - pivot).normalized()
	_set_aim_pose(atan2(dir.x, dir.z), asin(clampf(dir.y, -1.0, 1.0)))
	_update_label(int(aim[0]))


func _muzzle_ray() -> Array:
	if not is_instance_valid(_muzzle): return [Vector3.INF, Vector3.UP]
	return [_muzzle.global_position, _muzzle.global_basis.y.normalized()]


## Fires one blast (public for the playtest bridge). True when it fired.
func fire() -> bool:
	if not _aiming or _shot_wait > 0.0: return false
	_shot_wait = SHOT_EVERY
	var ray := _muzzle_ray()
	var from: Vector3 = ray[0]
	var dir: Vector3 = ray[1]
	if not from.is_finite(): return false
	var aim := _first_cloud(from, dir)
	var travel := minf(float(aim[1]), SHOT_RANGE)
	var cloud := int(aim[0]) if float(aim[1]) <= SHOT_RANGE else -1
	# Whatever is really in the way first (a pony, a wall, the ground) stops the ring there.
	var pony: Node = null
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * travel)
	var skip: Array[RID] = []
	if is_instance_valid(_solid): skip.append(_solid.get_rid())
	if is_instance_valid(_body): skip.append(_body.get_rid())
	query.exclude = skip
	var blocked := _root.get_world_3d().direct_space_state.intersect_ray(query)
	if not blocked.is_empty():
		travel = from.distance_to(blocked.position)
		cloud = -1
		pony = _reactor(blocked.collider)
	# A white ring (user 2026-11-17), flat side toward where it flies, widening as it goes.
	var orb := MeshInstance3D.new()
	orb.name = "CloudbusterShot"
	var ring := TorusMesh.new()
	ring.inner_radius = 0.26
	ring.outer_radius = 0.36
	ring.rings = 32
	ring.ring_segments = 8
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = SHOT_COLOR
	ring.material = mat
	orb.mesh = ring
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	orb.top_level = true
	_root.add_child(orb)
	# The torus lies in its XZ plane: its Y axis goes along the flight.
	var side := dir.cross(Vector3.FORWARD if absf(dir.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var ring_basis := Basis(side, dir, side.cross(dir))
	orb.global_transform = Transform3D(ring_basis, from)
	_shots.append({"node": orb, "from": from, "dir": dir, "travel": travel, "gone": 0.0, "basis": ring_basis,
		"cloud": cloud, "pony": pony})
	FX.sparks(_root, from, 0.25, SHOT_COLOR)
	SOUNDS.play_at(_root, "cloudbuster_shot", from)
	# A little kick.
	if is_instance_valid(_tilt):
		var kick := _tilt.create_tween()
		kick.tween_property(_tilt, "position", Vector3(0.0, -0.05, 0.0), 0.05)
		kick.tween_property(_tilt, "position", Vector3.ZERO, 0.2)
	return true


func _tick_shots(delta: float) -> void:
	for i in range(_shots.size() - 1, -1, -1):
		var shot: Dictionary = _shots[i]
		var orb := _live(shot, "node") as Node3D
		shot.gone = float(shot.gone) + SHOT_SPEED * delta
		if float(shot.gone) >= float(shot.travel):
			var at: Vector3 = (shot.from as Vector3) + (shot.dir as Vector3) * float(shot.travel)
			if int(shot.cloud) >= 0: _hit(int(shot.cloud), at)
			elif _live(shot, "pony") != null: _hit_pony(_live(shot, "pony"), at)
			else: FX.puff(_root, at, SHOT_COLOR, 0.6)
			if is_instance_valid(orb): orb.queue_free()
			_shots.remove_at(i)
			continue
		if is_instance_valid(orb):
			var grow := 1.0 + float(shot.gone) * RING_GROWTH
			orb.global_transform = Transform3D((shot.basis as Basis) * Basis.from_scale(Vector3(grow, 1.0, grow)), (shot.from as Vector3) + (shot.dir as Vector3) * float(shot.gone))


## The pony (or dragon) a collider belongs to: the first ancestor with physical_reaction (as a
## snowball finds who it hit, world/seasons/snow_play/snowball.gd).
static func _reactor(collider: Variant) -> Node:
	var at: Node = collider as Node if collider is Node else null
	while at != null and not at.has_signal("physical_reaction"): at = at.get_parent()
	return at


## A ring hits a pony (user 2026-11-17: "make the ponies react to me shooting them"): a puff, her
## booped face, and (at most every PONY_HIT_COOLDOWN seconds each) a few words of her own about it.
func _hit_pony(pony: Node, at: Vector3) -> void:
	FX.puff(_root, at, SHOT_COLOR, 1.2)
	SOUNDS.play_at(_root, "cloudbuster_hit", at)
	var looks: Variant = pony.get("expressions")
	if looks is Object and is_instance_valid(looks) and (looks as Object).has_method("boop"): (looks as Object).call("boop")
	var identity: Variant = pony.get("identity")
	var id := str(identity.get("id")) if identity is Object and is_instance_valid(identity) else ""
	if id.is_empty(): return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_pony_hits.get(id, -100.0)) < PONY_HIT_COOLDOWN: return
	_pony_hits[id] = now
	print("[rainbow_clouds] Anon zapped %s with the cloudbuster" % id)
	var director: Variant = _game.get("director")
	if not is_instance_valid(director) or not (director as Node).has_method("_on_physical_reaction"): return
	var whose := "your own cloudbuster" if id == DASH else "Rainbow Dash's orgone cloudbuster (a bucket of copper pipes on a tripod, meant for busting rain clouds)"
	var event := ("Anon just shot you with %s: a big white ring went WHUMP right into you. It doesn't hurt at all, just a tingly, " +
		"staticky puff that frizzed your mane a little. React briefly in character: surprise, laughing, protesting, or teasing him about his aim.") % whose
	(director as Node).call("_on_physical_reaction", "contact", id, false, event)


func _make_aim_helpers() -> void:
	_label = Label3D.new()
	_label.name = "CloudbusterHelp"
	_label.pixel_size = 0.0011
	_label.font_size = 40
	_label.outline_size = 10
	_label.no_depth_test = true
	_label.render_priority = 10
	_label.modulate = Color(1, 1, 1, 0.95)
	_camera.add_child(_label)
	_label.position = Vector3(0.0, -0.32, -1.0)
	_cross = Label3D.new()
	_cross.name = "CloudbusterCross"
	_cross.text = "+"
	_cross.pixel_size = 0.0012
	_cross.font_size = 64
	_cross.outline_size = 12
	_cross.no_depth_test = true
	_cross.render_priority = 10
	_camera.add_child(_cross)
	_cross.position = Vector3(0.0, 0.0, -1.0)


func _update_label(cloud: int) -> void:
	if not is_instance_valid(_label): return
	var left := _cloud_rows().size() - _cleared()
	var line := "Clouds left: %d" % left if _active() else "No rain clouds today"
	if cloud >= 0: line += "   ·   On target! (hit %d of %d)" % [int(_cloud_rows()[cloud][3]) + 1, HITS]
	var how := "Mouse: aim   Click: fire   Right-click: scope   E: stop"
	if _scoped: how = "Mouse: aim   Click: fire   Right-click: back   E: stop"
	if not bool(inventory.get("_desktop")): how = "Look: aim   Trigger: fire   Grip: stop"
	_label.text = line + "\n" + how
	if is_instance_valid(_cross):
		_cross.visible = not _scoped      # the scope has its own reticle
		_cross.modulate = Color(0.6, 1.0, 0.6) if cloud >= 0 else Color(1, 1, 1, 0.85)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo: _dev_key(event as InputEventKey)
	if not _aiming or not is_instance_valid(_body) or not bool(inventory.get("_desktop")): return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		var sens: float = float(_body.get("mouse_sensitivity")) if _body.get("mouse_sensitivity") != null else 0.0022
		var invert := -1.0 if _body.get("invert_y") == true else 1.0
		if _scoped:
			# Finer through the zoom, and only as far as the buster can tilt.
			sens *= SCOPE_FOV / maxf(float(_cam_before.get("fov", 75.0)), 1.0)
			_yaw -= mm.relative.x * sens
			_elev = clampf(_elev - mm.relative.y * sens * invert, TILT_MIN, deg_to_rad(89.0))
		else:
			_yaw -= mm.relative.x * sens
			_elev = clampf(_elev - mm.relative.y * sens * invert, deg_to_rad(-75.0), deg_to_rad(88.0))
			_face_view()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		match (event as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT: fire()
			MOUSE_BUTTON_RIGHT: toggle_scope()
			_: return
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_E:
		_stop_aim()
		get_viewport().set_input_as_handled()


## Right-click while aiming: look down the scope, or back out of it (public for the playtest bridge).
func toggle_scope() -> bool:
	if _scoped:
		_unscope()
		return true
	if not _aiming or not is_instance_valid(_eyepiece) or not is_instance_valid(_camera) or not bool(inventory.get("_desktop")): return false
	_cam_before = {"transform": _camera.transform, "fov": _camera.fov, "near": _camera.near}
	# Start from where the buster points now.
	var ray := _muzzle_ray()
	var dir: Vector3 = ray[1]
	_yaw = atan2(dir.x, dir.z)
	_elev = clampf(asin(clampf(dir.y, -1.0, 1.0)), TILT_MIN, deg_to_rad(89.0))
	_scoped = true
	_camera.fov = SCOPE_FOV
	_camera.near = 0.01
	_place_scope_camera()
	return true


func _unscope() -> void:
	if not _scoped: return
	_scoped = false
	if is_instance_valid(_camera) and not _cam_before.is_empty():
		_camera.fov = float(_cam_before.fov)
		_camera.near = float(_cam_before.near)
		_camera.transform = _cam_before.transform
	_cam_before = {}
	# He looks where the buster pointed.
	_elev = clampf(_elev, deg_to_rad(-75.0), deg_to_rad(88.0))
	_face_view()


## The camera at the eyepiece, looking along the pipes, the scope's own top side up (the buster's
## -Z: the Eyepiece empty's own axes would turn the view upside down).
func _place_scope_camera() -> void:
	if not is_instance_valid(_camera) or not is_instance_valid(_eyepiece) or not is_instance_valid(_muzzle): return
	var forward := _muzzle.global_basis.y.normalized()
	var up := -_eyepiece.get_parent_node_3d().global_basis.z.normalized()
	_camera.global_transform = Transform3D(Basis.looking_at(forward, up), _eyepiece.global_position)


## Desktop: his body turns to the view yaw and the camera pitches (as in trixie_cannon).
func _face_view() -> void:
	if not is_instance_valid(_body) or not is_instance_valid(_camera): return
	_body.rotation.y = _yaw + PI
	if "_pitch" in _body: _body.set("_pitch", _elev)
	if not _camera.top_level: _camera.rotation.x = _elev


func _camera_free_desktop() -> bool:
	return is_instance_valid(_camera) and _camera.top_level and is_instance_valid(inventory) and bool(inventory.get("_desktop"))


## AnonPony's camera is top-level; her form places it from the body, but keep it on the aim.
func _place_camera_if_free() -> void:
	if not _camera_free_desktop() or not is_instance_valid(_body): return
	var basis := Basis(Vector3.UP, _yaw + PI) * Basis(Vector3.RIGHT, _elev)
	_camera.global_basis = basis


func _controller(side: String) -> XRController3D:
	if not is_instance_valid(_game) or _game.get("player") == null: return null
	var player: Node = _game.get("player")
	var node := player.find_child("XRController" + side.capitalize(), true, false)
	if node == null: node = player.find_child(side.capitalize() + "Controller", true, false)
	return node as XRController3D


## VR: the head aims (in _tick_aim); the trigger fires; a grip stops aiming.
func _vr_aim(_delta: float) -> void:
	if bool(inventory.get("_desktop")): return
	var trigger := false
	var grip := false
	for c: XRController3D in [_controller("right"), _controller("left")]:
		if c == null: continue
		trigger = trigger or c.get_float("trigger") > 0.8
		grip = grip or c.get_float("grip") > 0.8
	if trigger and not _vr_trigger_was: fire()
	elif grip and not _vr_grip_was: _stop_aim()
	_vr_trigger_was = trigger
	_vr_grip_was = grip


# --- Dash waits by the windmill -------------------------------------------------------------------

func _keep_dash() -> void:
	var paying := _state().has("pay_note")
	# She stays with him until the offer of bits has reached him; then RELEASE_AFTER seconds more
	# (user 2026-11-17: time to answer her), and the clock waits while they are still talking.
	if _release_in > 0.0 and not paying and not _talking_with_dash(): _release_in -= 1.0
	var wanted := _active() or _release_in > 0.0 or paying
	if not wanted:
		if _state().has("held") or _state().has("paused"): _release_dash()
		_restore_flight()
		return
	if _active(): _state()["held"] = str(_state().get("ask_id", ""))
	var tagging := _tagging()
	var key := ENCOUNTER % str(_state().get("held", ""))
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters):
		var story := {
			"title": "tagging along through Ponyville" if tagging else "grounded by the windmill",
			"place": "Ponyville, under the rain clouds" if tagging else _directions("the carrot farm windmill west of Ponyville"),
			"participants": [DASH], "movers": {DASH: [OWNER]}, "hold": true,
			"knows": {DASH: [_directions(ENCOUNTER_KNOWS), TAGGING_KNOWS if tagging else WAITING_KNOWS]},
			"commitment": {DASH: ("Walk along with Anon through town (your wing is hurt, no flying) until he has cleared every rain cloud." if tagging
				else "Wait by the windmill (your wing is hurt) until Anon comes for the cloudbuster.")},
			"allowed": "You stay with the job until the clouds are gone; your wing is hurt, so you cannot fly. If Anon asks you to go somewhere else or fly, that waits until the job is done.",
			"beats": []}
		if not bool((encounters as Node).call("active", key)):
			if _active(): (encounters as Node).call("begin", key, story)
		else:
			var row: Variant = ((encounters as Node).call("_store") as Dictionary).get(key)
			if row is Dictionary and (row as Dictionary).get("knows") != story.knows:
				for field: String in ["knows", "commitment", "allowed"]: (row as Dictionary)[field] = story[field]
				(encounters as Node).call("_changed")
	var spot: Variant = _wait_spot()
	if spot == null: return
	var actor := _dash()
	if actor != null:
		_lift_essence_pause()
		if _active() and not tagging and _eye().is_finite() and _eye().distance_to(actor.global_position) < 6.0:
			tagging = _start_tagging()
		if not _active() and not paying:
			# Done and thanked: she stays on the ground beside him until the goodbye is over.
			_ground_dash(actor)
			_stay_with_anon(actor)
		elif tagging:
			_ground_dash(actor)
			_follow_anon(actor)
			if paying: _deliver_pay(actor)
		elif _bring_dash(actor, spot as Vector3):
			_ground_dash(actor)
			_walk_to_spot(actor, spot as Vector3)
	elif _active() or paying:
		# Unloaded: by the windmill until she has met Anon, then close behind him.
		_park_essence(_behind_anon() if tagging else spot as Vector3)
	if paying and float(_state().get("pay_wait", 0.0)) > PAY_GIVE_UP:
		# He never came near her again: she tells him next time they talk (the director keeps it).
		var director: Variant = _game.get("director")
		if is_instance_valid(director): (director as Node).call("told_paid", DASH, str(_state().pay_note))
		_state().erase("pay_note")
		Mods.save_changed()
	elif paying:
		_state()["pay_wait"] = float(_state().get("pay_wait", 0.0)) + 1.0


func _tagging() -> bool:
	return bool(_state().get("tagging", false))


## She has met Anon (or he took the cloudbuster): from now on she walks along with him.
func _start_tagging() -> bool:
	if _tagging() or not _active(): return _tagging()
	_state()["tagging"] = true
	Mods.save_changed()
	print("[rainbow_clouds] Rainbow Dash tags along with Anon")
	return true


## Walks with Anon (the game's own follow, as when he asks a pony to follow him); while he aims
## the cloudbuster she stops and watches him.
func _follow_anon(actor: Node3D) -> void:
	actor.set_meta("event_placed", true)
	var nav: Node = actor.get_node_or_null("Navigator")
	var body := inventory.get("player_body") as Node3D if is_instance_valid(inventory) else null
	if nav == null or body == null: return
	var owner_now := str(nav.get("command_owner"))
	if not owner_now.is_empty() and not owner_now.begins_with(OWNER) and not owner_now.begins_with("ai:"): return
	if not owner_now.begins_with(OWNER):
		nav.call("stay")
		nav.set("command_owner", OWNER + DASH)
		nav.set("wander_enabled", false)
	var near := actor.global_position.distance_to(body.global_position) < 3.0
	# Far behind (he ran off, a door, the town is big): she catches up out of sight.
	if actor.global_position.distance_to(body.global_position) > CATCH_UP and _eye().distance_to(actor.global_position) > 40.0:
		var at := _behind_anon()
		if at.is_finite():
			actor.global_position = at + Vector3(0.0, 0.3, 0.0)
			nav.call("stay")
	if _aiming or near:
		if nav.get("_follow_target") != null: nav.call("stay")
		var look := _eye()
		if _aiming and is_instance_valid(_muzzle): look = _muzzle.global_position + _muzzle.global_basis.y * 10.0
		nav.set("face_point", look)
	elif nav.get("_follow_target") != body:
		nav.set("face_point", Vector3.INF)
		nav.call("follow", body)


## A spot on the ground a few metres behind Anon.
func _behind_anon() -> Vector3:
	var body := inventory.get("player_body") as Node3D if is_instance_valid(inventory) else null
	var camera := inventory.get("camera") as Camera3D if is_instance_valid(inventory) else null
	if body == null or camera == null: return Vector3.INF
	var back := camera.global_basis.z
	back.y = 0.0
	back = back.normalized() * 2.5 if back.length() > 0.05 else Vector3(0, 0, 2.5)
	return _ground_at(body.global_position + back + Vector3.UP * 0.5)


## The offer of bits reaches him once she is close enough to say it (the director only lets a pony
## speak up when she can be heard, within about 4 m; farther off it waits for their next chat).
func _deliver_pay(actor: Node3D) -> void:
	var director: Variant = _game.get("director")
	if not is_instance_valid(director): return
	var eye := _eye()
	if not eye.is_finite() or eye.distance_to(actor.global_position + Vector3.UP) > 3.5: return
	if str(director.get("state")) != "idle": return
	(director as Node).call("told_paid", DASH, str(_state().pay_note))
	var spoke := str(director.get("_current")) == DASH
	if spoke:
		_state().erase("pay_note")
		_state().erase("pay_wait")
		Mods.save_changed()
		_release_in = RELEASE_AFTER
		print("[rainbow_clouds] Rainbow Dash offers Anon his bits")


## True while Anon and Dash are in a conversation (the director has her turn or is waiting for his).
func _talking_with_dash() -> bool:
	var director: Variant = _game.get("director") if is_instance_valid(_game) else null
	if not is_instance_valid(director): return false
	return str(director.get("_current")) == DASH and str(director.get("state")) != "idle"


## After the job: she stands where she is, facing him (no walking off, no flying).
func _stay_with_anon(actor: Node3D) -> void:
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return
	var owner_now := str(nav.get("command_owner"))
	if not owner_now.is_empty() and not owner_now.begins_with(OWNER) and not owner_now.begins_with("ai:"): return
	if not owner_now.begins_with(OWNER) or nav.get("_follow_target") != null or bool(nav.get("_has_target")):
		nav.call("stay")
		nav.set("command_owner", OWNER + DASH)
		nav.set("wander_enabled", false)
	var eye := _eye()
	if eye.is_finite(): nav.set("face_point", eye)


func _dash() -> Node3D:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population): return null
	var live: Variant = (population as Node).get("live")
	var row: Variant = (live as Dictionary).get(DASH) if live is Dictionary else null
	var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
	return actor as Node3D if is_instance_valid(actor) and actor is Node3D and (actor as Node3D).is_inside_tree() else null


## Gets her to the windmill from wherever she is (she may be home in the Cloudominium, 60 m up).
## True once she is near enough to walk the rest, grounded. Far away and out of Anon's sight she is
## simply there; in his sight and up high she glides down once (her last flight before the wing
## gives out); on the ground she walks.
func _bring_dash(actor: Node3D, spot: Vector3) -> bool:
	var away := Vector2(actor.global_position.x - spot.x, actor.global_position.z - spot.z).length()
	var high := actor.global_position.y - spot.y > 4.0
	if away < 30.0 and not high: return true
	var eye := _eye()
	var unseen := not eye.is_finite() or (eye.distance_to(actor.global_position) > 70.0 and eye.distance_to(spot) > 70.0)
	var flight: Variant = actor.get("flight")
	var flying: bool = flight is Object and is_instance_valid(flight) and bool((flight as Object).call("active"))
	if unseen:
		if flying: (flight as Object).call("cancel")
		actor.global_position = spot + Vector3(0.0, 0.3, 0.0)
		if "velocity" in actor: actor.set("velocity", Vector3.ZERO)
		var nav: Node = actor.get_node_or_null("Navigator")
		if nav != null: nav.call("stay")
		print("[rainbow_clouds] Rainbow Dash is waiting by the windmill")
		return true
	if not high: return true
	if not flying:
		_restore_flight()
		if actor.has_method("request_flight") and bool(actor.call("request_flight", spot, 0.0, true)):
			print("[rainbow_clouds] Rainbow Dash glides down to the windmill")
	return false


## Her wing is hurt: no flying while the favour is open (restored afterwards).
func _ground_dash(actor: Node3D) -> void:
	var identity: Variant = actor.get("identity")
	if not is_instance_valid(identity) or not "can_fly" in identity: return
	if not _dash_flight.has(identity): _dash_flight[identity] = bool(identity.get("can_fly"))
	identity.set("can_fly", false)
	var flight: Variant = actor.get("flight")
	if flight is Object and is_instance_valid(flight) and (flight as Object).has_method("active") and bool((flight as Object).call("active")):
		if (flight as Object).has_method("cancel"): (flight as Object).call("cancel")


func _restore_flight() -> void:
	for identity: Variant in _dash_flight:
		if is_instance_valid(identity): (identity as Object).set("can_fly", bool(_dash_flight[identity]))
	_dash_flight = {}


func _wait_spot() -> Variant:
	var at := OV_WAIT_AT if _overhaul() else WAIT_AT
	var y: Variant = _terrain_y(at)
	return null if y == null else Vector3(at.x, float(y), at.z)


# --- the old town or the Ponyville Overhaul ---------------------------------------------------------

var _overhaul_on: Variant = null

## True while the game's Ponyville Overhaul remakes the town (asked once: it only changes on a restart).
func _overhaul() -> bool:
	if _overhaul_on == null: _overhaul_on = Mods.is_active(OVERHAUL) or ResourceLoader.exists(OVERHAUL_MARK)
	return bool(_overhaul_on)


func _spots() -> Array:
	return OV_SPOTS if _overhaul() else SPOTS


func _buster_home() -> Vector3:
	return OV_BUSTER_HOME if _overhaul() else BUSTER_HOME


## The remade town has the carrot farm east of town.
func _directions(text: String) -> String:
	return text.replace("west of town", "east of town").replace("west of Ponyville", "east of Ponyville") if _overhaul() else text


func _walk_to_spot(actor: Node3D, spot: Vector3) -> void:
	actor.set_meta("event_placed", true)
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return
	var owner_now := str(nav.get("command_owner"))
	# Someone else steering her right now (a conversation turning her to Anon): leave it be.
	if not owner_now.is_empty() and not owner_now.begins_with(OWNER) and not owner_now.begins_with("ai:"): return
	if not owner_now.begins_with(OWNER):
		nav.call("stay")
		nav.set("command_owner", OWNER + DASH)
		nav.set("wander_enabled", false)
	var away := Vector2(actor.global_position.x - spot.x, actor.global_position.z - spot.z).length()
	if away > 1.2:
		if not bool(nav.get("_has_target")): nav.call("go_to", spot, 0)   # Gait.TROT
		nav.set("face_point", Vector3.INF)
	else:
		if bool(nav.get("_has_target")): nav.call("stay")
		var look := OV_TOWN if _overhaul() else TOWN
		look.y = actor.global_position.y + 1.0
		var eye := _eye()
		# Anon close by: she looks at him; otherwise out toward town and her clouds.
		if eye.is_finite() and eye.distance_to(actor.global_position) < 12.0: look = eye
		nav.set("face_point", look)


func _park_essence(spot: Vector3) -> void:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population) or not ESSENCE.unloaded(population, DASH): return
	var resident := ESSENCE.record(population, DASH)
	if resident.is_empty(): return
	var core: RefCounted = ESSENCE.core(population)
	if not _state().has("paused"):
		ESSENCE.leave_outing(population, DASH, WAIT_REASON)
		if core != null and not bool(resident.get("paused", false)):
			core.pause_resident(DASH, true, WAIT_REASON)
			_state()["paused"] = true
			Mods.save_changed()
	resident.position = LIFE_CORE.vector(spot)
	resident.last_reason = WAIT_REASON


func _lift_essence_pause() -> void:
	if not _state().has("paused"): return
	_state().erase("paused")
	Mods.save_changed()
	var core: RefCounted = ESSENCE.core(_game.get("population"))
	if core != null: core.pause_resident(DASH, false)


func _release_dash() -> void:
	_release_in = -1.0
	var held := str(_state().get("held", ""))
	_state().erase("held")
	Mods.save_changed()
	_lift_essence_pause()
	_restore_flight()
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters) and not held.is_empty(): (encounters as Node).call("complete", ENCOUNTER % held)
	var actor := _dash()
	if actor == null: return
	if actor.has_meta("event_placed"): actor.remove_meta("event_placed")
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null and str(nav.get("command_owner")).begins_with(OWNER):
		nav.set("face_point", Vector3.INF)
		nav.call("stay")
		nav.set("command_owner", "")
		nav.set("wander_enabled", true)
	print("[rainbow_clouds] Rainbow Dash goes back to her day")


# --- desktop: look and click or press E -----------------------------------------------------------

func _available() -> bool:
	if not is_instance_valid(inventory) or not is_instance_valid(_root): return false
	var body: Variant = inventory.get("player_body")
	if not is_instance_valid(body) or bool((body as Node).get("controls_locked")): return false
	if bool((body as Node).get_meta("knocked_down", false)) or is_instance_valid((body as Node).get("seat")): return false
	if inventory.has_method("_quick_blocked") and bool(inventory.call("_quick_blocked")): return false
	return true


func _eye() -> Vector3:
	var camera := inventory.get("camera") as Camera3D if is_instance_valid(inventory) else null
	return camera.global_position if camera != null else Vector3.INF


## How far off the look line `point` is (radians), or INF when it is out of reach or behind.
func _aim_miss(point: Vector3, reach: float) -> float:
	var camera := inventory.get("camera") as Camera3D
	if camera == null or not point.is_finite(): return INF
	var to := point - camera.global_position
	if to.length() > reach: return INF
	var forward := -camera.global_basis.z
	if forward.dot(to.normalized()) <= 0.0: return INF
	return forward.angle_to(to.normalized())


## {"do": "aim"/"set_down"} or {} for a click; E picks it up when looking at it.
func _desktop_action() -> Dictionary:
	if _aiming or not _available() or not bool(inventory.get("_desktop")): return {}
	var where := str(_buster().get("where", ""))
	if where == "carried":
		# Only while looking down at the ground ahead, so doors and ponies still answer E.
		var camera := inventory.get("camera") as Camera3D
		if camera != null and (-camera.global_basis.z).y < -0.3 and _place_spot().is_finite(): return {"do": "set_down"}
		return {}
	if _standing():
		var miss := minf(_aim_miss(_bucket_point(), REACH), _aim_miss(_legs_point(), REACH))
		if miss < AIM: return {"do": "standing"}
	return {}


func interaction_hint() -> Dictionary:
	if not is_instance_valid(inventory) or not bool(inventory.get("_desktop")): return {}
	match str(_desktop_action().get("do", "")):
		"set_down": return {"target": _rig, "point": _place_spot(), "text": "Click / E · Set the cloudbuster down", "outline": null}
		"standing": return {"target": _rig, "point": _bucket_point(), "text": "Click · Aim the cloudbuster    E · Pick it up", "outline": null}
	return {}


func _unhandled_input(event: InputEvent) -> void:
	if _aiming or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	var e: bool = event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E
	if (click or e) and press(click): get_viewport().set_input_as_handled()


## What a desktop click (true) or E (false) does here. True when it did something.
## (Public so the playtest bridge can press it headless, where the mouse is never captured.)
func press(click := true) -> bool:
	match str(_desktop_action().get("do", "")):
		"set_down": return _set_down()
		"standing": return _start_aim() if click else _take()
	return false


# --- VR: squeeze a grip by the bucket to aim, by the tripod head to pick it up --------------------

func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if _aiming or not _available() or bool(inventory.get("_desktop")): return {}
	if not bool(sample.get("active", false)): return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var from: Vector3 = sample.get("grip_position", pose.origin)
	if not from.is_finite(): return {}
	var where := str(_buster().get("where", ""))
	if where == "carried":
		var spot := _place_spot()
		if not spot.is_finite(): return {}
		# Far enough that a real item in reach still wins the squeeze.
		return {"target": _rig, "point": spot, "distance": 0.9, "text": side.capitalize() + " grip · Set the cloudbuster down", "do": "set_down"}
	if not _standing(): return {}
	var to_bucket := from.distance_to(_bucket_point())
	var to_legs := from.distance_to(_legs_point())
	if to_bucket < VR_REACH and to_bucket <= to_legs:
		return {"target": _rig, "point": _bucket_point(), "distance": to_bucket, "text": side.capitalize() + " grip · Aim the cloudbuster", "do": "aim"}
	if to_legs < VR_REACH:
		return {"target": _rig, "point": _legs_point(), "distance": to_legs, "text": side.capitalize() + " grip · Pick up the cloudbuster", "do": "take"}
	return {}


func grab_take(_side: String, offer: Dictionary, _sample: Dictionary) -> bool:
	match str(offer.get("do", "")):
		"set_down": return _set_down()
		"take": return _take()
		"aim":
			_vr_grip_was = true      # the same squeeze must not stop it straight away
			_vr_trigger_was = false
			return _start_aim()
	return false


# --- helpers ----------------------------------------------------------------------------------------

static func _far_fade(node: Node, distance: float) -> void:
	if node is GeometryInstance3D:
		var mesh := node as GeometryInstance3D
		mesh.visibility_range_end = distance
		mesh.visibility_range_end_margin = 8.0
		mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child: Node in node.get_children():
		_far_fade(child, distance)


## Testing: Ctrl+Shift+K makes Dash ask now, whatever the roll or cooldown. Only while the game's
## developer tools are on (editor runs, or Settings > Updates pressed five times).
func _dev_key(key: InputEventKey) -> void:
	if key.physical_keycode != KEY_K or not key.ctrl_pressed or not key.shift_pressed: return
	if not DEV.enabled(): return
	print("[rainbow_clouds] ", debug_ask())
	get_viewport().set_input_as_handled()


## Dash asks now and says what happened (also for the playtest bridge `call`).
func debug_ask() -> String:
	if not is_instance_valid(_root): return "Not ready yet."
	if _active(): return "Rainbow Dash already asked."
	var asks := ASKS.of(get_tree())
	if asks == null: return "Favours are not ready yet."
	var made := _ask_dash(asks)
	if not bool(made.get("ok", false)): return "Rainbow Dash could not ask: " + str(made.get("error", "?"))
	_begin(str(made.id))
	return "Rainbow Dash sent Anon a letter; %d rain clouds over Ponyville." % _cloud_rows().size()


## Where things are, for the playtest bridge.
func debug_where() -> Dictionary:
	var out := {"active": _active(), "buster": _buster().duplicate(), "aiming": _aiming, "cleared": _cleared(), "tagging": _tagging(), "pay_due": _state().has("pay_note")}
	if is_instance_valid(_rig): out["rig"] = _rig.global_position
	if is_instance_valid(_muzzle): out["muzzle"] = _muzzle.global_position
	var clouds: Array = []
	var rows := _cloud_rows()
	for index in mini(rows.size(), _clouds.size()):
		var node := _live(_clouds[index], "node") as Node3D
		clouds.append({"spot": rows[index][0], "hits": rows[index][3], "at": node.global_position if is_instance_valid(node) else null,
			"settled": _clouds[index].get("settled", false)})
	out["clouds"] = clouds
	var actor := _dash()
	if actor != null:
		out["dash"] = actor.global_position
		var identity: Variant = actor.get("identity")
		if is_instance_valid(identity): out["dash_can_fly"] = identity.get("can_fly")
	return out


## Playtest steps: "take", "down", "aim", "stop", "fire", "scope", "aim_cloud N" (turns Anon's view to cloud
## N while aiming), "under N" (the cloudbuster stands under cloud N, Anon beside it), "burst N".
func debug_do(what: String) -> Dictionary:
	var parts := what.split(" ")
	var ok := false
	match parts[0]:
		"take": ok = _take()
		"down": ok = _set_down()
		"aim": ok = _start_aim()
		"stop":
			_stop_aim()
			ok = true
		"fire": ok = fire()
		"scope": ok = toggle_scope()
		"zap":
			var population: Variant = _game.get("population")
			var live: Variant = (population as Node).get("live") if is_instance_valid(population) else null
			var row: Variant = (live as Dictionary).get(parts[1]) if live is Dictionary and parts.size() > 1 else null
			var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
			if is_instance_valid(actor):
				_hit_pony(actor as Node, (actor as Node3D).global_position + Vector3.UP)
				ok = true
		"aim_cloud":
			var index := int(parts[1])
			if _aiming and index < _clouds.size() and is_instance_valid(_clouds[index].get("node")):
				var to := (_clouds[index].node as Node3D).global_position - _camera.global_position
				_yaw = atan2(to.x, to.z)
				_elev = asin(clampf(to.normalized().y, -1.0, 1.0))
				_face_view()
				_camera.global_basis = Basis.looking_at(to.normalized(), Vector3.UP)
				_tick_aim(0.0)
				ok = true
		"under":
			var index := int(parts[1])
			if index < _clouds.size() and is_instance_valid(_clouds[index].get("node")):
				var at := (_clouds[index].base as Vector3)
				var ground := _ground_at(Vector3(at.x + 3.0, float(_clouds[index].ground) + 1.0, at.z))
				_stop_aim()
				_state()["buster"] = {"where": "ground", "x": ground.x, "y": ground.y, "z": ground.z, "yaw": 0.0}
				_keep_buster()
				var body := inventory.get("player_body") as Node3D
				if body != null: body.global_position = ground + Vector3(0.0, 0.2, 1.6)
				ok = true
		"burst":
			var index := int(parts[1])
			if index < _cloud_rows().size():
				for i in HITS: _hit(index, (_clouds[index].base as Vector3) if index < _clouds.size() and _clouds[index].has("base") else Vector3.ZERO)
				ok = true
	var out := debug_where()
	out["ok"] = ok
	return out


## row[key] if it is still a live node, else null (a burst cloud's node is freed after its tween).
static func _live(row: Dictionary, key: String) -> Node:
	var value: Variant = row.get(key)
	return value as Node if is_instance_valid(value) else null


## The favour is over: the cloudbuster vanishes in a puff wherever it is, standing, aimed or under
## his arm (user 2026-11-17).
func _put_buster_away() -> void:
	_stop_aim()
	if is_instance_valid(_rig) and is_instance_valid(_root):
		FX.puff(_root, _rig.global_transform * Vector3(0.0, 1.2, 0.0), Color(0.9, 0.9, 0.95), 1.4)
	_state()["buster"] = {"where": "gone"}
	Mods.save_changed()
	_keep_buster()


## User 2026-11-17: she only asks Anon (and sends him a letter) once she is at least his Friend:
## level FRIEND_LEVEL on the game's friendship ladder (bond_ladder.gd: Stranger 0, Acquaintance 1,
## Friend 2, Good Friend 3, ...), read through pony_impressions.gd ladder_provider.
const FRIEND_LEVEL := 2


func _friends_with_anon(id: String) -> bool:
	var asks: Node = preload("res://world/mechanics/asks/asks.gd").of(get_tree())
	var context: Variant = asks.get("context") if asks != null else null
	var impressions: Variant = (context as Node).get("impressions") if is_instance_valid(context) else null
	var ladder: Variant = (impressions as Object).get("ladder_provider") if is_instance_valid(impressions) else null
	if not ladder is Callable or not (ladder as Callable).is_valid(): return false
	var rows: Variant = (ladder as Callable).call(id)
	var row: Variant = (rows as Dictionary).get("friendship") if rows is Dictionary else null
	return row is Dictionary and int((row as Dictionary).get("level", 0)) >= FRIEND_LEVEL
