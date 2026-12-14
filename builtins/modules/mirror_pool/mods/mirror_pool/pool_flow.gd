extends Node
## Into the mirror pool (Too Many Pinkie Pies; mirror_pool.gd). A pony asked to go in (the AI's
## [approach: mirror_pool]) walks to the rim and on over the edge as if the wall were the floor, and as she
## tips down it the magic flashes and she is gone; in a flash one of her is climbing out over the rim
## elsewhere, onto the grass, and in another flash she is too, from another side: two of her where there
## was one. The flashes hide the moments she goes and comes (the eye fills in the rest;
## anything below the ground is hidden by the ground under the pool's picture anyway). Thrown, carried or
## led in, she sinks in where she is. A copy is a pony of her own (pool_clones.gd: kept with the world
## until she is sent back), registered with the director like any resident, and can go in again; a copy
## is marked on her body (pool_copy_of: the original's id), and her persona tells her what she is.
## Twilight, Starlight and the princesses can send a copy back with the spell from the episode
## (_cast_from_gaze; _spell for the [send_pony] way).
## Taken away while she is on her way in (picked up, put away, the mod switched off or its entry stopped),
## the pool lets her go where she is, at once, and no copy of her is kept.
## While the player types or speaks with "Ponies freeze while I talk or type" on, its steps wait and the
## pony it is moving is held still (_seconds, _still), as the game freezes the ponies round her.
## Her legs walk as ever (the game's own motion, across the pool, where the ground still is); only her
## body's picture tips over the rim (_tip).

const POOL := preload("res://mods/mirror_pool/mirror_pool.gd")
const ESSENCE := preload("res://world/life/essence.gd")
const OWNER := "mirror_pool:"
## Her day is paused while the pool has her, with this reason (living_world.gd pause_resident).
const PAUSE_REASON := "In the mirror pool"
## Who can cast the spell that sends a copy back (Twilight did, in the episode).
const CASTERS := ["twilight_sparkle", "starlight_glimmer", "celestia", "luna", "cadance"]
## Of them, the princesses reach every copy wherever she is, and send back many at once: the way out when
## the copies have got out of hand. Twilight and Starlight take one copy they can see at a time. A
## caster's copies know the spell as she does (every bit as much her: can_cast, princess), and one can
## cast it on herself (SELF_CAST_LINE).
const PRINCESSES := ["celestia", "luna", "cadance"]

## Her meta on the spot a caster sends a copy to (pool_prompts.gd spell_target): the caster's id.
const SPELL := &"pool_spell"
## A copy's meta on the spot a caster casts at ([look_at: send_back_COPY_ID]: pool_prompts.gd
## send_back_target), her id; the target's key is SEND_BACK_KEY and her id.
const SEND_BACK := &"pool_send_back"
const SEND_BACK_KEY := "send_back_"
## A princess's targets for many at once: every copy of one pony (SEND_BACK_OF, his id; the key
## SEND_BACK_ALL_KEY, "_" and his id), and every copy there is (SEND_BACK_ALL; the key SEND_BACK_ALL_KEY).
const SEND_BACK_OF := &"pool_send_back_of"
const SEND_BACK_ALL := &"pool_send_back_all"
const SEND_BACK_ALL_KEY := "send_back_all"
## The AI's approach is taken over this close to the pool; one that gives up this close counts.
const TAKE_OVER := 2.5
## Walking to the rim, she is there this near the spot she walked to: kept off it (the player or a pony
## standing on it, which the navigator keeps her about 1.2 m from), she goes in at the rim nearest her.
const NEAR_ENOUGH := 2.0
const NEAR := 6.0
## Going in, she is this far past the rim, tipped most of the way down, when the flash takes her; coming
## up, she appears this far inside it, already climbing over.
const HIDE_AT := 0.55
const RISE_FROM := 0.45
## Her picture tips over the rim fully within this much of her walk past it.
const TIP_OVER := 0.7
## The copy comes up this long after she is gone; she comes up this long after that.
const COPY_AFTER := 0.35
const SECOND_AFTER := 0.7
## Out of the pool, she stays by it this long (main.gd _hold_still) before her day goes on (a copy's is
## the schedule of the one she came from, if she has one, else a wander: pool_clones.gd _dress).
const STAY := 120.0
## Coming up, she walks out to this far outside the rim; short of this she is set down there.
const OUT := 1.2
const STEP_OUT := 0.6
## A way out with somepony (or the player) this close to where it ends is not taken.
const CLEAR := 1.2
## Let go of over the water this recently (ms), she was dropped in.
const DROPPED_MS := 1500
## Thrown in, the two of her come flying back out at the speed she went in, from this far
## inside the rim, either side of the way she was going, up and out onto the grass; at least FLY_MIN so
## they clear the rim.
const FLY_FROM := 0.8
const FLY_SPREAD := 0.6
const FLY_MIN := 4.5
const FLY_MAX := 12.0
const POOL_LORE := "Anon has a mirror pool, which folds up into his briefcase. Set down open on the ground, whoever goes into it comes back out as two of themselves, and the copy stays, every bit as real."
## A pony near the open pool (it is among her targets) is told what it is and how to go in, in her own
## part of the prompt (pool_prompts.gd _durable_context): near it, "the pool" is this one.
const NEAR_POOL_LINE := "THE MIRROR POOL: Anon's mirror pool lies open near you, among your TARGETS as mirror_pool. Whoever goes into it comes back out as two of themselves, and the copy stays, every bit as real. If Anon asks you to jump in, go in or use it, do it: [approach: mirror_pool]."
## What everypony knows of the spell (main.gd _lore). The two notes are world facts, which share a few
## hundred characters among a group (world_context.gd lore_for), each brought in only by its own words;
## one who can cast it is told how in her own part of the prompt instead (CAST_LINE).
const SPELL_LORE := "Twilight Sparkle, Starlight Glimmer and the princesses know the spell Twilight used in Too Many Pinkie Pies, which sends a copy from the mirror pool back into it."
## How a caster casts it, in her own part of the prompt while there are copies (pool_prompts.gd
## _durable_context). Whether she does is hers to decide.
const CAST_LINE := "THE MIRROR POOL SPELL: you know the spell Twilight used in Too Many Pinkie Pies, which sends a copy from the mirror pool back into it. It takes one copy at a time, one you can see: if you are asked to send a copy back and decide to, cast it at her: [look_at: send_back_COPY_ID] (for pinkie_pie_copy_2, [look_at: send_back_pinkie_pie_copy_2]). Each copy you can cast at now is among your TARGETS as send_back_ and her id: within 24 m of you, in plain sight, even carried. It does not work on a pony who is no copy."
## A caster's copy is told she can send herself back too (%s: her id).
const SELF_CAST_LINE := " Being a copy yourself, you can cast it on yourself too: [look_at: send_back_%s]."
## The princesses' (PRINCESSES): any copy wherever she is, every copy of one pony, or every copy there is.
const PRINCESS_CAST_LINE := "THE MIRROR POOL SPELL: you know the spell Twilight used in Too Many Pinkie Pies, which sends a copy from the mirror pool back into it, and you are strong enough to reach every copy wherever she is. If you are asked and decide to, cast it: at one copy, [look_at: send_back_COPY_ID]; at every copy of one pony at once, [look_at: send_back_all_PONY_ID] (for all of Pinkie Pie's, [look_at: send_back_all_pinkie_pie]); at every copy there is, [look_at: send_back_all]. Those you can cast at now are among your TARGETS. It does not work on a pony who is no copy."
## What she is told to react to, coming out (%s: COUNT_LINE once there are more than two of her).
const COPY_LINE := "You just went into Anon's mirror pool and came out as two: you and a new copy of you, every bit as much you.%s React to it, in character, in one or two sentences."
const THROWN_LINE := "Anon just threw you into his mirror pool, and two of you came flying back out of it: you and a new copy of you, every bit as much you.%s React to it, in character, in one or two sentences."
const COUNT_LINE := " Counting every copy of you there is, there are %d of you now."

