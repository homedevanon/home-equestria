extends RefCounted
## The plain notation the game teaches: a short list of tools, one after the
## other, {"speech":"...","do":["cook(apple_fritter, 2)","set_out()"]}. No
## variables, loops or searches. This file fills those in and hands the result
## to the ordinary Python reader, so every step still passes the same compiler,
## ticket and permission checks. The longer notations keep working beside it.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const API:=preload("res://world/companions/authoring/operation_names.gd")
const CIVIC:=preload("res://world/navigation/civic_destinations.gd")
const MEND:=preload("res://world/companions/authoring/mend.gd")
const KEYS:=["do","steps","actions","action","tools","tool","tool_calls","calls","plan","chain","program"]
const FULL:={"“":'"',"”":'"',"„":'"',"＂":'"',"‘":"'","’":"'","＇":"'","「":'"',"」":'"',"：":":","，":",","、":",","；":";","（":"(","）":")","［":"[","］":"]","【":"[","】":"]","｛":"{","｝":"}","＝":"=","　":" ","＿":"_"}
## A second name for a tool, used only where the ticket has no such tool itself.
const WORDS:={"go":["walk_to","go_to","goto","walk","approach","move_to","head_to","travel_to","run_to","trot_to","visit_place","go_near","walk_over"],
	"follow":["come","come_here","come_along","come_with","come_with_me","accompany","join_player","walk_with","walk_with_player","walk_with_me","walk_beside","tag_along","go_with","go_with_player","follow_player","follow_me","stay_close","keep_up"],
	"wait":["hold_position","stay","stay_here","stay_put","wait_here","stand_still","pause","sleep","halt","hold_still","wait_for_player","idle"],
	"leave":["end_company","stop_following","unfollow","stop_follow","part_ways","dismiss","go_away"],
	"hold":["hold_open","open_door","hold_door","keep_open","hold_the_door","open"],
	"release":["release_door","close_door","let_go","shut_door"],
	"cross":["wait_for_crossing","let_through","wait_crossing"],
	"face":["look_at","turn_to","look_to","watch_player","glance","look"],
	"check":["inspect","examine","look_closely"],
	"until":["wait_until","wait_for","wait_until_event"],
	"sit":["take_seat","take_a_seat","have_a_seat","sit_at","sit_on"],
	"stand":["stand_up","get_up","rise"],
	"lie_down":["lay_down","lie"],
	"fly_to":["fly","fly_home","fly_over"],
	"lead":["guide","show_way","lead_to","lead_player","take_to","bring_to","escort"],
	"cook":["bake","prepare","make","make_food"],
	"set_out":["put_out","leave_out","serve_out","set_table"],
	"offer":["offer_portion","offer_food","share_food"],
	"buy":["purchase","shop"],
	"give_item":["give","hand_over","hand","deliver"],
	"put":["put_down","place_book","put_copy","put_book"],
	"take":["pick_up","take_copy","grab","take_book"],
	"return_copy":["return_book"],"borrow_copy":["borrow_book","check_out","borrow"],"find_book":["get_book"],
	"give_back":["return_item","give_back_item"],
	"survey":["look_around","scan"],"choices":["see_choices","list_choices"],
	"play":["play_music","play_song","play_instrument"],"trick":["do_trick","perform_trick","perform"],
	"travel":["take_train","ride_train"],"take_off":["undress","remove"],"put_on":["wear","dress"],
	"wash":["help_wash"],"bathe":["take_bath"],"go_home":["home"],"go_to_bed":["go_bed","bed"],
	"call_pony":["call","summon"],"send_pony":["send"],"regroup":["rejoin","catch_up","come_back_to_player"],
	"answer":["accept","reply_invitation"],"display":["place_item","show_item"]}
const SLOT:={"side":["on","direction","dir","where","position"],"to":["place","destination","target","location","city"],"target":["place","destination","to","location","thing","object","what","where","at","door","seat","person","pony","player","item","book","name"],
	"seconds":["for","time","duration","secs","sec","s","length"],"metres":["distance","meters","m","by"],"servings":["count","amount","n","portions","quantity","number"],
	"amount":["count","quantity","n","number","servings"],"recipe":["dish","food","item","name"],"item":["name","product","thing","what","food"],"price":["limit","max_price","cost","max","bits","max_bits"],
	"kind":["type","piece","clothing","item","what","name"],"guest":["to","target","person","pony"],"pony":["name","target","person","who"],"direction":["side","way","to"],
	"move":["name","trick","figure"],"moves":["tricks","figures"],"notes":["melody","song"],"choice":["answer","reply"],"activity":["what","name","kind"],"event":["what","for","condition"],"copy":["book"]}
## Where each kind of thing comes from when she only named it.
const PLAYER:=["player","me","you","user","him","her","them","listener","the_player","us"]
const HOME:=["home","my_home","my_place","my_house","her_place","your_place","your_house","your_home"]
const BACK:=["back","here","start","starting_point","where_we_were"]
var error:=""
var notes:=PackedStringArray()
var _ops:={}
var _have:={}      # kind of thing -> variable that holds it
var _names:={}     # word she used -> variable
var _lines:=[]     # finished statements, each {code, var, kind}
var _serial:=0
var _indoors:=false
var _following:=false
var _seated:=false
var _staying:=false
var _said:=""
var _spending:Variant=null   # {} when nothing may be bought this turn
var _at_home:=false
const MOVES:=["go","follow","sit","sit_down","lie_down","lead","fly_to","go_home","go_to_bed","regroup","join","leave"]
const FACTS:=["awake","together","at_home","on_train","morning","has_flour","can_cook","door_held","has_copy"]
var _flew:=false
var _fits:=""
const SURFACES:={"surface":"table","table":"table","counter":"counter","shelf":"shelf","bookshelf":"shelf","sill":"sill","windowsill":"sill","window_sill":"sill","sideboard":"sideboard"}
const PAIR:=["pair","together","two","both","2","with_player","with_you","with_me","next_to_player","beside_player","pair_of_seats","seats"]


static func _rx(pattern:String)->RegEx:return RegEx.create_from_string(pattern)


## Full-width signs are the same signs. Some providers also leave the model's
## thinking in the reply; it is never her words.
static func plain(raw:String)->String:
	var text:=raw
	for tag:String in ["think","thinking","reasoning","thought"]:
		if not "<"+tag in text.to_lower() and not "</"+tag in text.to_lower():continue
		text=_rx("(?is)<"+tag+"\\b[^>]*>.*?</"+tag+"\\s*>").sub(text,"",true)
		var end:=_rx("(?i)</"+tag+"\\s*>").search(text)
		if end!=null:text=text.substr(end.get_end())
		var open:=_rx("(?i)<"+tag+"\\b[^>]*>").search(text)
		if open!=null:text=text.left(open.get_start())
	return text.strip_edges()


