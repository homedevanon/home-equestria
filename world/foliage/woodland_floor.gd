extends RefCounted
## Companion to BiomeFoliage. The owner already ticks the streaming window,
## knows when Terrain3D tiles arrive and reports obstacles to pony navigation.
## Queue only entering cells and batch all visible examples of a mesh together.
const EVERFREE := preload("res://world/foliage/everfree_catalogue.gd")
const SURFACES := preload("res://world/terrain/highlands/surfaces.gd")
const SHADE := preload("res://world/foliage/woodland.gdshader")
const SMALL := 16
const GROVE := 64
const SLICE_USEC := 510
enum {FERN, LOG, FIR, CROWN, CAPS, GRAVEL, SCREE}
const DISTANT := preload("res://world/foliage/pine_impostors.gd")
var horizon: RefCounted
var water := preload("res://world/foliage/woodland_water.gd").new()
var clearings := FastNoiseLite.new()
var host: Node3D
var library: MeshLibrary
var field: PackedByteArray
var batches: Array[MultiMeshInstance3D] = []
var tiles := {}
var waiting: Array[Vector3i] = []
var next := 0
var centre := Vector2i(99999,99999)
var dirty := false
var quality := -1
var density := 0.
var last_flush := 0

func _init(parent: Node3D) -> void:
	host = parent
	# An irregular tree line with clearings from entire gullies to small stands.
	clearings.seed = 0x46159
	clearings.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	clearings.frequency = .0042
	clearings.fractal_octaves = 5

func _mount() -> void:
	library = load("res://world/foliage/woodland.res")
	field = library.get_meta("canopy")
	for kind in library.get_item_list():
		var mat := ShaderMaterial.new()
		mat.shader = SHADE
		mat.set_shader_parameter("kind",kind)
		if kind == FIR or kind == CROWN:
			var image: Image = library.get_meta("spray" if kind == FIR else "profile")
			mat.set_shader_parameter("foliage",ImageTexture.create_from_image(image))
		if SURFACES.local_detail() != null and kind != CROWN:
			mat.set_shader_parameter("painted",true)
			mat.set_shader_parameter("ground_layers",SURFACES.local_detail())
		var node := MultiMeshInstance3D.new()
		node.name = "Woodland_" + library.get_item_name(kind)
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind == FIR else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		batch.mesh = library.get_item_mesh(kind)
		node.multimesh = batch
		host.add_child(node)
		batches.append(node)

func _release(key: Vector3i) -> void:
	var entry: Dictionary = tiles[key]
	if entry.has("trunks"):
		var body: StaticBody3D = entry.trunks
		body.collision_layer = 0
		host._invalidate(AABB(body.position-Vector3(0,32,0),Vector3(GROVE,1024,GROVE)), &"")
		body.queue_free()
	tiles.erase(key)
	dirty = true

func invalidate(bounds: Rect2) -> void:
	for key: Vector3i in tiles.keys():
		var span := SMALL if key.y == 0 else GROVE
		if bounds.intersects(Rect2(Vector2(key.x,key.z)*span,Vector2.ONE*span)):
			_release(key)
			centre = Vector2i(99999,99999)

func plan(point: Vector2, tier: int, scale: float) -> void:
	# From the town the mountains are still visible. Only close scatter
	# sleeps here. The low tiers retain their existing no-grove budget.
	if horizon==null and tier>=2 and scale>0.: horizon = DISTANT.new(host)
	if horizon!=null: horizon.plan(point,tier,scale if tier>=2 else 0.)
	# No nearby clusters or work queue at all in the populated core.
	if point.distance_squared_to(Vector2(330.,-100.)) < 770.*770.: scale = 0.
	var at := Vector2i((point/SMALL).floor())
	if tier != quality or not is_equal_approx(scale,density):
		for old: Vector3i in tiles.keys(): _release(old)
		quality = tier
		density = scale
		centre = Vector2i(99999,99999)
		waiting.clear()
		next = 0
		if tier < 2 or density <= 0.:
			for node in batches: node.visible = false
			return
		if library == null: _mount()
		for i in batches.size():
			var reach := 170. if i==CROWN else (23. if tier >= 3 else 17.)
			batches[i].material_override.set_shader_parameter("reach",reach)
	if quality < 2 or density <= 0. or centre == at: return
	centre = at
	var wanted := {}
	var band := 1
	for i in range(band+1):
		for z in range(-i,i+1):
			for x in range(-i,i+1):
				if maxi(absi(x),absi(z)) == i: wanted[Vector3i(at.x+x,0,at.y+z)] = true
	var grove := Vector2i((point/GROVE).floor())
	var radius := 3
	for i in range(radius+1):
		for z in range(-i,i+1):
			for x in range(-i,i+1):
				if maxi(absi(x),absi(z)) != i or x*x+z*z > radius*radius: continue
				var level := 1 if i <= 1 else 2
				wanted[Vector3i(grove.x+x,level,grove.y+z)] = true
	for key: Vector3i in tiles.keys():
		if not wanted.has(key): _release(key)
	waiting.clear()
	next = 0
	for key: Vector3i in wanted:
		if not tiles.has(key): waiting.append(key)

