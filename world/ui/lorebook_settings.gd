extends VBoxContainer
## Notes stay in an editor draft until Save library. The imported file and
## all world saves are independent of that library.
const LIB := preload("res://world/ai/lorebooks/library.gd")
const FORMAT := preload("res://world/ai/lorebooks/format.gd")
const STYLE := preload("res://world/ui/menu_style.gd")
const IDS := preload("res://world/names/id_alias.gd")
var page: Control
var controls: Array[Control] = []
var _scroll: ScrollContainer
var _body: VBoxContainer
var _status: Label
var _save: Button
var _dialog: FileDialog
var _size := 18
var draft := {}
var selected := 0
var index := 0
var dirty := false
var _revision := -1
var _confirm := false
var fields := {}
var _topic := ""
var _observer := ""
var _detail: Label
var _search := ""
var _result_list: VBoxContainer
var _showing := false
var _result_start := 0
const PAGE := 12


func setup(host: Control) -> void:
	page=host
	_size=clampi(page.font_size-2,15,22)
	add_theme_constant_override("separation",8)
	_scroll=ScrollContainer.new()
	_scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus=true
	_scroll.get_v_scroll_bar().value_changed.connect(func(_v:float):page._redraw())
	add_child(_scroll)
	_body=VBoxContainer.new()
	_body.add_theme_constant_override("separation",10)
	_body.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	_status=_text(self,"","Muted")
	var line:=_row(self)
	_save=_button(line,"Save library",save)
	_button(line,"Discard changes",_discard)
	hide()


func open() -> void:
	if draft.is_empty() or not dirty: _load()
	show()
	_build()


func _load() -> void:
	draft=LIB.draft()
	_revision=LIB._version
	dirty=false
	_confirm=false
	_status.text="Saved on this computer. Your source files stay unchanged."
	if LIB._read_only: _status.text="Cannot read the library. A backup is shown when available. The original is protected."


func _mark() -> void:
	dirty=true
	_confirm=false
	_save.disabled=LIB._read_only
	_status.text="Unsaved changes"
	page._redraw()


func _discard() -> void:
	if dirty and not _confirm:
		_confirm=true
		_status.text="Press Discard changes again to restore your last saved library."
		return
	_load()
	_build()


func _text(parent: Node, body: String, variation: String = "") -> Label:
	var label := STYLE.label(body,variation,_size+2 if variation=="Subheading" else _size)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label


func _row(parent: Node) -> HBoxContainer:
	var line:=HBoxContainer.new()
	line.add_theme_constant_override("separation",8)
	parent.add_child(line)
	return line


func _button(parent: Node, text: String, action: Callable) -> Button:
	var b: Button=page._button(parent,text,action)
	b.add_theme_font_size_override("font_size",_size)
	b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	controls.append(b)
	return b


func _edit(parent: Node, key: String, hint: String, value: String, change: Callable) -> LineEdit:
	var line:=LineEdit.new()
	line.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	line.text=value
	line.placeholder_text=hint
	line.add_theme_font_size_override("font_size",_size)
	line.custom_minimum_size.y=_size*2.1
	line.text_changed.connect(change)
	line.text_changed.connect(func(_v:String):page._redraw())
	parent.add_child(line)
	fields[key]=line
	controls.append(line)
	return line


func _field(parent: Node, data: Dictionary, key: String, hint: String, words := false) -> LineEdit:
	var old: String = ", ".join(PackedStringArray(data[key])) if words else str(data[key])
	var line := _edit(parent,"book_viewers" if key=="viewers" and data.has("entries") else "book_title" if key=="title" and data.has("entries") else key,hint,old,func(value:String):
		if key in ["order","budget"]:
			data[key]=value.to_int() if value.is_valid_int() else -100001
		elif words: data[key]=Array(value.split(",",false))
		else: data[key]=value
		_mark())
	line.tooltip_text=hint
	return line


func _toggle(parent: Node, data: Dictionary, key: String, text: String) -> Button:
	var b:=_button(parent,text,func():pass)
	b.toggle_mode=true
	b.set_pressed_no_signal(data[key])
	b.toggled.connect(func(on:bool):data[key]=on;_mark())
	return b