var mod: Node   # main.gd
var _busy := {}          # character instance id -> her id, while she goes in or comes out
var _approaching := {}   # id -> action id of her approach to the pool
var _watched := {}       # executor instance id -> true
var _hook_left := 0.0
## Character instance id -> how her picture tips: {body, rim (world), along (world, unit: the way she
## walks across the rim), coming_up, base, written}.
var _tips := {}
var _sweep_left := 0.0
var _encounters := {}    # character instance id -> encounter key while the pool has her
var _paused := {}        # id -> whether her day was already paused before the pool took her
var _nav_off := {}       # character instance id -> her navigator, its ticks paused while we walk her
var _held_in := {}       # character instance id -> when she was last seen held over the water


func _ready() -> void:
	# After the bodies (their own pivots are set in their _process): the tip goes on top...
	process_priority = 100
	# ...and comes off again before the game's next steps: some of its pivot writes ease from the pivot as
	# it stands (pony_locomotion.gd _clip_posture_step) and would build on the tip frame after frame.
	get_tree().physics_frame.connect(_lift_tips)
	get_tree().process_frame.connect(_lift_tips)


func _process(delta: float) -> void:
	for key: int in _tips.keys(): _tip(key)
	_sweep_left -= delta
	if _sweep_left <= 0.0:
		_sweep_left = 2.0
		_sweep()
	_hook_left -= delta
	if _hook_left > 0.0: return
	_hook_left = 0.5
	var director: Node = mod.game.get("director") if is_instance_valid(mod.game) else null
	var actions: Variant = director.get("actions") if director != null else null
	if actions == null: return
	for id: String in actions.executors:
		var executor: Object = actions.executors[id]
		if executor == null or _watched.has(executor.get_instance_id()): continue
		_watched[executor.get_instance_id()] = true
		executor.outcome.connect(_on_outcome.bind(id, executor))
	for id: String in _approaching.keys():
		var actor := mod.resident(id) as Node3D
		var pool: Node = mod.nearest_pool(actor.global_position) if actor != null else null
		if pool != null and _flat(actor.global_position, pool.rim_point(pool.angle_toward(actor.global_position))) < TAKE_OVER:
			_approaching.erase(id)
			go_in(actor, pool)


## The AI sent her to the pool ([approach: mirror_pool], or another pony's [send_pony: her, mirror_pool]);
## once she is there, in she goes. "blocked" is not an end: the executor reports passing holds with it.
## Sent by one who knows the spell, to the spot that stands for the pool in her prompt, she is cast on
## instead (_spell).
func _on_outcome(event: Dictionary, id: String, executor: Object) -> void:
	if str(event.get("type", "")) == "look_at":
		if str(event.get("status", "")) == "accepted" and can_cast(id): _cast_from_gaze(event, executor)
		return
	if str(event.get("type", "")) != "approach": return
	var status := str(event.get("status", ""))
	var movement: Dictionary = executor.get("movement")
	var target: Variant = (movement.get("target") as WeakRef).get_ref() if movement.get("target") is WeakRef else null
	if status == "accepted" and str(movement.get("id", "")) == str(event.get("id", "")) and target is Node and (target as Node).has_meta(SPELL):
		_spell.call_deferred(id, executor, movement.duplicate(), target)
		return
	var to_pool := str(movement.get("target_id", "")) == POOL.AI_ID or (target is Node and str((target as Node).get_meta("ai_id", "")) == POOL.AI_ID)
	if status in ["accepted", "running"] and to_pool:
		_approaching[id] = event.get("id")
	elif _approaching.get(id) == event.get("id") and status in ["completed", "failed", "cancelled"]:
		_approaching.erase(id)
		var actor := mod.resident(id) as Node3D
		var pool: Node = mod.nearest_pool(actor.global_position) if actor != null else null
		if pool == null: return
		if status == "completed" or (status == "failed" and _flat(actor.global_position, pool.ground_point()) < NEAR):
			go_in.call_deferred(actor, pool)


