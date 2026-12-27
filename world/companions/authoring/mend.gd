extends RefCounted
## A second look at a finished reply the strict reader refused. It fixes the
## envelope and the notation, never the meaning: it can drop a word the game
## does not have or spell a call the way the game does, but every result still
## passes the same compiler, ticket and permission checks as a clean reply.
## Text that is only quoted or mentioned in her line never becomes a program.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const API:=preload("res://world/companions/authoring/operation_names.gd")
const LIMIT:=14
const SPEECH:=["speech","say","says","dialogue","line","reply","text","message","response","spoken"]
const PROGRAM:=["program","code","script","hs","hoofscript","plan","routine","actions","action"]
## Things a script says to nobody. Her words are in the speech field.
const TALK:=["speech","say","print","speak","tell","log","remember","comment","emote","smile","nod","think","narrate","respond","reply"]
const OBJECTS:=["self","me","pony","game","api","actions","hs","hoofscript","world","player"]
## Actions that end well or not at all. Models test them like a yes or no.
const DEEDS:=["walk_to","go","approach","sit","follow","step","hold","hold_open","hold_position","release","release_door","wait","face","look_at","join","fly_to","lead","delay"]
## Everyday words for blocks the game has. Only looked up when a call is unknown.
const ALIAS:={"hold_position":["stay","stay_here","stay_put","wait_here","wait_seconds","stand_still","stand","pause","sleep","idle","remain","halt","hold_still","wait_for_player"],
	"follow":["come","come_here","come_along","come_with","come_with_me","come_with_player","accompany","join_player","walk_with","walk_with_player","walk_with_me","start_following","tag_along","go_with","go_with_player","follow_the_player","follow_user","keep_up","stay_close","trail","escort"],
	"walk_to":["goto","go_to","go_to_place","travel_to","move_to","head_to","head","walk","run_to","trot_to","navigate","navigate_to","walk_over","visit_place","go_near"],
	"sit":["sit_down","take_seat","take_a_seat","sit_on","have_a_seat","sit_at"],
	"end_company":["stop_following","unfollow","part_ways","leave_player","say_goodbye","go_away","stop_follow","dismiss"],
	"face":["look","look_to","turn_to","watch_player","glance"],
	"hold_open":["open_door","keep_open","hold_the_door"],"release":["close_door","let_go","shut_door"],
	"find_nearest":["find_seat","find_chair","get_nearest","nearest_seat","find_closest","closest"]}
const SHORT:={"walk_to":"approach","go":"approach","hold_position":"wait","end_company":"leave","look_at":"face"}
## Steps that only look, think or pass the time.
const IDLE:=["delay","wait","wait_for","face","inspect","subject","find","find_seats","find_place","find_surface","find_surfaces","find_door","find_exit","find_item","survey","pantry","capacity","note"]
## A step was left out because the game has no such block.
var lost:=false
var notes:=PackedStringArray()
var _tidied:=false


static func _rx(pattern:String)->RegEx:return RegEx.create_from_string(pattern)


func _note(label:String)->void:
	if label not in notes:notes.append(label)


