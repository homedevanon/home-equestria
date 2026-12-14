extends Node
## Rarity's Cave. A little cave (the mod's own model, no floor: the terrain is its floor) lies in
## the hills north-east of Ponyville, its mouth facing south-west. Its walls hold gem spots (empties
## gem1, gem2, ... in the model): most days a few plain rocks and a few gems you can only look at.
## Now and then (any season) Rarity writes Anon a letter asking him to stop by the Carousel Boutique
## (a favour, reward "thanks", so the game never pays automatically). She waits at her front door,
## hands him a small pick and a basket, and asks whether he leads the way or she takes him. She goes
## with him into the cave, but only as far as the fork. During the favour 25 spots hold rocks: crack
## one with the pick and a gem shows in the wall (about one rock in four is empty); take the gem and
## it goes into the basket, which fills up as you go. With fifteen gems, give Rarity the basket: she
## offers him a few bits; her AI only pays ([pay_player]) if he accepts.
## The pick and basket are data: merge/world/food/definitions.json, tagged "tool" in
## merge/world/inventory/item_tags.json so they cannot be gifted or sold. The favour's notebook words
## come from merge/world/mechanics/data/events.json.

const MOD := "raritys_cave"
const MODELS := "res://mods/raritys_cave/models/%s.glb"
const PICK := "food:gem-pick"
const BASKET := "food:gem-basket"
const RARITY := "rarity"
const FAVOUR := "event:raritys_cave"
const FAVOUR_WHY := "she needs help gathering gems for a new design"
const FAVOUR_HOURS := 24.0
const OFFER_BITS := 15
const NEED := 15

## When she asks: any season, on a day that rolls under ASK_CHANCE, at least COOLDOWN_DAYS after the
## last time, from ASK_HOUR in the morning.
const ASK_CHANCE := 0.2         # user 2026-11-17: 20% (was 25%)
const COOLDOWN_DAYS := 6
const ASK_HOUR := 7.0

## The cave mouth (the model's origin) stands here (user 2026-11-14), facing south-west: the model's
## mouth faces +Z, turned by CAVE_YAW to (-X, +Z). y comes from the terrain. The cave is then tilted to
## the ground's slope (a plane fitted through FIT_POINTS, cave-local x/z) and sunk by SINK so its walls
## never float above the ground.
const CAVE_AT := Vector3(460.0, 0.0, -450.0)
const CAVE_YAW := -PI / 4.0
const SINK := 0.1
const FIT_POINTS := [Vector2(0, 1), Vector2(0, -6), Vector2(-2, -12), Vector2(2, -12), Vector2(0, -17), Vector2(-5, -19),
	Vector2(5, -19), Vector2(-9, -22), Vector2(-14, -25), Vector2(0, -27), Vector2(0, -36), Vector2(8, -21), Vector2(12, -23)]
## The cave's rooms in cave-local x/z, as strips (from, to, width): no grass grows there, and a
## darkness probe keeps the daylight's ambient out.
const SECTIONS := [
	{"from": Vector2(0.0, 0.5), "to": Vector2(0.0, -13.0), "width": 7.4},     # entrance tunnel
	{"from": Vector2(-7.5, -17.0), "to": Vector2(8.5, -17.0), "width": 9.0},  # the fork
	{"from": Vector2(0.0, -21.0), "to": Vector2(0.0, -38.2), "width": 7.4},   # north branch
	{"from": Vector2(-5.0, -19.5), "to": Vector2(-16.5, -25.5), "width": 7.0}, # west branch
	{"from": Vector2(3.5, -19.0), "to": Vector2(14.0, -23.5), "width": 7.0},  # east branch
]
const ROOM_HEIGHT := 4.8
const DARK := Color(0.02, 0.02, 0.026)
## Where Rarity stops: the model's empties "Rarity_wait" (at the mouth) and "Rarity_fork", or these.
const WAIT_LOCAL := Vector3(0.0, 0.0, 3.5)
const FORK_LOCAL := Vector3(0.0, 0.0, -17.5)
const LANTERN_LIGHT := Color(1.0, 0.72, 0.38)
## User 2026-11-14: tried energy 3.5, range 10, glass x4: "a bit too bright", back to these. The
## lantern frames cast no shadow, so the light reaches the walls.
const LANTERN_ENERGY := 1.4
const LANTERN_RANGE := 7.0
const LANTERN_GLOW := 1.0
## The cave's own floor: a thin sheet FLOOR_LIFT above the terrain (which ignores the cave's
## darkness), in FLOOR_STEP cells, wherever the cave's rock is overhead.
const FLOOR_LIFT := 0.03
const FLOOR_STEP := 0.5
const FLOOR_UV := 0.5

const GEM_TYPES := ["ruby", "sapphire", "emerald", "amethyst", "diamond"]
const FAVOUR_ROCKS := 25
const EMPTY_ROCKS := 6
const DECOR_ROCKS := 10
const DECOR_GEMS := 4

## Where the gems lie in the basket (basket model space). The basket is about 0.40 m deep (inside
## about 0.38 x 0.34 m near the top), so gems on its floor could only be seen from straight above
## (user 2026-11-14: only visible when set down); they lie near the rim instead, as if on a cloth.
const BASKET_SLOTS := [
	Vector3(0.0, 0.29, 0.0), Vector3(-0.11, 0.28, -0.09), Vector3(0.11, 0.28, 0.09),
	Vector3(0.11, 0.28, -0.09), Vector3(-0.11, 0.28, 0.09), Vector3(0.0, 0.28, -0.1),
	Vector3(0.0, 0.28, 0.1), Vector3(-0.12, 0.28, 0.0), Vector3(0.12, 0.28, 0.0),
	Vector3(-0.06, 0.33, -0.05), Vector3(0.06, 0.33, 0.05), Vector3(0.06, 0.33, -0.05),
	Vector3(-0.06, 0.33, 0.05), Vector3(0.0, 0.36, 0.0), Vector3(0.11, 0.33, 0.0)]
const BASKET_GEM_SCALE := 0.85

## The Carousel Boutique's front door, outside, if its house interior cannot be found.
## Where Rarity waits for Anon at the Boutique (user 2026-11-14); y comes from the terrain.
const DOOR_AT := Vector3(49.0, -13.1, -177.0)
## With the game's bundled Ponyville Overhaul on (0.3.2) the Boutique moved: the user's spot for her
## then is X 104 Z -104 (2026-11-28). A switched-off overhaul is not mounted, so its migration
## script tells too.
const OV_DOOR_AT := Vector3(104.0, -12.0, -104.0)
const OVERHAUL := "ponyville_overhaul"
const OVERHAUL_MARK := "res://world/towns/ponyville/overhaul_migration.gd"
## The mod's id before it was renamed (2026-11-14): its favour, story hold and state are cleared.
const OLD_ID := "rarity_gems"

const SHOW_DISTANCE := 450.0
const SMALL_SHOW := 60.0
const FADE_MARGIN := 6.0

const ROCK_REACH := 2.6         # desktop, from the camera
const ROCK_AIM := 0.22
const GEM_REACH := 2.4
const GEM_AIM := 0.15
const RARITY_REACH := 3.2
const RARITY_AIM := 0.6
const VR_PICK_REACH := 0.4      # the held pick near a rock
const VR_GEM_REACH := 0.15      # a hand near a gem
const VR_GIVE_REACH := 0.9      # the held basket near Rarity
const HAND_REACH := 3.0         # Anon this close to Rarity at her door: she hands him the pick and basket

const HAND_OVER := preload("res://world/mechanics/hand_over.gd")
const FACTS := preload("res://world/mechanics/facts.gd")
const ASKS := preload("res://world/mechanics/asks/asks.gd")
const LEDGER := preload("res://world/mechanics/ledger.gd")
const ITEM_CATALOG := preload("res://world/inventory/item_catalog.gd")
const DEV := preload("res://world/dev_tools.gd")
const ESSENCE := preload("res://world/life/essence.gd")
const LIFE_CORE := preload("res://world/life/living_world.gd")
const LETTER_POST := preload("res://world/letters/letter_post.gd")
const LETTER_STORE := preload("res://world/letters/letter_store.gd")

const STONE_SOUNDS := ["res://world/audio/designed/environment/stone_01.ogg", "res://world/audio/designed/environment/stone_02.ogg",
	"res://world/audio/designed/environment/stone_03.ogg", "res://world/audio/designed/environment/stone_04.ogg"]
const STRIKE_SOUNDS := ["res://world/audio/designed/foley/metal_01.res", "res://world/audio/designed/foley/metal_02.res",
	"res://world/audio/designed/foley/metal_03.res"]
const GEM_SOUNDS := ["res://world/audio/designed/foley/glass_01.res", "res://world/audio/designed/foley/glass_02.res",
	"res://world/audio/designed/foley/glass_03.res"]

## Rarity's walk: "door" (waiting outside the Boutique), "follow" (Anon leads), "lead" (she takes
## him), "cave" (walking in to the fork), "fork" (waiting there).
const OWNER := "raritys_cave:"
const ENCOUNTER := "raritys_cave:%s"
const RELEASE_AFTER := 45.0
const WAIT_REASON := "Waiting for Anon's help with the gems"
const LETTER_TEXT := "Darling Anon,\nWould you be a dear and stop by the Carousel Boutique when you have a moment? I have a little favour to ask, and I promise it is far more exciting than it sounds!\nYours,\nRarity"
const KNOWS_JOB := "You are working on a new design and need fifteen gems for it. In the hills north-east of Ponyville there is a little cave (your gem cave) whose walls are dotted with rocks that hide gems: crack one open with a pick and there may be a ruby, a sapphire, an emerald, an amethyst or even a diamond inside, though some rocks hold nothing at all."
const KNOWS_DOOR := "You wrote Anon a short letter only asking him to stop by the Boutique, so he does not know the job yet. You wait for him outside the Boutique. When he greets you, tell him what you need: fifteen gems from your gem cave for the new design, and you would much rather not spend all day crouched in a dusty cave chipping at rocks yourself (your hooves, darling, your mane!). Then ask him whether he is able to help you. Do not hand him anything yet. If he says yes: tell him you do hope his schedule is open today, because this may take the two of you quite a while; then explain that he will crack open the rocks in the cave with a small pick and put the gems he finds in a basket until it holds fifteen, and say you are handing him the pick and the basket now (they reach him by themselves; never use a tag for that). If he says no: accept it graciously, no hard feelings, and the favour is off."
const KNOWS_DECLINED := "Anon said he cannot help with the gems today. Accept it graciously, with no hard feelings; the favour is off."
const KNOWS_HANDED := "Anon now has your small gem pick and the basket. Ask him whether he would like to lead the way to the cave, or would rather you take him there. If he wants to lead, answer with [follow: player]. If he wants you to take him, answer with [lead: player, landmark:gem_cave]."
const KNOWS_GOING := "Anon has the pick and the basket, and the two of you are on your way to the gem cave."
const KNOWS_INTO := "You and Anon have reached the gem cave, and you are walking in with him as far as the fork where it splits three ways; you will not go any further than the fork."
const KNOWS_FORK := "You came into the gem cave with Anon and wait at the fork where it splits three ways; you will not go any further (far too dark, dusty and full of cobwebs for you). He cracks open the rocks in the three tunnels with the pick and puts the gems in the basket, then brings you the basket when it holds fifteen. Cheer him on and enjoy hearing what he finds."

