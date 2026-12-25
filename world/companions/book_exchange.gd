extends RefCounted
## Peer loans retain the original library checkout. Offers are transient.
## The holder, lender and serial live in the existing checkout record.
## A second decision by the recipient is required before a book moves.
const TX:=preload("res://world/companions/transactions.gd")
const NAMES:=preload("res://world/names/names.gd")
const ACTIONS:=["offer_copy","accept_copy","hand_back","collect_return"]
const REACH:=2.1
const OFFER_LIFE:=55.
var service:Node
var offers:={}
var _next:=0.


func _init(owner:Node)->void:
	service=owner


func _copy(holder:String)->Dictionary:
	return service.adapters.reading.copies.loan(holder)


func _loaned(holder:String,lender:String,serial:String)->bool:
	if holder=="" or lender=="" or holder==lender or serial=="":return false
	var loan:=_copy(holder)
	return loan.get("lender")==lender and loan.get("copy")==serial


func near(who:String,other:String)->bool:
	if who==other or other=="" or not service.allowed("reading") or not service.allowed("perception"):return false
	var a:Node3D=service.actor(who)
	var b:Node3D=service.actor(other)
	if not is_instance_valid(a) or not is_instance_valid(b) or not a.is_visible_in_tree() or not b.is_visible_in_tree():return false
	if a.global_position.distance_squared_to(b.global_position)>REACH*REACH or absf(a.global_position.y-b.global_position.y)>.78:return false
	return service.adapters.perception.visible_person(a,{"kind":"pony","node":b})


func _ready(a:String,b:String)->bool:
	if not near(a,b):return false
	for who:String in [a,b]:
		if service.interrupted(who,service.actor(who)) or service.adapters.reading.readers.sessions.has(who):return false
	return true


func _valid_offer(recipient:String)->bool:
	var row:Dictionary=offers.get(recipient,{})
	if row.is_empty() or service.now>=row.until or service.day()!=row.day:return false
	if row.recipient.get_ref()!=service.actor(recipient) or row.actor.get_ref()!=service.actor(row.holder):return false
	var held:=_copy(row.holder)
	return held.get("copy")==row.copy and not held.has("lender") and not held.has("placed") and _copy(recipient).is_empty() and _ready(row.holder,recipient)


func clear_for(id:String)->void:
	offers.erase(id)
	for key:String in offers.keys():
		if offers[key].holder==id:offers.erase(key)


func tick()->void:
	if service.now<_next:return
	_next=service.now+.4
	for key:String in offers.keys():
		if not _valid_offer(key):offers.erase(key)


func _promised(holder:String,lender:String)->bool:
	if not service.allowed("promises") or service.brain.classic:return false
	var row:Dictionary=service.promises.pending_orders.get(holder,{})
	return row.get("scope")=="handoff" and row.get("lender")==lender and service.day()>=row.day and service.day()<row.until_day and _loaned(holder,lender,row.site)


func bind_turn(id:String,t:Dictionary)->void:
	var current:=_copy(id)
	var binding:={"copy":current.get("copy","")}
	if offers.has(id) and _valid_offer(id):binding.offer=offers[id].token
	var claims:={}
	for borrower:String in service.promises.pending_orders:
		if _promised(borrower,id) and near(id,borrower):
			claims[borrower]=service.promises.pending_orders[borrower].order
	if not claims.is_empty():binding.claims=claims
	t.book_request=binding


func menu(id:String)->Dictionary:
	var out:={}
	if not service.allowed("perception"):return out
	var loan:=_copy(id)
	if not loan.is_empty():
		var name:="hand_back" if loan.has("lender") else "offer_copy"
		out[name]=service.schema[name]
	else:
		if offers.has(id) and _valid_offer(id):out.accept_copy=service.schema.accept_copy
		for holder:String in service.promises.pending_orders:
			if _promised(holder,id) and near(id,holder):
				out.collect_return=service.schema.collect_return
				break
	return out


static func _label(person:String)->String:
	return NAMES.display_name(person,person.replace("_"," ").capitalize()).left(55)


func context(id:String)->String:
	if service.brain._collective:return ""
	var loan:=_copy(id)
	if loan.has("lender"):return "This copy is on loan from "+JSON.stringify(_label(str(loan.lender)))+". Return it only to that resident."
	if offers.has(id) and _valid_offer(id):return JSON.stringify(_label(offers[id].holder))+" offered to lend you a book. Acceptance is optional."
	var earlier:Variant=service.transfers.records.get("book_returns",{}).get(id)
	if earlier is Dictionary and earlier.get("to") is String and earlier.get("day")==service.day():
		return "Returned the borrowed copy to "+JSON.stringify(_label(earlier.to))+"."
	return ""


