extends Node3D
## The physical open book (dev 2026-09-26): two hinged halves (board + page block), each page
## printed with a typeset page texture (book_typesetter.gd), and a leaf that swings over the
## spine when you turn a page. Built in the book's own frame: the spine runs along Z at x = 0,
## the pages face +Y, the head of the page is at -Z, the left half lies toward -X.
## `open_amount` goes 0 (shut, the left half lying face down on the right) to 1 (open flat
## with a slight V).

signal flipped
const W := 0.276        # one page's width (m); the closed book is book_item.gd SIZE
const H := 0.32        # page height
const BINDING := preload("res://world/books/binding.res")

const OPEN_V := 0.07    # each half tilts up this much (radians) when fully open

var open_amount := 0.0:
	set(value):
		open_amount = clampf(value, 0.0, 1.0)
		_pose()
var left_half: Node3D
var right_half: Node3D
var leaf: Node3D
var _left_page: MeshInstance3D
var _right_page: MeshInstance3D
var _leaf_front: MeshInstance3D
var _leaf_back: MeshInstance3D
var _flipping := false
var _flip: Tween
func build(board: Material) -> void:

	left_half = _half(-1.0, board)
	right_half = _half(1.0, board)
	_left_page = left_half.get_node("Page")
	_right_page = right_half.get_node("Page")
	leaf = Node3D.new()
	leaf.name = "Leaf"
	add_child(leaf)
	_leaf_front = _page_quad("Front", 1.0, false, true)
	_leaf_back = _page_quad("Back", 1.0, true, true)
	leaf.add_child(_leaf_front)
	leaf.add_child(_leaf_back)
	leaf.visible = false
	var spine := MeshInstance3D.new()
	spine.name = "Spine"
	spine.mesh = BINDING.get_item_mesh(6)
	spine.material_override = board
	add_child(spine)
	_pose()

func _half(side: float, board: Material) -> Node3D:
	var half := Node3D.new()
	half.name = "Left" if side < 0 else "Right"
	add_child(half)
	var cover := MeshInstance3D.new()
	cover.mesh = BINDING.get_item_mesh(1 if side < 0 else 2)
	cover.material_override = board
	half.add_child(cover)
	half.add_child(_page_quad("Page", side, false, true))
	return half

func _page_quad(node_name: String, side: float, back: bool, bound := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var index := (5 if back else 3 if side < 0 else 4) if bound else (8 if back else 7)
	mi.mesh = BINDING.get_item_mesh(index)

	var m := ShaderMaterial.new()
	m.shader = preload("res://world/books/printed_page.gdshader")
	mi.material_override = m

	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func set_pages(left: Texture2D, right: Texture2D) -> void:
	_set_texture(_left_page, left)
	_set_texture(_right_page, right)

func _set_texture(mi: MeshInstance3D, texture: Texture2D) -> void:
	var m := mi.material_override as ShaderMaterial
	m.set_shader_parameter("impression",texture)
	m.set_shader_parameter("blank",texture==null)
	m.set_shader_parameter("reverse_ink",texture!=null and texture.get_meta("reverse_ink",false))
	m.set_shader_parameter("title_leaf",texture!=null and texture.get_meta("title_leaf",false))

func _pose() -> void:
	if left_half == null: return
	# Shut: the left half lies face down on the right one (rotated a half turn about the spine).
	var t := smoothstep(0.0, 1.0, open_amount)
	position.x = -(W + .004) * .5 * (1.0 - t)
	left_half.rotation = Vector3(0, 0, lerpf(-PI + 0.02, -OPEN_V, t))
	right_half.rotation = Vector3(0, 0, lerpf(0.0, OPEN_V, t))

func flipping() -> bool: return _flipping

func cancel_flip() -> void:
	if _flip != null: _flip.kill()
	_flipping = false
	leaf.visible = false

## Turns one leaf. dir > 0: the right page lifts and lands on the left (next spread); its front
## shows `from_page` (the right page being turned), its back `to_page` (the new left page).
## dir < 0 the other way. Call set_pages for the uncovered page before, and the landed one after.
func flip(dir: int, from_page: Texture2D, to_page: Texture2D, seconds := 0.42) -> void:
	if _flipping: return
	_flipping = true
	_set_texture(_leaf_front if dir > 0 else _leaf_back, from_page)
	_set_texture(_leaf_back if dir > 0 else _leaf_front, to_page)
	leaf.position = Vector3(0, .001, 0)
	leaf.visible = true
	var start := OPEN_V if dir > 0 else PI - OPEN_V
	var finish := PI - OPEN_V if dir > 0 else OPEN_V
	leaf.rotation = Vector3(0, 0, start)
	_flip = create_tween()
	_flip.tween_method(func(a: float):
		leaf.rotation = Vector3(0, 0, a)
		leaf.position = Vector3(0, 0.001 + .004 * sin(a), 0), start, finish, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_flip.tween_callback(func():
		leaf.visible = false
		_flipping = false
		flipped.emit())