static func halfwidth(raw:String)->String:
	var text:=raw
	for sign:String in FULL:text=text.replace(sign,FULL[sign])
	return text


## A reply in the plain notation as the record the ordinary reader takes. Any
## other reply comes back as it was, without stray thinking.
static func rewrite(raw:String,menu:Dictionary,now:={})->String:
	var text:=plain(raw)
	var record:=_record(text)
	if record.is_empty():return text if text!=raw.strip_edges() else raw
	# Asked to stay, she agreed and wrote no step: staying is the whole of it.
	if record.steps.is_empty() and now.get("staying",false) and C.list(menu).has("wait") and record.speech!="" and not preload("res://world/companions/outing_request.gd").declined(record.speech):record.steps=["wait()"]
	var chain:RefCounted=new()
	chain.know(now)
	var program:String=chain.translate(record.steps,menu)
	if program=="" and not record.steps.is_empty():program="\n".join(PackedStringArray(record.steps.map(func(s:Variant)->String:return str(s))))
	return JSON.stringify({"speech":record.speech,"program":program})


## Only her words, for a turn that offered no tools and was answered as a record.
static func spoken(raw:String)->String:
	var text:=plain(raw)
	if not text.trim_prefix(char(96).repeat(3)+"json").strip_edges().begins_with("{"):return text
	var record:=_record(text)
	if record.is_empty():record=MEND.envelope(text)
	return record.speech if record.get("speech","")!="" else text


## {"speech","steps"} when the reply holds a list of steps, else empty.
static func _record(text:String)->Dictionary:
	var from:=text.find("{")
	var to:=text.rfind("}")
	if from<0:return {}
	if to<=from:to=text.length()-1
	var body:=text.substr(from,to-from+1)
	var data:Variant=_json(body)
	if data==null:data=_json(_structural(body))
	if data==null:data=_json(_structural(body)+"}")
	if data==null:data=_json(_structural(body)+"]}")
	if not data is Dictionary:return _loose(body)
	var speech:=""
	var steps:Variant=null
	for key:Variant in data:
		var name:=str(key).to_lower().strip_edges()
		if name in MEND.SPEECH and data[key] is String and speech=="":speech=data[key]
		elif name in KEYS and steps==null:
			if name=="program" and data[key] is Array and not data[key].all(func(row:Variant)->bool:return row is Dictionary or row is String and _flat(row)):continue
			if name=="program" and not data[key] is Array:
				if data[key] is String and _flat(data[key]):steps=data[key]
				# {"give_ride":{"to":"home"}}: one tool with its values.
				elif data[key] is Dictionary and data[key].size()==1 and data[key].values()[0] is Dictionary and _rx("^[a-z]+(?:_[a-z]+)*$").search(str(data[key].keys()[0]))!=null:
					var values:Dictionary=data[key].values()[0]
					steps=[str(data[key].keys()[0])+"("+", ".join(PackedStringArray(values.keys().map(func(k:Variant)->String:return str(k)+"="+str(values[k]))))+")"]
				continue
			steps=data[key]
	if steps==null:return {}
	# Two lists in one reply: nobody can say which one she meant.
	if _rx("[{,]\\s*\"(?:do|steps|program|actions)\"\\s*:").search_all(_structural(body)).size()>1:steps=[]
	if speech=="":speech=(text.left(from)+" "+text.substr(to+1)).replace(char(96).repeat(3)+"json","").replace(char(96),"").strip_edges()
	return {"speech":speech.strip_edges(),"steps":_list(steps)}


## What the game knows this turn and the list does not say.
func know(now:Dictionary)->RefCounted:
	_indoors=now.get("indoors",false)
	_following=now.get("following",false)
	_seated=now.get("seated",false)
	_staying=now.get("staying",false)
	_said=str(now.get("words","")).to_lower()
	if now.has("spending"):_spending=now.spending
	return self


static func _json(text:String)->Variant:
	var parser:=JSON.new()
	return parser.data if parser.parse(text)==OK else null


## Full-width signs outside her words, and commas too many.
static func _structural(text:String)->String:
	var out:=""
	var quote:=""
	var i:=0
	while i<text.length():
		var c:=text[i]
		i+=1
		if quote!="":
			if c=="\\" and i<text.length():
				out+=c+text[i]
				i+=1
				continue
			var closes:=c==quote or quote=='"' and c in ["”","＂","“"]
			if closes and _rx("^\\s*(?:[,:\\]}，：］｝]|$)").search(text.substr(i))!=null:
				quote=""
				out+='"'
			elif c=='"':out+='\\"'
			elif c=="\n":out+="\\n"
			elif c=="\t":out+="  "
			else:out+=c
			continue
		if c in ['"',"“","”","„","＂"]:
			quote='"'
			out+='"'
		elif c=="'":
			quote="'"
			out+='"'
		else:out+=FULL.get(c,c)
	return _rx(r",(\s*[}\]])").sub(out,"$1",true)


## The record is past repair, but its two fields can still be told apart.
static func _loose(body:String)->Dictionary:
	var text:=halfwidth(body)
	var list:=_rx("(?is)[\"']?\\b(?:do|steps)\\b[\"']?\\s*:\\s*\\[(.*?)(\\]|\\z)").search(text)
	if list==null:return {}
	var said:=_rx("(?is)[\"']?\\b(?:"+"|".join(PackedStringArray(MEND.SPEECH))+")\\b[\"']?\\s*:\\s*\"(.*?)\"\\s*(?:,|\\}|\\z)").search(text)
	if said==null:return {}
	# A list that was cut off runs nothing. Her line stands.
	if list.get_string(2)=="":return {"speech":said.get_string(1),"steps":[]}
	var steps:=[]
	for part:RegExMatch in _rx(r"[A-Za-z_]\w*\s*\([^()]*\)").search_all(list.get_string(1)):steps.append(part.get_string())
	return {"speech":said.get_string(1),"steps":steps}


