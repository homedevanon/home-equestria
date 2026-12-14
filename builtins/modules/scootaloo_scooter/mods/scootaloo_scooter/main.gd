extends Node
## Scootaloo's Scooter (user's idea, 2026-11-27). Every afternoon Scootaloo fetches her scooter (the
## game's "cloudsdale_scooter_01", parked by the Crusaders' clubhouse) and zips around Ponyville's
## streets on it, her little wings buzzing to push it along, now and then a hop or a spin. When the
## afternoon is over she rides it back, parks it where it was and goes back to her day.
##
## How: while she rides, her own walking is paused (pony_locomotion.gd motion_paused) and she is set
## on the scooter's deck as her moving support (set_moving_support, as balloon passengers ride), so
## the scooter carries her. The scooter (a copy of the game's model; the parked one is hidden while
## she has it) follows street routes the game's walk grid plans for her (WalkGridService
## request_path, her own locomotion profile), between spots over the town. The wing buzz is her own
## excitement flutter (excitement.gd flutter(), a quick open-shut), again and again. An encounter holds
## her for the ride so her day plans leave her be. If she unloads (Anon far away) the ride just ends:
## the scooter is back where it was.
##
## Works with the game's bundled Ponyville Overhaul on or off: the parked scooter is found in the
## scenery, and the town's spots come from the matching list.

const MOD := "scootaloo_scooter"
const SCOOTALOO := "scootaloo"
const OWNER := "scootaloo_scooter:"
const ENCOUNTER := "scootaloo_scooter:%d"
const SCOOTER_NODE := "cloudsdale_scooter_01"
const SCOOTER_SCENE := "res://world/props/rnl/street__cloudsdale_scooter/prefab.scn"

## Every day, from RIDE_FROM until RIDE_TO (hours); then she rides back and parks.
const RIDE_FROM := 15.5
const RIDE_TO := 18.0

## The scooter model (its own frame, full size): front (handlebars) toward -X, deck about 0.27 m up,
## 2.6 m long, grips ~1.51 m up at x -0.5, the bar 0.82 m wide. Far too big for a filly (user
## 2026-11-28): the model is shrunk to SCALE (its mesh children; the scooter's own frame stays
## unscaled), the parked scenery one too, so it is the same scooter.
## She stands on the deck facing the front (a pony faces her own -Z: turned +90 degrees about Y),
## her front hooves on the grips (grip.gd); how far back she stands is worked out from her own legs.
const SCALE := 0.38
const DECK := Vector3(0.3, 0.27, 0.0)
const GRIP_L := Vector3(-0.5, 1.51, -0.3)      # her left is the scooter's -Z
const GRIP_R := Vector3(-0.5, 1.51, 0.3)
const GRIP_BEND := 0.85                         # the share of her leg's full reach used (a slight bend)
const RIDER_TURN := PI / 2.0
const GRIP := preload("res://mods/scootaloo_scooter/grip.gd")
## Where she steps up from: beside the deck.
const BOARD_SIDE := Vector3(0.1, 0.0, 0.6)
const BOARD_REACH := 1.4
const WALK_LIMIT := 240.0            # seconds to walk to the scooter before giving up for the day
const UNSEEN := 45.0                 # beyond this from Anon she can be put at the scooter unseen

const SPEED := 4.2                   # metres a second on a straight
const TURN_SPEED := 2.6              # radians a second
const LOOK_AHEAD := 2.2
const ACCEL := 3.0
const BUZZ_EVERY := 0.85             # one flutter (3 quick beats) after another
const TRICK_EVERY := Vector2(20.0, 45.0)
const HOP_HEIGHT := 0.3
const HOP_TIME := 0.6
const SPIN_TIME := 0.9
const LEG_LIMIT := 130.0             # each ride leg goes to a spot within this (the grid's route budget)
const PARK_NEAR := 3.0
const GROUND_EVERY := 0.1

