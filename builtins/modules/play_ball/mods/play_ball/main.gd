extends Node
## Play Ball (user's idea, 2026-12-01): a game of catch with a pony, with Rainbow Dash's pink star
## ball (the game's own model, built the same way).
##
## Balls lie at spots in town (BALL_HOMES). Anon picks one up and throws it like a snowball
## (desktop: look at it, E / click to pick up, click / Q to throw; VR: grab, swing and let go).
## Ask a pony to play ("want to play catch?") and, if she says yes, she plays: she runs to where his
## throw comes down and heads it straight back to him (user 2026-12-02: a header, not a catch); a throw
## out of her reach she chases once it stops, picks up in her mouth
## then tosses it back (a hoof, magic or a wing flutter, by her kind). A throw that comes near him
## lands in his hand. The game ends when he walks away, says he's done, or leaves the ball lying.
##
## Points (user 2026-12-01): a rally counts the catches in a row, his and hers, before the ball touches
## the ground (or anything else); it shows on screen. Each pony keeps her own best (saved). She gets
## happier as it climbs, cheers at milestones, and a new best is something she knows about.
##
## The pony's yes is read from the conversation director's `reply` / `transcript` signals (the tea
## time pattern). An encounter holds her for the game so her day plans leave her be.

const MOD := "play_ball"
const BALL := preload("res://mods/play_ball/ball.gd")
const HEADER := preload("res://mods/play_ball/header.gd")
const FACTS := preload("res://world/mechanics/facts.gd")
const DEV := preload("res://world/dev_tools.gd")
const FLIGHT := preload("res://player/wing_flight.gd")
const TARGETS := preload("res://world/inventory/grab_targets.gd")
const POP := preload("res://world/population/pony_population_config.gd")

## One ball at each of the user's spots (2026-12-01), each back at its own spot each morning when
## it was left far away. Only with the game's bundled Ponyville Overhaul on (user: "we aren't gonna
## be worrying about the normal map"): without it there are no balls.
const BALL_HOMES := [Vector3(119.0, 0.0, -191.0), Vector3(122.0, 0.0, -269.0), Vector3(-12.0, 0.0, -222.0),
	Vector3(15.0, 0.0, -151.0), Vector3(36.0, 0.0, -43.0)]
const OVERHAUL := "ponyville_overhaul"
const OVERHAUL_MARK := "res://world/towns/ponyville/overhaul_migration.gd"
const HOME_LEFT := 40.0
const FETCH_REACH := 40.0            # a missed ball farther than this from her: she leaves it to Anon
const CHASE_GIVE_UP := 20.0          # seconds chasing a missed ball before she leaves it to Anon
const RESET_HOUR := 6.0
const ACTIVE := 90.0                # beyond this from Anon the ball is not drawn and never simulates

## Anon (desktop).
const HOLD := Transform3D(Basis.IDENTITY, Vector3(0.19, -0.18, -0.42))
const PICK_REACH := 2.6
const PICK_AIM := 0.3               # metres off the look line at the ball
const THROW_SPEED := 10.0
const THROW_LIFT := 3.0
const CATCH_REACH := 1.4            # her throw passing this close to his head lands in his hand
## Anon (VR).
const SWING_SPEED := 1.6
const SAMPLE_SECONDS := 0.1
const VR_CATCH_REACH := 0.45

## The pony.
const CATCH_RADIUS := 0.55          # the ball this close to her head: caught
const REACH_SLACK := 1.2            # metres she can stretch beyond her run
const HOLD_BEFORE_THROW := Vector2(0.9, 1.8)
const MISS := 0.5                   # her throw lands up to this far off his head
const WILD_CHANCE := 0.08           # now and then a throw he has to move for
const WILD := 2.2
const TOO_FAR := 14.0               # farther from him than this she comes closer before throwing
const COME_TO := 6.0
const CLOSE_IN := 2.5                # something between them: she walks this close (round it) first
const MILESTONES := [10, 25, 50, 100]

## The game ends: Anon this far away (for a few seconds), or the ball lying this long.
const LEAVE_DISTANCE := 30.0
const LEAVE_SECONDS := 5.0
const IDLE_SECONDS := 90.0
const NEAR_TALK := 7.0
const ANSWER_WAIT := 120.0

## Words. His: ball or catch with one of PLAY is asking; STOP while playing ends it.
const PLAY := ["play", "toss", "throw", "game", "want to", "wanna", "let's", "lets", "how about", "fancy", "up for", "?"]
const STOP := ["stop playing", "done playing", "that's enough", "thats enough", "let's stop", "lets stop", "game over",
	"i'm done", "im done", "i'm tired", "im tired", "had enough", "i quit", "no more", "enough for now", "let's call it", "lets call it"]
const SAYS_YES := ["of course", "why not", "i'd love", "i would love", "love to", "let's do it", "lets do it", "let's play",
	"lets play", "you're on", "youre on", "sounds fun", "sounds great", "sounds good", "absolutely", "definitely", "certainly",
	"yes", "yeah", "yep", "yup", "sure", "okay", "ok", "alright", "all right", "heck yeah", "game on", "bring it", "catch"]
const SAYS_NO := ["no thanks", "no thank you", "not today", "not right now", "maybe later", "rather not", "can't", "cannot",
	"sorry", "no", "nope", "nah", "i'll pass", "pass"]

var inventory: Node
var _game: Node
var _director: Node
var _ball: BALL                      # the ball in play (the one last picked up, thrown or chased)
var _balls: Array = []               # index into BALL_HOMES -> BALL or null
var _overhaul_on: Variant = null
var _pending := {}                  # pony id -> seconds when Anon asked
## The game: {"id", "key", "phase": "ready"|"chasing"|"catching"|"holding"|"coming", "throw_at", "since",
## "away_for", "idle_for", "milestone"}
var _play := {}
var _rally := 0
var _rally_live := false            # a catch may still count (no touch since the throw)
var _hud: Label3D
var _hud_flash := ""
var _hud_flash_until := 0.0
var _anon_side := ""                # the hand holding the ball ("desktop", "left", "right") or ""
var _track: Array = []
var _clock := 0.0
var _tick := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	for group: String in ["grab_providers", "interaction_hint_sources", "desktop_item_presentations"]: add_to_group(group)
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_physics_process(false)
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_clear()
	_game = game
	inventory = game.get("inventory") as Node
	_listen(game.get("director") as Node)
	set_physics_process(true)


