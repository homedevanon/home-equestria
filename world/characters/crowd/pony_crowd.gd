class_name PonyCrowd
extends Node
## Simulation tiers for many ponies at once (dev, 2026-09-08: "100 concurrent rendered ponies").
##
## Every `interval` seconds the crowd ranks every simulated pony (group `sim_ponies`) by its
## distance to the current camera, in-frustum ponies first, and hands out tiers:
## - HERO: the full procedural solver (every tick inside `close_distance`, every other tick
##   out to `hero_distance`); held, touched, thrown or flying ponies are HERO at any distance,
##   talking ones within TALK_HERO_DISTANCE. Sitting, lying, sleeping, following and indoor
##   ponies are ranked by distance like any other.
## - NEAR and FAR also sit, lie and sleep: pony_posture.gd's state machine with baked posture clips.
## - NEAR (to `near_distance`): the solver-baked gait clips (baked_gaits.gd,
##   docs/CLIP_TIER_2026_09_25.md) on the model's own AnimationPlayer, root motion from the
##   navigator, floor height and slope from three rays; no contacts, leg solves or collision.
##   Full render, a live head over the clip, eyes and tail stay live. Their logic runs at 20 Hz,
##   a third of the ponies per step (phases 0..2).
## - FAR: the same clips on the merged far mesh; eyes, tail, attention and expressions parked.
## Without a camera (headless tests) every pony stays HERO, so nothing else changes.
## One crowd per SceneTree, created lazily by the first pony (`for_pony`).

const CROWD_PROFILE := preload("res://world/performance/cpu_profile.gd")  # timed only under the crowd lab's --profile-cpu
const SIM_CORE := preload("res://world/characters/crowd/sim_core_policy.gd")
## The walk grid of the sky city while it is open (world/cloudsdale/ways.gd). A pony up there never
## takes the height of the land below for her floor.
static var cloud_grid: Node
## Rollback (2026-11-18): false restores the old per-frame view test. Measured before: 24 µs a frame
## for ~47 ponies (script profiler, town street, ~470 FPS). Same test, same order, same result; the
## pony position is read through a typed Node3D reference (refreshed with the members in rank()),
## the six frustum planes are unrolled with the same first-failing-plane exit, and the headset's
## camera eye and forward are read once per frame instead of once per pony.
## Off 2026-11-18: script profiler, street, 8 s: 80.9 ms / 3408 calls before, 100.7 ms / 3531 calls with the trim (slower).
const FRAME_TRIM := false
## HERO and NEAR ponies of the last ranking (rebuilt by rank(); empty while the tiers are off or
## there is no camera). Lane mods_engine's patch packs read it instead of measuring every pony.
var near_members: Array[Node] = []
## Idle FAR beat (perf overhaul 2026-11-21, lane pony_tick): a settled FAR pony (pony_locomotion.gd
## far_idle: a settled sit, lie or sleep, paused, or standing with nothing asked of her, not in a
## conversation) gets IDLE_FAR_FACTOR times the FAR logic and work divisors, with the time since:
## logic 10 -> 3.3 Hz on High, 5 -> 1.7 Hz on Very Low. Her navigator shares the logic beat, so her
## slowest reaction to a new order becomes 0.3 s (High) to 0.6 s (Very Low) instead of 0.1 to 0.2 s;
## the first order, touch, word or posture request puts her back on the normal beat at once.
## Rollback: false, or `--idle-far-beat off`.
const IDLE_FAR_BEAT := true
const IDLE_FAR_FACTOR := 3
var _idle_far_beat := IDLE_FAR_BEAT
## Distant FAR beat (CPU pass 2026-12-07, dev: "we need to get this shit down"): a fresh world puts
## about 126 residents in town and nearly all of them are FAR, each running the same GDScript logic
## and whole-body beats however far away she is. Past DEEP_FAR_FACTOR_FROM times the NEAR ring (60 m on
## High), or out of view, a FAR mare gets twice the logic and work divisors; past the pony-picture
## distance (pony_impostors.gd, 120-150 m) three times. Her root and clip still move every physics
## step in the native batch, so walking stays smooth; only her decisions come less often (High: logic
## 10 -> 5 or 3.3 Hz). Multiplies with the idle FAR beat. Rollback: false, or `--deep-far-beat off`.
const DEEP_FAR_BEAT := true
const IMPOSTORS := preload("res://world/characters/hybrid_mare/pony_impostors.gd")
const DEEP_FAR_FACTOR_FROM := 2.0
var _deep_far_beat := DEEP_FAR_BEAT
const GROUP := &"pony_crowd"
const MEMBERS := &"sim_ponies"
enum Tier { HERO, NEAR, FAR }
## No pony runs the live solver in the game (Anon 2026-11-30: "NO ponies get the solver. AT ALL.
## intended." The CPU solver placing the hooves was one of the heaviest costs in the game). Every
## pony plays the solver-baked clips (NEAR/FAR); held, touched, talking and kissing ones too. A body
## with no baked gaits logs an error to be baked. Only a run without a camera (the offline bake,
## tools/bake_pony_gaits.gd, records the clips from the solver) still solves. false = old HERO tier.
const NO_SOLVER := false  # 2026-12-03: "no solver" means no HOOF solver (pony_locomotion.gd HOOF_SOLVER); the full path is back

