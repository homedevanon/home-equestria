extends VBoxContainer
## The "Word around town" tab: pieces that have spread beyond the ponies who
## were there, and who knows them how.

const STYLE := preload("res://world/ui/menu_style.gd")
const PAGE_SIZE := 30

var font_size := 20
var _mod: Node
var _shown := PAGE_SIZE
var _confirm := ""


func setup(size: int) -> void:
	font_size = size
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)


func show_info(mod: Node, info: Dictionary) -> void:
	_mod = mod
	for child in get_children():
		child.queue_free()
	if mod == null or not bool(info.get("has_world", false)):
		add_child(_label("Load a world to see what is going around town.", "Muted", -3))
		return
	var stats: Dictionary = info.get("stats", {})
	var settings: Variant = mod.get("settings")
	var on := settings == null or bool(settings.get_value("gossip"))
	add_child(_label("Ponies pass on what they know when they spend time together, and when they say it where others can hear. Each retelling is vaguer: those who were there know the details, those told get the gist, and later it is only a rumour.", "Muted", -4))
	add_child(_label("Outings seen: %d · pieces passed on: %d%s" % [int(stats.get("outings", 0)), int(stats.get("pieces_passed", 0)),
		"" if on else " · gossip is switched off in Settings"], "Muted", -4))
	var items: Array = mod.word_around_town()
	if items.is_empty():
		add_child(_label("Nothing has spread yet. Once events are written up, ponies start telling their friends.", "Muted", -3))
		return
	for i in mini(_shown, items.size()):
		add_child(_card(items[i]))
	if items.size() > _shown:
		var more := _button("Show more (%d)" % (items.size() - _shown))
		more.pressed.connect(func () -> void:
			_shown += PAGE_SIZE
			show_info(_mod, info))
		add_child(more)


func _card(item: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", STYLE.box(Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.07), 1, 14, 14, 9))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	var heading := "“%s”" % str(item.gist if not str(item.gist).is_empty() else item.text)
	box.add_child(_label(heading, "", -2))
	var tag := ""
	if str(item.secrecy) in ["secret", "private"]:
		tag = " · " + str(item.secrecy)
	box.add_child(_label("Full story: %s  (from “%s”, day %d%s)" % [item.text, item.title, int(item.day), tag], "Muted", -5))
	var was: Array = []
	var told: Array = []
	var rumour: Array = []
	for k: Dictionary in item.knowers:
		match str(k.level):
			"witnessed": was.append(str(k.name))
			"told": told.append("%s (from %s)" % [k.name, k.from] if not str(k.from).is_empty() else str(k.name))
			"rumour": rumour.append(str(k.name))
			"dreamt": rumour.append(str(k.name) + " (in a dream)")
	if not was.is_empty():
		box.add_child(_label("Was there: " + ", ".join(was), "Muted", -5))
	if not told.is_empty():
		box.add_child(_label("Was told: " + ", ".join(told), "Muted", -5))
	if not rumour.is_empty():
		box.add_child(_label("Heard a rumour: " + ", ".join(rumour), "Muted", -5))
	var id := str(item.id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	if _confirm == id:
		row.add_child(_label("Everyone who only heard it second-hand forgets it.", "", -5))
		var yes := _button("Forget it")
		yes.pressed.connect(func () -> void:
			_confirm = ""
			_mod.forget_spread(id))
		row.add_child(yes)
		var no := _button("Keep it")
		no.pressed.connect(func () -> void:
			_confirm = ""
			_mod.changed.emit())
		row.add_child(no)
	else:
		var stop := _button("Stop this rumour...")
		stop.pressed.connect(func () -> void:
			_confirm = id
			_mod.changed.emit())
		row.add_child(stop)
	box.add_child(row)
	return card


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