## A move to the spot standing for the pool in a caster's prompt (pool_prompts.gd spell_target): her own
## (she was asked to go in herself), she goes in as anypony would; another's, sent by the caster
## (pony_action_coordinator.gd dispatch_pony names the move "call<n>-<caster>-approach"), the spell is
## cast on her: a copy goes back into the pool (pool_clones.gd send_back), anypony else stays as she is.
## Either way the move ends here, told to the caster as the coordinator tells her of any she asked for.
func _spell(id: String, executor: Object, movement: Dictionary, target: Node) -> void:
	if not is_instance_valid(executor) or not is_instance_valid(target): return
	var caster_id := str(target.get_meta(SPELL))
	var actor := executor.get("actor") as Node3D
	var move := str(movement.get("id", ""))
	var current: Dictionary = executor.get("movement")
	var own := id == caster_id
	var cast := not own and move.begins_with("call") and move.ends_with("-%s-approach" % caster_id)
	var copy := cast and bool(mod.clones.is_copy(id))
	# Her own move ends as done (one of hers that failed would have her say so: pony_action_coordinator.gd
	# _tell_player); one she was sent on ends as the spell went.
	if str(current.get("id", "")) == move:
		var done := own or copy
		var why := "Going into the mirror pool" if own else ("Sent back into the mirror pool by the spell" if copy else "The spell does nothing to a pony who is no copy")
		executor.call("_report", current, "completed" if done else "failed", why)
		_submit_cancel(id, move)
	if own:
		var pool: Node = mod.nearest_pool(actor.global_position) if is_instance_valid(actor) else null
		if pool != null: go_in(actor, pool)
		return
	if not cast: return
	if not copy:
		print("[pool] %s's spell on %s: she is no copy" % [caster_id, id])
		return
	mod.send_back(id, target.get_parent() as Node3D)


## A caster's look at a copy's send_back_ target ([look_at: send_back_COPY_ID]; pool_prompts.gd
## send_back_target): the spell, cast on the copy where she is. Nopony has to walk for it (the game
## gives a pony in his arms no walk, so the way through [send_pony] above could not reach her), and the
## game takes a look at once from a pony who is carried too.
func _cast_from_gaze(event: Dictionary, executor: Object) -> void:
	var gaze: Dictionary = executor.get("gaze")
	if str(gaze.get("id", "")) != str(event.get("id", "")): return
	var target: Variant = (gaze.get("target") as WeakRef).get_ref() if gaze.get("target") is WeakRef else null
	var caster: Variant = executor.get("actor")
	if not is_instance_valid(target) or not is_instance_valid(caster): return
	var spot := target as Node
	if spot.has_meta(SEND_BACK):
		var copy_id := str(spot.get_meta(SEND_BACK))
		if mod.clones.is_copy(copy_id): mod.send_back.call_deferred(copy_id, caster)
	elif spot.has_meta(SEND_BACK_OF) or spot.has_meta(SEND_BACK_ALL):
		var of := str(spot.get_meta(SEND_BACK_OF, ""))
		var ids: Array = (mod.clones.rows() as Dictionary).keys().filter(func(id: String) -> bool: return of == "" or mod.clones.original_of(id) == of)
		mod.send_back_group.call_deferred(ids, caster)


## What she is told to react to coming out of the pool, with how many of her there are now when that
## is more than two (a copy going in again makes the third, the fourth...).
func copy_line(id: String, flew: bool) -> String:
	var original: String = mod.clones.original_of(id)
	var mine: int = (mod.clones.rows() as Dictionary).values().filter(func(row: Dictionary) -> bool: return str(row.get("of", "")) == original).size()
	var count := COUNT_LINE % (mine + 1) if mine + 1 > 2 else ""
	return (THROWN_LINE if flew else COPY_LINE) % count


func _submit_cancel(id: String, action_id: String) -> void:
	mod._submit(id, {"id": "eqg-spell-%s-%d" % [id, Time.get_ticks_msec()], "type": "cancel", "action_id": action_id})


## Someone is down in an open pool (mirror_pool.gd, every step she is). Thrown, flying or led in by the
## hoof, she sinks where she is; held in his hands she waits, and dropped in (let go of a moment ago) she
## sinks; walking in on her own (her day, not the pool's) she is let be.
func stepped_in(body: Node3D, pool: Node) -> void:
	var key := body.get_instance_id()
	if _busy.has(key) or body.get("identity") == null: return
	if body.has_method("is_held") and body.is_held():
		_held_in[key] = Time.get_ticks_msec()
		return
	var thrown: Variant = body.get("thrown")
	var flight: Variant = body.get("flight")
	var hoof: Variant = body.get("hoof_hold")
	var pushed: bool = (thrown != null and thrown.has_method("active") and thrown.active()) \
		or (flight != null and flight.has_method("active") and flight.active()) \
		or (hoof != null and hoof.has_method("active") and hoof.active()) \
		or Time.get_ticks_msec() - int(_held_in.get(key, -100000)) < DROPPED_MS
	_held_in.erase(key)
	if pushed: _sink(body, pool)


