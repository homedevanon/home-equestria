extends Node3D
## The mirror pool item (Too Many Pinkie Pies, S3E3). In the briefcase and in hand it is a pocket pool;
## set down on open ground, once it rests, it opens into the mirror pool, sunk a little into the ground: a
## patch laid on the ground over it draws the pool (a short bank down to opaque cartoon-mirror water, as
## the show draws it; shaders/mirror_pool.gdshader), turned so the player sees its long side, and the
## ground's grass is not drawn over it. A pony who goes in walks on over the edge as if the bank were the
## floor, and two of her come up out of it (pool_flow.gd). While open it is a landmark the ponies' AI can
## walk to ([approach: mirror_pool]), and anyone down in it is reported every step (stepped_in). Picked up
## again it is a pocket pool once more; the copies stay (taken_up only tells main.gd it closed). The game
## saves where it lies like any dropped item, and lets go of it past 90 m from the player and makes it
## again when he comes back (briefcase_drops.gd _sync_dropped_items): made again where it lay open before,
## it opens as it lay (main.gd was_open).

signal stepped_in(body: Node3D)
## The player took the open pool up: into a hand (`hand` is the item, in it) or straight into the case
## (null).
signal taken_up(hand: Node3D)

const SHADER := preload("res://mods/mirror_pool/shaders/mirror_pool.gdshader")
const FLASH := preload("res://mods/mirror_pool/shaders/pool_flash.gdshader")
## The pocket pool (items/mirror_pool.scn) is 5 cm tall, centred on the item body.
const ITEM_HALF_HEIGHT := 0.025
## The pool for a player whose eyes are 1.615 m up (desktop default); it scales with the player.
const HALF_SIZE := Vector2(3.0, 2.1)
const DEFAULT_EYE := 1.615
## The water lies this far below the lowest ground at the rim: a slight drop to a water level, its
## surface opaque like a cartoon mirror, not a view into depth.
const WATER := 0.2
## The ground's grass and flowers are not drawn over the pool: the game's own
## footprints, as a picnic blanket clears its spot (ground_grass.gd add_exclusion, rectangles), here
## STRIPS strips across the outline, each as wide as the outline within it and CLEAR_PAST beyond its rim.
const STRIPS := 12
const CLEAR_PAST := 0.08
## The patch's vertices, this far apart, each laid on the ground under it, this far above it.
const GRID := 0.2
const LIFT := 0.025
const AI_ID := "mirror_pool"
const LANDMARK_UP := 0.5
## Where a walker stands before going in: this far outside the rim.
const STAND_OFF := 0.5
## Someone this far inside the rim, her hooves at most LOW above the ground, is in it.
const INSIDE := 0.2
const LOW := 0.5
## Held over the water up to this high (his arms' reach), she is over it: let go, she drops in
## (pool_flow.gd stepped_in). Only half a metre counted before, so most drops from his arms did not.
const HELD_HIGH := 3.0
## Rings on the water at once (the shader's `ripples`), and how long each lasts (seconds).
const RIPPLES := 4
const RIPPLE_FOR := 6.0

var item: RigidBody3D
var mod: Node   # the mod's entry (main.gd)
var grown := false
## Taken away by the mod itself (session_item.gd clear), not by the player: main.gd is not told, so
## the way it lay is kept (was_open).
var quiet := false
var scale_factor := 1.0
var half_size := HALF_SIZE
var _settle := 0.0
var _parts: Array[Node] = []
var _look: ShaderMaterial
## The rings on the water (RIPPLES at most, the oldest dropped for a new one): (x, z) where each started,
## object space, and its age in seconds.
var _ripples: Array[Vector3] = []
var _glow := 0.0
var _light_check := 0.0
var _water_y := 0.0
var _grass: Array[Dictionary] = []   # the footprints clearing the grass: {key, frame, half}
var _grass_check := 0