func _on_closed(_node: Node) -> void:
	_clear()
	_game = null
	inventory = null
	set_physics_process(false)


func _exit_tree() -> void:
	_clear()


func _clear() -> void:
	_end_game("closed")
	_listen(null)
	_release_anon()
	for i in _balls.size():
		if is_instance_valid(_balls[i]):
			_save_ball(i)
			(_balls[i] as Node).queue_free()
	_balls = []
	_ball = null
	if is_instance_valid(_hud): _hud.queue_free()
	_hud = null
	_pending = {}


func _state() -> Dictionary:
	return Mods.state(MOD)


func _now() -> float:
	return _clock


# --- the balls in the world -----------------------------------------------------------------------

func _overhaul() -> bool:
	if _overhaul_on == null: _overhaul_on = Mods.is_active(OVERHAUL) or ResourceLoader.exists(OVERHAUL_MARK)
	return bool(_overhaul_on)


## Where ball i lies now: saved, else its home.
func _spot(i: int) -> Vector3:
	var saved: Variant = (_state().get("balls", {}) as Dictionary).get(str(i))
	if saved is Array and (saved as Array).size() == 3: return Vector3(float(saved[0]), float(saved[1]), float(saved[2]))
	return BALL_HOMES[i]


## Each ball exists while Anon is within ACTIVE of it and its ground has loaded; frozen until thrown.
## A lying ball far from Anon goes (its spot is saved) and comes back when he does.
func _keep_balls() -> void:
	if not _overhaul(): return
	var anon := _anon_head()
	if not anon.is_finite(): return
	while _balls.size() < BALL_HOMES.size(): _balls.append(null)
	for i in BALL_HOMES.size():
		var ball: BALL = _balls[i]
		if is_instance_valid(ball):
			if ball.state == "resting" and ball != _ball and anon.distance_to(ball.global_position) > ACTIVE + 10.0:
				_save_ball(i)
				ball.queue_free()
				_balls[i] = null
			continue
		var at := _spot(i)
		if anon.distance_to(at) > ACTIVE: continue
		var ground: Variant = _ground(at)
		if ground == null: continue
		ball = BALL.new()
		ball.name = "PlayBall%d" % i
		ball.set_meta("play_ball_index", i)
		ball.touched.connect(_on_touched)
		_game.add_child(ball)
		ball.global_position = Vector3(at.x, maxf(float(ground) + BALL.RADIUS, at.y if (_state().get("balls", {}) as Dictionary).has(str(i)) else -INF), at.z)
		ball.rest()
		_balls[i] = ball


func _save_ball(i: int) -> void:
	var ball: BALL = _balls[i] if i < _balls.size() else null
	# At world teardown the sphere can already have exited. Its last saved
	# position is still valid. An off-tree global_transform would return zero.
	if not is_instance_valid(ball) or not ball.is_inside_tree(): return
	var at := ball.global_position
	var balls: Dictionary = _state().get("balls", {})
	var row := [snappedf(at.x, 0.01), snappedf(at.y, 0.01), snappedf(at.z, 0.01)]
	if balls.get(str(i)) == row: return
	balls[str(i)] = row
	_state()["balls"] = balls
	Mods.save_changed()


## Each morning a ball left far from its spot goes back there.
func _morning_reset() -> void:
	var day := int(FACTS.clock().day)
	if int(_state().get("reset_day", -1)) == day or float(FACTS.clock().hours) < RESET_HOUR: return
	_state()["reset_day"] = day
	var balls: Dictionary = _state().get("balls", {})
	for i in BALL_HOMES.size():
		var at := _spot(i)
		var home: Vector3 = BALL_HOMES[i]
		if Vector2(at.x - home.x, at.z - home.z).length() < HOME_LEFT: continue
		var ball: BALL = _balls[i] if i < _balls.size() else null
		if is_instance_valid(ball) and (ball.state != "resting" or ball == _ball and not _play.is_empty()): continue
		balls.erase(str(i))
		if is_instance_valid(ball): ball.queue_free()
		if i < _balls.size(): _balls[i] = null
		if ball == _ball: _ball = null
		print("[play_ball] ball %d is back at its spot" % i)
	_state()["balls"] = balls
	Mods.save_changed()


## The ball nearest `at` within `reach` that nobody holds (lying or rolling), or null.
func _nearest_ball(at: Vector3, reach: float) -> BALL:
	var best: BALL = null
	for ball: Variant in _balls:
		if not is_instance_valid(ball) or (ball as BALL).state == "held": continue
		var d := (ball as BALL).global_position.distance_to(at)
		if d < reach:
			reach = d
			best = ball
	return best


# --- every frame ------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_clock += delta
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_tick -= delta
	if _tick <= 0.0:
		_tick = 1.0
		_morning_reset()
		_keep_balls()
		_check_game()
	if not is_instance_valid(_ball): return
	var anon := _anon_head()
	var near := anon.is_finite() and anon.distance_to(_ball.global_position) < ACTIVE
	if not near and _ball.state == "flying": _ball.rest()
	match _ball.state:
		"held":
			if _ball.holder == _player_body(): _carry_anon()
			elif not _play.is_empty() and _ball.holder == _pony(str(_play.id)): _carry_pony(delta)
			else: _ball.rest()
		"flying":
			_watch_flight()
		"resting":
			if _anon_side != "": _release_anon()
	if not _play.is_empty(): _pony_step(delta)
	_update_hud()


# --- Anon holding, throwing, catching -------------------------------------------------------------

