extends Node
## The small message after a pony's HoofScript could not run, or its plan failed in the world: a few
## plain words, "Try again" and "Show why", and "Try 2 of 5" with "Stop" while the game asks the AI
## again (dev 2026-12-24). What is tried, and when, is world/companions/program_retry.gd. This only
## shows its state and hands the presses on.
## - Desktop: in the middle at the bottom, above the hotbar and the chat field. Pony speech moves up
##   for it (speech_caption.gd CLEARANCE). It takes neither the mouse nor the focus: its keys are
##   ai_retry and ai_why (Settings > Controls). With a free mouse the buttons can be clicked as well.
## - Headset: the same card hangs low in front of the player and comes along when they turn. Either
##   empty hand points at it and the trigger presses. "Show why" hangs the inspector up as a page.
## It goes away by itself, but never during a try.
const STYLE := preload("res://world/ui/menu_style.gd")
const CARD := preload("res://world/ui/menu_card.gd")
const KEY := preload("res://world/ui/action_key.gd")
const PANEL := preload("res://world/ui/spatial_menu_panel.gd")
const POINTER := preload("res://world/ui/controller_pointer.gd")
const INSPECTOR := preload("res://world/ui/hoofscript_inspector.gd")
const NAMES := preload("res://world/names/names.gd")
const SETTING := "ai/hoofscript_retry"
const RETRY := "ai_retry"
const WHY := "ai_why"
const CLEARANCE := "caption_clearance"
## Layout pixels: the card, its rim's glow, the words' distance from the rim.
const WIDTH := 500.0
const GLOW := 8.0
const PAD := Vector2(20, 14)
## The prompts and the chat field end 190 pixels above the window's edge.
const ABOVE := 196.0
const GAP := 12.0
## Seconds each kind of message stays when nobody does anything.
const STAYS := {"failed": 18.0, "world": 18.0, "stopped": 9.0}
## Try again and Stop share a key. A double press must not stop what it just began (milliseconds).
const SETTLE := 600
## Headset: metres in front of the eyes and below them, the card's size, and the turn it waits for.
const AHEAD := 0.8
const BELOW := 0.52
const SMALL := 0.62
const TURN := 0.55
const READER := Vector2i(900, 760)

var retry: RefCounted
var history: RefCounted
var talk: Node
var inventory: Node
var inspector: CanvasLayer
var flat := true
## What is shown: the parts a test or a playtest may press.
var card: Control
var who: Label
var count: Label
var words: Label
var again: Button
var why: Button
var shut: Button
var _keys: Array[Control] = []
var _margin: MarginContainer
var _layer: CanvasLayer
var _phase := ""
var _serial := 0
var _try := -1
var _since := 0
var _left := 0.0
var _open := false
# Headset only.
var _panel: Node3D
var _reader: Node3D
var _pointer: Node3D
var _yaw := 0.0
var _turning := false
var _redraws := 0
var _down := {"left": true, "right": true}
var _owns := {"left": false, "right": false}
var _pressing: Node3D


## One light keycap in front of a button.
class Cap extends Control:
	const HEIGHT := 26
	var action := ""
	func _init(which: String) -> void:
		action = which
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
	func _get_minimum_size() -> Vector2:
		var wide := ceilf(STYLE.BOLD.get_string_size(Settings.key_label(action), HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(HEIGHT * 0.56)).x) + HEIGHT * 0.47
		return Vector2(maxf(HEIGHT + 1.0, wide), HEIGHT)
	func _draw() -> void:
		KEY.draw(self, Settings.key_label(action), Vector2.ZERO, HEIGHT)


## The message for this conversation under `host`, or null when it cannot retry. On the desktop the
## chat box makes it and lends its inspector. In a headset the player rig makes it.
static func mount(host: Node, conversation: Node, items: Node, reader: CanvasLayer = null) -> Node:
	if not is_instance_valid(conversation) or not "program_retry" in conversation or conversation.program_retry == null: return null
	var made: Node = (load("res://world/ui/retry_notice.gd") as GDScript).new()
	made.name = "RetryNotice"
	made.retry = conversation.program_retry
	made.history = conversation.get("program_debug")
	made.talk = conversation
	made.inventory = items
	made.inspector = reader
	made.flat = not is_instance_valid(items) or bool(items.get("_desktop"))
	host.add_child(made)
	return made


