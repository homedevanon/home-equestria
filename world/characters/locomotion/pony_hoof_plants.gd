extends RefCounted
## Hoofsteps for recorded travel (HERO and NEAR), on the baked footfalls (docs/HOOFSTEPS_2026_10_22.md).
##
## tools/audio/bake_hoof_plants.gd measures, in every solver-baked gait clip, the normalised clip time at
## which each hoof plants (sole at its lowest and still in the world) and lifts, with the sole's
## skeleton-space position at both. A NEAR pony compares her clip's previous and current
## normalised time against those phases every physics step and emits the pony's own
## `hoof_planted(world_position)` for each one crossed, at that sole carried through her skeleton,
## so the ambience plays it exactly like a HERO plant. Playing backwards (backing up), a lift is
## what touches down. Only while the listening camera is within AUDIBLE_DISTANCE (checked on the
## 20 Hz logic beat); otherwise a step costs one bool test. No allocation per step.

const PATH := "res://world/characters/locomotion/hoof_plants.json"
const VERSION := 1
const BAKED_GAITS := preload("res://world/characters/locomotion/baked_gaits.gd")
const PLAYER_VIEW := preload("res://world/player_view.gd")
## env_hoofstep carries 18 m; a little margin for a pony walking toward the listener.
const AUDIBLE_DISTANCE := 20.0
## HERO (full solver): the contact model loads a hoof (weight past 0.7) one to three ticks before
## the shown hoof gets there, because the IK target eases onto the ground over ~20-45 ms
## (contact_response). tools/audio/test_hoof_plant_timing.gd measured those plants 20-45 ms
## before the visible touchdown in the trot and gallop, up to 133 ms in the walk. The plant now
## waits until the IK target is within HERO_HEIGHT of the ground and slower than HERO_SPEED plus
## HERO_SPEED_SHARE of the body's speed (a fast gait's loaded hoof still skids a little under its
## lock limit), or HERO_WAIT at most. A hoof that lifts again first sounds as it lifts, so a
## short gallop stance is never silent.
const HERO_HEIGHT := 0.006
const HERO_SPEED := 0.35
const HERO_SPEED_SHARE := 0.4
const HERO_WAIT := 0.15

## Indexed by skeleton layout, then baked track. Phases stay at JSON precision.
## Curves are derived from the four shipped contact spans once per gait and layout.
const BINS := 64
## Version 3 clip calibration, comparing the full supported sole paths
## against the endpoint fit. The mare walk tracks slightly better at a
## uniform rate. Celeste's trot needs only part of the correction.
const SWEEP_GAIN := {
	"191_4e32dec3c962/walk": 0.0,
	"191_c242e6a142e7/trot": 0.4,
}
static var _curves := {}
static var _tables := {}
static var _loaded := false

var audible := false
var _table: Dictionary = {}
var _bound: AnimationLibrary
var _clip := &""
var _plants := PackedFloat64Array()
var _lifts := PackedFloat64Array()
var _plant_soles := PackedVector3Array()
var _lift_soles := PackedVector3Array()
var _previous := -1.0
var _hooves := PackedInt32Array()
var _order := PackedInt32Array()
var _reverse_order := PackedInt32Array()
var _last_contact := PackedFloat64Array([-1.0, -1.0, -1.0, -1.0])
var _travelled := 0.0
var _switch_at := -1.0
var _pending := PackedByteArray([0, 0, 0, 0])
var _pending_at := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var _waited := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _last_target := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
## HERO plants sounded by HERO_WAIT or by a lift rather than by the hoof arriving (tests read it).
var hero_forced := 0


## Footfalls of one baked layout (empty when the bake is missing or stale).
static func table(key: String) -> Dictionary:
	if not _loaded:
		_loaded = true
		_load()
	return _tables.get(key, {})