## Any finished reply as {"speech","program"}. Empty when it holds neither.
static func envelope(raw:String)->Dictionary:
	var text:=raw.replace("\r\n","\n").replace("\r","\n").strip_edges()
	if text.is_empty() or text.length()>24576:return {}
	var fence:=char(96).repeat(3)
	var first:=text.find("{")
	var last:=text.rfind("}")
	var keyed:=_rx("(?i)[{,]\\s*[\"'“”]?(?:"+"|".join(SPEECH+PROGRAM)+")[\"'“”]?\\s*:")
	# <plan>{"hs":"…"}</plan> is a tag with a record in it, not a record.
	var tag:=_rx(r"(?ims)^[ \t]*(?:<plan[^>\n]*>|\[hs\])[ \t]*(.*?)[ \t]*(?:</plan>|\[/hs\]|\z)").search(text)
	if tag==null and first>=0 and keyed.search(text)!=null:
		var end:=last+1 if last>first else text.length()
		var record:=_record(text.substr(first,end-first))
		if record.is_empty():return {}
		if record.speech=="":
			record.speech=(text.left(first)+"\n"+text.substr(end)).replace(fence+"json","").replace(fence,"").strip_edges()
		return record
	var body:=""
	var speech:=text
	if tag!=null:
		body=tag.get_string(1).strip_edges()
		speech=(text.left(tag.get_start())+"\n"+text.substr(tag.get_end())).strip_edges()
		if speech.to_lower().contains("<plan"):return {"speech":_rx(r"(?is)<plan.*").sub(speech,"").strip_edges(),"program":""}
		if body.begins_with("{"):
			var inner:=_record(body)
			body=inner.get("program","")
	else:
		var block:=_rx("(?ms)^"+fence+"[ \\t]*(?:python|py|hoofscript|hs)?[ \\t]*\\n(.*?)\\n?"+fence+"[ \\t]*$").search(text)
		if block!=null and text.count(fence)==2:
			body=block.get_string(1).strip_edges()
			speech=(text.left(block.get_start())+"\n"+text.substr(block.get_end())).strip_edges()
		elif text.count("\n@program\n")==1:
			body=text.get_slice("\n@program\n",1).strip_edges()
			speech=text.get_slice("\n@program\n",0).strip_edges()
	if speech.length()>1 and speech[0]=='"' and speech[-1]=='"' and speech.count('"')==2:speech=speech.substr(1,speech.length()-2)
	speech=_rx("(?i)^(?:speech|say|reply)\\s*:\\s*").sub(speech,"").strip_edges()
	return {"speech":speech,"program":body} if speech!="" or body!="" else {}


## One pony's plan in a group reply, as the short notation the group reader takes.
static func group_body(body:String)->String:
	var found:=envelope("<plan>"+body+"</plan>")
	if found.get("program","")=="":return body
	var code:String=new()._tidy(found.program)
	for word:String in SHORT:code=_rx(r"\b"+word+r"\(").sub(code,SHORT[word]+"(",true)
	code=_rx(r"(?m)^\s*pass\s*$").sub(code,"",true)
	return JSON.stringify({"hs":_rx(r"\s*\n\s*").sub(code.strip_edges()," ",true)})


## The two text fields of a record that may be broken JSON: raw line breaks,
## bare quotes inside the program, single quotes, a lost brace or comma.
static func _record(text:String)->Dictionary:
	var out:={"speech":"","program":""}
	var parser:=JSON.new()
	var plain:=_rx(r",\s*([}\]])").sub(text,"$1",true)
	var clean:Variant=parser.data if parser.parse(plain)==OK else null
	var marks:=[]
	var found:=_rx("(?i)(?:^\\s*\\{|,|\\n|[\"'“”])\\s*[\"'“”]?\\b("+"|".join(SPEECH+PROGRAM)+")\\b[\"'“”]?\\s*:\\s*([\"'“”]{3}|[\"'“”]|null\\b|\\[|\\{)")
	for m:RegExMatch in found.search_all(text):
		var field:String="speech" if m.get_string(1).to_lower() in SPEECH else "program"
		marks.append([field,m.get_start(),m.get_end(),m.get_string(2)])
	# Two programs in one record leave her words and no program.
	var twice:=marks.filter(func(m:Array)->bool:return m[0]=="program").size()>1
	if twice:clean=null
	if clean is Dictionary:
		for key:Variant in clean:
			var value:Variant=clean[key]
			var field:String="speech" if str(key).to_lower() in SPEECH else "program" if str(key).to_lower() in PROGRAM else ""
			if field=="" or out[field]!="":continue
			if value is Array and value.all(func(x:Variant)->bool:return x is String):value="\n".join(PackedStringArray(value))
			if value is Dictionary and value.get("hs",value.get("code")) is String:value=value.get("hs",value.get("code"))
			if value is String:out[field]=value.strip_edges()
		return out
	for i in marks.size():
		var m:Array=marks[i]
		if out[m[0]]!="" or m[3] in ["null","[","{"] or twice and m[0]=="program":continue
		var stop:int=marks[i+1][1] if i+1<marks.size() else text.length()
		var part:=text.substr(m[2],stop-m[2]).strip_edges()
		if i+1==marks.size():part=part.trim_suffix("}").strip_edges()
		part=part.trim_suffix(",").strip_edges()
		var close:=part.length()-1
		while close>=0 and part[close] not in ['"',"'","“","”"]:close-=1
		# A program without its closing quote was cut off. Say her line only.
		if close<0 or part.substr(close+1).strip_edges() not in ["",",","}"]:
			if m[0]=="speech":out.speech=part
			continue
		part=part.left(close).trim_suffix('""').trim_suffix("''")
		out[m[0]]=part.replace("\\n","\n").replace("\\t","    ").replace("\\\"",'"').replace("\\'","'").replace("\\\\","\\").strip_edges()
	return out