func _ready() -> void:
	# After the candle and lamp hands, before the briefcase reads the triggers.
	process_physics_priority = -42
	_build()
	if flat:
		_layer = CanvasLayer.new()
		_layer.layer = 19 # Under the chat field, the round menu and every page.
		add_child(_layer)
		_layer.add_child(card)
		card.add_to_group(CLEARANCE)
	else: _hang()
	_rest()
	retry.changed.connect(_on_changed)
	Settings.changed.connect(_on_setting)
	_on_changed()


func _exit_tree() -> void:
	_let_go()


func _build() -> void:
	card = Control.new()
	card.name = "RetryCard"
	card.theme = STYLE.theme()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := CARD.new()
	back.radius = 20.0; back.inset = GLOW; back.glow = 0.28; back.stars = false
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.add_child(back)
	_margin = MarginContainer.new()
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "right"]: _margin.add_theme_constant_override("margin_" + side, int(PAD.x + GLOW))
	for side: String in ["top", "bottom"]: _margin.add_theme_constant_override("margin_" + side, int(PAD.y + GLOW))
	_margin.custom_minimum_size.x = WIDTH
	card.add_child(_margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 7)
	_margin.add_child(column)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(top)
	who = STYLE.label("", "Subheading", 18)
	who.add_theme_color_override("font_color", STYLE.PINK)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top.add_child(who)
	count = STYLE.label("", "Subheading", 18)
	count.add_theme_color_override("font_color", STYLE.BUTTER)
	top.add_child(count)
	words = STYLE.label("", "", 19)
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.max_lines_visible = 3 # No ellipsis: a wrapped label that trims asks for no height.
	words.size.x = WIDTH - 2.0 * (PAD.x + GLOW)
	column.add_child(words)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	column.add_child(row)
	again = _button(row, RETRY, press_again)
	why = _button(row, WHY, press_why)
	why.text = "Show why"
	shut = _button(row, "", retry.dismiss)
	shut.text = "Close"
	shut.theme_type_variation = "Ghost"
	shut.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
	_margin.minimum_size_changed.connect(_fit)


func _button(row: Control, action: String, does: Callable) -> Button:
	if flat and not action.is_empty():
		var cap := Cap.new(action)
		row.add_child(cap)
		_keys.append(cap)
	var made := Button.new()
	made.focus_mode = Control.FOCUS_NONE
	made.add_theme_font_size_override("font_size", 17)
	made.custom_minimum_size = Vector2(108, 34)
	made.pressed.connect(does)
	row.add_child(made)
	return made


func _on_setting(key: String) -> void:
	if key == SETTING: _on_changed()
	elif key.begins_with("bind:"):
		for cap: Control in _keys:
			cap.update_minimum_size()
			cap.queue_redraw()


func _on_changed() -> void:
	var now: Dictionary = retry.state
	if now.is_empty() or str(Settings.get_value(SETTING)) == "off":
		_open = false
		_rest()
		return
	var phase := str(now.get("phase", "failed"))
	var serial := int(now.get("serial", 0))
	var number := int(now.get("try", 0))
	if not _open or phase != _phase or serial != _serial or number != _try:
		_since = Time.get_ticks_msec()
		_left = float(STAYS.get(phase, INF))
	if not _open: _turning = false; _yaw = INF
	_phase = phase; _serial = serial; _try = number
	var trying := phase == "trying"
	who.text = _name(str(now.get("id", "")))
	# "See Ctrl+Home" is what the button beside it does.
	words.text = str(now.get("notice", "")).replace(" See Ctrl+Home.", "").strip_edges()
	var most := int(now.get("most", 0))
	count.text = "" if not trying else "Try %d of %d" % [number, most] if most > 0 else "Try %d" % number if number > 1 else "Trying again"
	again.text = "Stop" if trying else "Try again"
	again.visible = trying or bool(now.get("can_retry", false))
	why.visible = serial > 0 and history != null
	if flat:
		_keys[0].visible = again.visible
		_keys[1].visible = why.visible
	_open = true
	_fit()
	_rest()


## The name over her speech. Most residents are not in the table of names, only in their own profile.
func _name(id: String) -> String:
	var known: Variant = talk.get("characters") if is_instance_valid(talk) else null
	var entry: Variant = known.get(id) if known is Dictionary else null
	var profile: Variant = entry.get("profile") if entry is Dictionary else null
	return NAMES.display_name(id, str(profile.get("name", id.capitalize())) if profile is Dictionary else id.capitalize())


## The card is as high as its words need.
func _fit() -> void:
	_margin.size = Vector2(WIDTH, 0)
	card.size = Vector2(WIDTH, maxf(_margin.size.y, _margin.get_combined_minimum_size().y))
	if flat: _place()
	else: _redraws = 4


