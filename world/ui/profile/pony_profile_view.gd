extends "res://world/ui/spatial_menu_panel.gd"
## Relationship status and meters, using the home menu's pink, lilac and plum.
## Relationship rules stay in PlayerBonds; this view presents current facts.
signal closed
signal back
## Pay row (dev 2026-10-28): bits move only through these buttons (world/ai/bit_payments.gd).
signal pay(amount: int)
signal hire_show
## The relationship page (docs/RELATIONSHIP_BUILD_2026_11_21.md section 5 D): "Ask her" sets the
## flag her next turn carries; "End it" is emitted only after its confirmation was accepted.
signal ask_her
signal end_it
const PAY_AMOUNTS := [5, 20, 50, 100]
const ASK_LINE := "If you think she agreed to something and it does not show here, ask her plainly."
const END_COST := "End it now, without telling her? It ends things between you at once, and she keeps it as a sore point, \"Ended it coldly\", until she forgives you. Telling her yourself is the kind way."
const STYLE := preload("res://world/ui/menu_style.gd")
const ICON := preload("res://world/ui/menu_icon.gd")
const CARD := preload("res://world/ui/menu_card.gd")
const BADGE := preload("res://world/ui/profile/portrait_badge.gd")
const NOTES := preload("res://world/ui/profile/profile_notes.gd")
const ON_TOP_PRIORITY := 127
const STAGES := {"acquaintance":"Acquaintances", "friend":"Friends", "close_friend":"Close friends", "dating":"Dating", "engaged":"Engaged", "married":"Married"}
const SIZE := Vector2i(1140, 824)
var heading: Label
var subline: Label
var summary: RichTextLabel
var _last_text := ""
var meters: Dictionary = {}
var purse: Label
var pay_buttons: Dictionary = {}
var hire_button: Button
var bond_row: HBoxContainer
var ask_button: Button
var end_button: Button
var confirm_box: VBoxContainer
var confirm_yes: Button
var confirm_no: Button
var _page_on := false
var desktop := false
var badge: BADGE
var notes: NOTES
var _recipient := ""
var _offer_bits: Button
var _wallet: HBoxContainer
var _amounts: HBoxContainer
var _cancel_pay: Button
var _body: HBoxContainer
var _lead: PanelContainer
var _lead_heading: Label
var _lead_text: Label
var _crest: Crest

class Crest extends Control:
	var kind := "chat"
	var tint := STYLE.BUTTER

	func _init() -> void:
		custom_minimum_size.y = 82
		mouse_filter = MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var centre := size * .5
		draw_circle(centre,38.,Color(tint,.09),true,-1.,true)
		draw_arc(centre,37.,0.,TAU,64,Color(tint,.5),2.,true)
		ICON.paint(get_canvas_item(),Rect2(centre-Vector2(22.,22.),Vector2(44.,44.)),kind,tint)
		for direction: float in [-1.,1.]:
			for i in 3:
				var w := [14.,22.,11.][i] as float
				var at := centre + Vector2(direction*(62.+31.*i),[10.,-7.,5.][i])
				ICON.paint(get_canvas_item(),Rect2(at-Vector2.ONE*w*.5,Vector2.ONE*w),"sparkle",Color(tint,.94-.17*i))