@export var interval := 0.25
## Physics ticks between whole steps of a FAR mare (quality.gd crowd_far_tick_divisor).
var far_tick_divisor := 1
@export var hero_budget := 1000  # dev 2026-09-17: every mare near the player is HERO or NEAR, never FAR; distance decides
@export var near_budget := 1000
## dev 2026-09-25: the solver is baked into the clip tiers' gaits and the clip tier has a live
## head, so only ponies within "spitting distance" (or pinned) run the full solver.
@export var hero_distance := 4.0
## Inside this range a HERO mare solves every tick; beyond it every other tick (30 Hz).
@export var close_distance := 3.0
@export var near_distance := 45.0
## FAR ponies run their logic every far_divisor-th physics step (quality.gd crowd_far_divisor:
## 3 = 20 Hz, Low 4 = 15 Hz, Very Low 6 = 10 Hz); their clip and root still move every step.
var far_divisor := 3
var _cli_tiers := false
## Past this a HERO mare solves every third tick (only a --hero-distance A/B reaches it).
const MID_DISTANCE := 12.0
## A speaking or listening pony farther than this runs the clip tier (live head and mouth);
## closer she stays on the solver.
const TALK_HERO_DISTANCE := 8.0
## A HERO pony keeps HERO until she is this much past hero_distance (the solver's hand-off
## into a clip is cheap but not free, and ponies walk along the line).
const HERO_MARGIN := 1.0
## dev 2026-09-25: ponies behind walls should not cost the full solve. A pony the renderer
## culls (outside the view, or behind a house occluder) runs the NEAR clip tier even inside
## hero range, except this close, where she can bump into you or you turn round onto her.
## The renderer's own cull decides, through a VisibleOnScreenNotifier3D on each pony; it
## goes through the same occlusion test as meshes. Coming back into view re-ranks at once.
@export var hidden_hero_distance := 4.0
## Tier changes are not free (a demotion bakes the current pose into a hand-off clip), and
## walking and turning made ponies flicker across the view edge, behind houses and across the
## range lines several times a second (dev 2026-09-25: 90 fps standing, 20 walking). So a pony
## counts as unseen only after UNSEEN_HOLD seconds out of sight, and keeps her tier until she is
## TIER_MARGIN metres past its range line. Promotion is still immediate.
const UNSEEN_HOLD := 2.0
const TIER_MARGIN := 4.0
const UNSEEN_SINCE := &"crowd_unseen_since"
## Sitting, lying and sleeping ponies are ranked like any other (dev 2026-09-25, F4 at 2:42 am:
## 45 of 46 ponies pinned on the solver, all asleep). Past hero range they play the baked posture
## clips on the 20 Hz clip-tier logic, where a settled hold does not even advance the mixer;
## within it a settled rest solves every other tick. `statistics.resting` counts clip-tier ponies
## in a posture. Never a stop (dev: "never fully disable a pony"): their navigator and schedule
## run as usual, so rests end on time.
## `--crowd-tiers off` keeps every pony HERO (A/B against the old behaviour).
var enabled := true
var statistics := {"hero": 0, "near": 0, "far": 0, "pinned": 0, "hidden": 0, "unseen_rest": 0, "resting": 0, "camera": false}
var _timer := 0.0
## Review 2026-12-07: stable FAR phases and a rate-limited re-rank on screen_entered. Rollback: false.
const STABLE_FAR_PHASE := true
const SEEN_RANK_GAP := 0.05
const PHASE_META := &"crowd_phase"
var _next_phase := 0

## A FAR beat phase given once per pony, in the order ponies first go FAR (even spread, never changes).
func _stable_phase(pony: Node) -> int:
	if not pony.has_meta(PHASE_META):
		pony.set_meta(PHASE_META, _next_phase)
		_next_phase += 1
	return int(pony.get_meta(PHASE_META))
