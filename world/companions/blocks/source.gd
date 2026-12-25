extends RefCounted
const CIVIC:=preload("res://world/navigation/civic_destinations.gd")
## Stage 1 removes harmless typography inside the isolated program field.
## Stage 2 applies a closed, deterministic vocabulary of syntax repairs.
## A proposed edit must still pass both the typed lowering and the VM.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const NOTATION:=preload("res://world/companions/blocks/notation.gd")
const VM:=preload("res://world/companions/program.gd")
const TASK_NAMES:={
	"follow_player":"follow","follow_me":"follow","followplayer":"follow","follw":"follow","folow":"follow",
	"follwo":"follow","folllow":"follow","follow_along":"follow",
	"walk_to":"go","walkto":"go","approach":"go","aproach":"go","approch":"go","move_to":"go","go_to":"go",
	"look_at":"face","face_towards":"face","look_toward":"face","turn_toward":"face",
	"hold_open":"hold","hold_door_open":"hold","hold_door":"hold","release_door":"release",
	"find_all":"all","find":"all","find_nearest":"one","nearest":"one","find_one":"one",
	"find_surface":"surface","find_surfaces":"find_surfaces","find_suface":"surface","find_surafce":"surface",
	"find_seats":"seats","find_place":"place","find_exit":"exit","inspect":"check","inspec":"check",
	"setout":"set_out","wait_until":"until","wait_for":"until","finish_visit":"finish","subject":"who",
	"offer_portion":"offer","watch_event":"watch","eligible":"available","put_copy":"put","take_copy":"take",
	"loan_copy":"copy","count_of":"count","exists":"known","size":"count","pause":"delay"
}
const PARAMS:={
	"send_pony":{"recipient":"pony","to":"target"},
	"follow":{"formation":"side","on":"side","destination":"to","location":"to"},
	"wait":{"seconds_s":"seconds","duration":"seconds","duration_s":"seconds"},
	"hover":{"duration":"seconds","duration_s":"seconds"},
	"delay":{"duration":"seconds","duration_s":"seconds"},
	"hold":{"door":"target"},"cross":{"door":"target","timeout":"seconds"},"release":{"door":"target"},
	"one":{"type":"kind","filter":"where","distance":"within","radius":"within"},
	"all":{"type":"kind","filter":"where","distance":"within","radius":"within"},
	"surface":{"size":"fit","type":"kind","fits":"fit"},
	"step":{"distance_m":"metres","meters":"metres"},"cook":{"quantity":"servings","portions":"servings","count":"servings"},
	"seats":{"count":"party"},"until":{"timeout":"seconds"},
	"affect":{"with":"effect","for":"hours"},"relieve":{"of":"effect","with":"effect"}
}
const GROUPS:=["free","occupied","awake","open","reachable","edible","for_sale","mine"]
const LIGHT_ACTIONS:=["go","face","check"]
const LEGACY:={"go":"approach","check":"inspect","until":"wait_for","exit":"find_exit","one":"one","surface":"find_surface","seats":"find_seats","who":"subject","hold":"hold_open","all":"find"}
const DOUBLE:=["“","”","„","＂"]
const SINGLE:=["‘","’","＇"]
var original:=""
var normalized:=""
var repaired:=""
var changes:=PackedStringArray()
var error:=""
var _raw:=PackedStringArray()
var _quoted:={}
var _quoted_at:={}
var _rewritten:=0
var _aliases:={}
var _declared:={}


func _edit(label:String)->void:
	_rewritten+=1
	if _rewritten>96:_reject("repair_limit")
	if label not in changes:changes.append(label)


func _reject(text:String)->void:
	if error=="":error=text


static func _lower(c:String)->bool:return c in "abcdefghijklmnopqrstuvwxyz"
static func _upper(c:String)->bool:return c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
static func _digit(c:String)->bool:return c in "0123456789"


static func snake(word:String)->String:
	var folded:=word.to_lower()
	if folded in TASK_NAMES or folded in C.ACTIONS or folded in C.TERMS or folded in C.CONTROLS or folded in ["left","right","player","behind","side","to","on","as","from","of","end","then","when","true","false","while","and","or","not","do","blocks","hb","hs"]:return folded
	var result:=""
	for i in word.length():
		var c:=word[i]
		if i>0 and _upper(c) and (_lower(word[i-1]) or i+1<word.length() and _upper(word[i-1]) and _lower(word[i+1])):
			result+="_"
		result+=c.to_lower()
	return result