## Walks her to the rim nearest her, over the edge and down; two of her come up.
func go_in(actor: Node3D, pool: Node) -> void:
	var key := actor.get_instance_id()
	if _busy.has(key) or not is_instance_valid(pool) or not pool.grown: return
	if not mod.clones.room():
		mod.dry()
		return
	_busy[key] = str(actor.identity.id)
	var id := str(actor.identity.id)
	_hold(actor)
	# A hold of hers being cancelled lets go of her navigator a moment later (the executor reports
	# first): steering now would be undone.
	await _seconds(0.5)
	if not is_instance_valid(actor): return
	if not _open(pool): return _release(actor)
	var angle: float = pool.angle_toward(actor.global_position)
	var rim: Vector3 = pool.rim_point(angle)
	var outside: Vector3 = pool.rim_point(angle, POOL.STAND_OFF * pool.scale_factor)
	await _walk_to(actor, outside, 8.0 + 2.0 * _flat(actor.global_position, outside), pool)
	if is_instance_valid(actor) and not _open(pool): return _release(actor)
	if is_instance_valid(actor) and _flat(actor.global_position, outside) <= NEAR_ENOUGH:
		angle = pool.angle_toward(actor.global_position)
		rim = pool.rim_point(angle)
		outside = pool.rim_point(angle, POOL.STAND_OFF * pool.scale_factor)
	if not is_instance_valid(actor) or _flat(actor.global_position, outside) > NEAR_ENOUGH:
		if is_instance_valid(actor):
			var nav: Node = actor.get_node_or_null("Navigator")
			print("[pool] %s did not reach the pool (%.1f m short, navigator %s, owner %s)" % [id, _flat(actor.global_position, outside), nav.State.keys()[nav.state] if nav != null else "-", nav.command_owner if nav != null else "-"])
			_release(actor)
		return
	var along := rim - outside; along.y = 0.0; along = along.normalized()
	await _face(actor, along)
	if not is_instance_valid(actor): return
	if not is_instance_valid(pool) or not pool.grown: return _release(actor)
	print("[pool] %s goes in" % id)
	_tips[key] = {"body": actor, "rim": rim, "along": along, "coming_up": false}
	_come_up_twice(actor, pool, angle)
	await _march(actor, rim, along, HIDE_AT * pool.scale_factor, pool)
	if not is_instance_valid(actor) or not _busy.has(key): return
	if not _open(pool): return _release(actor)
	# Held up on the way over the edge (somepony or the player in her way) she has not gone in: let go
	# where she stands rather than vanish on the grass.
	if (actor.global_position - rim).dot(along) < HIDE_AT * pool.scale_factor - 0.3:
		print("[pool] %s did not get over the edge" % id)
		return _release(actor)
	pool.flash(rim)
	actor.visible = false


## Thrown, dropped or led in: she is gone in a flash where she fell, then the two of her come out (flying,
## thrown in at speed).
func _sink(actor: Node3D, pool: Node) -> void:
	var key := actor.get_instance_id()
	if not mod.clones.room():
		mod.dry()
		return
	_busy[key] = str(actor.identity.id)
	var momentum: Vector3 = actor.velocity if actor is CharacterBody3D else Vector3.ZERO
	var thrown: Variant = actor.get("thrown")
	if thrown != null and thrown.has_method("active") and thrown.active(): thrown.cancel()
	var flight: Variant = actor.get("flight")
	if flight != null and flight.has_method("active") and flight.active(): flight.cancel()
	if actor.has_method("stop"): actor.stop()
	_hold(actor)
	print("[pool] %s falls in (%.1f m/s)" % [str(actor.identity.id), momentum.length()])
	var angle: float = pool.angle_toward(actor.global_position)
	pool.flash(actor.global_position)
	actor.visible = false
	if actor is CharacterBody3D: (actor as CharacterBody3D).velocity = Vector3.ZERO
	_come_up_twice(actor, pool, angle, momentum)


## Once she is gone, a copy of her comes up at one side of the pool, then she comes up at the other; once
## both are out they say what they make of it. Thrown in (`momentum`, her velocity as she hit the water),
## they come flying out instead, either side of the way she was going. Picked up meanwhile, the pool lets
## her out where she is.
func _come_up_twice(actor: Node3D, pool: Node, entry: float, momentum := Vector3.ZERO) -> void:
	# Out of sight first (go_in walks her over the edge; _sink hides her).
	while is_instance_valid(actor) and actor.visible and _busy.has(actor.get_instance_id()): await _seconds(0.05)
	# Let go on the way instead (go_in: held up short of the edge, the pool taken away): nothing comes of it.
	if not is_instance_valid(actor) or not _busy.has(actor.get_instance_id()): return
	await _seconds(COPY_AFTER)
	if not is_instance_valid(actor) or not _busy.has(actor.get_instance_id()): return
	if not is_instance_valid(pool) or not pool.grown: return _release(actor)
	var flying := momentum.length() >= 2.0
	var copy_at := entry + TAU / 3.0
	var own_at := entry - TAU / 3.0
	if flying:
		var heading := Vector3(momentum.x, 0.0, momentum.z)
		var ahead: float = pool.angle_toward((pool.ground_point() as Vector3) + heading.normalized()) if heading.length() > 0.1 else entry + PI
		copy_at = ahead + FLY_SPREAD
		own_at = ahead - FLY_SPREAD
	var copy: Node3D = await mod.clones.make(actor, pool.rim_point(copy_at, -(FLY_FROM if flying else RISE_FROM) * pool.scale_factor))
	# Put away while she was being made: she never comes out of it.
	if copy != null and (not is_instance_valid(pool) or not pool.grown):
		mod.clones.vanish(str(copy.identity.id))
		copy = null
	if copy != null:
		if flying: _fly_out(copy, pool, copy_at, momentum.length())
		else: _come_up(copy, pool, copy_at)
	await _seconds(SECOND_AFTER)
	if not is_instance_valid(actor): return
	if not is_instance_valid(pool) or not pool.grown: return _release(actor)
	if flying: await _fly_out(actor, pool, own_at, momentum.length())
	else: await _come_up(actor, pool, own_at)
	while is_instance_valid(copy) and _busy.has(copy.get_instance_id()): await _seconds(0.25)
	# Only with a copy out: one that could not be made leaves her as she was.
	if is_instance_valid(copy): _react(actor, copy, flying)
	# Whoever watched it, after her own reaction is queued, so she has the first word.
	if is_instance_valid(actor) and is_instance_valid(copy):
		var at: Vector3 = (pool.ground_point() if is_instance_valid(pool) else actor.global_position) + Vector3.UP * 0.6
		mod.witness.saw_copy_made(actor, copy, flying, at)