var _service: Node
var _visual_members: Array[Node] = []
var _skin_tick := -1
var _skin_gap := 0
## Each member's model pivot (null without one), refreshed with _visual_members in rank().
var _visual_pivots: Array[Node3D] = []
## Each member's view-test radius (0.1.0 perf pass: read per frame, its scale re-measured per ranking).
var _visual_radii := PackedFloat32Array()
## Each member as Node3D (null when it is not one), refreshed with _visual_members in rank().
var _visual_bodies: Array[Node3D] = []
const HIDDEN := &"crowd_hidden"
## Native view test (native pony port 2026-11-21, lane frame): the loop below in C++
## (FrameOwnersNative.crowd_view_changes, native/pony_solver/src/frame_owners_native.cpp): the same
## reads, float operations and tests per member; it returns the members to hide or show and
## _native_view() applies them here in member order. Reached through ClassDB, so this script still
## parses with a library that lacks the class (it then keeps the loop below).
## Rollback: NATIVE_VIEW = false. Parity: tools/profile/port_frame_crowd_parity.gd.
const NATIVE_VIEW := true
static var _frame_native: Object = ClassDB.instantiate(&"FrameOwnersNative") if ClassDB.class_exists(&"FrameOwnersNative") else null
static var _native_scene_output := _frame_native != null and _frame_native.has_method(&"apply_crowd_visibility") and _frame_native.has_method(&"crowd_view_radii")

## The view test through FrameOwnersNative; false (nothing changed) when it declines.
func _native_view(camera: Camera3D, xr: bool) -> bool:
	var changes: PackedInt32Array = _frame_native.crowd_view_changes(camera, xr, _visual_members, _visual_pivots, _visual_radii)
	if changes.size() == 1 and changes[0] < 0: return false
	for code in changes:
		var pony: Node = _visual_members[code >> 1]
		var visual: Node3D = _visual_pivots[code >> 1]
		if code & 1:
			pony.set_meta(HIDDEN, true); visual.hide()
			# Her rigs stop their passes while nothing of her draws (pony_locomotion.gd HIDDEN_RIG_PARK).
			if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(true)
		else:
			pony.refresh_hidden_clip()
			pony.remove_meta(HIDDEN)
			# Rigs back on their passes, with one this frame: she is drawn already posed.
			if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(false)
			visual.show()
	return true

func _unprofiled_process(_delta: float) -> void:
	if FRAME_TRIM:
		_trimmed_process()
		return
	var camera := preload("res://world/player_view.gd").camera(self)
	if camera == null:
		for pony in _visual_members:
			if is_instance_valid(pony) and pony.has_meta(HIDDEN):
				pony.refresh_hidden_clip()
				pony.pivot.show();pony.remove_meta(HIDDEN)
				if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(false)
		return
	var xr := preload("res://world/player_view.gd").viewport(self).use_xr
	if NATIVE_VIEW and SIM_CORE.enabled and _native_scene_output and _frame_native != null:
		if _frame_native.apply_crowd_visibility(camera, xr, _visual_members, _visual_pivots, _visual_radii): return
	if NATIVE_VIEW and _frame_native != null and _native_view(camera, xr): return
	# Typed on both paths: "[] if xr else ..." is an untyped Array, and assigning it errored every
	# frame in VR (69k errors per session, stalling the game; 2026-10-15).
	var planes: Array[Plane] = []
	if not xr: planes = camera.get_frustum()
	for index in _visual_members.size():
		var pony: Node = _visual_members[index]
		if not is_instance_valid(pony) or not pony.is_inside_tree(): continue
		var center: Vector3 = pony.global_position + Vector3.UP * .7
		var radius: float = _visual_radii[index]
		var draw := true
		if xr:
			# Camera3D's desktop frustum may be narrower than the stereo eye views.
			# Cull only fully behind the headset; the renderer culls side geometry.
			draw = (center-camera.global_position).dot(-camera.global_basis.z) >= -radius
		else:
			for plane: Plane in planes:
				if plane.distance_to(center) > radius: draw=false; break
		var visual: Node3D = _visual_pivots[index]
		if not is_instance_valid(visual): continue
		if not draw and visual.visible:
			pony.set_meta(HIDDEN, true); visual.hide()
			# Her rigs stop their passes while nothing of her draws (pony_locomotion.gd HIDDEN_RIG_PARK).
			if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(true)
		elif draw and pony.has_meta(HIDDEN):
			pony.refresh_hidden_clip()
			pony.remove_meta(HIDDEN)
			# Rigs back on their passes, with one this frame: she is drawn already posed.
			if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(false)
			visual.show()


