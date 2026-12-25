extends RefCounted
## The last sixteen answers in this world. Only the assistant's response
## field, authorised program, compiler output and game events belong here.
## This data never enters a save, a log file, a prompt or the clipboard.
signal changed
const LIMIT := 16
const CHARS := 24576
var entries: Array[Dictionary] = []
var _next := 0
var session:=preload("res://world/companions/session_results.gd").new()


func clear() -> void:
	entries.clear()
	session.clear()
	changed.emit()


static func _bound(value: String) -> String:
	if value.length() <= CHARS: return value
	return value.left(CHARS) + "\n… [display limit]"


static func _reference(tickets:Array)->String:
	if tickets.is_empty():return "No individual programming reference on this turn."
	if tickets.size()>1:
		var pages:=PackedStringArray(["Group reference  ·  "+str(tickets.size())+" speakers"])
		for t:Dictionary in tickets:
			var list:PackedStringArray=t.get("display_reference",{}).get("signatures",PackedStringArray())
			pages.append("Speaker "+str(t.get("slot",0)+1)+"  ·  "+str(list.size())+" operations")
			if not list.is_empty():pages.append("\n".join(list))
		return _bound("\n\n".join(pages))
	var page:Dictionary=tickets[0].get("display_reference",{})
	if page.is_empty():return "No separate signature list recorded for this reply."
	var names:PackedStringArray=page.get("signatures",PackedStringArray())
	var skills:PackedStringArray=page.get("routines",PackedStringArray())
	var title:="Reference  ·  "+str(page.get("form","")).capitalize()+"  ·  "+str(names.size())+" operation"+("" if names.size()==1 else "s")
	var body:=title+"\n\n"
	if names.is_empty():body+="No action available for this request."
	else:body+="\n".join(names)
	if not skills.is_empty():body+="\n\nRoutines shown\n"+"\n".join(skills)
	return _bound(body+"\n\nThese are the instructions shown to the writer. See Execution for what ran.")


func record(actor: String, turn: int, channel: String, raw: String, transport: String, result: String, report: Dictionary, tickets: Array) -> void:
	var keys := []
	for t: Dictionary in tickets:
		if t.has("nonce") and t.has("epoch"): keys.append([t.epoch,t.nonce])
	var attempt := 1
	for e: Dictionary in entries:
		# A retry the player asked for is a turn of its own with the same ticket.
		if e.actor == actor and e.channel == channel and (e.turn == turn or keys.any(func(k: Array) -> bool: return k in e.keys)): attempt += 1
	var source: String = report.get("original","")
	var compiled := PackedStringArray()
	var reason: String = report.get("reason","")
	var correction := preload("res://world/companions/authoring/correction.gd")
	if correction.applies(reason): compiled.append(correction.describe(report))
	for key: String in ["stage","reason","where","form","transport","conversions","translated","normalized","repairs","repaired","instructions"]:
		var v: Variant = report.get(key)
		if v == null or (v is String and v.is_empty()) or (v is Array and v.is_empty()) or (v is Dictionary and v.is_empty()): continue
		compiled.append(key.capitalize()+"\n"+(str(v) if v is String else JSON.stringify(v,"  ",false)))
	var actual := raw if not raw.is_empty() else transport
	_next += 1
	var row := {"serial":_next,"actor":actor,"turn":turn,"attempt":attempt,"channel":channel,"keys":keys,
		"status":result,"raw":_bound(actual),"program":_bound(source),"detail":_bound("\n\n".join(compiled)),"events":[]}
	row.reference=_reference(tickets)
	if not transport.is_empty() and transport != actual: row.converted = _bound(transport)
	session.begin(channel,result,tickets)
	entries.append(row)
	if entries.size() > LIMIT: entries.pop_front()
	changed.emit()


## The newest entry of one request, 0 without one. "Show why" opens it.
func serial_of(epoch: int, nonce: int) -> int:
	for i in range(entries.size()-1,-1,-1):
		if [epoch,nonce] in entries[i].keys: return entries[i].serial
	return 0


func operation(epoch:int,nonce:int,order:String,op:String,status:String,reason:String)->void:
	session.record(Vector2i(epoch,nonce),order,op,status,reason)


func event(epoch: int, nonce: int, stage: String, outcome: String) -> void:
	var result:=session.event(Vector2i(epoch,nonce),stage,outcome)
	for i in range(entries.size()-1,-1,-1):
		var entry := entries[i]
		if [epoch,nonce] not in entry.keys: continue
		var trail: Array = entry.events
		trail.append(stage.left(80) + "  →  " + outcome.left(180))
		if trail.size() > 60: trail.pop_front()
		entry.status = stage + " · " + outcome
		if result=="recovered":entry.status="Finished via fallback"
		elif result=="granted":entry.status="Agreement recorded"
		elif result=="scheduled":entry.status="Scheduled"
		changed.emit()
		return


func lines(row: Dictionary, page: int) -> String:
	match page:
		5:return row.get("reference","No signature list recorded.")
		4:return session.report()
		0:
			var raw: String = row.raw if row.raw != "" else "No assistant text received."
			if row.has("converted"): raw += "\n\nProgram channel\n" + str(row.converted)
			return raw
		1:
			if row.program.is_empty(): return "No program field. See Raw reply for what the model sent."
			var rows: PackedStringArray = row.program.split("\n")
			for i in rows.size(): rows[i] = "%2d    %s" % [i+1,rows[i]]
			return "\n".join(rows)
		2: return row.detail if row.detail != "" else "No compilation for this reply."
		_: return "\n".join(PackedStringArray(row.events)) if not row.events.is_empty() else "No world operations."
