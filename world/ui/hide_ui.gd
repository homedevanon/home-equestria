extends Node
## F10 hides the whole interface and shows it again: small map, hotbar, hints, outlines, crosshair,
## captions, FPS counter, notices and whatever bundled modules draw over the picture.
##
## Nothing is switched off. Each CanvasLayer's canvas is moved far off the picture in the
## RenderingServer, so a node's own `visible`, position and scripts stay as they are, and a widget
## that turns itself on (or is made) while hidden is off the picture too. Showing again puts the
## layer's own transform back.
##
## What stays on the picture:
## - layers from MENU_LAYER up: pause, settings, saves, chest, wardrobe, creator, Figment studio,
##   and the covers (loading, sleep, blindfold);
## - the scripts in MENUS, which only draw what the player opened, and the map while it is large;
## - any other layer with something to click while the mouse is free (module and mod windows);
## - the picture of the telescope, the camera and the blindfold, without its words.
## Words pinned to the camera and a headset's head-locked HUD go; wrist, hands and world menus stay.
## Kept while a save loads (the world is made anew), not in the settings; the way to the title
## (pause_menu.gd, game.gd) forgets it, so the title and the next world start with everything shown.

const TYPING := preload("res://autoload/typing_guard.gd")
const OUTLINE := preload("res://world/ui/interact_outline.gd")
const HEAD_HUD_META := &"head_locked_hud_helper"
const GROUP := &"hide_ui"
## Everything from here up is a menu or a cover (Figment studio 112 ... population window 160).
const MENU_LAYER := 112
const MENUS := ["chat_box.gd", "desktop_wheel.gd", "case_camera.gd", "counter.gd", "angler_log.gd", "angler_log_base.gd"]
## Pictures the player looks through: the picture stays, the words on it go.
const VIEWS := ["telescope_view.gd", "photo_camera.gd"]
const BLINDFOLD := &"PinTheTailBlindfold"
## HUD with buttons on it: hidden also while the mouse is free.
const HUDS := ["retry_notice.gd", "board_view.gd"]
const MAP := "world_map_hud.gd"
const AWAY := Transform2D(0.0, Vector2(-100000.0, -100000.0))
## The outline's shader while hidden: every corner in one point, so nothing is drawn. It keeps the
## same per-object value, which the renderer forgets when a shader does not have it.
const NO_OUTLINE := "shader_type spatial;
render_mode unshaded, shadows_disabled, fog_disabled;
instance uniform float outline_amount : hint_range(0.0, 1.0) = 1.0;
void vertex() { POSITION = vec4(2.0, 2.0, 2.0, 1.0); }
void fragment() { ALPHA = outline_amount * 0.0; }
"
static var _no_outline: Shader
## What F10 last chose, for the world that a loaded save makes.
static var _chosen := false

var game: Node
var hidden := false
var _camera: Camera3D
var _layers: Dictionary = {}   # instance id -> kind (_kind())
var _away: Dictionary = {}     # instance id -> true: off the picture now
var _quiet: Dictionary = {}    # instance id -> true: words and 3D hints not drawn now


## True while the player has the interface hidden.
static func active(tree: SceneTree) -> bool:
	var node: Node = tree.get_first_node_in_group(GROUP) if tree != null else null
	return node != null and node.get("hidden") == true


## Back to the title: the next world starts with its interface.
static func forget() -> void:
	_chosen = false


func setup(host: Node) -> void:
	game = host
	if game.get("title_active") == true: forget()
	set_hidden(_chosen)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 200000   # after every widget has moved its own layer
	add_to_group(GROUP)
	set_process(false)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.physical_keycode != KEY_F10: return
	if key.shift_pressed or key.ctrl_pressed or key.alt_pressed or key.meta_pressed or TYPING.active(): return
	if not hidden and is_instance_valid(game) and game.get("title_active") == true: return
	_chosen = not hidden
	set_hidden(_chosen)
	get_viewport().set_input_as_handled()


func set_hidden(on: bool) -> void:
	if hidden == on or not is_inside_tree(): return
	hidden = on
	set_process(on)
	var tree := get_tree()
	if on:
		for node: Node in tree.root.find_children("*", "CanvasLayer", true, false): _adopt(node)
		tree.node_added.connect(_on_node_added)
		RenderingServer.frame_pre_draw.connect(_apply)
		_outline(false)
		_apply()
	else:
		tree.node_added.disconnect(_on_node_added)
		RenderingServer.frame_pre_draw.disconnect(_apply)
		_outline(true)
		_show_all()


func _process(_delta: float) -> void:
	_apply()


func _on_node_added(node: Node) -> void:
	if node is CanvasLayer: _adopt(node)


func _adopt(node: Node) -> void:
	_layers[node.get_instance_id()] = _kind(node)


## The first script name in the lists above: the layer's own, or that of the node that made it,
## with the scripts they extend (modules extend the game's).
static func _kind(layer: Node) -> String:
	if layer.name == BLINDFOLD: return "view"
	for node: Node in [layer, layer.get_parent()]:
		var script: Script = node.get_script() as Script if node != null else null
		while script != null:
			var file := script.resource_path.get_file()
			if file in VIEWS: return "view"
			if file in MENUS: return "menu"
			if file in HUDS: return "hud"
			if file == MAP: return "map"
			script = script.get_base_script()
	return "other"