## Anon's answer to "can you help?", from his own words to her (the model has no tag for it).
## Checked in order: the first list that has a match decides.
const SAYS_YES := ["no problem", "of course", "why not", "count me in", "happy to", "glad to", "i'd love", "i would love",
	"i can help", "i'll help", "i will help", "let's do it", "lets do it", "absolutely", "definitely", "certainly", "yes", "yeah",
	"yep", "yup", "sure", "okay", "ok", "alright", "all right", "i can"]
const SAYS_NO := ["can't", "cannot", "can not", "not today", "not right now", "maybe later", "rather not", "don't have time",
	"too busy", "i'm busy", "im busy", "sorry", "no", "nope", "nah", "i won't", "i will not"]
const NEAR_TALK := 7.0          # Anon this close to her: his words are for her
## Once he said yes, the pick and basket reach him while she says so: her next line starts, plus a
## little reading time; or HAND_FALLBACK seconds after his yes if no line comes.
const HAND_FALLBACK := 15.0
## A hand busy when she gives the pick (a conversation, a pony held): it moves into his hand as soon
## as one is free, for this long.
const PICK_HAND_WAIT := 30.0
## Stuck on the way (a rail track, a fence): no headway for STUCK_AFTER seconds and she is set down
## HOP metres further on.
const STUCK_AFTER := 7.0
const HOP := 3.5
const STUCK_PLANNING := 6.0

## The grab router (world/inventory/grab_router.gd) only asks providers whose `inventory` is the player's.
var inventory: Node
var _game: Node
var _cave: Node3D               # every node this mod places hangs under this, at the cave's transform
var _tri: TriangleMesh          # the cave mesh, cave-local, for wall directions
var _spots := {}                # "7" -> {"at": Vector3, "basis": Basis, "holder": Node3D, "sig": String}
var _wait_local := WAIT_LOCAL
var _fork_local := FORK_LOCAL
var _placed := false
var _cleared_foliage := false
var _retry := 0.0
var _vr_check := 0.0
var _release_in := -1.0
var _choice_seen := ""          # the navigator owner whose choice was already read
var _waiting_for_anon := false  # leading him, she stopped for him to catch up
var _old_cleared := false       # the old rarity_gems leftovers were looked for this world
var _director: Node             # the conversation director whose signals this mod listens to
var _hand_at := -1.0            # clock seconds when the pick and basket go to Anon, -1 = not due
var _pick_hand_until := -1.0     # clock seconds until which the pick still moves into a free hand
var _stuck_mark := Vector3.INF  # where Rarity was when headway was last seen
var _stuck_time := 0.0
var _nav_box := AABB()           # the cave mesh bounds (cave-local) for the walk grid
var _renav_done := false        # the walk grid was told about the cave this world
var _follow_serial := 0
var _follow_at := -100.0          # when the game's follow was last handed to her


func _ready() -> void:
	add_to_group("grab_providers")
	add_to_group("interaction_hint_sources")
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_physics_process(false)
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_clear()
	_game = game
	inventory = game.get("inventory") as Node
	_retry = 0.0
	_listen(game.get("director") as Node)
	set_physics_process(true)


func _on_closed(_game_node: Node) -> void:
	_clear()
	_game = null
	inventory = null
	set_physics_process(false)


func _exit_tree() -> void:
	# Switched off mid-game: Rarity gets her day back.
	if is_instance_valid(_game) and _game.is_inside_tree(): _release_rarity()
	_clear()


func _clear() -> void:
	if is_inside_tree(): get_tree().call_group("grass_footprints", "remove_exclusion", OWNER + "cave")
	for index in SECTIONS.size():
		if is_inside_tree(): get_tree().call_group("grass_footprints", "remove_exclusion", OWNER + "cave%d" % index)
	if is_instance_valid(_cave): _cave.queue_free()
	_cave = null
	_tri = null
	_spots = {}
	_placed = false
	_cleared_foliage = false
	_old_cleared = false
	_hand_at = -1.0
	_stuck_mark = Vector3.INF
	_pick_hand_until = -1.0
	_stuck_time = 0.0
	_listen(null)
	_renav_done = false


func _state() -> Dictionary:
	return Mods.state(MOD)


func _today() -> int:
	return int(FACTS.clock().day)


func _hours() -> float:
	return float(FACTS.clock().hours)


func _active() -> bool:
	return bool(_state().get("active", false))


func _list(key: String) -> Array:
	var state := _state()
	if not state.get(key) is Array: state[key] = []
	return state[key]


func _layout() -> Dictionary:
	var state := _state()
	if not state.get("layout") is Dictionary: state["layout"] = {}
	return state.layout


func _phase() -> String:
	return str(_state().get("phase", ""))


func _set_phase(phase: String) -> void:
	_state()["phase"] = phase
	if phase in ["lead", "cave"]: _renav()
	Mods.save_changed()
	print("[raritys_cave] Rarity: ", phase)


## Once a second: place the cave (the terrain must answer first), roll the day, keep the favour,
## the rocks and Rarity in step. In VR, the pick, the hands and the basket are checked more often.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_vr_check -= delta
	if _vr_check <= 0.0:
		_vr_check = 0.2
		_vr_check_hands()
	_retry -= delta
	if _retry > 0.0: return
	_retry = 1.0
	if not _placed and not _place_cave(): return
	if not _cleared_foliage: _clear_foliage()
	if not _old_cleared: _old_cleared = _clear_old_id()
	if not _renav_done: _renav_done = _renav()
	_roll_day()
	_start_if_due()
	_check_favour()
	_refresh_spots()
	_update_baskets()
	if _pick_hand_until > 0.0: _retry_pick_hand()
	_keep_rarity()


# --- the cave -----------------------------------------------------------------------------------------

func _terrain_y(at: Vector3) -> Variant:
	var height := WorldTerrain.instance.height_at(at) if is_instance_valid(WorldTerrain.instance) else NAN
	return height if is_finite(height) else null


## Builds the cave, its lanterns, darkness and spots. False while the terrain there has not loaded
## yet (tried again next second).
func _place_cave() -> bool:
	var yaw := Basis(Vector3.UP, CAVE_YAW)
	var origin_y: Variant = _terrain_y(CAVE_AT)
	if origin_y == null: return false
	# The ground under the cave as a plane, cave-local: rise = a*x + b*z + c.
	var samples: Array = []
	for point: Vector2 in FIT_POINTS:
		var y: Variant = _terrain_y(CAVE_AT + yaw * Vector3(point.x, 0.0, point.y))
		if y == null: return false
		samples.append(Vector3(point.x, float(y) - float(origin_y), point.y))
	var plane := _fit_plane(samples)
	var scene := load(MODELS % "gem_cave") as PackedScene
	if scene == null:
		push_warning("[raritys_cave] missing the cave model")
		_placed = true
		return false
	var up := Vector3(-plane.x, 1.0, -plane.y).normalized()
	var basis := yaw * Basis(Quaternion(Vector3.UP, up))
	_cave = Node3D.new()
	_cave.name = "RarityGemCave"
	add_child(_cave)
	_cave.global_transform = Transform3D(basis, Vector3(CAVE_AT.x, float(origin_y) + plane.z - SINK, CAVE_AT.z))
	var model: Node3D = scene.instantiate()
	_cave.add_child(model)
	var mesh_node := model.find_child("Cave", true, false) as MeshInstance3D
	if mesh_node == null:
		for node: Node in model.find_children("*", "MeshInstance3D", true, false):
			mesh_node = node as MeshInstance3D
			break
	if mesh_node != null and mesh_node.mesh != null:
		var mesh_xf := _relative(mesh_node, model)
		_add_walls(mesh_node.mesh, mesh_xf)
		_tri = _local_triangles(mesh_node.mesh, mesh_xf)
		_far_fade(mesh_node, SHOW_DISTANCE)
		_add_floor(mesh_node.mesh)
	# The model's empties: gem spots, lantern hooks, Rarity's spots.
	var gem_nodes := {}
	var lanterns: Array = []
	for node: Node in model.find_children("*", "Node3D", true, false):
		if node is MeshInstance3D: continue
		var name_lower := str(node.name).to_lower()
		var local := _relative(node as Node3D, model).origin
		if name_lower.begins_with("gem"):
			var digits := name_lower.trim_prefix("gem").trim_prefix("_").trim_prefix("spot").trim_prefix("_")
			if digits.is_valid_int(): gem_nodes[str(int(digits))] = local
		elif name_lower.begins_with("lantern"): lanterns.append(local)
		elif name_lower.begins_with("rarity_wait") or name_lower.begins_with("rarity wait"): _wait_local = local
		elif name_lower.begins_with("rarity_fork") or name_lower.begins_with("rarity fork"): _fork_local = local
	for local: Vector3 in lanterns: _add_lantern(local)
	for key: String in gem_nodes: _add_spot(key, gem_nodes[key])
	_add_darkness()
	_add_landmark()
	_nav_box = mesh_node.mesh.get_aabb() if mesh_node != null and mesh_node.mesh != null else AABB()
	_placed = true
	if _layout().is_empty(): _decor_layout(_today())
	print("[raritys_cave] cave placed (%d gem spots, %d lanterns, tilt %.1f deg)" % [_spots.size(), lanterns.size(), rad_to_deg(up.angle_to(Vector3.UP))])
	return true


## Least squares rise = a*x + b*z + c through cave-local samples (x, rise, z); returns (a, b, c).
static func _fit_plane(samples: Array) -> Vector3:
	var sxx := 0.0; var sxz := 0.0; var szz := 0.0; var sx := 0.0; var sz := 0.0
	var sxy := 0.0; var szy := 0.0; var sy := 0.0
	for p: Vector3 in samples:
		sxx += p.x * p.x; sxz += p.x * p.z; szz += p.z * p.z; sx += p.x; sz += p.z
		sxy += p.x * p.y; szy += p.z * p.y; sy += p.y
	var m := Basis(Vector3(sxx, sxz, sx), Vector3(sxz, szz, sz), Vector3(sx, sz, float(samples.size())))
	if absf(m.determinant()) < 0.0001: return Vector3.ZERO
	return m.inverse() * Vector3(sxy, szy, sy)


