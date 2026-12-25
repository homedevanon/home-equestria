extends Node3D
## The opening is the tutorial (dev 2026-10-01): each thing Anon can do around him is shown once,
## with a floating arrow at what to use and a short instruction. Steps end when he has really
## done it: walk to the stump, put an apple in his briefcase, open the briefcase, take an apple
## out and eat it, try the wardrobe; once Purple Smart is there, see how a pony feels about him.
## Desktop shows the instruction as a banner at the top of the screen; a headset shows a panel
## fixed to the tracked camera, with physics interpolation disabled on the display.
signal step_done(id: String)
signal receipts_changed
const FOOD_SPAWN := preload("res://world/food/food_spawn.gd")
const IDENTITY := preload("res://world/inventory/item_identity.gd")
const RECOVERY_SECONDS := 8.0
const PLAYER_FORM := preload("res://world/life/player_form.gd")
const APPLE := "apple"
const STEPS := ["walk", "stash", "briefcase", "eat", "clothes"]
const TITLES := {"walk": "Find your feet", "stash": "Pick something up", "briefcase": "Your briefcase",
	"eat": "Eat something", "clothes": "Change your clothes", "inspect": "How ponies feel about you",
	"talk": "Talk to her"}
const PROMPT := preload("res://world/ui/arrival_prompt.gd")
var game: Node
var pocket: Node3D
var step := ""
var twilight: Node3D
var _seen_open := false
var _seen_at := 0.0
var receipts: Dictionary = {}
var _recovery_wait := 0.0
var _case_seen := false
var _clothes_seen := false
var _elapsed := 0.0
var _arrow: Node3D
var _panel: Node3D
var _paper: SubViewport
var _next_hint := 0.0
var _layer: CanvasLayer
var _banner_title: Label
var _banner_text: Label
var _banner: PROMPT
var _banner_map: Node
var _banner_layout_queued := false

func setup(host: Node, the_pocket: Node3D, saved_receipts: Dictionary = {}) -> void:
	game = host; pocket = the_pocket
	receipts = saved_receipts.duplicate(true)
	game.inventory.food_consumed.connect(_food_consumed)
	game.inventory.inventory.changed.connect(_inventory_changed)
	game.inventory.case.changed.connect(_observe_controls)
	game.inventory.case.dismissed.connect(_observe_controls)
	game.inventory.customizer.dismissed.connect(_observe_controls)
	game.inventory.customizer.visibility_changed.connect(_observe_controls)
	_inventory_changed()
	_observe_controls()
	name = "ArrivalTutorial"
	_arrow = _make_arrow(); add_child(_arrow); _arrow.hide()
	if game.xr_active: _build_panel()
	else: _build_banner()

var _last_feet := Vector3.INF
var _walked := 0.0
func start(id: String) -> void:
	step = id; _seen_open = false; _seen_at = 0.0; _elapsed = 0.0; _last_feet = _feet(); _walked = 0.0
	if id in ["walk", "stash", "briefcase", "eat"]:
		add_to_group(&"apple_lesson")
	elif is_in_group(&"apple_lesson"):
		remove_from_group(&"apple_lesson")
	_next_hint = 0.25
	_refresh_text()
	print("[tutorial] ", id)

func stop() -> void:
	if is_in_group(&"apple_lesson"): remove_from_group(&"apple_lesson")
	step = ""
	_arrow.hide()
	if is_instance_valid(_panel): _panel.hide()
	if is_instance_valid(_layer): _layer.hide()

# ---------------------------------------------------------------- what to do
func _wheel() -> bool:
	return is_inside_tree() and get_tree().root.has_node("Mods/vr_action_wheel")