func stream(data: Object) -> void:
	if next >= waiting.size(): return
	var start := Time.get_ticks_usec()
	var tight := false
	while next < waiting.size():
		var key := waiting[next]
		next += 1
		var tile := _scatter(key,data)
		tiles[key] = tile
		dirty = dirty or not tile.is_empty()
		tight = tight or key.y <= 1
		if Time.get_ticks_usec()-start >= SLICE_USEC: break
	if dirty and (next == waiting.size() or Time.get_ticks_msec()-last_flush > (130 if tight else 245)):
		_flush()

func _flush() -> void:
	var rows: Array = []
	for i in batches.size(): rows.append([])
	for tile: Dictionary in tiles.values():
		for kind: int in tile.get("models",{}): rows[kind].append_array(tile.models[kind])
	var near: Array = []
	var eye := (Vector2(centre) + Vector2(.5,.5))*SMALL
	var radius := 45. if quality >= 3 else 28.
	for t: Transform3D in rows[FIR]:
		if Vector2(t.origin.x,t.origin.z).distance_squared_to(eye) > radius*radius:
			rows[CROWN].append(t)
		else:
			near.append(t)
	rows[FIR] = near
	for i in batches.size():
		var batch := batches[i].multimesh
		var count: int = rows[i].size()
		batches[i].visible = count > 0
		if count == 0: continue
		batch.instance_count = count
		for j in count: batch.set_instance_transform(j,rows[i][j])
	dirty = false
	last_flush = Time.get_ticks_msec()

func _woods(p: Vector2) -> float:
	var cell := Vector2i(((p+Vector2(8196,10244))/Vector2(20488,16392)*Vector2(640,512)).floor())
	if cell.x < 0 or cell.y < 0 or cell.x >= 640 or cell.y >= 512: return 0.
	return field[cell.y*640+cell.x]/255.

static func _growable(control: int) -> bool:
	if control & 4: return false
	var base := (control >> 27) & 31
	var over := (control >> 22) & 31
	var blend := (control >> 14) & 255
	const BARE := [1,4,5,6,7,8,9,18]
	return not base in BARE and (blend < 52 or not over in BARE)