## A program field that holds nothing but bare calls.
static func _flat(text:String)->bool:
	var code:=halfwidth(text)
	if "=" in code and _rx(r"(?m)^\s*\w+\s*=(?!=)").search(code)!=null or ":" in code and _rx(r"(?m)^\s*(?:for|try|def|with|if|else)\b").search(code)!=null:return false
	return _rx(r"^\s*(?:\d+[.)]\s*|[-*]\s*)?\w+\s*\([^()]*\)\s*(?:(?:->|;|,|\n|\s+then\s+|\s+and then\s+)\s*\w+\s*\([^()]*\)\s*)*;?\s*$").search(code)!=null


static func _list(value:Variant)->Array:
	var out:=[]
	if value is Dictionary:value=[value]
	if value is String:
		if value.strip_edges()=="":return []
		value=[value]
	if not value is Array:return []
	for row:Variant in value:
		if row is Dictionary:
			var call:=_object_call(row)
			if call!="":out.append(call)
		elif row is String:out.append_array(_split(row))
	return out


## {"tool":"follow","args":{"side":"left"}}, {"name":"go","arguments":["market"]}, {"follow":"left"}
static func _object_call(row:Dictionary)->String:
	var name:=""
	var given:Variant=null
	for key:String in ["tool","name","call","action","function","step","do"]:
		if row.get(key) is String:name=row[key];break
		if row.get(key) is Dictionary and row[key].get("name") is String:return _object_call(row[key])
	for key:String in ["args","arguments","parameters","params","input","with"]:
		if row.has(key):given=row[key];break
	if name=="" and row.size()==1:
		name=str(row.keys()[0])
		given=row.values()[0]
	elif given==null:
		given=row.duplicate()
		for key:Variant in row:
			if row[key] is String and row[key]==name:given.erase(key)
	if "(" in name:return name
	if given is String and given.begins_with("{"):given=_json(given)
	var parts:=PackedStringArray()
	if given is Dictionary:
		for key:Variant in given:
			if given[key]!=null:parts.append(str(key)+"="+_plain_value(given[key]))
	elif given is Array:
		for item:Variant in given:parts.append(_plain_value(item))
	elif given!=null and not given is bool:parts.append(_plain_value(given))
	return name+"("+", ".join(parts)+")"


static func _plain_value(value:Variant)->String:
	if value is Array:return "["+",".join(PackedStringArray(value.map(func(v:Variant)->String:return _plain_value(v))))+"]"
	if value is float and value==floorf(value):return str(int(value))
	return str(value)


## "cook(toast); set_out()" is two steps, "a(), b()" too.
static func _split(text:String)->Array:
	var code:=halfwidth(text)
	if _rx(r"(?m)^\s*\w+\s*=(?!=)|^\s*(?:for|try|def|with|except)\b").search(code)!=null:return [code]
	var out:=[]
	var depth:=0
	var part:=""
	for i in code.length():
		var c:=code[i]
		if c in "([":depth+=1
		elif c in ")]":depth=maxi(0,depth-1)
		if depth==0 and (c in ";\n" or c=="," and part.strip_edges().ends_with(")") or c==">" and part.ends_with("-")):
			if part.trim_suffix("-").strip_edges()!="":out.append(part.trim_suffix("-").strip_edges())
			part=""
			continue
		part+=c
	if part.strip_edges()!="":out.append(part.strip_edges())
	return out


func _fail(reason:String)->String:
	if error=="":error=reason
	return ""


func _var(kind:String)->String:
	_serial+=1
	return kind.replace(":","_")+str(_serial)


func _put(code:String,kind:="",name:="")->void:
	_lines.append({"code":code,"kind":kind,"var":name})


func translate(lines:Array,menu:Dictionary)->String:
	error=""
	_ops=C.list(menu)
	var rows:=[]
	for line:Variant in lines:
		if line is Dictionary:rows.append(_object_call(line))
		else:rows.append_array(_split(str(line)))
	for i in lines.size()-1:
		# Indented lines under a header are a real program too.
		if str(lines[i]).strip_edges().ends_with(":") and str(lines[i+1]).begins_with(" "):return "\n".join(PackedStringArray(lines.map(func(s:Variant)->String:return halfwidth(str(s)))))
	# Someone wrote a real program into the list. The ordinary reader takes it.
	for row:String in rows:
		if _rx(r"(?m)^\s*\w+\s*=(?!=)|^\s*(?:for|try|def|with|except)\b").search(row)!=null:return "\n".join(PackedStringArray(lines.map(func(s:Variant)->String:return halfwidth(str(s)))))
	var steps:=[]
	for row:String in rows:
		var times:=_rx(r"(?i)^\s*repeat\s*\(?(\d+)\)?(?:\s*times)?\s*[:,]\s*(.+?)\s*$").search(row)
		var step:=_step(times.get_string(2) if times!=null else row)
		if step.is_empty():continue
		for turn in clampi(int(times.get_string(1)),1,8) if times!=null else 1:steps.append(step.duplicate(true))
	var returns:=steps.any(func(s:Dictionary)->bool:return s.op in ["go","fly_to","lead"] and s.args.any(func(a:String)->bool:return _word(a) in BACK))
	if returns and _ops.has("mark_position"):
		_put("start0 = mark_position()")
		_have["start"]="start0"
	# Ending the company ends the program, so it comes last. A new stay or walk
	# together replaces the old one by itself.
	for i in steps.size()-1:
		if steps[i].op!="leave" or steps[i].test!="":continue
		var parting:Dictionary=steps.pop_at(i)
		if not steps.slice(i).any(func(s:Dictionary)->bool:return s.op in ["wait","follow","join","leave","go_home","regroup"]):steps.append(parting)
		break
	for i in range(1,steps.size()):
		if steps[i].test in ["failed","not found","not done","not ok"] and steps[i-1].test=="":steps[i].test="else"
	steps=_between(steps)
	var before:=0
	for i in steps.size():
		var step:Dictionary=steps[i]
		var at:=_lines.size()
		if step.test=="else" and i>0 and steps[i-1].test=="":
			# "else" after a plain step: only if that step could not be done.
			var tried:=_lines.slice(before)
			_lines.resize(before)
			_put("try:")
			for made:Dictionary in tried:
				made.code="    "+str(made.code).replace("\n","\n    ")
				_lines.append(made)
			step.test="except"
			at=_lines.size()
			_have.clear()
			_names.clear()
		elif step.test=="else" and i>0 and steps[i-1].test=="except":step.test=""
		before=at
		if step.test not in ["","else","except"]:step.test=_seen(step.test)
		at=_lines.size()
		var rest:=steps.slice(i+1)
		_emit(step,rest.is_empty() or step.test!="" and not rest.any(func(s:Dictionary)->bool:return s.test==""),rest)
		if error!="":return ""
		if step.test=="":continue
		# The whole expansion of a conditional step belongs under its test.
		var head:String="else:" if step.test=="else" else "except Unavailable:" if step.test=="except" else "if "+str(step.test)+":"
		var body:=_lines.slice(at)
		_lines.resize(at)
		_lines.append({"code":head,"kind":"","var":""})
		for made:Dictionary in body if not body.is_empty() else [{"code":"pass","kind":"","var":""}]:
			made.code="    "+str(made.code).replace("\n","\n    ")
			_lines.append(made)
		_have.clear()
		_names.clear()
		if returns:_have["start"]="start0"
	return "\n".join(PackedStringArray(_lines.map(func(r:Dictionary)->String:return r.code)))