## Up out of the pool at that angle: in a flash she is there, climbing over the edge, and walks out onto the
## grass, and stays there a while facing the player.
func _come_up(actor: Node3D, pool: Node, angle: float) -> void:
	var key := actor.get_instance_id()
	_busy[key] = str(actor.identity.id)
	_hold(actor)
	_untip(key)   # going in, she was tipped down: the new tip starts from her own pivot
	angle = _way_out(pool, angle)
	var rim: Vector3 = pool.rim_point(angle)
	var along: Vector3 = rim - (pool.ground_point() as Vector3); along.y = 0.0; along = along.normalized()
	var start: Vector3 = pool.rim_point(angle, -RISE_FROM * pool.scale_factor)
	var out: Vector3 = pool.rim_point(angle, OUT * pool.scale_factor)
	if actor.has_method("reset_motion"): actor.reset_motion(Transform3D(Basis.looking_at(along, Vector3.UP), start))
	else: actor.global_position = start
	_tips[key] = {"body": actor, "rim": rim, "along": along, "coming_up": true, "out": out}
	_tip(key)
	pool.flash(rim)
	actor.visible = true
	await _march(actor, rim, along, OUT * pool.scale_factor)
	if is_instance_valid(pool): pool.ripple(rim)
	if not is_instance_valid(actor): return
	# Held up on the way (somepony in the way after all): out onto the grass rather than left standing
	# over the water.
	var at: Vector3 = pool.local_of(actor.global_position) if is_instance_valid(pool) else Vector3.INF
	if at.is_finite() and pool.outline(Vector2(at.x, at.z)) < 0.0:
		print("[pool] %s did not get out by herself" % str(actor.identity.id))
		_put(actor, pool.rim_point(angle, STEP_OUT * pool.scale_factor))
	_out(actor)


## Thrown in: out of the water near the rim at that angle she comes flying, outward and up at `speed`, and
## lands on the grass beyond (the game's own throw, as from his hands: pony_throw.gd launch). Where she
## cannot be thrown (no throw of her own), she comes up as a walker does.
func _fly_out(actor: Node3D, pool: Node, angle: float, speed: float) -> void:
	var key := actor.get_instance_id()
	if not actor.has_method("begin_grab") or not actor.has_method("throw_pony"):
		await _come_up(actor, pool, angle)
		return
	_busy[key] = str(actor.identity.id)
	_hold(actor)
	_untip(key)
	var rim: Vector3 = pool.rim_point(angle)
	var outward: Vector3 = rim - (pool.ground_point() as Vector3); outward.y = 0.0; outward = outward.normalized()
	var from: Vector3 = pool.rim_point(angle, -FLY_FROM * pool.scale_factor)
	if actor.has_method("reset_motion"): actor.reset_motion(Transform3D(Basis.looking_at(outward, Vector3.UP), from))
	else: actor.global_position = from
	# A body just spawned or moved settles a step before it can be thrown (her pose and posture).
	for i in 3: await get_tree().physics_frame
	if not is_instance_valid(actor): return
	if is_instance_valid(pool): pool.flash(from)
	actor.visible = true
	actor.begin_grab("chest", actor.global_position + Vector3.UP * 0.5, actor.global_position + Vector3.UP * 1.6)
	# The pool's throw, not the player's: So Long stays quiet (so_long main.gd MOD_THROW).
	actor.set_meta(&"mod_throw", true)
	var launched: bool = actor.throw_pony((outward + Vector3.UP).normalized() * clampf(speed, FLY_MIN, FLY_MAX))
	actor.remove_meta(&"mod_throw")
	if not launched:
		if actor.has_method("end_interaction"): actor.end_interaction()
		print("[pool] %s could not be thrown out" % str(actor.identity.id))
		if not _open(pool): return _out(actor)   # taken away meanwhile: out where she is
		await _come_up(actor, pool, angle)
		return
	var throw: Variant = actor.get("thrown")   # made by her first throw
	var left := 12.0
	while left > 0.0 and is_instance_valid(actor) and throw != null and throw.active():
		await _seconds(0.2)
		left -= 0.2
	if is_instance_valid(actor): _out(actor)


## Out of the pool: hers again, she faces the player and stays by the pool a while.
func _out(actor: Node3D) -> void:
	_release(actor)
	var camera := get_viewport().get_camera_3d()
	if camera != null: actor.face_direction(camera.global_position - actor.global_position)
	mod._hold_still(str(actor.identity.id), STAY)


