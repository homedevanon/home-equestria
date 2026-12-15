extends Control
## One layout for the actual lid and the desktop close-up. Every hit carries
## the store index, including in a filtered view. Only dirty events repaint.
signal dirty
const STYLE := preload("res://world/ui/menu_style.gd")
const NAMES := preload("res://world/names/names.gd")
const CARD := preload("res://world/ui/menu_card.gd")
const ICON := preload("res://world/ui/menu_icon.gd")
const KEYCAP := preload("res://world/ui/action_key.gd")
const CURRENCY := preload("res://world/ui/currency.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const ORDER := preload("res://world/inventory/bag_order.gd")
const HOTBAR := preload("res://world/inventory/wrist_hotbar.gd")
const SIZE := Vector2(1200,712)
const CLOSE := Rect2(1032,30,127,54)
const RECIPES := Rect2(358,30,189,54)
const STORE := Rect2(558,30,231,54)
const TAKE := Rect2(848,458,284,60)
const MOVE := Rect2(848,530,137,56)
const SPLIT := Rect2(995,530,137,56)
const SORT_BAG := Rect2(570,135,111,77)
const UNDO := Rect2(691,135,104,77)
const GRID_ORIGIN := Vector2(40,312)
const CELL := Vector2(95,97)
const TAB_WIDTHS := [88,108,112,117,162,123]
const BITS_WIDTH := 218.
const BITS_FONT_SIZE := 25
var inventory: RefCounted
var order: RefCounted
var selected := -1
var hovered := -1
var message := ""
var carrying := ""
var desktop := false
var tab := 0
var moving := -1
var pinned := false
var hand_slot := -1
var pointer := Vector2.INF
var drag := -1
var _visible := PackedInt32Array()
var _free := 0
var _icons := {}
var _message_colour := STYLE.CORAL
var _message_tween: Tween
var _paint := {}

func _init() -> void:
	size = SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := CARD.new()
	card.inset = 10.
	card.size = SIZE
	card.show_behind_parent = true
	add_child(card)

func flash_message() -> void:
	if _message_tween != null: _message_tween.kill()
	_message_colour = STYLE.CORAL
	if STYLE.still():
		refresh()
		return
	_message_tween = create_tween()
	for pulse in 2:
		_message_tween.tween_method(_flash_colour, STYLE.CORAL, STYLE.CREAM, .22)
		_message_tween.tween_method(_flash_colour, STYLE.CREAM, STYLE.CORAL, .22)
	refresh()

func _flash_colour(colour: Color) -> void:
	_message_colour = colour
	refresh()

func bind(store: RefCounted) -> void:
	if inventory != null and inventory.changed.is_connected(_changed):
		inventory.changed.disconnect(_changed)
	inventory = store
	order = ORDER.new(store)
	if not is_in_group(CATALOG.ICON_CAMERA.GROUP): add_to_group(CATALOG.ICON_CAMERA.GROUP)
	store.changed.connect(_changed)
	_changed()

func _changed() -> void:
	drag = -1
	moving = -1
	_icons.clear()
	_index()
	refresh()

func begin(hand: int) -> void:
	tab = 0
	hand_slot = hand
	order.note = ""
	selected = hand
	hovered = -1
	moving = -1
	drag = -1
	pinned = false
	pointer = Vector2.INF
	_index()
	if not occupied(selected):
		selected = -1
		for i in inventory.slots.size():
			if occupied(i):
				selected = i
				break
	refresh()

func _index() -> void:
	_visible.clear()
	_free = 0
	for i in inventory.slots.size():
		var row: Dictionary = inventory.slots[i]
		if row.is_empty(): _free += 1
		if i < HOTBAR.SLOTS: continue
		if tab==0 or (not row.is_empty() and order.matches(row.id,tab)):
			_visible.append(i)

func filter(value: int) -> void:
	if value < 0 or value >= ORDER.TABS.size(): return
	tab = value
	order.note = ""
	_index()
	pinned = false
	hovered = -1
	drag = -1
	moving = -1
	selected = -1
	for i in _visible:
		if occupied(i):
			selected = i
			break
	if selected < 0:
		for i in HOTBAR.SLOTS:
			if occupied(i) and order.matches(inventory.slots[i].id,tab):
				selected = i
				break
	message = ""
	refresh()

func occupied(i: int) -> bool:
	return inventory != null and i>=0 and i<inventory.slots.size() and not inventory.slots[i].is_empty()

func can_split() -> bool:
	if not occupied(selected) or not inventory.writable: return false
	var row: Dictionary = inventory.slots[selected]
	if row.size()!=2 or row.count<2 or inventory.available(selected)<=0: return false
	for i in range(HOTBAR.SLOTS,inventory.slots.size()):
		if not occupied(i): return true
	return false

func refresh() -> void:
	queue_redraw()
	dirty.emit()

func icon_ready(id: String) -> void:
	if _icons.has(id):
		_icons.erase(id)
		refresh()

func tab_rect(i: int) -> Rect2:
	var x := 40.
	for j in i: x += TAB_WIDTHS[j]+9
	return Rect2(x,248,TAB_WIDTHS[i],50)

func slot_rect(index: int) -> Rect2:
	if index<0: return Rect2()
	if index<HOTBAR.SLOTS: return Rect2(40+index*103,127,94,93)
	var cell := _visible.find(index)
	if cell<0: return Rect2()
	return Rect2(GRID_ORIGIN+Vector2(cell%8,cell/8)*CELL,Vector2(86,87))

func slot_at(point: Vector2) -> int:
	if not point.is_finite(): return -1
	if point.y < GRID_ORIGIN.y:
		for i in HOTBAR.SLOTS:
			if slot_rect(i).has_point(point): return i
		return -1
	var cell := ((point-GRID_ORIGIN)/CELL).floor()
	if cell.x<0 or cell.x>=8 or cell.y<0 or cell.y>=3: return -1
	var at := int(cell.y*8+cell.x)
	if at >= _visible.size(): return -1
	var i := _visible[at]
	return i if slot_rect(i).has_point(point) else -1

func point_at(at: Vector2) -> void:
	if pointer==at: return
	var before := pointer
	pointer = at
	if drag>=0:
		refresh()
		return
	for button: Rect2 in [CLOSE,RECIPES,STORE,TAKE,MOVE,SPLIT,SORT_BAG,UNDO]:
		if button.has_point(before)!=button.has_point(at):
			refresh()
			return
	for i in ORDER.TABS.size():
		var tab_box := tab_rect(i)
		if tab_box.has_point(before)!=tab_box.has_point(at):
			refresh()
			return

func hover(index: int) -> void:
	if hovered==index: return
	hovered = index
	if not pinned and moving < 0 and drag < 0 and occupied(index):
		selected = index
	refresh()

func bits_text() -> String:
	return CURRENCY.amount(inventory.bits if inventory != null else 0)

func _frame(r: Rect2, fill: Color, line := Color.TRANSPARENT, width := 0, radius := 15) -> void:
	var key := [fill,line,width,radius]
	if not _paint.has(key):
		_paint[key] = STYLE.box(fill,line,width,radius,0,0)
	draw_style_box(_paint[key],r)

func _text(value: String, x: float, baseline: float, points: int, ink := STYLE.CREAM, w := -1., face: Font = STYLE.BOLD, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(face,Vector2(x,baseline),NAMES.rename_text(value),align,w,points,ink)

func _glyph(name: String,x: float,y: float,d: float,colour: Color) -> void:
	ICON.paint(get_canvas_item(),Rect2(x,y,d,d),name,colour)

func _icon(id: String, rect: Rect2, alpha := 1.) -> void:
	if not _icons.has(id): _icons[id] = CATALOG.icon(id)
	var image: Texture2D = _icons[id]
	if image != null:
		var s := image.get_size()
		var dim := s*minf(rect.size.x/s.x,rect.size.y/s.y)
		draw_texture_rect(image,Rect2(rect.get_center()-dim*.5,dim),false,Color(1.,1.,1.,alpha))
	else:
		_glyph(ORDER.ICONS[order.category(id)],rect.get_center().x-16,rect.get_center().y-16,32,STYLE.MUTED)

func _button(r: Rect2, label: String, enabled := true, primary := false, symbol := "") -> void:
	var mode := "Primary" if primary else "Button"
	var hover_now := r.has_point(pointer) and drag<0
	var state := "disabled" if not enabled else "hover" if hover_now else "normal"
	draw_style_box(STYLE.theme().get_stylebox(state,mode),r)
	var mid := r.get_center()
	var ink := STYLE.FAINT if not enabled else STYLE.INK if primary else STYLE.CREAM
	if not symbol.is_empty():
		_glyph(symbol,mid.x-13,mid.y-28,26,STYLE.PINK if enabled else STYLE.FAINT)
	_text(label,r.position.x,mid.y+(22 if not symbol.is_empty() else 8),25 if primary else 21,ink,r.size.x,STYLE.BOLD,HORIZONTAL_ALIGNMENT_CENTER)

func _slot(i: int) -> void:
	var r := slot_rect(i)
	var lit := hovered==i or moving==i or drag==i
	var active := i==selected
	var full := occupied(i)
	var colour := STYLE.BUTTER if moving==i or drag==i else STYLE.SKY if i==hand_slot else STYLE.PINK
	var bg := Color(STYLE.INK,.55) if not full else Color(1,1,1,.088)
	if i<HOTBAR.SLOTS: bg = Color(STYLE.PERIWINKLE,.135)
	if active or lit: bg = Color(colour,.235)
	var border := colour if active or lit else Color(STYLE.MUTED,.24 if full else .105)
	_frame(r,bg,border,3 if lit or active else 1,17)
	if full:
		var row: Dictionary = inventory.slots[i]
		var icon_area := r.grow(-8)
		if i<HOTBAR.SLOTS: icon_area.position += Vector2(4,4)
		_icon(row.id,icon_area,.36 if drag==i else 1.)
		if int(row.count)>1:
			var badge := Rect2(r.end.x-37,r.end.y-27,35,25)
			_frame(badge,Color(STYLE.INK,.96),Color(STYLE.MUTED,.24),1,11)
			_text(str(int(row.count)),badge.position.x,badge.position.y+19,18,STYLE.CREAM,badge.size.x,STYLE.BOLD,HORIZONTAL_ALIGNMENT_CENTER)
		if i==hand_slot or inventory.available(i)<int(row.count):
			draw_circle(r.position+Vector2(r.size.x-13,13),11,STYLE.MINT)
			_glyph("check",r.end.x-21,r.position.y+5,16,STYLE.INK)
	elif moving>=0 or drag>=0:
		_glyph("plus",r.get_center().x-11,r.get_center().y-11,22,STYLE.MUTED)
	else:
		draw_circle(r.get_center(),2.6,Color(STYLE.MUTED,.26))
	if i<HOTBAR.SLOTS:
		KEYCAP.draw(self,str(i+1),r.position+Vector2(3,3),25)

func _details() -> void:
	_frame(Rect2(818,99,344,511),Color(STYLE.INK,.54),Color(STYLE.MUTED,.24),1,24)
	var idx := moving if moving>=0 else selected
	var filled := occupied(idx)
	var current := "" if not filled else str(inventory.slots[idx].id)
	var details: Dictionary = CATALOG.definition(current) if filled else {}
	var category := "Belongings"
	if filled:
		category = ORDER.TABS[order.category(current)]
		if idx==hand_slot: category = "In hand"
	var name_text := str(details.get("name","Choose an item" if _free<27 else "Empty briefcase"))
	var description := str(details.get("description","Your quick pockets stay in reach when you close the case." if tab==0 else "Try another category to see more items."))
	var shade := STYLE.MINT if idx==hand_slot and filled else STYLE.PINK
	_text(category,842,140,21,shade,210)
	if filled:
		_text("× "+str(inventory.slots[idx].count),1070,140,22,STYLE.CREAM,64,STYLE.BOLD,HORIZONTAL_ALIGNMENT_RIGHT)
	draw_circle(Vector2(990,218),76,Color(STYLE.LILAC,.11))
	draw_circle(Vector2(990,218),65,Color(STYLE.PERIWINKLE,.09))
	_glyph("sparkle",890,174,24,Color(STYLE.PINK,.85))
	_glyph("sparkle",1069,239,19,Color(STYLE.BUTTER,.86))
	if filled: _icon(current,Rect2(909,137,162,162))
	else: _glyph("archive",953,181,74,STYLE.PERIWINKLE)
	# Reserve two short title lines for long book and commission names.
	var font_size := 26
	# Drawn by hand, so not translated: the display names go in here (world/names/names.gd).
	var title := CURRENCY.text(NAMES.rename_text(name_text))
	if STYLE.BOLD.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,26).x>295.: font_size=22
	var paragraph := TextParagraph.new()
	paragraph.width = 298.
	paragraph.alignment = HORIZONTAL_ALIGNMENT_CENTER
	paragraph.max_lines_visible = 2
	paragraph.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	paragraph.add_string(title,CURRENCY.font(STYLE.BOLD),font_size)
	paragraph.draw(get_canvas_item(),Vector2(841,325-paragraph.get_size().y*.5),STYLE.CREAM)
	var body := TextParagraph.new()
	body.width = 294.
	body.alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.max_lines_visible = 4
	body.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_string(CURRENCY.text(NAMES.rename_text(description)),CURRENCY.font(STYLE.REGULAR),19)
	body.draw(get_canvas_item(),Vector2(843,354),STYLE.MUTED)
	_button(TAKE,"Choose a space" if moving>=0 else "Put away" if hand_slot==idx and filled else "Equip",filled and moving<0 and inventory.writable,true)
	_button(MOVE,"Cancel" if moving>=0 else "Move",filled and inventory.writable)
	_button(SPLIT,"Split",can_split() and moving<0)

func _key(x: float, key: String, label: String) -> float:
	var end := x+KEYCAP.draw(self,key,Vector2(x,640),32)+7
	_text(label,end,664,20,STYLE.MUTED)
	return end+STYLE.BOLD.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,20).x+26