## With nothing to show, nothing here runs.
func _rest() -> void:
	var seen := _open and not _covered()
	card.visible = seen
	set_process(flat and _open)
	set_process_unhandled_input(flat and _open)
	set_physics_process(not flat and (_open or _reading()))
	if flat: return
	_panel.visible = seen
	if not is_physics_processing(): _let_go()


## Behind a page of the game, or in a scene without its signs, the message waits.
func _covered() -> bool:
	if not is_instance_valid(inventory): return false
	if inventory.get("hud_hidden") == true or (inventory.has_method("_map_open") and inventory._map_open()): return true
	var fitting: Variant = inventory.get("customizer")
	if is_instance_valid(fitting) and fitting.get("opened") == true: return true
	var case: Variant = inventory.get("case")
	return is_instance_valid(case) and case.get("visible") == true


func _reading() -> bool:
	return is_instance_valid(inspector) and inspector.visible


## One step of its time. Nobody loses the message while reading why, or with the mouse on it.
func _wait(delta: float, held: bool) -> void:
	if _phase == "trying" or held or (_reading() and inspector.shows(_serial)): return
	_left -= delta
	if _left <= 0.0: retry.dismiss()


# ------------------------------------------------------------------ what the player presses
func press_again() -> void:
	if not _open: return
	if _phase == "trying":
		if Time.get_ticks_msec() - _since >= SETTLE: retry.stop()
	elif again.visible and not retry.again():
		words.text = "The AI is busy. Try again in a moment."
		_fit()


func press_why() -> void:
	if not _open or not why.visible: return
	if not is_instance_valid(inspector):
		if flat: return
		_hang_reader()
	if inspector.shows(_serial):
		inspector.hide()
		return
	inspector.open_at(_serial, words.text)
	if not flat: _stand(_reader, _heading(), 1.2, 0.02)


# ------------------------------------------------------------------ desktop
func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or not card.visible: return
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed: return
	if event.is_action(RETRY) and again.visible: press_again()
	elif event.is_action(WHY) and why.visible: press_why()
	else: return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	card.visible = not _covered()
	if not card.visible: return
	_place()
	# Clicks reach the buttons only when the mouse is free anyway.
	var free := Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
	var over := false
	for button: Button in [again, why, shut]:
		button.mouse_filter = Control.MOUSE_FILTER_STOP if free else Control.MOUSE_FILTER_IGNORE
		over = over or (free and button.is_hovered())
	shut.visible = free # It has no key: the message goes by itself.
	_wait(delta, over)


## Above everything along the bottom, and beside the inspector when that is open.
func _place() -> void:
	if not card.is_inside_tree(): return
	var view := card.get_viewport_rect().size
	var s := STYLE.window_scale(view)
	var wide := card.size.x * s
	var left := (view.x - wide) * 0.5
	if _reading(): left = maxf(0.0, minf(left, view.x * inspector.LEFT - wide))
	var bottom := view.y - ABOVE
	for node: Node in get_tree().get_nodes_in_group(CLEARANCE):
		var control := node as Control
		if control == null or control == card or not control.is_visible_in_tree(): continue
		if control is Label and (control as Label).text.strip_edges().is_empty(): continue
		var under := control.get_global_rect()
		if under.end.x <= left or under.position.x >= left + wide: continue
		bottom = minf(bottom, under.position.y - GAP * s)
	card.scale = Vector2.ONE * s
	card.position = Vector2(left, bottom - card.size.y * s).round()


# ------------------------------------------------------------------ headset
func _hang() -> void:
	_panel = PANEL.new()
	add_child(_panel)
	_panel.scale = Vector3.ONE * SMALL
	# A pony is often where the card hangs. It stays readable in front of them, as speech does.
	_panel.display.no_depth_test = true
	_panel.display.render_priority = 90
	_panel.content.add_child(card)
	_pointer = POINTER.new()
	add_child(_pointer)
	var gold: StandardMaterial3D = _pointer.dot.material_override
	gold.no_depth_test = true
	gold.render_priority = 100


func _hang_reader() -> void:
	_reader = PANEL.new()
	add_child(_reader)
	_reader.resize(READER)
	_reader.display.no_depth_test = true
	_reader.display.render_priority = 80
	_reader.hide()
	inspector = INSPECTOR.new()
	inspector.in_page = true
	_reader.viewport.add_child(inspector)
	inspector.attach(history)
	inspector.visibility_changed.connect(func() -> void:
		_reader.visible = inspector.visible
		_redraws = 4
		_rest())