func _scatter(key: Vector3i, data: Object, samples := false) -> Dictionary:
	var floor_patch := key.y == 0
	var span := SMALL if floor_patch else GROVE
	var corner := Vector2(key.x,key.z)*span
	var mid := corner + Vector2.ONE*span*.5
	var distance2 := mid.distance_squared_to(Vector2(330,-100))
	# The authored groves and planted shelf already leave the two stream
	# banks clear. Do not add another forest on top of them.
	var slope := mid - Vector2(680,-2680)
	if floor_patch and mid.distance_squared_to(Vector2(303,-2570))<455.*455.: return {}
	var natural := smoothstep(1050.,1420.,(slope*Vector2(.86,1.)).length())
	if natural<=0. and not floor_patch: return {}
	if not floor_patch and distance2 < 1360.*1360.: return {}
	# Respect the original town, farms and imported trees. Inside their
	# protected area only dress the native Everfree floor and high rock.
	var dark := floor_patch and WorldLayout.footprint(WorldLayout.region("everfree")).has_point(mid)
	var base: float = data.get_height(Vector3(mid.x,0,mid.y))
	if not is_finite(base) or base > 960.: return {}
	if not dark and distance2 < 1000.*1000. and base < 205.: return {}
	if not dark and base < 132. and _woods(mid) < .085: return {}
	if not floor_patch and base > 655.: return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x,span,key.z)) ^ 0x6D6153
	var models := {}
	var thresholds := PackedFloat32Array()
	var trunks: StaticBody3D
	var count := 24 if floor_patch else 64
	for i in count:
		# Jittered slots keep large trunks apart. All later decisions are
		# local hashes so the same tree survives the near/far handoff.
		var slot := Vector2(i%8,i>>3)
		var p := corner + (Vector2(rng.randf(),rng.randf())*span if floor_patch else (slot+Vector2(.19,.19)+Vector2(rng.randf(),rng.randf())*.62)*8.)
		var chance := rng.randf()
		var mix_id := rng.randf()
		var spin := rng.randf()*TAU
		var scale := rng.randf_range(.72,1.37)
		if chance >= density or (floor_patch and quality < 3 and i >= 15): continue
		var pos := Vector3(p.x,0.,p.y)
		pos.y = data.get_height(pos)
		if not pos.is_finite() or (not dark and pos.y < 1.) or water.submerged(pos): continue
		var forest := _woods(p)
		var mountain := smoothstep(150.,364.,pos.y)
		var upper := 1.-smoothstep(397.,639.,pos.y)
		var normal: Vector3 = data.get_normal(pos)
		if not normal.is_finite() or normal.y < .74 or not _growable(data.get_control(pos)): continue
		var kind := -1
		var basis := Basis(Vector3.UP,spin)
		if not floor_patch:
			var patch := (.64+clearings.get_noise_2dv(p)*1.13)*natural
			var line := upper * smoothstep(.76,.95,normal.y) * maxf(forest,mountain*.88)
			if chance > line * clampf(patch,.08*natural,1.) or line < .12: continue
			if samples: thresholds.append(chance)
			kind = FIR if key.y == 1 else CROWN
			scale *= (1.35+forest*.41) * lerpf(.64,1.,upper)
			if kind == FIR:
				if trunks == null:
					trunks = StaticBody3D.new()
					trunks.position = Vector3(corner.x,0,corner.y)
					trunks.collision_mask = 0
					trunks.set_meta("audio_material","wood")
				var shape := CollisionShape3D.new()
				var cylinder := CylinderShape3D.new()
				cylinder.radius = scale*.185
				cylinder.height = scale*4.2
				shape.shape = cylinder
				shape.position = pos-trunks.position + Vector3.UP*(cylinder.height*.5-.17)
				trunks.add_child(shape)
		else:
			var woodland := maxf(forest, .76 if dark else 0.)*upper
			if chance > maxf(mountain*.70,woodland): continue
			if woodland > mountain*.52:
				if mix_id < .49: kind = FERN
				elif mix_id < .58 and normal.y > .975: kind = LOG
				elif mix_id < .67: kind = CAPS
				elif mix_id < .94: kind = GRAVEL
				else: kind = FERN if dark else FIR
				if kind == FIR: scale *= .145
			else:
				kind = GRAVEL if mix_id < .68 else SCREE
				if mix_id > .89 and upper > .6:
					kind = FIR
					scale *= .22
			if dark and not EVERFREE.clears_trail(pos,1.6*scale if kind == LOG else .35): continue
			if kind != FIR: basis = Basis(Quaternion(Vector3.UP,normal)) * basis
		if not models.has(kind): models[kind] = []
		models[kind].append(Transform3D(basis.scaled(Vector3.ONE*scale),pos))
	if models.is_empty(): return {}
	var result := {"models":models}
	if samples: result.thresholds = thresholds
	if trunks != null:
		host.add_child(trunks)
		result.trunks = trunks
		host._invalidate(AABB(trunks.position-Vector3(0,32,0),Vector3(GROVE,1024,GROVE)),&"")
	return result

## Called only for an actual step. No per-plant Area3D or physics polling.
func surface(at: Vector3) -> String:
	if quality < 2 or density <= 0.: return ""
	var cell := Vector2i((Vector2(at.x,at.z)/SMALL).floor())
	var tile: Dictionary = tiles.get(Vector3i(cell.x,0,cell.y),{})
	var models: Dictionary = tile.get("models",{})
	for kind in [GRAVEL, SCREE, LOG, FERN]:
		for t: Transform3D in models.get(kind,[]):
			if t.origin.distance_squared_to(at) > 3.: continue
			var local := t.affine_inverse()*at
			if absf(local.y) > .48: continue
			if kind == LOG:
				if absf(local.x)<1.27 and absf(local.z)<.22: return "wood"
			elif Vector2(local.x,local.z).length_squared() < (.5 if kind == SCREE else .24):
				return "leaves" if kind == FERN else "gravel"
	return ""
