extends RefCounted
## Accept a single, visibly separate control field on a completed
## single-speaker answer. A bare code-like phrase is always speech.
## Keep the exact source and why it was or was not admitted.
const VM:=preload("res://world/companions/program.gd")
const NORMAL:=preload("res://world/companions/blocks/source.gd")
const COMPILER:=preload("res://world/companions/blocks/compiler.gd")
var compiler:RefCounted
var report:={"original":"","normalized":"","repaired":"","repairs":[],"instructions":{},"stage":"transport","reason":""}


func _reject(reason:String)->Dictionary:
	report.reason=reason
	return {}


static func _envelope(s:String)->bool:
	if not s.begins_with("{") or not s.ends_with("}"):return false
	# A JSON parser can silently collapse duplicate "hs" keys.
	var rx:=RegEx.create_from_string(r'^\{\s*"hs"\s*:\s*"(?:[^"\\]|\\.)*"\s*\}$')
	return rx.search(s)!=null


func frame(text:String,complete:bool)->Dictionary:
	var out:={"speech":text,"body":""}
	if text.length()>24576:return out
	var low:=text.to_lower()
	var xml:=low.find("<plan")
	var short:=low.find("[hs]")
	var start:=xml if short<0 else short if xml<0 else mini(xml,short)
	if start<0:return out
	var left:=text.left(start)
	var tag:="<plan>" if start==xml else "[hs]"
	var close:="</plan>" if start==xml else "[/hs]"
	var prefix:=left.strip_edges()
	out.speech=prefix
	report.original=text.substr(start).left(VM.MAX_BYTES+64)
	if not complete:_reject("incomplete");return out
	if low.count("<plan")+low.count("[hs]")!=1 or not low.substr(start).begins_with(tag):_reject("ambiguous");return out
	var leader:=left.get_slice("\n",left.count("\n"))
	if not leader.strip_edges().is_empty():_reject("inline");return out
	if left!="" and not left.ends_with("\n"):report.repairs.append("control indentation")
	var after:=text.substr(start+tag.length()).strip_edges()
	var end:=after.to_lower().find(close)
	var field:=""
	if end<0:
		# The only recoverable missing outer closer is an independently
		# delimited, fully parsed single JSON program field at end of
		# turn. Never guess where prose stops or finish an open string.
		var inner:=after.trim_suffix(";").strip_edges()
		if tag!="<plan>" or prefix=="" or not _envelope(inner):_reject("missing_closer");return out
		field=inner
		report.repairs.append("self-contained program field")
	else:
		field=after.left(end).strip_edges()
		var rest:=after.substr(end+close.length())
		if rest.strip_edges() not in ["",".",";"]:
			if prefix!="" or not (rest.begins_with("\n") or rest.begins_with("\r\n")) or "<" in rest or ">" in rest or "\n" in rest.strip_edges():
				_reject("mixed_text")
				return out
			out.speech=rest.strip_edges()
			report.repairs.append("separate speech after field")
		if after.to_lower().count(close)!=1:_reject("duplicate_close");return out
	if tag=="[hs]":report.repairs.append("explicit HS field")
	if field.is_empty() or field.to_utf8_buffer().size()>VM.MAX_BYTES:_reject("empty_or_oversize");return out
	report.original=field
	out.body=field
	return out


func _checked(doc:Dictionary,menu:Dictionary,facts:Array,results:Dictionary,known:Dictionary,handles:Array)->bool:
	if doc.is_empty():return false
	var validation:=VM.new().start(doc,menu,facts,known,handles,results)
	if validation!="":
		report.reason=validation
		return false
	report.instructions=doc
	report.reason=""
	report.stage="ready"
	return true