func _physics_process(delta: float) -> void:
	if not is_instance_valid(item) or not is_instance_valid(mod): return
	if _placed():
		_settle += delta
		if not grown and _settle >= 0.4: _grow()
	else:
		_settle = 0.0
		if grown:
			_shrink()
			# Picked up into a hand; or put straight into the case: desktop E takes it into the hand and
			# stows it in one keypress, so it is never seen in a hand, and the case has it before its body
			# is freed. main.gd pool_gone tells that from anything else once this step is over.
			if not quiet:
				if _in_hand(): taken_up.emit(item)
				else: mod.pool_gone.call_deferred(str(item.get_meta("token", "")), ground_point())
	if not grown or _look == null: return
	if not _ripples.is_empty():
		for i in range(_ripples.size() - 1, -1, -1):
			var ring := _ripples[i]
			ring.z += delta
			if ring.z > RIPPLE_FOR: _ripples.remove_at(i)
			else: _ripples[i] = ring
		_send_ripples()
	if _glow > 0.0:
		_glow = maxf(0.0, _glow - delta * 0.6)
		_look.set_shader_parameter("glow", minf(_glow, 1.0))
	_light_check -= delta
	if _light_check <= 0.0:
		_light_check = 1.0
		var clock: Node = get_node_or_null("/root/TimeOfDay")
		var day: float = float(clock.daylight()) if clock != null and clock.has_method("daylight") else 1.0
		_look.set_shader_parameter("light", 0.35 + 0.65 * clampf(day, 0.0, 1.0))
		# Footprints again every few seconds: the grass, rebuilt, keeps only the picnic blankets'.
		_grass_check += 1
		if _grass_check % 5 == 0: _clear_grass()
	_watch()


## Anyone down in the pool (walked, led, carried, dropped or thrown in), her hooves near the ground, is
## reported every step she is there; pool_flow.gd decides what comes of it.
func _watch() -> void:
	var game: Node = mod.game
	if not is_instance_valid(game): return
	var reach := maxf(half_size.x, half_size.y) + 1.5
	for character: Variant in game.mares:
		if not is_instance_valid(character): continue
		var body := character as Node3D
		var at := local_of(body.global_position)
		if Vector2(at.x, at.z).length() > reach: continue
		var top := (HELD_HIGH if character.has_method("is_held") and character.is_held() else LOW) * scale_factor
		if outline(Vector2(at.x, at.z)) < -INSIDE * scale_factor and at.y > -0.6 and at.y < top:
			stepped_in.emit(body)


## Out of the briefcase, lying in the world, at rest.
func _placed() -> bool:
	var store: Object = mod.inventory_store()
	var token := str(item.get_meta("token", ""))
	if store == null or token == "": return false
	var loan: Dictionary = store.loans.get(token, {})
	# A loan furnishing a home is placed in the house, not set down in the world (copter_item.gd does the same).
	return loan.has("world_transform") and not loan.has("furnishing_home") and item.linear_velocity.length() < 0.05


func _grow() -> void:
	grown = true
	scale_factor = float(mod.player_eye_height()) / DEFAULT_EYE
	half_size = HALF_SIZE * scale_factor
	# Lying on the ground under it: set down, its long side towards the player; made again where it lay
	# open (streamed back in, or loaded), the way it lay.
	var at := item.global_position
	var token := str(item.get_meta("token"))
	var facing := Basis(Vector3.UP, item.global_rotation.y)
	if not mod.was_open(token):
		var toward := Vector3.FORWARD
		var camera := get_viewport().get_camera_3d()
		if camera != null: toward = camera.global_position - at
		toward.y = 0.0
		facing = Basis.looking_at(-toward.normalized(), Vector3.UP) if toward.length() > 0.01 else Basis.IDENTITY
	mod.opened(token)
	item.freeze = true
	item.global_transform = Transform3D(facing, Vector3(at.x, _ground_below(at) + ITEM_HALF_HEIGHT, at.z))
	var store: Object = mod.inventory_store()
	if store != null: store.set_dropped(str(item.get_meta("token")), item.global_transform)
	var small: Node3D = item.get_meta("food_visual", null)
	if small != null: small.visible = false
	# The patch, each vertex on the ground under it.
	_look = ShaderMaterial.new(); _look.shader = SHADER
	_look.set_shader_parameter("half_size", half_size)
	var patch := MeshInstance3D.new(); patch.name = "Pool"
	patch.mesh = _patch_mesh()
	_look.set_shader_parameter("water_y", _water_y)
	_ripples.clear()
	_send_ripples()
	patch.material_override = _look
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.position = Vector3(0.0, -ITEM_HALF_HEIGHT, 0.0)
	_add(patch)
	# Somewhere the AI can see and walk to: on the ground just outside the rim, on the player's side.
	# Half a metre above the ground there, so a line from a pony's eyes reaches it (pony_awareness.gd
	# clear_path), not the ground at the item's middle, which on a slope lay under the turf.
	var landmark := Node3D.new(); landmark.name = "Landmark"
	_add(landmark)
	var spot := world_of(_rim(PI * 0.5) * (1.0 + STAND_OFF / half_size.y))
	landmark.global_position = Vector3(spot.x, _ground_below(spot) + LANDMARK_UP, spot.z)
	landmark.set_meta("ai_id", AI_ID)
	landmark.set_meta("ai_label", "Mirror Pool")
	landmark.add_to_group("ai_observable")
	_grass = _footprints()
	_clear_grass()
	print("[pool] opened, %.1f m across, the water %.2f m down" % [half_size.x * 2.0, -_water_y])


