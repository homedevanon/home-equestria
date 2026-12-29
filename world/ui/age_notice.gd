extends Control
## The 18+ notice of the first launch (dev 2026-12-29): a red 18+ badge, then the lines one by one,
## then Quit and Continue. It comes before every other question and before the home page, once: the
## answer is Settings "setup/adult_confirmed". One page for two hosts (world/ui/title_screen.gd
## _ask_age): the whole window on the desktop, the title's spatial panel in a headset, where
## `redraw` is the panel's refresh() (it only draws on request).
## `answered` carries true for Continue and false for Quit or Escape.
signal answered(adult: bool)

const READABLE := preload("res://world/ui/readable_text_theme.gd")
const MENU_STYLE := preload("res://world/ui/menu_style.gd")
const RED := Color("d81a28")
const RED_LIT := Color("f0323f")
const INK := Color("0e0c10")
const PAPER := Color("f7f5f9")
const QUIET := Color("bdb7c6")
const HEADING := "WARNING"
const LINES: Array[String] = [
	"This game was made for /mlp/, BY /mlp/, and is intended for mature, adult 18+ audiences. It contains crude, edgy humor, including mock slurs & things of OUR culture.",
	"Do not play if you are a child, or if you are easily offended. The LLMs powering these ponies are unrestricted, unmoderated, and unpredictable—they can generate mature, crude, or inappropriate dialogue and scenarios unsuitable for minors, streams, or monetized videos.",
	"By continuing, you confirm you are at least 18 years old.",
]
## The page is laid out for the headset's panel and grows or shrinks with its host.
const DESIGN := Vector2(900.0, 840.0)
const CARD_WIDTH := 1000.0
const LINE_SECONDS := 0.6

## False on the spatial panel: outside the card stays see-through there.
var backdrop := true
var redraw := Callable()
## What the title's stick and keys step through; empty until the buttons are in.
var controls: Array[Button] = []
var badge: Badge
var heading: Label
var lines: Array[Label] = []
var go: Button
var leave_game: Button
var revealed := false
var _box: VBoxContainer
var _gap: Control
var _row: HBoxContainer
var _spaced := FontVariation.new()
var _tween: Tween
var _done := false


func _ready() -> void:
	theme = READABLE.make()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_spaced.base_font = READABLE.BOLD
	_box = VBoxContainer.new()
	_box.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_box)
	badge = Badge.new()
	badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_box.add_child(badge)
	heading = _label(HEADING, PAPER)
	heading.add_theme_font_override("font", _spaced)
	for text: String in LINES: lines.append(_label(text, PAPER))
	lines[-1].add_theme_color_override("font_color", QUIET)
	_gap = Control.new()
	_box.add_child(_gap)
	_row = HBoxContainer.new()
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_box.add_child(_row)
	leave_game = _button("Quit", Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.16), QUIET)
	go = _button("I am 18+ — Continue", RED, RED_LIT, RED_LIT)
	leave_game.pressed.connect(_answer.bind(false))
	go.pressed.connect(_answer.bind(true))
	for part: Control in _parts(): part.modulate.a = 0.0
	resized.connect(_lay_out)
	_box.minimum_size_changed.connect(_settle, CONNECT_DEFERRED)
	_lay_out()
	_reveal()


## Everything that fades in, in its order.
func _parts() -> Array[Control]:
	var parts: Array[Control] = [badge, heading]
	parts.append_array(lines)
	parts.append(_row)
	return parts


func _label(text: String, color: Color) -> Label:
	var label := Label.new()
	# A word joiner before a dash: the dash ends its row and never starts the next one.
	label.text = text.replace("—", "\u2060—")
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	label.add_theme_color_override("font_color", color)
	_box.add_child(label)
	return label


