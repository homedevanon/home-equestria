extends RefCounted
## Tells a model which rule its refused program broke, or what stopped it in
## the world, in the names it was shown. It never writes or suggests a program.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const API:=preload("res://world/companions/authoring/operation_names.gd")
## These are her decision or a cancelled turn, not a mistake to correct.
const SETTLED:=["","no_agreement","not_addressed","incomplete"]
const LIMIT:=3000
const RULES:={
	"unknown_block":"That name isn't a function in the API above.",
	"unknown_slot":"That argument isn't one this function takes, or it was given twice.",
	"extra_argument":"That call has too many arguments. Name the optional ones.",
	"enum_literal":"Quoted text in a program must be a listed name such as a kind or place. A program can't hold sentences or change what you say.",
	"not_enum":"Quoted text in a program must be a listed name, used directly as an argument or in a comparison.",
	"quoted_instruction":"A quoted name was used where a function or variable belongs.",
	"unsupported_name":"That word isn't part of this restricted language.",
	"unsupported_character":"That symbol isn't part of this restricted language.",
	"unsupported_operator":"That operator isn't part of this restricted language.",
	"unsupported_clause":"That statement isn't part of this restricted language.",
	"unknown_clause":"That statement isn't part of this restricted language.",
	"unknown_kind":"That is neither a listed kind nor the plain name of one object.",
	"expected_name":"That needs a word, not a number, a fact or an object.",
	"unknown_field":"No report or choice has a field with that name.",
	"unknown_status":"That is neither a variable you set nor one of the facts listed after Now.",
	"attribute_call":"Values have no such method. Call the listed functions instead.",
	"unbounded_handler":"Only recoverable gameplay errors can be caught. Use except Unavailable.",
	"missing_handoff":"The purchase would charge for a delivery with no handoff. Include the requested transfer in your plan.",
	"missing_handler":"A try needs an except Unavailable.",
	"effect_in_value":"An action can't be part of an expression. Put it on its own line.",
	"no_result":"That function returns nothing, so it can't be stored or tested.",
	"expected_object":"That needs one thing you found, not a fact, a word or a list.",
	"expected_physical":"That needs one physical thing you found, not a fact, a word or a list.",
	"expected_item":"That needs an item you found, not a word.",
	"expected_list":"That needs a list.",
	"expected_condition":"A condition must be true or false.",
	"bad_reference_point":"near and to accept only the listed names.",
	"release_door_first":"You cannot leave while holding a door open. Release it before moving.",
	"bad_arguments":"An argument is missing, of the wrong type or outside its range.",
	"inspect_first":"Inspect that target before using its fields.",
	"no_observation":"That value has not been observed yet.",
	"invalid_window":"That scheduling form isn't valid.",
	"source_limit":"The program is too long.",
	"token_limit":"The program is too long.",
	"line_limit":"The program is too long.",
	"expansion_limit":"The program does too much.",
	"nesting_limit":"The program is nested too deeply.",
	"missing_speech":"speech must hold the words you say aloud.",
	"no_program":"Your words agree to do it, but program is empty, so nothing would happen. Put the calls in program, or say plainly that you won't.",
	"no_invitation":"The program invites the player, but speech doesn't ask them.",
	"wrong_destination":"The program goes to another place than the one asked for.",
	"wrong_leader":"The program has the wrong one of you leading the way.",
	"untrusted_text":"speech must hold only the words you say aloud.",
	"wrong_form":"program must be a string of program text.",
	"empty_or_oversize":"The reply was empty or too long."}
const RECORD:=["invalid_json","unbalanced_json","invalid_record","invalid_program","missing_field","ambiguous_fence","unknown_fence","message_limit","unclosed_string","duplicate_key","trailing_json","json_limit"]


static func applies(reason:String)->bool:
	return reason not in SETTLED


static func _line(source:String,number:int)->String:
	var rows:=source.replace("\r\n","\n").split("\n")
	return rows[number-1].strip_edges().left(140) if number>0 and number<=rows.size() else ""


## The one line that names this word. Two candidates mean no line is given.
static func _find(source:String,word:String,call:bool)->int:
	if word.is_empty() or not word.is_valid_identifier():return 0
	var pattern:=RegEx.create_from_string("\\b"+word+("\\s*\\(" if call else "\\b"))
	var rows:=source.replace("\r\n","\n").split("\n")
	var found:=0
	for i in rows.size():
		if pattern.search(rows[i])==null:continue
		if found>0:return 0
		found=i+1
	return found


static func _accepts(rule:Variant)->String:
	if rule is Vector2:return "%s to %s"%[String.num(rule.x),String.num(rule.y)]
	if rule is Array and not rule.is_empty() and rule.size()<=24:
		return ", ".join(rule.map(func(v:Variant)->String:return str(v)))
	return ""


