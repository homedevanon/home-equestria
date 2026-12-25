extends RefCounted
## Observe a small set of explicit, independently verifiable conditions
## on a shopping request. This never authors, inserts or retries a step.
const TRIP:=preload("res://world/companions/outing_request.gd")
const AIR:=preload("res://world/characters/locomotion/pony_flight.gd")
const VIEW:=preload("res://world/companions/observations.gd")


static func requirements(before:String,line:String)->Dictionary:
	var result:={}
	if before.begins_with("fly "):result.outbound=true
	if TRIP._has(line,r"\b(?:fly (?:right |straight )?back|fly (?:it|them) back|return by air)\b"):result.inbound=true
	var words:=" "+TRIP._rx(r"[^a-z]+").sub(line," ",true)+" "
	var figures:={}
	for name:String in AIR.SHOW_MOVES+["sonic_rainboom"]:
		var text:=" "+name.replace("_"," ")+" "
		if name=="sonic_rainboom" and " rainboom " in words:text=" rainboom "
		var first:=words.find(text)
		if first<0:continue
		var tail:=words.substr(first+text.length()).strip_edges()
		figures[name]="return" if TRIP._has(tail,r"^(?:on (?:your |the )?(?:way|flight|trip) back|coming back|on (?:your |the )?return)\b") else "either"
	if not figures.is_empty():result.figures=figures
	return result


static func observed(run:RefCounted,prior:Dictionary,answer:Dictionary)->void:
	var order:Dictionary=run.order
	if order.is_empty():return
	if answer.get("status")!="ok":
		if prior.tool in ["buy","give_item"]:order.failure=answer.get("reason","unavailable")
		return
	if prior.tool not in ["fly_to","air_show","trick"]:return
	# Company has already checked the particular flight trip, its landing,
	# and any requested manoeuvres against the locomotion owner's log.
	var back:=false
	var moves:=[]
	if prior.tool=="fly_to":
		if not run.spent:order.last_landing=run.actor.global_position
		elif not order.get("delivered",false):
			back=VIEW.near(run.actor,run.service.player(),12.) or run.actor.global_position.distance_to(order.start)<8.
			if back:order.flown_back=true
		if prior.args.has("via"):moves.append(prior.args.via)
	elif prior.tool=="trick":moves.append(prior.args.move)
	else:moves=prior.args.moves
	for move:Variant in moves:
		if not order.get("requires",{}).get("figures",{}).has(move):continue
		if not order.has("performed"):order.performed={}
		if back or not order.performed.has(move):order.performed[move]="return" if back else "either"


static func outcome(run:RefCounted,result:String)->String:
	var order:Dictionary=run.order
	if order.is_empty() or result not in ["done","left"]:return result
	if not run.spent and not order.get("collect",false):return order.get("failure","not_purchased")
	if not order.get("delivered",false):return order.get("failure","not_delivered")
	var needs:Dictionary=order.get("requires",{})
	if needs.get("outbound",false) and not order.get("flown_out",false):return "missing_outbound_flight"
	if needs.get("inbound",false) and not order.get("flown_back",false):return "missing_return_flight"
	for move:String in needs.get("figures",{}):
		var seen:String=order.get("performed",{}).get(move,"")
		if seen=="" or needs.figures[move]=="return" and seen!="return":return "missing_"+move
	return result


## Use the existing per-observer journal. The short-lived note contains
## only the actor's own witnessed effects and the reason execution ended.
static func remember(run:RefCounted,result:String)->void:
	var row:Dictionary=run.order
	if row.is_empty() or run.waiting_price or not run.service.allowed("perception"):return
	if not is_instance_valid(run.actor) or run.service.actor(run.id)!=run.actor:return
	var paid:bool=run.spent or row.get("collect",false)
	var state:="delivered" if row.get("delivered",false) else ("held_for_player" if paid else "not_purchased")
	var record:={"kind":"transaction","type":row.item,"state":state,"action":result}
	if row.has("paid"):record.price=row.paid
	if paid:record.count=row.share
	run.service.adapters.perception.journal.record(run,{"node":run.actor,"kind":"transaction","data":{}},record)