static func _load() -> void:
	if not FileAccess.file_exists(PATH):
		push_warning("[hoofsteps] %s missing: clip-tier ponies stay silent; bake with tools/audio/bake_hoof_plants.gd" % PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not parsed is Dictionary or int((parsed as Dictionary).get("version", 0)) != VERSION \
			or int((parsed as Dictionary).get("baked_version", 0)) != BAKED_GAITS.VERSION:
		push_warning("[hoofsteps] %s is stale or unreadable: rebake with tools/audio/bake_hoof_plants.gd" % PATH)
		return
	var layouts: Dictionary = (parsed as Dictionary).get("layouts", {})
	for key: String in layouts:
		var gaits: Dictionary = layouts[key]
		var clips := {}
		for gait: String in gaits:
			var hooves := PackedInt32Array()
			var plants := PackedFloat64Array()
			var lifts := PackedFloat64Array()
			var plant_soles := PackedVector3Array()
			var lift_soles := PackedVector3Array()
			var events: Array = (gaits[gait] as Dictionary).get("events", [])
			for event: Array in events:
				if event.size() < 9: continue
				hooves.append(int(event[0]))
				plants.append(float(event[1]))
				lifts.append(float(event[2]))
				plant_soles.append(Vector3(float(event[3]), float(event[4]), float(event[5])))
				lift_soles.append(Vector3(float(event[6]), float(event[7]), float(event[8])))
			if hooves.size() != 4 or not (0 in hooves and 1 in hooves and 2 in hooves and 3 in hooves):
				continue
			var order := [0, 1, 2, 3]
			order.sort_custom(func(a: int, b: int) -> bool: return plants[a] < plants[b])
			var reverse := [0, 1, 2, 3]
			reverse.sort_custom(func(a: int, b: int) -> bool: return lifts[a] > lifts[b])
			clips[StringName(String(BAKED_GAITS.LIBRARY) + "/" + gait)] = [
				plants, lifts, plant_soles, lift_soles, hooves, PackedInt32Array(order),
				PackedInt32Array(reverse), float(gaits[gait].get("length", 0.0))]
		_tables[key] = clips


## Cumulative distance at each clip phase. Measure backward sole travel
## during support, average overlapping contacts, then distribute the remaining
## distance over swing. The final stride stays exactly speed * clip length.
## This changes playback time only. No rig, IK or contact thresholds change.
static func stride_map(library: AnimationLibrary, gait: String) -> PackedFloat64Array:
	var key := String(library.get_meta(&"layout_key", ""))
	var track := StringName(String(BAKED_GAITS.LIBRARY) + "/" + gait)
	var entry: Array = table(key).get(track, [])
	if entry.is_empty() or not library.has_animation(gait):
		return PackedFloat64Array()
	var length := library.get_animation(gait).length
	var stride := length * BAKED_GAITS.speed(library, gait)
	if stride <= 0.0 or not is_finite(stride) or absf(length - float(entry[7])) > 0.00001:
		return PackedFloat64Array()
	var id := key + "/" + gait
	if not _curves.has(id):
		var sweep := PackedFloat64Array()
		for i in 4:
			sweep.append((Vector3(entry[3][i]).z - Vector3(entry[2][i]).z) / stride)
		_curves[id] = _distance_map(entry[0], entry[1], sweep, float(SWEEP_GAIN.get(id, 1.0)))
	return _curves[id]


static func _distance_map(plants: PackedFloat64Array, lifts: PackedFloat64Array, sweep: PackedFloat64Array, gain: float) -> PackedFloat64Array:
	var density := PackedFloat64Array()
	var free := 0
	var total := 0.0
	for i in BINS:
		var at := (i + 0.5) / BINS
		var sum := 0.0
		var count := 0
		for hoof in 4:
			var span := fposmod(lifts[hoof] - plants[hoof], 1.0)
			if span <= 0.0 or sweep[hoof] <= 0.0:
				return PackedFloat64Array()
			if fposmod(at - plants[hoof], 1.0) < span:
				sum += sweep[hoof] / span
				count += 1
		if count == 0:
			free += 1
		else:
			sum /= count
		density.append(sum)
		total += sum
	if total <= 0.0 or (free > 0 and total >= BINS):
		return PackedFloat64Array()
	if free > 0:
		for i in BINS:
			if density[i] == 0.0:
				density[i] = (BINS - total) / free
		total = BINS
	# Smooth the changes in speed symmetrically, including at the loop seam.
	var curve := PackedFloat64Array([0.0])
	for i in BINS:
		var smooth := density[(i + BINS - 1) % BINS] + 2.0 * density[i] + density[(i + 1) % BINS]
		curve.append(curve[i] + smooth / (4.0 * total))
	if gain < 1.0:
		for i in BINS:
			curve[i] = lerpf(float(i) / BINS, curve[i], gain)
	curve[BINS] = 1.0
	return curve


## Turn signed fractions of a stride into signed clip time in cycles.
## Keep the whole turns. A sparse step can cross a seam or several hoof plants.
static func stride_delta(cursor: float, distance: float, curve: PackedFloat64Array) -> float:
	if distance == 0.0 or curve.is_empty():
		return distance
	var phase := fposmod(cursor, 1.0)
	var at := phase * BINS
	var i := mini(floori(at), BINS - 1)
	var end := lerpf(curve[i], curve[i + 1], at - i) + distance
	var turns := floori(end)
	var remainder := end - turns
	var j := clampi(curve.bsearch(remainder), 1, BINS)
	var fraction := (remainder - curve[j - 1]) / (curve[j] - curve[j - 1])
	return turns + (j - 1 + fraction) / BINS - phase


## On the clip tiers' logic beat: whether this pony is close enough to the listener to report.
func logic(pony: Node3D, near: bool) -> void:
	var library: AnimationLibrary = pony._baked
	if library != _bound:
		_bound = library
		_table = table(String(library.get_meta(&"layout_key", ""))) if library != null else {}
		_clip = &""
		reset_cursor()
	var was := audible
	audible = false
	if near and not _table.is_empty():
		var camera: Camera3D = PLAYER_VIEW.camera(pony)
		audible = camera != null and camera.global_position.distance_squared_to(pony.global_position) <= AUDIBLE_DISTANCE * AUDIBLE_DISTANCE
	if audible and not was:
		reset_cursor()


## The motor supplies the actual signed advance, never a difference
## between world positions on two unrelated frames (teleports and decks).
func step(pony: Node3D, animation: AnimationPlayer, skeleton: Skeleton3D, delta := 0.0) -> void:
	if not audible:
		return
	var length := animation.current_animation_length
	if length <= 0.0 or not pony._can_sound_stride():
		reset_cursor()
		return
	var now := fposmod(animation.current_animation_position / length, 1.0)
	var speed := animation.get_playing_speed()
	_crossings(pony, skeleton, animation.current_animation, now, speed >= 0.0, absf(delta * speed / length))


func recorded(pony: Node3D, skeleton: Skeleton3D, gait: String, phase: float, backward: bool, span: float) -> bool:
	logic(pony, true)
	if _table.is_empty(): return false
	if not audible: return true
	var track := StringName(String(BAKED_GAITS.LIBRARY) + "/" + gait)
	if not _table.has(track): return false
	_crossings(pony, skeleton, track, phase, not backward, absf(span))
	return true


func reset_cursor() -> void:
	if _previous >= 0.0:
		_last_contact.fill(-1.0)
	_previous = -1.0
	_travelled = 0.0
	_switch_at = -1.0


func cancel() -> void:
	reset_cursor()
	_pending.fill(0)
	_lifted.fill(0)


func _crossings(pony: Node3D, skeleton: Skeleton3D, current: StringName, now: float, forward: bool, expected: float) -> void:
	if current != _clip:
		_clip = current
		var entry: Array = _table.get(current, [])
		if entry.is_empty():
			_plants = PackedFloat64Array()
			reset_cursor()
			return
		_plants = entry[0]
		_lifts = entry[1]
		_plant_soles = entry[2]
		_lift_soles = entry[3]
		_hooves = entry[4]
		_order = entry[5]
		_reverse_order = entry[6]
		_switch_at = _travelled
	if _plants.is_empty():
		return
	var before := _previous
	_previous = now
	if expected <= 0.0 or not is_finite(expected) or not is_finite(now):
		return
	var direction := 1.0 if forward else -1.0
	if before < 0.0:
		# After a handoff count this step's executed travel only.
		before = fposmod(now - direction * expected, 1.0)
	var span := (now - before) * direction
	span += roundf(expected - span)
	# A reset, manual seek or rebind cannot be a landing. A genuine long
	# advance, including a complete cycle, is identified by its signed time.
	if absf(span - expected) > 0.00001:
		reset_cursor()
		_previous = now
		return
	var events := _plants if forward else _lifts
	var order := _order if forward else _reverse_order
	# Strictly after the old cursor, through and including the new one,
	# in playback order. In reverse a lift is the new touchdown.
	var start := 0
	while start < 4 and (events[order[start]] - before) * direction <= 0.0:
		start += 1
	var index := start
	while true:
		var i := order[index % 4]
		var offset := (events[i] - before) * direction + floori(index / 4.0)
		if offset > span:
			break
		var hoof := _hooves[i]
		var contact := _travelled + offset
		# A gait change can move the same leg's touchdown just ahead
		# of the preserved phase. Never retrigger that outgoing plant.
		if _last_contact[hoof] > _switch_at or contact - _last_contact[hoof] >= 0.25:
			_last_contact[hoof] = contact
			pony.hoof_planted.emit(skeleton.global_transform * (_plant_soles[i] if forward else _lift_soles[i]))
		index += 1
	_travelled += span


## HERO: the contact model planted hoof `i` (its probe hit `at`); sound it once the shown hoof is down.
func plant(i: int, at: Vector3) -> void:
	if i < 0 or i >= 4:
		return
	_pending[i] = 1
	_pending_at[i] = at
	_waited[i] = 0.0


## A moving support carried the pony and her feet (pony_locomotion.gd _follow_moving_support):
## carry the waiting plants too, so they sound where the hoof now is and still see it arrive.
func carry(motion: Transform3D) -> void:
	for i in 4:
		_pending_at[i] = motion * _pending_at[i]
		_last_target[i] = motion * _last_target[i]


## The native contact pass reports positions only: each goes to the planted foot locked nearest it.
## Known gap: hoof_contacts.cpp records a plant before a gait switch can unplant the same foot,
## so such a plant goes to another planted hoof; returning hoof indices needs a native rebuild.
func plant_native(pony: Node3D, positions: PackedVector3Array) -> void:
	var feet: Array = pony.feet
	for at in positions:
		var hoof := -1
		var best := INF
		for i in feet.size():
			var foot: Dictionary = feet[i]
			if not bool(foot.planted): continue
			var lock: Vector3 = foot.lock
			var d := lock.distance_squared_to(at)
			if d < best:
				best = d
				hoof = i
		plant(hoof, at)


## HERO without the hoof solver (pony_locomotion.gd HOOF_SOLVER, Anon 2026-12-03: "no solver" means
## only no HOOF solver): no contact pass plants anything, so a hoof plants when its animated sole comes
## down to the ground plane under the pony (within POSE_PLANT of it, after rising POSE_LIFT above it).
## soles: world positions of the four soles this step; ground_y: the floor under her.
const POSE_PLANT := 0.025
const POSE_LIFT := 0.05
var _lifted := PackedByteArray([0, 0, 0, 0])

func hero_pose(pony: Node3D, soles: PackedVector3Array, ground_y: float) -> void:
	var camera: Camera3D = PLAYER_VIEW.camera(pony)
	if camera == null or camera.global_position.distance_squared_to(pony.global_position) > AUDIBLE_DISTANCE * AUDIBLE_DISTANCE: return
	var scale: float = pony.body_scale
	for i in mini(4, soles.size()):
		var up := soles[i].y - ground_y
		if _lifted[i] and up <= POSE_PLANT * scale:
			_lifted[i] = 0
			pony.hoof_planted.emit(Vector3(soles[i].x, ground_y, soles[i].z))
		elif not _lifted[i] and up >= POSE_LIFT * scale:
			_lifted[i] = 1


## HERO, after every contact pass: emit the waiting plants whose shown hoof has arrived.
func hero(pony: Node3D, delta: float) -> void:
	var feet: Array = pony.feet
	if feet.size() != 4:
		return
	var scale: float = pony.body_scale
	var drift: float = (HERO_SPEED * scale + HERO_SPEED_SHARE * float(pony.actual_speed)) * delta
	for i in 4:
		var foot: Dictionary = feet[i]
		var target: Vector3 = foot.target
		if _pending[i]:
			_waited[i] += delta
			var landing: Vector3 = foot.landing
			var arrived := target.y - landing.y <= HERO_HEIGHT * scale and delta > 0.0 \
				and target.distance_to(_last_target[i]) <= drift
			if arrived or not bool(foot.planted) or _waited[i] >= HERO_WAIT:
				if not arrived: hero_forced += 1
				_pending[i] = 0
				pony.hoof_planted.emit(_pending_at[i])
		_last_target[i] = target