static func describe(report:Dictionary)->String:
	var reason:String=report.get("reason","")
	if reason in RECORD:return "The reply wasn't one valid JSON object with speech and program. Write line breaks inside program as \\n."
	var source:String=report.get("original","")
	var at:Dictionary=report.get("where",{})
	var form:String=report.get("form","")
	var call:String=at.get("call","")
	var shown:=API.display(call,form,false) if call!="" else ""
	if shown!="" and _find(source,shown,true)==0 and _find(source,call,true)>0:shown=call
	var line:int=at.get("line",0)
	if line==0:line=_find(source,shown,true)
	if line==0:line=_find(source,at.get("word",""),false)
	var out:=""
	var text:=_line(source,line)
	if text!="":out="Line %d is refused: %s\n"%[line,text]
	if shown!="":out+="The problem is "+(at.slot+" in " if at.has("slot") else "")+shown+". "
	elif at.get("word","")!="":out+="The problem is "+at.word+". "
	var rule:String=RULES.get(reason,"")
	if reason in ["unknown_block","unknown_tool"] and _registered(at)!="":rule=notice(report)
	if reason=="binding_type":
		rule="A variable needs compatible values on every path."
		if at.has("actual_type") and at.has("expects"):rule+=" Cannot mix "+str(at.expects)+" with "+str(at.actual_type)+"."
	if reason=="bad_expression" and at.has("operator"):
		rule="Cannot use %s on %s" % [at.operator,at.get("left_type","this operand")]
		if at.has("right_type"):rule+=" and "+str(at.right_type)
		rule+="."
	if rule=="" and reason.begins_with("unknown_") and at.has("slot"):rule="That value isn't accepted here."
	if rule=="":rule="Problem: "+reason.replace("_"," ")+"."
	out+=rule
	var domain:=_accepts(at.get("accepts"))
	if domain!="":out+=" Accepted: "+domain+"."
	return out


## With switched the card above now teaches another notation than the draft.
## Without record the reply is plain words and one program line, not JSON.
static func request(report:Dictionary,draft:String,switched:=false,record:=true)->String:
	if not applies(report.get("reason","")):return ""
	var opening:="\nYour last answer was refused before anything happened. Nobody heard it.\n"+describe(report)
	if switched:
		return opening+"\nThat program was in another notation. Answer the same message again as the complete JSON object, with the program in the notation taught above. Keep your intention, not the old syntax. Use only what is listed above." \
			+" If it can't be done that way, use \"\" for program and say so honestly.\nRefused answer, old notation:\n"+draft.strip_edges().left(LIMIT)
	if not record:
		return opening+"\nAnswer the same message again in the same format. Correct that problem and keep your intention. Use only what is listed above." \
			+" If it can't be done that way, leave the program out and say so honestly.\nRefused answer:\n"+draft.strip_edges().left(LIMIT)
	return opening+"\nAnswer the same message again as the complete JSON object. Correct that problem and keep your intention. Use only what is listed above." \
		+" If it can't be done that way, use \"\" for program and say so honestly.\nRefused answer:\n"+draft.strip_edges().left(LIMIT)


## Her program was accepted and heard, and then the world stopped it. steps
## holds [operation, status, reason] of what ran. used can't be done again.
static func world(report:Dictionary,steps:Array,reason:String,used:PackedStringArray,record:=true)->String:
	var form:String=report.get("form","")
	var out:="\nYou answered and the player heard you. Your program then stopped before it was finished.\n"
	var trail:=PackedStringArray()
	for step:Array in steps.slice(-8):trail.append(API.display(str(step[0]),form,false)+" "+("ok" if step[1]=="ok" else str(step[2]).replace("_"," ")))
	out+="What happened: "+(", ".join(trail) if not trail.is_empty() else "it couldn't start")+".\n"
	var cause:String=RULES.get(reason,"")
	if cause=="":cause=notice({},reason)
	if cause.ends_with("Ctrl+Home."):cause=reason.replace("_"," ").capitalize()+"."
	out+="Reason: "+cause
	if not used.is_empty():
		var names:=PackedStringArray()
		for tool:String in used:names.append(API.display(tool,form,false))
		out+="\nAlready done and not allowed again: "+", ".join(names)+"."
	out+="\nSay in your own words what happened. If there is another way, plan it anew with only what is listed above."
	out+=" Answer as the complete JSON object. If there is no other way, use \"\" for program." if record else " If there is no other way, leave the program out."
	return out+"\nThe program that stopped:\n"+str(report.get("original","")).strip_edges().left(LIMIT)


# Player-facing hints never interpolate draft text, guessed names or
# owner messages. Full code and the stable error code stay in Ctrl+Home.
static func _registered(site:Dictionary)->String:
	var name:=API.canonical(str(site.get("call",site.get("word",""))))
	if C.ACTIONS.has(name):return API.display(name,"python",false)
	for key:String in C.ACTIONS:
		if name==C.ACTIONS[key][1]:return name
	return ""


