extends RefCounted
## A short, first-person notebook of observations. It is rebuilt from
## scratch after a load. No turn text, plans, household inventory, global
## event feed, heard identities, or persistent labels live here.
const CAP:=6
const TTL:=20.
const TYPES:=["arrival","noticed","departure","knock","sound","interruption","activity","unusual","greeting","visitor","disturbance"]
var service:Node
var records:={}
var _serial:=0


func clear()->void:
	records.clear()


func forget(id:String)->void:
	records.erase(id)


func add(id:String,body:Node3D,kind:String,source:String,state:String,room:String,activity:String,other:String,seen:Node3D,witnessed:bool)->Dictionary:
	if kind not in TYPES or not is_instance_valid(body):return {}
	var personal:=recent(id,body)
	_serial+=1
	var row:={"serial":_serial,"when":service.now,"kind":kind,"source":source,"state":state,
		"room":room,"activity":activity,"witnessed":witnessed,"other":""}
	if source=="sight" and not other.is_empty() and is_instance_valid(seen):
		row.other=other
		row.body=weakref(seen)
	personal.push_front(row)
	if personal.size()>CAP:personal.resize(CAP)
	records[id]={"owner":weakref(body),"rows":personal}
	return row


func recent(id:String,body:Node3D)->Array:
	var slot:Dictionary=records.get(id,{})
	if slot.is_empty():return []
	if not is_instance_valid(body) or slot.owner.get_ref()!=body:
		forget(id)
		return []
	var rows:Array=slot.rows
	while not rows.is_empty() and (rows.back().when>service.now or rows.back().when+TTL<=service.now):
		rows.pop_back()
	if rows.is_empty():forget(id)
	return rows


func lookup(id:String,body:Node3D,serial:int)->Dictionary:
	for row:Dictionary in recent(id,body):
		if row.serial==serial:return row
	return {}


func describe(id:String,body:Node3D,group:=false)->String:
	# Every participant of a group would receive the same generated
	# request. Keep private impressions in the observer's own turns.
	if group or not is_instance_valid(body) or body.get("sleeping")==true:return ""
	var lines:=PackedStringArray()
	var names:Dictionary={}
	var director:Node=service.director
	if is_instance_valid(director):
		if director.get("group")!=null and director.group.has_method("active") and director.group.active():return ""
		if director.get("characters") is Dictionary:names=director.characters
	for row:Dictionary in recent(id,body):
		if row.kind=="greeting" or row.state=="customer":continue
		var who:="someone"
		if row.other=="player":who="the player"
		elif not row.other.is_empty():
			# Only a previously recognized identity. In particular a knock
			# can never become an identified visitor by this lookup.
			var label:String=str(names.get(row.other,{}).get("profile",{}).get("name",""))
			if label.is_empty() and row.has("body"):
				var actor:Node3D=row.body.get_ref()
				if is_instance_valid(actor) and actor.get("identity")!=null:label=str(actor.identity.get("display_name"))
			label=label.replace("\n"," ").replace("\r"," ").strip_edges().left(36)
			if not label.is_empty() and label!="<null>":who=label
		var what:=""
		match str(row.kind):
			"knock","disturbance":what="You heard knocking. The sound did not identify anyone."
			"sound":what="You heard "+str(row.activity).replace("_"," ")+"."
			"departure":what="You saw "+who+" leaving."
			"activity","unusual":
				if row.state=="headroom":
					var kind:=str(row.activity).trim_prefix("low_")
					var place:=" under the "+kind if kind in ["doorway","ceiling","branch"] else ""
					what="You warned the player to mind their head"+place+"."
				else:what="You saw "+who+" "+str(row.activity).replace("_"," ")+"."
			"visitor":what="You noticed "+who+" in this room."
			_:
				what="You saw "+who+(" enter." if row.witnessed else " here.")
				if row.kind=="interruption":what+=" You were in conversation."
				match str(row.state):
					"expected":what+=" You were expecting them."
					"unexpected":what+=" Your private space. You hadn't invited them."
					"after_hours":what+=" After closing time."
					"urgent":what+=" There were signs of danger."
		if what.is_empty():continue
		lines.append("%ds ago %s"%[int(service.now-row.when),what])
		if lines.size()>=2:break
	return " ".join(lines).left(242)


func report(row:Dictionary,visible:bool)->Dictionary:
	if row.is_empty():return {}
	var info:={"kind":row.kind,"source":row.source,"state":row.state,"area":row.room,"activity":row.activity,
		"witnessed":row.witnessed,"recognized":not row.other.is_empty(),"age":snappedf(service.now-row.when,.1),
		"visible":visible,"heard":row.source=="hearing"}
	# Unknown is distinct from false, especially in a conditional.
	if row.state in ["expected","unexpected","after_hours"]:info.expected=row.state=="expected"
	return info