static func _indent(line:String)->int:return line.length()-line.strip_edges(true,false).length()


## Lines of the block under header i.
static func _suite(lines:Array,i:int)->int:
	var j:=i+1
	while j<lines.size() and (lines[j].strip_edges()=="" or _indent(lines[j])>_indent(lines[i])):j+=1
	return j


static func _shift(lines:Array,from:int,to:int,by:int)->void:
	for k in range(from,to):
		if lines[k].strip_edges()!="":lines[k]=" ".repeat(maxi(0,_indent(lines[k])+by))+lines[k].strip_edges(true,false)


## find_seats() lists free seats only. A search in it for the taken one, or for a
## side, is a search the game has under another name. Applies to a clean program
## too: it compiles, and then she finds nothing.
static func sense(source:String)->String:
	var text:=source
	var loop:=_rx(r"\bfor\s+(\w+)\s+in\s+((?:find_seats|seats)\([^()\n]*\)|\w+)\s*:[^\n]*\n\s+if\s+(?:(\w+)\.occupied|not\s+(\w+)\.free)(?:\s+is\s+True|\s*==\s*True)?\s*:").search(text)
	if loop!=null and loop.get_string(1)==loop.get_string(3)+loop.get_string(4):
		var list:=loop.get_string(2)
		if "(" in list:text=text.left(loop.get_start(2))+'find_all("seat", where="occupied")'+text.substr(loop.get_end(2))
		else:
			var bound:=_rx("(?m)^(\\s*"+list+"\\s*=\\s*)(?:find_seats|seats)\\((?!.*party\\s*=\\s*2)[^()\\n]*\\)[ \\t]*$")
			if bound.search_all(text).size()==1 and _rx("\\b"+list+"\\b").search_all(text).size()==2:text=bound.sub(text,'$1find_all("seat", where="occupied")')
	return _rx("\\b(?:find_seats|seats)\\((?:\\s*party\\s*=\\s*1\\s*,)?\\s*(?:near|where|side)\\s*=\\s*[\"'](left|right)[\"']\\s*\\)").sub(text,'find_all("seat", where="$1")',true)


