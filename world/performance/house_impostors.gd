extends MultiMeshInstance3D
## One quad per distant A–H cottage. Keep the actual plot, room, door, collider
## and merged shadow owners intact. Only the long-range draws change hands.
const VIEW := preload("res://world/player_view.gd")
const SELF := "res://world/performance/house_impostors.gd"
const ATLAS := "res://world/performance/house_views.res"
const SHADER := "res://world/performance/house_impostor.gdshader"
const DESIGNS := "abcdefgh"
const VIEWS := 29
# The farthest batch centre from the plaza is 370.3 m. Restore every
# house by town centre, with a 64 m band to avoid flicker on fly-bys.
const NEAR := 400.0
const FAR := 464.0
const STEP := 8.0
# Shorter ranges already end before even the closest corner of a far cell.
const SHORT_RANGE := 224.0
# Same XZ cells as TownRenderBudget._batch_background_houses.
const CELL := 32.0

# Conservative interior volume common to the three variants and their
# reflections in each non-enterable background cottage. These are local
# metres of the exterior mesh. Only the camera culler uses these volumes.
const OPAQUE_CORE := {
	"a": [19421, AABB(Vector3(-2.93, 0.459, -3.31), Vector3(5.86, 5.721, 6.343))],
	"b": [19163, AABB(Vector3(-2.26, 0.427, -2.85), Vector3(4.52, 5.023, 5.007))],
	"c": [23206, AABB(Vector3(-2.52, 0.605, -2.66), Vector3(5.04, 4.655, 2.907))],
	"e": [26578, AABB(Vector3(-4.71, 1.08, -1.27), Vector3(9.42, 3.97, 2.57))],
	"f": [20703, AABB(Vector3(-4.39, 0.718, -2.2), Vector3(8.78, 4.882, 4.787))],
	"g": [25536, AABB(Vector3(-2.78, 0.75, -2.11), Vector3(5.56, 4.44, 3.95))],
	"h": [24461, AABB(Vector3(-3.53, 0.822, -1.57), Vector3(7.06, 4.588, 3.17))],
}
var _cores: Dictionary = {}
var _occluded: Dictionary = {}

func _cover(house: Node3D, shell: MeshInstance3D, code: String) -> OccluderInstance3D:
	if not OPAQUE_CORE.has(code) or shell.skin != null or shell.transparency > 0.: return null
	if not shell.mesh is ArrayMesh or shell.mesh.get_surface_count() != 1: return null
	var path := "res://world/interiors/horseville/scenery/house_%s_bg.scn" % code
	if not shell.mesh.resource_path.begins_with(path+"::") or _occluded.has(path): return null
	var paint := shell.get_active_material(0) as ShaderMaterial
	if paint == null or paint.shader == null or not paint.shader.code.contains("house_parts"): return null
	if shell.mesh.surface_get_array_len(0) != OPAQUE_CORE[code][0]: return null
	var draw := house.get_node_or_null("ClosedRoomCore") as OccluderInstance3D
	if draw != null: return draw
	var area: AABB = OPAQUE_CORE[code][1]
	if not _cores.has(code):
		var shape := BoxOccluder3D.new()
		shape.size = area.size
		_cores[code] = shape
	draw = OccluderInstance3D.new()
	draw.name = "ClosedRoomCore"
	draw.occluder = _cores[code]
	draw.transform = shell.transform * Transform3D(Basis.IDENTITY, area.get_center())
	house.add_child(draw)
	return draw