func _text(id: String) -> String:
	var xr: bool = game.xr_active
	if id == "eat" and _holding_apple():
		return "Bring the apple you're holding to your mouth." if xr else "Hold the left mouse button to eat the apple you're holding."
	if id == "eat" and not _has_carried_apple():
		return "Squeeze GRIP to take an apple from the stump, then lift it to your mouth." if xr else "Look at an apple on the stump and press E to take it."
	if xr:
		if _wheel():
			match id:
				"stash": return "Grip an apple. Click the left stick and choose Briefcase. Release the apple over the tray."
				"briefcase": return "Click the left stick. Tilt to Briefcase and let the stick centre. Choose Close lid when you're ready."
				"eat": return "Choose Briefcase on the wheel. Point at the apple and pull the trigger, then lift it to your mouth."
				"clothes": return "Choose Wardrobe on the wheel. Check what you’re wearing, then choose Done."
				"inspect": return "Choose Inspect on the wheel, point at Purple Smart and pull the trigger."
		match id:
			"walk": return "Walk to the apples with the left stick. Turn with the right."
			"stash": return "Grip an apple. Turn your left palm up and release it over the briefcase icon."
			"briefcase": return "Turn your left palm up. Touch the briefcase button, then point at Close lid and pull the trigger."
			"eat":
				if _apple_slot() >= 5: return "Open your briefcase with your left palm up. Select the apple, then lift it to your mouth."
				return "Turn your right palm up. Point at the apple and squeeze GRIP, then lift it to your mouth."
			"clothes": return "Turn your left palm up. Touch the shirt, check what you’re wearing, then choose Done."
			"inspect": return "Turn your left palm up. Touch the eye, point at Purple Smart and pull the trigger."
			"talk": return "Hold B or Y on a controller while you speak."
	match id:
		"walk": return "Walk to the apples. Use the mouse to look around."
		"stash": return "Look at an apple and press E to stow it."
		"briefcase": return "Open the case and find your apple.\nPress I again to close the lid."
		"eat":
			var slot := _apple_slot()
			if slot >= 0 and slot < 5: return "Take out your apple, then hold the left mouse button to eat."
			return "Open the case and click an apple to equip it."
		"clothes": return "Check what you’re wearing, then choose Done. Use a wardrobe to save outfits."
		"inspect": return "Click Purple Smart to see how she feels. Press J again to close."
		"talk": return "Hold %s to speak or press %s to type a reply." % [_binding("voice_talk", "T"), _binding("chat_open", "Enter")]
	return ""

func _binding(action: String, fallback: String) -> String:
	var settings := get_node_or_null("/root/Settings") if is_inside_tree() else null
	return settings.key_label(action, fallback) if is_instance_valid(settings) and settings.has_method("key_label") else fallback

func _key() -> String:
	if game.xr_active:
		if step == "walk" or (step in ["briefcase","clothes","inspect"] and _wheel()): return "L stick"
		if step == "talk": return "B / Y"
		if step == "stash": return "Grip"
		return ""
	match step:
		"walk": return "WASD"
		"stash": return "E"
		"briefcase": return "I"
		"eat":
			if _holding_apple(): return "LMB"
			if not _has_carried_apple(): return "E"
			var slot := _apple_slot()
			return str(slot + 1) if slot >= 0 and slot < 5 else "I"
		"clothes": return "U"
		"inspect": return "J"
		"talk": return _binding("voice_talk", "T")
	return ""

func _refresh_text() -> void:
	var title: String = TITLES.get(step, "")
	if step == "walk" and is_inside_tree() and PLAYER_FORM.is_pony(PLAYER_FORM.active(get_tree())): title = "Find your hooves"
	var changed := _banner.display(title, _text(step), _key())
	if is_instance_valid(_panel):
		_panel.visible = not step.is_empty()
		if changed: _paper.render_target_update_mode = SubViewport.UPDATE_ONCE
	else:
		_layer.visible = not step.is_empty()
		if changed: _queue_banner_layout()