func _shrink() -> void:
	grown = false
	_ripples.clear()
	_unclear_grass()
	for part in _parts:
		if is_instance_valid(part): part.queue_free()
	_parts.clear()
	_look = null
	var small: Node3D = item.get_meta("food_visual", null)
	if small != null: small.visible = true


func _add(part: Node) -> void:
	add_child(part)
	_parts.append(part)


## A grid over the outline (and a little past it), each vertex just above the ground under it, in this
## node's space with the ground (under the item) at y = 0. The shader cuts it to the outline.
func _patch_mesh() -> ArrayMesh:
	var space := get_world_3d().direct_space_state
	var ground := global_transform * Vector3(0.0, -ITEM_HALF_HEIGHT, 0.0)
	var to_local := Transform3D(global_basis, ground).affine_inverse()
	var reach := half_size * 1.12
	var columns := ceili(reach.x * 2.0 / GRID) + 1
	var rows := ceili(reach.y * 2.0 / GRID) + 1
	var heights := PackedFloat32Array()
	var lowest := INF   # the lowest ground over the pool: the water lies WATER below it
	for j in rows:
		for i in columns:
			var local := Vector3(-reach.x + reach.x * 2.0 * i / (columns - 1), 0.0, -reach.y + reach.y * 2.0 * j / (rows - 1))
			var world := Transform3D(global_basis, ground) * local
			var query := PhysicsRayQueryParameters3D.create(world + Vector3.UP * 1.5, world + Vector3.DOWN * 3.0, 1, [item.get_rid()])
			var hit := space.intersect_ray(query)
			heights.append((to_local * (hit.position as Vector3)).y if not hit.is_empty() else 0.0)
			if outline(Vector2(local.x, local.z)) < 0.0: lowest = minf(lowest, heights[heights.size() - 1])
	_water_y = (lowest if lowest < INF else 0.0) - WATER * scale_factor
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in rows - 1:
		for i in columns - 1:
			var corners: Array[Vector3] = []
			for c: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
				corners.append(Vector3(-reach.x + reach.x * 2.0 * c.x / (columns - 1), heights[c.y * columns + c.x] + LIFT, -reach.y + reach.y * 2.0 * c.y / (rows - 1)))
			for index in [0, 1, 2, 0, 2, 3]:
				tool.set_normal(Vector3.UP)
				tool.add_vertex(corners[index])
	return tool.commit()


## The strips clearing the grass over the pool (STRIPS across its short side, each from the outline's
## left to its right within it, CLEAR_PAST beyond the rim), as the ground grass takes footprints: a world
## frame (the pool's turn, at the strip's middle) and half sizes along its x and z.
func _footprints() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var token := "mirror_pool:%s" % str(item.get_meta("token", get_instance_id()))
	var reach := half_size * 1.15 + Vector2.ONE * CLEAR_PAST
	var band := reach.y * 2.0 / STRIPS
	for i in STRIPS:
		var z0 := -reach.y + band * i
		var low := INF
		var high := -INF
		for k in 5:
			var z := z0 + band * k / 4.0
			var x := -reach.x
			while x <= reach.x:
				if outline(Vector2(x, z)) < CLEAR_PAST:
					low = minf(low, x)
					high = maxf(high, x)
				x += 0.05
		if low > high: continue
		var middle := world_of(Vector3((low + high) * 0.5, 0.0, z0 + band * 0.5))
		rows.append({"key": "%s:%d" % [token, i], "frame": Transform3D(global_basis, middle), "half": Vector2((high - low) * 0.5 + 0.05, band * 0.5)})
	return rows


func _clear_grass() -> void:
	for row: Dictionary in _grass:
		get_tree().call_group("grass_footprints", "add_exclusion", row.key, row.frame, row.half)


func _unclear_grass() -> void:
	for row: Dictionary in _grass:
		get_tree().call_group("grass_footprints", "remove_exclusion", row.key)
	_grass.clear()


## Gone while open, and not by the mod: let go of past 90 m, the world closing, or put straight into the
## case and freed before a physics step saw it closed (_physics_process). main.gd tells which once the
## step is over.
func _exit_tree() -> void:
	_unclear_grass()
	if grown and not quiet and is_instance_valid(item) and is_instance_valid(mod): mod.pool_gone.call_deferred(str(item.get_meta("token", "")), ground_point())