func _physics_process(delta: float) -> void:
	var seen := not _covered()
	_panel.visible = _open and seen
	if is_instance_valid(_reader): _reader.visible = _reading() and seen
	if not seen:
		_let_go()
		return
	if _panel.visible: _follow(delta)
	var over := _point()
	if _redraws > 0:
		_redraws -= 1
		if _redraws == 3 and _open: _panel.resize(Vector2i(card.size.ceil()), 2.0)
		_panel.refresh()
		if is_instance_valid(_reader): _reader.refresh()
	elif _reading() and Engine.get_physics_frames() % 15 == 0: _reader.refresh()
	if _open: _wait(delta, over)


## Which way the player faces, also with the head bent far down.
func _heading() -> float:
	var look: Basis = inventory.camera.global_basis
	var ahead := -look.z
	if absf(ahead.y) > 0.9: ahead = look.y * -signf(ahead.y)
	return atan2(-ahead.x, -ahead.z)


func _stand(page: Node3D, yaw: float, ahead: float, below: float) -> void:
	var eye: Vector3 = inventory.camera.global_position
	page.global_position = eye + Basis(Vector3.UP, yaw) * Vector3(0, -below, -ahead)
	page.look_at(eye, Vector3.UP, true)


## It keeps its place beside the player and swings round only after a real turn.
func _follow(delta: float) -> void:
	var wanted := _heading()
	if not is_finite(_yaw) or STYLE.still() and absf(angle_difference(_yaw, wanted)) > TURN: _yaw = wanted
	if absf(angle_difference(_yaw, wanted)) > TURN: _turning = true
	if _turning:
		_yaw = lerp_angle(_yaw, wanted, 1.0 - exp(-6.0 * delta))
		if absf(angle_difference(_yaw, wanted)) < 0.03: _turning = false
	_stand(_panel, _yaw, AHEAD, BELOW)


## Both hands may point, one at a time. While a hand is on a page its trigger belongs to that page:
## it neither uses the briefcase nor sits the player down. True while one is on a page.
func _point() -> bool:
	var busy := false
	for side: String in ["right", "left"]:
		var sample: Dictionary = inventory.hand_sample(side)
		var pose: Transform3D = sample.get("aim", sample.get("pose", Transform3D.IDENTITY))
		var active: bool = sample.get("active", false) and pose.is_finite()
		var pulled: bool = active and float(sample.get("trigger", 0.0)) > (0.3 if _down[side] else 0.65)
		var pressed: bool = pulled and not _down[side]
		_down[side] = pulled
		var hand: Node = inventory.hands.get(side)
		var page: Node3D = null
		var pixel := Vector2(-1, -1)
		if active and not busy and is_instance_valid(hand) and not inventory.hand_busy(side) \
				and (_owns[side] or not hand.get_meta("pony_inspection", false)):
			for one: Variant in [_reader, _panel]:
				if page != null or not is_instance_valid(one) or not one.visible: continue
				pixel = one.ray_to_pixel(pose.origin, -pose.basis.z)
				if pixel.x >= 0.0: page = one
		# A trigger pulled elsewhere stays with what it was pulled for.
		if page != null and pulled and not pressed and not _owns[side]: page = null
		if page == null:
			if _owns[side] and not pulled: _free(side)
			if _owns[side]: busy = true
			continue
		busy = true
		_owns[side] = true
		hand.set_meta("pony_inspection", true)
		page.point_at(pixel)
		_pointer.aim(pose.origin, page.pixel_to_world(pixel))
		if pressed:
			inventory._hud_trigger_claim[side] = true
			_pressing = page
			page.press(true)
			inventory._haptic(side)
		elif not pulled and _pressing != null:
			var last := _pressing
			_pressing = null
			last.press(false)
	if not busy: _pointer.hide()
	return busy


func _free(side: String) -> void:
	_owns[side] = false
	# Off the page first: letting go beside a button does not press it.
	for page: Variant in [_panel, _reader]:
		if is_instance_valid(page): page.point_at(Vector2(-1, -1))
	if is_instance_valid(_pressing): _pressing.press(false)
	_pressing = null
	var hand: Variant = inventory.hands.get(side) if is_instance_valid(inventory) else null
	if is_instance_valid(hand) and hand.has_meta("pony_inspection"): hand.remove_meta("pony_inspection")


func _let_go() -> void:
	for side: String in _owns:
		if _owns[side]: _free(side)
	if is_instance_valid(_pointer): _pointer.hide()
