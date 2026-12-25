extends RefCounted
## The game can resolve prices, but cannot supply agreement. A pending
## quote lives in the same offer slot as any other spoken invitation. Its
## runner, including movement, waits for a fresh, individual player answer.
## A speaker who asks first can instead leave just a transient price offer.
const TRIP:=preload("res://world/companions/outing_request.gd")
const VIEW:=preload("res://world/companions/observations.gd")
const PRICE:=preload("res://world/companions/spoken_price.gd")
const OK:=r"(?:yes|sure|yeah|yep|okay|ok|go ahead|sounds good|that works|please do|absolutely|alright|all right)"
const APPROVE:=r"^(?:"+OK+r"(?:,? )?)?(?:(?:spend|you can spend|you may spend) )?(?:up to |at most )?([1-9][0-9]{0,3}) bits?(?: total)?(?:,? please| is fine| is okay)?[.!]*$"


static func has_op(body:Variant,tool:String,depth:=0)->bool:
	if depth>18:return false
	if body is Array:
		for part:Variant in body:
			if has_op(part,tool,depth+1):return true
	elif body is Dictionary:
		if body.get("tool")==tool:return true
		for key:Variant in body:
			if key!="args" and has_op(body[key],tool,depth+1):return true
	return false


## A seller can ask before writing a plan. Nothing executable is held
## for later in that case, including any unused local position marks.
static func proposal_only(doc:Dictionary)->bool:
	for step:Dictionary in doc.get("steps",[]):
		if step.has("fail"):return false
		if step.get("return") in ["ask","done"]:continue
		if step.get("tool")!="mark_position":return false
	return true


static func question(doc:Dictionary,t:Dictionary,speech:String)->bool:
	if not t.has("order") or t.order.limit>0 or t.order.get("collect",false):return false
	if doc.has("save") or doc.has("once") or doc.has("on") or doc.has("preview"):return false
	if not has_op(doc.get("steps",[]),"buy") and not proposal_only(doc):return false
	return PRICE.asks(speech,t.order.estimate)


## Do not ask the player to authorize a paid delivery that the program
## has no means of completing. Live effects must still be verified after
## branches, failures and stops.
static func lacks_transfer(t:Dictionary,program:Dictionary)->bool:
	if not t.has("order") or t.order.get("collect",false):return false
	var body:Variant=program.get("steps",[])
	return has_op(body,"buy") and not has_op(body,"give_item")


static func validate(t:Dictionary,program:Dictionary)->String:
	if not t.has("order"):return ""
	if t.origin!="request" or t.get("spoken_group",true) or t.get("spoken_turn",-1)!=t.turn or t.retries!=0:return "permission_revoked"
	if program.has("save") or program.has("once") or program.has("on") or not t.get("block_proposals",{}).is_empty():return "one_shot_only"
	if t.order.get("collect",false):
		if t.get("direction",false) or has_op(program.steps,"buy"):return "permission_revoked"
		return ""
	if lacks_transfer(t,program):return "missing_handoff"
	if t.get("direction",false) and t.order.limit!=0:return "permission_revoked"
	if t.order.limit>0 and t.order.estimate>t.order.limit:return "over_budget"
	return ""


static func _present(service:Node,t:Dictionary,order:Dictionary,key:int,needs_plan:bool)->String:
	var id:String=t.id
	var offer:={"key":key,"scope":"purchase","from_player":false,"actor":t.actor,
		"expires":service.now+60.,"nonce":t.nonce,"priced":t.get("price_question",false),
		"receipt":order.receipt,"limit":order.estimate,"viewer":weakref(service.player())}
	if needs_plan:
		offer.rev=t.rev
		offer.epoch=t.epoch
		offer.request=order.duplicate(true)
	service.offers[id]=offer
	service.speech.heard(id,key,false)
	if not offer.has("heard"):
		service.offers.erase(id)
		return ""
	var line:="%d × %s · %d bits total from my purse"%[order.amount,str(order.item).replace("_"," "),order.estimate]
	service.hint.emit(id,line+" · Say “Up to %d bits total” or “No”"%order.estimate)
	service.trace(id,"purchase","awaiting_price_confirmation")
	return line