func _unwrap(text:String)->String:
	var s:=text.strip_edges().replace("\r\n","\n").replace("\r","\n").replace("\u00a0"," ")
	if s!=text:_edit("whitespace")
	for c:String in DOUBLE:s=s.replace(c,'"')
	for c:String in SINGLE:s=s.replace(c,"'")
	for c:String in ["，","；","（","）","＝","≤","≥","≠","−","："]:
		if c in s:
			s=s.replace(c,{"，":",","；":";","（":"(","）":")","＝":"=","≤":"<=","≥":">=","≠":"!=","−":"-","：":":"}[c])
			_edit("punctuation")
	var fence:=char(96).repeat(3)
	var tick:=char(96)
	for i in 3:
		var previous:=s
		if s.begins_with(fence) and s.ends_with(fence) and s.length()>6:
			var content:=s.substr(3,s.length()-6)
			if content.get_slice("\n",0).strip_edges().to_lower() in ["","hs","hb","hoofscript","blocks","text","plain","plaintext","json"]:
				content=content.substr(content.find("\n")+1)
			if tick in content:_reject("nested_markdown");return ""
			s=content.strip_edges()
		elif s.begins_with(tick) and s.ends_with(tick) and s.count(tick)==2:s=s.substr(1,s.length()-2).strip_edges()
		elif s.begins_with("**") and s.ends_with("**") and s.length()>4:s=s.substr(2,s.length()-4).strip_edges()
		if previous==s:break
		_edit("outer Markdown")
	return s


func normalize(raw:String)->String:
	if original!="":_reject("reused_source");return ""
	original=raw
	if raw.to_utf8_buffer().size()>VM.MAX_BYTES:_reject("source_limit");return ""
	var s:=_unwrap(raw)
	var i:=0
	var count:=0
	var cases:=false
	while i<s.length() and error=="":
		if _raw.size()>=1024:_reject("token_limit");break
		var c:=s[i]
		i+=1
		if c in " \t":continue
		if c=="\n":
			if count>0 or _raw.is_empty() or _raw[-1] in ["{",",",";"]:continue
			c=";"
		if _lower(c) or _upper(c) or c=="_":
			var start:=i-1
			while i<s.length() and (_lower(s[i]) or _upper(s[i]) or _digit(s[i]) or s[i]=="_"):i+=1
			var word:=s.substr(start,i-start)
			if word.length()>40:_reject("token_length");break
			c=snake(word)
			if c!=word:cases=true
		elif _digit(c) or c=="." and i<s.length() and _digit(s[i]):
			var start:=i-1
			while i<s.length() and _digit(s[i]):i+=1
			if c!="." and i+1<s.length() and s[i]=="." and _digit(s[i+1]):
				i+=1
				while i<s.length() and _digit(s[i]):i+=1
			c=s.substr(start,i-start)
			if c.begins_with("."):c="0"+c;_edit("decimal")
			if c.length()>18:_reject("number_length")
		elif c in ["'",'"']:
			# Only enum literals are quotable. A quotation is never a
			# function, target handle, variable, condition or another program.
			var end:=s.find(c,i)
			if end<=i or end-i>40 or _raw.is_empty():_reject("not_enum");break
			var token:=s.substr(i,end-i)
			if token.strip_edges()!=token or "\n" in token:_reject("not_enum");break
			if _raw.size()>=2 and _raw[-1]=="(" and _raw[-2] in ["find_place","place","fly_to","walk_to","go","lead"]:
				var address:=CIVIC.exact(token)
				if address!="" and address!=token:
					_edit("public place spelling")
					token=address
			c=snake(token.replace(" ","_"))
			var contained:=RegEx.create_from_string(r"^\s+(?:not\s+)?in\s").search(s.substr(end+1))!=null
			if not VM.identifier(c) or _digit(c[0]) or not contained and _raw[-1] not in ["(",",","[","=","==","!=",":","on","to","where","follow","via","kind","from","for","near"]:
				_reject("not_enum");break
			if _raw[-1] in ["==","!="] or _raw[-1]=="=" and _raw.size()>=4 and _raw[-3]=="." and _tested(_raw.size()):
				var key:=""
				if _raw.size()>=4 and _raw[-3]==".":key=_raw[-2]
				elif _raw.size()>=5 and _raw[-4]=="[" and _raw[-2]=="]":key=_raw[-3]
				elif _raw.size()>=7 and _raw[-6]=="." and _raw[-5]=="get" and _raw[-4]=="(" and _raw[-2]==")":key=_raw[-3]
				if c in ["true","false","unknown","null","nil","none","not"] or VM.EXPR.FIELDS.get(key)!="name":
					_reject("not_enum");break
			_quoted[c]=true
			_quoted_at[_raw.size()]=true
			_edit("enum quotes")
			i=end+1
		elif i<s.length() and c+s[i] in ["->","==","!=",">=","<=","&&","||","//"]:
			c+=s[i]
			i+=1
		elif c in "([":count+=1
		elif c in ")]":count-=1
		elif c not in ",.:;{}+-*/%=<>!":_reject("unexpected_character");break
		if count<0 or count>12:_reject("unbalanced_delimiters");break
		if c==";" and not _raw.is_empty() and _raw[-1]==";":continue
		_raw.append(c)
	if cases:_edit("identifier case")
	if _raw.is_empty():_reject("empty")
	for k in _raw.size():
		var t:=_raw[k]
		var after:=_at(k+1)
		var before:=_at(k-1)
		if k in _quoted_at and (after in ["(",".",":","="] or before=="=" and _at(k-3) not in ["(",","] and not (_at(k-3)=="." and _tested(k))):
			_reject("quoted_instruction")
		if (after=="=" and before not in ["(",","]) or before in ["each","as","set","let","def","define"] or before=="->" and after not in ["{","do"] or after==":" and before in ["(",","]:
			_declared[t]=true
	for k:String in _quoted:
		if k in _declared:_reject("quoted_binding")
	normalized=_string(_raw)
	return normalized if error=="" else ""