func _ui() -> Node:
	return inventory if is_instance_valid(inventory) else null


func _desktop() -> bool:
	var ui := _ui()
	return ui != null and bool(ui.get("_desktop"))


func _camera() -> Camera3D:
	var ui := _ui()
	var camera: Variant = ui.get("camera") if ui != null else null
	return camera as Camera3D if camera is Camera3D and is_instance_valid(camera) else null


func _player_body() -> Node:
	var ui := _ui()
	var body: Variant = ui.get("player_body") if ui != null else null
	return body as Node if body is Node and is_instance_valid(body) else null


func _anon_head() -> Vector3:
	var camera := _camera()
	return camera.global_position if camera != null else Vector3.INF


func _available() -> bool:
	var ui := _ui()
	if ui == null or _camera() == null: return false
	var body := _player_body()
	if body == null or bool(body.get("controls_locked")): return false
	return not (ui.has_method("_quick_blocked") and bool(ui.call("_quick_blocked")))


func _hand_free(side: String) -> bool:
	var ui := _ui()
	return ui != null and not (ui.has_method("hand_busy") and bool(ui.call("hand_busy", side)))


## Into Anon's hand (`side`), from the ground or out of the air.
func _anon_take(side: String) -> bool:
	if not is_instance_valid(_ball) or _anon_side != "" or not _available() or not _hand_free(side): return false
	var caught := _ball.state == "flying"
	var from: Node = _ball.thrower
	_ball.hold(_player_body())
	_anon_side = side
	_track = []
	var ui := _ui()
	if side == "desktop": ui.set_meta("desktop_activity_owner", self)
	else:
		var hand: Variant = (ui.get("hands") as Dictionary).get(side) if ui.get("hands") is Dictionary else null
		if hand is Node and is_instance_valid(hand): (hand as Node).set_meta("play_ball_owner", self)
	if ui.has_method("_claim"): ui.call("_claim", side, true)
	if ui.has_method("_haptic"): ui.call("_haptic", side)
	if caught and from != _player_body(): _caught("anon")
	return true


func _release_anon() -> void:
	if _anon_side == "": return
	var side := _anon_side
	_anon_side = ""
	_track = []
	var ui := _ui()
	if ui == null: return
	if side == "desktop":
		_unclaim_desktop()
		var presentation: Variant = ui.get("desktop_presentation")
		if presentation is Object and is_instance_valid(presentation) and (presentation as Object).has_method("clear_hold_target"): (presentation as Object).call("clear_hold_target", "right")
	else:
		var hand: Variant = (ui.get("hands") as Dictionary).get(side) if ui.get("hands") is Dictionary else null
		if hand is Node and is_instance_valid(hand) and (hand as Node).has_meta("play_ball_owner"): (hand as Node).remove_meta("play_ball_owner")
		if ui.has_method("_claim"): ui.call("_claim", side, false)


func _anon_throw(velocity: Vector3) -> void:
	if not is_instance_valid(_ball) or _anon_side == "": return
	_release_anon()
	_ball.throw(velocity, _player_body())
	_thrown_by("anon")


## Desktop: the hand is ours (the game's activity claim). Let go of the claim, not the ball.
func _unclaim_desktop() -> void:
	var ui := _ui()
	if ui == null: return
	if ui.has_meta("desktop_activity_owner") and ui.get_meta("desktop_activity_owner") == self:
		ui.remove_meta("desktop_activity_owner")
		if ui.has_method("_claim"): ui.call("_claim", "desktop", false)


## Kept in hand through the chat box, the wrist menu, the briefcase and the like (user 2026-12-01:
## Enter and Tab dropped it): those lock his movement, which is not letting go. The ball only drops
## when there is no Anon to hold it, or something else was put in that hand.
func _carry_anon() -> void:
	var ui := _ui()
	if ui == null or _camera() == null or _player_body() == null:
		_anon_throw(Vector3.ZERO)
		return
	if _anon_side == "desktop":
		var claimed: bool = ui.has_meta("desktop_activity_owner") and ui.get_meta("desktop_activity_owner") == self
		if not claimed:
			if (ui.get("held") is Dictionary and (ui.get("held") as Dictionary).has("desktop")):
				_anon_throw(Vector3.ZERO)         # he took an item into that hand
				return
			# Back to ordinary play (menu closed): the hand is the ball's again.
			var other: Variant = ui.get_meta("desktop_activity_owner") if ui.has_meta("desktop_activity_owner") else null
			if not is_instance_valid(other) and not bool(_player_body().get("controls_locked")):
				ui.set_meta("desktop_activity_owner", self)
				if ui.has_method("_claim"): ui.call("_claim", "desktop", true)
		var camera := _camera()
		_ball.global_transform = camera.global_transform * HOLD
		var presentation: Variant = _ui().get("desktop_presentation")
		if presentation is Object and is_instance_valid(presentation) and (presentation as Object).has_method("set_hold_target"):
			(presentation as Object).call("set_hold_target", "right", _ball.global_transform, "hold")
		return
	var sample: Dictionary = _ui().call("hand_sample", _anon_side)
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var palm: Vector3 = sample.get("grip_position", pose.origin)
	if not sample.get("active", false) or not palm.is_finite():
		_anon_throw(Vector3.ZERO)
		return
	_ball.global_position = palm
	_track.append([Time.get_ticks_usec() * 0.000001, palm])
	if _track.size() > 10: _track.pop_front()
	if float(sample.get("grip", 0.0)) < 0.25:
		var v := _velocity()
		_anon_throw((v * 1.15).limit_length(22.0) if v.length() > SWING_SPEED else v)


func _velocity() -> Vector3:
	if _track.size() < 2: return Vector3.ZERO
	var last: Array = _track[-1]
	var first: Array = _track[0]
	for s: Array in _track:
		if float(last[0]) - float(s[0]) <= SAMPLE_SECONDS:
			first = s
			break
	var dt := float(last[0]) - float(first[0])
	return Vector3.ZERO if dt < 0.008 else ((last[1] as Vector3) - (first[1] as Vector3)) / dt


