extends Node
## Black eyes, books, apples and a black far Cantertown on AMD cards (player issues #29 and #30, RX 6650M, RX 6700 XT).
##
## Godot draws every solid surface twice: first only its depth, then its colour, and the colour is kept only
## where its depth is the same to the last bit. For a plain material the first pass uses the engine's own
## default shader, the second the material's. On those cards the two do not always come out the same, and
## a pixel that fails stays black (streaks of right colour are left on the apples and the book spines).
## A material that moves its own vertices is drawn with its own shader in both passes, and no such surface was
## reported. "Grow" by 0 makes a standard material one of those: nothing moves.
##
## Only on AMD: the shared shader saves work, and every other card draws it right. The custom shaders that
## were hit write VERTEX themselves (iris.gdshader, binding.gdshader).
## Try it anywhere with --one-depth=on, leave it out with --one-depth=off.
const PER_FRAME := 400
var changed := 0
var _queue: Array[WeakRef] = []
var _told := false

static func wanted() -> bool:
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--one-depth=on": return true
		if arg == "--one-depth=off": return false
	if RenderingServer.get_current_rendering_method() != "forward_plus": return false
	var card := (RenderingServer.get_video_adapter_vendor() + " " + RenderingServer.get_video_adapter_name()).to_upper()
	return "AMD" in card or "RADEON" in card

## The materials drawn with the engine's default shader in the depth pass (scene_shader_forward_clustered.h,
## uses_shared_shadow_material).
static func shares(material: Material) -> bool:
	var m := material as BaseMaterial3D
	return m != null and not m.grow and m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED \
		and m.cull_mode == BaseMaterial3D.CULL_BACK and m.billboard_mode == BaseMaterial3D.BILLBOARD_DISABLED \
		and m.blend_mode == BaseMaterial3D.BLEND_MODE_MIX and not m.no_depth_test

static func part(material: Material) -> int:
	if not shares(material): return 0
	var m := material as BaseMaterial3D
	m.grow_amount = 0.0
	m.grow = true
	return 1

static func surfaces(node: GeometryInstance3D) -> int:
	var n := part(node.material_override)
	var mesh: Mesh = null
	if node is MeshInstance3D: mesh = (node as MeshInstance3D).mesh
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null: mesh = (node as MultiMeshInstance3D).multimesh.mesh
	if mesh == null: return n
	for i: int in mesh.get_surface_count():
		n += part(mesh.surface_get_material(i))
		if node is MeshInstance3D: n += part((node as MeshInstance3D).get_surface_override_material(i))
	return n

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)
	_gather(get_tree().root)

func _gather(node: Node) -> void:
	_on_node_added(node)
	for child: Node in node.get_children(true): _gather(child)

func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D: _queue.append(weakref(node)); set_process(true)

## A frame later, because most builders set the material after adding the node.
func _process(_delta: float) -> void:
	var batch := _queue.slice(0, PER_FRAME)
	_queue = _queue.slice(PER_FRAME)
	for ref: WeakRef in batch:
		var node := ref.get_ref() as GeometryInstance3D
		if node != null: changed += surfaces(node)
	if _queue.is_empty(): set_process(false)
	if changed > 0 and not _told:
		_told = true
		print("[look] one depth shader per material on this card (", RenderingServer.get_video_adapter_name(), ")")