## FRAME_TRIM path of _unprofiled_process: the same tests in the same order. The camera is not
## moved by anything the loop calls (refresh_hidden_clip, set_crowd_hidden, show/hide), so its eye
## and forward read once give the values the old code read per pony. A sphere is culled when any
## plane has it fully outside (distance > radius); `or` stops at the first such plane in the old
## order, and a NaN distance culls nothing either way.
func _trimmed_process() -> void:
	var camera := preload("res://world/player_view.gd").camera(self)
	if camera == null:
		for pony in _visual_members:
			if is_instance_valid(pony) and pony.has_meta(HIDDEN):
				pony.refresh_hidden_clip()
				pony.pivot.show();pony.remove_meta(HIDDEN)
				if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(false)
		return
	var xr := preload("res://world/player_view.gd").viewport(self).use_xr
	var planes: Array[Plane] = []
	if not xr: planes = camera.get_frustum()
	var unrolled := planes.size() == 6
	var p0 := Plane(); var p1 := Plane(); var p2 := Plane(); var p3 := Plane(); var p4 := Plane(); var p5 := Plane()
	if unrolled:
		p0 = planes[0]; p1 = planes[1]; p2 = planes[2]; p3 = planes[3]; p4 = planes[4]; p5 = planes[5]
	var eye := Vector3.ZERO
	var ahead := Vector3.ZERO
	if xr:
		var view := camera.global_transform
		eye = view.origin; ahead = -view.basis.z
	var typed := _visual_bodies.size() == _visual_members.size()
	for index in _visual_members.size():
		var pony: Node = _visual_members[index]
		if not is_instance_valid(pony) or not pony.is_inside_tree(): continue
		var body: Node3D = _visual_bodies[index] if typed else null
		var center: Vector3 = (body.global_position if body != null else pony.global_position) + Vector3.UP * .7
		var radius: float = _visual_radii[index]
		var draw := true
		if xr:
			# Camera3D's desktop frustum may be narrower than the stereo eye views.
			# Cull only fully behind the headset; the renderer culls side geometry.
			draw = (center-eye).dot(ahead) >= -radius
		elif unrolled:
			draw = not (p0.distance_to(center) > radius or p1.distance_to(center) > radius or p2.distance_to(center) > radius \
				or p3.distance_to(center) > radius or p4.distance_to(center) > radius or p5.distance_to(center) > radius)
		else:
			for plane: Plane in planes:
				if plane.distance_to(center) > radius: draw=false; break
		var visual: Node3D = _visual_pivots[index]
		if not is_instance_valid(visual): continue
		if not draw and visual.visible:
			pony.set_meta(HIDDEN, true); visual.hide()
			if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(true)
		elif draw and pony.has_meta(HIDDEN):
			pony.refresh_hidden_clip()
			pony.remove_meta(HIDDEN)
			if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(false)
			visual.show()


static func for_pony(pony: Node) -> Node:
	var tree := pony.get_tree()
	if tree == null:
		return null
	var existing: Node = tree.root.get_meta(GROUP) if tree.root.has_meta(GROUP) else null
	if is_instance_valid(existing):
		return existing
	var crowd := load("res://world/characters/crowd/pony_crowd.gd").new() as Node
	crowd.name = "PonyCrowd"
	tree.root.set_meta(GROUP, crowd)
	tree.root.call_deferred("add_child", crowd)
	return crowd


func _ready() -> void:
	add_to_group(GROUP)
	var args := preload("res://world/dev_tools.gd").user_args()
	var at := args.find("--crowd-tiers")
	if at >= 0 and at + 1 < args.size() and args[at + 1] == "off":
		enabled = false
	# Quality presets (XR_OVERRIDES) shrink the solver tiers in the headset; command
	# line switches win for A/B runs.
	_apply_quality(0)
	var quality := get_node_or_null("/root/Quality")
	if quality != null: quality.preset_changed.connect(_apply_quality)
	for flag in ["--hero-budget", "--near-budget", "--hero-distance", "--near-distance"]:
		if args.find(flag) >= 0: _cli_tiers = true
	at = args.find("--hero-budget")
	if at >= 0 and at + 1 < args.size(): hero_budget = int(args[at + 1])
	at = args.find("--near-budget")
	if at >= 0 and at + 1 < args.size(): near_budget = int(args[at + 1])
	at = args.find("--hero-distance")  # A/B: metres of full solve
	if at >= 0 and at + 1 < args.size(): hero_distance = float(args[at + 1])
	at = args.find("--near-distance")
	if at >= 0 and at + 1 < args.size(): near_distance = float(args[at + 1])
	# Headless there is no renderer to cull, so notifiers never report on-screen: keep the
	# cull-based demotion off there (benches and fixtures expect HERO ponies).
	# `--crowd-cull off` does the same in a rendered game for A/B runs.
	at = args.find("--crowd-cull")
	if DisplayServer.get_name() == "headless" or (at >= 0 and at + 1 < args.size() and args[at + 1] == "off"):
		hidden_hero_distance = INF
	at = args.find("--crowd-interval")  # A/B: seconds between re-rankings
	if at >= 0 and at + 1 < args.size(): interval = float(args[at + 1])
	# Runs after the ponies moved this tick, so next tick sees a settled ranking.
	process_physics_priority = 900
	at = args.find("--idle-far-beat")
	if at >= 0 and at + 1 < args.size() and args[at + 1] == "off": _idle_far_beat = false
	var deep_at := args.find("--deep-far-beat")
	if deep_at >= 0 and deep_at + 1 < args.size() and args[deep_at + 1] == "off": _deep_far_beat = false