func _build() -> void:
	var old:=_scroll.scroll_vertical
	for c: Node in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	controls.clear()
	fields.clear()
	_save.disabled=not dirty or LIB._read_only
	var actions:=_row(_body)
	_toggle(actions,draft,"enabled","Use lore")
	_button(actions,"New book",_new_book)
	if not page.xr: _button(actions,"Import JSON",_browse)
	_button(actions,"Paste JSON",_paste)
	if not draft.books.is_empty():
		_button(actions,"Edit" if _showing else "Search",_toggle_search)
	if _showing and not draft.books.is_empty():
		var search:=_edit(_body,"search","Find an entry by book, title, trigger or text",_search,_query)
		search.text_submitted.connect(func(_v: String):_results(0))
		_result_list=VBoxContainer.new()
		_body.add_child(_result_list)
		_results(_result_start)
		_scroll.set_deferred("scroll_vertical",0)
		if not page.xr and search.is_visible_in_tree(): search.grab_focus()
		return
	var budget:=_row(_body)
	_text(budget,"Approx. token limit (32–600)","Muted")
	_field(budget,draft,"budget","240").max_length=4
	_text(_body,"Enabled facts can be sent to your chosen dialogue model. Matching uses the current line, recent conversation, place and visible ponies. The game’s context limit still applies.","Muted")
	if draft.books.is_empty():
		_text(_body,"Build your first lorebook","Subheading")
		_text(_body,"Write a fact with its trigger words, paste a World Info book or import a JSON character card. No entry becomes active until you save.")
	else:
		selected=clampi(selected,0,draft.books.size()-1)
		var book: Dictionary=draft.books[selected]
		var nav:=_row(_body)
		if draft.books.size()>1: _button(nav,"‹ Book",_book.bind(-1))
		_text(nav,"Book %d of %d" % [selected+1,draft.books.size()],"Subheading")
		if draft.books.size()>1: _button(nav,"Book ›",_book.bind(1))
		var name:=_row(_body)
		_field(name,book,"title","Book title").max_length=80
		_toggle(name,book,"enabled","Book enabled")
		var actions2:=_row(_body)
		_button(actions2,"New entry",_new_entry)
		_button(actions2,"Export copy",_export)
		if not page.xr: _button(actions2,"Folder",_folder)
		_button(actions2,"Remove book",_remove_book)
		var scope:=_row(_body)
		_text(scope,"Who can use this book","Muted")
		var world:=_world()
		if not world.is_empty() or not book.world.is_empty():
			_button(scope,"All worlds" if book.world.is_empty() else "World · "+str(book.world).left(17),_scope)
		_field(scope,book,"viewers","All ponies, or enter pony IDs separated by commas",true)
		if not book.entries.is_empty():
			index=clampi(index,0,book.entries.size()-1)
			_entry(book)
		else:
			_text(_body,"Add an entry to give this book a trigger and a fact.","Muted")
		_text(_body,"Try a conversation locally","Subheading")
		var test:=_row(_body)
		_edit(test,"observer","Speaker ID",_observer,func(v:String):_observer=v)
		_edit(test,"query","Sample line",_topic,func(v:String):_topic=v)
		_button(test,"Preview",preview)
		_detail=_text(_body,"No model call. Preview includes only your enabled books.","Muted")
	for button: Control in _save.get_parent().get_children(): controls.append(button)
	_scroll.set_deferred("scroll_vertical",old)
	page._redraw()