func _transfer(op:Dictionary,holder:String,taker:String,serial:String,lending:bool)->String:
	if not _ready(holder,taker):return "out_of_reach"
	if _copy(holder).has("placed"):return "not_carried"
	if not _copy(taker).is_empty():return "no_space"
	var current:=_copy(holder)
	if current.get("copy")!=serial:return "target_changed"
	if not lending and current.get("lender")!=taker:return "permission_revoked"
	if op.has("handoff"):
		if not op.handoff.valid(service.actor(holder),service.actor(taker),serial):return "target_changed"
		if not op.handoff.arrived:return "in_progress"
	else:
		var display:=preload("res://world/companions/book_handoff.gd").new()
		if display.begin(service,service.actor(holder),service.actor(taker),current):
			op.handoff=display
			op.deadline=service.now+3.
			return "in_progress"
	var change:=func(records:Dictionary,_context:Dictionary,_inventory:RefCounted)->String:
		if not records.get("book_loans") is Dictionary:return "missing_copy"
		var loans:Dictionary=records.book_loans
		if loans.has(taker) or loans.get(holder)!=current or current.get("holder")!=holder:return "target_changed"
		for key:Variant in loans:
			if key!=holder and loans[key] is Dictionary and loans[key].get("copy")==serial:return "ambiguous_item"
		var next:Dictionary=loans[holder]
		if lending:
			if next.has("lender") or not _valid_offer(taker) or offers[taker].holder!=holder:return "permission_revoked"
			next.lender=holder
		else:
			if next.get("lender")!=taker:return "permission_revoked"
			next.erase("lender")
			if not records.has("book_returns"):records.book_returns={}
			records.book_returns[holder]={"copy":serial,"to":taker,"day":service.day()}
		next.holder=taker
		loans.erase(holder)
		loans[taker]=next
		return ""
	var error:String=service.transfers.commit(TX.key(),"lend_book" if lending else "book_return",change)
	if error=="":clear_for(holder)
	return error


func execute(run:RefCounted,op:Dictionary)->String:
	var later:bool=run.origin=="promise" and run.appointment.get("scope")=="handoff"
	if later:
		if op.tool!="hand_back" or not _promised(run.id,run.appointment.lender):return "permission_revoked"
	elif run.origin!="request" or run.directed or run.spoken_group or run.spoken_turn<0 or run.spoken_turn!=service.turn() or run.retries!=0 or run.program.has("save") or run.program.has("on") or service.now-run.spoken_at>OFFER_LIFE:
		return "permission_revoked"
	var whom:Dictionary=run.view.resolve(op.args.pony,"pony")
	if not service.allowed("perception") or not service.adapters.perception.visible_person(run.actor,whom):return "out_of_sight"
	var other:String=service.controls.resident(whom.node)
	if not _ready(run.id,other):return "out_of_reach"
	if service.runs.has(other) or service.glances.has(other) or service._tickets.has(other):return "busy"
	if op.tool=="accept_copy":
		if not _valid_offer(run.id) or offers[run.id].holder!=other or run.book_request.get("offer")!=offers[run.id].token:return "permission_revoked"
		return _transfer(op,other,run.id,offers[run.id].copy,true)
	if op.tool=="collect_return":
		if not _promised(other,run.id) or run.book_request.get("claims",{}).get(other)!=service.promises.pending_orders[other].order:return "permission_revoked"
		return _transfer(op,other,run.id,service.promises.pending_orders[other].site,false)
	var held:Dictionary=run.view.resolve(op.args.item,"loan")
	if not service.adapters.reading.cover.matches(run,held) or held.data.placed:return "not_carried"
	if not later and run.book_request.get("copy")!=held.data.copy:return "target_changed"
	if op.tool=="hand_back":
		if later and (run.appointment.site!=held.data.copy or run.appointment.lender!=other):return "target_changed"
		return _transfer(op,run.id,other,held.data.copy,false)
	if op.tool!="offer_copy" or _copy(run.id).has("lender"):return "permission_revoked"
	if offers.has(other) or not _copy(other).is_empty():return "busy"
	for offer:Dictionary in offers.values():
		if offer.holder==run.id:return "busy"
	offers[other]={"token":TX.key(),"actor":weakref(run.actor),"holder":run.id,"recipient":weakref(whom.node),
		"copy":held.data.copy,"until":service.now+OFFER_LIFE,"day":service.day()}
	return ""


