extends Node3D
## A cottage normally draws one closed mesh. The first pull exposes the hollow
## case and gives each front its own moving target. Nothing polls for proximity.
const KIT := preload("res://world/interiors/horseville/cabinets.res")
const CUPBOARDS := preload("res://world/household/cupboards.gd")
const SURFACES := preload("res://world/household/surfaces.gd")
const ADDRESS_BOOK := &"cottage_control_records"
const FIXTURES := &"cottage_cabinets"
const SCRIPT := "res://world/interiors/horseville/cabinets.gd"
static var models: Dictionary = KIT.get_meta("models")
static var _solids := {}

var address: String
var kind: String
var state := {}
var items := {}
var drawers := {}
var face: MeshInstance3D
var case_body: StaticBody3D
var shell: CollisionShape3D

static func shape(mesh: ArrayMesh) -> ConcavePolygonShape3D:
	if not _solids.has(mesh):
		var solid := mesh.create_trimesh_shape()
		solid.backface_collision = true
		_solids[mesh] = solid
	return _solids[mesh]

static func attach(model: Node3D, id: String, location: String, paint: MeshInstance3D) -> void:
	var target := model.get_node_or_null("Collision") as StaticBody3D
	if target == null: target = model.get_node_or_null("CookingCounterSolid") as StaticBody3D
	if target == null or target.get_child_count() == 0: return
	var control: Node3D = load(SCRIPT).new()
	control.name = "Cabinet"
	control.address = location
	control.kind = id
	control.face = paint
	control.case_body = target
	control.shell = target.get_child(0)
	model.add_child(control)
	control.install()

func install() -> void:
	add_to_group(FIXTURES)
	add_to_group("fixed_controls")
	items[kind] = case_body
	case_body.set_meta("cottage_control", self)
	if not case_body.has_meta("fixture_id"): case_body.set_meta("fixture_id", kind)
	case_body.collision_layer |= SURFACES.TOUCH
	var ledger := get_tree().get_first_node_in_group(ADDRESS_BOOK)
	if ledger != null: apply_state(ledger.cottage_pulls)

# Only small arrays of named open leaves cross a checkpoint or a streaming
# boundary. The current kit, address and front must all agree on restore.
static func restore(tree: SceneTree, book: Dictionary, data: Variant) -> void:
	book.clear()
	if data is Dictionary:
		for key: Variant in data:
			if book.size() >= 2048: break
			if not key is String or key.length() > 175 or not data[key] is Array: continue
			var id: String = key.get_slice("|", 1)
			if not models.has(id) or data[key].size() > models[id].leaves.size(): continue
			var accepted := []
			for name_key: Variant in data[key]:
				if name_key is String and models[id].leaves.has(name_key) and name_key not in accepted:
					accepted.append(name_key)
			if not accepted.is_empty(): book[key] = accepted
	for fitting: Node3D in tree.get_nodes_in_group(FIXTURES):
		if not fitting.is_queued_for_deletion(): fitting.apply_state(book)

func apply_state(book: Dictionary) -> void:
	state.clear()
	for handle: String in book.get(address, []):
		if models[kind].leaves.has(handle): state["pull/" + handle] = true
	if state.is_empty():
		_collect()
		return
	_split()
	for info: Dictionary in drawers[kind].values():
		CUPBOARDS.pose_now(info, case_body, state.has("pull/" + info.item))

func _remember() -> void:
	var ledger := get_tree().get_first_node_in_group(ADDRESS_BOOK)
	if ledger == null: return
	var book: Dictionary = ledger.cottage_pulls
	var handles := []
	for handle: String in models[kind].leaves:
		if state.has("pull/" + handle): handles.append(handle)
	if handles.is_empty():
		book.erase(address)
	else:
		book[address] = handles

func _split() -> void:
	if drawers.has(kind): return
	var data: Dictionary = models[kind]
	face.mesh = data.shell
	shell.shape = shape(data.shell)
	if not case_body.has_node("Tailoring"): case_body.collision_layer &= ~SURFACES.TOUCH
	var records := {}
	for handle: String in data.leaves:
		var part: Dictionary = data.leaves[handle].duplicate()
		var anchor: Vector3 = part.anchor
		var rest := Transform3D(Basis.IDENTITY, anchor)
		var leaf := MeshInstance3D.new()
		leaf.name = "Front_" + handle
		leaf.mesh = part.mesh
		leaf.transform = rest
		leaf.material_override = face.material_override
		leaf.cast_shadow = face.cast_shadow
		leaf.visibility_range_end = face.visibility_range_end
		leaf.visibility_range_end_margin = face.visibility_range_end_margin
		leaf.visibility_range_fade_mode = face.visibility_range_fade_mode
		add_child(leaf)
		part.node = leaf
		part.rest = rest
		var grip := SURFACES.body(self, "Pull_" + handle, 1 | SURFACES.TOUCH, rest)
		grip.set_meta("fixture_id", kind)
		grip.set_meta("handle", handle)
		grip.set_meta("cottage_control", self)
		var holder := CollisionShape3D.new()
		holder.shape = shape(part.mesh)
		grip.add_child(holder)
		records[handle] = {"grip":grip, "part":part, "origin":anchor, "noun":part.noun, "item":handle}
	drawers[kind] = records

func _collect() -> void:
	if not state.is_empty() or drawers.is_empty(): return
	for info: Dictionary in drawers[kind].values():
		for node: Node in [info.part.node, info.grip]:
			remove_child(node)
			node.queue_free()
	drawers.clear()
	face.mesh = models[kind].closed
	shell.shape = shape(face.mesh)
	case_body.collision_layer |= SURFACES.TOUCH

# Hit the installed triangles first. The local front rectangle disambiguates
# the matching pull on an unopened, single-surface piece. Never take shelf,
# burner, tap, worktop or side panel hits as a request to open something.
func identify(target: StaticBody3D, at: Vector3) -> String:
	if not is_visible_in_tree() or is_queued_for_deletion() or not at.is_finite(): return ""
	if target != case_body: return str(target.get_meta("handle", ""))
	if not drawers.is_empty(): return ""
	var point := to_local(at)
	var parts: Dictionary = models[kind].leaves
	for handle: String in parts:
		var row: Dictionary = parts[handle]
		var half: Vector3 = row.size * .5
		var offset: Vector3 = point - row.anchor - row.offset
		if absf(offset.x) > half.x + .001 or absf(offset.y) > half.y + .002: continue
		if offset.z < -half.z - .006 or offset.z > half.z + .06: continue
		return handle
	return ""

func outline(_key: String, handle := "") -> Node3D:
	if drawers.has(kind) and drawers[kind].has(handle): return drawers[kind][handle].part.node
	return face

func prompt(key: String, _point: Vector3, handle := "") -> String:
	if kind != key or not models[kind].leaves.has(handle): return ""
	if drawers.is_empty(): return "Open " + str(models[kind].leaves[handle].noun)
	return CUPBOARDS.prompt(self, drawers[kind][handle])

func use_control(key: String, _inventory: Node, _side: String, point: Vector3, handle := "") -> bool:
	if not is_inside_tree() or not is_visible_in_tree() or not point.is_finite() or is_queued_for_deletion(): return false
	if key != kind or not models[kind].leaves.has(handle): return false
	if drawers.is_empty() and identify(case_body, point) != handle: return false
	_split()
	var info: Dictionary = drawers[kind][handle]
	CUPBOARDS.use(self, kind, info)
	_remember()
	if state.is_empty():
		var tween: Tween = info.grip.get_meta("movement")
		tween.finished.connect(_collect, CONNECT_ONE_SHOT)
	return true