## Quality tiers: every pony stays present in every tier (dev 2026-09-29: "all ponies should be
## there, they should just LOD more aggressively"); the tiers only move the NEAR/FAR line in
## (45 m, Low 30, Very Low 20) and slow the FAR logic. HERO stays 4 m everywhere.
func _apply_quality(_preset: int) -> void:
	if _cli_tiers: return
	var quality := get_node_or_null("/root/Quality")
	if quality == null: return
	hero_budget = int(quality.get_value("crowd_hero_budget", hero_budget))
	near_budget = int(quality.get_value("crowd_near_budget", near_budget))
	hero_distance = float(quality.get_value("crowd_hero_distance", hero_distance))
	near_distance = float(quality.get_value("crowd_near_distance", near_distance))
	far_divisor = maxi(1, int(quality.get_value("crowd_far_divisor", far_divisor)))
	far_tick_divisor = maxi(1, int(quality.get_value("crowd_far_tick_divisor", 1)))
	_timer = 0.0


func _physics_process(delta: float) -> void:
	if CROWD_PROFILE.enabled: _record_crowd_batches()
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = interval
	var rank_start := Time.get_ticks_usec() if CROWD_PROFILE.enabled else 0
	rank()
	if rank_start: CROWD_PROFILE.record("crowd_rank", rank_start)


## Under the CPU labels: the crowd batch's time this step (pony_locomotion.gd CROWD_BATCH), as
## crowd_batch_bodies and crowd_batch_navigators. It includes the full steps it called, whose own
## labels (hybrid_physics_tier*, navigators) are inside it.
func _record_crowd_batches() -> void:
	var now := Time.get_ticks_usec()
	for batch: Object in get_tree().root.get_meta(&"pony_crowd_batches", []):
		if is_instance_valid(batch) and batch.get_last_step_us() > 0:
			CROWD_PROFILE.record("crowd_batch_navigators" if batch.get_role() == 1 else "crowd_batch_bodies", now - batch.get_last_step_us())