## Desktop: the ball looked at within reach, lying or still rolling (user 2026-12-01: no waiting for it to stop), or null.
func _looked_at_ball() -> BALL:
	if not _desktop(): return null
	var camera := _camera()
	if camera == null: return null
	var ahead := -camera.global_basis.z
	for ball: Variant in _balls:
		if not is_instance_valid(ball) or (ball as BALL).state == "held": continue
		var to := (ball as BALL).global_position - camera.global_position
		if to.length() > PICK_REACH: continue
		var along := to.dot(ahead)
		if along > 0.0 and (to - ahead * along).length() < PICK_AIM: return ball
	return null


## This ball is now the one in play.
func _use(ball: BALL) -> void:
	if ball != null: _ball = ball


func _input(event: InputEvent) -> void:
	if _anon_side != "desktop" or not _desktop() or not _available(): return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or FLIGHT.reserves_mouse(event, _player_body()): return
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return
	var camera := _camera()
	var aim := -camera.global_basis.z * THROW_SPEED + Vector3.UP * THROW_LIFT
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_Q:
			_anon_throw(aim if not event.shift_pressed else Vector3.ZERO)
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_E:
			_anon_throw(Vector3.ZERO)          # put it down
			get_viewport().set_input_as_handled()
		elif event.physical_keycode == KEY_G or event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_5:
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		if event.pressed: _anon_throw(aim)
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_9 \
			and event.ctrl_pressed and event.shift_pressed and DEV.enabled():
		print("[play_ball] ", debug_play())
		return
	if not _desktop() or _anon_side != "" or not _available(): return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or FLIGHT.reserves_mouse(event, _player_body()): return
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	pressed = pressed or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E)
	if not pressed: return
	var looked := _looked_at_ball()
	if looked == null or not _hand_free("desktop"): return
	_use(looked)
	if _anon_take("desktop"): get_viewport().set_input_as_handled()


func interaction_hint() -> Dictionary:
	if not _desktop() or not _available(): return {}
	if _anon_side == "desktop" and is_instance_valid(_ball):
		return {"target": _ball, "point": _ball.global_position, "text": "Click / Q · Throw the ball   E · Put it down", "outline": null}
	var looked := _looked_at_ball()
	if looked != null and _anon_side == "" and _hand_free("desktop"):
		return {"target": looked, "point": looked.global_position, "text": "Click / E · Pick up the ball", "outline": null}
	return {}


func item_presentation() -> Dictionary:
	if _anon_side != "desktop" or not is_instance_valid(_ball): return {}
	return {"action": "hold", "held": _ball, "target": _ball, "point": _ball.global_position, "helper": false, "progress": 0.0}


## A menu (Tab, I, U, J, pause, save...) asks the hand back: the claim goes, the ball stays in hand
## (re-claimed when the menu closes, dropped only if he takes an item into that hand).
func cancel_desktop_activity() -> void:
	if _anon_side == "desktop": _unclaim_desktop()


## VR: a free hand near the lying ball.
func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if _desktop() or _anon_side != "" or not _available() or not _hand_free(side): return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var palm: Vector3 = sample.get("grip_position", pose.origin)
	if not sample.get("active", false) or not palm.is_finite(): return {}
	var ball := _nearest_ball(palm, TARGETS.REACH + BALL.RADIUS)
	if ball == null: return {}
	var d := palm.distance_to(ball.global_position) - BALL.RADIUS
	return {"target": ball, "point": ball.global_position, "distance": maxf(d, 0.0), "text": side.capitalize() + " grip · Pick up the ball"}


func grab_take(side: String, offer: Dictionary, _sample: Dictionary) -> bool:
	var target: Variant = offer.get("target")
	if not is_instance_valid(target) or not _balls.has(target): return false
	_use(target as BALL)
	return _anon_take(side)


# --- in the air ------------------------------------------------------------------------------------

func _watch_flight() -> void:
	# Her throw near his head (desktop) or a free hand (VR) lands in his hand.
	if _ball.thrower != _player_body() and _anon_side == "":
		if _desktop():
			var head := _anon_head()
			if head.is_finite() and head.distance_to(_ball.global_position) < CATCH_REACH: _anon_take("desktop")
		else:
			for side: String in ["right", "left"]:
				if not _hand_free(side): continue
				var sample: Dictionary = _ui().call("hand_sample", side)
				var palm: Vector3 = sample.get("grip_position", (sample.get("pose", Transform3D.IDENTITY) as Transform3D).origin)
				if sample.get("active", false) and palm.is_finite() and palm.distance_to(_ball.global_position) < VR_CATCH_REACH:
					_anon_take(side)
					break
	if _ball.state != "flying" or _play.is_empty(): return
	var actor := _pony(str(_play.id))
	if actor == null or _ball.thrower == actor: return
	if _head(actor).distance_to(_ball.global_position) < CATCH_RADIUS * _size(actor): _pony_header(actor)


## Something touched the flying ball: her (a catch) or anything else (the rally is over).
func _on_touched(ball_node: Node, body: Node) -> void:
	if ball_node != _ball or not is_instance_valid(_ball) or _ball.state != "flying": return
	if not _play.is_empty():
		var actor := _pony(str(_play.id))
		if actor != null and body != null and _ball.thrower != actor and (body == actor or actor.is_ancestor_of(body)):
			_pony_header(actor)
			return
	if body != null and body == _player_body() and _ball.thrower != body and _anon_take("desktop" if _desktop() else "right"): return
	if _rally_live: print("[play_ball] the ball touched ", body.get_path() if body != null and body.is_inside_tree() else "the ground")
	_dropped()


