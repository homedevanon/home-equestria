extends VBoxContainer
## The Luna tab: her notes on Anon (editable), her opinion changes, and what she
## learned each night from the dreams of sleeping ponies.

const STYLE := preload("res://world/ui/menu_style.gd")

var font_size := 20
var _mod: Node
var _profile: TextEdit
var _editing := false


func setup(size: int) -> void:
	font_size = size
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)


func show_info(mod: Node, info: Dictionary) -> void:
	_mod = mod
	if _editing:
		return
	for child in get_children():
		child.queue_free()
	if mod == null or not bool(info.get("has_world", false)):
		add_child(_label("Load a world to see what Luna knows.", "Muted", -3))
		return
	var luna: Dictionary = mod.luna_info()
	add_child(_label("Each night Anon sleeps, Luna sees what the sleeping ponies know. At bedtime she updates her private notes on Anon, and her opinion of him can rise or fall one step a night.", "Muted", -4))
	add_child(_label("From dreams she knows %d piece%s; she has raised %d with Anon." % [int(luna.get("dreamt", 0)), "" if int(luna.get("dreamt", 0)) == 1 else "s", int(luna.get("raised", 0))], "Muted", -4))

	add_child(_label("Her notes on Anon", "Subheading", 0))
	var profile := str(luna.get("profile", ""))
	var when := "updated day %d" % int(luna.profile_day) if int(luna.get("profile_day", 0)) > 0 else "not written yet"
	if bool(luna.get("pending", false)):
		when += "; an update is waiting for bedtime"
	add_child(_label("(" + when + ")", "Muted", -5))
	_profile = TextEdit.new()
	_profile.text = profile if not profile.is_empty() else ""
	_profile.placeholder_text = "Luna has no notes on Anon yet. They are written at bedtime once she has seen something about him in the ponies' dreams."
	_profile.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_profile.custom_minimum_size.y = font_size * 7.0
	_profile.add_theme_font_size_override("font_size", font_size - 4)
	_profile.focus_entered.connect(func () -> void: _editing = true)
	add_child(_profile)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var save := _button("Save notes")
	save.pressed.connect(func () -> void:
		_editing = false
		_mod.set_luna_profile(_profile.text))
	row.add_child(save)
	var undo := _button("Discard changes")
	undo.pressed.connect(func () -> void:
		_editing = false
		_mod.changed.emit())
	row.add_child(undo)
	add_child(row)

	var opinion: Array = luna.get("opinion", [])
	if not opinion.is_empty():
		add_child(_label("Her opinion of Anon", "Subheading", 0))
		for i in range(opinion.size() - 1, maxi(-1, opinion.size() - 11), -1):
			var o: Dictionary = opinion[i]
			add_child(_label("Day %d: %s — %s (%s)" % [int(o.day), "warmer" if str(o.direction) == "up" else "cooler", str(o.why), str(o.result)], "Muted", -5))

	var nights: Array = luna.get("nights", [])
	add_child(_label("Nights", "Subheading", 0))
	if nights.is_empty():
		add_child(_label("No nights recorded yet.", "Muted", -4))
	for i in range(nights.size() - 1, maxi(-1, nights.size() - 15), -1):
		var n: Dictionary = nights[i]
		var dreamers: Array = (n.get("dreamers", []) as Array).map(func (p: Variant) -> String: return _mod.name_of(str(p)))
		var line := "Day %d: %s; learned %d piece%s%s" % [int(n.get("day", 0)),
			("dreams of " + ", ".join(dreamers)) if not dreamers.is_empty() else "no pony was asleep",
			int(n.get("learned", 0)), "" if int(n.get("learned", 0)) == 1 else "s", " · Anon visited her" if bool(n.get("visited", false)) else ""]
		add_child(_label(line, "Muted", -5))


func _label(text: String, variation: String, delta: int) -> Label:
	var l := STYLE.label(text, variation, font_size + delta)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", font_size - 4)
	b.custom_minimum_size = Vector2(0, font_size * 1.6)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return b