## Steps the game needs between two that she wrote: let go of a door before walking on, get up before leaving,
## and nobody who was asked to stay ends the company instead.
func _between(steps:Array)->Array:
	# She cannot walk behind the player and show the way at once.
	if steps.any(func(s:Dictionary)->bool:return s.op=="lead"):steps=steps.filter(func(s:Dictionary)->bool:return s.op not in ["follow","join"] or s.test!="")
	# Once home there is nothing left to wait for.
	for i in steps.size():
		if steps[i].op=="go_home" and steps[i].test=="" and steps.slice(i+1).all(func(s:Dictionary)->bool:return s.op in ["wait","delay","leave"] and s.test==""):
			steps=steps.slice(0,i+1)
			break
	var out:=[]
	var holding:=false
	var seated:=_seated
	for i in steps.size():
		var step:Dictionary=steps[i]
		# Her own idea to go to the market first: only when no stall is here.
		if step.op=="go" and step.test=="" and not _ops.has("buy") and _ops.has("choices") and i+1<steps.size() and steps[i+1].op=="buy" and not step.args.is_empty() and _place(_word(step.args[0]))!="":
			_market=_place(_word(step.args[0]))
			if not _market in _said and not _word(step.args[0]) in _said:continue
			_market=""
		if step.op=="leave" and _staying and _ops.has("wait"):step={"op":"wait","said":"wait","args":[],"named":{},"test":step.test}
		# "I'll join you" on a walk is walking along.
		if step.op=="join" and step.said=="join" and step.args.is_empty() and _ops.has("follow") and not steps.any(func(s:Dictionary)->bool:return s.op=="follow"):step=step.merged({"op":"follow","said":"follow"},true)
		# "go(chair)", "sit_down()": on the chair, not on the floor in front of it.
		if step.op=="sit_down" and _ops.has("sit") and not out.is_empty() and out[-1].op=="go" and out[-1].args.any(func(a:String)->bool:return Array(_word(a).split("_")).any(func(w:String)->bool:return w in ["seat","chair","stool","bench","sofa","couch","cushion"])):step=step.merged({"op":"sit","said":"sit"},true)
		if step.test=="":
			if holding and step.op in MOVES and _ops.has("release"):
				if _ops.has("cross") and not out.any(func(s:Dictionary)->bool:return s.op=="cross"):out.append({"op":"cross","said":"cross","args":[],"named":{},"test":""})
				out.append({"op":"release","said":"release","args":[],"named":{},"test":""})
				holding=false
			if seated and step.op=="go_home" and _ops.has("stand"):out.append({"op":"stand","said":"stand","args":[],"named":{},"test":""})
			if step.op=="hold":holding=true
			elif step.op=="release":holding=false
			if step.op in ["sit","sit_down","lie_down"]:seated=true
			elif step.op in MOVES or step.op=="stand":seated=false
		out.append(step)
	return out


static func _word(value:String)->String:
	var word:=value.strip_edges()
	while word.length()>1 and word[0] in ["'",'"'] :word=word.substr(1)
	while word.length()>0 and word[-1] in ["'",'"']:word=word.left(-1)
	word=_rx(r"[\s\-]+").sub(word.strip_edges().to_lower().replace("'",""),"_",true)
	for lead:String in ["the_","a_","an_"]:word=word.trim_prefix(lead)
	return word


## One written step as {op, args, named, test}.
func _step(raw:String)->Dictionary:
	var text:=halfwidth(raw).replace(char(96),"").strip_edges()
	text=_rx(r"^(?:[-*•]+|\d+\s*[.)])\s*").sub(text,"")
	text=text.trim_suffix(",").trim_suffix(".").trim_suffix(";").strip_edges()
	while text.length()>1 and text[0] in ["'",'"'] and text[-1]==text[0]:text=text.substr(1,text.length()-2).strip_edges()
	var test:=""
	var when:=_rx(r"(?i)^(if|elif|else|otherwise|unless)\b\s*(.*?)\s*(?::|\bthen\b)\s*(.+)$").search(text)
	if when==null:when=_rx(r"(?i)^(if|unless)\s+((?:not\s+)?\w+)\s*,\s*(.+)$").search(text)
	if when!=null:
		text=when.get_string(3).strip_edges()
		if when.get_string(1).to_lower() in ["else","otherwise"]:test="else"
		else:
			test=_test(when.get_string(2))
			if when.get_string(1).to_lower()=="unless":test="not ("+test+")"
	var made:=_rx(r"^(?:\w+\.)?([A-Za-z_]\w*)\s*\((.*)\)\s*$").search(text)
	var name:=""
	var inside:=""
	if made!=null:
		name=made.get_string(1).to_lower()
		inside=made.get_string(2)
	else:
		var bare:=_rx(r"^([A-Za-z_]\w*)[\s:]*(.*)$").search(text)
		if bare==null:return {}
		name=bare.get_string(1).to_lower()
		inside=bare.get_string(2).trim_prefix("(").trim_suffix(")").strip_edges()
		# Two words that are one name: "sit down", "go home".
		var two:=name+"_"+_word(inside).get_slice("_",0)
		if _ops.has(API.canonical(two)) or _ops.has(two):
			name=two
			inside=""
	if name in MEND.TALK and not _ops.has(name):return {}
	# "back(1)", "step_left()": a direction written as the tool.
	var toward:=name.trim_prefix("step_").trim_prefix("move_")
	if toward in ["back","backward","backwards","left","right","forward","forwards"] and not _ops.has(name) and _ops.has("step"):
		name="step"
		inside=toward.trim_suffix("s").trim_suffix("ward") if toward.begins_with("back") else toward.trim_suffix("s")
	var op:=_op(name,inside)
	var args:=[]
	var named:={}
	for part:String in MEND._arguments(inside):
		var label:=_rx(r"^([A-Za-z_]\w*)\s*[=:]\s*(.+)$").search(part)
		if label!=null:named[label.get_string(1).to_lower()]=_inner(label.get_string(2).strip_edges())
		elif part.strip_edges()!="":args.append(_inner(part.strip_edges()))
	return {"op":op,"said":name,"args":args,"named":named,"test":test}