const OVERHAUL := "ponyville_overhaul"
const OVERHAUL_MARK := "res://world/towns/ponyville/overhaul_migration.gd"
## Spots over the town (x, z): streets, junctions and squares of the old town (rainbow_clouds SPOTS),
## and the remade town's street-side garden mailboxes (rainbow_clouds OV_SPOTS).
const SPOTS := [
	Vector2(-29, -256), Vector2(2, -232), Vector2(29, -224), Vector2(-41, -228), Vector2(-26, -188),
	Vector2(-22, -168), Vector2(22, -160), Vector2(22, -122), Vector2(-12, -110), Vector2(58, -190),
	Vector2(98, -226), Vector2(114, -204), Vector2(122, -152), Vector2(110, -125), Vector2(158, -200),
	Vector2(150, -240), Vector2(197, -212), Vector2(228, -205), Vector2(230, -130), Vector2(247, -172),
	Vector2(72, -140), Vector2(-50, -284), Vector2(76, -262), Vector2(45, -232), Vector2(270, -122),
]
const OV_SPOTS := [
	Vector2(118, -205), Vector2(250, -71), Vector2(-6, -117), Vector2(203, -326), Vector2(0, -278),
	Vector2(163, -109), Vector2(98, -293), Vector2(-32, -201), Vector2(81, -110), Vector2(196, -186),
	Vector2(171, -260), Vector2(52, -178), Vector2(70, -240), Vector2(147, -322), Vector2(20, -233),
	Vector2(53, -285), Vector2(116, -250), Vector2(37, -135), Vector2(-5, -168), Vector2(210, -276),
	Vector2(96, -170), Vector2(175, -299), Vector2(10, -200), Vector2(172, -227), Vector2(226, -305),
]

const FACTS := preload("res://world/mechanics/facts.gd")
const DEV := preload("res://world/dev_tools.gd")

var _game: Node
var _tick := 0.0
var _phase := "idle"          # idle, to_scooter, riding, returning
var _since := 0.0
var _clock := 0.0
var _parked: Node3D           # the scenery scooter
var _parked_home := Transform3D()
var _scooter: Node3D          # ours, while she has it
var _rider: Node3D
var _grip: GRIP                 # grip.gd under her skeleton while she rides
var _path := PackedVector3Array()
var _path_i := 0
var _request := -1
var _waiting_path := false
var _speed := 0.0
var _yaw := 0.0
var _ground_y := 0.0
var _ground_in := 0.0
var _buzz_in := 0.0
var _trick := ""
var _trick_t := 0.0
var _trick_in := 30.0
var _rng := RandomNumberGenerator.new()
var _overhaul_on: Variant = null


func _ready() -> void:
	_rng.randomize()
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_process(false)
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_end_ride(false)
	_game = game
	_parked = null
	set_process(true)


func _on_closed(_node: Node) -> void:
	_end_ride(false)
	_game = null
	set_process(false)


func _exit_tree() -> void:
	_end_ride(false)


func _state() -> Dictionary:
	return Mods.state(MOD)


func _today() -> int:
	return int(FACTS.clock().day)


func _hours() -> float:
	return float(FACTS.clock().hours)


func _overhaul() -> bool:
	if _overhaul_on == null: _overhaul_on = Mods.is_active(OVERHAUL) or ResourceLoader.exists(OVERHAUL_MARK)
	return bool(_overhaul_on)


func _spots() -> Array:
	return OV_SPOTS if _overhaul() else SPOTS


# --- every frame / every second -------------------------------------------------------------------

func _process(delta: float) -> void:
	_clock += delta
	if _phase in ["riding", "returning"]: _ride(delta)
	_tick -= delta
	if _tick > 0.0: return
	_tick = 1.0
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	var shops: Variant = _game.get("shop_world")
	if shops is Node and ((shops as Node).get("_displays") as Dictionary).is_empty(): return   # still loading
	if not is_instance_valid(_parked) and not _find_parked(): return
	match _phase:
		"idle":
			if _due(): _start()
		"to_scooter":
			_keep_walking()
		"riding", "returning":
			if _actor() != _rider: _end_ride(false)       # she unloaded or was replaced
			elif _phase == "riding" and not _in_window(): _head_home()