## Assign tiers now (tests call this directly).
func rank() -> void:
	var members := get_tree().get_nodes_in_group(MEMBERS)
	_settle_occluded()
	# Ponies hidden because the renderer culls them (OCCLUSION_HIDE) stay out of the per-frame screen
	# test, which only knows the screen edges and would show them again behind a wall.
	_visual_members.assign(members.filter(func(p: Node) -> bool: return not _occluded.has(p.get_instance_id())) if not _occluded.is_empty() else members)
	# Pivots, bodies and radii are built from _visual_members, index for index (0.3.3.4 bug, thread
	# 2026-12-08: they were built from `members`, so once one pony was occluded every later index
	# pointed at the next pony's pivot; the view test hid ponies in plain view and never showed them).
	_visual_pivots.clear()
	_visual_bodies.clear()
	# _frame_native can be set to null at run time (Optimare 1.5.5 does, as a workaround for 0.3.3.4).
	var native_radii := SIM_CORE.enabled and _native_scene_output and _frame_native != null
	if native_radii:
		_visual_radii = _frame_native.crowd_view_radii(_visual_members)
	else:
		_visual_radii.resize(_visual_members.size())
	for i in _visual_members.size():
		var pony: Node = _visual_members[i]
		_visual_pivots.append(pony.pivot if "pivot" in pony else null)
		_visual_bodies.append(pony as Node3D)
		# The per-frame view test's bounding radius, from her scale at this ranking (0.25 s).
		if not native_radii:
			_visual_radii[i] = 2.5 * maxf(1.0, pony.global_basis.get_scale().length() / sqrt(3.0)) if pony is Node3D else 2.5
	var camera: Camera3D = preload("res://world/player_view.gd").camera(self)
	var counts := {"hero": 0, "near": 0, "far": 0, "pinned": 0, "hidden": 0, "unseen_rest": 0, "resting": 0, "camera": camera != null}
	near_members.clear()
	if camera == null or not enabled:
		for pony in members:
			pony.hero_divisor = 1
			pony.set_detail_divisor(1)
			pony.set_sim_tier(Tier.HERO, 0)
		counts.hero = members.size()
		statistics = counts
		return
	var eye := camera.global_position
	var ranked: Array = []
	# (score, index into ranked): sorted natively, not through a script comparator (W2 perf pass:
	# the lambda was ~250 script calls per ranking with 45 ponies).
	var order: Array[Vector2] = []
	for pony in members:
		if not pony.is_inside_tree():
			continue
		var distance := eye.distance_to(pony.global_position)
		# is_pinned() is body_pinned() plus talking/listening; past TALK_HERO_DISTANCE only the
		# body pins count, so the conversation checks are skipped there.
		var pinned: bool = pony.body_pinned() if distance > TALK_HERO_DISTANCE else pony.is_pinned()
		if NO_SOLVER and pony.has_clip_tier():
			# No hoof solver for ponies that walk, talk or kiss: the baked clips. Only a pony the
			# player has in hand keeps the full path (pony_locomotion.gd hand_pinned()).
			pinned = pony.has_method("hand_pinned") and pony.hand_pinned()
		elif not pinned and not pony.has_clip_tier() and not (pony.has_method("own_far_tier") and pony.own_far_tier()):
			# Members with no pony clips (Spike, other non-pony bodies) keep their own full-rate
			# path: sending them through the pony clip tiers cost ~50 ms a frame (v17, 2026-11-30).
			pinned = true
		if pinned:
			# Held, touched, thrown, flying, riding a moving support (or up close in a
			# conversation): the solver, every tick when close or touched, else every other.
			var divisor := 1 if distance <= close_distance or pony.needs_full_rate() else 2
			pony.hero_divisor = divisor
			pony.set_detail_divisor(1)
			pony.set_sim_tier(Tier.HERO, counts.pinned % divisor)
			near_members.append(pony)
			counts.pinned += 1
			counts.hero += 1
			continue
		var seen := _seen_held(pony, distance)
		# Unseen ponies rank as if farther away: they can be cheaper unseen.
		var score := distance * (1.0 if seen else 1.6)
		order.append(Vector2(score, ranked.size()))
		ranked.append([score, distance, pony, seen])
	order.sort()
	var near_index := 0
	for key in order:
		var entry: Array = ranked[int(key.y)]
		var pony: Node = entry[2]
		var hero_limit := hero_distance + (HERO_MARGIN if pony.sim_tier == Tier.HERO else 0.0)
		var near_limit := near_distance + (TIER_MARGIN if pony.sim_tier != Tier.FAR else 0.0)
		if not entry[3] and entry[1] <= hero_limit: counts.hidden += 1
		# crowd_hero_budget caps the HERO places by distance; a pony in an affection scene (kiss, hug)
		# keeps hers past the cap (held, touched, carried, ridden, flying and spoken-to ponies are
		# pinned above and always HERO). At the shipped 1000 the cap is never reached.
		if not NO_SOLVER and (counts.hero < hero_budget or pony.has_meta(&"affection_active")) and entry[1] <= hero_limit and entry[3]:
			var close: bool = entry[1] <= close_distance
			var divisor := 1 if close else (2 if entry[1] <= MID_DISTANCE else 3)
			if pony.resting_hold() and not pony.needs_full_rate():
				divisor = 2  # a settled sit or lie beside you: every other tick
			pony.hero_divisor = divisor
			# Spike is a member with no NEAR_DIVISOR: reading it here would abort the whole ranking.
			var near_divisor: int = pony.NEAR_DIVISOR if "NEAR_DIVISOR" in pony else 1
			pony.set_detail_divisor(1 if entry[1] <= MID_DISTANCE else near_divisor, counts.hero % near_divisor)
			pony.set_sim_tier(Tier.HERO, 0 if close else counts.hero % divisor)
			near_members.append(pony)
			counts.hero += 1
		elif counts.near < near_budget and entry[1] <= near_limit:
			if pony.posture != null and pony.posture.active(): counts.resting += 1
			pony.set_detail_divisor(1)
			pony.set_sim_tier(Tier.NEAR, near_index % 3)
			near_members.append(pony)
			near_index += 1
			counts.near += 1
		else:
			if pony.posture != null and pony.posture.active(): counts.resting += 1
			pony.set_detail_divisor(1)
			var deep := _deep_factor(entry[1], entry[3])
			if pony.has_method(&"set_far_beat"):
				pony.set_far_beat(far_divisor * deep, far_tick_divisor * deep, IDLE_FAR_FACTOR if _idle_far_beat else 1)
			else:
				if "far_logic_divisor" in pony: pony.far_logic_divisor = far_divisor
				if "far_tick_divisor" in pony: pony.far_tick_divisor = far_tick_divisor
			# Spread both whole-body and logic beats: reducing this offset modulo just
			# the logic divisor biases the body phases when the two divisors differ.
			# Stable per pony (review 2026-12-07): the old phase was her place in the distance order,
			# so every re-sort (the camera turning, ponies passing) changed the phases of many FAR
			# ponies, and set_sim_tier() wakes a sleeping FAR clock whose phase changed.
			pony.set_sim_tier(Tier.FAR, _stable_phase(pony) if STABLE_FAR_PHASE else counts.far)
			counts.far += 1
	statistics = counts