## "lead(find_place(market))": the search is done for her, so only the name counts.
static func _inner(value:String)->String:
	var call:=_rx(r"^(\w+)\s*\((.*)\)$").search(value)
	if call==null:return value
	var parts:=MEND._arguments(call.get_string(2)).map(func(p:String)->String:return _word(p.get_slice("=",p.get_slice_count("=")-1)))
	if parts.is_empty():return call.get_string(1).trim_prefix("find_").trim_prefix("get_")
	return parts[1]+"_"+parts[0] if parts.size()>1 and parts[1] in ["left","right","free","occupied","open","awake","for_sale"] else parts[0]


static func _test(raw:String)->String:
	var text:=raw.strip_edges().replace("&&"," and ").replace("||"," or ").replace("!","not ")
	text=_rx(r"(?i)\b(?:the\s+)?(?:player|you|user|they)(?:\s+is|\s+are|'re|\.is_|\.)\s*").sub(text,"",true)
	text=_rx(r"(?i)\basleep\b").sub(text,"not awake",true)
	text=_rx(r"(?i)\bis_awake\b(?:\(\))?|\bawake\(\)").sub(text,"awake",true)
	return text.strip_edges()


## "if free: sit()": a word about the thing just named, not about the player.
func _seen(test:String)->String:
	var out:=_rx(r"\b(?:pony|friend|seat|chair|door|food|thing|it|item)\.(?=[a-z])").sub(test,"",true)
	var looked:=""
	for row:Dictionary in _lines:
		if row.kind=="one":looked=row.var
	if out in ["found","something_found","any"] and looked!="":return looked+" is not None"
	var about_thing:=out!=test and looked!=""
	test=out
	for m:RegExMatch in _rx(r"(?<![\w.])([a-z_]+)\b(?!\s*\()").search_all(test):
		var word:=m.get_string(1)
		if word in ["not","and","or","true","false","none"] or word in FACTS and not about_thing:continue
		if word in C.VM.EXPR.SUPPLIES and _ops.has("pantry"):
			if not _have.has("pantry"):
				_put("pantry0 = pantry()")
				_have["pantry"]="pantry0"
			out=_rx(r"(?<![\w.])"+word+r"\b").sub(out,str(_have.pantry)+"."+word,true)
		elif word in C.VM.EXPR.FIELDS and _ops.has("check"):
			var about:=""
			for row:Dictionary in _lines:
				if row.kind in ["one","seat","person","pony","door","surface","object","item","station","food"]:about=row.var
			if about=="":about=_thing("seat" if word in ["free","occupied"] else "door" if word=="open" else "person","")
			if about=="":continue
			if not _have.has("report:"+about):
				_put("report"+about+" = inspect("+about+")")
				_have["report:"+about]="report"+about
			out=_rx(r"(?<![\w.])"+word+r"\b").sub(out,"report"+about+"."+word,true)
	return _rx(r"==\s*([a-z_]+)\b").sub(out,'== "$1"',true) if "report" in out else out


func _op(name:String,inside:="")->String:
	if _ops.has(name):
		if name=="look" and _ops.has("face") and _word(inside) not in ["held_item","vase","item"]:return "face"
		return name
	var short:=API.canonical(name)
	if _ops.has(short):return short
	for op:String in _ops:
		if _ops[op].owner==name:return op
	for op:String in WORDS:
		if name in WORDS[op] and _ops.has(op):return op
	for op:String in WORDS:
		if name in WORDS[op]:return op
	return short


func _number(value:String)->float:
	var found:=_rx(r"-?\d+(?:\.\d+)?").search(value)
	if found==null:return NAN
	var n:=found.get_string().to_float()
	return n*60. if _rx(r"(?i)\d\s*(?:m|min|mins|minute|minutes)$").search(value.strip_edges())!=null and not value.strip_edges().ends_with("m") else n


## The variable that holds a thing, made now if she only named it.
func _thing(kind:String,word:String)->String:
	if word!="" and _names.has(word) and _fits=="":return _names[word]
	var maker:=""
	var type:=kind
	if word in PLAYER:maker='find_nearest("player")';type="person"
	elif word in BACK and _have.has("start"):return _have.start
	elif word in ["it","there","that","this","them_all"] and _have.has(kind):return _have[kind]
	elif kind=="releasable" and _have.has("releasable"):return _have.releasable
	elif kind in ["batch","copy","instrument","event","site","seat_pair","choice"] and _have.has(kind) and word in ["","batch","food","dish","book","copy","instrument"]:return _have[kind]
	elif kind=="batch":
		if _have.has("batch"):return _have.batch
	elif word in ["door","gate","doorway","entrance"] or kind in ["door","releasable"] and word=="":
		if _have.has("door"):return _have.door
		maker="find_door()" if _ops.has("find_door") and word!="gate" else 'find_nearest("door")'
		type="door"
	elif kind=="seat" or word in ["seat","chair","stool","bench","sofa","couch","cushion"]:
		if _have.has("seat") and word in ["","seat","chair","stool","bench"]:return _have.seat
		var side:=""
		for s:String in ["left","right"]:
			if s in word.split("_"):side=', side="'+s+'"'
		var near:=', near="player"' if word in ["next_to_player","beside_player","next_to_you","beside_you","near_player"] else ""
		maker='find_nearest("seat", where="free"'+side+near+")"
		type="seat"
	elif word in ["outside","exit","out","outdoors"] and _ops.has("exit"):maker="find_exit()";type="exit"
	elif word in SURFACES and (kind=="surface" or _ops.has("surface")):
		var fits:=', fit="'+_fits+'"' if _fits!="" else ', fit="book"' if kind=="surface" and _ops.has("copy") else ""
		maker='find_surface(kind="'+str(SURFACES[word])+'"'+fits+")"
		type="surface"
	elif kind=="surface":
		if _have.has("surface"):return _have.surface
		maker='find_surface(kind="table")'
	elif kind=="copy" or word=="borrowed_book":
		maker="copy()" if _ops.has("copy") else "find_book()"
		type="copy"
	elif kind=="instrument" or word in ["harp","piano","guitar","drum","drums"]:
		maker='find_instrument(kind="'+word+'")' if word!="" else "find_instrument()"
		type="instrument"
	elif kind in ["person","pony"] and word in ["","pony","friend","someone","anyone","somebody","guest"]:
		maker='find_nearest("pony", where="awake")' if kind=="pony" or word!="" else 'find_nearest("player")'
	elif kind=="group":maker="guests()"
	elif kind=="site":maker="agreed_site()"
	elif kind=="event":maker="watch(arrival)"
	elif kind=="item" and _ops.has("find_item"):
		if word=="" and _have.has("item"):return _have.item
		maker='find_item("'+(word if word!="" else "vase")+'")'
		type="item"
	elif word in ["who","whoever","visitor","noise"] and _have.has("event") and _ops.has("who"):maker="who("+str(_have.event)+")"
	else:
		var spot:="" if kind=="object" else _place(word)
		if spot!="":
			maker='find_place("'+spot+'")'
			type="place"
		elif word!="" and _ops.has("one"):
			var side:=""
			var bare:=word
			for s:String in ["left","right","free","occupied","open","awake","for_sale","available"]:
				if bare.begins_with(s+"_") or bare.ends_with("_"+s) or bare.ends_with("_on_the_"+s):
					side=', where="'+s+'"'
					bare=bare.trim_prefix(s+"_").trim_suffix("_on_the_"+s).trim_suffix("_"+s)
			if bare in ["pony","friend"] and side=="":side=', where="awake"'
			var kinds:Array=MEND._domain(_ops.one,"kind")
			if bare not in kinds and MEND._closest(bare,kinds)!="":bare=MEND._closest(bare,kinds)
			maker='find_nearest("'+bare+'"'+side+")"
	if maker=="":return ""
	var name:=_var(type)
	_put(name+" = "+maker,type,name)
	_have[type]=name
	if word!="":_names[word]=name
	return name