## `node`'s transform relative to `root` (the model's scale on empties is dropped).
static func _relative(node: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var at: Node = node
	while at != null and at != root:
		if at is Node3D: xf = (at as Node3D).transform * xf
		at = at.get_parent()
	return xf


## Solid walls and roof: a trimesh body over the cave mesh (the floor is the terrain's own).
func _add_walls(mesh: Mesh, mesh_xf: Transform3D) -> void:
	var faces := mesh.get_faces()
	for i in faces.size(): faces[i] = mesh_xf * faces[i]
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var body := StaticBody3D.new()
	body.name = "CaveWalls"
	# Roof and walls only for the ponies' walk grid: it keeps two floor spans per column, and the hill's top
	# and the cave ceiling used both, so the floor inside was never sampled and Rarity could not walk
	# in (test 2026-11-14). The spa does the same (world/minigames/spa/spa_venue.gd).
	body.set_meta("navigation_ceiling", true)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	_cave.add_child(body)


## The terrain draws itself with its own lighting, so the cave's darkness misses it (user
## 2026-11-14: "the floor isnt dark enough"). This sheet follows the ground FLOOR_LIFT above it
## under every cell with cave rock overhead, in the cave's inside material; walls hide its edges.
## Only visual: Anon and the ponies still stand on the terrain.
func _add_floor(cave_mesh: Mesh) -> void:
	if _tri == null: return
	var box := cave_mesh.get_aabb()
	var to_local := _cave.global_transform.affine_inverse()
	var columns := int(ceil(box.size.x / FLOOR_STEP)) + 1
	var rows := int(ceil(box.size.z / FLOOR_STEP)) + 1
	var heights := PackedFloat32Array()
	var inside := PackedByteArray()
	heights.resize(columns * rows)
	inside.resize(columns * rows)
	for j in rows:
		for i in columns:
			var local := Vector3(box.position.x + i * FLOOR_STEP, 0.0, box.position.z + j * FLOOR_STEP)
			var covered := not _tri.intersect_ray(local + Vector3(0.0, 0.05, 0.0), Vector3.UP).is_empty()
			inside[j * columns + i] = 1 if covered else 0
			var ground: Variant = _terrain_y(_cave.global_transform * local)
			var y := 0.0
			if ground != null:
				var world := _cave.global_transform * local
				y = (to_local * Vector3(world.x, float(ground), world.z)).y
			heights[j * columns + i] = y + FLOOR_LIFT
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cells := 0
	for j in rows - 1:
		for i in columns - 1:
			var corners := [j * columns + i, j * columns + i + 1, (j + 1) * columns + i + 1, (j + 1) * columns + i]
			var any := false
			for c: int in corners: any = any or inside[c] == 1
			if not any: continue
			cells += 1
			var points: Array = []
			for c: int in corners:
				var x := box.position.x + (c % columns) * FLOOR_STEP
				var z := box.position.z + (c / columns) * FLOOR_STEP
				points.append(Vector3(x, heights[c], z))
			for k: int in [0, 1, 2, 0, 2, 3]:   # clockwise from above: facing up
				var p: Vector3 = points[k]
				tool.set_uv(Vector2(p.x, p.z) * FLOOR_UV)
				tool.add_vertex(p)
	print("[raritys_cave] cave floor: %d cells (%d x %d grid)" % [cells, columns, rows])
	if cells == 0: return
	tool.generate_normals()
	tool.generate_tangents()
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "CaveFloor"
	floor_mesh.mesh = tool.commit()
	floor_mesh.material_override = _inside_material(cave_mesh)
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cave.add_child(floor_mesh)
	_far_fade(floor_mesh, SMALL_SHOW * 2.0)


## The cave mesh's inside material ("CaveInside"), else a plain dark rock.
static func _inside_material(cave_mesh: Mesh) -> Material:
	for surface in cave_mesh.get_surface_count():
		var material := cave_mesh.surface_get_material(surface)
		if material != null and "inside" in material.resource_name.to_lower(): return material
	var rock := StandardMaterial3D.new()
	rock.albedo_color = Color(0.3, 0.27, 0.24)
	rock.roughness = 1.0
	return rock


static func _local_triangles(mesh: Mesh, mesh_xf: Transform3D) -> TriangleMesh:
	var faces := mesh.get_faces()
	for i in faces.size(): faces[i] = mesh_xf * faces[i]
	var tri := TriangleMesh.new()
	tri.create_from_faces(faces)
	return tri


## A lantern hanging plumb from a ceiling hook, with a warm light.
func _add_lantern(local: Vector3) -> void:
	var holder := Node3D.new()
	holder.name = "Lantern"
	_cave.add_child(holder)
	holder.global_transform = Transform3D(Basis(Vector3.UP, CAVE_YAW), _cave.global_transform * local)
	var scene := load(MODELS % "cave_lantern") as PackedScene
	if scene != null:
		var lantern: Node3D = scene.instantiate()
		holder.add_child(lantern)
		_far_fade(lantern, SMALL_SHOW)
		# The frame must not shadow its own light, and the glass glows brighter than in the file.
		for node: Node in lantern.find_children("*", "MeshInstance3D", true, false):
			var part := node as MeshInstance3D
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if part.mesh == null: continue
			for surface in part.mesh.get_surface_count():
				var material := part.mesh.surface_get_material(surface) as BaseMaterial3D
				if material == null or not material.emission_enabled: continue
				var brighter := material.duplicate() as BaseMaterial3D
				brighter.emission_energy_multiplier = material.emission_energy_multiplier * LANTERN_GLOW
				part.set_surface_override_material(surface, brighter)
	var light := OmniLight3D.new()
	light.light_color = LANTERN_LIGHT
	light.light_energy = LANTERN_ENERGY
	light.omni_range = LANTERN_RANGE
	light.omni_attenuation = 0.9
	light.shadow_enabled = true
	light.distance_fade_enabled = true
	light.distance_fade_begin = 50.0
	light.distance_fade_length = 10.0
	light.light_bake_mode = Light3D.BAKE_DISABLED
	holder.add_child(light)
	light.position = Vector3(0.0, -0.45, 0.0)


## One gem spot: which way is out of the wall (the side with the most open space), and a holder there.
func _add_spot(key: String, local: Vector3) -> void:
	var out := _open_side(local)
	var spin := float(int(key) * 2654435761 % 6283) / 1000.0
	var up_global := (_cave.global_basis * out).normalized()
	var basis := Basis(Quaternion(Vector3.UP, up_global)) * Basis(Vector3.UP, spin)
	var holder := Node3D.new()
	holder.name = "Spot_" + key
	_cave.add_child(holder)
	holder.global_transform = Transform3D(basis, _cave.global_transform * local)
	_spots[key] = {"at": holder.global_position, "out": up_global, "holder": holder, "sig": ""}


## Cave-local direction from `local` out of the wall into the cave: the nearest wall face's normal,
## turned to the side of the room's middle line (the floorless cave lets rays out through the
## bottom, so open space alone says little).
func _open_side(local: Vector3) -> Vector3:
	var middle := _toward_middle(local)
	if _tri == null: return middle
	var best := INF
	var normal := Vector3.ZERO
	for i in 200:
		var y := 1.0 - (i + 0.5) / 100.0
		var r := sqrt(maxf(0.0, 1.0 - y * y))
		var t := i * 2.39996
		var hit := _tri.intersect_ray(local, Vector3(cos(t) * r, y, sin(t) * r))
		if hit.is_empty(): continue
		var distance := (hit.position as Vector3).distance_to(local)
		if distance < best:
			best = distance
			normal = hit.normal
	if best > 0.4 or normal.length() < 0.5: return middle
	normal = normal.normalized()
	if normal.dot(middle) < 0.0: normal = -normal
	return normal if normal.dot(middle) > 0.25 else (normal + middle).normalized()


## Cave-local level direction from `local` to the nearest point on a room's middle line.
static func _toward_middle(local: Vector3) -> Vector3:
	var p := Vector2(local.x, local.z)
	var best := INF
	var target := p
	for row: Dictionary in SECTIONS:
		var from: Vector2 = row.from
		var to: Vector2 = row.to
		var along := to - from
		var point := from + along * clampf((p - from).dot(along) / along.length_squared(), 0.0, 1.0)
		if p.distance_to(point) < best:
			best = p.distance_to(point)
			target = point
	var flat := target - p
	return Vector3(flat.x, 0.0, flat.y).normalized() if flat.length() > 0.05 else Vector3.UP


## No grass in the cave's rooms, and their ambient light kept dark (an interior reflection probe
## per room; the lanterns and gems light it).
func _add_darkness() -> void:
	for index in SECTIONS.size():
		var row: Dictionary = SECTIONS[index]
		var from: Vector2 = row.from
		var to: Vector2 = row.to
		var along := to - from
		var mid := (from + to) * 0.5
		var turn := Basis(Vector3.UP, atan2(-along.y, along.x))   # local x along the strip
		var probe := ReflectionProbe.new()
		probe.name = "Darkness%d" % index
		probe.size = Vector3(along.length() + 1.0, ROOM_HEIGHT, float(row.width))
		probe.interior = true
		probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		probe.ambient_color = DARK
		probe.ambient_color_energy = 1.0
		probe.intensity = 0.25
		probe.blend_distance = 0.5
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		_cave.add_child(probe)
		probe.transform = Transform3D(turn, Vector3(mid.x, ROOM_HEIGHT * 0.5, mid.y))
		var frame := _cave.global_transform * Transform3D(turn, Vector3(mid.x, 0.0, mid.y))
		get_tree().call_group("grass_footprints", "add_exclusion", OWNER + "cave%d" % index, frame,
			Vector2(along.length() * 0.5 + 0.5, float(row.width) * 0.5))


## "landmark:gem_cave" for the ponies' AI (world/navigation/place_directory.gd): an observable node
## with a NavigationAnchor at the cave mouth, so Rarity can [lead: player, landmark:gem_cave].
func _add_landmark() -> void:
	var mark := Node3D.new()
	mark.name = "GemCaveLandmark"
	mark.set_meta("ai_id", "gem_cave")
	mark.set_meta("ai_label", "Rarity's gem cave")
	_cave.add_child(mark)
	var anchor := Node3D.new()
	anchor.name = "NavigationAnchor"
	mark.add_child(anchor)
	anchor.global_position = _ground(_cave.global_transform * _wait_local)
	mark.add_to_group("ai_observable")


## A point on the terrain (the cave floor) under `at`.
func _ground(at: Vector3) -> Vector3:
	var y: Variant = _terrain_y(at)
	return Vector3(at.x, float(y) if y != null else at.y, at.z)


## Rebuilds the game's foliage cells over the cave once, now that its walls stand there (the
## foliage plants nothing where a downward ray meets a body).
func _clear_foliage() -> void:
	_cleared_foliage = true
	var area := Rect2(Vector2(CAVE_AT.x, CAVE_AT.z), Vector2.ZERO).grow(45.0)
	for habitat: Node in get_tree().get_nodes_in_group("bird_habitats"):
		if habitat.has_method("_rebuild_generated"): habitat.call("_rebuild_generated", area, 0.0)


func _in_cave(at: Vector3) -> bool:
	if not is_instance_valid(_cave): return false
	var local := _cave.global_transform.affine_inverse() * at
	if local.y < -2.0 or local.y > ROOM_HEIGHT + 1.0: return false
	for row: Dictionary in SECTIONS:
		var from: Vector2 = row.from
		var to: Vector2 = row.to
		var p := Vector2(local.x, local.z)
		var along := to - from
		var t := clampf((p - from).dot(along) / along.length_squared(), 0.0, 1.0)
		if p.distance_to(from + along * t) <= float(row.width) * 0.5: return true
	return false


func _wait_point() -> Vector3:
	return _ground(_cave.global_transform * _wait_local)


func _fork_point() -> Vector3:
	return _ground(_cave.global_transform * _fork_local)


# --- the rocks and gems -------------------------------------------------------------------------------

## A day without the favour: a few plain rocks and a few gems to look at, the same all day.
func _decor_layout(day: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("raritys_cave:%d" % day)
	var keys := _shuffled_keys(rng)
	var rocks := {}
	var gems := {}
	for i in mini(keys.size(), DECOR_ROCKS + DECOR_GEMS):
		if i < DECOR_ROCKS: rocks[keys[i]] = ""
		else: gems[keys[i]] = GEM_TYPES[rng.randi() % GEM_TYPES.size()]
	_state()["layout"] = {"day": day, "favour": false, "rocks": rocks, "gems": gems}
	_list("broken").clear()
	_list("taken").clear()
	Mods.save_changed()


## The favour's rocks: FAVOUR_ROCKS of the spots, EMPTY_ROCKS of them with nothing inside.
func _favour_layout() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var keys := _shuffled_keys(rng)
	var rocks := {}
	for i in mini(keys.size(), FAVOUR_ROCKS):
		rocks[keys[i]] = "" if i < EMPTY_ROCKS else GEM_TYPES[rng.randi() % GEM_TYPES.size()]
	_state()["layout"] = {"day": _today(), "favour": true, "rocks": rocks, "gems": {}}
	_list("broken").clear()
	_list("taken").clear()
	Mods.save_changed()


func _shuffled_keys(rng: RandomNumberGenerator) -> Array:
	var keys: Array = _spots.keys()
	keys.sort_custom(func(a, b): return int(a) < int(b))
	for i in range(keys.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Variant = keys[i]
		keys[i] = keys[j]
		keys[j] = swap
	return keys


## What a spot shows: "rock", "gem:<type>" or "".
func _spot_show(key: String) -> String:
	var layout := _layout()
	var rocks: Dictionary = layout.get("rocks", {})
	var gems: Dictionary = layout.get("gems", {})
	if rocks.has(key):
		if not _list("broken").has(key): return "rock"
		var inside := str(rocks[key])
		return "" if inside.is_empty() or _list("taken").has(key) else "gem:" + inside
	if gems.has(key): return "gem:" + str(gems[key])
	return ""


func _refresh_spots() -> void:
	for key: String in _spots:
		var spot: Dictionary = _spots[key]
		var show := _spot_show(key)
		if show == str(spot.sig): continue
		spot.sig = show
		var holder := spot.holder as Node3D
		for child: Node in holder.get_children(): child.queue_free()
		if show.is_empty(): continue
		var scene := load(MODELS % ("gem_rock" if show == "rock" else "gem_" + show.trim_prefix("gem:"))) as PackedScene
		if scene == null: continue
		var model: Node3D = scene.instantiate()
		holder.add_child(model)
		_far_fade(model, SMALL_SHOW)


## The point to aim at for a spot's rock or gem.
func _spot_point(key: String, rock: bool) -> Vector3:
	var spot: Dictionary = _spots[key]
	return (spot.at as Vector3) + (spot.out as Vector3) * (0.12 if rock else 0.06)


func _breakable(key: String) -> bool:
	return _active() and bool(_layout().get("favour", false)) and _spot_show(key) == "rock"


func _takeable(key: String) -> bool:
	return _active() and bool(_layout().get("favour", false)) and _spot_show(key).begins_with("gem:") \
		and _list("basket").size() < NEED and _owns(BASKET)


func _break(key: String, side: String) -> bool:
	if not _breakable(key): return false
	_list("broken").append(key)
	Mods.save_changed()
	var at := _spot_point(key, true)
	_play(STRIKE_SOUNDS, at, -4.0)
	_play(STONE_SOUNDS, at, 0.0)
	_chips(at, _spots[key].out)
	_refresh_spots()
	if not side.is_empty() and is_instance_valid(inventory) and inventory.has_method("_haptic"): inventory.call("_haptic", side)
	var inside := str((_layout().get("rocks", {}) as Dictionary).get(key, ""))
	print("[raritys_cave] rock %s cracked: %s" % [key, inside if not inside.is_empty() else "nothing inside"])
	return true


func _take(key: String, side: String) -> bool:
	if not _takeable(key): return false
	var kind := _spot_show(key).trim_prefix("gem:")
	_list("taken").append(key)
	_list("basket").append(kind)
	Mods.save_changed()
	_play(GEM_SOUNDS, _spot_point(key, false), -2.0)
	_refresh_spots()
	_update_baskets()
	if not side.is_empty() and is_instance_valid(inventory) and inventory.has_method("_haptic"): inventory.call("_haptic", side)
	print("[raritys_cave] %s into the basket (%d/%d)" % [kind, _list("basket").size(), NEED])
	return true


## A puff of rock chips flying out of the wall.
func _chips(at: Vector3, out: Vector3) -> void:
	if not is_instance_valid(_cave): return
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.amount = 18
	particles.lifetime = 0.9
	particles.explosiveness = 1.0
	particles.direction = out
	particles.spread = 55.0
	particles.initial_velocity_min = 1.2
	particles.initial_velocity_max = 2.8
	particles.scale_amount_min = 0.5
	particles.scale_amount_max = 1.3
	var chip := BoxMesh.new()
	chip.size = Vector3.ONE * 0.025
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.38, 0.33)
	material.roughness = 0.95
	chip.material = material
	particles.mesh = chip
	_cave.add_child(particles)
	particles.global_position = at
	particles.emitting = true
	get_tree().create_timer(2.0).timeout.connect(particles.queue_free)


func _play(paths: Array, at: Vector3, volume_db: float) -> void:
	if not is_instance_valid(_cave): return
	var stream := load(str(paths[randi() % paths.size()])) as AudioStream
	if stream == null: return
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = "WorldSFX" if AudioServer.get_bus_index("WorldSFX") >= 0 else "Master"
	player.volume_db = volume_db
	player.unit_size = 4.0
	player.pitch_scale = randf_range(0.92, 1.08)
	_cave.add_child(player)
	player.global_position = at
	player.finished.connect(player.queue_free)
	player.play()


# --- the basket fills up --------------------------------------------------------------------------

## Every basket of Anon's that is out of the briefcase (held or set down) shows the gems he took.
func _update_baskets() -> void:
	if not is_instance_valid(inventory): return
	var sig := ",".join(PackedStringArray(_list("basket")))
	var nodes: Array = []
	for bag: Variant in [inventory.get("held"), inventory.get("loose")]:
		if bag is Dictionary: nodes.append_array((bag as Dictionary).values())
	for item: Variant in nodes:
		if not is_instance_valid(item) or not item is Node: continue
		if ITEM_CATALOG.canonical(str((item as Node).get_meta("item_id", ""))) != BASKET: continue
		var visual: Variant = (item as Node).get_meta("food_visual") if (item as Node).has_meta("food_visual") else null
		if not visual is Node3D or not is_instance_valid(visual): continue
		var model: Variant = (visual as Node).get("_model")
		var parent: Node3D = model if model is Node3D and is_instance_valid(model) else visual
		var holder := parent.get_node_or_null("RarityGems") as Node3D
		if holder != null and str(holder.get_meta("sig", "")) == sig: continue
		if holder != null: holder.free()
		holder = Node3D.new()
		holder.name = "RarityGems"
		holder.set_meta("sig", sig)
		parent.add_child(holder)
		var gems := _list("basket")
		for i in mini(gems.size(), BASKET_SLOTS.size()):
			var scene := load(MODELS % ("gem_" + str(gems[i]))) as PackedScene
			if scene == null: continue
			var gem: Node3D = scene.instantiate()
			holder.add_child(gem)
			var tumble := Basis.from_euler(Vector3(PI * 0.5 * float(i % 2), float(i) * 1.7, PI * 0.35 * float(i % 3)))
			gem.transform = Transform3D(tumble.scaled(Vector3.ONE * BASKET_GEM_SCALE), BASKET_SLOTS[i])


# --- the day's roll and the favour --------------------------------------------------------------------

## Once a day, from ASK_HOUR: yesterday's rocks are gone (unless the favour is still going), new
## ones lie about, and does Rarity ask today?
func _roll_day() -> void:
	var today := _today()
	if int(_state().get("rolled_day", -1)) == today or _hours() < ASK_HOUR: return
	_state()["rolled_day"] = today
	if not _active(): _decor_layout(today)
	var since := today - int(_state().get("last_ask", -1000))
	if not _active() and since >= COOLDOWN_DAYS and _friends_with_anon(RARITY) and randf() < ASK_CHANCE:
		_state()["due_day"] = today
		print("[raritys_cave] Rarity asks today (day %d)" % today)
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
	var made := _ask_rarity(asks)
	if bool(made.get("ok", false)): _begin(str(made.id))


## Her favour (source "letter": the game then sends no note of its own) and her letter.
func _ask_rarity(asks: Node) -> Dictionary:
	var made: Dictionary = asks.create(RARITY, FAVOUR, "thanks", FAVOUR_WHY, "letter", FAVOUR_HOURS)
	if bool(made.get("ok", false)): _send_letter()
	return made


## Her note goes into the post due now: Derpy drops it in Anon's mailbox, or swoops in and hands it
## to him while he has no home (world/letters/courier/letter_courier.gd).
func _send_letter() -> void:
	var post := LETTER_POST.find(get_tree())
	if post == null:
		push_warning("[raritys_cave] no letter post; Rarity's letter was not sent")
		return
	var now := float(post.call("_now"))
	var id := LETTER_STORE.create(post.call("_context"), {"kind": "note", "from": RARITY, "to": "player", "stationery": "plain",
		"status": "scheduled", "text": LETTER_TEXT, "written_at": now, "due_at": now, "gist": "asking him to stop by the Carousel Boutique for a little favour", "ai": "fallback"})
	if id.is_empty(): return
	var context: Variant = post.call("_context")
	if context != null and (context as Node).has_method("record"):
		(context as Node).call("record", "letter_to_anon", "You wrote Anon a short note asking him to stop by the Carousel Boutique for a little favour.",
			[RARITY], [RARITY, "player"], "note:" + id)
	var courier: Variant = post.call("_courier")
	if courier != null: (courier as Node).call("schedule_drop", id, now)
	print("[raritys_cave] Rarity sent Anon a letter (%s)" % id)


func _begin(ask_id: String) -> void:
	var state := _state()
	state.erase("due_day")
	state["active"] = true
	state["ask_id"] = ask_id
	state["prev_last_ask"] = state.get("last_ask", -1000)
	state["last_ask"] = _today()
	state["handed"] = false
	state["talk"] = ""
	_list("basket").clear()
	_favour_layout()
	_set_phase("door")
	print("[raritys_cave] Rarity needs gems; favour ", ask_id)


## The favour gone from the notebook without Anon finishing (expired, cancelled): it just ends; her
## pick and basket go back to her.
func _check_favour() -> void:
	if not _active(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var id := str(_state().get("ask_id", ""))
	for row: Dictionary in asks.open_rows():
		if str(row.id) == id: return
	_end()
	_take_back()
	print("[raritys_cave] the favour closed without Anon finishing")


func _end() -> void:
	var state := _state()
	state["active"] = false
	state.erase("ask_id")
	state["phase"] = ""
	Mods.save_changed()


## Fifteen gems in the basket, handed to her: the favour is done (for her thanks, no automatic
## payment) and Rarity hears it and offers to pay him.
func _deliver(side: String) -> bool:
	if not _active() or _list("basket").size() < NEED: return false
	var found := _gem_words()
	_take_back()
	if not side.is_empty() and is_instance_valid(inventory) and inventory.has_method("_haptic"): inventory.call("_haptic", side)
	var asks := ASKS.of(get_tree())
	var id := str(_state().get("ask_id", ""))
	_end()
	_release_in = RELEASE_AFTER
	_state()["after"] = "fork"
	if asks != null and not id.is_empty():
		var closed: Dictionary = asks._close(id, "done")
		if not closed.is_empty(): closed["outcome"] = "Anon brought Rarity fifteen gems from the gem cave."
		var impressions: Variant = asks.context.get("impressions") if is_instance_valid(asks.context) else null
		if is_instance_valid(impressions): impressions.commit(RARITY, {"friendship": 2}, "ask:" + id)
		if is_instance_valid(asks.facts):
			asks.facts.add("ask_done", {"actor": "player", "target": RARITY, "ref": id},
				"Anon gathered fifteen gems for Rarity in the gem cave.", [RARITY, "player"])
	_offer_pay(asks, found)
	print("[raritys_cave] Anon gave Rarity the gems: ", found)
	return true


## "4 rubies, 3 sapphires, ..." for her reaction.
func _gem_words() -> String:
	var counts := {}
	for kind: Variant in _list("basket"): counts[str(kind)] = int(counts.get(str(kind), 0)) + 1
	var plural := {"ruby": "rubies", "sapphire": "sapphires", "emerald": "emeralds", "amethyst": "amethysts", "diamond": "diamonds"}
	var parts: PackedStringArray = []
	for kind: String in GEM_TYPES:
		if counts.has(kind): parts.append("%d %s" % [counts[kind], kind if int(counts[kind]) == 1 else str(plural[kind])])
	return ", ".join(parts)


func _offer_pay(asks: Node, found: String) -> void:
	var director: Variant = _game.get("director")
	if not is_instance_valid(director) or not (director as Node).has_method("told_paid"): return
	var purse := LEDGER.purse(asks.context, RARITY) if asks != null and is_instance_valid(asks.context) else OFFER_BITS
	var offer := mini(OFFER_BITS, purse)
	var note := "Anon just handed you the basket with fifteen gems from the cave (%s), the favour you asked him." % found
	if offer > 0:
		note += (" Thank him graciously and offer him %d bits for his trouble. Only hand them over with [pay_player: %d]" +
			" if he accepts; if he turns the money down, respect that and do not pay him.") % [offer, offer]
	else:
		note += " Thank him warmly; your purse is empty, so you cannot pay him today."
	(director as Node).call("told_paid", RARITY, note)


## Her pick and basket go back to her, wherever Anon keeps them.
func _take_back() -> void:
	for id: String in [PICK, BASKET]: _remove_all(id)
	_list("basket").clear()
	Mods.save_changed()


# --- Rarity: at her door, on the way, at the fork -----------------------------------------------------

func _keep_rarity() -> void:
	if _release_in > 0.0: _release_in -= 1.0
	var wanted := _active() or _release_in > 0.0
	if not wanted:
		if _state().has("held") or _state().has("paused"): _release_rarity()
		return
	if _active(): _state()["held"] = str(_state().get("ask_id", ""))
	var phase := _phase() if _active() else str(_state().get("after", "fork"))
	if phase.is_empty(): phase = "door"
	_keep_encounter(phase)
	var actor := _rarity()
	var player := _player_point()
	if actor == null:
		if _active():
			# Not loaded near Anon: she waits where her part of the trip has her.
			# On the way she went ahead to the cave mouth; once Anon is there she waits at the fork.
			if phase in ["follow", "lead"] and player.is_finite() and player.distance_to(_wait_point()) < 40.0:
				_set_phase("cave")
				phase = "cave"
			_park_essence(_door_spot() if phase == "door" else _wait_point() if phase in ["follow", "lead"] else _fork_point())
		return
	_lift_essence_pause()
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return
	match phase:
		"door": _at_door(actor, nav, player)
		"follow": _following(actor, nav, player)
		"lead": _leading(actor, nav, player)
		"cave": _walking_in(actor, nav)
		_: _steer(actor, nav, _fork_point(), _cave.global_transform * Vector3(0.0, 1.5, -26.0) if is_instance_valid(_cave) else Vector3.INF)


func _at_door(actor: Node3D, nav: Node, player: Vector3) -> void:
	var owner_now := str(nav.get("command_owner"))
	if bool(_state().get("handed", false)):
		# Her answer to "lead or be taken": the model's own [follow]/[lead] tag (owner "t<turn>-<i>-<type>").
		if owner_now != _choice_seen and (owner_now.ends_with("-follow") or owner_now.ends_with("-lead") or owner_now.ends_with("-go_to")):
			_choice_seen = owner_now
			_set_phase("follow" if owner_now.ends_with("-follow") else "lead")
			return
		# No answer, but Anon is setting off: she goes along.
		if player.is_finite() and player.distance_to(actor.global_position) > 15.0:
			_set_phase("follow")
			return
	elif str(_state().get("talk", "")) == "agreed" and _hand_at > 0.0 and _now() >= _hand_at:
		if player.is_finite() and player.distance_to(actor.global_position) <= NEAR_TALK: _hand_over()
	_steer(actor, nav, _door_spot(), player + Vector3(0.0, 1.0, 0.0) if player.is_finite() else Vector3.INF)


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


# --- what Anon says to her at the door --------------------------------------------------------------

## Hooks this mod to the conversation director: what Anon says (`transcript`) and what a pony says
## back (`reply`). null unhooks.
func _listen(director: Node) -> void:
	if is_instance_valid(_director):
		if _director.is_connected("transcript", _on_transcript): _director.disconnect("transcript", _on_transcript)
		if _director.is_connected("reply", _on_reply): _director.disconnect("reply", _on_reply)
	_director = director if is_instance_valid(director) and director.has_signal("transcript") and director.has_signal("reply") else null
	if _director != null:
		_director.connect("transcript", _on_transcript)
		_director.connect("reply", _on_reply)


func _talking_at_door() -> bool:
	return _active() and _phase() == "door" and not bool(_state().get("handed", false))


func _anon_near_rarity() -> bool:
	var actor := _rarity()
	var player := _player_point()
	return actor != null and player.is_finite() and player.distance_to(actor.global_position) <= NEAR_TALK


## Rarity spoke. Her first line to Anon at the door tells him the job and asks if he can help; the
## first line after his yes is the one where she hands the pick and basket over.
func _on_reply(id: String, text: String) -> void:
	if id != RARITY or not _talking_at_door() or not _anon_near_rarity(): return
	match str(_state().get("talk", "")):
		"":
			_state()["talk"] = "asked"
			Mods.save_changed()
			print("[raritys_cave] Rarity told Anon the job and asked for his help")
		"agreed":
			_hand_at = _now() + clampf(text.length() * 0.06, 3.0, 12.0)


## Anon said something. Who it was for is settled by the director in the same call, so it is read a
## moment later.
func _on_transcript(text: String) -> void:
	if _talking_at_door() and str(_state().get("talk", "")) in ["", "asked"]: call_deferred("_heard", text)


func _heard(text: String) -> void:
	if not _talking_at_door() or not is_instance_valid(_director) or str(_director.get("_current")) != RARITY or not _anon_near_rarity(): return
	var talk := str(_state().get("talk", ""))
	# A yes before she has asked (he offers straight away) counts too; a no only answers her question.
	var answer := _answer(text)
	if answer == "yes":
		_state()["talk"] = "agreed"
		Mods.save_changed()
		_hand_at = _now() + HAND_FALLBACK
		print("[raritys_cave] Anon agreed to help: ", text.left(60))
	elif answer == "no" and talk == "asked":
		_decline()
		print("[raritys_cave] Anon turned the favour down: ", text.left(60))


## "yes", "no" or "" for Anon's words.
static func _answer(text: String) -> String:
	var clean := ""
	for character in text.to_lower().replace("’", "'"):
		clean += character if (character >= "a" and character <= "z") or character == "'" else " "
	clean = " " + " ".join(clean.split(" ", false)) + " "
	for phrase: String in SAYS_YES:
		if (" %s " % phrase) in clean: return "yes"
	for phrase: String in SAYS_NO:
		if (" %s " % phrase) in clean: return "no"
	return ""


## He cannot help: the favour is called off and everything is as it was before she asked (no items,
## no rocks, her cooldown as before). She says her gracious line first, then goes back to her day.
func _decline() -> void:
	var asks := ASKS.of(get_tree())
	var id := str(_state().get("ask_id", ""))
	if asks != null and not id.is_empty(): asks._close(id, "cancelled")
	_state()["last_ask"] = _state().get("prev_last_ask", -1000)
	_end()
	_state()["after"] = "door"
	_decor_layout(_today())
	_release_in = 10.0
	var director: Variant = _game.get("director")
	if is_instance_valid(director) and (director as Node).has_method("told_paid"):
		(director as Node).call("told_paid", RARITY, KNOWS_DECLINED)


## The pick and the basket into Anon's hands (or briefcase), unless he has them already.
func _hand_over() -> void:
	if not is_instance_valid(inventory): return
	_hand_at = -1.0
	var store: Variant = inventory.get("inventory")
	if store == null: return
	# The basket goes into the briefcase; the pick into his hand (user 2026-11-14: both always landed
	# in the briefcase, the game only fills a free hand).
	if not _owns(BASKET) and int(store.call("grant", BASKET, 1)) < 0:
		push_warning("[raritys_cave] no room in Anon's briefcase for the basket")
		return
	var where := "had it"
	if not _owns(PICK):
		if int(store.call("grant", PICK, 1)) < 0:
			push_warning("[raritys_cave] no room in Anon's briefcase for the pick")
			return
		where = "hand" if _pick_to_hand() else "briefcase, into his hand when it is free"
		if where != "hand": _pick_hand_until = _now() + PICK_HAND_WAIT
	_state()["handed"] = true
	_state()["talk"] = "handed"
	Mods.save_changed()
	print("[raritys_cave] Rarity handed Anon the pick (%s) and the basket (briefcase)" % where)
	var director: Variant = _game.get("director")
	if is_instance_valid(director) and (director as Node).has_method("told_paid"):
		(director as Node).call("told_paid", RARITY, KNOWS_HANDED)


## The pick from the briefcase into Anon's hand (desktop: his one hand; VR: his right hand, else the
## left). Whatever that hand holds goes back into the briefcase first. False when no hand can take it
## right now (busy: holding a pony, the open case, an activity).
func _pick_to_hand() -> bool:
	if not is_instance_valid(inventory) or _held_id("desktop") == PICK or _held_id("right") == PICK or _held_id("left") == PICK: return true
	var store: Variant = inventory.get("inventory")
	var index := -1
	var slots: Variant = store.get("slots") if store != null else null
	if slots is Array:
		for i in (slots as Array).size():
			var slot: Variant = slots[i]
			if slot is Dictionary and ITEM_CATALOG.canonical(str((slot as Dictionary).get("id", ""))) == PICK:
				index = i
				break
	if index < 0: return false
	var sides: Array = ["desktop"] if bool(inventory.get("_desktop")) else ["right", "left"]
	for side: String in sides:
		var pose := Transform3D.IDENTITY
		if side == "desktop":
			var eye: Camera3D = inventory.get("camera") as Camera3D
			if eye != null: pose = eye.global_transform
		else:
			var sample: Dictionary = inventory.call("hand_sample", side)
			if not bool(sample.get("active", false)): continue
			pose = sample.pose
		# Something ordinary in that hand goes back into the briefcase to make room.
		var held: Variant = inventory.get("held")
		if held is Dictionary and (held as Dictionary).has(side) and inventory.has_method("_return_held"):
			inventory.call("_return_held", side)
		if inventory.has_method("hand_busy") and bool(inventory.call("hand_busy", side)): continue
		if bool(inventory.call("take_slot", side, index, pose, false)): return true
	return false


# --- on the way and into the cave -----------------------------------------------------------------

func _following(actor: Node3D, nav: Node, player: Vector3) -> void:
	if not player.is_finite(): return
	# She follows him until she herself is inside the cave, then goes to the fork and stays (user
	# 2026-11-14). Left far behind in town while he is already inside, she catches up at the mouth.
	if _in_cave(actor.global_position):
		_set_phase("cave")
		return
	if _in_cave(player) and actor.global_position.distance_to(_wait_point()) > 60.0:
		_bring(actor, _wait_point())
		return
	# The game's own follow (world/ai/pony_action_executor.gd) walks her along: her [follow: player]
	# when she chose it, else the same follow handed to her executor here, as story scripts do.
	# (Test 2026-11-14: this mod cancelled her follow and nav.follow() alone does not move a pony.)
	var owner_now := str(nav.get("command_owner"))
	# She said she would lead after all ([lead]/[go_to] of her own): she leads, to the fork.
	if owner_now.ends_with("-lead") or owner_now.ends_with("-go_to"):
		_set_phase("lead")
		return
	if not (owner_now.ends_with("-follow") or owner_now.begins_with(OWNER + "follow")): _start_game_follow()
	_watch_stuck(actor, player, _flat(actor.global_position, player) > 6.0)


## Hands Rarity the game's follow of Anon through her action executor.
func _start_game_follow() -> void:
	var director: Variant = _game.get("director")
	if _now() - _follow_at < 5.0: return
	if not is_instance_valid(director) or not (director as Node).has_method("_action_targets"): return
	var actions: Variant = (director as Node).get("actions")
	var executors: Variant = (actions as Object).get("executors") if actions is Object else null
	var executor: Variant = (executors as Dictionary).get(RARITY) if executors is Dictionary else null
	if not is_instance_valid(executor) or not (executor as Node).has_method("submit"): return
	var targets: Variant = (director as Node).call("_action_targets", RARITY)
	if not targets is Dictionary or not is_instance_valid((targets as Dictionary).get("player")): return
	_follow_at = _now()
	_follow_serial += 1
	var move := {"id": OWNER + "follow%d" % _follow_serial, "type": "follow", "target_id": "player", "formation": "right", "distance_m": 1.5}
	(executor as Node).call("submit", [move], targets, int((executor as Node).get("_latest_turn")))
	print("[raritys_cave] Rarity follows Anon (the game's follow)")


## She takes him to the cave and straight in to the fork, waiting whenever he falls behind.
func _leading(actor: Node3D, nav: Node, player: Vector3) -> void:
	var fork := _fork_point()
	if _flat(actor.global_position, fork) < 1.2:
		_set_phase("fork")
		return
	if player.is_finite() and _in_cave(player):
		_set_phase("cave")
		return
	if not _own(nav): return
	# Anon fell behind: she waits for him, looking back, until he is close again.
	var gap := player.distance_to(actor.global_position) if player.is_finite() else 0.0
	if gap > 18.0 or (_waiting_for_anon and gap > 8.0):
		_waiting_for_anon = true
		_stuck_mark = Vector3.INF
		if bool(nav.get("_has_target")): nav.call("stay")
		nav.set("face_point", player + Vector3(0.0, 1.0, 0.0))
		return
	_waiting_for_anon = false
	_watch_stuck(actor, fork, true)
	nav.set("face_point", Vector3.INF)
	if not bool(nav.get("_has_target")) or (nav.get("target") as Vector3).distance_to(fork) > 1.0:
		nav.call("go_to", fork, 0)   # Gait.TROT


## At the cave: she walks in to the fork (and no further).
func _walking_in(actor: Node3D, nav: Node) -> void:
	var fork := _fork_point()
	if _flat(actor.global_position, fork) < 1.2:
		_set_phase("fork")
		return
	if not _own(nav): return
	_watch_stuck(actor, fork, true)
	nav.set("face_point", Vector3.INF)
	if not bool(nav.get("_has_target")) or (nav.get("target") as Vector3).distance_to(fork) > 0.5:
		nav.call("go_to", fork, 0)   # Gait.TROT (a walk crept in at 0.3 m/s, headless test 2026-11-14)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Called once a second while she should be getting somewhere: after STUCK_AFTER seconds without a
## metre of headway she is set down HOP metres on toward `goal` (her legs cannot step over rails).
func _watch_stuck(actor: Node3D, goal: Vector3, moving: bool) -> void:
	if not moving or not _stuck_mark.is_finite() or _flat(actor.global_position, _stuck_mark) > 1.0:
		_stuck_mark = actor.global_position
		_stuck_time = 0.0
		return
	var nav_now: Node = actor.get_node_or_null("Navigator")
	# Still planning a route is not being stuck (a long plan took 12 s in the headless test), up to a point.
	if nav_now != null and str(nav_now.get("reason")).begins_with("Sampling terrain") and _stuck_time < STUCK_PLANNING:
		_stuck_time += 0.34
		return
	_stuck_time += 1.0
	if _stuck_time < STUCK_AFTER: return
	var toward := Vector3(goal.x - actor.global_position.x, 0.0, goal.z - actor.global_position.z)
	if toward.length() < 1.5: return
	var at := _ground(actor.global_position + toward.normalized() * minf(HOP, toward.length() - 1.0))
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null: nav.call("stay")
	actor.global_position = at + Vector3(0.0, 0.05, 0.0)
	_stuck_mark = actor.global_position
	_stuck_time = 0.0
	print("[raritys_cave] Rarity was stuck; set her down %.1f m further on at %s" % [HOP, at.round()])


## Takes her navigator for this mod unless something else is steering her right now (a
## conversation turning her to Anon). True when she is ours.
func _own(nav: Node) -> bool:
	var owner_now := str(nav.get("command_owner"))
	if owner_now.begins_with(OWNER + RARITY): return true
	if not owner_now.is_empty() and not owner_now.begins_with("ai:") and not _is_tag(owner_now) and not owner_now.begins_with(OWNER): return false
	# The game's follow (or her own lead) runs in her action executor every frame and would win back
	# the navigator whenever Anon moves (test 2026-11-14: she followed him past the fork), so it ends
	# first.
	_end_executor_move()
	nav.call("stay")
	nav.set("command_owner", OWNER + RARITY)
	nav.set("wander_enabled", false)
	return str(nav.get("command_owner")).begins_with(OWNER + RARITY)


## Rarity's action executor (world/ai/pony_action_executor.gd), or null.
func _executor() -> Node:
	var director: Variant = _game.get("director")
	var actions: Variant = (director as Object).get("actions") if is_instance_valid(director) else null
	var executors: Variant = (actions as Object).get("executors") if actions is Object else null
	var executor: Variant = (executors as Dictionary).get(RARITY) if executors is Dictionary else null
	return executor as Node if is_instance_valid(executor) and executor is Node else null


## Ends the move her executor is running (a follow, a lead, a walk), if any.
func _end_executor_move() -> void:
	var executor := _executor()
	if executor == null or not executor.has_method("_end_move"): return
	var movement: Variant = executor.get("movement")
	if not movement is Dictionary or (movement as Dictionary).is_empty(): return
	print("[raritys_cave] ended her %s to take her on" % str((movement as Dictionary).get("type", "move")))
	executor.call("_end_move", "cancelled", "Rarity's Cave takes her on from here")


static func _is_tag(owner: String) -> bool:
	return owner.begins_with("t") and owner.get_slice_count("-") >= 3


## Walks her to `spot` and, once there, looks at `look`.
func _steer(actor: Node3D, nav: Node, spot: Vector3, look: Vector3) -> void:
	actor.set_meta("event_placed", true)
	var owner_now := str(nav.get("command_owner"))
	# Her own [follow]/[lead] at the door is read by _at_door first; her AI tag moves end here (she stays
	# put), anything else steering her (a conversation) is left be.
	if not owner_now.is_empty() and not owner_now.begins_with(OWNER) and not owner_now.begins_with("ai:") and not _is_tag(owner_now): return
	if not _own(nav): return
	var away := Vector2(actor.global_position.x - spot.x, actor.global_position.z - spot.z).length()
	if away > 1.2:
		if not bool(nav.get("_has_target")) or (nav.get("target") as Vector3).distance_to(spot) > 1.0: nav.call("go_to", spot, 0)
		nav.set("face_point", Vector3.INF)
	else:
		if bool(nav.get("_has_target")): nav.call("stay")
		if look.is_finite(): nav.set("face_point", look)


## Puts her somewhere at once (she fell far behind or was left in town).
func _bring(actor: Node3D, at: Vector3) -> void:
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null: nav.call("stay")
	actor.global_position = at + Vector3(0.0, 0.05, 0.0)
	print("[raritys_cave] Rarity caught up at the cave")


## The story frame her AI sees, kept in step with the phase.
func _keep_encounter(phase: String) -> void:
	var key := ENCOUNTER % str(_state().get("held", ""))
	var encounters: Variant = _game.get("encounters")
	if not is_instance_valid(encounters): return
	var knows: Array = [KNOWS_JOB]
	var allowed := "You stay with this favour until Anon has brought you the gems."
	match phase:
		"door":
			if not _active(): knows = [KNOWS_DECLINED]
			elif bool(_state().get("handed", false)): knows.append(KNOWS_HANDED)
			else: knows.append(KNOWS_DOOR)
			allowed = "Until you set off for the cave you stay at the Boutique's front door. Use [follow: player] or [lead: player, landmark:gem_cave] only once Anon has the pick and basket and has said whether he leads or you take him."
		"follow", "lead":
			knows.append(KNOWS_GOING + (" He leads the way and you follow him." if phase == "follow" else " You lead him there."))
		"cave":
			knows.append(KNOWS_INTO)
		_:
			knows.append(KNOWS_FORK)
			allowed = "You wait at the fork in the cave until Anon brings the basket; if he asks you to come further, follow, sit or leave, that waits until the gems are gathered."
	if _active():
		knows.append("So far he has %d of the %d gems in the basket." % [_list("basket").size(), NEED])
	var story := {
		"title": "gathering gems with Anon", "place": "the Carousel Boutique and the gem cave north-east of Ponyville",
		"participants": [RARITY], "movers": {RARITY: [OWNER]}, "hold": not phase in ["door", "follow"],
		"knows": {RARITY: knows},
		"commitment": {RARITY: "Get fifteen gems from the gem cave with Anon's help."},
		"allowed": allowed, "beats": []}
	if not bool((encounters as Node).call("active", key)):
		if _active(): (encounters as Node).call("begin", key, story)
		return
	var row: Variant = ((encounters as Node).call("_store") as Dictionary).get(key)
	if row is Dictionary and ((row as Dictionary).get("knows") != story.knows or (row as Dictionary).get("hold") != story.hold):
		for field: String in ["knows", "commitment", "allowed", "hold"]: (row as Dictionary)[field] = story[field]
		(encounters as Node).call("_changed")


func _rarity() -> Node3D:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population): return null
	var live: Variant = (population as Node).get("live")
	var row: Variant = (live as Dictionary).get(RARITY) if live is Dictionary else null
	var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
	return actor as Node3D if is_instance_valid(actor) and actor is Node3D and (actor as Node3D).is_inside_tree() else null


func _player_point() -> Vector3:
	var body: Variant = inventory.get("player_body") if is_instance_valid(inventory) else null
	return (body as Node3D).global_position if body is Node3D and is_instance_valid(body) else Vector3.INF


## Where she waits for Anon at the Carousel Boutique.
func _door_spot() -> Vector3:
	return _ground(OV_DOOR_AT if _overhaul() else DOOR_AT)


var _overhaul_on: Variant = null

func _overhaul() -> bool:
	if _overhaul_on == null: _overhaul_on = Mods.is_active(OVERHAUL) or ResourceLoader.exists(OVERHAUL_MARK)
	return bool(_overhaul_on)


## The first test ran under the old id "rarity_gems": its favour stayed open and its story held
## Rarity with a mover nothing answers to any more, so she could not walk and no new favour could
## start. Once per world: that favour is cancelled, the hold ends and the old state goes.
func _clear_old_id() -> bool:
	var asks := ASKS.of(get_tree())
	var encounters: Variant = _game.get("encounters")
	var context: Variant = _game.get("world_context")
	if asks == null or not is_instance_valid(encounters) or context == null: return false
	var cleared: PackedStringArray = []
	for row: Dictionary in asks.open_rows():
		if str(row.get("want", "")) == "event:" + OLD_ID:
			asks._close(str(row.id), "cancelled")
			cleared.append("favour " + str(row.id))
	var store: Dictionary = (encounters as Node).call("_store")
	for key: String in store.keys():
		if key.begins_with(OLD_ID + ":") and bool((encounters as Node).call("active", key)):
			(encounters as Node).call("complete", key)
			cleared.append("story " + key)
	var all: Variant = (context as Object).get("state").get("mods") if (context as Object).get("state") is Dictionary else null
	if all is Dictionary and (all as Dictionary).has(OLD_ID):
		var old: Variant = (all as Dictionary)[OLD_ID]
		if old is Dictionary and (old as Dictionary).has("paused"):
			var core: RefCounted = ESSENCE.core(_game.get("population"))
			if core != null: core.pause_resident(RARITY, false)
		(all as Dictionary).erase(OLD_ID)
		cleared.append("old state")
	var actor := _rarity()
	var nav: Node = actor.get_node_or_null("Navigator") if actor != null else null
	if nav != null and str(nav.get("command_owner")).begins_with(OLD_ID + ":"):
		nav.call("stay")
		nav.set("command_owner", "")
		nav.set("wander_enabled", true)
		cleared.append("her walk")
	if not cleared.is_empty():
		Mods.save_changed()
		print("[raritys_cave] cleared what the old rarity_gems build left: ", ", ".join(cleared))
	return true


func _park_essence(spot: Vector3) -> void:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population) or not ESSENCE.unloaded(population, RARITY): return
	var resident := ESSENCE.record(population, RARITY)
	if resident.is_empty(): return
	var core: RefCounted = ESSENCE.core(population)
	if not _state().has("paused"):
		ESSENCE.leave_outing(population, RARITY, WAIT_REASON)
		if core != null and not bool(resident.get("paused", false)):
			core.pause_resident(RARITY, true, WAIT_REASON)
			_state()["paused"] = true
			Mods.save_changed()
	resident.position = LIFE_CORE.vector(spot)
	resident.last_reason = WAIT_REASON


func _lift_essence_pause() -> void:
	if not _state().has("paused"): return
	_state().erase("paused")
	Mods.save_changed()
	var core: RefCounted = ESSENCE.core(_game.get("population"))
	if core != null: core.pause_resident(RARITY, false)


func _release_rarity() -> void:
	_release_in = -1.0
	var held := str(_state().get("held", ""))
	_state().erase("held")
	Mods.save_changed()
	_lift_essence_pause()
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters) and not held.is_empty(): (encounters as Node).call("complete", ENCOUNTER % held)
	var actor := _rarity()
	if actor == null: return
	if actor.has_meta("event_placed"): actor.remove_meta("event_placed")
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null and str(nav.get("command_owner")).begins_with(OWNER):
		nav.set("face_point", Vector3.INF)
		nav.call("stay")
		nav.set("command_owner", "")
		nav.set("wander_enabled", true)
	# Her routine only plans again when its step changes, so released at the fork she stood there
	# (headless test 2026-11-14). The AI's [resume_routine] re-applies her schedule the same way
	# (pony_action_executor.gd _release); once more after the story hold has let go of her.
	_resume_schedule(actor)
	get_tree().create_timer(2.0, false).timeout.connect(_resume_schedule.bind(actor))
	print("[raritys_cave] Rarity goes back to her day")