# Event metadata contains only existing person and checkout identities.
# The narrow name match validates a request about this lender. It never
# chooses one among unknown or competing residents.
const PROMPT:=r"^(?:(?:hey|please|can you|would you|will you|could you|would you mind)[, ]+)*(?:give|return|bring|take|hand) (?:this|that|the|your) (?:borrowed |library )?(?:book|copy|volume)(?: back)? to (.+?)[, ]+(?:the )?next time you (?:see|meet|run into|bump into) (?:her|him|them|each other)(?:[, ]+please)?[.?!]*$"
const FRONT:=r"^(?:(?:please|hey)[, ]+)*(?:the )?next time you (?:meet|see|run into) (.+?)[, ]+(?:(?:please|can you|could you|will you)[, ]+)*(?:give|return|bring|take|hand) (?:this|that|the|your) (?:borrowed |library )?(?:book|copy|volume)(?: back)?(?: to (?:her|him|them))?[.?!]*$"
const CANCEL:=r"^(?:(?:please|actually|hey)[, ]+)*(?:(?:cancel|drop|stop|forget|call off) (?:the |that |this )?(?:book return|return of (?:the |that )?book|book errand|book delivery|favour|favor|promise)|(?:don't|do not) (?:return|give back) (?:that |the |this )?book)[.?!]*$"
const DAYS:=7


static func _matches(person:String,word:String)->bool:
	var label:=word.strip_edges().to_lower()
	if label in ["its lender","the lender","the owner","its owner"]:return true
	if label=="" or label.length()>62:return false
	for other:String in NAMES.keys():
		if other!=person and NAMES.kind(other)=="character" and NAMES.display_name(other).to_lower()==label:return false
	return label in [_label(person).to_lower(),person.replace("_"," ").to_lower(),NAMES.default_name(person).to_lower(),NAMES.original_name(person).to_lower()]


func invitation(id:String,speech:String)->Dictionary:
	if not "next time" in speech or not "book" in speech and not "copy" in speech and not "volume" in speech:return {}
	var loan:=_copy(id)
	if not loan.get("lender") is String or loan.lender==id or loan.lender.is_empty():return {}
	var m:=RegEx.create_from_string(PROMPT).search(speech.strip_edges())
	if m==null:m=RegEx.create_from_string(FRONT).search(speech.strip_edges())
	if m==null or not _matches(loan.lender,m.get_string(1)):return {}
	var today:int=service.day()
	return {"scope":"handoff","site":loan.copy,"lender":loan.lender,"window":"next_meeting",
		"day":today,"until_day":today+DAYS,"armed":not near(id,loan.lender),"order":TX.key()}


static func valid(row:Dictionary)->bool:
	if row.get("window")!="next_meeting" or row.get("scope")!="handoff":return false
	if not row.get("armed") is bool or not row.get("lender") is String or row.lender=="" or row.lender.length()>96:return false
	for field:String in ["order","site"]:
		if not row.get(field) is String or row[field].length()!=24 or not row[field].is_valid_hex_number(false):return false
	if not row.get("day") is int and not row.get("day") is float:return false
	return row.get("until_day")==row.day+DAYS


func eligible(id:String,row:Dictionary)->bool:
	if not _loaned(id,row.lender,row.site) or not row.armed or service.day()<row.day or service.day()>=row.until_day:return false
	if not _ready(id,row.lender) or not _copy(row.lender).is_empty():return false
	return not service.runs.has(row.lender) and not service._tickets.has(row.lender)


func partner(run:RefCounted)->String:
	var job:Dictionary=run.appointment
	if run.origin!="promise" or job.get("scope")!="handoff" or not eligible(run.id,job):return ""
	var peer:Node3D=service.actor(job.lender)
	return run.view.issue("pony",peer,{"id":job.lender},_label(job.lender))


func delivered(id:String,job:Dictionary)->bool:
	var last:Variant=service.transfers.records.get("book_returns",{}).get(id)
	return last is Dictionary and last.get("copy")==job.site and last.get("to")==job.lender and not _loaned(id,job.lender,job.site)


func same_copy(id:String,job:Dictionary)->bool:
	return _loaned(id,job.lender,job.site)


func terms()->Dictionary:
	var out:={"meeting_partner":{},"loan_copy":{},"hand_back":service.schema.hand_back,"inspect":service.schema.inspect}
	if service.allowed("keepsakes"):out.take_copy=service.schema.take_copy
	return out


func describe(row:Dictionary)->String:
	return "Agreed to return this specific checkout to "+JSON.stringify(_label(row.lender))+" at your next meeting, before day "+str(int(row.until_day))+"."