func _place(word:String)->String:
	if word=="" or not _ops.has("place"):return ""
	var names:Array=MEND._domain(_ops.place,"place")
	if word in names:return word
	var address:=CIVIC.exact(word.replace("_"," "))
	if address!="" and address in names:return address
	if word in HOME:
		for home:String in ["home","own_home","my_home"]:
			if home in names:return home
	var kinds:Array=MEND._domain(_ops.one,"kind") if _ops.has("one") else []
	return "" if word in kinds else MEND._closest(word,names)


static func _listed(domain:Variant)->Array:
	if not domain is Dictionary:return []
	for key:String in ["series","notes"]:
		if domain.get(key) is Array:return domain[key]
	return []


## The value for one slot as source text, or "" when it cannot be one.
func _value(slot:String,spec:Dictionary,raw:String)->String:
	var domain:Variant=spec.domain
	var word:=_word(raw)
	if domain is Vector2:
		var n:=_number(raw)
		if is_nan(n):return ""
		n=clampf(n,domain.x,domain.y)
		return str(int(n)) if n==floorf(n) else str(n)
	var listed:Array=_listed(domain)
	if domain is Dictionary and domain.has("open"):
		if word in domain.open:return '"'+word+'"'
		var near:=MEND._closest(word,domain.open)
		return '"'+(near if near!="" else word)+'"' if C.VM.identifier(word) else ""
	if not listed.is_empty():
		var items:=PackedStringArray()
		for part:String in MEND._arguments(raw.strip_edges().trim_prefix("[").trim_suffix("]").replace(" ",",") if not "," in raw else raw.strip_edges().trim_prefix("[").trim_suffix("]")):
			var one:=part.strip_edges().trim_prefix('"').trim_suffix('"').trim_prefix("'").trim_suffix("'")
			if one in listed:items.append('"'+one+'"')
			elif _word(one) in listed:items.append('"'+_word(one)+'"')
			elif one.to_upper() in listed:items.append('"'+one.to_upper()+'"')
			elif MEND._closest(_word(one),listed)!="":items.append('"'+MEND._closest(_word(one),listed)+'"')
		return "["+", ".join(items.slice(0,int(domain.get("limit",16))))+"]" if not items.is_empty() else ""
	if domain is Array:
		if word in domain:return '"'+word+'"'
		for item:Variant in domain:
			if (item is int or item is float) and _number(raw)==float(item):return str(item)
			if item is String and item.to_lower()==word:return '"'+item+'"'
		if word in PLAYER and "player" in domain:return '"player"'
		var close:=MEND._closest(word,domain)
		if close!="" :return '"'+close+'"'
		var address:=CIVIC.exact(word.replace("_"," "))
		return '"'+address+'"' if address!="" and address in domain else ""
	if domain is String or spec.type!="":
		var kind:String=spec.type if spec.type!="" else {"target":"object","item":"item"}.get(slot,"object")
		if raw.strip_edges() in ["true","false","True","False"]:return raw.strip_edges().capitalize()
		return _thing(kind,word)
	return ""