## A flow that ended on the way without letting go (she was freed or despawned while it waited: the
## early returns on an invalid actor) lets go here, so her encounter does not hold her when she next
## streams in, and her day goes on. Every two seconds.
func _sweep() -> void:
	var gone: Array = []
	for key: int in _busy.keys() + _encounters.keys():
		if key not in gone and not is_instance_valid(instance_from_id(key)): gone.append(key)
	if gone.is_empty(): return
	var encounters: Node = mod.game.get("encounters") if is_instance_valid(mod.game) else null
	var population: Node = mod._population()
	var core: RefCounted = ESSENCE.core(population) if population != null else null
	for key: int in gone:
		var id := str(_busy.get(key, ""))
		var encounter: Variant = _encounters.get(key)
		for table: Dictionary in [_busy, _encounters, _tips, _nav_off, _held_in]: table.erase(key)
		if encounter != null and encounters != null: encounters.complete(str(encounter))
		if id != "" and _paused.has(id):
			if core != null: core.pause_resident(id, bool(_paused[id]))
			_paused.erase(id)


## At load, what the pool had when the game was saved: its encounters (saved with the world, and only
## this flow ends them) are cancelled, and a pony whose day it paused goes on with it (otherwise
## a pony saved while she was in the pool would stand where she loaded for good).
func clear_leftovers() -> void:
	var game: Node = mod.game
	if not is_instance_valid(game): return
	var encounters: Node = game.get("encounters")
	var context: Node = game.get("world_context")
	var rows: Variant = context.state.get("encounters") if context != null else null
	if encounters != null and rows is Dictionary:
		for key: String in (rows as Dictionary).keys():
			var row: Variant = rows[key]
			if key.begins_with("mirror_pool_") and row is Dictionary and str(row.get("status", "")) == "active":
				encounters.cancel(key, "left over from before the game was saved")
	var population: Node = game.get("population")
	var core: RefCounted = ESSENCE.core(population) if population != null else null
	if core == null: return
	for id: Variant in core.state.residents:
		var resident: Dictionary = core.state.residents[id]
		if bool(resident.get("paused", false)) and str(resident.get("last_reason", "")) == PAUSE_REASON:
			core.pause_resident(str(id), false)


## Her picture tipped about the rim: walking in, the part of her past the edge turns down until she
## walks straight down the wall; coming up, the reverse. The game sets her pivot every frame; when it did
## not this frame (it still holds what we wrote), the tip goes on the pivot it had before.
func _tip(key: int) -> void:
	var tip: Dictionary = _tips[key]
	if not is_instance_valid(tip.body):
		_tips.erase(key)
		return
	var body := tip.body as Node3D
	var pivot := body.get("pivot") as Node3D
	if pivot == null: return
	var along: Vector3 = tip.along
	var past := (body.global_position - (tip.rim as Vector3)).dot(along)
	# How far over the edge she is: walking in, from her middle at the rim to TIP_OVER past it; coming up,
	# from TIP_OVER inside to the rim.
	var over := clampf(past / TIP_OVER, 0.0, 1.0) if not tip.coming_up else clampf(-past / TIP_OVER, 0.0, 1.0)
	var angle := smoothstep(0.0, 1.0, over) * PI * 0.5
	var axis := Vector3.UP.cross(along).normalized() if not tip.coming_up else along.cross(Vector3.UP).normalized()
	var base: Transform3D = pivot.transform
	if tip.has("written") and pivot.transform.is_equal_approx(tip.written): base = tip.base
	tip.base = base
	var turn := Basis(axis, angle)
	var rim: Vector3 = tip.rim
	var about_rim := Transform3D(turn, rim - turn * rim)
	var placed := body.global_transform.affine_inverse() * about_rim * body.global_transform * base
	pivot.transform = placed
	tip.written = placed


## Every tipped pivot back as the game last left it, while it still holds the tip we wrote.
func _lift_tips() -> void:
	for key: int in _tips:
		var tip: Dictionary = _tips[key]
		if not is_instance_valid(tip.body) or not tip.has("written"): continue
		var body := tip.body as Node3D
		var pivot := body.get("pivot") as Node3D
		if pivot != null and pivot.transform.is_equal_approx(tip.written): pivot.transform = tip.base


func _untip(key: int) -> void:
	var tip: Dictionary = _tips.get(key, {})
	_tips.erase(key)
	var body := tip.get("body") as Node3D
	if body == null or not is_instance_valid(body): return
	var pivot := body.get("pivot") as Node3D
	if pivot != null and tip.has("base") and tip.has("written") and pivot.transform.is_equal_approx(tip.written): pivot.transform = tip.base


## For pool_clones.gd: holds a copy for the spell, lets her go, and whether the pool has her now.
func hold(actor: Node3D) -> void:
	_hold(actor)
	if actor.has_method("stop"): actor.stop()


func release(actor: Node3D) -> void:
	_release(actor)


func has_her(actor: Node3D) -> bool:
	return _busy.has(actor.get_instance_id())


## The pool has her: her own hold (main.gd _hold_still, the welcome's) let go, her day paused (as
## Trixie's show pauses hers: a day plan she was moved off retries every frame, and a refused owner
## in a frame refuses everyone else in it, ours too), and an encounter holding her for the pool.
func _hold(actor: Node3D) -> void:
	var key := actor.get_instance_id()
	var id := str(actor.identity.id)
	mod._release_hold(id)
	var population: Node = mod._population()
	var core: RefCounted = ESSENCE.core(population) if population != null else null
	if core != null and not _paused.has(id):
		_paused[id] = bool(ESSENCE.record(population, id).get("paused", false))
		core.pause_resident(id, true, PAUSE_REASON)
	var encounters: Node = mod.game.get("encounters")
	if encounters == null or _encounters.has(key): return
	var encounter := "mirror_pool_%s_%d" % [id, Time.get_ticks_msec()]
	encounters.begin(encounter, {"title": "The mirror pool", "participants": [id], "movers": {id: [OWNER]}, "hold": true})
	_encounters[key] = encounter