# --- Anon's things ---------------------------------------------------------------------------------

## Anon has `id` somewhere: in the briefcase, a hand, or set down in the world.
func _owns(id: String) -> bool:
	if not is_instance_valid(inventory): return false
	var store: Variant = inventory.get("inventory")
	if store == null: return false
	for slot: Variant in store.get("slots"):
		if slot is Dictionary and not (slot as Dictionary).is_empty() and ITEM_CATALOG.canonical(str(slot.get("id", ""))) == id: return true
	for loan: Variant in (store.get("loans") as Dictionary).values():
		if loan is Dictionary and ITEM_CATALOG.canonical(str(loan.get("id", ""))) == id: return true
	return false


func _held_id(side: String) -> String:
	var item := _held_item(side)
	return "" if item == null else ITEM_CATALOG.canonical(str(item.get_meta("item_id", "")))


func _held_item(side: String) -> Node:
	if not is_instance_valid(inventory): return null
	var held: Variant = inventory.get("held")
	if not held is Dictionary or not (held as Dictionary).has(side): return null
	var item: Variant = held[side]
	return item as Node if is_instance_valid(item) else null


## Every unit of `id` leaves Anon: from his hands, from the ground, then from the briefcase.
func _remove_all(id: String) -> void:
	if not is_instance_valid(inventory): return
	var store: Variant = inventory.get("inventory")
	if store == null: return
	var held: Variant = inventory.get("held")
	if held is Dictionary:
		for side: Variant in (held as Dictionary).keys():
			var item: Variant = held[side]
			if is_instance_valid(item) and ITEM_CATALOG.canonical(str((item as Node).get_meta("item_id", ""))) == id:
				_consume_held(str(side), item as Node)
	var loose: Variant = inventory.get("loose")
	if loose is Dictionary:
		for token: Variant in (loose as Dictionary).keys():
			var item: Variant = loose[token]
			if not is_instance_valid(item) or ITEM_CATALOG.canonical(str((item as Node).get_meta("item_id", ""))) != id: continue
			if bool(store.call("consume", str(token))):
				(loose as Dictionary).erase(token)
				(item as Node).queue_free()
	store.call("discard", id)