## The distant FAR beat's factor (DEEP_FAR_BEAT): 1 near the NEAR ring, 2 past twice it or out of
## view, 3 past the pony-picture distance.
func _deep_factor(distance: float, seen: bool) -> int:
	if not _deep_far_beat: return 1
	if distance >= _picture_distance(): return 3
	return 2 if distance >= near_distance * DEEP_FAR_FACTOR_FROM or not seen else 1


## Pony pictures start here (Settings "Pony pictures from"); none when they are off (0 = Unlimited).
func _picture_distance() -> float:
	var from: float = IMPOSTORS.distance()
	return from if from > 0.0 else INF


## Seen now, or unseen for less than UNSEEN_HOLD seconds, or within hidden_hero_distance.
func _seen_held(pony: Node, distance: float) -> bool:
	if distance <= hidden_hero_distance or _seen(pony):
		if pony.has_meta(UNSEEN_SINCE): pony.remove_meta(UNSEEN_SINCE)
		return true
	var now := Time.get_ticks_msec() / 1000.0
	if not pony.has_meta(UNSEEN_SINCE):
		pony.set_meta(UNSEEN_SINCE, now)
		return true
	return now - float(pony.get_meta(UNSEEN_SINCE)) < UNSEEN_HOLD


## Whether the renderer drew this pony's body box last frame (in view and not behind an
## occluder). The notifier is added on first use; until the renderer has culled it once she
## counts as seen.
func _seen(pony: Node) -> bool:
	var notifier := pony.get_node_or_null(^"CrowdVisibility") as VisibleOnScreenNotifier3D
	if notifier != null:
		return notifier.is_on_screen()
	notifier = VisibleOnScreenNotifier3D.new()
	notifier.name = "CrowdVisibility"
	var s: Variant = pony.get("body_scale")
	var k: float = float(s) if s != null else 1.0
	notifier.aabb = AABB(Vector3(-0.6, 0.0, -0.9) * k, Vector3(1.2, 1.7, 1.8) * k).grow(OCCLUSION_MARGIN if _occlusion_hide else 0.0)
	pony.add_child(notifier)
	notifier.screen_entered.connect(_on_pony_seen)
	if _occlusion_hide:
		notifier.screen_exited.connect(_on_pony_culled.bind(pony))
		notifier.screen_entered.connect(_on_pony_uncovered.bind(pony))
	return true


## Occlusion hide (dev 2026-12-08: "if a pony isn't visible on screen, show their impostor lod"). The
## renderer culls a pony's CrowdVisibility notifier by the screen edges AND by occluders (Godot 4.5
## renderer_scene_cull.cpp: OCCLUSION_CULLED applies to notifiers too), so screen_exited means it drew
## nothing of her. A NEAR or FAR pony then takes the crowd's hidden state at once: pivot hidden, rigs
## parked, clip pose deferred (pony_locomotion.gd HIDDEN_RIG_PARK), as an off-screen pony always did; the
## per-frame screen test only knew the screen edges, so a pony behind a house kept her full animation
## work although nothing of her drew. screen_entered brings her back the same frame it is reported:
## pose refreshed, then shown. The notifier box is grown by OCCLUSION_MARGIN so she returns just before
## her body clears a wall's edge. HERO and pinned ponies are never hidden this way; VR and headless runs
## keep the old path. Rollback: OCCLUSION_HIDE = false, or `--occlusion-hide=off`.
const OCCLUSION_HIDE := true
const OCCLUSION_MARGIN := 0.5
var _occlusion_hide := OCCLUSION_HIDE and "--occlusion-hide=off" not in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless"
var _occluded: Dictionary = {}   # instance id -> pony, hidden because the renderer culls her