# ---------------------------------------------------------------- has he done it?
func _physics_process(delta: float) -> void:
	if not is_instance_valid(game) or not is_instance_valid(game.inventory): return
	_observe_controls()
	_recovery_wait = maxf(0.0, _recovery_wait - delta)
	if step.is_empty(): return
	_elapsed += delta
	var inventory: Node = game.inventory
	var done := false
	match step:
		"walk":
			# He has to actually walk: a pony's eye can start within reach of the stump. Jumps
			# (a teleport, a reload) do not count as walking.
			var feet := _feet()
			var moved := _flat(feet, _last_feet) if _last_feet != Vector3.INF else 0.0
			if moved < 0.5: _walked += moved
			_last_feet = feet
			done = is_instance_valid(pocket) and _flat(feet, pocket.stump_top) < 1.7 and _walked > 0.6
		"stash":
			done = bool(receipts.get("stash", false))
		"briefcase":
			done = bool(receipts.get("briefcase", false))
		"eat":
			done = bool(receipts.get("eat", false))
			if _elapsed >= _next_hint:
				_next_hint = _elapsed + 0.25
				_refresh_text()
		"clothes":
			done = bool(receipts.get("clothes", false))
		"inspect":
			var inspector: Node = inventory.get("inspector")
			if inspector != null and inspector.get("selected") == twilight and twilight != null:
				if not _seen_open: _seen_at = _elapsed
				_seen_open = true
			done = _seen_open and inspector != null and (not bool(inspector.get("active")) or _elapsed - _seen_at > 12.0)
	if not done and step in ["stash", "eat"]: _recover_apple()
	if done:
		var finished := step
		stop()
		_tick_sound()
		step_done.emit(finished)

func _tick_sound() -> void:
	preload("res://world/audio/interaction_sounds.gd").play_at(self, "select", _feet())

## Receipts are monotonic and recorded even before their instruction appears.
func _record(key: String) -> void:
	if bool(receipts.get(key, false)): return
	receipts[key] = true
	receipts_changed.emit()

func _food_consumed(id: String) -> void:
	if IDENTITY.canonical(id) == APPLE: _record("eat")

func _inventory_changed() -> void:
	if _apple_slot() >= 0: _record("stash")

func _observe_controls() -> void:
	if not is_instance_valid(game) or not is_instance_valid(game.inventory): return
	if game.inventory.case.visible and game.inventory.case.opened: _case_seen = true
	elif not game.inventory.case.visible and _case_seen: _record("briefcase")
	if game.inventory.customizer.opened: _clothes_seen = true
	elif _clothes_seen: _record("clothes")

## Only usable apples count. A saved dropped loan may be underneath the world or outside
## the pocket; it must not suppress the one replacement on the physical stump.
func _holding_apple() -> bool:
	for item: Node in game.inventory.held.values():
		if is_instance_valid(item) and IDENTITY.canonical(str(item.get_meta("item_id", ""))) == APPLE: return true
	return false

func _has_carried_apple() -> bool:
	return _apple_slot() >= 0 or _holding_apple()

func _apple_available() -> bool:
	if _has_carried_apple(): return true
	var candidates: Array[Node] = get_tree().get_nodes_in_group("world_food")
	for item: Node in game.inventory.loose.values():
		if is_instance_valid(item) and not candidates.has(item): candidates.append(item)
	for item: Node in candidates:
		if not item is Node3D or item.is_queued_for_deletion(): continue
		if IDENTITY.canonical(str(item.get_meta("item_id", ""))) != APPLE: continue
		if item.has_meta("food_for_sale") and bool(item.get_meta("food_for_sale")): continue
		var at: Vector3 = item.global_position
		if not at.is_finite() or _flat(at, pocket.stump_top) > 4.2: continue
		var floor_y: float = pocket.stump_top.y - 0.5
		if is_instance_valid(WorldTerrain.instance):
			var terrain_y: float = WorldTerrain.instance.height_at(at)
			if is_finite(terrain_y): floor_y = terrain_y
		if at.y >= floor_y - 0.08 and at.y <= pocket.stump_top.y + 1.5: return true
	return false

func _recover_apple() -> void:
	if not step in ["stash", "eat"] or bool(receipts.get(step, false)): return
	if _recovery_wait > 0.0 or not is_instance_valid(pocket) or not pocket.stump_top.is_finite(): return
	_recovery_wait = RECOVERY_SECONDS
	if _apple_available(): return
	var apple: RigidBody3D = FOOD_SPAWN.spawn(game, APPLE, Transform3D(Basis.IDENTITY, pocket.stump_top), false)
	if apple != null: apple.add_to_group("arrival_apples")

