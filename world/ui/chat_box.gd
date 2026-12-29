extends CanvasLayer
const OWNER := preload("res://player/desktop_action_owner.gd")
## Desktop: press the "Type to a pony" key (Settings > Controls, Enter by default: dev 2026-12-04 put
## it back from Y and made it rebindable) to type what Anon says, Enter to say it, Escape to cancel.
## The line goes to the conversation director exactly like recognised speech.
var director: Node
var player: Node
var inventory: Node
var field: LineEdit
# Only a player typing in this field can make a private direction. A microphone
# transcript, a model response or a note in the world never enters this branch.
var _direction := false
var _recipient := {}
var _channel: Label
var _inspector: CanvasLayer
const LOOKS := preload("res://world/ai/player_persona.gd")
const SAY := "Say something…  ·  /ooc directs a reply  ·  / for commands"
const SPEECH_MAX := 400
var _mouse_before := Input.MOUSE_MODE_CAPTURED
var _lock_owned := false
## Player meta while the field is open: the movement lock is the chat's, so a carried pony and
## his posture stay as they are (player/desktop_interactions.gd _keeps_carry).
const TYPING_META := "chat_typing"

func setup(conversation: Node, body: Node, items: Node = null) -> void:
	director = conversation; player = body; inventory = items
	layer = 20
	if is_instance_valid(director) and "program_debug" in director:
		_inspector = preload("res://world/ui/hoofscript_inspector.gd").new()
		add_child(_inspector)
		_inspector.attach(director.program_debug)
		# "Try again" and "Show why" after a HoofScript that failed. Loaded late: it names Settings,
		# which a --script test does not know yet when it preloads this file.
		load("res://world/ui/retry_notice.gd").mount(self, director, inventory, _inspector)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5; panel.anchor_right = 0.5; panel.anchor_top = 1.0; panel.anchor_bottom = 1.0
	panel.offset_left = -330; panel.offset_right = 330; panel.offset_top = -150; panel.offset_bottom = -104
	var style := StyleBoxFlat.new(); style.bg_color = Color(0.08, 0.09, 0.1, 0.78); style.set_corner_radius_all(8)
	style.content_margin_left = 12; style.content_margin_right = 12; style.content_margin_top = 6; style.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	# Pony speech captions sit above the field while it is open (world/ui/speech_caption.gd).
	panel.add_to_group("caption_clearance")
	var column := VBoxContainer.new()
	panel.add_child(column)
	_channel = Label.new()
	_channel.add_theme_font_size_override("font_size", 15)
	_channel.add_theme_color_override("font_color", Color("96e2d1"))
	column.add_child(_channel)
	field = LineEdit.new(); field.placeholder_text = SAY
	field.text_changed.connect(_show_channel)
	field.max_length = LOOKS.COMMAND_MAX; field.add_theme_font_size_override("font_size", 20)
	field.text_submitted.connect(_submit)
	column.add_child(field)
	visible = false

const ACTION := "chat_open"

## True for the key that opens the chat box (its binding; Enter also counts the keypad's Enter).
static func opens(key: int) -> bool:
	var bound := 0
	if InputMap.has_action(ACTION):
		for event in InputMap.action_get_events(ACTION):
			if event is InputEventKey:
				bound = (event as InputEventKey).physical_keycode if (event as InputEventKey).physical_keycode != 0 else (event as InputEventKey).keycode
	if bound == 0: bound = KEY_ENTER
	return key == bound or (bound == KEY_ENTER and key == KEY_KP_ENTER)

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed: return
	if not visible and is_instance_valid(_inspector):
		_inspector.handle_key(event)
		if get_viewport().is_input_handled(): return
	if event.echo: return
	var key: int = event.physical_keycode
	if visible:
		if key == KEY_ESCAPE: _close(); get_viewport().set_input_as_handled()
		return
	if not opens(key): return
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed: return
	# Only from ordinary play: no menu, map, briefcase or other text field open.
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	if get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is TextEdit: return
	if _open(event.shift_pressed): get_viewport().set_input_as_handled()