func _thrown_by(who: String) -> void:
	_rally_live = true
	if _play.is_empty() or who != "anon": return
	var actor := _pony(str(_play.id))
	if actor == null: return
	_play.idle_for = 0.0
	# Where does it come down to her head height, and can she get there in time?
	var plan := _intercept(actor)
	if plan.is_empty():
		_play.phase = "chasing"
		return
	_play.phase = "catching"
	var nav := _nav(actor)
	if nav != null:
		var spot: Vector3 = plan.at
		var flat := Vector3(spot.x - actor.global_position.x, 0.0, spot.z - actor.global_position.z)
		if flat.length() > 0.6:
			_run_to(nav, Vector3(spot.x, actor.global_position.y, spot.z) - flat.normalized() * 0.3 * _size(actor), "trot")
			_hurry(nav, actor)


## Her catch: the ball's path stepped forward until it comes down to her head height; {} if she
## cannot run there before it does.
func _intercept(actor: Node3D) -> Dictionary:
	var p := _ball.global_position
	var v := _ball.linear_velocity
	var head_up := _head(actor).y - actor.global_position.y
	var step := 1.0 / 30.0
	var speed := _run_speed(actor)
	var t := 0.0
	while t < 4.0:
		v += Vector3.DOWN * 9.8 * step
		p += v * step
		t += step
		var ground: Variant = _ground_quick(p)
		var floor_y: float = float(ground) if ground != null else actor.global_position.y
		if v.y < 0.0 and p.y <= floor_y + head_up:
			var dist := Vector2(p.x - actor.global_position.x, p.z - actor.global_position.z).length()
			if dist <= speed * maxf(t - 0.25, 0.0) + REACH_SLACK * _size(actor): return {"at": p, "time": t}
			return {}
	return {}


func _pony_catch(actor: Node3D) -> void:
	_ball.hold(actor)
	_play.erase("chase_since")
	_play.phase = "holding"
	_play.throw_at = _clock + _rng.randf_range(HOLD_BEFORE_THROW.x, HOLD_BEFORE_THROW.y)
	var nav := _nav(actor)
	if nav != null:
		nav.call("stay")
		nav.set("command_pace_target", -1.0)
	_caught("pony")


func _caught(who: String) -> void:
	if not _rally_live:
		return
	_rally_live = false
	_rally += 1
	if _play.is_empty(): return
	var actor := _pony(str(_play.id))
	if actor == null: return
	var expressions: Variant = actor.get("expressions")
	if _rally >= 3 and expressions is Object and (expressions as Object).has_method("set_mood"): (expressions as Object).call("set_mood", "happy")
	if _rally in MILESTONES:
		_flash("%d in a row!" % _rally)
		if actor.has_method("gesture"): actor.call("gesture", "excited")
		print("[play_ball] milestone %d with %s (%s caught it)" % [_rally, _play.id, who])


## The ball touched the ground (or a wall, a tree, another pony): the rally is over.
func _dropped() -> void:
	if not _rally_live and _rally == 0: return
	_rally_live = false
	var count := _rally
	_rally = 0
	if _play.is_empty() or count == 0:
		return
	var id := str(_play.id)
	var bests: Dictionary = _state().get("best", {})
	var best := int(bests.get(id, 0))
	if count > best:
		bests[id] = count
		_state()["best"] = bests
		Mods.save_changed()
		_flash("New best: %d in a row!" % count)
		print("[play_ball] new best with %s: %d" % [id, count])
		if count >= 5: _tell(id, ("You and Anon just set a new record with the pink star ball, his throws and your headers: %d in a row " +
			"before it hit the ground (your best before was %d). React briefly in character, excited.") % [count, best])
	else:
		_flash("Dropped! %d in a row" % count)


# --- the pony's side --------------------------------------------------------------------------------

func _pony_step(_delta: float) -> void:
	var actor := _pony(str(_play.id))
	if actor == null:
		_end_game("she left")
		return
	var nav := _nav(actor)
	if nav == null: return
	var anon := _anon_head()
	match str(_play.phase):
		"ready", "coming":
			if anon.is_finite(): nav.set("face_point", anon)
			if str(_play.phase) == "coming" and not bool(nav.get("_has_target")): _play.phase = "ready"
		"catching":
			if is_instance_valid(_ball) and _ball.state == "resting": _play.phase = "chasing"
		"chasing":
			if not _play.has("chase_since"): _play.chase_since = _clock
			# Out of her reach (rolled indoors, onto a roof, far off): she gives up and Anon fetches it.
			if not is_instance_valid(_ball) or _ball.global_position.distance_to(actor.global_position) > FETCH_REACH \
					or _clock - float(_play.chase_since) > CHASE_GIVE_UP:
				_play.erase("chase_since")
				_play.phase = "ready"
				nav.call("stay")
				nav.set("command_pace_target", -1.0)
				_flash("%s can't get to the ball. Go fetch it!" % POP.pony_name(str(_play.id)))
				return
			if _ball.state == "resting":
				var to := _ball.global_position
				var gap := Vector2(to.x - actor.global_position.x, to.z - actor.global_position.z).length()
				if gap < 0.7 * _size(actor) + 0.3:
					_pony_catch(actor)       # picked up (no rally: it touched the ground)
				elif not bool(nav.get("_has_target")) or (nav.get("target") as Vector3).distance_to(to) > 1.0:
					_run_to(nav, to, "trot")
					_hurry(nav, actor)
			elif _ball.state == "held": _play.phase = "ready"
		"holding":
			if anon.is_finite(): nav.set("face_point", anon)
			if _clock < float(_play.throw_at): return
			var blocked := anon.is_finite() and not _clear_throw(actor, anon)
			if anon.is_finite() and (blocked or actor.global_position.distance_to(anon) > TOO_FAR):
				var toward := (actor.global_position - anon)
				toward.y = 0.0
				var spot := Vector3(anon.x, actor.global_position.y, anon.z) + toward.normalized() * (CLOSE_IN if blocked else COME_TO)
				if not bool(nav.get("_has_target")) or (nav.get("target") as Vector3).distance_to(spot) > 2.0: _run_to(nav, spot, "walk")
				return
			if bool(nav.get("_has_target")): nav.call("stay")
			_pony_throw(actor)