func read(field:String,ticket:Dictionary,service:Node,allow_blocks:bool)->Dictionary:
	if ticket.has("edit"):
		report.original=field
		report.stage="library"
		var command:=preload("res://world/companions/blocks/library_edit.gd").decode(field,ticket.edit)
		if command.is_empty():return _reject("wrong_definition")
		report.normalized=JSON.stringify(command)
		report.repaired=report.normalized
		report.instructions=command
		report.stage="ready"
		return command
	var menu:Dictionary=ticket.tools
	var deferred:=ticket.has("booking")
	var facts:Array=[] if deferred else service.predicates
	var results:Dictionary=service.result_types
	var known:Dictionary={} if deferred else service.library.current(ticket.id)
	var handles:Array=[] if deferred else ticket.view.handles()
	report.original=field
	var peel:=NORMAL.new()
	var src:=peel._unwrap(field)
	if peel.error!="":return _reject(peel.error)
	report.repairs.append_array(peel.changes)
	report.stage="normalize"
	var legacy:=src.to_lower().begins_with("hs ") or src.to_lower().begins_with("hs\n")
	var prior:={}
	if src.begins_with("{"):
		var parser:=preload("res://world/companions/authoring/json_field.gd").new()
		var record:Variant=parser.decode(src)
		if parser.error!="" or not record is Dictionary:return _reject("invalid_envelope")
		if record.has("hs"):
			if not _envelope(src) or not record.hs is String:return _reject("ambiguous_envelope")
			legacy=true
			src=record.hs.strip_edges()
			if src=="":return _reject("empty")
		else:
			# A question can inspect the proposal before delivery. Validate
			# the entire record before any field is read as an operation.
			report.normalized=src
			report.repaired=src
			report.stage="legacy_data"
			if not _checked(record,menu,facts,results,known,handles):return {}
			report.stage="legacy_data"
			return record
		prior=VM.decode(field)
	elif legacy:prior=VM.decode(src)
	elif not allow_blocks and not (src.to_lower().begins_with("hb ") or src.to_lower().begins_with("blocks ")):
		# Compatibility path for a fully delimited raw program. No
		# free-form answer ever enters this function.
		legacy=true
		prior=VM.decode("HS "+src)
	report.normalized=src
	report.repaired=src
	if legacy and _checked(prior,menu,facts,results,known,handles):return prior
	if legacy:
		var clean:=NORMAL.new()
		report.normalized=clean.normalize(src)
		var attempt:=clean.repair(menu,true)
		report.repairs.append_array(clean.changes)
		report.repaired=attempt
		if clean.error=="":
			var trial:=VM.decode(attempt)
			if _checked(trial,menu,facts,results,known,handles):return trial
	# No legacy effect can be discarded on the way to blocks. Never
	# re-interpret a saved function or permission-bearing declaration.
	if legacy and (src.begins_with("save ") or src.begins_with("fn ")):return _reject("legacy_validation")
	compiler=COMPILER.new()
	var personal:Dictionary=service.library.blocks.current(ticket.id) if allow_blocks and not deferred else {}
	var available:Dictionary=service.library.visible_skills(ticket.id,menu) if allow_blocks else {}
	var doc:Dictionary=compiler.compile(src,menu,facts,results,personal,available)
	if not compiler.installed.is_empty():report.skills=compiler.installed.duplicate(true)
	for name:String in compiler.proposals:
		if service.library.skills.entries.has(name) and not personal.has(name):return _reject("reserved_skill")
		if service.library.blocks.books.get(ticket.id,{}).get(name,{}).get("retired",false):return _reject("retired")
	if not allow_blocks and (doc.has("save") or not compiler.proposals.is_empty()):return _reject("definition_not_enabled")
	report.normalized=compiler.normalized
	report.repaired=compiler.repaired
	for edit:String in compiler.repairs:
		if edit not in report.repairs:report.repairs.append(edit)
	if legacy and not doc.is_empty():report.repairs.append("typed block lowering")
	report.stage=compiler.stage
	report.reason=compiler.error
	if not compiler.where.is_empty():report.where=compiler.where
	report.instructions=doc
	return doc