class Lot:
	var blockers: Array[OccluderInstance3D] = []
	var houses: Array[Node3D] = []
	var designs := PackedByteArray()
	var batches: Array[MultiMeshInstance3D] = []
	var hidden: Array[GeometryInstance3D] = []
	var centre := Vector3.ZERO
	var far := false
	var batched := 0

	func add(house: Node3D, design: int) -> void:
		centre = centre.lerp(house.global_position, 1.0 / (houses.size() + 1))
		houses.append(house)
		designs.append(design)

	func conceal(draw: GeometryInstance3D) -> void:
		if not draw.visible or draw.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: return
		if draw.visibility_range_end > 0.0 and draw.visibility_range_end < SHORT_RANGE: return
		hidden.append(draw)
		draw.visible = false

	func switch(distant: bool) -> void:
		far = distant
		for wall in blockers:
			if is_instance_valid(wall): wall.visible = not distant
		if far:
			for batch in batches: conceal(batch)
			# Gather on departure, after window merging and all late art.
			# The interior owns its own short visibility ranges.
			for house in houses:
				for part in house.get_children():
					if part.name == "HouseInterior": continue
					if part is GeometryInstance3D: conceal(part)
					if part.get_child_count() == 0: continue
					for draw in part.find_children("*", "GeometryInstance3D", true, false):
						conceal(draw)
		else:
			for draw in hidden:
				if is_instance_valid(draw): draw.visible = true
			hidden.clear()

var enabled := true:
	set(value):
		if enabled == value: return
		enabled = value
		if not is_inside_tree() or not is_node_ready(): return
		if not enabled: _restore()
		set_process(enabled)
		if enabled: _process(0.0)

var _town: Node3D
var _lots: Array[Lot] = []
var _by_house := {}
var _centres := PackedVector3Array()
var _spans := PackedFloat32Array()
var _last := Vector3.INF
var _checked_at := Vector3.ZERO
var _safe_distance_sq := 0.0
var _dirty := true
var _glow: MultiMeshInstance3D

static func attach(town: Node3D) -> void:
	if town.has_node("HouseImpostors") or "--house-impostors=off" in OS.get_cmdline_user_args(): return
	if not ResourceLoader.exists(ATLAS) or not ResourceLoader.exists(SHADER): return
	var node: MultiMeshInstance3D = (load(SELF) as Script).new()
	if not node._prepare(load(ATLAS)):
		node.free()
		return
	node.name = "HouseImpostors"
	town.add_child(node)

static func _texture(views: Variant) -> Texture2DArray:
	if not views is Array or views.size() != DESIGNS.length() * VIEWS: return null
	var images: Array[Image] = []
	for view: Variant in views:
		if not view is Image or view.is_empty(): return null
		if not images.is_empty():
			if view.get_size() != images[0].get_size() or view.get_format() != images[0].get_format(): return null
			if view.has_mipmaps() != images[0].has_mipmaps(): return null
		images.append(view)
	var texture := Texture2DArray.new()
	return texture if texture.create_from_images(images) == OK else null

func _prepare(bank: Resource) -> bool:
	if bank == null: return false
	var centres: Variant = bank.get_meta("centres", PackedVector3Array())
	var spans: Variant = bank.get_meta("spans", PackedFloat32Array())
	if not centres is PackedVector3Array or centres.size() != DESIGNS.length(): return false
	if not spans is PackedFloat32Array or spans.size() != DESIGNS.length(): return false
	_centres = centres
	_spans = spans
	for i in _spans.size():
		if not _centres[i].is_finite() or not is_finite(_spans[i]) or _spans[i] <= 0.0: return false
	var profiles := _texture(bank.get_meta("views", []))
	if profiles == null: return false
	var normals := _texture(bank.get_meta("normals", []))
	var paint := ShaderMaterial.new()
	paint.shader = load(SHADER) as Shader
	if paint.shader == null: return false
	paint.set_shader_parameter("profiles", profiles)
	# Old atlases carry only colour. Keep a valid binding even when the
	# shader uses its analytic normal instead of sampling a second bank.
	paint.set_shader_parameter("normals", normals if normals != null else profiles)
	paint.set_shader_parameter("has_normals", normals != null)
	paint.set_shader_parameter("centres", _centres)
	paint.set_shader_parameter("spans", _spans)
	material_override = paint
	visible = false
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	gi_mode = GI_MODE_DISABLED
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = card
	return true

func _ready() -> void:
	_town = get_parent() as Node3D
	_watch(_town)
	set_process(enabled)