func _on_pony_culled(pony: Node) -> void:
	if not is_instance_valid(pony) or not pony.is_inside_tree(): return
	if preload("res://world/player_view.gd").viewport(self).use_xr: return
	if int(pony.get("sim_tier")) == Tier.HERO or (pony.has_method(&"is_pinned") and pony.is_pinned()): return
	var pivot: Node3D = pony.get("pivot")
	if pivot == null: return
	# Also when the screen test already hid her: she is now kept out of it, so turning the camera
	# toward her while a wall still covers her does not show her again.
	_occluded[pony.get_instance_id()] = pony
	if pony.has_meta(HIDDEN): return
	pony.set_meta(HIDDEN, true)
	pivot.hide()
	if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(true)

func _on_pony_uncovered(pony: Node) -> void:
	if not _occluded.has(pony.get_instance_id()): return
	_occluded.erase(pony.get_instance_id())
	_unhide(pony)

func _unhide(pony: Node) -> void:
	if not is_instance_valid(pony) or not pony.has_meta(HIDDEN): return
	pony.refresh_hidden_clip()
	pony.remove_meta(HIDDEN)
	if pony.has_method(&"set_crowd_hidden"): pony.set_crowd_hidden(false)
	var pivot: Node3D = pony.get("pivot")
	if pivot != null: pivot.show()

## Ranking: drop freed ponies; one that became HERO or pinned while hidden comes back at once.
func _settle_occluded() -> void:
	for id: int in _occluded.keys():
		var pony: Variant = _occluded[id] # A streamed-out actor may already be freed.
		if not is_instance_valid(pony) or not pony.is_inside_tree():
			_occluded.erase(id)
		elif int(pony.get("sim_tier")) == Tier.HERO or (pony.has_method(&"is_pinned") and pony.is_pinned()):
			_occluded.erase(id)
			_unhide(pony)


## A pony stepped out from behind a wall: re-rank on the next physics tick so she is
## back on the full solve before the clip pose can be noticed.
func _on_pony_seen() -> void:
	# A pony coming into view is ranked soon, but at most every SEEN_RANK_GAP (review 2026-12-07:
	# resetting to 0 re-ranked the whole crowd on every physics tick while the camera turned).
	_timer = minf(_timer, SEEN_RANK_GAP) if STABLE_FAR_PHASE else 0.0


## Floor height under `position` from the walk grid (no physics ray): the span nearest
## `near_y`, NAN when the column is unknown.
func floor_y(position: Vector3, near_y: float) -> float:
	if cloud_grid != null and is_instance_valid(cloud_grid) and cloud_grid.serves(position):
		return WalkGrid.nearest_height(cloud_grid.grid.snapshot(), WalkGrid.column(position), near_y, 1.5)
	if not _grid_ready():
		return WorldTerrain.instance.height_at(position) if is_instance_valid(WorldTerrain.instance) else NAN
	var best := WalkGrid.nearest_height(_service.grid.snapshot(), WalkGrid.column(position), near_y, 1.5)
	if not is_finite(best) and is_instance_valid(WorldTerrain.instance):
		best = WorldTerrain.instance.height_at(position)
	return best


func covered_floor(at:Vector3,hit_y:float,land_y:float,body:Resource)->bool:
	return _grid_ready() and WalkGrid.dry_cover(_service.grid.snapshot(),at,hit_y,land_y,body)


func _grid_ready()->bool:
	if not is_instance_valid(_service):
		_service = get_tree().get_first_node_in_group("pony_navigation") if is_inside_tree() else null
		if _service == null or not (_service is WalkGridService):
			_service = null
	return _service is WalkGridService


## Godot 4.5 MeshStorage keeps the previous skinned vertices only if the
## last update was at most two draws ago. At >120 FPS a 60 Hz head turn can
## therefore lose its velocity just as the next pose arrives. Bridge only
## those gaps, after culling, without scheduling each pony for _process.
func _keep_skin_history() -> void:
	var tick := Engine.get_physics_frames()
	if tick != _skin_tick:
		_skin_tick = tick
		_skin_gap = 0
		return
	_skin_gap += 1
	if _skin_gap % 2 != 0: return
	var view := preload("res://world/player_view.gd").viewport(self)
	if view == null or view.use_xr or (not view.use_taa and view.scaling_3d_mode != Viewport.SCALING_3D_MODE_FSR2):
		return
	for pony in (near_members if enabled else _visual_members):
		if is_instance_valid(pony) and pony.has_method(&"keep_turn_history"):
			pony.keep_turn_history(tick)


func _process(_delta: float) -> void:
	var started := Time.get_ticks_usec() if CROWD_PROFILE.enabled else 0
	_unprofiled_process(_delta)
	_keep_skin_history()
	if CROWD_PROFILE.enabled: CROWD_PROFILE.record("crowd_process", started)