## The held item leaves Anon's hand for good (the same steps as a gift in hand_feeding.gd).
func _consume_held(side: String, item: Node) -> bool:
	var token := str(item.get_meta("token", ""))
	var store: Variant = inventory.get("inventory")
	if store == null or not (store.get("loans") as Dictionary).has(token) or not bool(store.call("consume", token)): return false
	var held: Dictionary = inventory.get("held")
	held.erase(side)
	(inventory.get("loose") as Dictionary).erase(token)
	(inventory.get("_track") as Dictionary).erase(side)
	inventory.call("_claim", side, false)
	item.queue_free()
	inventory.call("_refresh_holding")
	return true


# --- VR: tap a rock with the held pick, take a gem with a grip, hold the basket out to her ---------

func _vr_check_hands() -> void:
	if not _placed or not _available() or bool(inventory.get("_desktop")) or not _active(): return
	for side: String in ["left", "right"]:
		var item := _held_item(side) as Node3D
		if item == null: continue
		var id := _held_id(side)
		if id == PICK:
			var key := _nearest_spot(item.global_position, VR_PICK_REACH, true)
			if not key.is_empty():
				_break(key, side)
				return
		elif id == BASKET and _list("basket").size() >= NEED:
			var actor := _rarity()
			if actor != null and item.global_position.distance_to(actor.global_position + Vector3(0.0, 0.9, 0.0)) <= VR_GIVE_REACH:
				_deliver(side)
				return