func _entry(book: Dictionary) -> void:
	var e:Dictionary=book.entries[index]
	_body.add_child(HSeparator.new())
	var row:=_row(_body)
	if book.entries.size()>1: _button(row,"‹ Entry",_entry_step.bind(-1))
	_text(row,"Entry %d of %d" % [index+1,book.entries.size()],"Subheading")
	if book.entries.size()>1: _button(row,"Entry ›",_entry_step.bind(1))
	_button(row,"Remove entry",_remove_entry)
	var titles:=_row(_body)
	_field(titles,e,"title","Entry name").max_length=80
	_toggle(titles,e,"enabled","Entry enabled")
	_toggle(titles,e,"constant","Always include")
	var triggers:=_row(_body)
	_text(triggers,"Trigger words","Muted")
	_field(triggers,e,"keys","Words or phrases, separated by commas",true)
	var sec:=_row(_body)
	var logic:=["Any of","Not all","None of","All of"]
	_button(sec,logic[FORMAT.LOGIC.find(e.logic)]+" ›",_logic)
	_field(sec,e,"secondary","Optional secondary keys",true)
	var content:=TextEdit.new()
	content.text=e.text
	content.placeholder_text="Background fact for the speaker"
	content.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	content.custom_minimum_size.y=_size*6
	content.add_theme_font_size_override("font_size",_size)
	content.text_changed.connect(func():e.text=content.text;_mark())
	_body.add_child(content)
	fields.content=content
	controls.append(content)
	var opts:=_row(_body)
	_toggle(opts,e,"exact","Whole words")
	_toggle(opts,e,"case","Match case")
	_text(opts,"Priority","Muted")
	_field(opts,e,"order","100").max_length=7
	var readers:=_row(_body)
	_text(readers,"Restrict this entry","Muted")
	_field(readers,e,"viewers","Optional pony IDs",true)


func _toggle_search() -> void:
	_showing=not _showing
	_build()


func _query(value: String) -> void:
	_search=value
	_results(0)


func _results(start: int) -> void:
	for item: Node in _result_list.get_children():
		_result_list.remove_child(item)
		item.queue_free()
	var keep := controls.find(fields.search)
	controls.resize(keep+1)
	var words := _search.strip_edges().to_lower().split(" ",false)
	var matches := []
	for b in draft.books.size():
		var book: Dictionary=draft.books[b]
		for j in book.entries.size():
			var e:Dictionary=book.entries[j]
			var haystack:=str(book.title," ",e.title," ",", ".join(e.keys)," ",", ".join(e.secondary)," ",e.text).to_lower()
			if words.is_empty() or Array(words).all(func(w:String):return w in haystack):
				matches.append([b,j])
	_result_start=clampi(start,0,maxi(0,matches.size()-1))
	var end:=mini(matches.size(),_result_start+PAGE)
	var nav:=_row(_result_list)
	_button(nav,"Previous",_results.bind(maxi(0,start-PAGE))).disabled=_result_start==0
	_text(nav,"%d–%d of %d" % [_result_start+1,end,matches.size()] if end else "No matches","Muted")
	_button(nav,"Next",_results.bind(end)).disabled=end>=matches.size()
	for at in range(_result_start,end):
		var m: Array=matches[at]
		var book: Dictionary=draft.books[m[0]]
		var e: Dictionary=book.entries[m[1]]
		var caption: String=str(book.title).left(30)+"    ·    "+str(e.title).left(48)
		if not e.enabled or not book.enabled: caption="Off    "+caption
		var b:=_button(_result_list,caption,_select.bind(m[0],m[1]))
		b.clip_text=true
		b.alignment=HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text=e.text.left(240)
	for button: Control in _save.get_parent().get_children(): controls.append(button)
	page._redraw()


func _select(b: int, e: int) -> void:
	selected=b
	index=e
	_showing=false
	_build()
	_scroll.set_deferred("scroll_vertical",0)


func _world() -> String:
	var scene:=get_tree().current_scene
	var context: Node=scene.get("world_context") if is_instance_valid(scene) else null
	return str(context.world_id) if is_instance_valid(context) else ""


func _scope() -> void:
	var book: Dictionary=draft.books[selected]
	book.world="" if not book.world.is_empty() else _world()
	_mark();_build()


func _book(direction: int) -> void:
	selected=posmod(selected+direction,draft.books.size())
	index=0
	_build()


func _entry_step(direction: int) -> void:
	index=posmod(index+direction,draft.books[selected].entries.size())
	_build()


func _logic() -> void:
	var e:Dictionary=draft.books[selected].entries[index]
	e.logic=FORMAT.LOGIC[(FORMAT.LOGIC.find(e.logic)+1)%FORMAT.LOGIC.size()]
	_mark();_build()


func _new_book() -> void:
	_showing=false
	draft.books.append({"title":"New lorebook","entries":[FORMAT.blank()],"enabled":true,"world":"","viewers":[]})
	selected=draft.books.size()-1
	index=0
	_mark();_build()