func _ready() -> void:
	super._ready()
	resize(SIZE)
	content.theme = STYLE.theme()
	display.no_depth_test = true
	display.render_priority = ON_TOP_PRIORITY
	display.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	visibility_changed.connect(func():
		if not visible and is_instance_valid(confirm_box): reset_view())
	var frame := CARD.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_child(frame)
	var column := VBoxContainer.new()
	column.position = Vector2(46,40)
	column.size = Vector2(SIZE) - Vector2(92,80)
	column.add_theme_constant_override("separation", 16)
	content.add_child(column)
	var top := _row(column,18)
	badge = BADGE.new()
	top.add_child(badge)
	var who := _column(top,2)
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	heading = _label(who,"",46,STYLE.CREAM,STYLE.HEADING)
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	subline = _label(who,"",24,STYLE.PINK,STYLE.BOLD)
	subline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var another := _button("Another pony",top,"","pony")
	another.pressed.connect(back.emit)
	var leave := _button("Close",top,"Ghost","close")
	leave.pressed.connect(closed.emit)
	_rule(column)
	_body = _row(column,24)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := _column(_body,13)
	left.size_flags_horizontal = Control.SIZE_FILL
	left.custom_minimum_size.x = 438
	_add_meter(left, "friendship", "Friendship", "chat", STYLE.SKY)
	_add_meter(left, "love", "Love", "heart", STYLE.PINK)
	_lead = _well(left, STYLE.BUTTER)
	_lead.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var highlights := _column(_lead,10)
	highlights.alignment = BoxContainer.ALIGNMENT_CENTER
	_crest = Crest.new()
	highlights.add_child(_crest)
	_lead_heading = _label(highlights,"",34,STYLE.BUTTER,STYLE.HEADING)
	_lead_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lead_text = _label(highlights,"",24,STYLE.CREAM)
	_lead_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lead_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lead_text.max_lines_visible = 4
	bond_row = _row(left,10)
	ask_button = _button("Ask her",bond_row,"Primary","chat",true)
	ask_button.pressed.connect(ask_her.emit)
	end_button = _button("End it",bond_row,"Danger","",true)
	end_button.pressed.connect(_confirm.bind(true))
	bond_row.hide()
	notes = NOTES.new()
	notes.desktop = desktop
	notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(notes)
	summary = notes.summary
	notes.redrawn.connect(refresh)
	_confirm_panel(column)
	_rule(column)
	_build_wallet(column)
	hide()