func _open(direct := false) -> bool:
	if visible or not is_instance_valid(player): return false
	if "controls_locked" in player and player.controls_locked:
		var activity := OWNER.current(inventory)
		if activity == null or not activity.has_method("owns_control_lock") or not activity.owns_control_lock(): return false
	# Typing no longer cancels what Anon is doing (2026-10-28 player report: Enter stood him up
	# and dropped the mare he carried). Movement is locked while the field is open.
	visible = true
	_mouse_before = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if "controls_locked" in player:
		_lock_owned = not player.controls_locked
		player.controls_locked = true
	player.set_meta(TYPING_META, true)
	_direction = direct
	_recipient = {}
	if is_instance_valid(director) and director.has_method("direction_target"):
		_recipient = director.direction_target()
	field.text = ""
	field.placeholder_text = "Direct their reply…  (Enter to send, Esc to cancel)" if direct else SAY
	_show_channel("")
	field.grab_focus()
	return true

static func _prefix(text: String) -> bool:
	var word := text.strip_edges().to_lower()
	return word == "/ooc" or word.begins_with("/ooc ") or word.begins_with("/ooc\t") or word.begins_with("/ooc:")


func _show_channel(value: String) -> void:
	_fit_length(value)
	var looks := LOOKS.command(value)
	var direct := (_direction or _prefix(value)) and looks.is_empty()
	var commands := not direct and value.begins_with("/")
	_channel.visible = direct or commands
	if commands:
		if looks.is_empty(): _channel.text = LOOKS.HELP
		else:
			var lasting := looks[0] == "persona"
			_channel.text = "%s  ·  %d/%d  ·  clear: empties it  ·  no text: shows it" % [
				"Your lasting looks" if lasting else "What ponies see on you now", looks[1].length(), LOOKS.PERSONA_MAX if lasting else LOOKS.NOTE_MAX]
	if direct:
		_channel.text = "OOC  ·  " + str(_recipient.get("label", "Look at one pony and reopen chat")) + "  ·  Direct one reply in character"
	var panel := field.get_parent().get_parent() as Control
	panel.offset_top = -150 - (26 * _channel.text.count("\n") + 26 if _channel.visible else 0)


## Speech keeps its limit; a command may be as long as the longest description. An empty field takes
## both, so a whole pasted command fits.
func _fit_length(value: String) -> void:
	var limit := LOOKS.COMMAND_MAX if value.is_empty() or value.begins_with("/") else SPEECH_MAX
	if field.max_length == limit: return
	var caret := field.caret_column
	field.max_length = limit   # rewrites the text and sends the caret home
	field.caret_column = caret


func _submit(text: String) -> void:
	var target := _recipient
	var command := _prefix(text)
	var direct := _direction or command
	var note := text.strip_edges().substr(4).trim_prefix(":").strip_edges() if command else text.strip_edges()
	if direct and note.is_empty():
		_direction = true
		field.clear()
		_show_channel("")
		return
	_close()
	if note.is_empty() or not is_instance_valid(director): return
	if not direct and note.to_lower() == "/hsdebug" and is_instance_valid(_inspector):
		_inspector.toggle()
		return
	if not command and LOOKS.typed(director, note): return
	if direct:
		if director.has_method("handle_direction"): director.handle_direction(target, note)
		return
	if preload("res://world/characters/magic/spell_words.gd").route(director,note,false):return
	director.handle_text(text)

func _close() -> void:
	if not visible: return
	if is_instance_valid(field) and field.is_inside_tree(): field.release_focus()
	visible = false
	_recipient = {}
	_direction = false
	if is_instance_valid(field): field.clear()
	if is_instance_valid(player) and player.has_meta(TYPING_META): player.remove_meta(TYPING_META)
	if _lock_owned and is_instance_valid(player): player.controls_locked = false
	_lock_owned = false
	Input.mouse_mode = _mouse_before

func _exit_tree() -> void:
	_close()