## Is this word part of the test of an if, not of a statement after it?
func _tested(i:int)->bool:
	while i>0:
		i-=1
		if _raw[i]=="if":return true
		if _raw[i] in [";","then","do","else","{","}","end"]:return false
	return false


func _at(i:int)->String:
	return _raw[i] if i>=0 and i<_raw.size() else ""


static func _string(tokens:PackedStringArray)->String:
	var s:=""
	var last:=""
	for word:String in tokens:
		if not s.is_empty() and word not in ["(",")",",",".","]",";","}",":"] and last not in ["(","[","",".",":"]:s+=" "
		s+=word
		last=word
	return s


static func _kind_name(t:String)->String:
	return TASK_NAMES.get(t,t)


func _shorthand(word:String,kinds:Array,token_list:PackedStringArray)->bool:
	if not word.begins_with("nearest_") or word in _declared:return false
	var rest:=word.trim_prefix("nearest_")
	var where:=""
	for tag:String in GROUPS:
		if rest.begins_with(tag+"_"):
			where=tag
			rest=rest.trim_prefix(tag+"_")
			break
	if rest not in kinds:return false
	token_list.append_array(["one","(",rest])
	if where!="":token_list.append_array([",",where])
	token_list.append(")")
	_edit("explicit nearest reporter")
	return true