func _in_window() -> bool:
	var h := _hours()
	return h >= RIDE_FROM and h < RIDE_TO


func _due() -> bool:
	if int(_state().get("rode_day", -1)) == _today(): return false
	return _in_window() and _free(_actor())


func _find_parked() -> bool:
	for town: Node in get_tree().get_nodes_in_group("town_roots"):
		var scenery: Node = town.get_node_or_null("RNLScenery")
		var found: Node = scenery.find_child(SCOOTER_NODE, true, false) if scenery != null else null
		if found is Node3D and (found as Node3D).is_inside_tree():
			_parked = found as Node3D
			_parked_home = _parked.global_transform.orthonormalized()
			_shrink(_parked)
			return true
	return false


func _actor() -> Node3D:
	var population: Variant = _game.get("population") if is_instance_valid(_game) else null
	if not is_instance_valid(population): return null
	var live: Variant = (population as Node).get("live")
	var row: Variant = (live as Dictionary).get(SCOOTALOO) if live is Dictionary else null
	var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
	return actor as Node3D if is_instance_valid(actor) and actor is Node3D and (actor as Node3D).is_inside_tree() else null


## Loaded, not asleep, not inside, only doing her ordinary day: not talking (with Anon or anypony),
## not following, held, cuddled, flying, sitting, or in any story or event (an encounter). The same
## things the game's own Trixie-show audience checks before asking a pony along (show_audience.gd
## can_join), user 2026-11-28: "if she's having a conversation she's not going to run off".
func _free(actor: Node3D) -> bool:
	if actor == null or bool(actor.get("sleeping")) or bool(actor.get("motion_paused")): return false
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return false
	var reserved := str(nav.get("reserved_by"))
	if reserved != "" and not reserved.begins_with(OWNER): return false
	var owner := str(nav.get("command_owner"))
	if not owner.is_empty() and not owner.begins_with(OWNER) and not owner.begins_with("ai:") and not owner.begins_with("day:") \
			and not owner.begins_with("life:") and not owner.begins_with("social:"): return false
	if owner == "social:talk": return false             # walking up to somepony to chat
	if is_instance_valid(nav.get("_follow_target")): return false
	if _talking(actor): return false
	if actor.has_method("is_held") and bool(actor.call("is_held")): return false
	if bool(actor.get_meta("cuddle_active", false)) or bool(actor.get_meta("affection_active", false)) or actor.has_meta("seated"): return false
	var flight: Variant = actor.get("flight")
	if flight is Node and (flight as Node).has_method("active") and bool((flight as Node).call("active")): return false
	var encounters: Variant = _game.get("encounters") if is_instance_valid(_game) else null
	if is_instance_valid(encounters) and (encounters as Node).has_method("claimed") and bool((encounters as Node).call("claimed", SCOOTALOO)): return false
	var house: Variant = actor.get("current_house") if "current_house" in actor else null
	return house == null


## In a conversation: talking with someone (Anon included) or still speaking.
func _talking(actor: Node3D) -> bool:
	if not is_instance_valid(actor): return false
	if "conversation_target" in actor and is_instance_valid(actor.get("conversation_target")): return true
	return actor.has_method("is_speaking") and bool(actor.call("is_speaking"))


# --- fetching the scooter --------------------------------------------------------------------------

func _start() -> void:
	var actor := _actor()
	_state()["rode_day"] = _today()
	Mods.save_changed()
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters):
		(encounters as Node).call("begin", ENCOUNTER % _today(), {
			"title": "riding her scooter around Ponyville", "place": "the streets of Ponyville",
			"participants": [SCOOTALOO], "movers": {SCOOTALOO: [OWNER]}, "hold": true,
			"knows": {SCOOTALOO: ["It's the afternoon and you're out riding your scooter all over Ponyville, buzzing your little wings to go faster and pulling off jumps and spins. It's the best!"]},
			"commitment": {SCOOTALOO: "Ride your scooter around town until the evening, then park it back by the clubhouse."},
			"allowed": "You ride your scooter around town; when somepony talks to you, you stop and chat, then ride on.", "beats": []})
	_claim(actor)
	_phase = "to_scooter"
	_since = _clock
	print("[scootaloo_scooter] Scootaloo goes to get her scooter")