## Spellings that carry no meaning in the game, or have one plain equal.
func _tidy(source:String,ops:Dictionary={})->String:
	var text:=source.replace("\r\n","\n").replace("\t","    ").replace("“",'"').replace("”",'"').replace("‘","'").replace("’","'")
	var fence:=char(96).repeat(3)
	text=_rx("(?m)^\\s*"+fence+"\\w*\\s*$").sub(text,"",true).replace(char(96),"")
	text=_rx(r"\A\s*(?:python|py|hoofscript|hs|hb)\s*:?\s*\n").sub(text,"")
	if not "\n" in text and "\\n" in text:text=text.replace("\\n","\n")
	text=text.replace("\\\"",'"').replace("\\'","'")
	text=_rx(r"\\\n\s*").sub(text," ",true)
	text=_rx(r"\b(?:await|async)\s+").sub(text,"",true)
	text=_rx(r"\b(?:"+"|".join(OBJECTS)+r")\.(\w+)\s*\(").sub(text,"$1(",true)
	text=_rx("\\b(where)\\s*=\\s*\\{\\s*[\"'](\\w+)[\"']\\s*:\\s*True\\s*\\}").sub(text,'$1="$2"',true)
	text=_rx(r"\.(?:fits?_\w+|\w+_fits|fit)\b(?!\s*\()").sub(text,".fits",true)
	text=_rx(r"\.(?:taken|in_use|is_occupied|busy)\b(?!\s*\()").sub(text,".occupied",true)
	text=_rx(r"\.(?:is_free|empty_seat|vacant)\b(?!\s*\()").sub(text,".free",true)
	text=_rx(r"\b(\w+)\.(left|right)\b(?!\s*\()").sub(text,'$1.side == "$2"',true)
	if _rx(r"\b(?:hold|hold_open)\(\s*find_door\(\s*\)\s*\)").search(text)!=null:
		text=_rx(r"(?m)^(\s*)(hold|hold_open)\(\s*find_door\(\s*\)\s*\)").sub(text,"$1door0 = find_door()\n$1$2(door0)")
		text=_rx(r"\b(release|release_door|cross|wait_for_crossing)\(\s*find_door\(\s*\)").sub(text,"$1(door0",true)
	text=_rx(r"\b(done|ask|stop)\(\s*[^()\n]+\)").sub(text,"$1()",true)
	text=_rx(r"(?m)^(\s*)return\b.+$").sub(text,"$1return",true)
	text=_rx(r"\btime\s*\.\s*sleep\s*\(").sub(text,"delay(",true)
	text=_rx(r"\bsit_down\(\s*(?=[^\s)])").sub(text,"sit(",true)
	text=_rx(r"\b(lead|walk_to|go|go_to|goto|fly_to)\(\s*(?:place|to|destination|location|name)\s*=\s*").sub(text,"$1(",true)
	for real:String in ALIAS:
		for word:String in ALIAS[real]:
			if ops.has(word) or not word+"(" in text or _rx(r"\bdef\s+"+word+r"\b").search(text)!=null or real=="find_nearest":continue
			text=_rx(r"(?<![\w.])"+word+r"\(").sub(text,real+"(",true)
			_note("usual name of "+real)
	# step_left(2), wait(37s), wait(seconds: 37), a bare "follow".
	text=_rx(r"\b(?:step|move)_(left|right|forward|back)\(").sub(text,'step("$1", ',true).replace(", )",")")
	text=_rx("\\bmove\\(\\s*(?:direction\\s*=\\s*)?([\"'](?:left|right|forward|back)[\"'])").sub(text,"step($1",true)
	text=_rx(r"\bstep\(([^()\n]*)\bdistance\s*=").sub(text,"step($1metres=",true)
	text=_rx("([(,=]\\s*)[\"']?(\\d+(?:\\.\\d+)?)\\s*(?:s|sec|secs|seconds|m|metres|meters)?[\"']?(?=\\s*[,)])").sub(text,"$1$2",true)
	text=_rx(r"([(,]\s*)(\w+)\s*:\s*(?=[\w\"'])").sub(text,"$1$2=",true)
	text=_rx("([\"'])(left|right) side\\1").sub(text,'"$2"',true)
	text=_rx(r"(?im)^(\s*)follow(?:\s+(?:the\s+)?player)?\s*$").sub(text,"$1follow()",true)
	text=_rx("\\b(sit|sit_down|take_seat)\\(\\s*(?:[\"']?(?:chair|seat|nearest|nearest_seat|closest|a chair|player)[\"']?)?\\s*\\)").sub(text,'sit(find_nearest("seat", where="free"))',true)
	text=_rx("(?m)^(\\s*)if\\s+(?:"+"|".join(PackedStringArray(DEEDS))+")\\s+is\\s+not\\s+None\\s*:").sub(text,"$1if awake or not awake:",true)
	# "went = walk_to(chair)": walking gives nothing back to keep.
	for kept:RegExMatch in _rx(r"(?m)^\s*(\w+)\s*=\s*(?:"+"|".join(PackedStringArray(DEEDS))+r")\(").search_all(text):
		if _rx(r"\b"+kept.get_string(1)+r"\b").search_all(text).size()==1:text=_rx(r"(?m)^(\s*)"+kept.get_string(1)+r"\s*=\s*").sub(text,"$1")
	var lines:=Array(text.split("\n"))
	var i:=0
	while i<lines.size():
		var line:String=lines[i]
		var bare:=line.strip_edges()
		var pad:=" ".repeat(_indent(line))
		var talk:=_rx(r"^(?:"+"|".join(TALK)+r")\s*(?:\(|=(?!=)|:)").search(bare)
		if talk!=null or _rx(r"^(?:import|from)\s+\w").search(bare)!=null or _unread_text(lines,i):
			lines[i]=pad+"pass"
			_note("statement without an effect")
		elif bare.ends_with(";") or bare.ends_with(".") and not _rx(r"\d\.$").search(bare):
			lines[i]=line.strip_edges(false,true).trim_suffix(";").trim_suffix(".")
			continue
		elif bare.begins_with("while "):
			_bounded(lines,i)
			continue
		elif bare=="else:" and _after_loop(lines,i):
			var end:=_suite(lines,i)
			for k in range(i,end):lines[k]=pad+"pass" if k==i else ""
			_note("loop else")
		else:
			var tested:=_rx(r"^if\s+(\w+)(\(.*\))\s*:$").search(bare)
			if tested!=null and tested.get_string(1) in DEEDS and _balanced(tested.get_string(2)):
				var end:=_suite(lines,i)
				lines[i]=pad+tested.get_string(1)+tested.get_string(2)
				var first:=i+1
				while first<end and lines[first].strip_edges()=="":first+=1
				if first<end:_shift(lines,first,end,_indent(line)-_indent(lines[first]))
				if end<lines.size() and lines[end].strip_edges()=="else:" and _indent(lines[end])==_indent(line):
					for k in range(end,_suite(lines,end)):lines[k]=""
				_note("an action is not a test")
		i+=1
	return _hollow(_rx(r"\n{2,}").sub("\n".join(PackedStringArray(lines)),"\n",true).strip_edges())