## Holds the ball at her mouth (a little in front of her head).
func _carry_pony(_delta: float) -> void:
	var actor := _pony(str(_play.id))
	if actor == null: return
	_ball.global_position = _head(actor) - actor.global_basis.z.normalized() * 0.14 * _size(actor) + Vector3.DOWN * 0.08 * _size(actor)


## A lob from the ball to Anon's head, a little off (now and then a lot).
func _lob_to_anon(from: Vector3) -> Vector3:
	var anon := _anon_head()
	var aim := anon + Vector3.DOWN * 0.15
	var off := MISS
	if _rng.randf() < WILD_CHANCE: off = WILD
	var turn := _rng.randf() * TAU
	aim += Vector3(cos(turn), 0.0, sin(turn)) * _rng.randf_range(0.0, off)
	var flat := Vector3(aim.x - from.x, 0.0, aim.z - from.z)
	var t := clampf(flat.length() / 8.0, 0.5, 1.4)
	return flat / t + Vector3.UP * ((aim.y - from.y) / t + 0.5 * 9.8 * t)


## Her header (user 2026-12-02: "bounce it off her head instead" of catching): his throw reaching her
## head bounces straight back to him with a quick upward nod (header.gd). It counts like a catch.
func _pony_header(actor: Node3D) -> void:
	var anon := _anon_head()
	if not anon.is_finite():
		_pony_catch(actor)
		return
	_caught("pony")
	var skeleton: Variant = actor.get("skeleton")
	if skeleton is Skeleton3D:
		var nod := HEADER.new()
		nod.name = "PlayBallHeader"
		(skeleton as Skeleton3D).add_child(nod)
		nod.setup(skeleton as Skeleton3D)
	var nav := _nav(actor)
	if nav != null:
		nav.call("stay")
		nav.set("command_pace_target", -1.0)
	_play.erase("chase_since")
	_ball.throw(_lob_to_anon(_ball.global_position), actor)
	_thrown_by("pony")
	_play.phase = "ready"


func _pony_throw(actor: Node3D) -> void:
	var anon := _anon_head()
	if not anon.is_finite(): return
	var velocity := _lob_to_anon(_ball.global_position)
	match _kind(actor):
		"unicorn": actor.call("gesture", "magic")
		"pegasus": actor.call("gesture", "wings:flutter")
		_: actor.call("gesture", "hoofraise")
	_ball.throw(velocity, actor)
	_thrown_by("pony")
	_play.phase = "ready"


func _kind(actor: Node3D) -> String:
	var identity: Variant = actor.get("identity")
	if identity == null: return "earth"
	if (identity as Object).has_method("has_horn") and bool((identity as Object).call("has_horn")): return "unicorn"
	if (identity as Object).has_method("has_wings") and bool((identity as Object).call("has_wings")): return "pegasus"
	return "earth"


func _head(actor: Node3D) -> Vector3:
	var skeleton: Variant = actor.get("skeleton")
	if skeleton is Skeleton3D:
		var bone := (skeleton as Skeleton3D).find_bone("pony_head")
		if bone >= 0: return ((skeleton as Skeleton3D).global_transform * (skeleton as Skeleton3D).get_bone_global_pose(bone)).origin
	return actor.global_position + Vector3.UP * 1.0 * _size(actor)


## Her size against a grown mare (a filly about 0.6).
func _size(actor: Node3D) -> float:
	var up := _head_raw_height(actor)
	return clampf(up / 1.0, 0.5, 1.6)


func _head_raw_height(actor: Node3D) -> float:
	var skeleton: Variant = actor.get("skeleton")
	if skeleton is Skeleton3D:
		var bone := (skeleton as Skeleton3D).find_bone("pony_head")
		if bone >= 0: return ((skeleton as Skeleton3D).global_transform * (skeleton as Skeleton3D).get_bone_global_pose(bone)).origin.y - actor.global_position.y
	return 1.0


func _run_speed(actor: Node3D) -> float:
	var profile: Variant = actor.get("profile")
	var trot: Variant = (profile as Object).get("trot_speed") if profile is Object else null
	return (trot as Vector2).y if trot is Vector2 else 3.0


## Off at once: the navigator's moving-goal command crosses ground it already knows straight away,
## where a plain go_to waits for its whole route (seconds; too late for a catch).
func _run_to(nav: Node, to: Vector3, pace: String) -> void:
	if nav.has_method("command_destination"): nav.call("command_destination", to, pace, true)
	else: nav.call("go_to", to, 0 if pace == "trot" else 1)


func _hurry(nav: Node, actor: Node3D) -> void:
	nav.set("command_pace_target", _run_speed(actor))


func _nav(actor: Node3D) -> Node:
	return actor.get_node_or_null("Navigator") if actor != null else null


# --- starting and ending a game ---------------------------------------------------------------------

func _listen(director: Node) -> void:
	if is_instance_valid(_director):
		if _director.is_connected("transcript", _on_transcript): _director.disconnect("transcript", _on_transcript)
		if _director.is_connected("reply", _on_reply): _director.disconnect("reply", _on_reply)
	_director = director if is_instance_valid(director) and director.has_signal("transcript") and director.has_signal("reply") else null
	if _director != null:
		_director.connect("transcript", _on_transcript)
		_director.connect("reply", _on_reply)


func _on_transcript(text: String) -> void:
	call_deferred("_heard", text)


func _heard(text: String) -> void:
	if not is_instance_valid(_director): return
	var id := str(_director.get("_current"))
	if id.is_empty() or not _near_anon(id): return
	var words := _clean(text)
	if not _play.is_empty() and str(_play.id) == id:
		if _has_any(words, STOP): _end_game("Anon is done")
		return
	# Only with a ball in his hands (user 2026-12-01: she plays only if he actually has one).
	if _anon_side != "" and ((" ball " in words) or (" catch " in words)) and _has_any(words, PLAY):
		_pending[id] = _clock
		print("[play_ball] Anon asked %s to play ball: %s" % [id, text.left(70)])