static func propose_price(service:Node,t:Dictionary,plan:Dictionary)->bool:
	if not service.fresh(t) or not proposal_only(plan) or not validate(t,plan).is_empty():return false
	if service.runs.has(t.id) or service.offers.has(t.id) or service.glances.has(t.id):return false
	if not present_together(service,t.id,t.actor.get_ref(),t.get("customer")):return false
	service._serial+=1
	return _present(service,t,t.order,service._serial,true)!=""


static func hold(service:Node,run:RefCounted,t:Dictionary)->void:
	if run.order.is_empty() or run.order.limit>0 or not has_op(run.program.steps,"buy"):return
	service._serial+=1
	run.invitation=service._serial
	run.waiting_price=true
	var line:=_present(service,t,run.order,run.invitation,false)
	if line=="":run._finish("permission_revoked")
	else:run._debug("Purchase","Waiting for spoken approval · "+line)


## Authority ends if the conversation breaks, even when the same
## listener comes back before the absolute timeout.
static func present_together(service:Node,id:String,pony:Node3D,viewer:WeakRef)->bool:
	return is_instance_valid(pony) and viewer!=null and viewer.get_ref()==service.player() \
		and service.allowed("kitchen") and service.allowed("stations") and service.awake() \
		and not service.interrupted(id,pony) and VIEW.near(pony,service.player(),6.)


static func pending(service:Node,id:String,offer:Dictionary)->bool:
	return service.turn()==offer.get("heard") and service.epoch==offer.epoch and service.revision(id)==offer.rev \
		and not service.runs.has(id) and present_together(service,id,offer.actor.get_ref(),offer.viewer)


static func reply(service:Node,id:String,offer:Dictionary,words:String,group:bool)->String:
	var run:RefCounted=service.runs.get(id)
	var planning:=offer.has("request")
	if not planning and (run==null or not run.waiting_price or offer.key!=run.invitation or offer.nonce!=run.nonce):return ""
	var pony:Node3D=offer.actor.get_ref()
	var current:bool=service.actor(id)==pony and present_together(service,id,pony,offer.viewer)
	if planning:
		current=current and run==null and service.epoch==offer.epoch and service.revision(id)==offer.rev
	else:current=current and run.matches() and run.actor==pony
	var scope:Dictionary=offer.request if planning else run.order
	var text:=words.to_lower().replace("’","'").strip_edges()
	var addressed:=TRIP._label(text,id)
	if not addressed.is_empty():text=addressed
	# Price words matter. The generic yes/no grammar cannot reduce "yes,
	# but only 3 bits" to a yes at the previously proposed, larger price.
	var amount:=TRIP._rx(APPROVE).search(PRICE.normalize(text))
	var exact:bool=amount!=null and int(amount.get_string(1))==offer.limit
	var assent:bool=offer.priced and TRIP._has(text,"^"+OK+r"(?:,? please|,? go ahead)?[.!]*$")
	var eligible:bool=not group and current and service.turn()==int(offer.heard)+1 and service.now<offer.expires \
		and scope.receipt==offer.receipt and offer.limit==scope.estimate
	service.offers.erase(id)
	if eligible and (exact or assent):
		if planning:
			service.trace(id,"purchase","budget_approved_for_next_reply")
			return "plan_order"
		run.order.limit=offer.limit
		run.spoken_turn=service.turn()
		run.spoken_at=service.now
		run.waiting_price=false
		run.asked_aloud=false
		run.invitation=0
		service.trace(id,"purchase","approved")
		run._debug("Purchase","Approved · %d bits total"%offer.limit)
		return "accepted"
	if not planning:run._finish("declined" if eligible else "permission_revoked")
	return "declined" if eligible and TRIP._has(text,r"^(?:no|nope|not now|cancel|later|never mind)\b") else ""


static func waiting(service:Node,run:RefCounted)->bool:
	if not run.waiting_price:return false
	var offer:Dictionary=service.offers.get(run.id,{})
	if offer.get("key")!=run.invitation or offer.get("nonce")!=run.nonce or service.turn()!=offer.get("heard") or not present_together(service,run.id,run.actor,offer.viewer):
		run._finish("permission_revoked")
	return true