func _footer() -> void:
	draw_line(Vector2(40,622),Vector2(1160,622),Color(STYLE.MUTED,.19),1.)
	if message != "":
		_text(CURRENCY.text(message),42,665,22,_message_colour,1118,CURRENCY.font(STYLE.BOLD))
	elif moving>=0 or drag>=0:
		_text("Choose a destination. A different item will swap places.",42,664,22,STYLE.BUTTER,899)
		if desktop: _key(959,"Esc","Cancel")
	elif not desktop:
		_text("Trigger to equip     ·     Touch to inspect     ·     Grip to take     ·     Release over the tray to store",42,664,22,STYLE.MUTED,1118)
	elif pinned:
		var x := _key(42,"E","Equip")
		x = _key(x,"M","Move")
		x = _key(x,"S","Split")
		x = _key(x,"Shift + 1–5","Set pocket")
		_key(x,"Ctrl + Z","Undo")
	else:
		var x := _key(42,"Click","Equip")
		x = _key(x,"Right click","Inspect")
		x = _key(x,"Drag","Move")
		x = _key(x,"Wheel","Zoom")
		_key(x,"Shift + click","Split")

func _draw() -> void:
	if inventory==null: return
	_glyph("archive",42,39,38,STYLE.PINK)
	_text("My briefcase",94,72,40,STYLE.PINK,252,STYLE.HEADING)
	_button(RECIPES,"Recipes",moving<0 and drag<0)
	var tone := _message_colour if message=="insufficient funds!" else STYLE.BUTTER
	_text(bits_text(),793,66,BITS_FONT_SIZE,tone,BITS_WIDTH,CURRENCY.font(STYLE.BOLD),HORIZONTAL_ALIGNMENT_RIGHT)
	if not carrying.is_empty():
		_button(STORE,"Put away")
		_icon(carrying,Rect2(567,35,45,45))
	_button(CLOSE,"Close" if not desktop else "")
	if desktop:
		KEYCAP.draw(self,"Esc",CLOSE.position+Vector2(7,11),32)
		_text("Close",CLOSE.position.x+60,64,20,STYLE.CREAM)
	_text("Quick pockets",40,111,22,STYLE.CREAM)
	_text("In the tray" if desktop else "Tray & wrist",205,111,18,STYLE.MUTED)
	if not order.note.is_empty():
		_text(order.note,368,111,19,STYLE.MINT,176,STYLE.BOLD,HORIZONTAL_ALIGNMENT_RIGHT)
	_button(SORT_BAG,"Tidy bag",inventory.writable and moving<0,false,"sort")
	_button(UNDO,"Undo",order.can_undo() and moving<0,false,"back")
	for i in HOTBAR.SLOTS: _slot(i)
	for i in ORDER.TABS.size():
		var r := tab_rect(i)
		var chosen := i==tab
		var state := "pressed" if chosen else "hover" if r.has_point(pointer) else "normal"
		draw_style_box(STYLE.theme().get_stylebox(state,"Chip"),r)
		var shade := STYLE.PINK if chosen else STYLE.CREAM if r.has_point(pointer) else STYLE.MUTED
		_glyph(ORDER.ICONS[i],r.position.x+13,r.position.y+13,24,shade)
		_text(ORDER.TABS[i],r.position.x+43,r.position.y+32,20,shade,r.size.x-49)
	for i in _visible: _slot(i)
	if _visible.is_empty():
		_glyph(ORDER.ICONS[tab],393,383,47,STYLE.FAINT)
		_text("No more items in this category",40,474,23,STYLE.MUTED,756,STYLE.REGULAR,HORIZONTAL_ALIGNMENT_CENTER)
	var summary := "%d spaces free"%_free
	if _free==1: summary = "1 space free"
	if _free==0: summary = "Case full"
	_text(summary,610,560,21,STYLE.MUTED,181,STYLE.BOLD,HORIZONTAL_ALIGNMENT_CENTER)
	_details()
	_footer()
	if occupied(drag) and pointer.is_finite():
		var rect := Rect2(pointer-Vector2(42,60),Vector2(84,84))
		_frame(rect,STYLE.DUSK,STYLE.BUTTER,3,18)
		_icon(inventory.slots[drag].id,rect.grow(-6))