func _board_spot() -> Vector3:
	return _ground_at(_parked_home * BOARD_SIDE)


func _keep_walking() -> void:
	var actor := _actor()
	if actor == null or _clock - _since > WALK_LIMIT:
		print("[scootaloo_scooter] no ride today (%s)" % ("she unloaded" if actor == null else "she never got to the scooter"))
		_end_ride(false)
		return
	var nav := _claim(actor)
	if nav == null: return
	if _talking(actor):
		# Somepony (or Anon) started talking to her on her way: she stops and chats, the walk waits.
		if bool(nav.get("_has_target")): nav.call("stay")
		_since += 1.0
		return
	var spot := _board_spot()
	var away := Vector2(actor.global_position.x - spot.x, actor.global_position.z - spot.z).length()
	if away > BOARD_REACH:
		# Out of Anon's sight (both she and the scooter): she is simply there (2026-11-27 test: a walk
		# across the remade town took minutes, its route coming in pieces).
		var anon := _anon()
		if anon.is_finite() and anon.distance_to(actor.global_position) > UNSEEN and anon.distance_to(spot) > UNSEEN:
			if actor.has_method("reset_motion"): actor.call("reset_motion", Transform3D(actor.global_basis, spot + Vector3.UP * 0.02))
			nav.call("stay")
			_board(actor)
			return
		if not bool(nav.get("_has_target")) or (nav.get("target") as Vector3).distance_to(spot) > 1.0: nav.call("go_to", spot, 0)
		_hurry(nav, actor)
		return
	_board(actor)


## At a trot's top speed, held (the navigator's own command_pace_target; barn fire does the same).
func _hurry(nav: Node, actor: Node3D) -> void:
	var profile: Variant = actor.get("profile")
	var trot: Variant = (profile as Object).get("trot_speed") if profile is Object else null
	if trot is Vector2: nav.set("command_pace_target", (trot as Vector2).y)


func _anon() -> Vector3:
	var player: Variant = _game.get("player") if is_instance_valid(_game) else null
	return (player as Node3D).global_position if player is Node3D and is_instance_valid(player) else Vector3.INF


func _board(actor: Node3D) -> void:
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null:
		nav.call("stay")
		nav.set("command_pace_target", -1.0)
	_scooter = (load(SCOOTER_SCENE) as PackedScene).instantiate() as Node3D
	_scooter.name = "ScootalooScooter"
	_game.add_child(_scooter)
	_scooter.global_transform = _parked_home
	_shrink(_scooter)
	_show_parked(false)
	_yaw = _parked_home.basis.get_euler().y
	_ground_y = _parked_home.origin.y
	_speed = 0.0
	_grip_free()
	var skeleton: Variant = actor.get("skeleton")
	if skeleton is Skeleton3D:
		_grip = GRIP.new()
		_grip.name = "ScooterGrip"
		(skeleton as Skeleton3D).add_child(_grip)
		_grip.setup(skeleton as Skeleton3D)
	var seat := _scooter.global_transform * Transform3D(Basis(Vector3.UP, RIDER_TURN), _seat_spot(_grip.measure(actor) if is_instance_valid(_grip) else {}))
	if actor.has_method("reset_motion"): actor.call("reset_motion", seat)
	else: actor.global_transform = seat
	actor.set("motion_paused", true)
	if actor.has_method("set_moving_support"): actor.call("set_moving_support", _scooter)
	_rider = actor
	if is_instance_valid(_grip):
		_grip.scooter = _scooter
		_grip.grips = {"L": GRIP_L * SCALE, "R": GRIP_R * SCALE}
	_phase = "riding"
	_trick_in = _rng.randf_range(TRICK_EVERY.x, TRICK_EVERY.y)
	_next_leg()
	print("[scootaloo_scooter] Scootaloo is off on her scooter")