## The nearest rock to break (`rock`) or gem to take within reach of `at`, or "".
func _nearest_spot(at: Vector3, reach: float, rock: bool) -> String:
	var best := ""
	var best_distance := reach
	for key: String in _spots:
		if not (_breakable(key) if rock else _takeable(key)): continue
		var distance := at.distance_to(_spot_point(key, rock))
		if distance < best_distance:
			best = key
			best_distance = distance
	return best


func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if not _available() or bool(inventory.get("_desktop")) or not _active() or _held_item(side) != null: return {}
	if not bool(sample.get("active", false)): return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var from: Vector3 = sample.get("grip_position", pose.origin)
	if not from.is_finite(): return {}
	var key := _nearest_spot(from, VR_GEM_REACH, false)
	if key.is_empty(): return {}
	var point := _spot_point(key, false)
	return {"target": _spots[key].holder, "point": point, "distance": from.distance_to(point), "key": key,
		"text": side.capitalize() + " grip · Put the %s in the basket" % _spot_show(key).trim_prefix("gem:")}


func grab_take(side: String, offer: Dictionary, _sample: Dictionary) -> bool:
	return _take(str(offer.get("key", "")), side)


# --- desktop: look and click or press E -----------------------------------------------------------

func _available() -> bool:
	if not is_instance_valid(inventory): return false
	var body: Variant = inventory.get("player_body")
	if not is_instance_valid(body) or bool((body as Node).get("controls_locked")): return false
	if inventory.has_method("_quick_blocked") and bool(inventory.call("_quick_blocked")): return false
	return true


