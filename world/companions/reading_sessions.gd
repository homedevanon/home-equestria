extends RefCounted
## A loan owns the item. A reading session owns only the open presentation,
## page-turn permission and witnessed passages. No inventory token here.
const BOOK := preload("res://world/books/book_item.gd")
const LIB := preload("res://world/books/book_library.gd")
const VM := preload("res://world/companions/program.gd")
const VIEW := preload("res://world/companions/observations.gd")
const DELAY := 1.2
const ANSWER:=preload("res://world/relationships/relationship_intent.gd")
const NAMES:=preload("res://world/names/names.gd")
const LIMIT := 32
var service: Node
var copies: RefCounted
var sessions := {}
var marks := {}

func _init(owner: Node, stock: RefCounted) -> void:
	service = owner
	copies = stock

func held() -> Node3D:
	var ui: Node = service.game.get("inventory")
	if ui==null or not ui.get("held") is Dictionary: return null
	var chosen: Node3D
	for item in ui.held.values():
		if not is_instance_valid(item): continue
		var book: Node = item.get_node_or_null("BookItem")
		if not book is BOOK or book.is_scroll or book._book_id<0: continue
		if chosen!=null: return null
		chosen = book
	return chosen

## A shared book is one particular opening of a particular copy. These
## observations live only in the active conversation and are never saved.
func shared_source(id:String)->Dictionary:
	var book:=held()
	var pony:Node3D=service.actor(id)
	if book==null or not book.opened or not VIEW.near(pony,service.player(),3.5):return {}
	return {"book":weakref(book),"item":book.item_id,"opening":book.opening}


func same_source(id:String,stamp:Dictionary)->bool:
	var book:=held()
	return book!=null and book.opened and stamp.get("book") is WeakRef and stamp.book.get_ref()==book and stamp.get("item")==book.item_id and stamp.get("opening")==book.opening and VIEW.near(service.actor(id),service.player(),3.5)


## Only the player's addressed request can lend the current page. Never
## accept a quotation, a companion's words, an OOC direction or a retry.
func page_request(id:String,words:String)->Dictionary:
	var row:Dictionary=sessions.get(id,{})
	if not row.get("shared",false) or not row.seen or row.turn!="" or not service.agreed(id,"reading"):return {}
	var book:=held()
	if book==null or not book.printed() or row.source.get_ref()!=book:return {}
	var text:=ANSWER.normalize(words,NAMES.display_name(id,id))
	text=text.trim_suffix(", please").trim_suffix(" please").trim_prefix("please ")
	var start:="^(?:(?:can|could|would|will) you (?:please )?)?"
	var direction:=""
	if ANSWER.matches(text,start+"(?:turn (?:the |this |one )?page(?: for me)?|(?:go|turn|flip) to the next page|next page)$"):direction="next"
	elif ANSWER.matches(text,start+"(?:(?:turn|flip) (?:the |one )?page back|(?:go|turn|flip) back (?:a|one) page|(?:go|turn|flip) to the previous page|previous page)$"):direction="back"
	if direction=="":return {}
	var stamp:=shared_source(id)
	if stamp.is_empty():return {}
	stamp.page=book.page
	stamp.mark=book._mark.duplicate(true)
	stamp.direction=direction
	stamp.agreement=service.members[id].agreement
	stamp.turn=service.turn()
	return stamp


func mark_for(id: String, item: String, reader := "shared") -> Dictionary:
	return marks.get(id,{}).get(item,{}).get(reader,{}).duplicate(true)

func _save_mark(id: String, item: String, reader: String, anchor: Dictionary) -> void:
	if anchor.is_empty() or not VM.number(anchor.get("page"),0,10000000): return
	var mark := {"page":int(anchor.page)}
	if VM.number(anchor.get("chapter"),0,100000) and VM.number(anchor.get("at"),0,1):
		mark.chapter = int(anchor.chapter)
		mark.at = float(anchor.at)
	if not marks.has(id): marks[id] = {}
	var library: Dictionary = marks[id]
	if not library.has(item):
		if library.size()>=LIMIT: library.erase(library.keys()[0])
		library[item] = {}
	library[item][reader] = mark

func _gaze(pony: Node3D, book: Node3D) -> void:
	if is_instance_valid(pony) and pony.has_method("set_action_gaze"): pony.set_action_gaze(book)