## Where she stands on the deck (scooter frame): her shoulders back from the grips by what her front
## legs reach with a slight bend. Without a measure, the middle of the deck.
func _seat_spot(measure: Dictionary) -> Vector3:
	var deck := DECK * SCALE
	if measure.is_empty(): return deck
	var shoulder: Vector3 = measure.shoulder           # her frame: -Z forward; the scooter's -X
	var reach := float(measure.reach) * GRIP_BEND
	var grip := GRIP_L * SCALE
	var rise := grip.y - (deck.y + shoulder.y)
	var back := sqrt(maxf(reach * reach - rise * rise, 0.01))
	# Her +Z (back) is the scooter's +X: a shoulder at her z sits at x + z.
	return Vector3(grip.x + back - shoulder.z, deck.y, 0.0)


## Shrinks a scooter's model about its own origin (its children; the node's own frame stays rigid,
## so whatever rides it is carried without scale). Once per node.
func _shrink(node: Node3D) -> void:
	if node.has_meta("scootaloo_scooter_scale"): return
	node.set_meta("scootaloo_scooter_scale", SCALE)
	if node is GeometryInstance3D:       # the model itself (a scenery mesh): it shrinks about its origin
		node.scale *= SCALE
		return
	for child: Node in node.get_children():
		if child is Node3D:
			(child as Node3D).transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * SCALE), Vector3.ZERO) * (child as Node3D).transform


func _grip_free() -> void:
	if is_instance_valid(_grip): _grip.stop()       # fades out and frees itself
	_grip = null


# --- riding -------------------------------------------------------------------------------------------

func _head_home() -> void:
	_phase = "returning"
	_path = PackedVector3Array()
	_next_leg()
	print("[scootaloo_scooter] Scootaloo rides home")


## The next stretch: to a spot over town (riding) or toward the parking place (returning).
func _next_leg() -> void:
	if not is_instance_valid(_scooter): return
	var at := _scooter.global_position
	var goal := Vector3.INF
	if _phase == "returning":
		var home := _parked_home.origin
		if at.distance_to(home) < LEG_LIMIT: goal = home
		else:
			var best := INF
			for spot: Vector2 in _spots():
				var p := Vector3(spot.x, at.y, spot.y)
				if p.distance_to(at) > LEG_LIMIT or p.distance_to(at) < 15.0: continue
				if p.distance_to(home) < best: best = p.distance_to(home); goal = p
			if not goal.is_finite(): goal = home
	else:
		var choices := []
		for spot: Vector2 in _spots():
			var p := Vector3(spot.x, at.y, spot.y)
			var d := p.distance_to(at)
			if d >= 25.0 and d <= LEG_LIMIT: choices.append(p)
		if choices.is_empty():
			# Far from the town (by the clubhouse): the spot nearest to her first.
			var best := INF
			for spot: Vector2 in _spots():
				var p := Vector3(spot.x, at.y, spot.y)
				if p.distance_to(at) < best: best = p.distance_to(at); goal = p
		else:
			goal = choices[_rng.randi_range(0, choices.size() - 1)]
	_request_path(at, _ground_at(goal))


## The route comes from her own navigator: asked to go to `to`, it plans with the walk grid; the
## moment its path is there the mod takes it and tells her to stay (her walking is paused anyway).
## (2026-11-27 test: a request_path made by this node never started; the grid's route search
## registers each requester as a walking actor, and this node is not one.) A long way comes back
## in pieces: what came is ridden, then the next leg is asked from there.
const PATH_WAIT := 10.0
var _asked_at := 0.0
var _asked_to := Vector3.INF


