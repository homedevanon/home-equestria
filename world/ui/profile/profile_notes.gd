extends VBoxContainer
## The same reading surface serves the mouse wheel, keyboard and tracked controller.
## Each tab remembers its place until the reader selects another pony.
signal redrawn
const STYLE := preload("res://world/ui/menu_style.gd")
const ICON := preload("res://world/ui/menu_icon.gd")
const MEMORY := preload("res://world/mechanics/gifts/gift_memory.gd")
const TOPICS := ["Overview", "Memories", "Gifts"]
const TINT := ["ffe08a", "8ccbf2", "8fe3c3"]
const MUTE := "cdb9de"
var summary: RichTextLabel
var tabs: Array[Button] = []
var previous: Button
var following: Button
var footer: HBoxContainer
var _current := 0
var _offsets := [0., 0., 0.]
var _bodies: Array[String] = []
var _generation := 0
var desktop := false

class ScrollKeys extends Control:
	const KEY := preload("res://world/ui/action_key.gd")
	func _init() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(142, 40)
		size_flags_vertical = SIZE_SHRINK_CENTER
	func _draw() -> void:
		var width := KEY.draw(self, "PgUp", Vector2(0, 4), 32)
		KEY.draw(self, "PgDn", Vector2(width + 7., 4), 32)

func _ready() -> void:
	add_theme_constant_override("separation", 14)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	add_child(row)
	var group := ButtonGroup.new()
	for i in TOPICS.size():
		var button := _control(row, TOPICS[i], "Chip")
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.icon = ICON.texture(["note","clock","flower"][i], 23)
		button.toggle_mode = true
		button.button_group = group
		button.pressed.connect(choose.bind(i))
		tabs.append(button)
	tabs[0].set_pressed_no_signal(true)
	var well := PanelContainer.new()
	well.size_flags_vertical = SIZE_EXPAND_FILL
	well.add_theme_stylebox_override("panel", STYLE.box(Color(STYLE.INK,.68), Color(STYLE.MUTED,.15),1,22,20,15))
	add_child(well)
	summary = RichTextLabel.new()
	summary.bbcode_enabled = true
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_color_override("default_color", STYLE.CREAM)
	for key: String in ["normal_font_size","bold_font_size","italics_font_size","bold_italics_font_size"]:
		summary.add_theme_font_size_override(key, 24)
	summary.add_theme_constant_override("line_separation", 3)
	well.add_child(summary)
	footer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	add_child(footer)
	var keys := ScrollKeys.new()
	keys.visible = desktop
	footer.add_child(keys)
	var spring := Control.new()
	spring.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(spring)
	previous = _control(footer, "Page up", "Ghost")
	following = _control(footer, "Page down", "Ghost")
	previous.pressed.connect(turn.bind(-1))
	following.pressed.connect(turn.bind(1))
	var bar := summary.get_v_scroll_bar()
	bar.changed.connect(_limits)
	bar.value_changed.connect(func(_v: float): _limits(); redrawn.emit())
	_limits()

func _control(row: HBoxContainer, caption: String, variation: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.theme_type_variation = variation
	button.custom_minimum_size.y = 56
	button.add_theme_font_size_override("font_size", 23)
	for event: Signal in [button.mouse_entered,button.mouse_exited,button.focus_entered,button.focus_exited]:
		event.connect(redrawn.emit)
	row.add_child(button)
	return button

func _limits() -> void:
	var bar := summary.get_v_scroll_bar()
	previous.disabled = bar.value < .5
	following.disabled = bar.value + bar.page >= bar.max_value - .5
	# Reserve the row even on short pages so overflow never oscillates.
	for child: Control in footer.get_children():
		if child is ScrollKeys and not desktop: continue
		child.visible = bar.max_value - bar.page > 1.
	footer.custom_minimum_size.y = 56

func turn(signum: int) -> void:
	var bar := summary.get_v_scroll_bar()
	bar.value += signum * maxf(32., bar.page - 36.)

func choose(index: int) -> void:
	if _bodies.is_empty() or index == _current: return
	_offsets[_current] = summary.get_v_scroll_bar().value
	_current = index
	_display(_offsets[index])
	redrawn.emit()

func _display(offset: float) -> void:
	_generation += 1
	for i in tabs.size(): tabs[i].set_pressed_no_signal(i == _current)
	summary.text = _bodies[_current]
	summary.get_v_scroll_bar().value = offset
	_restore.call_deferred(_generation, offset)

func _restore(revision: int, offset: float) -> void:
	if revision != _generation or not is_inside_tree(): return
	summary.get_v_scroll_bar().value = offset
	_limits()
	redrawn.emit()

static func _plain(text: String) -> String:
	return text.replace("[","[lb]")

static func _topic(text: String, colour: String) -> String:
	return "[color=#%s][b]%s[/b][/color]" % [colour, text]

static func _history(memories: Array, changes: Array) -> String:
	var parts := PackedStringArray()
	if not changes.is_empty():
		parts.append(_topic("Why it changed", TINT[0]) + "\n" + "\n".join(changes))
	if not memories.is_empty():
		parts.append(_topic("Recent activities", TINT[1]) + "\n" + "\n\n".join(memories))
	if parts.is_empty():
		parts.append(_topic("Time together", TINT[1]) + "\nShared activities and changes in your relationship will appear here.")
	return "\n\n".join(parts)

func _gifts(history: Array) -> String:
	var parts := PackedStringArray()
	for entry: Dictionary in history:
		var colour := {2:"f6a6d9", 1:"8fe3c3", 0:MUTE, -1:"ffbf97"}
		var label := _topic(_plain(MEMORY.preference(entry)), colour[int(entry.taste)])
		if not str(entry.tag).is_empty():
			label += "   [color=#%s]·  %s[/color]" % [MUTE, _plain(MEMORY.label(entry.id))]
		parts.append(label)
	if parts.is_empty():
		parts.append(_topic("Find out what they like", TINT[2]) + "\nTry a flower, a book or a favourite snack. Their reactions will appear here.")
	var how := "Aim at their face with a gift in hand. Click when their name appears." if desktop else "Hold a gift near their muzzle. Pull back to cancel before the ring fills."
	parts.append(_topic("Giving a gift", TINT[0]) + "\n" + how)
	return "\n\n".join(parts)

func update_pages(body: String, memories: Array, changes: Array, history: Array, reset: bool) -> void:
	if reset:
		_current = 0
		_offsets.fill(0.)
	var current_body := summary.text
	var offset := summary.get_v_scroll_bar().value
	# The caller already escapes all player and model text before adding formatting.
	body = body.replace("[b]", "[color=#"+TINT[0]+"][b]").replace("[/b]", "[/b][/color]")
	_bodies = [body, _history(memories,changes), _gifts(history)]
	if reset or _bodies[_current] != current_body:
		_display(0. if reset else offset)

func scroll_key(code: Key) -> bool:
	var bar := summary.get_v_scroll_bar()
	match code:
		KEY_PAGEUP: turn(-1)
		KEY_PAGEDOWN: turn(1)
		KEY_HOME: bar.value = bar.min_value
		KEY_END: bar.value = bar.max_value
		_: return false
	return true