## A loop or a test with nothing left inside goes too.
static func _hollow(text:String)->String:
	for turn in 4:
		var lines:=Array(text.split("\n"))
		var changed:=false
		for i in lines.size():
			var bare:String=lines[i].strip_edges()
			if not (bare.begins_with("for ") or bare.begins_with("if ")) or not bare.ends_with(":"):continue
			var end:=_suite(lines,i)
			if end<lines.size() and _indent(lines[end])==_indent(lines[i]) and (lines[end].strip_edges()=="else:" or lines[end].strip_edges().begins_with("elif ")):continue
			if range(i+1,end).any(func(k:int)->bool:return lines[k].strip_edges() not in ["","pass"]):continue
			for k in range(i,end):lines[k]=" ".repeat(_indent(lines[i]))+"pass" if k==i else ""
			changed=true
			break
		text=_rx(r"\n{2,}").sub("\n".join(PackedStringArray(lines)),"\n",true)
		if not changed:break
	return text


static func _balanced(text:String)->bool:
	var depth:=0
	for i in text.length():
		if text[i]=="(":depth+=1
		elif text[i]==")":
			depth-=1
			if depth==0 and i<text.length()-1:return false
	return depth==0


static func _after_loop(lines:Array,i:int)->bool:
	for k in range(i-1,-1,-1):
		if lines[k].strip_edges()=="" or _indent(lines[k])>_indent(lines[i]):continue
		return lines[k].strip_edges().begins_with("for ")
	return false