func _apple_slot() -> int:
	var store: RefCounted = game.inventory.inventory
	for i in store.slots.size():
		if IDENTITY.canonical(str(store.slots[i].get("id", ""))) == APPLE and int(store.slots[i].get("count", 0)) > 0: return i
	return -1

func _feet() -> Vector3:
	var camera: Camera3D = game._find_camera(game.player) if is_instance_valid(game) and is_instance_valid(game.player) else null
	return camera.global_position if camera != null and camera.is_inside_tree() else Vector3.ZERO

static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

# ---------------------------------------------------------------- arrow and instructions
func _process(delta: float) -> void:
	if step.is_empty() or not is_instance_valid(game): return
	var camera: Camera3D = game._find_camera(game.player)
	if camera == null: return
	var target := _arrow_target()
	_arrow.visible = target.is_finite()
	if _arrow.visible:
		var bob := sin(Time.get_ticks_msec() * 0.003) * 0.025
		var small := not ["walk", "stash", "inspect", "talk"].has(step)
		_arrow.scale = Vector3.ONE * (0.35 if small else 0.64)
		var height := -0.2 if step in ["walk", "stash", "eat"] and is_instance_valid(pocket) and target.distance_to(pocket.stump_top) < 0.65 else 0.0
		_arrow.global_position = target + Vector3.UP * height + Vector3.UP * (bob * (0.35 if small else 1.0))
		_arrow.rotation.y += delta * 1.6

## World tasks retain world arrows; head HUD controls are already named in the view.
func _arrow_target() -> Vector3:
	if step == "eat" and _holding_apple(): return Vector3.INF
	if step == "eat" and not _has_carried_apple():
		return pocket.stump_top + Vector3.UP * 0.55 if is_instance_valid(pocket) else Vector3.INF
	match step:
		"walk", "stash":
			return pocket.stump_top + Vector3.UP * 0.55 if is_instance_valid(pocket) else Vector3.INF
		"inspect", "talk":
			return twilight.global_position + Vector3.UP * 2.0 if is_instance_valid(twilight) else Vector3.INF
	if not game.xr_active or _wheel(): return Vector3.INF
	if step == "eat" and _apple_slot() < 5:
		var hotbar: Node3D = game.inventory.get("hotbar")
		if is_instance_valid(hotbar) and hotbar.is_visible_in_tree() and hotbar.global_position.is_finite():
			return hotbar.global_position + Vector3.UP * 0.18
		if not game.inventory.has_method("hand_sample"): return Vector3.INF
		var sample: Dictionary = game.inventory.hand_sample("right")
		if not bool(sample.get("active", false)) or not sample.get("pose") is Transform3D: return Vector3.INF
		var pose: Transform3D = sample.pose
		return pose.origin + Vector3.UP * 0.18 if pose.is_finite() else Vector3.INF
	if game.inventory.has_method("_head_hud") and game.inventory._head_hud(): return Vector3.INF
	var avatar: Node = game.inventory.get("avatar")
	if avatar == null or not avatar.has_method("interaction_forearm"): return Vector3.INF
	var arm: Dictionary = avatar.interaction_forearm("left")
	if not arm.has("forearm"): return Vector3.INF
	var frame: Transform3D = arm.forearm
	return frame.origin + Vector3.UP * 0.16

func _make_arrow() -> Node3D:
	var root := Node3D.new(); root.name = "TutorialArrow"
	var gold := StandardMaterial3D.new(); gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold.albedo_color = Color("ffe08a"); gold.no_depth_test = true; gold.render_priority = 40
	var tip := MeshInstance3D.new(); var cone := CylinderMesh.new()
	cone.top_radius = 0.11; cone.bottom_radius = 0.0; cone.height = 0.16; cone.radial_segments = 4
	cone.material = gold; tip.mesh = cone; tip.position.y = 0.08; root.add_child(tip)
	var shaft := MeshInstance3D.new(); var stem := CylinderMesh.new()
	stem.top_radius = 0.035; stem.bottom_radius = 0.035; stem.height = 0.18; stem.radial_segments = 4
	stem.material = gold; shaft.mesh = stem; shaft.position.y = 0.25; root.add_child(shaft)
	for part: MeshInstance3D in [tip, shaft]: part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root