func _open_copy(pony: Node3D, item: String, anchor: Dictionary, projection: bool) -> Node3D:
	var book := BOOK.new()
	book.name = "ReadingView" if projection else "BorrowedBook"
	book.item_id = item
	var size := float(pony.get("body_scale")) if pony.get("body_scale")!=null else 1.
	var seated := pony.has_meta("seated") or pony.has_meta("express_passenger")
	book.position = Vector3(.08,.59 if seated else .63,-.62)*size
	book.rotation.x = .59
	book.scale = Vector3.ONE*clampf(size,.72,1.15)
	pony.add_child(book)
	if not book.open_book(anchor,false):
		book.queue_free()
		return null
	if projection:
		book.set_meta("reading_projection",true)
		for mesh in book.find_children("*","GeometryInstance3D",true,false): mesh.transparency = .16
	return book

func _magic(pony: Node3D) -> bool:
	var identity: Variant = pony.get("identity")
	return is_instance_valid(identity) and identity.has_method("has_horn") and identity.has_horn()

func begin(id: String, shared: bool, resume := false) -> String:
	var pony: Node3D = service.actor(id)
	if pony==null: return "unloaded_actor"
	var loan: Dictionary = copies.loan(id)
	var book: Node3D = held() if shared else null
	if shared:
		if not service.agreed(id,"reading"): return "permission_revoked"
		if book==null or not book.opened: return "missing_copy"
		if not VIEW.near(pony,service.player(),3.5): return "out_of_reach"
		if not same_source(id,service.members[id].get("reading_source",{})):return "permission_revoked"
		for key in sessions:
			if key!=id and sessions[key].shared and sessions[key].source.get_ref()==book: return "busy"
	elif loan.is_empty() or loan.has("placed"): return "missing_copy"
	var item: String = book.item_id if shared else loan.item
	var anchor := mark_for(id,item,"shared" if shared else "pony")
	if shared and resume and not anchor.is_empty() and not book.show_passage(anchor): return "busy"
	if shared: anchor = book._mark.duplicate(true)
	end(id,not shared)
	var display: Node3D
	var owns: bool = loan.get("item")==item and not loan.has("placed")
	if owns or (shared and _magic(pony)):
		display = _open_copy(pony,item,anchor,not owns)
		if display==null: return "missing_copy"
	if not shared: book = display
	var row := {"shared":shared,"item":item,"actor":weakref(pony),"source":weakref(book),"turn":"",
		"step_at":service.now,"page":-1,"seen":false,"since":service.now,"next":service.now+18.}
	if shared:row.opening=book.opening
	if display!=null: row.display = weakref(display)
	if owns: row.loan = loan.copy
	sessions[id] = row
	_gaze(pony,display if display!=null else book)
	service.trace(id,"read","opened")
	if shared: service.hint.emit(id,"Reading together · You turn the pages")
	return ""

func end(id: String, release_permission:=true) -> void:
	var row: Dictionary = sessions.get(id,{})
	if row.is_empty(): return
	sessions.erase(id)
	var book: Node3D = row.source.get_ref()
	if book!=null: book.page_control("")
	_gaze(row.actor.get_ref(),null)
	if row.has("display"):
		var view: Node3D = row.display.get_ref()
		if view!=null:
			view.hide()
			view.queue_free()
	if release_permission and row.shared:service.end_scope(id,"reading")
	service.trace(id,"read","closed")

func delegate(id: String) -> bool:
	var row: Dictionary = sessions.get(id,{})
	if not row.get("shared",false) or not service.agreed(id,"reading"): return false
	var book: Node3D = row.source.get_ref()
	if book==null or book!=held() or not book.opened: return false
	if row.turn=="":
		row.turn = id
		row.next = service.now+3.
	else: row.turn = ""
	book.page_control(row.turn)
	service.hint.emit(id,"I'll turn one page" if row.turn==id else "You turn the pages")
	return true

func pass_back(id: String) -> bool:
	var row: Dictionary = sessions.get(id,{})
	if not row.get("shared",false): return false
	return row.turn=="" or delegate(id)

