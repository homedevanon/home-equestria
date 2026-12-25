extends RefCounted
## Short-lived observations. Never serialize a scene reference or reveal
## another observer's findings. The notebook is a cache of what was seen,
## not access to the contents of the current world.
const LIMIT:=12
const PER_ACTOR:=24
const TTL:=36.
const LENGTH:=268
const TRACK:=["action","allowed","available","stock","price","thirsty","raining","need","wet","awake","ready","open","occupied","holder","holding","left_hand","right_hand","using","headwear","outer","top","footwear","activity","state","bites","empty","free","usable","reachable","for_sale","owner"]
const SHOW:=["who","type","action","item","allowed","available","stock","price","count","raining","thirsty","wet","need","activity","state","owner","for_sale","edible","borrowed","holder","held","holding","left_hand","right_hand","headwear","outer","top","trousers","footwear","using","awake","ready","open","free","usable","fits","width","depth","reachable","side","affords","change","previous"]
var observers:={}
var service:Node


func _journal(id:String,actor:Node3D,create:bool)->Array:
	if not is_instance_valid(actor) or actor!=service.actor(id) or actor.get("sleeping")==true:return []
	var slot:Dictionary=observers.get(id,{})
	if not slot.is_empty() and slot.actor.get_ref()!=actor:
		observers.erase(id)
		slot={}
	if slot.is_empty():
		if not create:return []
		if observers.size()>=PER_ACTOR:observers.erase(observers.keys().front())
		slot={"actor":weakref(actor),"rows":[]}
		observers[id]=slot
	var data:Array=slot.rows
	for i in range(data.size()-1,-1,-1):
		var row:Dictionary=data[i]
		if row.at>service.now or row.at+TTL<=service.now or row.subject.get_ref()==null:
			data.remove_at(i)
	return data


func record(run:RefCounted,info:Dictionary,raw:Dictionary)->Dictionary:
	var result:=raw.duplicate()
	if raw.is_empty() or not info.has("node"):return result
	var node:Node3D=info.node
	if not is_instance_valid(node):return result
	var log:=_journal(run.id,run.actor,true)
	var tag:String=info.kind
	# An invoice and a player-only button on one counter are different
	# observations. Never compare two options as if the same price changed.
	if tag=="choice":
		var listed:Dictionary=info.data.get("option",{})
		tag+="|".join(["",str(info.data.get("key","")),str(listed.get("action","")),str(listed.get("item","")),str(listed.get("lot",""))])
	if info.kind in ["animal","choice"] and info.data.has("subject"):tag+="|"+str(info.data.subject)
	if tag=="event":tag+="_"+str(info.data.get("serial",0))
	if tag in ["surface","measurement"]:tag="surface"
	if tag=="loan":tag+="_"+str(info.data.get("copy",""))
	if tag=="vase":tag+="_"+str(info.data.get("serial",""))
	var before:={}
	var earlier:={}
	for j in log.size():
		var prior:Dictionary=log[j]
		if prior.tag!=tag or (prior.subject.get_ref()!=node and info.kind!="loan"):continue
		before=prior
		log.remove_at(j)
		break
	# Inspecting a survey result in the very next statement should not
	# swallow this run's change. A later poll can still see new changes.
	if not before.is_empty():
		earlier=before.last
		if before.run==run.nonce and earlier==raw:earlier=before.previous
	var key_of:="%s_%s"%[node.get_instance_id(),tag]
	if run.view.differences.has(key_of):
		var captured:Dictionary=run.view.differences[key_of]
		if captured.get("value")==raw:earlier=captured.prior
	if not earlier.is_empty():
		var comparable:=false
		for key:String in TRACK:
			if not earlier.has(key) or not raw.has(key):continue
			comparable=true
			if earlier[key]!=raw[key]:
				result.changed=true
				result.change=key
				result.previous=str(earlier[key])
				break
		if comparable and not result.has("changed"):result.changed=false
		if run.view.differences.size()<LIMIT or run.view.differences.has(key_of):
			run.view.differences[key_of]={"prior":earlier,"value":raw}
	log.push_front({"at":service.now,"run":run.nonce,"tag":tag,"subject":weakref(node),
		"event":info.data.get("serial",0) if info.kind=="event" else 0,"last":raw.duplicate(),"previous":earlier,"safe":result})
	if log.size()>LIMIT:log.resize(LIMIT)
	return result


static func short_report(row:Dictionary)->String:
	var fields:=PackedStringArray()
	if row.has("kind"):fields.append(str(row.kind))
	if row.get("changed",false):
		var k:String=row.change
		fields.append(k+" "+str(row.previous)+"→"+str(row.get(k,"?")))
	if row.get("kind")=="surface" and row.has("width") and row.has("depth"):
		# The VM retains exact measurements. Keep compact metric
		# dimensions here so competing supports fit in the same note.
		fields.append(str(row.get("type","top")))
		fields.append("%.2f×%.2fm"%[row.width,row.depth])
		for k:String in ["fits","usable","occupied"]:
			if row.has(k) and k!=row.get("change") and (k!="occupied" or row[k]):fields.append(k+"="+str(row[k]))
		return " ".join(fields)
	# Distinguish two otherwise identical apples by where the observer
	# saw each one. A price alone does not identify a physical item.
	if row.get("kind")=="food":
		for name:String in ["type","side","owner","for_sale","price","edible","affords"]:
			if row.has(name) and name!=row.get("change"):fields.append(name+"="+str(row[name]))
		return " ".join(fields).left(128)
	if row.get("kind")=="animal" and row.has("name"):fields.append("name="+str(row.name))
	for key:String in SHOW:
		if not row.has(key) or key==row.get("change") or key in ["previous","change"]:continue
		if key in ["left_hand","right_hand"] and row.has("holding"):continue
		var text:String=key+"="+(String.num(row[key],2) if row[key] is float else str(row[key]))
		if fields.size()>=8 or (" ".join(fields)+" "+text).length()>118:break
		fields.append(text)
	return " ".join(fields)


func describe(id:String,actor:Node3D,group:=false)->String:
	if group or not service.enabled or not service.allowed("perception"):return ""
	var data:=_journal(id,actor,false)
	if data.is_empty():return ""
	var lines:=PackedStringArray()
	var start:="You observed earlier, recheck before acting. "
	for row:Dictionary in data:
		if row.event!=0 and (not service.neighbours.enabled or service.neighbours.book.lookup(id,actor,row.event).is_empty()):continue
		var brief:=short_report(row.safe)
		if brief.is_empty():continue
		var part:="%ds ago %s"%[int(service.now-row.at),brief]
		if start.length()+", ".join(lines).length()+part.length()+2>LENGTH:continue
		lines.append(part)
		if lines.size()>=4:break
	return "" if lines.is_empty() else start+", ".join(lines)