func _new_entry() -> void:
	var entries: Array=draft.books[selected].entries
	entries.append(FORMAT.blank())
	index=entries.size()-1
	_mark();_build()


func _remove_book() -> void:
	draft.books.remove_at(selected)
	index=0
	_mark();_build()
	_status.text="Book removed from draft. Save to apply or discard to undo."


func _remove_entry() -> void:
	draft.books[selected].entries.remove_at(index)
	_mark();_build()
	_status.text="Entry removed from draft. Save to apply or discard to undo."


func _folder() -> void:
	var folder:=ProjectSettings.globalize_path(LIB.ROOT)
	if DirAccess.make_dir_recursive_absolute(folder)==OK: OS.shell_open(folder)


func _browse() -> void:
	if not is_instance_valid(_dialog):
		_dialog=FileDialog.new()
		_dialog.title="Import lorebook"
		_dialog.access=FileDialog.ACCESS_FILESYSTEM
		_dialog.file_mode=FileDialog.FILE_MODE_OPEN_FILE
		_dialog.filters=PackedStringArray(["*.json ; World Info or character book"])
		_dialog.use_native_dialog=true
		_dialog.file_selected.connect(import_book)
		_dialog.process_mode=Node.PROCESS_MODE_ALWAYS
		add_child(_dialog)
	_dialog.popup_centered_ratio(.8)


func _paste() -> void:
	_import(FORMAT.parse(DisplayServer.clipboard_get()))


func import_book(path: String) -> void:
	_import(FORMAT.read_book(path))


func _import(result: Dictionary) -> void:
	if result.has("error"):
		_status.text=result.error
		return
	if draft.books.has(result.book):
		_status.text="This book is already in your library."
		return
	_showing=false
	draft.books.append(result.book)
	selected=draft.books.size()-1
	index=0
	_mark();_build()
	_status.text="Imported %d entries · %d skipped. Review and save to activate." % [result.book.entries.size(),result.skipped]


func _checked() -> Dictionary:
	var copy: Dictionary=draft.duplicate(true)
	if copy.budget<32 or copy.budget>600:
		_status.text="Enter a token limit between 32 and 600."
		return {}
	for b in copy.books.size():
		var book: Dictionary=copy.books[b]
		book.title=book.title.strip_edges()
		book.viewers=FORMAT.words(book.viewers,true)
		if book.title.is_empty() or "!" in book.viewers:
			_status.text="Check the name and pony IDs in book %d." % [b+1]
			return {}
		for i in book.entries.size():
			var e: Dictionary=book.entries[i]
			var row:=FORMAT.entry(e)
			if row.is_empty() or e.order < -100000 or e.order > 100000:
				_status.text="Check text, keys, priority and pony IDs in book %d, entry %d." % [b+1,i+1]
				return {}
			book.entries[i]=row
	return copy


func save() -> void:
	var checked:=_checked()
	if checked.is_empty(): return
	var error:=LIB.commit(checked,_revision)
	if not error.is_empty():
		_status.text=error
		return
	_load()
	_build()
	_status.text="Library saved. Changes apply from the next conversation."


func preview() -> void:
	var checked:=_checked()
	if checked.is_empty(): return
	var speaker:=IDS.canon_id(_observer.strip_edges().to_lower().replace(" ","_"))
	var rows:=LIB.select(checked,_world(),speaker,_topic+" "+speaker,[],1200)
	var lines:=PackedStringArray()
	for r in rows:
		var book: Dictionary=checked.books[r.book]
		lines.append("%s · %s\n%s" % [book.title,book.entries[r.entry].title,r.line])
	_detail.text="\n\n".join(lines) if not lines.is_empty() else "No matching entries."
	page._redraw()


func _export() -> void:
	var checked:=_checked()
	if checked.is_empty(): return
	var path:=LIB.ROOT.path_join("exports").path_join("book-"+LIB.SAVE.stamp()+"-"+str(Time.get_ticks_usec())+".json")
	if FileAccess.file_exists(path) or LIB.SAVE.write(path,FORMAT.external(checked.books[selected]),FORMAT.FILE_BYTES)!=OK:
		_status.text="Couldn’t export this book."
		return
	_status.text="Exported a JSON copy. Open Folder and look in exports."