func _request_path(_from: Vector3, to: Vector3) -> void:
	var nav: Node = _rider.get_node_or_null("Navigator") if is_instance_valid(_rider) else null
	if nav == null:
		_path = PackedVector3Array()
		return
	# Her navigator plans nothing while she is paused ("Held, petted, or paused"), so the request is
	# made here as it would make it (pony_navigator.gd: _service.request_path(..., _path_ready)), with
	# the navigator as the requester (the grid's route search keeps one actor per requester); its
	# own _path_ready (navigator_routes.gd path_ready) checks _request and _has_target and puts the
	# route in its `path`, where it is read each frame.
	var service: Variant = nav.get("_service")
	if not (service is Node and is_instance_valid(service)):
		service = null
		for node: Node in get_tree().get_nodes_in_group("pony_navigation"):
			if node.has_method("request_path") and bool(node.get("ready_for_paths")): service = node; break
	if service == null:
		_on_path({"path": PackedVector3Array()})
		return
	nav.set("path", PackedVector3Array())
	nav.set("_has_target", true)
	nav.set("target", to)
	nav.set("_journey_goal", Vector3.INF)
	nav.set("_planned_with_peers", false)
	var id := int((service as Node).call("request_path", _rider.global_position, to, _rider.get("profile"), Callable(nav, "_path_ready"), false, false))
	nav.set("_request", id)
	_waiting_path = true
	_asked_at = _clock
	_asked_to = to


## Each frame while waiting: the navigator's path, once it has one.
func _poll_path() -> void:
	if not _waiting_path or not is_instance_valid(_rider): return
	var nav: Node = _rider.get_node_or_null("Navigator")
	var path: PackedVector3Array = nav.get("path") if nav != null else PackedVector3Array()
	if path.size() >= 2:
		var got := path.duplicate()
		nav.call("stay")
		_on_path({"path": got})
		return
	if _clock - _asked_at > PATH_WAIT:
		if nav != null: nav.call("stay")
		print("[scootaloo_scooter] no route to %s (%s); another spot" % [_asked_to, str(nav.get("reason")) if nav != null else "no navigator"])
		_on_path({"path": PackedVector3Array()})


func _on_path(result: Dictionary) -> void:
	_waiting_path = false
	var path: PackedVector3Array = result.get("path", PackedVector3Array())
	if path.size() < 2:
		# No street route there: try another spot shortly (or go straight home if that was home).
		if _phase == "returning" and is_instance_valid(_scooter) and _scooter.global_position.distance_to(_parked_home.origin) < LEG_LIMIT:
			_path = PackedVector3Array([_scooter.global_position, _parked_home.origin])
			_path_i = 1
			return
		_path = PackedVector3Array()
		get_tree().create_timer(1.0).timeout.connect(_next_leg)
		return
	_path = path
	_path_i = 1


func _ride(delta: float) -> void:
	if not is_instance_valid(_scooter) or not is_instance_valid(_rider):
		_end_ride(false)
		return
	var at := _scooter.global_position
	_poll_path()
	if _talking(_rider):
		# Talking with somepony (Anon too): she rolls to a stop and chats, then rides on.
		_speed = move_toward(_speed, 0.0, ACCEL * 2.0 * delta)
		at += Basis(Vector3.UP, _yaw) * Vector3.LEFT * _speed * delta
		_place(delta, at)
		return
	_buzz_in -= delta
	if _buzz_in <= 0.0:
		_buzz_in = BUZZ_EVERY
		var excitement: Variant = _rider.get("excitement")
		if excitement is Object and (excitement as Object).has_method("flutter"): (excitement as Object).call("flutter")
	if _path.size() < 2 or _path_i >= _path.size():
		_speed = move_toward(_speed, 0.0, ACCEL * 2.0 * delta)
		if not _waiting_path and _path.size() >= 2:
			if _phase == "returning" and Vector2(at.x - _parked_home.origin.x, at.z - _parked_home.origin.z).length() < PARK_NEAR:
				_park()
				return
			_path = PackedVector3Array()
			_next_leg()
		_place(delta, at)
		return
	# Steer at a point LOOK_AHEAD along the path.
	while _path_i < _path.size() - 1 and Vector2(_path[_path_i].x - at.x, _path[_path_i].z - at.z).length() < LOOK_AHEAD:
		_path_i += 1
	var aim := _path[_path_i]
	var to := Vector3(aim.x - at.x, 0.0, aim.z - at.z)
	if _path_i == _path.size() - 1 and to.length() < 0.4:
		_path_i = _path.size()
		_place(delta, at)
		return
	var want := atan2(to.z, -to.x)            # the scooter's -X toward `to`
	var diff := wrapf(want - _yaw, -PI, PI)
	_yaw += clampf(diff, -TURN_SPEED * delta, TURN_SPEED * delta)
	var top := SPEED * clampf(1.0 - absf(diff) / 1.6, 0.25, 1.0)
	if _path_i == _path.size() - 1: top = minf(top, maxf(0.8, to.length() * 1.5))
	_speed = move_toward(_speed, top, ACCEL * delta)
	var forward := Basis(Vector3.UP, _yaw) * Vector3.LEFT
	at += forward * _speed * delta
	_tricks(delta, absf(diff) < 0.15)
	_place(delta, at)


