extends RefCounted
## One view per decision. Handles never persist, even when a room with the
## same name reloads. The model only sees labels and actions, never paths.
const MAX_HANDLES := 64
const LIMIT := 8
var sequence: int
var _refs := {}
## First comparison point within a single investigation. A broad
## survey may evict an observation from short memory before the next
## instruction can inspect the changed object. This never leaves the run.
var differences:={}
## Optional dispatch pins for tools with a single implicit target. Private
## to this turn, unaddressable in generated code and never persisted.
var _pins := {}


func pin(key: String, node: Node) -> void:
	if _pins.size() < MAX_HANDLES and not _pins.has(key) and is_instance_valid(node):
		_pins[key] = weakref(node)


func matches(key: String, node: Node) -> bool:
	if not _pins.has(key): return true
	return is_instance_valid(node) and _pins[key].get_ref() == node

var _serial := 0
var _shortlist: Array[Dictionary] = []

func _init(nonce: int) -> void:
	sequence = nonce

func issue(kind: String, node: Node, data := {}, label := "") -> String:
	if not is_instance_valid(node) or not node.is_inside_tree() or _refs.size() >= MAX_HANDLES: return ""
	_serial += 1
	var key := "h%d_%d" % [sequence, _serial]
	_refs[key] = {"kind":kind,"ref":weakref(node),"data":data}
	if not label.is_empty() and _shortlist.size() < LIMIT:
		_shortlist.append({"id":key,"kind":kind,"label":label.left(52)})
	return key

## What was seen when the request was made, for asking the same request again.
## A new try starts from there, so failed tries never use up the handles.
func copy() -> RefCounted:
	var out: RefCounted = get_script().new(sequence)
	out._refs = _refs.duplicate()
	out._pins = _pins.duplicate()
	out._serial = _serial
	out._shortlist = _shortlist.duplicate(true)
	out.differences = differences.duplicate(true)
	return out


func handles() -> Array:
	return _refs.keys()

func visible() -> Array:
	return _shortlist.duplicate(true)

func resolve(handle: String, kind := "") -> Dictionary:
	var row: Dictionary = _refs.get(handle,{})
	if row.is_empty() or (not kind.is_empty() and row.kind != kind): return {}
	var node: Node = row.ref.get_ref()
	if not is_instance_valid(node) or not node.is_inside_tree() or node.is_queued_for_deletion(): return {}
	return {"node":node,"kind":row.kind,"data":row.data}

static func near(a: Node3D, b: Node3D, gap: float) -> bool:
	return is_instance_valid(a) and is_instance_valid(b) and a.is_inside_tree() and b.is_inside_tree() and a.global_position.distance_squared_to(b.global_position) <= gap*gap

## A player handle points to the eye (including a tracked headset).
## Match the movement owner's ground-level separation, floor tolerance
## and visibility, even if the head moved between arrival and dispatch.
static func player_reach(actor:Node3D,viewer:Node3D,distance:float)->String:
	if not is_instance_valid(actor) or not is_instance_valid(viewer) or not actor.is_inside_tree() or not viewer.is_inside_tree():return "target_changed"
	var nav:=actor.get_node_or_null("Navigator")
	if nav==null or not nav.has_method("command_target_floor") or not nav.has_method("command_target_visible"):return "unreachable"
	var offset:=viewer.global_position-actor.global_position
	if not offset.is_finite() or Vector2(offset.x,offset.z).length_squared()>distance*distance:return "out_of_reach"
	var floor_at:Vector3=nav.command_target_floor(viewer.global_position)
	if not floor_at.is_finite() or absf(actor.global_position.y-floor_at.y)>=.65:return "out_of_reach"
	if not nav.command_target_visible(viewer):return "out_of_sight"
	return ""


## Keep only the closest K. The input lists belong to the domain (seats,
## door group, book inventory). No scene tree scans or per-frame queries.
static func rank(rows: Array, candidate: Dictionary, distance: float) -> void:
	var i := rows.size()
	while i > 0 and rows[i-1].distance > distance: i -= 1
	if i >= LIMIT: return
	candidate.distance = distance
	rows.insert(i,candidate)
	if rows.size() > LIMIT: rows.pop_back()