## How far off the look line `point` is, or INF when it is out of reach or behind.
func _aim_miss(point: Vector3, reach: float) -> float:
	var camera: Camera3D = inventory.get("camera") as Camera3D
	if camera == null: return INF
	var forward := -camera.global_basis.z
	var to := point - camera.global_position
	var along := to.dot(forward)
	if along <= 0.0 or to.length() > reach: return INF
	return (to - forward * along).length()


## The spot Anon looks at: a rock (`rock`) or a gem, or "".
func _looked_spot(rock: bool, any: bool = false) -> String:
	var best := ""
	var best_miss := ROCK_AIM if rock else GEM_AIM
	for key: String in _spots:
		var show := _spot_show(key)
		if any:
			if (rock and show != "rock") or (not rock and not show.begins_with("gem:")): continue
		elif not (_breakable(key) if rock else _takeable(key)): continue
		var miss := _aim_miss(_spot_point(key, rock), ROCK_REACH if rock else GEM_REACH)
		if miss < best_miss:
			best = key
			best_miss = miss
	return best


## {"do": "give"/"break"/"take"/"need_pick"/"need_room", "spot": key} or {}.
func _desktop_action() -> Dictionary:
	if not _placed or not _available() or not bool(inventory.get("_desktop")) or not _active(): return {}
	if _list("basket").size() >= NEED:
		var actor := _rarity()
		if actor != null and _aim_miss(actor.global_position + Vector3(0.0, 0.9, 0.0), RARITY_REACH) < RARITY_AIM and _owns(BASKET):
			return {"do": "give", "target": actor}
	if not _layout().get("favour", false): return {}
	var rock := _looked_spot(true)
	if not rock.is_empty():
		return {"do": "break" if _held_id("desktop") == PICK else "need_pick", "spot": rock}
	var gem := _looked_spot(false, true)
	if not gem.is_empty() and _layout().get("rocks", {}).has(gem):
		if _takeable(gem): return {"do": "take", "spot": gem}
		if not _list("taken").has(gem): return {"do": "need_room" if _owns(BASKET) else "need_basket", "spot": gem}
	return {}