## She is hers again: her day goes on.
func _release(actor: Node3D) -> void:
	if not is_instance_valid(actor): return
	var encounter: Variant = _encounters.get(actor.get_instance_id())
	if encounter != null:
		_encounters.erase(actor.get_instance_id())
		var encounters: Node = mod.game.get("encounters")
		if encounters != null: encounters.complete(str(encounter))
	_busy.erase(actor.get_instance_id())
	var id := str(actor.identity.id)
	var population: Node = mod._population()
	var core: RefCounted = ESSENCE.core(population) if population != null else null
	if core != null and _paused.has(id): core.pause_resident(id, bool(_paused[id]))
	_paused.erase(id)
	_untip(actor.get_instance_id())
	_wake_navigator(actor)
	actor.visible = true
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null and str(nav.get("command_owner")).begins_with(OWNER):
		nav.stay(); nav.command_owner = ""


## She says what she makes of it (one request; spoken to after, the family answers in one reply:
## pool_prompts.gd).
func _react(actor: Node3D, copy: Node3D, flew := false) -> void:
	var director: Node = mod.game.get("director")
	if director == null or not is_instance_valid(actor): return
	var id := str(actor.identity.id)
	# A key of its own each time: the director keeps a delivered line under its key, and the same key
	# queued again is taken as already queued (director_intents.gd), so her second trip in went unsaid.
	var key := "mirror_pool_%s_%d" % [id, Time.get_ticks_msec()]
	var actor_ref: WeakRef = weakref(actor)   # held weakly, as pool_witness.gd _remark holds its speaker
	director.queue_generated_intent(id, copy_line(id, flew), key, func() -> bool: return actor_ref.get_ref() != null, Callable(), true, true)


## Over the edge she walks straight on, her heading held: her own legs and the game's motion
## (accept_navigation_motion, as the route follower drives her), not the navigator, whose route turns and
## making way for others turned her on the spot and rolled her over the edge. Until she is `until` past
## `rim` along `along`.
const MARCH_SPEED := 0.9
const TRAVEL := 1      # pony_locomotion.gd / spike.gd NAV_MODE_TRAVEL
const STEP_TURN := 2   # NAV_MODE_STEP_TURN
## With `pool` given (going in), she stops if it is taken away meanwhile.
func _march(actor: Node3D, rim: Vector3, along: Vector3, until: float, pool: Variant = null) -> void:
	var key := actor.get_instance_id()
	var watch := pool != null   # asked now, while it is still there
	_quiet_navigator(actor)
	var profile: Variant = actor.get("profile")
	var speed := minf(MARCH_SPEED, float(profile.max_travel_speed)) if profile is Object and profile.get("max_travel_speed") != null else MARCH_SPEED
	var left := 3.0 + absf(until - (actor.global_position - rim).dot(along)) / speed
	while left > 0.0 and is_instance_valid(actor) and _busy.has(key) and (not watch or _open(pool)):
		if _talk_frozen():
			await _still(actor)
			continue
		if (actor.global_position - rim).dot(along) >= until: break
		actor.accept_navigation_motion(speed, clampf(_heading_error(actor, along) * 3.0, -1.5, 1.5), TRAVEL, speed)
		await get_tree().physics_frame
		left -= get_physics_process_delta_time()
	if not is_instance_valid(actor): return
	if actor.has_method("stop"): actor.stop()
	_wake_navigator(actor)


## Turns her on the spot (stepping) to face `along`, for at most `timeout` seconds.
func _face(actor: Node3D, along: Vector3, timeout := 2.5) -> void:
	var key := actor.get_instance_id()
	_quiet_navigator(actor)
	while timeout > 0.0 and is_instance_valid(actor) and _busy.has(key):
		if _talk_frozen():
			await _still(actor)
			continue
		var error := _heading_error(actor, along)
		if absf(error) < 0.08: break
		actor.accept_navigation_motion(0.0, clampf(error * 3.0, -1.5, 1.5), STEP_TURN, 0.0)
		await get_tree().physics_frame
		timeout -= get_physics_process_delta_time()
	if is_instance_valid(actor): _wake_navigator(actor)


static func _heading_error(actor: Node3D, along: Vector3) -> float:
	var heading := -actor.global_basis.z; heading.y = 0.0
	return heading.signed_angle_to(along, Vector3.UP) if heading.length() > 0.01 else 0.0


## Her navigator stopped, ours, and its ticks paused meanwhile (an idle navigator halts her every tick:
## pony_navigator.gd _halt), so only _march and _face steer her.
func _quiet_navigator(actor: Node3D) -> void:
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return
	nav.stay()
	nav.command_owner = OWNER + str(actor.identity.id)
	if nav.is_physics_processing():
		nav.set_physics_process(false)
		_nav_off[actor.get_instance_id()] = nav


func _wake_navigator(actor: Node3D) -> void:
	var nav: Variant = _nav_off.get(actor.get_instance_id())
	_nav_off.erase(actor.get_instance_id())
	if nav != null and is_instance_valid(nav): (nav as Node).set_physics_process(true)


func _steer(actor: Node3D, point: Vector3) -> void:
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return
	nav.stay()
	nav.command_owner = OWNER + str(actor.identity.id)
	nav.go_to(point, nav.Gait.WALK, false)