## Whether this layer stays on the picture while the interface is hidden.
func keeps(layer: CanvasLayer, kind: String) -> bool:
	match kind:
		"view", "menu": return true
		"map": return layer.get("expanded") == true
		"hud": return false
	if layer.layer >= MENU_LAYER: return true
	return layer.visible and _mouse_free() and _clickable(layer)


func _mouse_free() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE


static func _clickable(layer: CanvasLayer) -> bool:
	for type: String in ["BaseButton", "LineEdit", "TextEdit", "Range", "ItemList", "Tree"]:
		for node: Node in layer.find_children("*", type, true, false):
			var control := node as Control
			if control.is_visible_in_tree() and control.mouse_filter != Control.MOUSE_FILTER_IGNORE and not control is ProgressBar: return true
	return false


## Whether this layer is off the picture now (checks).
func is_away(layer: CanvasLayer) -> bool:
	return _away.has(layer.get_instance_id())


## Every frame while hidden, and again right before the draw: a layer that moved, came back into
## the tree or changed its viewport has set its own place again.
func _apply() -> void:
	if not hidden or not is_inside_tree(): return
	var root := get_tree().root
	for id: int in _layers.keys():
		var layer := instance_from_id(id) as CanvasLayer
		if layer == null:
			_layers.erase(id); _away.erase(id); continue
		# Layers inside a page or a panel belong to that page.
		if not layer.is_inside_tree() or layer.get_viewport() != root: continue
		var kind: String = _layers[id]
		if keeps(layer, kind):
			if _away.erase(id): _place(layer, layer.transform)
			if kind == "view": _words(layer)
		else:
			_away[id] = true
			_place(layer, AWAY)
	# Controls straight in the window, without a layer (a mod's note).
	RenderingServer.viewport_set_canvas_transform(root.get_viewport_rid(), root.find_world_2d().canvas, root.canvas_transform if _mouse_free() else AWAY)
	_in_view(false)


func _place(layer: CanvasLayer, at: Transform2D) -> void:
	var viewport: Viewport = layer.custom_viewport as Viewport if is_instance_valid(layer.custom_viewport) else layer.get_viewport()
	RenderingServer.viewport_set_canvas_transform(viewport.get_viewport_rid(), layer.get_canvas(), at)


## The words over a telescope, camera or blindfold picture.
func _words(layer: CanvasLayer) -> void:
	for child: Node in layer.get_children():
		if not (child is Label or child is Container): continue
		_quiet[child.get_instance_id()] = true
		RenderingServer.canvas_item_set_visible((child as CanvasItem).get_canvas_item(), false)


func _show_all() -> void:
	var root := get_tree().root
	for id: int in _away.keys():
		var layer := instance_from_id(id) as CanvasLayer
		if layer != null and layer.is_inside_tree(): _place(layer, layer.transform)
	RenderingServer.viewport_set_canvas_transform(root.get_viewport_rid(), root.find_world_2d().canvas, root.canvas_transform)
	for id: int in _quiet.keys():
		var node := instance_from_id(id) as Node
		if node is CanvasItem: RenderingServer.canvas_item_set_visible((node as CanvasItem).get_canvas_item(), (node as CanvasItem).visible)
		elif node is VisualInstance3D: RenderingServer.instance_set_visible((node as VisualInstance3D).get_instance(), (node as VisualInstance3D).is_visible_in_tree())
	_in_view(true)
	_layers.clear(); _away.clear(); _quiet.clear()


## The headset's head-locked HUD, words a module pins in front of the eyes (Label3D on the camera),
## and the hints that stand in the world as 3D nodes.
func _in_view(shown: bool) -> void:
	if not is_instance_valid(game): return
	if not is_instance_valid(_camera) and game.has_method("_find_camera") and is_instance_valid(game.get("player")):
		_camera = game.call("_find_camera", game.get("player")) as Camera3D
	# The wake picker and the loading words are pinned the same way.
	var covered: bool = game.get("player_sleeping") == true or game.has_node("LoadingCover")
	if is_instance_valid(_camera) and _camera.has_meta(HEAD_HUD_META):
		var held := _camera.get_meta(HEAD_HUD_META) as WeakRef
		var helper: Node = held.get_ref() as Node if held != null else null
		var plane: Variant = helper.get("overlay") if helper != null else null
		if is_instance_valid(plane): (plane as VisualInstance3D).layers = 1 if shown or covered else 0
	if shown: return
	if is_instance_valid(_camera) and not covered:
		for child: Node in _camera.get_children():
			if child is Label3D: _quieten(child as VisualInstance3D)
	var story: Node = get_tree().get_first_node_in_group("arrival_story")
	for hint: Node in [game.get_node_or_null("InteractionHints/Prompt"), story.get_node_or_null("ArrivalTutorial/TutorialArrow") if story != null else null]:
		if hint == null: continue
		for node: Node in hint.find_children("*", "VisualInstance3D", true, false): _quieten(node as VisualInstance3D)


func _quieten(node: VisualInstance3D) -> void:
	_quiet[node.get_instance_id()] = true
	RenderingServer.instance_set_visible(node.get_instance(), false)


func _outline(shown: bool) -> void:
	if _no_outline == null:
		_no_outline = Shader.new(); _no_outline.code = NO_OUTLINE
	OUTLINE.material().shader = OUTLINE.SHADER if shown else _no_outline


## Leaving the world: layers that outlive it are shown again.
func _exit_tree() -> void:
	if hidden: set_hidden(false)