func interaction_hint() -> Dictionary:
	if not is_instance_valid(inventory) or not bool(inventory.get("_desktop")): return {}
	var action := _desktop_action()
	var key := str(action.get("spot", ""))
	match str(action.get("do", "")):
		"give": return {"target": action.target, "point": (action.target as Node3D).global_position + Vector3(0.0, 0.9, 0.0), "text": "Click / E · Give Rarity the gems", "outline": null}
		"break": return {"target": _spots[key].holder, "point": _spot_point(key, true), "text": "Click / E · Crack the rock", "outline": null}
		"need_pick": return {"target": _spots[key].holder, "point": _spot_point(key, true), "text": "Hold Rarity's pick to crack the rock", "outline": null}
		"take": return {"target": _spots[key].holder, "point": _spot_point(key, false), "text": "Click / E · Put the %s in the basket" % _spot_show(key).trim_prefix("gem:"), "outline": null}
		"need_room": return {"target": _spots[key].holder, "point": _spot_point(key, false), "text": "The basket has its fifteen gems", "outline": null}
		"need_basket": return {"target": _spots[key].holder, "point": _spot_point(key, false), "text": "You need Rarity's basket for the gems", "outline": null}
	return {}


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	pressed = pressed or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E)
	if pressed and press(): get_viewport().set_input_as_handled()


## What a desktop click / E does here. True when it did something.
## (Public so the playtest bridge can press it headless, where the mouse is never captured.)
func press() -> bool:
	var action := _desktop_action()
	match str(action.get("do", "")):
		"give": return _deliver("desktop")
		"break": return _break(str(action.spot), "desktop")
		"take": return _take(str(action.spot), "desktop")
	return false


# --- helpers ----------------------------------------------------------------------------------------

static func _far_fade(node: Node, distance: float) -> void:
	if node is GeometryInstance3D:
		var mesh := node as GeometryInstance3D
		mesh.visibility_range_end = distance
		mesh.visibility_range_end_margin = FADE_MARGIN
		mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child: Node in node.get_children():
		_far_fade(child, distance)


## Testing: Ctrl+Shift+J makes Rarity ask now, whatever the roll or cooldown. Only while the game's
## developer tools are on (editor runs, or Settings > Updates pressed five times).
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	var key := event as InputEventKey
	if key.physical_keycode != KEY_J or not key.ctrl_pressed or not key.shift_pressed: return
	if not DEV.enabled(): return
	print("[raritys_cave] ", debug_ask())
	get_viewport().set_input_as_handled()


## Rarity asks now and says what happened (also for the playtest bridge `call`). A favour already
## going is called off first (her pick and basket come back, she goes back to her day), so this
## starts it over.
func debug_ask() -> String:
	if not _placed: return "The cave is not placed yet."
	var asks := ASKS.of(get_tree())
	if asks == null: return "Favours are not ready yet."
	_clear_old_id()
	if _active():
		var old_id := str(_state().get("ask_id", ""))
		if not old_id.is_empty(): asks._close(old_id, "cancelled")
		_take_back()
		_end()
		_release_rarity()
		print("[raritys_cave] the favour going (%s) was called off to start over" % old_id)
	var made := _ask_rarity(asks)
	if not bool(made.get("ok", false)): return "Rarity could not ask: " + str(made.get("error", "?"))
	_begin(str(made.id))
	_refresh_spots()
	return "Rarity sent Anon a letter; she needs gems."


## Testing: crack every rock and fill the basket to fifteen.
func debug_fill() -> String:
	if not _active(): return "No favour going."
	for key: String in _spots:
		if _breakable(key): _list("broken").append(key)
	for key: String in _spots:
		if _list("basket").size() >= NEED: break
		if _takeable(key): _take(key, "")
	_refresh_spots()
	return "Basket holds %d gems." % _list("basket").size()


func debug_phase(phase: String) -> String:
	_set_phase(phase)
	return "Rarity phase: " + phase


## Where things are, for the playtest bridge.
func debug_where() -> Dictionary:
	var out := {"placed": _placed, "active": _active(), "phase": _phase(), "handed": _state().get("handed", false),
		"basket": _list("basket").duplicate(), "broken": _list("broken").duplicate(), "taken": _list("taken").duplicate()}
	if _placed:
		out["cave"] = _cave.global_transform
		out["wait"] = _wait_point()
		out["fork"] = _fork_point()
		out["door"] = _door_spot()
		var spots := {}
		for key: String in _spots: spots[key] = [_spots[key].at, _spot_show(key)]
		out["spots"] = spots
	var actor := _rarity()
	if actor != null: out["rarity"] = actor.global_position
	return out


## The ponies' walk grid re-reads the ground under the cave. It keeps sampled chunks on disk and
## loads those first, so chunks saved before the cave stood there (or before its walls were marked
## navigation_ceiling) said the inside was solid rock: Rarity could not walk in or out (test
## 2026-11-14). notify_geometry_changed marks the chunks dynamic (never loaded from disk again) and
## resamples them, but does nothing until the grid has its bounds, so this waits for it. True once a
## grid took it.
func _renav() -> bool:
	if _nav_box.size == Vector3.ZERO or not is_instance_valid(_cave): return false
	var box := _cave.global_transform * _nav_box.grow(1.0)
	var took := false
	for service: Node in get_tree().get_nodes_in_group("pony_navigation"):
		if not service.has_method("notify_geometry_changed") or not bool(service.get("ready_for_paths")): continue
		var bounds: Variant = service.get("bounds")
		if not bounds is AABB or (bounds as AABB).size == Vector3.ZERO: continue
		if not (bounds as AABB).intersects(box):
			if not _renav_done: print("[raritys_cave] walk grid %s does not cover the cave (bounds %s)" % [service.get("zone_id"), bounds])
			continue
		service.call("notify_geometry_changed", box)
		took = true
	if took and not _renav_done: print("[raritys_cave] walk grid told to re-read the ground under the cave")
	return took


## Her daily schedule takes her over again (world/ai/pony_action_executor.gd _release, routine).
func _resume_schedule(actor: Node3D) -> void:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or _active(): return
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null and not str(nav.get("command_owner")).is_empty(): return
	if nav != null: nav.set("wander_enabled", true)
	var schedule := actor.get_node_or_null("Schedule")
	if schedule != null and schedule.has_method("_apply"): schedule.call("_apply")


## Testing: Rarity at the fork at once (the walk there is tested separately).
func debug_bring_to_fork() -> String:
	var actor := _rarity()
	if actor == null or not _placed: return "Rarity is not loaded."
	_bring(actor, _fork_point())
	_set_phase("fork")
	return "Rarity is at the fork."


## The pick waits in the briefcase while his hands are busy; once one is free it goes into it.
func _retry_pick_hand() -> void:
	if _now() > _pick_hand_until or not _owns(PICK):
		_pick_hand_until = -1.0
		return
	if _pick_to_hand():
		_pick_hand_until = -1.0
		print("[raritys_cave] the pick went into Anon's hand")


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