func repair(menu:Dictionary,legacy:=false)->String:
	if error!="":return ""
	var guide:=NOTATION.new()
	guide.apply(_raw,_quoted_at,_declared,menu)
	if not guide.edits.is_empty():
		for label:String in guide.edits:_edit(label)
		_raw=guide.output
		_quoted_at=guide.quotes
	var out:=PackedStringArray()
	var opened:=[]
	var start:=0
	if _at(0) in ["hb","blocks","hs","hoofscript"] and _at(1)!="(":
		start=1
		if _at(start)==":":start+=1;_edit("header colon")
	elif not legacy:_edit("program field without dialect prefix")
	var kinds:Array=menu.get("find",{}).get("kind",[])
	var header:="HS" if legacy else ("HB" if _at(0) in ["hb","hs"] else "BLOCKS")
	var i:=start
	while i<_raw.size() and error=="":
		var t:=_at(i)
		var next:=_at(i+1)
		var prior:=_at(i-1)
		var unit:=i==start or prior in [";","{","}","then","else","do"]
		var owner:String=opened.back()[1] if not opened.is_empty() else ""
		if t==";" and next=="" or t in [".","!"] and next=="" and prior not in [".","!"] and prior!="":
			if t!=";":_edit("terminal punctuation")
			break
		if t=="&&" or t=="||":t="and" if t=="&&" else "or";_edit("boolean operator")
		if t=="!":t="not";_edit("boolean operator")
		if t=="." and prior.is_valid_float() and next in [",",")"]:
			_edit("final decimal zero")
			i+=1
			continue
		if t=="," and next in [")","]"] and prior not in ["(",",","["]:
			_edit("trailing comma")
			i+=1
			continue
		if t==":" and owner!="" and i not in _quoted_at and _at(i-2) in ["(",","] and _at(i-3) not in ["def","define"]:
			t="="
			_edit("named argument")
		if next=="(" and t not in ["if","not","and","or","return","each","while","in"] and t not in _declared:
			var standard:=_kind_name(t)
			if not legacy and standard=="all" and owner in LIGHT_ACTIONS and t=="find":standard="one";_edit("nearest for existing single-target observation")
			var to:String=LEGACY.get(standard,standard) if legacy else standard
			if legacy and t=="place":to=t
			if not legacy and t=="place" and _at(i+2) in _declared:to="display"
			if to!=t:_edit(t+" → "+to)
			t=to
		elif not legacy and t=="for" and next!="each" and unit and _at(i+2)=="in":
			t="each"
			_edit("for loop")
		elif not legacy and t=="continue" and unit:
			t="next"
			_edit("continue")
		elif t in ["var","let","const"] and unit and _at(i+2)=="=":
			_edit("declaration")
			i+=1
			continue
		if unit and _kind_name(t)=="follow" and next!="(" and next!="=":
			var j:=i+1
			if _at(j)=="player":j+=1
			var slots:=PackedStringArray()
			while _at(j) in ["left","right","behind","loose","on","to","via","side","ground","air"]:
				var tag:=_at(j)
				if tag in ["left","right","behind","loose"]:tag="on"
				elif tag in ["ground","air"]:tag="via"
				else:j+=1
				if _at(j)=="=":j+=1
				if _at(j) in ["",";","}"]:_reject("incomplete_argument");break
				slots.append(("side" if tag in ["side","on"] else tag)+"="+_at(j))
				j+=1
			if j==i+1:_reject("ambiguous_follow");break
			if _at(j) not in ["",";","}",".","!","end","else","otherwise"]:_reject("ambiguous_follow");break
			out.append("follow("+",".join(slots)+")")
			_edit("follow slots")
			i=j
			continue
		if t=="(" or t=="[" or t=="{":
			var previous:=out[-1] if not out.is_empty() else ""
			var call_name:=_kind_name(previous) if t=="(" and out.size()>0 and (out.size()<2 or out[-2] not in ["def","define"]) else ""
			opened.append([t,call_name,i])
		elif t in [")","]","}"]:
			if opened.is_empty() or opened[-1][0]!={")":"(","]":"[","}":"{"}[t]:_reject("unbalanced_delimiters");break
			opened.pop_back()
		elif owner!="" and next in ["=",":"] and prior in ["(",","]:
			var label:String=PARAMS.get(owner,{}).get(t,t)
			if label!=t:_edit("named "+label)
			t=label
		if owner=="follow" and prior in ["(",","]:
			var unqualified:=t=="player" and next in [",",")"]
			var named:=t in ["to","target","who"] and next in ["=",":"] and _at(i+2)=="player" and _at(i+3) in [",",")"]
			if (unqualified or named) and "player" not in _declared:
				var which:int=opened[-1][2]
				var stop:=_raw.find(")",which+1)
				var own:=_raw.slice(which+1,stop if stop>=0 else _raw.size())
				if _aliases.has(which) or own.count("player")>1 or named and own.count(t)>1:
					_reject("ambiguous_target");break
				_aliases[which]=true
				var j:=i+(3 if named else 1)
				if _at(j)==",":j+=1
				elif prior==",":out.remove_at(out.size()-1)
				_edit("explicit player is follow target")
				i=j
				continue
			if legacy and t=="to" and next=="=" and _at(i+2)=="find_place" and _at(i+3)=="(" and _at(i+5)==")" and _at(i+4) in menu.get("follow",{}).get("?to",[]):
				out.append("to="+_at(i+4))
				i+=6
				_edit("static named destination")
				continue
		if not legacy and i in _quoted_at and owner!="" and (prior=="(" or prior=="=" and _at(i-2)=="target") and next in [",",")",""]:
			var query:=guide.named_target(owner,t)
			if query!="":
				out.append(query)
				_edit("explicit object label lookup")
				i+=1
				continue
		if not legacy and owner!="" and prior in ["(",",","="] and next in [",",")",""] and i not in _quoted_at and _shorthand(t,kinds,out):
			i+=1
			continue
		if not legacy and prior==")" and (opened.is_empty() or opened[-1][0]=="{") and (next=="(" or t in ["if","for","each","repeat","done","ask","break","next","stop","quiet","decline","later"] or next=="=") and t not in ["else","otherwise","then","and","or","as"]:
			out.append(";")
			_edit("statement boundary")
		out.append(t)
		i+=1
	if not opened.is_empty() and error=="":
		if opened.size()==1 and opened[0][0]=="(" and opened[0][1]!="" and _raw[-1] not in ["(",",","=",";"] and _at(start) not in ["if","each","repeat","def","define"]:
			out.append(")")
			_edit("missing final parenthesis")
		else:_reject("unbalanced_delimiters")
	if out.is_empty():_reject("empty")
	repaired=header+" "+_string(out)
	if repaired.to_utf8_buffer().size()>VM.MAX_BYTES:_reject("source_limit")
	return repaired if error=="" else ""