static func notice(report:Dictionary,issue:String="")->String:
	var reason:String=issue if issue!="" else str(report.get("reason",""))
	var where:Dictionary=report.get("where",{}) if report.get("where") is Dictionary else {}
	var name:=_registered(where)
	if reason in ["unknown_block","unknown_tool","unavailable"]:
		if name!="":return name+" is not available for this request."
		if reason!="unavailable":return "The reply used an operation the game doesn't recognize."
		return "That action is unavailable here."
	if reason=="bad_arguments" and name!="" and where.get("accepts") is Vector2:
		var field:String=where.get("slot","")
		var key:=API.canonical(name)
		if C.ACTIONS.has(key) and field!="" and field.is_valid_identifier() and field.length()<=20 and (("$"+field+" ") in (C.ACTIONS[key][0]+" ") or (":"+field+" ") in (C.ACTIONS[key][0]+" ")):
			return name+" needs "+field+" in the range "+_accepts(where.accepts)+"."
		return name+" received a value outside "+_accepts(where.accepts)+"."
	match reason:
		"bad_arguments","unknown_slot","extra_argument","unknown_argument":return "An action got the wrong arguments."
		"binding_type","wrong_type","invalid_type":return "The program reused a variable for incompatible values."
		"bad_expression":return "A condition needs a true or false result." if where.get("expects")=="condition" else "The program couldn't combine those values."
		"missing_target","ambiguous_target":return "The program needs a single, identifiable target."
		"ambiguous_action":return "The program didn't specify which action to use."
		"unsupported_direction","unknown_direction":return "The requested direction isn't supported for that movement."
		"permission_revoked","withdrawn":return "Permission for this action is no longer active."
		"bad_target","target_changed","changed_rider":return "The original target changed or is no longer available."
		"missing_copy":return "The original book couldn't be located."
		"missing_handoff":return "The plan would pay without handing over your portion. Nothing was spent."
		"not_purchased":return "The requested purchase didn't happen."
		"not_delivered":return "Your portion is still with the buyer."
		"counter_closed":return "The shop is closed."
		"no_counter_nearby":return "No matching counter is close enough."
		"out_of_stock":return "The counter doesn't have enough portions."
		"over_budget":return "That exceeds the agreed spending limit."
		"unaffordable":return "The buyer doesn't have enough bits."
		"awaiting_collection":return "The buyer is already holding your portion."
		"unbounded_handler":return "HoofScript can only handle ordinary gameplay obstacles."
		"no_clear_flight_path":return "No clear route for that flight."
		"no_launch_space":return "No open takeoff spot in reach."
		"takeoff_indoors":return "Takeoff needs open sky. Go outside first."
		"no_safe_landing":return "No clear landing spot near that destination."
		"no_safe_footing":return "Couldn't find stable footing there."
		"no_flight":return "This pony can't fly right now."
		"flight_interrupted":return "The flight was interrupted before landing."
		"figure_not_completed":return "Landed before finishing the manoeuvre."
		"sound_barrier_not_reached":return "The flight ended below the required speed."
		"did_not_arrive","unreachable","no_path":return "Couldn't reach that destination."
		"unknown_place":return "The destination isn't known from here."
		"no_door":return "No reachable door was found."
		"door_locked":return "The door is locked."
		"none_seen","out_of_sight":return "Couldn't see a matching target."
		"no_space","no_surface":return "Couldn't find enough clear space."
		"out_of_reach","too_far":return "The target is out of reach."
		"busy":return "Another activity is still in progress."
		"not_together":return "There's no shared outing to end."
		"declined","decline","no_agreement":return "No agreement to do that."
		"missing_speech":return "The reply had no audible agreement."
		"no_program":return "The reply agreed, but held no program."
		"no_invitation":return "The program held an invitation nopony spoke."
		"wrong_destination":return "The program went to the wrong place."
		"wrong_leader":return "The program had the wrong leader."
		"occupied","seat_taken":return "Somepony is already using that."
		"no_seats":return "No free seat was found."
		"no_ingredients","no_supply":return "There aren't enough ingredients."
		"missing_item","missing_serving":return "That item isn't there any more."
		"too_narrow":return "There isn't enough room to get through."
		"incomplete","empty_or_oversize":return "The reply was empty, incomplete or too long."
		"timeout":return "The wait expired."
		"save_failed":return "The game couldn't save that change."
		"limit","expansion_limit","source_limit","line_limit","token_limit":return "The program exceeded its limits."
	if reason in RECORD:return "The reply didn't separate speech and code correctly."
	return "Couldn't start this program. See Ctrl+Home." if issue=="" else "The action stopped. See Ctrl+Home."