func _watch(holder: Node) -> void:
	if holder == null or holder.child_entered_tree.is_connected(_changed): return
	holder.child_entered_tree.connect(_changed)
	holder.child_exiting_tree.connect(_changed)

func _changed(child: Node) -> void:
	var label := str(child.name)
	if label.begins_with("plot_") or label.begins_with("bg_") or label.begins_with("Batch_"):
		_dirty = true
	elif label in ["BackgroundHouses", "BatchedBackgroundHouses", "WindowGlow"]:
		_dirty = true

static func _design(house: Node3D, background: bool) -> int:
	# The shader's view transform assumes the positive uniform plot scale.
	var xf := house.global_transform
	if not xf.is_finite() or xf.basis.determinant() <= 0.0 or not xf.basis.is_conformal(): return -1
	var path := house.scene_file_path
	var letter := path.get_file().substr(6, 1)
	if letter.is_empty(): return -1
	var index := DESIGNS.find(letter)
	if index < 0: return -1
	if background:
		if path != "res://world/interiors/horseville/scenery/house_%s_bg.scn" % letter: return -1
	else:
		var base := "res://world/towns/horseville/house_" + letter
		if path != base + ".scn" and path != base + ".tscn": return -1
	return index

static func _cell(centre: Vector3) -> Vector2i:
	return Vector2i(floori(centre.x / CELL), floori(centre.z / CELL))

func _index() -> void:
	_restore()
	_dirty = false
	_lots.clear()
	_by_house.clear()
	var background := _town.get_node_or_null("BackgroundHouses")
	var batches := _town.get_node_or_null("BatchedBackgroundHouses")
	_watch(background)
	var mods:=get_node_or_null("/root/Mods")
	if mods != null and mods.has_method(&"pack_rows"):
		for pack: Dictionary in mods.pack_rows():
			if not pack.mounted or pack.bundled: continue
			for path: String in pack.overrides:
				if path.begins_with("res://world/interiors/horseville/scenery/"): _occluded[path] = true
	_watch(batches)
	var cells := {}
	for holder: Node in [_town, background]:
		if holder == null: continue
		var bg := holder == background
		for child in holder.get_children():
			if not child is Node3D or not str(child.name).begins_with("bg_" if bg else "plot_"): continue
			var design := _design(child, bg)
			if design < 0 or not child.visible: continue
			var shell := child.get_node_or_null("Exterior") as MeshInstance3D
			if shell == null or shell.mesh == null: continue
			var lot: Lot
			if shell.visible:
				lot = Lot.new()
				_lots.append(lot)
			elif bg and batches != null:
				# Hidden originals stay hidden. Their batch is indivisible.
				var key := _cell((shell.global_transform * shell.get_aabb()).get_center())
				if not cells.has(key): cells[key] = Lot.new()
				lot = cells[key]
			else: continue
			lot.add(child, design)
			if bg:
				var wall:=_cover(child,shell,DESIGNS.substr(design,1))
				if wall!=null:lot.blockers.append(wall)
	if batches != null:
		for batch in batches.get_children():
			if not batch is MultiMeshInstance3D or not batch.visible or batch.multimesh == null: continue
			var lot: Lot = cells.get(_cell(batch.global_position))
			if lot == null: continue
			lot.batches.append(batch)
			lot.batched += batch.multimesh.instance_count
	for lot: Lot in cells.values():
		# A mod with a different batching layout keeps its original draws.
		if lot.batched == lot.houses.size(): _lots.append(lot)
	for lot in _lots:
		for house in lot.houses:
			_by_house[house] = lot
	multimesh.instance_count = _by_house.size()
	multimesh.visible_instance_count = 0

