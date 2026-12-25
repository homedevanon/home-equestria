extends RefCounted
## Policy for one kind of appointment in promises.gd. There is no
## independent clock here. A visit remembers a public address, never a
## target handle, cached weather, tool reservation or private owner.
const GROW:=preload("res://world/mechanics/farm/growing.gd")
const VIEW:=preload("res://world/companions/observations.gd")
const INPUT:=preload("res://world/mechanics/stations/station_choices.gd")
const TX:=preload("res://world/companions/transactions.gd")
const ID:="community_garden"
const KIND:="garden"
const READ:=r"\b(?:check(?: on)?|look after|take care of|visit|inspect|tend|water|look at)\b"
const GRANT:=r"\b(?:water(?:ing)?|tend(?:ing)?|look after|take care of)\b"
const TOPIC:=r"\b(?:garden|flower ?beds?|plot|planters?)\b"
const NAMED:=r"\b(?:community|communal|sweet apple acres|shared) (?:garden|flower ?beds?|plot|planters?)\b"
const SPEECH:=r"\b(?:can you|could you|would you|will you|please|mind|i need you to|i want you to|will you be able to)\b"
const INVALID:=r"\b(?:what if|imagine|story|heard|says?|read|told|quote|perhaps|maybe|might|instead of|don't check|do not check|never|can't|not tomorrow|yesterday|another (?:garden|plot)|or (?:the|my|your))\b|[\x22“”\x60]"
const DRY_ONLY:=r"\b(?:if |when )(?:it(?:'s| is| starts)? |there(?:'s| is) )?(?:rain(?:s|ing)?|wet|drizzling)\b"
const NO_WATER:=r"\b(?:don\x27t|do not|skip|avoid|no|without) (?:bother )?(?:with )?water(?:ing)?\b"
var service:Node


func _init(owner:Node)->void:service=owner


static func _has(text:String,rule:String)->bool:return RegEx.create_from_string(rule).search(text)!=null


func yard()->Node3D:
	if not service.allowed("garden") or not service.allowed("stations") or not service.allowed("perception"):return null
	return service.adapters.garden._site()


func request(id:String,line:String,window:String)->Dictionary:
	if not _has(line,TOPIC) or not _has(line,READ) or not _has(line,SPEECH) or _has(line,INVALID):return {}
	var field:=yard()
	if field==null or not field.is_in_group(ID) or field.boxes.size()!=GROW.N:return {}
	var centre:Node3D=field.boxes[1]
	# "My garden" may identify a shared plot both parties are beside.
	# Away from it, require an actual address instead of guessing.
	if not _has(line,NAMED):
		if not VIEW.near(centre,service.actor(id),7.) or not VIEW.near(centre,service.player(),7.):return {}
		if not service.adapters.stations.visible(service.actor(id),{"point":centre.focus_point(),"station":centre}):return {}
	var water:=_has(line,GRANT)
	if _has(line,NO_WATER) and not _has(line,DRY_ONLY):water=false
	if _has(line,r"\b(?:only (?:look|check|inspect)|leave (?:it|the plants|them) alone|no touching|don't touch)\b"):water=false
	return {"scope":KIND,"site":ID,"window":"tomorrow_morning" if window=="" else window,"day":service.day()+1,
		"window_offered":window=="","watering":water,"order":TX.key()}


static func valid(row:Dictionary)->bool:
	return row.get("scope")==KIND and row.get("site")==ID and row.get("watering") is bool and row.get("order") is String and row.order.length()==24 and row.order.is_valid_hex_number(false)


func menu(row:Dictionary)->Dictionary:
	var kinds:=["plant"]
	if row.get("watering")==true:kinds.append_array(["watering_can","water_source"])
	var tools:={"agreed_site":{},"approach":service.schema.approach,"inspect":service.schema.inspect,
		"find":{"kind":kinds,"site":"handle","?where":["available","thirsty","wet","ready","empty"],"?within":Vector2(.25,10.)}}
	if row.get("watering")==true:tools.use={"target":"handle","action":["borrow","fill","water","return_tool"],"?with_item":"handle"}
	return tools


func valid_live(id:String,entry:Dictionary)->bool:
	if not valid(entry) or service.actor(id)==null:return false
	var site:=yard()
	if site==null or not site.is_in_group(entry.site) or site.state().day!=entry.day:return false
	return site.boxes.size()==GROW.N and is_instance_valid(site.boxes[1])


func current(run:RefCounted)->bool:
	var row:Dictionary=service.promises.pending_orders.get(run.id,{})
	return run.origin=="promise" and row.has("order") and run.appointment.get("order")==row.order and service.promises._valid_live(run.id,row)


func contains(run:RefCounted,node:Node3D)->bool:
	if not is_instance_valid(node) or not current(run):return false
	var site:=yard()
	return node==site.pump or node in site.boxes


func resolve(run:RefCounted)->String:
	if not current(run):return ""
	var site:=yard()
	var centre:Node3D=site.boxes[1]
	var front:Vector3=site.stance(centre)
	if not front.is_finite():return ""
	return run.view.issue("site",centre,{"front":front,"at":centre.global_position,"order":run.appointment.order})


func bound(run:RefCounted,info:Dictionary,object:Node3D)->bool:
	if info.is_empty() or info.get("kind")!="site" or info.data.get("order")!=run.appointment.get("order"):return false
	if not contains(run,object):return false
	return info.node==yard().boxes[1] and info.node.global_position.is_equal_approx(info.data.at)