## name = "words", kept and never read.
static func _unread_text(lines:Array,i:int)->bool:
	var kept:=_rx("^([A-Za-z_]\\w*)\\s*=\\s*f?[\"']").search(lines[i].strip_edges())
	if kept==null:return false
	var word:=_rx("\\b"+kept.get_string(1)+"\\b")
	for k in lines.size():
		var rest:String=lines[k].strip_edges()
		var writes:=_rx("^"+kept.get_string(1)+"\\s*=\\s*f?[\"']").search(rest)!=null
		if not writes and word.search(rest)!=null:return false
	return true


## The game has no open loop. Waiting for a thing is one wait, and every other
## loop gets an end.
func _bounded(lines:Array,i:int)->void:
	var line:String=lines[i]
	var pad:=" ".repeat(_indent(line))
	var test:=line.strip_edges().trim_prefix("while ").trim_suffix(":").strip_edges()
	var end:=_suite(lines,i)
	var idle:=true
	for k in range(i+1,end):
		if _rx(r"^(?:$|#|pass$|(?:wait|delay|hold_position|time\.sleep|sleep|done|continue)\b|\w+\s*=\s*(?:inspect|check)\()").search(lines[k].strip_edges())==null:idle=false
	var single:=""
	var called:=_rx(r"^not\s+((?:wait_until|until|wait_for|wait_for_crossing|cross)\(.*\))$").search(test)
	if called!=null and _balanced(called.get_string(1).substr(called.get_string(1).find("("))):single=called.get_string(1)
	var seat:=_rx(r"^(?:not\s+(\w+)\.free|(\w+)\.occupied)(?:\s+is\s+True|\s*==\s*True)?$").search(test)
	if seat!=null and idle:single='wait_until("free", target='+(seat.get_string(1)+seat.get_string(2))+")"
	if single!="" and idle:
		lines[i]=pad+single
		for k in range(i+1,end):lines[k]=""
		_note("waiting loop")
		return
	lines[i]=pad+"for turn"+str(i)+" in range(8):"
	var inner:=end
	for k in range(i+1,end):
		if lines[k].strip_edges()!="":inner=k;break
	if inner<end and test not in ["True","true","1"]:
		var deeper:=" ".repeat(_indent(lines[inner]))
		lines.insert(inner,deeper+"if not ("+test+"):")
		lines.insert(inner+1,deeper+"    break")
	_note("loop with an end")


## Every call of one block, as [start of name, open bracket, close bracket].
static func _calls(text:String,name:String)->Array:
	var names:=[name]
	for short:String in API.LONG:
		if short==name:names.append(API.LONG[short])
	var out:=[]
	for m:RegExMatch in _rx(r"(?<![\w.])(?:"+"|".join(PackedStringArray(names))+r")\s*\(").search_all(text):
		var depth:=0
		for i in range(m.get_end()-1,text.length()):
			if text[i]=="(":depth+=1
			elif text[i]==")":
				depth-=1
				if depth==0:out.append([m.get_start(),m.get_end()-1,i]);break
	return out


static func _arguments(inside:String)->Array:
	var out:=[]
	var depth:=0
	var quote:=""
	var part:=""
	for c:String in inside:
		if quote!="":
			if c==quote:quote=""
		elif c in ['"',"'"]:quote=c
		elif c in "([{":depth+=1
		elif c in ")]}":depth-=1
		elif c=="," and depth==0:
			out.append(part.strip_edges())
			part=""
			continue
		part+=c
	if part.strip_edges()!="":out.append(part.strip_edges())
	return out


## Statement k becomes "pass"; a value nothing can supply becomes None.
func _without(text:String,call:Array)->String:
	var from:=text.rfind("\n",call[0])+1
	var to:=text.find("\n",call[2])
	if to<0:to=text.length()
	var line:=text.substr(from,to-from)
	var pad:=" ".repeat(_indent(line))
	var kept:=_rx(r"^\s*(\w+)\s*=(?!=)").search(line)
	_note("unavailable step left out")
	lost=true
	if kept!=null:return text.left(from)+pad+kept.get_string(1)+" = None"+text.substr(to)
	if line.strip_edges().ends_with(":"):return ""
	return _hollow(text.left(from)+pad+"pass"+text.substr(to))


