extends VBoxContainer
## The Chronicle tab: each pony's recent days, earlier summary and storylines,
## plus town news, with "Summarize now".

const STYLE := preload("res://world/ui/menu_style.gd")

var font_size := 20
var _mod: Node
var _pony := ""


func setup(size: int) -> void:
	font_size = size
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)


func show_info(mod: Node, info: Dictionary) -> void:
	_mod = mod
	for child in get_children():
		child.queue_free()
	if mod == null or not bool(info.get("has_world", false)):
		add_child(_label("Load a world to see its chronicle.", "Muted", -3))
		return
	var c: Dictionary = mod.chronicle_info()
	add_child(_label("Each pony keeps short notes on her last few days, a summary of everything earlier, and her open storylines. They are updated in quiet moments, at bedtime, or when you press Summarize now (one AI request per group of up to 8 ponies).", "Muted", -4))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var now := _button("Summarize now")
	now.pressed.connect(func () -> void: _mod.summarize_now())
	row.add_child(now)
	row.add_child(_label("Updates so far: %d%s · ponies with new events: %d" % [int(c.get("runs", 0)),
		(" (last on day %d)" % int(c.last_run_day)) if int(c.get("last_run_day", 0)) > 0 else "", int(c.get("pending", 0))], "Muted", -4))
	add_child(row)

	var ponies: Array = c.get("ponies", [])
	if ponies.is_empty():
		add_child(_label("No chronicle yet. It starts once events have been written up.", "Muted", -3))
	else:
		if _pony.is_empty() or not _pony in ponies:
			_pony = str(ponies[0])
		var pick := OptionButton.new()
		pick.add_theme_font_size_override("font_size", font_size - 3)
		for i in ponies.size():
			pick.add_item(mod.name_of(str(ponies[i])))
			if str(ponies[i]) == _pony:
				pick.select(i)
		pick.item_selected.connect(func (i: int) -> void:
			_pony = str(ponies[i])
			show_info(_mod, info))
		add_child(pick)
		_pony_section((c.records as Dictionary).get(_pony, {}))

	var town: Array = c.get("town", [])
	add_child(_label("Town news", "Subheading", 0))
	if town.is_empty():
		add_child(_label("No public news yet.", "Muted", -4))
	for item: Dictionary in town.slice(0, 12):
		add_child(_label("Day %d: %s" % [int(item.day), item.text], "Muted", -5))


func _pony_section(rec: Dictionary) -> void:
	var threads: Array = rec.get("threads", [])
	var open := threads.filter(func (t: Dictionary) -> bool: return t.status == "open")
	var settled := threads.filter(func (t: Dictionary) -> bool: return t.status != "open")
	add_child(_label("Open storylines", "Subheading", 0))
	if open.is_empty():
		add_child(_label("None.", "Muted", -4))
	for t: Dictionary in open:
		add_child(_thread_row(t, true))
	if not settled.is_empty():
		add_child(_label("Settled", "Subheading", 0))
		for t: Dictionary in settled:
			add_child(_thread_row(t, false))
	add_child(_label("Recent days", "Subheading", 0))
	var days: Dictionary = rec.get("days", {})
	var keys: Array = days.keys().map(func (k: Variant) -> int: return int(k))
	keys.sort()
	keys.reverse()
	if keys.is_empty():
		add_child(_label("Nothing yet.", "Muted", -4))
	for d in keys:
		add_child(_label("Day %d: %s" % [d, days[str(d)]], "Muted", -4))
	if not str(rec.get("earlier", "")).is_empty():
		add_child(_label("Earlier", "Subheading", 0))
		add_child(_label(str(rec.earlier), "Muted", -4))


func _thread_row(t: Dictionary, open: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var text := "• %s  (since day %d)" % [t.text, int(t.get("day", 0))]
	if not open:
		text = "• %s  — %s" % [t.text, str(t.get("how", "settled"))]
	row.add_child(_label(text, "Muted" if not open else "", -4))
	var id := int(t.id)
	var b := _button("Mark settled" if open else "Reopen")
	b.pressed.connect(func () -> void:
		if open: _mod.settle_thread(_pony, id)
		else: _mod.reopen_thread(_pony, id))
	row.add_child(b)
	return row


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