## In one of the player's hands now (briefcase_inventory.gd held).
func _in_hand() -> bool:
	var briefcase: Node = mod.game.get("inventory") if is_instance_valid(mod.game) else null
	var held: Variant = briefcase.get("held") if briefcase != null else null
	return held is Dictionary and (held as Dictionary).values().has(item)


func _ground_below(at: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.5, at + Vector3.DOWN * 6.0, 1)
	query.exclude = [item.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return float(hit.position.y) if not hit.is_empty() else at.y - ITEM_HALF_HEIGHT


# --- for pool_flow.gd -----------------------------------------------------------------------------

## The outline, as the shader draws it (local xz, metres): negative inside.
func outline(p: Vector2) -> float:
	var q := Vector2(p.x / half_size.x, p.y / half_size.y)
	var a := atan2(q.y, q.x)
	return (q.length() - _wobble(a)) * minf(half_size.x, half_size.y)


static func _wobble(a: float) -> float:
	return 1.0 + 0.07 * sin(3.0 * a + 0.6) + 0.045 * sin(5.0 * a + 2.1) + 0.03 * sin(2.0 * a - 1.0)


## The rim at an angle of the outline's own (0 along its long side), in this node's space at ground level.
func _rim(a: float) -> Vector3:
	var r := _wobble(a)
	return Vector3(half_size.x * cos(a) * r, 0.0, half_size.y * sin(a) * r)


## A point in this node's space with the ground at y = 0.
func local_of(world: Vector3) -> Vector3:
	return Transform3D(global_basis, ground_point()).affine_inverse() * world


func world_of(local: Vector3) -> Vector3:
	return Transform3D(global_basis, ground_point()) * local


func ground_point() -> Vector3:
	return global_transform * Vector3(0.0, -ITEM_HALF_HEIGHT, 0.0)


## The outline's angle towards a world point (seen from the middle).
func angle_toward(world: Vector3) -> float:
	var at := local_of(world)
	return atan2(at.z / half_size.y, at.x / half_size.x)


## On the ground at the rim, at that angle, `out` metres outside it (negative: inside).
func rim_point(a: float, out := 0.0) -> Vector3:
	var rim := _rim(a)
	var from_middle := Vector3(rim.x, 0.0, rim.z)
	return world_of(rim + from_middle.normalized() * out)


## Rings on the water where something went in or came out, spreading through any already there.
func ripple(world: Vector3) -> void:
	if _look == null: return
	var at := local_of(world)
	if _ripples.size() >= RIPPLES: _ripples.pop_front()
	_ripples.append(Vector3(at.x, at.z, 0.0))
	_send_ripples()


func _send_ripples() -> void:
	var slots := PackedVector4Array()
	for i in RIPPLES:
		var ring: Vector3 = _ripples[i] if i < _ripples.size() else Vector3(0.0, 0.0, -1.0)
		slots.append(Vector4(ring.x, ring.y, ring.z, 0.0))
	_look.set_shader_parameter("ripples", slots)


## The magic's glow over the water, fading.
func pulse(amount := 1.5) -> void:
	_glow = maxf(_glow, amount)


## The magic's flash where someone goes in or comes out, as the mirror flashes (it hides the
## moment she is gone or there, and the eye fills in the rest): a burst of light, a glare over her,
## rings on the water and the pool's glow.
func flash(world: Vector3) -> void:
	if not grown: return
	pulse(1.0)
	ripple(world)
	var at := world + Vector3.UP * 0.5 * scale_factor
	var light := OmniLight3D.new()
	light.light_color = Color(0.7, 0.95, 1.0)
	light.light_energy = 6.0
	light.omni_range = 5.0 * scale_factor
	add_child(light)
	light.global_position = at
	var look := ShaderMaterial.new(); look.shader = FLASH
	var glare := MeshInstance3D.new()
	var quad := QuadMesh.new(); quad.size = Vector2.ONE * 2.2 * scale_factor
	glare.mesh = quad
	glare.material_override = look
	glare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glare)
	glare.global_position = at
	var fade := create_tween().set_parallel()
	fade.tween_property(light, "light_energy", 0.0, 0.8).set_ease(Tween.EASE_OUT)
	fade.tween_method(func(v: float) -> void: look.set_shader_parameter("strength", v), 1.0, 0.0, 0.55).set_ease(Tween.EASE_IN)
	fade.tween_property(glare, "scale", Vector3.ONE * 1.4, 0.55)
	fade.chain().tween_callback(light.queue_free)
	fade.tween_callback(glare.queue_free)