## With a step left out, does the rest still do something? "Wait a second, then
## trot beside you" must not become only the second: she promised the walk.
static func idles(steps:Array)->bool:
	for row:Variant in steps:
		if not row is Dictionary:continue
		if row.has("tool") and row.tool not in IDLE or row.has("call"):return false
		for key:String in ["then","else","do","fail","try"]:
			if row.get(key) is Array and not idles(row[key]):return false
	return true


## One correction for the reason the compiler gave. "" when there is none.
func next(source:String,report:Dictionary,menu:Dictionary)->String:
	if not _tidied:
		_tidied=true
		var clean:=_tidy(source,C.list(menu))
		if clean!=source:
			_note("tidied notation")
			return clean
	var reason:String=report.get("reason","")
	var where:Dictionary=report.get("where",{})
	var ops:Dictionary=C.list(menu)
	if where.has("word") and reason=="unknown_block":
		for real:String in ALIAS:
			if str(where.word).to_lower() in ALIAS[real]:
				for call:Array in _calls(source,str(where.word)):
					_note("usual name of "+real)
					var given:=source.substr(call[1]+1,call[2]-call[1]-1).strip_edges()
					if real=="find_nearest" and not "seat" in given and not "chair" in given:given='"seat", where="free"'
					return source.left(call[0])+real+"("+given+source.substr(call[2])
		for call:Array in _calls(source,str(where.word)):return _without(source,call)
		return ""
	if reason=="bind_crossing":
		for name:String in ["until","wait_for"]:
			for call:Array in _calls(source,name):
				var inside:=source.substr(call[1]+1,call[2]-call[1]-1)
				if not "crossed" in inside:continue
				var kept:=_arguments(inside).filter(func(a:String)->bool:return not "crossed" in a)
				if kept.is_empty():
					var held:=_rx(r"\b(?:hold|hold_open)\(\s*(\w+)").search(source)
					if held!=null:kept.append(held.get_string(1))
				_note("crossing")
				return source.left(call[0])+"wait_for_crossing("+", ".join(PackedStringArray(kept))+source.substr(call[2])
	if where.has("call") and where.has("slot"):
		var slot:String=where.slot
		for call:Array in _calls(source,str(where.call)):
			var fixed:=_slot(source,call,slot,where,ops,reason)
			if fixed!="" and fixed!=source:return fixed
	if reason=="bad_reference_point":
		var point:=_rx(r",?\s*\b(?:to|near)\s*=\s*\w+(?=\s*[,)])").search(source)
		if point!=null:
			_note("reference point")
			return (source.left(point.get_start())+source.substr(point.get_end())).replace("(,","(").replace("( ","(")
	if where.has("line"):
		var lines:=Array(source.split("\n"))
		var i:=int(where.line)-1
		if i>=0 and i<lines.size():
			var line:String=lines[i]
			var kept:=_rx(r"^\s*(\w+)\s*=(?!=)").search(line)
			if not line.strip_edges().ends_with(":") and line.strip_edges()!="pass" and (kept==null or _rx("\\b"+kept.get_string(1)+"\\b").search_all(source).size()==1):
				# Never lose something she promised to do. Only idle lines go.
				if DEEDS.any(func(d:String)->bool:return _rx(r"\b"+d+r"\s*\(").search(line)!=null):return ""
				lines[i]=" ".repeat(_indent(line))+"pass"
				_note("unreadable remark")
				return "\n".join(PackedStringArray(lines))
	return ""