## Puts the scooter at `at` on the ground with its yaw, plus any trick's hop or spin.
func _place(delta: float, at: Vector3) -> void:
	_ground_in -= delta
	if _ground_in <= 0.0:
		_ground_in = GROUND_EVERY
		var ground: Variant = _ground(at, _ground_y)
		if ground != null and absf(float(ground) - _ground_y) < 0.6: _ground_y = float(ground)
	var lift := 0.0
	var spin := 0.0
	if _trick == "hop":
		lift = HOP_HEIGHT * sin(PI * clampf(_trick_t / HOP_TIME, 0.0, 1.0))
	elif _trick == "spin":
		spin = TAU * smoothstep(0.0, 1.0, clampf(_trick_t / SPIN_TIME, 0.0, 1.0))
	_scooter.global_transform = Transform3D(Basis(Vector3.UP, _yaw + spin), Vector3(at.x, _ground_y + lift, at.z))


func _tricks(delta: float, straight: bool) -> void:
	if _trick != "":
		_trick_t += delta
		if _trick_t >= (HOP_TIME if _trick == "hop" else SPIN_TIME): _trick = ""
		return
	_trick_in -= delta
	if _trick_in > 0.0 or not straight or _speed < SPEED * 0.6 or _phase != "riding": return
	_trick_in = _rng.randf_range(TRICK_EVERY.x, TRICK_EVERY.y)
	_trick = "hop" if _rng.randf() < 0.6 else "spin"
	_trick_t = 0.0
	var expressions: Variant = _rider.get("expressions")
	if expressions is Object and (expressions as Object).has_method("set_mood"): (expressions as Object).call("set_mood", "happy")
	print("[scootaloo_scooter] trick: ", _trick)


# --- parking ------------------------------------------------------------------------------------------

func _park() -> void:
	print("[scootaloo_scooter] Scootaloo parks her scooter")
	_end_ride(true)


## Ends the ride, whatever state it was in: she steps off beside the scooter (when she is still
## there and `step_off`), the parked scooter is shown again, she goes back to her day.
func _end_ride(step_off: bool) -> void:
	if is_instance_valid(_rider):
		if _rider.has_method("set_moving_support"): _rider.call("set_moving_support", null)
		_rider.set("motion_paused", false)
		if step_off and _rider.has_method("reset_motion"):
			_rider.call("reset_motion", Transform3D(Basis(Vector3.UP, _yaw + RIDER_TURN), _board_spot() + Vector3.UP * 0.02))
	var actor := _actor() if is_instance_valid(_game) else null
	if actor != null:
		var nav: Node = actor.get_node_or_null("Navigator")
		if nav != null and str(nav.get("command_owner")).begins_with(OWNER):
			nav.set("face_point", Vector3.INF)
			nav.set("command_pace_target", -1.0)
			nav.call("stay")
			nav.set("command_owner", "")
			nav.set("wander_enabled", true)
		if actor.has_meta("event_placed"): actor.remove_meta("event_placed")
	if is_instance_valid(_game):
		var encounters: Variant = _game.get("encounters")
		var key := ENCOUNTER % int(_state().get("rode_day", -1))
		if is_instance_valid(encounters) and bool((encounters as Node).call("active", key)): (encounters as Node).call("complete", key)
	_grip_free()
	if is_instance_valid(_scooter): _scooter.queue_free()
	_scooter = null
	_show_parked(true)
	_rider = null
	_path = PackedVector3Array()
	_waiting_path = false
	_trick = ""
	_phase = "idle"