## Walks her there; told again if she stands still a while (an executor letting go of her navigator,
## or a route that came to nothing). Gives up after `timeout` seconds.
func _walk_to(actor: Node3D, point: Vector3, timeout: float, pool: Variant = null) -> void:
	var watch := pool != null   # asked now, while it is still there
	_steer(actor, point)
	var left := timeout
	var last := actor.global_position
	var still := 0.0
	var stuck := 0
	while left > 0.0 and is_instance_valid(actor) and _busy.has(actor.get_instance_id()) and (not watch or _open(pool)):
		if _flat(actor.global_position, point) < 0.5: return
		if _talk_frozen():
			await _still(actor)
			if is_instance_valid(actor): last = actor.global_position
			continue
		# A plain timer, not _seconds (which would wait out his talking right here, with her navigator
		# still walking her: the check above is what holds her still).
		await get_tree().create_timer(0.25).timeout
		left -= 0.25
		if not is_instance_valid(actor): return
		still = still + 0.25 if _flat(actor.global_position, last) < 0.05 else 0.0
		last = actor.global_position
		if still >= 1.5:
			stuck += 1
			still = 0.0
			# Told twice and still standing: she cannot turn where she stands (roots, a step); a little
			# way towards the pool, on supported ground, she can.
			if stuck >= 2: _nudge(actor, point)
			_steer(actor, point)


func _nudge(actor: Node3D, toward: Vector3) -> void:
	var step := toward - actor.global_position; step.y = 0.0
	if step.length() >= 0.1: _put(actor, actor.global_position + step.normalized() * minf(0.8, step.length()))


const PLACEMENT := preload("res://world/navigation/roster_placement.gd")
## Sets her down at a point (on supported ground near it).
func _put(actor: Node3D, at: Vector3) -> void:
	if not actor.has_method("reset_motion") or actor.get("profile") == null: return
	var point: Vector3 = PLACEMENT.support(actor.get_world_3d().direct_space_state, at, actor.profile, null, [actor.get_rid()])
	if point.is_finite(): actor.reset_motion(Transform3D(actor.global_basis, point))


## The way out at about that angle that nopony stands in (one standing there holds her in the pool), and
## not where another of her is already coming out; else the angle asked.
func _way_out(pool: Node, angle: float) -> float:
	var others: Array[Vector3] = []
	for character: Variant in mod.game.mares:
		if is_instance_valid(character) and (character as Node3D).visible: others.append((character as Node3D).global_position)
	if mod.game.get("player") != null: others.append((mod.game.player as Node3D).global_position)
	for tip: Dictionary in _tips.values():
		if tip.has("out"): others.append(tip.out)
	for turn: float in [0.0, 0.35, -0.35, 0.7, -0.7, 1.05, -1.05]:
		var out: Vector3 = pool.rim_point(angle + turn, OUT * pool.scale_factor)
		if others.all(func(at: Vector3) -> bool: return _flat(at, out) >= CLEAR * pool.scale_factor): return angle + turn
	return angle


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## She knows the spell: one of CASTERS, or a copy of one.
func can_cast(id: String) -> bool:
	return str(mod.clones.original_of(id)) in CASTERS


## She casts it as a princess does (PRINCESSES, or a copy of one).
func princess(id: String) -> bool:
	return str(mod.clones.original_of(id)) in PRINCESSES


## The pool is still out and open: not picked up, put away, or taken away by the mod switched off.
## Untyped: a freed pool handed to a typed argument is an error itself, and this is asked of freed ones.
static func _open(pool: Variant) -> bool:
	return is_instance_valid(pool) and bool((pool as Object).get("grown"))


## Its entry stopped mid-game (Mods._stop frees it; Settings > Mods stops only an entry without merged
## data, so not this mod, which waits for the next launch): every pony the pool has is let go where she
## is (_release: shown, upright, her day and her own say back), so none is left hidden, tipped or held.
func _exit_tree() -> void:
	var game: Node = mod.game if is_instance_valid(mod) else null
	if not is_instance_valid(game) or not game.is_inside_tree() or game.is_queued_for_deletion(): return
	for key: int in _busy.keys():
		var actor := instance_from_id(key) as Node3D
		if is_instance_valid(actor): _release(actor)
	_sweep()


## Waits `s` seconds of the time the ponies are not held still by his talking (_talk_frozen), so the
## pool's own steps stop with them.
func _seconds(s: float) -> void:
	var left := s
	while left > 0.0 and is_inside_tree():
		await get_tree().process_frame
		if not _talk_frozen(): left -= get_process_delta_time()


## The player is typing or speaking to the ponies with "Ponies freeze while I talk or type" on (the
## game's TalkFreeze node, world/ai/talk_freeze.gd). It freezes no pony the pool is moving (her navigator
## is the pool's, not one of its FREE_OWNERS), so the pool stops her itself (_still).
func _talk_frozen() -> bool:
	var game: Node = mod.game if is_instance_valid(mod) else null
	var freeze: Node = game.get_node_or_null("TalkFreeze") if is_instance_valid(game) else null
	if freeze == null or not freeze.has_method("player_talking"): return false
	return bool(Settings.get_value("ai/freeze_while_talking")) and bool(freeze.call("player_talking"))


## Held still, body and all, while he talks, as the ponies round her are (talk_freeze.gd freezes them by
## their process mode too).
func _still(actor: Node3D) -> void:
	var before := actor.process_mode
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	while is_instance_valid(actor) and is_inside_tree() and _talk_frozen(): await get_tree().process_frame
	if is_instance_valid(actor): actor.process_mode = before