func inspect(run:RefCounted,info:Dictionary)->Dictionary:
	if not run.findings.get("arrived",false) or not bound(run,info,info.node):return {}
	var plot:=yard()
	var actor:Node3D=run.actor
	if not VIEW.near(actor,info.node,3.6):return {}
	var ready:=0
	var thirsty:=0
	var wet:=0
	for bed:Node3D in plot.boxes:
		var row:=INPUT.entry(bed,run.id,"bed_"+str(bed.index))
		if row.is_empty() or not service.adapters.stations.visible(actor,row,4.5):return {}
		if row.facts.thirsty:thirsty+=1
		if row.facts.ready:ready+=1
		if row.facts.wet:wet+=1
	var report:={"kind":"site","type":"garden","owner":"community","count":plot.boxes.size(),
		"thirsty":thirsty>0,"need":thirsty,"wet":wet>0,"ready":ready>0}
	var weather:Variant=plot.rain_observed()
	if weather is bool:report.raining=weather
	run.findings.checked=true
	if not run.findings.has("initial"):run.findings.initial=thirsty
	run.findings.need=thirsty
	run.findings.rain=weather
	run.findings.wet=wet
	return report


# JSON reloads numeric indices as floating point. Array membership
# distinguishes 1 from 1.0, so validate the entire ledger before using
# it or changing the held can. Never truncate a fraction or count a
# duplicate as a second plant.
static func validated_beds(row:Dictionary)->bool:
	var raw:Variant=row.get("watered")
	if not raw is Array or raw.size()>GROW.N:return false
	var result:Array[int]=[]
	for n:Variant in raw:
		if not GROW._integer(n,0,GROW.N-1) or int(n) in result:return false
		result.append(int(n))
	row.watered=result
	return true


func effect(run:RefCounted,records:Dictionary,action:String,index:int)->String:
	if not current(run) or not run.appointment.watering or not run.findings.get("checked",false):return "permission_revoked"
	if action!="water" or index<0 or index>=GROW.N:return "bad_arguments"
	if not records.has("favour_effects"):records.favour_effects={}
	if not records.favour_effects is Dictionary or not records.favour_effects.get(run.id,{}) is Dictionary:return "invalid_receipt"
	var last:Dictionary=records.favour_effects.get(run.id,{})
	if last.get("order")!=run.appointment.order:
		last={"order":run.appointment.order,"site":ID,"day":run.appointment.day,"watered":[]}
		records.favour_effects[run.id]=last
	elif not validated_beds(last) or last.get("day")!=run.appointment.day or last.get("site")!=ID:return "invalid_receipt"
	if index in last.watered:return "already_done"
	last.watered.append(index)
	return ""


func remember(run:RefCounted,outcome:String)->String:
	var events:Variant=service.transfers.records.get("favour_effects",{}).get(run.id,{})
	if not events is Dictionary:return "invalid_receipt"
	var amount:=0
	if events.get("order")==run.appointment.order:
		if not validated_beds(events):return "invalid_receipt"
		amount=events.watered.size()
	var seen:Dictionary=run.findings
	var checked:bool=seen.get("checked",false)
	var status:=outcome
	if status=="done":
		if not checked:status="not_checked"
		elif run.appointment.watering and seen.get("rain")==null:status="weather_unknown"
		elif run.appointment.watering and seen.need!=0 and not seen.rain:status="incomplete"
	var report:={"order":run.appointment.order,"day":run.appointment.day,"site":ID,"checked":checked,"watered":amount,"result":status,
		"missing":seen.get("missing",""),"dry_pump":seen.get("dry_pump",false)}
	if checked:report.merge({"rain":seen.rain,"need":seen.need,"wet":seen.wet})
	var stage:=func(records:Dictionary,_ctx:Dictionary,_bag:RefCounted)->String:
		if not records.has("favour_reports"):records.favour_reports={}
		records.favour_reports[run.id]=report
		return ""
	var result:String=service.transfers.commit(TX.key(),"visit_result",stage)
	return status if result=="" else result


func recall(id:String)->String:
	var row:Variant=service.transfers.records.get("favour_reports",{}).get(id)
	if not row is Dictionary or row.get("site")!=ID or not GROW._integer(row.get("day"),service.day()-3,service.day()):return ""
	if not GROW._integer(row.get("watered"),0,GROW.N):return ""
	var text:="Garden visit, day %d. "%int(row.day)
	if row.get("checked")!=true:text+="Could not check the beds. "
	else:
		if not GROW._integer(row.get("need"),0,GROW.N):return ""
		text+="Checked all %d beds. "%GROW.N
		if row.get("rain")==true:text+="Saw rain. "
		elif row.get("rain")==false:text+="No rain when checked. "
		else:text+="Rain unknown. "
		text+="%d needed water at last look. "%int(row.need)
	if row.watered>0:text+="I watered %d. "%int(row.watered)
	if row.get("missing")=="watering_can":text+="No available can in sight. "
	if row.get("missing")=="water_source":text+="No source in sight. "
	if row.get("dry_pump")==true:text+="Pump unavailable. "
	if row.get("result")!="done":text+="Unfinished."
	return text.strip_edges()