func _slot(source:String,call:Array,slot:String,where:Dictionary,ops:Dictionary,reason:String)->String:
	var parts:=_arguments(source.substr(call[1]+1,call[2]-call[1]-1))
	var slots:Dictionary=ops.get(where.call,{}).get("slots",{})
	var order:Array=slots.keys()
	var at:=-1
	for i in parts.size():
		var named:=_rx(r"^(\w+)\s*=(?!=)").search(parts[i])
		if named!=null and named.get_string(1)==slot:at=i
	if at<0 and order.find(slot)<parts.size() and order.find(slot)>=0 and _rx(r"^\w+\s*=(?!=)").search(parts[order.find(slot)])==null:at=order.find(slot)
	if at<0:return ""
	var value:String=parts[at].substr(parts[at].find("=")+1).strip_edges() if _rx(r"^\w+\s*=(?!=)").search(parts[at])!=null else parts[at]
	var word:=value.trim_prefix('"').trim_suffix('"').trim_prefix("'").trim_suffix("'").to_lower()
	# A place or thing by name where the game wants the thing itself.
	if where.get("accepts") is String and str(where.accepts) in ["handle","object","physical"] or reason in ["expected_physical","expected_object","expected_seat","expected_door"]:
		var found:=_named(word.replace(" ","_"),ops)
		if found=="":return ""
		_note("named thing looked up")
		parts[at]=found
	elif value.is_valid_float() and str(where.get("accepts","")).begins_with("("):
		var ends:=str(where.accepts).trim_prefix("(").trim_suffix(")").split_floats(",")
		if ends.size()!=2:return ""
		var kept:=clampf(value.to_float(),ends[0],ends[1])
		if is_equal_approx(kept,value.to_float()):return ""
		_note("number within range")
		parts[at]=(slot+"=" if "=" in parts[at] else "")+(str(int(kept)) if kept==floorf(kept) else str(kept))
	elif where.get("accepts") is Array and _closest(word,where.accepts)!="":
		_note("nearest spelling")
		parts[at]=(slot+"=" if _rx(r"^\w+\s*=(?!=)").search(parts[at])!=null else "")+'"'+_closest(word,where.accepts)+'"'
	else:
		if slots.get(slot,{}).get("required",false):return ""
		var other:=""
		for name:String in slots:
			var domain:Variant=slots[name].get("domain")
			if name!=slot and domain is Array and word in domain and not parts.any(func(p:String)->bool:return p.begins_with(name)):other=name
		_note("argument "+slot)
		if other!="":parts[at]=other+'="'+word+'"'
		else:parts.remove_at(at)
	return source.left(call[1]+1)+", ".join(PackedStringArray(parts))+source.substr(call[2])


## The one listed name this can only be: "horseville market", "the spa",
## "apple fritters". "" when two would do or none is close.
static func _closest(raw:String,names:Array)->String:
	var word:=raw.to_lower().replace(" ","_").replace("-","_").trim_prefix("the_")
	var inside:=names.filter(func(n:Variant)->bool:return n is String and n.length()>2 and ("_"+word+"_").contains("_"+n+"_"))
	if inside.size()==1:return inside[0]
	if inside.size()>1:return ""
	var best:=""
	var top:=.65
	for n:Variant in names:
		if not n is String or word.length()<4 or n.length()<4:continue
		var close:float=word.similarity(n)
		if close>top:
			top=close
			best=n
		elif is_equal_approx(close,top):best=""
	return best


static func _named(word:String,ops:Dictionary)->String:
	if word in ["outside","exit","out","the_exit"] and ops.has("exit"):return "find_exit()"
	if word in ["door","the_door","doorway"]:return "find_door()"
	if ops.has("place"):
		var spot:=word if word in _domain(ops.place,"place") else _closest(word,_domain(ops.place,"place"))
		if spot!="":return 'find_place("'+spot+'")'
	if ops.has("surface") and word in _domain(ops.surface,"kind"):return 'find_surface(kind="'+word+'")'
	if ops.has("one") and word in _domain(ops.one,"kind"):return 'find_nearest("'+word+'")'
	return ""


static func _domain(spec:Dictionary,slot:String)->Array:
	var domain:Variant=spec.get("slots",{}).get(slot,{}).get("domain")
	return domain if domain is Array else []