func _emit(step:Dictionary,last:bool,rest:Array)->void:
	var op:String=step.op
	var spec:Dictionary=_ops.get(op,{})
	var first:=_word(step.args[0]) if not step.args.is_empty() else ""
	if step.args.is_empty() and step.named.size()==1:first=_word(str(step.named.values()[0]))
	# Everyday requests that are another tool in this game.
	if op in ["go","go_home"] and first in HOME+([""] if op=="go_home" else []):
		_at_home=true
		if (last or _place("home")=="") and _ops.has("go_home"):
			_put("go_home()")
			return
		if not rest.is_empty() and rest[0].op=="sit":return
		op="go"
		first="home"
		step.args=["home"]
		spec=_ops.get("go",{})
	if op in ["go","follow"] and first in PLAYER and _ops.has("follow") and (op=="follow" or last):
		_put("follow()")
		return
	if op=="fly_to" and first=="" and step.said=="fly_home":first="home"
	# "go(back)" before she has gone anywhere is one step backwards.
	if op=="go" and first in ["left","right","forward"] and _ops.has("step"):
		op="step"
		spec=_ops.step
	# Coming closer first is a courtesy. If she cannot stand right there, the rest still happens.
	if op=="go" and first in PLAYER and not last and step.test=="":
		_put('try:\n    walk_to(find_nearest("player"))\nexcept Unavailable:\n    pass')
		return
	if op=="go" and first in ["back","backward","backwards"] and _ops.has("step") and not _lines.any(func(r:Dictionary)->bool:return "walk_to(" in str(r.code) or "fly_to(" in str(r.code)):
		op="step"
		spec=_ops.step
		step.args=["back"]
	if op=="give_item" and spec.is_empty() and _ops.has("offer") and _have.has("batch"):
		op="offer"
		spec=_ops.offer
	if op=="display" and spec.is_empty() and _ops.has("put"):
		op="put"
		spec=_ops.put
	if op=="sit" and spec.is_empty() and _ops.has("sit_down") or op=="sit" and first in ["down","ground","floor","grass","here"] and _ops.has("sit_down") and not _ops.has("one"):
		_put("sit_down()")
		return
	if op=="buy" and spec.is_empty() and _ops.has("choices") and _ops.has("use") and (_spending==null or not _spending.is_empty()):
		_buy(step)
		return
	if spec.is_empty():
		# The reader names the missing tool; its repair drops only this step.
		_put(API.display(op,"python",false)+"("+", ".join(PackedStringArray(step.args))+")")
		return
	if op=="wait":
		var n:=_number(step.args[0] if not step.args.is_empty() else str(step.named.values()[0]) if not step.named.is_empty() else "")
		if last or not _ops.has("delay"):
			_put("hold_position("+("" if is_nan(n) else _value("seconds",spec.slots.seconds,str(n)) if spec.slots.has("seconds") else "")+")")
			return
		# "Wait ten seconds, then follow": the next step has to wait too.
		if _following:_put("hold_position()")
		_pause(5. if is_nan(n) else n)
		return
	if op=="delay":
		var n:=_number(step.args[0] if not step.args.is_empty() else str(step.named.values()[0]) if not step.named.is_empty() else "")
		_pause(1. if is_nan(n) else n)
		return
	if op=="offer":
		var batch:=_batch()
		if first in ["","guests","everyone","all","everybody","guest"] and _ops.has("guests"):
			_put("for guest0 in guests():\n    "+("if available(guest0):\n        " if _ops.has("available") else "")+"offer_portion("+batch+", guest0)")
			return
		_put("offer_portion("+batch+", "+_thing("person",first if first not in ["","batch","food"] else "player")+")")
		return
	if op=="fly_to" and _indoors and not _flew and _ops.has("exit"):
		_put("exit0 = find_exit()","exit","exit0")
		_put("walk_to(exit0)")
	if op=="fly_to":_flew=true
	var all:Array=step.args.map(func(a:String)->String:return _word(a))+step.named.values().map(func(a:String)->String:return _word(a))
	for a:String in all:
		for every:String in ["all_","every_","each_"]:
			if a.begins_with(every) and op in ["face","check","go"] and _ops.has("all"):
				var kind:=MEND._closest(a.trim_prefix(every).trim_suffix("s"),MEND._domain(_ops.all,"kind"))
				if kind=="" and a.trim_prefix(every) in ["ponies","friends"]:kind="pony"
				if kind!="":
					_put('for each0 in find_all("'+kind+'"):\n    '+API.display(op,"python",false)+"(each0)")
					return
	if op=="available" and _ops.has("guests"):
		_put("guests0 = guests()")
		_put("available(guests0[0])")
		return
	if op=="check" and _ops.has("face") and first!="" and first not in SURFACES:
		var seen:=_thing("object",first)
		if seen!="" and _have.values().has(seen) and not seen.begins_with("place"):_put("face("+seen+")")
	if op=="seats":
		var two:=all.any(func(a:String)->bool:return a in PAIR)
		var near:=""
		for a:String in all:
			if a in HOME:near="home"
			elif a in MEND._domain(spec,"near"):near=a
		_put("seats0 = find_seats(party="+("2" if two else "1")+(', near="'+near+'"' if near!="" else "")+")")
		_have["seat_pair" if two else "seat"]="seats0[0]"
		return
	if op in ["look","borrow_player"] and _ops.has("one"):
		_put('held0 = find_nearest("held_item", near="player")')
		_put(op+"(held0)")
		return
	if op=="display" and _ops.has("find_surfaces"):
		var thing:=_thing("item","" if first in SURFACES else first)
		var only:=""
		for a:String in all:
			if a in SURFACES and SURFACES[a] in MEND._domain(_ops.find_surfaces,"only"):only=', only="'+str(SURFACES[a])+'"'
		_put("spots0 = find_surfaces("+thing+only+")")
		var turned:=all.filter(func(a:String)->bool:return _word(a) in ["room","player","blue_in"])
		_put("display("+thing+", spots0[0]"+(', face="'+_word(turned[0])+'"' if not turned.is_empty() else "")+")")
		return
	if op=="use" and step.args.size()+step.named.size()==1 and _ops.has("choices"):
		_put("choices0 = choices("+_thing("object",first)+")")
		_put("use(choices0[0])")
		return
	if op=="sit" and _ops.has("seats") and all.any(func(a:String)->bool:return a in PAIR):
		var near:="home" if all.any(func(a:String)->bool:return a in HOME) or _at_home else "here"
		_put("for seat0 in find_seats(party=2, near=\""+near+"\"):\n    try:\n        walk_to(seat0)\n        sit(seat0)\n        break\n    except Unavailable:\n        continue")
		return
	if op=="until":
		var events:Array=MEND._domain(spec,"event")
		if not all.any(func(a:String)->bool:return a in events or MEND._closest(a,events)!="" or a in ["free","seat_free","empty","vacant"]):
			# "until the player returns", "until my friend is through": say it with an event the game has.
			if _have.has("releasable") and _ops.has("cross") and not all.any(func(a:String)->bool:return "return" in a or "back" in a):_put("wait_for_crossing("+str(_have.releasable)+")" if str(_have.releasable)!="" else "wait_for_crossing()")
			elif _ops.has("wait"):_put("hold_position()")
			return
	if op=="until" and all.any(func(a:String)->bool:return a in ["free","seat_free","empty","vacant"]) and _ops.has("one"):
		var span:=""
		for a:String in step.args+step.named.values():
			if not is_nan(_number(a)):span=_value("seconds",spec.slots.seconds,a) if spec.slots.has("seconds") else ""
		_put('seat0 = find_nearest("seat", where="occupied")',"seat","seat0")
		_put('wait_until("free", target=seat0, seconds='+("60" if span=="" else span)+")")
		_have.seat="seat0"
		return
	if op in ["go","check"] and _ops.has("surface") and first in SURFACES:
		for a:String in all:
			for size:String in ["cup","plate","book"]:
				if a==size or a.ends_with("_"+size) or size=="cup" and a in ["teacup","mug"]:_fits=size
		var found:=_thing("surface",first)
		_fits=""
		_put(API.display(op,"python",false)+"("+found+")")
		return
	if op=="sit" and first!="" and not first in ["left","right","seat","chair"] and _place(first)!="":
		_put("walk_to("+_thing("place",first)+")")
		_have.erase("seat")
		step.args=[]
		step.named={}
	if op=="sit":
		for a:String in all:
			if a.split("_").has("left") or a.split("_").has("right"):
				step.args=[a]
				step.named={}
	var values:=[]
	var used:={}
	for label:String in step.named:
		var slot:=_slot_name(label,spec.slots,used)
		if slot!="":used[slot]=step.named[label]
	for raw:String in step.args:
		var slot:=""
		for name:String in spec.slots:
			if used.has(name) or name=="site":continue
			var domain:Variant=spec.slots[name].domain
			var fits:=true
			if domain is Vector2:fits=not is_nan(_number(raw)) and _rx(r"^\D{0,2}\d").search(_word(raw))!=null
			elif domain is Array:fits=_word(raw) in domain or domain.any(func(v:Variant)->bool:return not v is String and str(v)==_word(raw)) or MEND._closest(_word(raw),domain)!="" or _word(raw) in PLAYER and "player" in domain or CIVIC.exact(_word(raw).replace("_"," ")) in domain
			elif domain is Dictionary and domain.has("open"):fits=_word(raw) in domain.open or MEND._closest(_word(raw),domain.open)!=""
			elif not _listed(domain).is_empty():
				# A list takes this word and every loose one after it.
				raw="["+", ".join(PackedStringArray(step.args.slice(step.args.find(raw)).map(func(v:String)->String:return v.strip_edges().trim_prefix("[").trim_suffix("]"))))+"]"
			elif spec.slots[name].type=="place" and _word(raw) in PLAYER or raw.begins_with("["):fits=false
			elif not domain is Dictionary:fits=is_nan(raw.to_float()) or not raw.strip_edges().is_valid_float()
			if fits:
				slot=name
				break
		if slot!="":used[slot]=raw
		elif spec.slots.values().any(func(s:Dictionary)->bool:return s.required):
			for name:String in spec.slots:
				if spec.slots[name].required and not used.has(name) and not (spec.slots[name].type=="place" and _word(raw) in PLAYER):used[name]=raw;break
	for name:String in spec.slots:
		var field:Dictionary=spec.slots[name]
		if name=="site":continue
		var given:=""
		if used.has(name):given=_value(name,field,used[name])
		elif field.required and not field.domain is Array and not field.domain is Vector2 and not field.domain is Dictionary:
			given=_batch() if field.type=="batch" else _thing(field.type if field.type!="" else _default_kind(op),"")
		elif field.required and field.domain is Vector2:given=str(int(maxf(1.,field.domain.x)))
		elif field.required and field.domain is Array and field.domain.size()==1:given='"'+str(field.domain[0])+'"'
		if given=="":
			if used.has(name) and field.required:given='"'+_word(used[name])+'"'
			else:continue
		values.append(given if field.required and values.size()==spec.slots.keys().find(name) else name+"="+given)
	var call:=API.display(op,"python",false)+"("+", ".join(PackedStringArray(values))+")"
	var out:=str(spec.out)
	if out!="" and out not in ["bool","number"] and not out.begins_with("list"):
		var name:=_var(out)
		_put(name+" = "+call,out,name)
		_have[out]=name
	else:_put(call)
	if op=="hold":_have["releasable"]=_have.get("door","")
	if op=="play":_have["releasable"]=_have.get("instrument","")
	if op in ["go","fly_to","lead","leave","stand"]:_have.erase("seat")