func _row(parent: Control, gap: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",gap)
	parent.add_child(row)
	return row

func _column(parent: Control, gap: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",gap)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	return column

func _rule(parent: Control) -> void:
	var line := ColorRect.new()
	line.color = Color(STYLE.MUTED,.2)
	line.custom_minimum_size.y = 2
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)

func _well(parent: Control, tint: Color) -> PanelContainer:
	var well := PanelContainer.new()
	well.add_theme_stylebox_override("panel", STYLE.box(Color(tint,.062),Color(tint,.21),1,20,18,14))
	parent.add_child(well)
	return well

func _label(parent: Control, words: String, height: int, tint: Color, face: Font=STYLE.REGULAR) -> Label:
	var label := STYLE.label(words,"",height)
	label.add_theme_font_override("font",face)
	label.add_theme_color_override("font_color",tint)
	parent.add_child(label)
	return label

func _button(caption: String, row: HBoxContainer, variation := "", symbol := "", expand := false) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 60
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.theme_type_variation = variation
	if expand: button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if symbol != "": button.icon = ICON.texture(symbol,25)
	button.add_theme_font_size_override("font_size",26 if variation=="Primary" else 23)
	for event: Signal in [button.mouse_entered,button.mouse_exited,button.focus_entered,button.focus_exited]:
		event.connect(refresh)
	row.add_child(button)
	return button

func _build_wallet(column: Control) -> void:
	_wallet = _row(column,16)
	_wallet.add_child(ICON.make("horseshoe",32,STYLE.BUTTER))
	purse = _label(_wallet,"",24,STYLE.BUTTER,STYLE.BOLD)
	purse.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	purse.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hire_button = _button("Hire a show",_wallet,"","star")
	hire_button.pressed.connect(hire_show.emit)
	_offer_bits = _button("Give bits",_wallet,"","forward")
	_offer_bits.pressed.connect(_choose_amount.bind(true))
	_amounts = _row(column,10)
	var prompt := _label(_amounts,"Give bits",24,STYLE.BUTTER,STYLE.BOLD)
	prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for amount: int in PAY_AMOUNTS:
		var button := _button("Give %d" % amount,_amounts,"","",true)
		button.pressed.connect(_send.bind(amount))
		pay_buttons[amount] = button
	_cancel_pay = _button("Cancel",_amounts,"Ghost")
	_cancel_pay.pressed.connect(_choose_amount.bind(false))
	_amounts.hide()

func _choose_amount(open: bool) -> void:
	_wallet.visible = not open and not confirm_box.visible
	_amounts.visible = open and not confirm_box.visible
	refresh()

func _send(amount: int) -> void:
	if not _amounts.visible or pay_buttons[amount].disabled: return
	_choose_amount(false)
	pay.emit(amount)

func _confirm_panel(column: Control) -> void:
	confirm_box = _column(column,20)
	confirm_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	confirm_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_label(confirm_box,"End the relationship?",40,STYLE.CORAL,STYLE.HEADING)
	var cost := _label(confirm_box,END_COST,28,STYLE.CREAM)
	cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var answers := _row(confirm_box,16)
	confirm_no = _button("Go back",answers,"","back",true)
	confirm_no.pressed.connect(_confirm.bind(false))
	confirm_yes = _button("Yes, end it",answers,"Danger","",true)
	confirm_yes.pressed.connect(_end)
	confirm_box.hide()

func _end() -> void:
	if not confirm_box.visible or not end_button.visible: return
	_confirm(false)
	end_it.emit()

func _add_meter(parent: VBoxContainer, key: String, caption: String, glyph: String, color: Color) -> void:
	var row := _well(parent,color)
	var column := _column(row,7)
	var title := _row(column,12)
	title.add_child(ICON.make(glyph,30,color))
	var label := _label(title,"",24,color,STYLE.BOLD)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bar := ProgressBar.new()
	bar.custom_minimum_size.y = 13
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", STYLE.rounded(STYLE.box(Color(STYLE.INK,.88),Color.TRANSPARENT,0,6,0,0)))
	bar.add_theme_stylebox_override("fill", STYLE.rounded(STYLE.box(color,Color.TRANSPARENT,0,6,0,0)))
	column.add_child(bar)
	var detail := _label(column,"",21,STYLE.CREAM)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.hide()
	var steps := RichTextLabel.new()
	steps.bbcode_enabled = true
	steps.fit_content = true
	steps.scroll_active = false
	steps.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	steps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	steps.add_theme_color_override("default_color",STYLE.MUTED)
	for size_key: String in ["normal_font_size","bold_font_size"]: steps.add_theme_font_size_override(size_key,21)
	steps.hide()
	column.add_child(steps)
	var since := _label(column,"",21,STYLE.CREAM)
	since.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	since.max_lines_visible = 2
	since.hide()
	meters[key] = {"row":row,"label":label,"bar":bar,"caption":caption,"detail":detail,"steps":steps,"since":since,"color":color}

func _set_meter(key: String, value: int, description: String, enabled := true) -> void:
	var meter: Dictionary = meters[key]
	meter.row.visible = enabled
	meter.bar.value = clampi(value, 0, 100)
	meter.label.text = "%s  %d / 100 · %s" % [meter.caption, clampi(value, 0, 100), description]
	meter.detail.visible = false

## One bond_ladder.gd row: the level's name is the headline, the bar fills toward the next level
## and starts over after each level-up, and the dots show the whole path.
func _set_level(key: String, row: Dictionary, enabled := true) -> void:
	var meter: Dictionary = meters[key]
	meter.row.visible = enabled and not row.is_empty()
	if row.is_empty(): return
	var names: Array = row.names
	var level := int(row.level)
	meter.bar.value = roundf(float(row.fill) * 100.0)
	if level < 0: meter.label.text = "%s  ·  %s" % [meter.caption, str(row.name)]
	else: meter.label.text = "%s  ·  %s\nlevel %d of %d" % [meter.caption, str(row.name), level + 1, names.size()]
	var dots := PackedStringArray()
	for i in names.size(): dots.append("●" if i <= level else "○")
	var waiting := str(row.waiting)
	var unit := (" " + str(row.unit)) if row.has("unit") else ""
	var line := "%d / %d%s to %s" % [int(row.have), int(row.need), unit, str(row.next)]
	if bool(row.max): line = "Highest level"
	elif not waiting.is_empty() and (float(row.fill) >= 1.0 or int(row.need) <= 1):
		line = waiting if waiting.contains(str(row.next)) else "%s → %s" % [waiting, str(row.next)]
	elif not waiting.is_empty(): line += " · " + waiting
	meter.detail.text = line + "\n" + " ".join(dots)
	meter.detail.visible = true

## One ladder of the relationship page (player_bonds.page ladders): her step is the headline, every
## step is named with hers marked, and under them the day she said it and her reason. No bar.
func _set_steps(key: String, ladder: Dictionary, enabled := true) -> void:
	var meter: Dictionary = meters[key]
	var steps: Array = ladder.get("steps", []) if ladder.get("steps") is Array else []
	meter.row.visible = enabled and not steps.is_empty()
	if not meter.row.visible: return
	var at := int(ladder.get("at", -1))
	meter.bar.visible = false
	meter.detail.visible = false
	meter.label.text = str(meter.caption) + (("  ·  " + str(steps[at])) if at >= 0 and at < steps.size() else "")
	var names := PackedStringArray()
	var mark: Color = meter.color
	for i in steps.size():
		var step_name := _plain(steps[i])
		names.append("[b][u][color=#%s]%s[/color][/u][/b]" % [mark.to_html(false), step_name] if i == at else step_name)
	meter.steps.text = "  ·  ".join(names)
	meter.steps.visible = true
	var since := str(ladder.get("since", "")).strip_edges()
	meter.since.text = since
	meter.since.visible = not since.is_empty()

## Today's page or the relationship page: which of the two sets of rows is shown.
func _page_mode(on: bool) -> void:
	for key: String in meters:
		var meter: Dictionary = meters[key]
		meter.bar.visible = not on
		if not on: meter.steps.visible = false; meter.since.visible = false
	_page_on = on
	if not on and confirm_box.visible: _confirm(false)
	bond_row.visible = on

## End it's confirmation: shown in place of the two entries until answered.
func _confirm(open: bool) -> void:
	var confirmed := open and _page_on and end_button.visible
	if confirmed == confirm_box.visible: return
	confirm_box.visible = confirmed
	_body.visible = not confirmed
	bond_row.visible = _page_on and not confirmed
	_choose_amount(false)

## The relationship page's text (player_bonds.page, contract 3.3): every string as given, in the
## design's section 11 order. No bar, no number that is a score, no time remaining.
static func page_text(page: Dictionary, title: String, memories: Array) -> String:
	var lines := PackedStringArray()
	var title_line := str(page.get("title", "")).strip_edges()
	if not title_line.is_empty(): lines.append("[b]" + _plain(title_line) + "[/b]")
	var so_far := str(page.get("so_far", "")).strip_edges()
	if not so_far.is_empty(): lines.append("[b]So far[/b]\n" + _plain(so_far))
	var told := _strings(page.get("told"))
	var next := _strings(page.get("next"))
	if not told.is_empty() or not next.is_empty():
		var block := "[b]What she is told about you two[/b]"
		if not told.is_empty(): block += "\n" + "\n".join(told)
		if not next.is_empty(): block += "\n\n" + "\n".join(next)
		lines.append(block)
	var now := _strings(page.get("now"))
	var undo := str(page.get("undo", "")).strip_edges()
	if not undo.is_empty(): now.append(_plain(undo))
	if not now.is_empty(): lines.append("[b]Between you now[/b]\n" + "\n".join(now))
	var sore: Array = page.get("sore", []) if page.get("sore") is Array else []
	if not sore.is_empty():
		var rows := PackedStringArray()
		for item: Variant in sore:
			if not item is Dictionary: continue
			var age := str(item.get("age", "")).strip_edges()
			rows.append("• " + _plain(item.get("text", "")) + ((" · " + _plain(age)) if not age.is_empty() else ""))
		var note := str(page.get("sore_note", "")).strip_edges()
		if not note.is_empty(): rows.append("[i]" + _plain(note) + "[/i]")
		lines.append("[b]Sore points[/b]\n" + "\n".join(rows))
	var mood := str(page.get("mood", "")).strip_edges()
	if not mood.is_empty(): lines.append("[b]Mood[/b]  " + _plain(mood))
	var heard := str(page.get("heard", "")).strip_edges()
	if not heard.is_empty(): lines.append("[b]Heard about you[/b]  " + _plain(heard))
	var changes: Array = page.get("log", []) if page.get("log") is Array else []
	if not changes.is_empty():
		var rows := PackedStringArray(["[b]Why it changed[/b]"])
		for item: Variant in changes:
			if not item is Dictionary: continue
			var row := "• Day %d · %s" % [int(item.get("day", 0)), _plain(item.get("what", ""))]
			var quote := str(item.get("quote", "")).strip_edges()
			if not quote.is_empty(): row += " · '" + _plain(quote) + "'"
			var effect := str(item.get("effect", "")).strip_edges()
			if not effect.is_empty(): row += " · " + _plain(effect)
			rows.append(row)
		lines.append("\n".join(rows))
	if bool(page.get("can_ask", true)): lines.append(ASK_LINE)
	if not memories.is_empty():
		lines.append("[b]Recent activities[/b]")
		for memory: Variant in memories: lines.append("• " + _plain(_memory_line(str(memory), title)))
	return "\n\n".join(lines)

static func _strings(value: Variant) -> PackedStringArray:
	var out := PackedStringArray()
	if not value is Array: return out
	for item: Variant in value:
		var text := str(item).strip_edges()
		if not text.is_empty(): out.append(_plain(text))
	return out

## A recent activity in the profile's words (her own story events).
static func _memory_line(memory: String, title: String) -> String:
	var text := memory.replace("You and Anon completed conversation together.", "You talked together.")
	if text.begins_with("You and Anon "): text = "You and " + title + text.trim_prefix("You and Anon")
	elif text == "You asked Anon for space; physical affection is currently unwelcome.":
		text = title + " asked for space; physical affection is currently unwelcome."
	elif text == "Your romantic relationship with Anon ended. Do not assume continued romantic permission.":
		text = "Your romantic relationship with " + title + " ended."
	return text

## Back, close, loss of target and a change of pony all abandon outstanding actions.
func reset_view() -> void:
	_last_text = ""
	_recipient = ""
	_confirm(false)
	_amounts.hide()
	_wallet.show()

func _headline(info: Dictionary) -> void:
	_lead.visible = not _page_on or not meters.love.row.visible
	if not _lead.visible: return
	var words := ["Time together","Say hello or share a snack. The Gifts tab keeps track of what you discover."]
	if bool(info.get("space",false)):
		words = ["Give them space","Wait until %s welcomes contact again." % heading.text]
	elif not str(info.get("invitation","")).is_empty():
		words = ["An invitation",str(info.invitation)]
	elif not str(info.get("plan","")).is_empty():
		words = ["Your plans",str(info.plan)]
	elif not info.get("discoveries",[]).is_empty():
		words = ["A gift to remember", preload("res://world/mechanics/gifts/gift_memory.gd").preference(info.discoveries[0])]
	elif not str(info.get("welcome","")).is_empty():
		words = ["Comfortable with",str(info.welcome).capitalize()]
	elif not str(info.get("thought","")).is_empty():
		words = ["Last impression",str(info.thought)]
	_lead_heading.text = words[0]
	_lead_text.text = words[1]
	_crest.kind = {"Give them space":"moon", "An invitation":"note", "Your plans":"clock",
			"A gift to remember":"flower", "Comfortable with":"sun", "Last impression":"chat"}.get(words[0],"pony")
	# On the two long level rows the progress labels already fill this space.
	var compact: bool = _page_on or (not info.get("ladder",{}).is_empty() and meters.love.row.visible)
	_crest.visible = not compact
	_lead_heading.add_theme_font_size_override("font_size",26 if compact else 34)
	_lead_text.add_theme_font_size_override("font_size",21 if compact else 24)
	_lead_text.max_lines_visible = 2 if compact else 4
	_crest.tint = STYLE.PEACH if info.get("space",false) else STYLE.BUTTER
	_crest.queue_redraw()

func _read(id: String, identity: Resource, info: Dictionary, body: String, changed: bool) -> void:
	if changed:
		_recipient = id
		_confirm(false)
		_amounts.hide()
		_wallet.show()
	badge.select(id, identity, heading.text)
	_headline(info)
	var activities := []
	for memory: String in info.get("memories", []):
		activities.push_front("• " + _plain(_memory_line(memory, heading.text)))
	var changes := []
	if _page_on:
		for key: String in ["friendship","love"]:
			var since: Label = meters[key].since
			if meters[key].row.visible and since.visible:
				changes.append(_plain(since.text))
		for row: Variant in info.page.get("log", []):
			if not row is Dictionary: continue
			var line := "• Day %d · %s" % [int(row.get("day",0)), _plain(row.get("what",""))]
			for key in ["quote", "effect"]:
				if not str(row.get(key,"")).is_empty(): line += "\n" + _plain(row[key])
			changes.append(line)
	else:
		for change: String in info.get("changes", []): changes.append("• " + _plain(change))
	notes.update_pages(body, activities, changes, info.get("discoveries",[]), changed)
	refresh()


static func _plain(value: Variant) -> String:
	return str(value).replace("[", "[lb]")

func show_profile(id: String, identity: Resource, info: Dictionary) -> void:
	# The relationship page (switch on, player_bonds.page): drawn from the page alone.
	var page: Dictionary = info.get("page", {}) if info.get("page") is Dictionary else {}
	if not page.is_empty():
		_show_page(id, identity, info, page)
		return
	var title: String = identity.display_name if identity else id.replace("_", " ").capitalize()
	var bond: Dictionary = info.bond
	var impression: Dictionary = info.impression
	var stage: String = STAGES.get(str(bond.stage), "Unknown")
	var love := clampi(int(impression.get("love", 0)), 0, 100)
	var friendship := clampi(int(impression.get("friendship", 0)), 0, 100)
	var romance_visible: bool = bool(info.get("romance_available", identity != null and not identity.filly))
	var love_label := str(impression.get("love_label", "Neutral"))
	# Keep the score tier, but avoid implying a partnership from attraction alone.
	love_label = {"Soulmate":"In love", "Strong Romantic Interest":"Strong interest"}.get(love_label, love_label)
	var standing := str(impression.get("standing", "Neutral"))
	var lines := PackedStringArray()
	if not str(info.get("birthday","")).is_empty():lines.append("[b]Birthday[/b]  "+_plain(info.birthday))
	var thought := str(info.get("thought", "")).strip_edges()
	lines.append("[b]Trust[/b]  %d / 100    [b]Familiarity[/b]  %d / 100" % [roundi(float(bond.get("trust", 0))), roundi(float(bond.get("familiarity", 0)))])
	if romance_visible and str(bond.stage) in ["acquaintance", "friend", "close_friend"]:
		lines.append("You are not dating. Love shows how much romantic interest they feel.")
	if not thought.is_empty(): lines.append("[b]Last impression[/b]\n" + _plain(thought))
	var mood := str(impression.get("mood", "neutral"))
	if mood != "neutral": lines.append("[b]Mood[/b]  " + _plain(mood.capitalize()))
	# M-AI-15: Hostility is her forgiving grudge (pony_impressions.gd grudge) or her negative
	# friendship, whichever is higher (a mare hostile in an older save has no grudge row yet).
	var hostility := maxi(int(impression.get("hostility", 0)), int(impression.get("enemy", 0)))
	if hostility > 0:
		lines.append("[b]Hostility[/b]  %d / 100 · %s" % [hostility, _plain(standing)])
	if not str(impression.get("heard", "")).is_empty():
		lines.append("[b]Heard about you[/b]  " + _plain(str(impression.heard)))
	if bool(info.get("space", false)):
		lines.append("[b]Boundary[/b]  " + _plain(title) + " has asked for space.")
	elif not str(info.get("welcome", "")).is_empty():
		lines.append("[b]Comfortable with[/b]  " + _plain(info.welcome))
	for spec: Array in [["invitation", "Pending invitation"], ["plan", "Plan"]]:
		var text := str(info.get(spec[0], ""))
		if not text.is_empty(): lines.append("[b]" + spec[1] + "[/b]\n" + _plain(text))
	if not str(bond.get("shared_home_id", "")).is_empty(): lines.append("[b]Living arrangement[/b]  Shared home")
	# Why the bars moved, or why they did not (pony_inspector.gd change_lines, 2026-11-19).
	if not str(info.get("love_today", "")).is_empty(): lines.append(_plain(str(info.love_today)))
	var changes: Array = info.get("changes", [])
	if not changes.is_empty():
		lines.append("[b]Why it changed[/b]")
		for change: Variant in changes: lines.append("• " + _plain(str(change)))
	var memories: Array = info.get("memories", [])
	if not memories.is_empty():
		lines.append("[b]Recent activities[/b]")
		for memory: String in memories:
			lines.append("• " + _plain(_memory_line(memory, title)))
	if lines.size() == 1:
		lines.append("[b]Getting acquainted[/b]\nTalk to " + _plain(title) + " or share an activity. New impressions and memories will appear here.")
	var body := "\n\n".join(lines)
	var purse_bits := int(info.get("purse", 0)); var player_bits := int(info.get("player_bits", 0))
	var show_price := int(info.get("show_price", 0)); var show_ready := bool(info.get("show_ready", false))
	var next_text := JSON.stringify([id, title, stage, body, love, friendship, love_label, standing, romance_visible, purse_bits, player_bits, show_price, show_ready, info.get("ladder", {}), info.get("discoveries",[])])
	if next_text == _last_text: return
	_last_text = next_text
	var changed_pony := _recipient != id or _page_on
	_page_mode(false)
	heading.text = title; subline.text = "Relationship: " + stage
	var ladder: Dictionary = info.get("ladder", {})
	if ladder.is_empty():
		_set_meter("love", love, love_label, romance_visible)
		_set_meter("friendship", friendship, standing)
	else:
		_set_level("love", ladder.get("love", {}), romance_visible)
		_set_level("friendship", ladder.get("friendship", {}))
	_show_purse(title, purse_bits, player_bits, show_price, show_ready)
	_read(id, identity, info, body, changed_pony)

## The relationship page: headline, the two ladders as named steps, the sections of page_text, and
## Ask her / End it. Purse, pay, show and memories as on today's page.
func _show_page(id: String, identity: Resource, info: Dictionary, page: Dictionary) -> void:
	var title: String = identity.display_name if identity else id.replace("_", " ").capitalize()
	var memories: Array = info.get("memories", []) if info.get("memories") is Array else []
	var body := page_text(page, title, memories)
	if not str(info.get("birthday","")).is_empty():body="[b]Birthday[/b]  "+_plain(info.birthday)+"\n"+body
	var purse_bits := int(info.get("purse", 0)); var player_bits := int(info.get("player_bits", 0))
	var show_price := int(info.get("show_price", 0)); var show_ready := bool(info.get("show_ready", false))
	var next_text := JSON.stringify(["page", id, title, body, page, purse_bits, player_bits, show_price, show_ready, info.get("discoveries",[])])
	if next_text == _last_text: return
	_last_text = next_text
	var changed_pony := _recipient != id or not _page_on
	_page_mode(true)
	heading.text = title; subline.text = str(page.get("headline", ""))
	var ladders: Dictionary = page.get("ladders", {}) if page.get("ladders") is Dictionary else {}
	var friend: Dictionary = ladders.get("friend", {}) if ladders.get("friend") is Dictionary else {}
	var heart: Dictionary = ladders.get("heart", {}) if ladders.get("heart") is Dictionary else {}
	_set_steps("friendship", friend)
	_set_steps("love", heart, bool(page.get("romance", false)))
	ask_button.disabled = not bool(page.get("can_ask", true))
	end_button.visible = bool(page.get("can_end", false))
	if changed_pony or not end_button.visible: _confirm(false)
	_show_purse(title, purse_bits, player_bits, show_price, show_ready)
	_read(id, identity, info, body, changed_pony)

func _show_purse(title: String, purse_bits: int, player_bits: int, show_price: int, show_ready: bool) -> void:
	purse.text = "Your bits   %d     ·     %s's purse   %d" % [player_bits, title, purse_bits]
	_offer_bits.disabled = player_bits < PAY_AMOUNTS[0]
	for amount: int in pay_buttons: (pay_buttons[amount] as Button).disabled = player_bits < amount
	hire_button.visible = show_price > 0
	hire_button.text = "Hire a show · %d" % show_price
	hire_button.disabled = not show_ready or player_bits < show_price

func scroll_key(code: Key) -> bool:
	return _body.visible and notes.scroll_key(code)

func scroll_wheel(event: InputEventMouseButton, pixel: Vector2) -> void:
	if not _body.visible or not summary.get_global_rect().has_point(pixel): return
	var forwarded := event.duplicate() as InputEventMouseButton
	forwarded.position = pixel
	forwarded.global_position = pixel
	viewport.push_input(forwarded, true)
	refresh()