func _process(_delta: float) -> void:
	# The render budget needs visible originals for its deferred shadow merge.
	if _dirty:
		if _town.has_node("RenderBudget") and not _town.has_node("MergedShadows"): return
		_index()
	var camera := VIEW.camera(self)
	if camera == null: return
	var eye := camera.global_position
	if not eye.is_finite() or eye.distance_squared_to(_last) < STEP * STEP: return
	_last = eye
	# Keep the same eight-metre sample points. From the last full review the
	# distance to any fixed lot can change by at most the camera's displacement.
	if eye.distance_squared_to(_checked_at) < _safe_distance_sq: return
	var changed := false
	var furthest_near_sq := 0.0
	var nearest_far_sq := INF
	for lot in _lots:
		var limit := NEAR if lot.far else FAR
		var d2 := eye.distance_squared_to(lot.centre)
		var distant := d2 > limit * limit
		if distant: nearest_far_sq = minf(nearest_far_sq,d2)
		else: furthest_near_sq = maxf(furthest_near_sq,d2)
		if distant == lot.far: continue
		_switch(lot, distant)
		changed = true
	# Use the new side of each hysteresis boundary. Leave 5 cm for rounding.
	var margin := minf(FAR - sqrt(furthest_near_sq),sqrt(nearest_far_sq) - NEAR)
	var safe := maxf(0.0,margin - 0.05)
	_safe_distance_sq = safe * safe
	_checked_at = eye
	if changed: _upload()

func _switch(lot: Lot, distant: bool) -> void:
	lot.switch(distant)
	# WindowGlow draws every open cottage in one batch outside its house.
	# A town-wide visibility change alone would leave glowing orphan panes
	# floating in front of individual lots that already switched to cards.
	var panes := _town.get_node_or_null("WindowGlow")
	if panes != null and panes.has_method("set_impostor"):
		for house: Node3D in lot.houses:
			if is_instance_valid(house): panes.set_impostor(house, distant)

func _upload() -> void:
	var count := 0
	var bounds := AABB()
	var local := global_transform.affine_inverse()
	for lot in _lots:
		if not lot.far: continue
		for i in lot.houses.size():
			var xf := local * lot.houses[i].global_transform
			var design := lot.designs[i]
			multimesh.set_instance_transform(count, xf)
			multimesh.set_instance_custom_data(count, Color(design, 0, 0, 0))
			# Bound the rotating square and its depth offset toward the eye.
			var at := xf * _centres[design]
			var scale := xf.basis.get_scale().abs()
			var radius := _spans[design] * 0.8 * scale[scale.max_axis_index()]
			var box := AABB(at - Vector3.ONE * radius, Vector3.ONE * 2.0 * radius)
			bounds = box if count == 0 else bounds.merge(box)
			count += 1
	if count > 0: multimesh.custom_aabb = bounds
	multimesh.visible_instance_count = count
	visible = count > 0
	# The lamp owner draws all panes together. Leave its per-home state alone.
	if count > 0 and count == _by_house.size():
		var glow := _town.get_node_or_null("WindowGlow") as MultiMeshInstance3D
		if glow != null and glow.visible:
			_glow = glow
			glow.visible = false
	else: _restore_glow()
	if count > 0 and not get_tree().node_added.is_connected(_added):
		get_tree().node_added.connect(_added)
	elif count == 0 and get_tree().node_added.is_connected(_added):
		get_tree().node_added.disconnect(_added)

func _added(node: Node) -> void:
	if node is GeometryInstance3D and _town.is_ancestor_of(node):
		_late.call_deferred(node)

func _late(draw: Variant) -> void:
	if not is_instance_valid(draw) or not draw.is_inside_tree(): return
	var parent: Node = draw.get_parent()
	while parent != null and parent != _town:
		if parent.name == "HouseInterior": return
		var lot: Lot = _by_house.get(parent)
		if lot != null:
			if lot.far: lot.conceal(draw)
			return
		parent = parent.get_parent()

func _restore_glow() -> void:
	if is_instance_valid(_glow): _glow.visible = true
	_glow = null

func _restore() -> void:
	if get_tree().node_added.is_connected(_added): get_tree().node_added.disconnect(_added)
	_restore_glow()
	for lot in _lots:
		if lot.far: _switch(lot, false)
	visible = false
	if multimesh != null: multimesh.visible_instance_count = 0
	_last = Vector3.INF
	_safe_distance_sq = 0.0

func _exit_tree() -> void:
	_restore()