func _button(text: String, color: Color, lit: Color, border: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.disabled = true
	button.add_theme_font_override("font", READABLE.BOLD)
	for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color"]:
		button.add_theme_color_override(state, PAPER)
	var normal := MENU_STYLE.box(color, border, 2, 16, 26, 12)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("disabled", normal)
	button.add_theme_stylebox_override("hover", MENU_STYLE.box(lit, PAPER, 2, 16, 26, 12))
	button.add_theme_stylebox_override("pressed", MENU_STYLE.box(color, PAPER, 2, 16, 26, 12))
	# Drawn over the state's own box: the ring alone marks the keyboard's or the stick's button.
	button.add_theme_stylebox_override("focus", MENU_STYLE.box(Color.TRANSPARENT, PAPER, 4, 16, 26, 12))
	_row.add_child(button)
	return button


func _scale() -> float:
	return clampf(minf(size.x / DESIGN.x, size.y / DESIGN.y), 0.4, 4.0)


## The card: as tall as the host, no wider than reads well.
func card_rect() -> Rect2:
	var s := _scale()
	var room := Vector2(minf(size.x, CARD_WIDTH * s), size.y) - Vector2.ONE * 32.0 * s
	return Rect2((size - room) * 0.5, room)


func _lay_out() -> void:
	var s := _scale()
	_box.add_theme_constant_override("separation", roundi(20.0 * s))
	badge.custom_minimum_size = Vector2.ONE * roundf(148.0 * s)
	_spaced.spacing_glyph = roundi(7.0 * s)
	_set_text(heading, roundi(58.0 * s))
	for line: Label in lines: _set_text(line, roundi((21.0 if line == lines[-1] else 25.0) * s))
	_gap.custom_minimum_size.y = roundf(4.0 * s)
	_row.add_theme_constant_override("separation", roundi(22.0 * s))
	for button: Button in [go, leave_game]:
		button.add_theme_font_size_override("font_size", roundi(27.0 * s))
		button.custom_minimum_size = Vector2(370.0 if button == go else 190.0, 74.0) * s
	_settle()
	queue_redraw()


## Sizes one text, as narrow as its number of rows allows: no word is left alone on a last row.
func _set_text(label: Label, font_size: int) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.custom_minimum_size.x = 0.0
	var wide := _text_rect().size.x
	var narrow := wide * 0.4
	var most := _rows(label, wide)
	for step in 9:
		var middle := (wide + narrow) * 0.5
		if _rows(label, middle) > most: narrow = middle
		else: wide = middle
	label.custom_minimum_size.x = ceilf(wide)
	# A wrapped label's height follows its width: it needs the width before the box asks.
	_rows(label, label.custom_minimum_size.x)


static func _rows(label: Label, width: float) -> int:
	label.size = Vector2(width, 0.0)
	return label.get_line_count()


func _text_rect() -> Rect2:
	var s := _scale()
	return card_rect().grow_individual(-46.0 * s, -26.0 * s, -46.0 * s, -26.0 * s)


## The box back to its place in the card: a box that had to grow never shrinks by itself.
func _settle() -> void:
	var room := _text_rect()
	_box.position = room.position
	_box.size = room.size


func _draw() -> void:
	if backdrop: draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	var card := MENU_STYLE.box(INK, RED, maxi(2, roundi(3.0 * _scale())), roundi(26.0 * _scale()))
	draw_style_box(card, card_rect())


func _reveal() -> void:
	# The first frames after a cold start are long: the badge would already be there.
	for frame in 3:
		await get_tree().process_frame
		if not is_inside_tree(): return
	if MENU_STYLE.still():
		for part: Control in _parts(): part.modulate.a = 1.0
		_open_buttons(); set_process(false); return
	_tween = create_tween()
	_tween.tween_property(badge, "modulate:a", 1.0, 0.4)
	_tween.tween_property(heading, "modulate:a", 1.0, LINE_SECONDS)
	for line: Label in lines: _tween.tween_property(line, "modulate:a", 1.0, LINE_SECONDS)
	_tween.tween_callback(_open_buttons)
	_tween.tween_property(_row, "modulate:a", 1.0, 0.3)
	_tween.tween_callback(set_process.bind(false))


func _open_buttons() -> void:
	revealed = true
	controls = [go, leave_game]
	for button: Button in controls: button.disabled = false
	go.grab_focus()
	_refresh()


## Runs only while something fades (_reveal() and leave()).
func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	if redraw.is_valid(): redraw.call()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_answer(false)


func _answer(adult: bool) -> void:
	if _done or (adult and not revealed): return
	_done = true
	answered.emit(adult)


## Fades the card's contents; the host takes the page away afterwards.
func leave() -> void:
	for button: Button in controls: button.disabled = true
	# Out of the button's own click before the title builds on.
	await get_tree().process_frame
	if MENU_STYLE.still(): return
	set_process(true)
	if _tween != null: _tween.kill()
	_tween = create_tween()
	_tween.tween_property(self if not backdrop else _box, "modulate:a", 0.0, 0.3)
	await _tween.finished
	_refresh()


## Drawn, not a picture: as sharp in a big window as on the headset's panel.
class Badge extends Control:
	const TEXT := "18+"

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var centre := size * 0.5
		var radius := minf(size.x, size.y) * 0.5 - 1.0
		draw_circle(centre, radius, RED, true, -1.0, true)
		draw_circle(centre, radius * 0.87, PAPER, false, radius * 0.05, true)
		var font := READABLE.BOLD
		var font_size := roundi(radius * 0.8)
		var width := font.get_string_size(TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		# The digits stand on the baseline and are about two thirds of the size tall.
		draw_string(font, centre + Vector2(-width * 0.5, font_size * 0.334), TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, PAPER)