func _on_reply(id: String, text: String) -> void:
	if not _pending.has(id): return
	if _clock - float(_pending[id]) > ANSWER_WAIT:
		_pending.erase(id)
		return
	var words := _clean(text)
	var answer := ""
	for phrase: String in SAYS_YES:
		if (" %s " % phrase) in words:
			answer = "yes"
			break
	if answer == "":
		for phrase: String in SAYS_NO:
			if (" %s " % phrase) in words:
				answer = "no"
				break
	if answer == "no":
		_pending.erase(id)
		return
	if answer == "yes" or (" ball " in words) or (" catch " in words):
		_pending.erase(id)
		_start_game(id)


func _start_game(id: String) -> void:
	if not _play.is_empty():
		if str(_play.id) == id: return
		_end_game("another pony")
	var actor := _pony(id)
	if actor == null: return
	if _anon_side == "" or not is_instance_valid(_ball):
		print("[play_ball] no game with %s: Anon has no ball in his hands" % id)
		return
	var n := int(_state().get("games", 0)) + 1
	_state()["games"] = n
	Mods.save_changed()
	var key := "play_ball:%s:%d" % [id, n]
	var best := int((_state().get("best", {}) as Dictionary).get(id, 0))
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters):
		(encounters as Node).call("begin", key, {
			"title": "playing catch with Anon", "place": "outside",
			"participants": [id], "movers": {id: [MOD + ":"]}, "hold": true,
			"knows": {id: ["You're playing catch with Anon with a pink ball with stars on it, he throws it and you bounce it back to him off your head (a header), counting how many you two keep going in a row before it touches the ground. Your best together so far is %d." % best]},
			"commitment": {id: "Play ball with Anon until he's done: bounce his throws back to him off your head."},
			"allowed": "You play catch; you can chat while you play.", "beats": []})
	var nav := _nav(actor)
	if nav != null:
		nav.call("stay")
		nav.set("command_owner", MOD + ":" + id)
		nav.set("wander_enabled", false)
	actor.set_meta("event_placed", true)
	_play = {"id": id, "key": key, "phase": "ready", "throw_at": 0.0, "since": _clock, "away_for": 0.0, "idle_for": 0.0}
	_rally = 0
	_rally_live = false
	_flash("Playing catch with %s!" % POP.pony_name(id))
	print("[play_ball] game with %s (best %d)" % [id, best])


func _end_game(why: String) -> void:
	if _play.is_empty(): return
	var id := str(_play.id)
	var actor := _pony(id)
	if actor != null:
		var nav := _nav(actor)
		if nav != null and str(nav.get("command_owner")).begins_with(MOD + ":"):
			nav.set("face_point", Vector3.INF)
			nav.set("command_pace_target", -1.0)
			nav.call("stay")
			nav.set("command_owner", "")
			nav.set("wander_enabled", true)
		if actor.has_meta("event_placed"): actor.remove_meta("event_placed")
	if is_instance_valid(_ball) and _ball.state == "held" and _ball.holder == actor:
		_ball.throw(Vector3.ZERO, actor)        # she drops it
	var encounters: Variant = _game.get("encounters") if is_instance_valid(_game) else null
	if is_instance_valid(encounters) and bool((encounters as Node).call("active", str(_play.key))): (encounters as Node).call("complete", str(_play.key))
	print("[play_ball] game with %s over (%s)" % [id, why])
	_play = {}
	_rally = 0
	_rally_live = false


## Once a second: the game ends when Anon walks off, the ball is left lying, or she is gone.
func _check_game() -> void:
	for i in _balls.size():
		if is_instance_valid(_balls[i]) and (_balls[i] as BALL).state == "resting": _save_ball(i)
	for id: String in _pending.keys():
		if _clock - float(_pending[id]) > ANSWER_WAIT: _pending.erase(id)
	if _play.is_empty(): return
	var actor := _pony(str(_play.id))
	if actor == null or bool(actor.get("sleeping")):
		_end_game("she left")
		return
	var anon := _anon_head()
	if not anon.is_finite() or anon.distance_to(actor.global_position) > LEAVE_DISTANCE: _play.away_for = float(_play.away_for) + 1.0
	else: _play.away_for = 0.0
	if float(_play.away_for) >= LEAVE_SECONDS:
		_end_game("Anon walked away")
		return
	var lying := is_instance_valid(_ball) and _ball.state == "resting" and str(_play.phase) != "chasing"
	_play.idle_for = float(_play.idle_for) + 1.0 if lying or not is_instance_valid(_ball) else 0.0
	if float(_play.idle_for) >= IDLE_SECONDS: _end_game("the ball was left lying")


# --- on screen ---------------------------------------------------------------------------------------

func _flash(text: String) -> void:
	_hud_flash = text
	_hud_flash_until = _clock + 3.0


func _update_hud() -> void:
	var camera := _camera()
	var show := not _play.is_empty() or _clock < _hud_flash_until
	if not show or camera == null:
		if is_instance_valid(_hud): _hud.visible = false
		return
	if not is_instance_valid(_hud) or _hud.get_parent() != camera:
		if is_instance_valid(_hud): _hud.queue_free()
		_hud = Label3D.new()
		_hud.name = "PlayBallScore"
		_hud.pixel_size = 0.0011
		_hud.font_size = 40
		_hud.outline_size = 10
		_hud.no_depth_test = true
		_hud.render_priority = 10
		_hud.modulate = Color(1, 1, 1, 0.95)
		camera.add_child(_hud)
		_hud.position = Vector3(0.0, 0.36, -1.0)
	_hud.visible = true
	var lines: PackedStringArray = []
	if not _play.is_empty():
		var id := str(_play.id)
		lines.append("In a row: %d   (best with %s: %d)" % [_rally, POP.pony_name(id), int((_state().get("best", {}) as Dictionary).get(id, 0))])
	if _clock < _hud_flash_until: lines.append(_hud_flash)
	_hud.text = "\n".join(lines)


