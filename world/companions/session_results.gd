extends RefCounted
## Session-only totals from one-to-one replies. No identity, arguments,
## dialogue, files, prompts or save data. Count a dispatch only when its
## real owner reports. A grant, scheduled promise or empty query is distinct.
const ZERO:={"running":0,"waiting":0,"granted":0,"scheduled":0,"done":0,"recovered":0,
	"cancelled":0,"rejected":0,"failed":0,"speech":0,"declined":0,"unknown":0}
const MAX_OPEN:=64
const MAX_NAMES:=256
const MAX_RECEIPTS:=64
var counts:Dictionary=ZERO.duplicate()
var calls:={}
var _open:={}


func clear()->void:
	counts=ZERO.duplicate()
	calls.clear()
	_open.clear()


func _finish(key:Vector2i,result:String)->String:
	var job:Dictionary=_open.get(key,{})
	if job.is_empty():return ""
	counts[job.state]-=1
	counts[result]+=1
	_open.erase(key)
	return result


func begin(channel:String,status:String,tickets:Array)->void:
	if channel not in ["Dialogue","OOC"]:return
	if status in ["No program","Reply"]:
		counts.speech+=1
		return
	if status in ["Unavailable","Incomplete reply"]:
		counts.unknown+=1
		return
	if status in ["declined","no_agreement","not_addressed","no_invitation"]:
		counts.declined+=1
		return
	if not status.begins_with("Compiled"):
		counts.rejected+=1
		return
	if tickets.size()!=1 or not tickets[0].has("epoch") or not tickets[0].has("nonce"):
		counts.unknown+=1
		return
	var t:Dictionary=tickets[0]
	var key:=Vector2i(t.epoch,t.nonce)
	if _open.has(key):_finish(key,"cancelled")
	if _open.size()>=MAX_OPEN:_finish(_open.keys()[0],"unknown")
	_open[key]={"state":"waiting","grant":t.has("touch"),"booking":t.has("booking"),"error":false,"seen":{}}
	counts.waiting+=1


func record(key:Vector2i,order:String,op:String,status:String,why:String)->void:
	var job:Dictionary=_open.get(key,{})
	if job.is_empty() or order.is_empty() or order in job.seen or job.seen.size()>=MAX_RECEIPTS:return
	if op.is_empty() or op.length()>64 or not op.is_valid_ascii_identifier():return
	if not calls.has(op):
		if calls.size()>=MAX_NAMES:return
		calls[op]={"ok":0,"failed":0,"cancelled":0,"empty":0}
	job.seen[order]=true
	if status=="ok":
		if why in ["none_seen","nothing_seen","no_choices"]:calls[op].empty+=1
		else:calls[op].ok+=1
	elif status=="cancelled":calls[op].cancelled+=1
	else:
		job.error=true
		calls[op].failed+=1


func event(key:Vector2i,stage:String,outcome:String)->String:
	var job:Dictionary=_open.get(key,{})
	if job.is_empty():return ""
	match stage:
		"Start":
			if outcome in ["declined","not_addressed"]:return _finish(key,"declined")
			if outcome in ["stale","superseded"]:return _finish(key,"cancelled")
			if outcome!="ok":return _finish(key,"rejected")
			if job.grant:return _finish(key,"granted")
			if job.booking:return _finish(key,"scheduled")
			if job.state=="waiting":
				job.state="running"
				counts.waiting-=1
				counts.running+=1
		"Delivery":
			if outcome=="Price proposed":return _finish(key,"speech")
			if outcome=="Decision recorded":return _finish(key,"granted")
			return _finish(key,"cancelled" if outcome=="Interrupted or stale" else "declined")
		"End":
			if outcome in ["cancelled","superseded","withdrawn"]:return _finish(key,"cancelled")
			if outcome in ["decline","declined","later","quiet","ask"]:return _finish(key,"declined")
			if outcome not in ["done","left"]:return _finish(key,"failed")
			if job.seen.is_empty():return _finish(key,"unknown")
			return _finish(key,"recovered" if job.error else "done")
	return ""


func report()->String:
	var total:int=counts.done+counts.recovered+counts.failed+counts.rejected
	var rows:=PackedStringArray()
	rows.append("ONE-TO-ONE REPLIES   ·   SINCE CLEAR")
	if total>0:
		rows.append("%s/%s clean finishes   ·   %.1f%%"%[counts.done,total,100.*counts.done/total])
	else:rows.append("No resolved programs yet.")
	rows.append("Fallback %d   ·   Failed %d   ·   Rejected %d"%[counts.recovered,counts.failed,counts.rejected])
	rows.append("Waiting %d   ·   Running %d   ·   Stopped %d"%[counts.waiting,counts.running,counts.cancelled])
	rows.append("Speech only %d   ·   Declined or deferred %d"%[counts.speech,counts.declined])
	rows.append("Agreements %d   ·   Scheduled %d   ·   Unknown %d"%[counts.granted,counts.scheduled,counts.unknown])
	rows.append("\nOnly clean finishes, fallbacks, failures and rejected programs enter the percentage. A finish confirms execution. It cannot judge whether the reply matched your request.")
	var names:=calls.keys()
	names.sort()
	var good:=0
	for label:String in names:
		if calls[label].ok>0:good+=1
	rows.append("\n%d of %d distinct operations returned a positive result"%[good,names.size()])
	for label:String in names:
		var row:Dictionary=calls[label]
		rows.append("%s    %d OK   %d empty   %d failed   %d stopped"%[label,row.ok,row.empty,row.failed,row.cancelled])
	return "\n".join(rows)