func _build_panel() -> void:
	var sprite := Sprite3D.new()
	_panel = sprite
	sprite.name = "TutorialPanel"
	sprite.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var camera: Camera3D = game._find_camera(game.player)
	if camera == null: add_child(sprite)
	else: camera.add_child(sprite)
	sprite.position = Vector3(0, 0.28, -1.2)
	sprite.no_depth_test = true
	sprite.render_priority = 41
	sprite.double_sided = false
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sprite.pixel_size = 0.0008
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_paper = SubViewport.new()
	_paper.disable_3d = true
	_paper.transparent_bg = true
	_paper.size_2d_override = Vector2i(680, 184)
	_paper.size_2d_override_stretch = true
	_paper.size = Vector2i(1020, 276)
	_paper.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_paper)
	var centre := CenterContainer.new()
	centre.size = _paper.size_2d_override
	_paper.add_child(centre)
	_prompt(centre)
	_banner.custom_minimum_size.x = 680
	sprite.texture = _paper.get_texture()
	if camera != null: preload("res://world/ui/head_locked_hud.gd").attach(camera,sprite)

func _prompt(parent: Node) -> void:
	_banner = PROMPT.new()
	_banner_title = _banner.title
	_banner_text = _banner.copy
	parent.add_child(_banner)

func _build_banner() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 6
	add_child(_layer)
	_prompt(_layer)
	var box := _banner

	get_viewport().size_changed.connect(_queue_banner_layout)
	box.minimum_size_changed.connect(_queue_banner_layout)
	box.resized.connect(_queue_banner_layout)
	# Capture the already-created desktop map once. Signals handle resize, toggles and
	# showing/hiding it; no world scans or layout polling in the tutorial frame loop.
	_banner_map = game.get("world_map")
	if is_instance_valid(_banner_map):
		if _banner_map.has_signal("expanded_changed"): _banner_map.expanded_changed.connect(_banner_map_expanded)
		if _banner_map.has_signal("visibility_changed"): _banner_map.visibility_changed.connect(_queue_banner_layout)
		var map_panel: Control = _banner_map.get("panel")
		if is_instance_valid(map_panel):
			map_panel.item_rect_changed.connect(_queue_banner_layout)
			map_panel.visibility_changed.connect(_queue_banner_layout)
	_queue_banner_layout()
	_layer.hide()

func _banner_map_expanded(_open: bool) -> void:
	_queue_banner_layout()

func _queue_banner_layout() -> void:
	if _banner_layout_queued or not is_instance_valid(_banner): return
	_banner_layout_queued = true
	_layout_banner.call_deferred()

func _layout_banner() -> void:
	_banner_layout_queued = false
	# M-ARR-02: a deferred layout can run after the tutorial left the tree (quit or teleport):
	# there is no viewport then.
	if not is_instance_valid(_banner) or not is_inside_tree(): return
	var viewport := get_viewport()
	if viewport == null: return
	var screen := viewport.get_visible_rect().size
	var right := screen.x - 12.0
	var top := 26.0
	var map_bottom := 0.0
	if is_instance_valid(_banner_map) and _banner_map.get("visible") == true and _banner_map.get("expanded") != true:
		var map_panel: Control = _banner_map.get("panel")
		if is_instance_valid(map_panel) and map_panel.is_visible_in_tree():
			right = map_panel.get_global_rect().position.x - 8.0
			map_bottom = map_panel.get_global_rect().end.y
	var left := 428.0
	# On narrow screens use the strip just below the FPS readout,
	# still beside the minimap so the middle of the scene stays clear.
	if right - left < 414.0:
		left = 12.0
		top = 114.0
	if right - left < 290.0:
		right = screen.x - 12.0
		top = maxf(top, map_bottom + 8.0)
	var width := minf(540.0, maxf(1.0, right - left))
	_banner.size = Vector2(width, 0.0)
	_banner.position = Vector2(roundf(clampf((screen.x - width) * 0.5, left, right - width)), top)

func _exit_tree() -> void:
	if is_instance_valid(_panel) and _panel.get_parent() != self: _panel.queue_free()