# --- helpers ------------------------------------------------------------------------------------------

func _pony(id: String) -> Node3D:
	var population: Variant = _game.get("population") if is_instance_valid(_game) else null
	if not is_instance_valid(population): return null
	var live: Variant = (population as Node).get("live")
	var row: Variant = (live as Dictionary).get(id) if live is Dictionary else null
	var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
	return actor as Node3D if is_instance_valid(actor) and actor is Node3D and (actor as Node3D).is_inside_tree() else null


func _near_anon(id: String) -> bool:
	var actor := _pony(id)
	var anon := _anon_head()
	return actor != null and anon.is_finite() and anon.distance_to(actor.global_position) <= NEAR_TALK


func _tell(id: String, event: String) -> void:
	if is_instance_valid(_director) and _director.has_method("_on_physical_reaction"):
		_director.call("_on_physical_reaction", "contact", id, false, event)


## Where a ball lies: the top of whatever solid is there (a path, a plaza), down from 0.8 m above the
## terrain; null while nothing there has collision yet.
func _ground(at: Vector3) -> Variant:
	if not is_instance_valid(WorldTerrain.instance): return null
	var h: float = WorldTerrain.instance.height_at(at)
	if not is_finite(h): return null
	var world := (_game as Node3D).get_world_3d() if _game is Node3D else get_viewport().get_world_3d()
	var hit := world.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(at.x, h + 0.8, at.z), Vector3(at.x, h - 2.0, at.z), 1))
	return null if hit.is_empty() else (hit.position as Vector3).y


## Terrain only (the catch planner, many points a throw).
func _ground_quick(at: Vector3) -> Variant:
	if not is_instance_valid(WorldTerrain.instance): return null
	var h: float = WorldTerrain.instance.height_at(at)
	return h if is_finite(h) else null


static func _clean(text: String) -> String:
	var clean := ""
	for character in text.to_lower().replace("’", "'"):
		clean += character if (character >= "a" and character <= "z") or character == "'" or character == "?" else " "
	return " " + " ".join(clean.replace("?", " ? ").split(" ", false)) + " "


static func _has_any(words: String, phrases: Array) -> bool:
	for phrase: String in phrases:
		if (" %s " % phrase) in words: return true
	return false


# --- testing ------------------------------------------------------------------------------------------

## Ctrl+Shift+9 (developer tools on): a game with the nearest pony now, no asking.
func debug_play(id := "") -> String:
	if id.is_empty():
		var anon := _anon_head()
		var best := INF
		var population: Variant = _game.get("population") if is_instance_valid(_game) else null
		var live: Variant = (population as Node).get("live") if is_instance_valid(population) else null
		if live is Dictionary and anon.is_finite():
			for pid: String in live:
				var actor := _pony(pid)
				if actor == null: continue
				var d := actor.global_position.distance_to(anon)
				if d < best:
					best = d
					id = pid
	if id.is_empty(): return "no pony near"
	_start_game(id)
	return "playing catch with " + id if not _play.is_empty() else "no game (Anon has no ball in his hands?)"


func debug_ball_here() -> String:
	var anon := _anon_head()
	if not anon.is_finite(): return "no Anon"
	var balls: Dictionary = _state().get("balls", {})
	balls["0"] = [anon.x + 1.5, anon.y - 10.0, anon.z]
	_state()["balls"] = balls
	if _balls.size() > 0 and is_instance_valid(_balls[0]):
		if _ball == _balls[0]: _ball = null
		(_balls[0] as Node).queue_free()
		_balls[0] = null
	_keep_balls()
	return "ball beside Anon"


func debug_state() -> Dictionary:
	return {"play": _play, "rally": _rally, "live": _rally_live, "anon_side": _anon_side,
		"ball": _ball.global_position if is_instance_valid(_ball) else null, "ball_state": _ball.state if is_instance_valid(_ball) else "",
		"best": _state().get("best", {})}


## Tests: the lying ball nearest Anon into his (desktop) hand.
func debug_take() -> String:
	var anon := _anon_head()
	var ball := _nearest_ball(anon, 6.0)
	if ball == null: return "no ball within 6 m"
	_use(ball)
	return "took it" if _anon_take("desktop") else "could not take it"


## Tests: Anon throws the held ball so it comes down at head height over (x, z), `height` up.
func debug_throw(x: float, z: float, height := 1.0) -> String:
	if _anon_side == "" or not is_instance_valid(_ball): return "not holding a ball"
	var from := _ball.global_position
	var g: Variant = _ground_quick(Vector3(x, from.y, z))
	var aim := Vector3(x, (float(g) if g != null else from.y - 1.5) + height, z)
	var flat := Vector3(aim.x - from.x, 0.0, aim.z - from.z)
	var t := clampf(flat.length() / 8.0, 0.5, 1.4)
	_anon_throw(flat / t + Vector3.UP * ((aim.y - from.y) / t + 0.5 * 9.8 * t))
	return "thrown, %.1f s flight" % t


## Nothing solid (a wall, a house) on the straight line from the ball in her mouth to Anon's head.
func _clear_throw(actor: Node3D, anon: Vector3) -> bool:
	var world := (_game as Node3D).get_world_3d() if _game is Node3D else get_viewport().get_world_3d()
	var from := _ball.global_position if is_instance_valid(_ball) else _head(actor)
	var query := PhysicsRayQueryParameters3D.create(from, anon + Vector3.DOWN * 0.2, 1)
	var exclude: Array[RID] = []
	if actor is CollisionObject3D: exclude.append((actor as CollisionObject3D).get_rid())
	var body := _player_body()
	if body is CollisionObject3D: exclude.append((body as CollisionObject3D).get_rid())
	query.exclude = exclude
	return world.direct_space_state.intersect_ray(query).is_empty()