func _show_parked(shown: bool) -> void:
	if not is_instance_valid(_parked): return
	for node: Node in _parked.find_children("*", "GeometryInstance3D", true, false):
		(node as GeometryInstance3D).visible = shown
	if _parked is GeometryInstance3D: (_parked as GeometryInstance3D).visible = shown


func _claim(actor: Node3D) -> Node:
	if actor == null: return null
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return null
	if not str(nav.get("command_owner")).begins_with(OWNER):
		nav.call("stay")
		nav.set("command_owner", OWNER + SCOOTALOO)
		nav.set("wander_enabled", false)
	actor.set_meta("event_placed", true)
	return nav


func _ground_at(at: Vector3) -> Vector3:
	var ground: Variant = _ground(at, at.y)
	if ground == null and is_instance_valid(WorldTerrain.instance):
		var h: float = WorldTerrain.instance.height_at(at)
		if is_finite(h): ground = h
	if ground != null: at.y = float(ground)
	return at


func _ground(at: Vector3, near_y: float) -> Variant:
	var world := (_game as Node3D).get_world_3d() if _game is Node3D else get_viewport().get_world_3d()
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, near_y + 2.0, at.z), Vector3(at.x, near_y - 6.0, at.z), 1)
	var exclude: Array[RID] = []
	if is_instance_valid(_rider) and _rider is CollisionObject3D: exclude.append((_rider as CollisionObject3D).get_rid())
	var player: Variant = _game.get("player") if is_instance_valid(_game) else null
	if player is CollisionObject3D: exclude.append((player as CollisionObject3D).get_rid())
	query.exclude = exclude
	var hit := world.direct_space_state.intersect_ray(query)
	return null if hit.is_empty() else (hit.position as Vector3).y


# --- testing -------------------------------------------------------------------------------------------

## Ctrl+Shift+5 (developer tools on: editor runs, or Settings > Updates pressed five times): she
## goes for a ride now, whatever the hour (once more today).
func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	var key := event as InputEventKey
	if key.physical_keycode != KEY_5 or not key.ctrl_pressed or not key.shift_pressed or not DEV.enabled(): return
	print("[scootaloo_scooter] ", debug_ride())


func debug_ride() -> String:
	if _phase != "idle": return "already " + _phase
	if not is_instance_valid(_parked) and not _find_parked(): return "no scooter in the scenery"
	var actor := _actor()
	if actor == null: return "Scootaloo is not loaded"
	_state().erase("rode_day")
	var encounters: Variant = _game.get("encounters")
	var key := ENCOUNTER % _today()
	if is_instance_valid(encounters) and bool((encounters as Node).call("active", key)): (encounters as Node).call("complete", key)
	_start()
	return "Scootaloo goes for a ride"


func debug_home() -> String:
	if _phase != "riding": return "not riding"
	_head_home()
	return "heading home"


func debug_state() -> Dictionary:
	return {"phase": _phase, "scooter": _scooter.global_position if is_instance_valid(_scooter) else null,
		"rider": _rider.global_position if is_instance_valid(_rider) else null, "speed": _speed, "path": _path.size(), "path_i": _path_i,
		"waiting_path": _waiting_path, "trick": _trick, "parked": _parked_home.origin if is_instance_valid(_parked) else null,
		"parked_visible": _parked_visible()}


func _parked_visible() -> bool:
	if not is_instance_valid(_parked): return false
	for node: Node in _parked.find_children("*", "GeometryInstance3D", true, false):
		if (node as GeometryInstance3D).visible: return true
	return false