func turn(id: String, direction: int, permission:={}) -> String:
	var row: Dictionary = sessions.get(id,{})
	if row.is_empty(): return "missing_copy"
	var book: Node3D = row.source.get_ref()
	if book==null or not book.opened: return "missing_copy"
	if row.shared:
		if not service.agreed(id,"reading") or book!=held() or row.opening!=book.opening:return "permission_revoked"
		if row.turn!=id:
			if row.turn!="" or permission.get("direction")!=("next" if direction>0 else "back") or not same_source(id,permission):return "permission_revoked"
			if permission.get("page")!=book.page or permission.get("mark")!=book._mark or permission.get("turn")!=service.turn() or permission.get("agreement")!=service.members[id].agreement:return "target_changed"
	if not row.seen or not book.printed(): return "busy"
	if not book.turn(direction,row.turn): return "end_of_book"
	if row.shared: pass_back(id)
	row.seen = false
	row.next = service.now+18.
	return ""

func _unobstructed(a: Node3D, b: Node3D) -> bool:
	var eye := a.global_position+Vector3.UP*.82
	return a.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye,b.global_position,1)).is_empty()

func _witness(id: String, row: Dictionary, pony: Node3D, book: Node3D, now: float) -> void:
	if row.page!=book.page or row.get("anchor",{})!=book._mark:
		row.page = book.page
		row.anchor = book._mark.duplicate(true)
		row.seen = false
		row.step_at = now
	var view: Node3D = row.display.get_ref() if row.has("display") else book
	if view==null or not book.printed():
		row.step_at = now
		return
	if view!=book and view._mark!=book._mark:
		view.show_passage(book._mark)
		row.step_at = now
		return
	if not view.printed() or not _unobstructed(pony,view):
		row.step_at = now
		return
	if row.shared:
		var camera: Node3D = service.player()
		if not VIEW.near(camera,book,2.) or camera is Camera3D and not camera.is_position_in_frustum(book.global_position):
			row.step_at = now
			return
		if view==book and book.global_basis.y.dot(pony.global_position+Vector3.UP*.86-book.global_position)<-.08:
			row.step_at = now
			return
	if row.seen or now-row.step_at<DELAY: return
	var anchor: Dictionary = book.passage_mark()
	if anchor.is_empty(): return
	_save_mark(id,row.item,"pony",anchor)
	if row.shared:
		_save_mark(id,row.item,"shared",anchor)
		_save_mark(id,row.item,"player",anchor)
	row.seen = true
	service.trace(id,"read","witnessed" if row.shared else "read_alone")

func tick(now: float) -> void:
	for id in sessions.keys():
		var row: Dictionary = sessions[id]
		var pony: Node3D = row.actor.get_ref()
		var book: Node3D = row.source.get_ref()
		if pony==null or pony!=service.actor(id) or book==null or not book.opened or service.interrupted(id,pony):
			end(id)
			continue
		if row.has("loan") and copies.loan(id).get("copy")!=row.loan:
			end(id)
			continue
		if row.shared and (not service.agreed(id,"reading") or book!=held() or row.opening!=book.opening or not VIEW.near(pony,service.player(),3.5)):
			end(id)
			continue
		if now-row.since>600.:
			end(id)
			continue
		_witness(id,row,pony,book,now)
		if now<row.next or not row.seen: continue
		if row.shared and row.turn!=id: continue
		var result := turn(id,1)
		if result=="end_of_book":
			if not row.shared: end(id)
			else: pass_back(id)

func glimpse(id: String) -> String:
	var row: Dictionary = sessions.get(id,{})
	if row.is_empty() or not row.seen: return ""
	var book: Node3D = row.source.get_ref()
	if book==null or not book.printed() or book.page!=row.page: return ""
	return book._typesetter.passage(book._book_id,book.page,96)

func restore(raw: Dictionary) -> void:
	for id in sessions.keys(): end(id)
	marks.clear()
	if not raw.get("passages") is Dictionary: return
	for who in raw.passages:
		if not who is String or who.length()>96 or not raw.passages[who] is Dictionary: continue
		var id := preload("res://world/names/id_alias.gd").canon_id(who)
		for item in raw.passages[who]:
			if not item is String or LIB.id_of(item)<0 or not raw.passages[who][item] is Dictionary: continue
			for reader in ["shared","player","pony"]:
				var mark: Variant = raw.passages[who][item].get(reader)
				if mark is Dictionary: _save_mark(id,item,reader,mark)