## "buy(apple, 3)" at a stall: find it, read the offers, take the one that fits.
var _market:=""
func _buy(step:Dictionary)->void:
	var item:=""
	var price:=NAN
	var amount:=1
	for raw:String in step.args:
		if raw.strip_edges().is_valid_float() or not is_nan(_number(raw)) and _rx(r"^\d").search(raw.strip_edges())!=null:
			price=_number(raw)
		elif item=="":item=_word(raw)
	for label:String in step.named:
		if label in ["amount","count","quantity","n"]:amount=clampi(int(_number(step.named[label])),1,8)
		elif not is_nan(_number(step.named[label])):price=_number(step.named[label])
		elif item=="":item=_word(step.named[label])
	_put('stall0 = find_nearest("station")',"station","stall0")
	if _market!="":
		_put('if stall0 is None:\n    market0 = find_place("'+_market+'")\n    walk_to(market0)\n    stall0 = find_nearest("station")')
	_put("walk_to(stall0)")
	if _spending is Dictionary and _spending.has("limit"):
		var most:=float(_spending.limit)/amount
		price=most if is_nan(price) else minf(price,most)
	var test:='offer0.action == "buy" and offer0.available'
	if item!="":test+=' and offer0.item == "'+item+'"'
	if not is_nan(price):test+=" and offer0.price <= "+str(int(price))
	_put("for offer0 in choices(stall0):\n    if "+test+":\n        use(offer0, action=\"buy\", amount="+str(amount)+", price=offer0.price)\n        break")


func _default_kind(op:String)->String:
	return {"hold":"door","release":"door","cross":"door","sit":"seat","set_out":"batch","play":"instrument","face":"person","go":"person","put":"surface"}.get(op,"object")


func _batch()->String:
	if _have.has("batch"):return _have.batch
	return "batch0"


func _slot_name(label:String,slots:Dictionary,used:Dictionary)->String:
	if slots.has(label) and not used.has(label):return label
	for name:String in slots:
		if used.has(name):continue
		if slots[name].prefix==label or label in SLOT.get(name,[]):return name
	return ""


func _pause(seconds:float)->void:
	var span:Variant=_ops.delay.slots.seconds.domain if _ops.has("delay") else Vector2(.1,60.)
	var most:float=span.y if span is Vector2 else 60.
	var n:=maxf(seconds,span.x if span is Vector2 else .1)
	if n<=most:
		_put("delay("+(str(int(n)) if n==floorf(n) else str(n))+")")
		return
	var turns:=mini(8,ceili(n/most))
	_put("for turn0 in range("+str(turns)+"):\n    delay("+str(snappedf(minf(most,n/turns),.1)).trim_suffix(".0")+")")
