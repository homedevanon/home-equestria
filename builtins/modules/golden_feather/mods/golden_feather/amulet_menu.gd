extends "res://world/life/pony_creator.gd"
## The Changeling Amulet's menu: the game's own pony creator (same rows, look and controls), retitled, without the
## "Start" row (the opening is only for a new world), opening on Anon's current form, and leaving the creator's own
## remembered choice alone. Esc or the right mouse button closes it without a change (run() returns {}).

const _AM_TITLE := "The Changeling Amulet"
const _AM_QUESTION := "Whose shape will you take?"
const _AM_CONFIRM := "Change"
const _AM_HELP := "Arrow keys or the mouse to choose, Enter to change, Esc or right click to keep your shape"


## The creator's run() without its command-line and automation answers: this menu always asks.
func run(host: Node) -> Dictionary:
	game = host
	if not is_instance_valid(game) or game.get("xr_active") == true: return {}
	_open_ui()
	var form: Dictionary = await chosen
	_close()
	return form


func _visible_rows() -> Array:
	return super().filter(func(row: String) -> bool: return row != "opening")


func _build(root: Control) -> void:
	super(root)
	if _row_boxes.has("opening"): (_row_boxes["opening"] as Control).visible = false
	for label: Node in root.find_children("*", "Label", true, false):
		match (label as Label).text:
			"Before you wake...": (label as Label).text = _AM_TITLE
			"Who are you?": (label as Label).text = _AM_QUESTION
			"Open your eyes": (label as Label).text = _AM_CONFIRM
			"Arrow keys or the mouse to choose, Enter to open your eyes": (label as Label).text = _AM_HELP


func _refresh() -> void:
	super()
	if _row_boxes.has("opening"): (_row_boxes["opening"] as Control).visible = false


## Opens on the shape Anon has now.
func _load_last() -> void:
	var current: Dictionary = PLAYER_FORM.active(get_tree()) if is_inside_tree() else PLAYER_FORM.human()
	_pony = PLAYER_FORM.is_pony(current)
	if _pony: _form = current.duplicate()


func _answer(form: Dictionary) -> void:
	chosen.emit(form)


func _input(event: InputEvent) -> void:
	if _open and not _done and not _menu_open():
		var key := event as InputEventKey
		var button := event as InputEventMouseButton
		if (key != null and key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE)) \
				or (button != null and button.pressed and button.button_index == MOUSE_BUTTON_RIGHT):
			get_viewport().set_input_as_handled()
			_done = true
			chosen.emit.call_deferred({})
			return
	super(event)
