extends RefCounted
## Bind a spoken destination to a program on this turn. An invitation
## supplies context. Only the actor's witnessed program can accept it.
## The binding never enters a saved routine or a later speaker's menu.
const ADDRESS:=preload("res://world/ai/addressee.gd")
const NAMES:=preload("res://world/names/names.gd")
const DIRECTORY:=preload("res://world/companions/adapters/places.gd")
const LABELS:={
	"bookshop":r"\bbook(?:shop|store| shop| store)\b",
	"sugarcube_corner":r"\b(?:sugar ?cube(?: corner)?|(?:the )?bakery|the corner)\b",
	"market":r"\b(?:(?:horseville|ponyville) )?market(?:place)?\b",
	"spa":r"\b(?:day )?spa\b",
	"hayburger":r"\bhay ?burger\b",
	"town_hall":r"\btown hall\b",
	"library":r"\b(?:golden oak(?: library)?|library)\b",
	"valley_station":r"\b(?:train |railway )?station\b"
}
const CALL:=r"\b(?:(?:come|tag|walk|trot|go|ride|hop) (?:along|with (?:me|us))|join (?:me|us)|accompany (?:me|us)|(?:want(?: to)?|wanna|care to|(?:would|will|can|could) you(?: like to)?) (?:come|join|tag along|walk)|you(?:'re| are)? coming|follow (?:(?:right )?behind )?(?:me|us)|trail (?:me|behind)|(?:use|love|like|mind|want|need|appreciate) (?:a little |some )?company|(?:want|like) (?:you )?(?:along|with me)|keep (?:me|us) company)\b"
const FIRST:=r"\b(?:i(?:'m| am) (?:going|heading|headed|walking|off|bound|showing)|i'll (?:lead|show)|on (?:my|our|the) way|my next stop|(?:walk|come|go|head|trot) .+ with (?:me|us)|(?:go|come|walk|head|trot) with (?:me|us))\b"
const GUIDE:=r"\b(?:i(?:'m| am) following you|you (?:can )?lead|(?:show|lead|take|guide) (?:me|us|both of us)(?: the way)?|i(?:'ll| will) (?:follow you|be (?:right )?behind you))\b"
const CHANGE:=r"\b(?:actually|on second thought|instead|change of plan|after all|before that|first)\b"
# Complete explanations, hypotheticals and narrated prior speech.
# Don't mistake a quoted book title in an actual instruction for a story.
const REPORT:=r"^(?:(?:tell me )?how (?:long|often|far|much|would|does|do|did|can i)|(?:what|where|when|why) (?:was|is|did|do|does|if|would)|(?:have|had) you ever|(?:do you |can you )?remember (?:when|how|that)|(?:the |this |that )?(?:story|diary|book|sign|note|letter|line|scene|joke|quotation|passage|verse|poem|song|dialogue|script|memory) (?:from|in|about|where|ends|begins|says|reads|said|entry)|(?:i|she|he|they|we) (?:wonder|said|told|heard|asked|thought|went|walked)|(?:just )?(?:imagine|suppose|hypothetically))\b"
const NEGATIVE:=r"\b(?:alone|by myself|on my own|without (?:you|me|us)|don't (?:come|join|follow|go)|do not (?:come|join|follow|go)|stay away|yesterday|last (?:night|time|week)|earlier|remember (?:when|asking|how|that)|what if|imagine|suppose|hypothetically|said|mentioned|told|quoted?|asked|wonder(?:ing)? (?:how|whether)|(?:i|we|she|they) (?:went|walked|used to)|how (?:would|does|long)|tomorrow)\b"
const STOP:=r"^(?:(?:actually|okay|please|just|hey|now|well)[, ]+)*(?:(?:please )?stop (?:following|tagging along|coming)(?: (?:me|us|along))?|(?:don't|do not) follow (?:me|us)(?: anymore)?|(?:go|head)(?: on)? home|(?:call off|cancel|end) (?:our|the|this) (?:walk|trip|outing)|(?:let's|we should) (?:split up|part ways)|stop|go back to (?:what(?:ever)? you were doing|your routine)|leave me alone)(?:[, ]+please)?[.!?]*(?: (?:i'll|i will) catch up(?: later)?[.!]?)?$"
const STILL:=r"^(?:(?:please|ok(?:ay)?|now|hey|just|and)[, ]+)*(?:don't|do not) (?:move|budge|wander off)\b"
const UNCERTAIN:=r"^(?:are you |you |still |you still )?coming(?: (?:along|with (?:me|us)))?[?!., ]*$"
const PLURAL:=r"\b(?:both of you|all of you|you (?:two|both|all|guys)|every(?:one|pony|body)|friends|girls|ladies|fillies|mares|gals|guys|y'all|(?:the )?(?:two|three|four) of you)\b"
const REFUSAL:=r"\b(?:nope|i (?:(?:can't|cannot)(?! wait (?:to|for))|won't(?! (?:say no|pay more|let you down|move|budge|go anywhere|leave|be long|take long))|decline|can't make it|need to stay|have to stay|have to work)|i(?:'d| would) (?:rather|prefer to|better stay)|(?:i'm|i am) (?:not(?! (?:in your way|going anywhere|moving|budging|leaving))|busy|staying(?! (?:right |put|here|with)))|(?<!see you )(?<!see ya )(?<!til )(?<!till )(?<!until )tomorrow|maybe (?:later|next time)|go (?:on )?without me|you go ahead|another time|some other time|count me out|sit this one out|not (?:right now|just now|at (?:the|this) moment|now|today|tonight|this time|yet|a chance)|don't want to|have to pass|i'll pass|i will pass)\b"
const NOW_THEN:=r"\b(?:i'm|i am) not (?:busy|far(?: away| off)?|(?:walking |already )?(?:with|beside|following) you)(?: yet| already| right now| at the moment)?(?=,? (?:so|but) i(?:'ll| will) (?!not\b|never\b|stay\b|remain\b|wait\b|pass\b))"
static var _patterns:Dictionary={}


static func _rx(rule:String)->RegEx:
	if not _patterns.has(rule):_patterns[rule]=RegEx.create_from_string(rule)
	return _patterns[rule]


## The same words in ordinary spelling. "lets go", "wanna come?", "can u", "folow me".
const TYPED:={"lets":"let's","wanna":"want to","gonna":"going to","gotta":"got to","cmon":"come on","c'mon":"come on","cmere":"come here","c'mere":"come here","u":"you","ur":"your","pls":"please","plz":"please","folow":"follow","follw":"follow","folllow":"follow","wiht":"with","teh":"the","tho":"though","cuz":"because","dont":"don't","didnt":"didn't","cant":"can't","wont":"won't","im":"i'm"}
static func plainly(words:String)->String:
	var out:=words
	for typed:String in TYPED:
		if typed in out:out=_rx("(?<![\\w'])"+typed+"(?![\\w'])").sub(out,TYPED[typed],true)
	return out


static func _has(text:String,rule:String)->bool:
	return _rx(rule).search(text)!=null


## "Go wait by the door" asks her to remain there. "Wait, look at this" and
## "don't wait for me" do not. Used only to finish a walk she agreed to.
static func asked_to_stay(words:String)->bool:
	var line:=plainly(words.to_lower().replace("’","'"))
	if _has(line,STILL):return true
	if _has(line,r"\b(?:don't|do not|no need to|never|without) (?:wait|stay|stand)"):return false
	return _has(line,r"\b(?:wait|stay|stand|remain|hang (?:on|around))(?: right| over)? (?:put|still|there|here|by|beside|at|on|near|next to|outside|inside|in|for(?! (?:about |around |another )?(?:an?|\d+|[a-z]+(?:[- ][a-z]+)?) (?:second|minute|moment|hour|bit|while)s?\b)|until|till)\b")


static func ordinary_halt(words:String,service:Node,id:String)->bool:
	var line:=plainly(words.to_lower().replace("’","'"))
	var pony:Node3D=service.actor(id)
	if is_instance_valid(pony) and pony.has_meta("seated"):return _has(line,r"^(?:(?:please|ok(?:ay)?|hey|now|come on)[, ]+)*(?:get|stand) up\b")
	return service.paired(id) and _has(line,r"^(?:(?:please|ok(?:ay)?|hey|now)[, ]+)*(?:let's )?stop (?:right )?here\b")


## Plain words to remain on the spot. A step needs these, since moving over
## a little is not going somewhere to wait.
static func told_to_hold(words:String)->bool:
	return _has(plainly(words.to_lower().replace("’","'")),STILL) or asked_to_stay(words) and _has(words.to_lower(),r"\b(?:wait|stay|stand|remain)(?: right| over)? (?:put|still|there|here)\b")


## The director has already chosen the speaker. Remove only this
## listener's exact forms, never a fuzzy match or an arbitrary prefix.
static func _label(line:String,id:String,profile:Dictionary={})->String:
	if id.is_empty() or "," not in line:return ""
	var label:=NAMES.display_name(id,id.replace("_"," ").capitalize()).to_lower()
	var forms:=preload("res://world/ai/addressee.gd").names_for(id,profile)
	for name:String in [label,label.get_slice(" ",0),id.replace("_"," ")]+forms:
		if name=="" or name.length()<2:continue
		for start:String in [name+", ","hey "+name+", ","hey, "+name+", "]:
			if line.begins_with(start):return line.trim_prefix(start).strip_edges()
		for tail:String in [", "+name+"?",", "+name+"!",", "+name+".",", "+name]:
			if line.ends_with(tail):return line.trim_suffix(tail).strip_edges()
	return ""


## "Rainbow, come here" is said to another pony. "Stand up, then come" and "ok dinner is over, come" are not:
## what stands before the comma has to be a name.
static var _called:={}

## "Shoeshine follow me, Applesack stay here", "Applesack and Shoeshine, come along": each of them is spoken to,
## also the one who was not chosen as the listener.
static func _called_too(line:String,id:String,profile:Dictionary)->bool:
	for name:String in preload("res://world/ai/addressee.gd").names_for(id,profile):
		if _has(line,"(?:^|[,.!?;] |\\band |\\bthen )"+name.to_lower()+"\\b"):return true
	return false


static func learn_names(ids:Array)->void:
	for id:Variant in ids:
		if not _called.has("#"+str(id)):
			_called["#"+str(id)]=true
			for name:String in preload("res://world/ai/addressee.gd").names_for(str(id),{}):_called[name]=true


## An unknown "Visitor, ..." or "Another Speaker, ..." is a name as well: written with capitals, or one
## word that does not usually open a sentence.
const OPENERS:=["honestly","anyway","alright","right","sure","yes","yeah","yep","yup","no","nah","nope","oh","ah","aw","hmm","wow","great","good","perfect","cool","nice","awesome","fine","thanks","sorry","wait","stop","then","first","next","afterwards","finally","later","today","tonight","tomorrow","maybe","again","also","listen","look","see","sweetie","sweetheart","darling","dear","honey","love","friend","buddy","pal","girl","girls","ladies","fillies","mares","guys","gals","pony","ponies","all","everybody","folks","done","ready","quick","quickly","careful","seriously","actually","basically","well","dude","bro","lol","haha","ugh","uh","um","mhm","after","before","instead","alternatively","hello","hi","morning","evening"]


static func _names_someone(line:String,said:="")->bool:
	var spoken:=said.strip_edges().get_slice(",",0).split(" ",false)
	if spoken.size()==1 and spoken[0].is_valid_identifier() and spoken[0].to_lower() not in OPENERS:return true
	if spoken.size() in [2,3] and Array(spoken).all(func(w:String)->bool:return w.is_valid_identifier() and w[0]!=w[0].to_lower() and w.to_lower() not in OPENERS):return true
	if not _called.has("#"):
		_called["#"]=true
		learn_names(NAMES.keys().filter(func(k:String)->bool:return NAMES.kind(k) not in ["place","term"]))
	var lead:=line.get_slice(",",0).strip_edges()
	for greeting:String in ["hey ","hi ","hello ","okay ","ok ","and ","miss ","princess "]:lead=lead.trim_prefix(greeting)
	return _called.has(lead)


static func _place(line:String)->String:
	var city:=DIRECTORY.CITY.mentions(line)
	if city.names.size()>1:return "ambiguous"
	var found:String=city.names[0] if not city.names.is_empty() else ""
	line=city.rest
	for key:String in LABELS:
		if _has(line,LABELS[key]):
			if not found.is_empty():return "ambiguous"
			found=key
	return found


## A conversational closing isn't authority to issue an outing on
## somebody else's behalf. Match whole social clauses only. Even one
## different clause (a request, future arrangement, question or stop)
## leaves that conversation with the normal evaluator.
const PARTING:=r"^(?:bye(?: bye)?|good ?bye|farewell|so long|good ?night|take care(?: of yourself)?|(?:see|catch|talk to) (?:you|ya)(?: (?:soon|around|later|next time|tomorrow))?|have a (?:nice|good|lovely|great) (?:day|afternoon|evening|night|one))$"
const SOCIAL:=r"^(?:ok(?:ay)?|well|thanks?(?: you)?(?: (?:so much|again|for [a-z ]{1,45}))?|thank you(?: so much)?|(?:it|this|that) (?:was|has been) (?:a |an )?(?:good|great|wonderful|nice|lovely|fun|pleasant|beautiful|delightful|fine|interesting)(?: (?:[a-z ]{1,20} )?(?:time|story|storytelling|chat|talk|visit|conversation|afternoon|day|evening|seeing you|meeting you|talking to you|having you here))?|(?:nice|good|great|lovely) (?:talking to|to see|to meet|seeing|meeting) you|(?:i'll|i will|let me) let you (?:get back to (?:it|work|that|your [a-z]+)|go|be|carry on)|(?:i've|i have) got to go|(?:i'm|i am) (?:off|leaving|heading out))$"


static func parting(line:String)->bool:
	if "?" in line or not _has(line,r"\b(?:bye|goodbye|farewell|so long|good ?night|take care|(?:see|catch|talk to) (?:you|ya)|have a)\b"):return false
	var closed:=false
	for part:String in _rx(r"[,!.;…]+").sub(line,"\n",true).split("\n",false):
		var chunk:=part.strip_edges()
		if chunk.is_empty():continue
		if _has(chunk,PARTING):closed=true
		elif not _has(chunk,SOCIAL):return false
	return closed


# Several questions can still form a single information request.
# Every clause must be observational. A distinct instruction to act
# stays on the existing action path, with its normal permission checks.
static func _observation_clauses(line:String)->bool:
	if _has(line,NEGATIVE) or _has(line,r"[\x22\x60“”‘]|\b(?:said|says|read|story|pretend|imagine|asked|if|unless|otherwise|when|after|before)\b"):return false
	var clauses:=_rx(r"[.?!;]+(?:\s+|$)").sub(line,"\n",true).split("\n",false)
	if clauses.is_empty():return false
	for source:String in clauses:
		var clause:=source.strip_edges()
		if _has(clause,r"\b(?:and|then|or|also|please|to)\s+(?:then\s+|please\s+|could you\s+|can you\s+)?(?:go|walk|try|wait|follow|stay|move|turn|take|bring|show|lead|give|cook|buy|use|open|close|put|hold|sit|step|face|pick|eat|play|return|serve|keep|find a place)\b|,\s*(?!(?:how|which|who|what|where|whether|why)\b)"):return false
		if not _has(clause,r"^(?:please )?(?:inspect|compare|measure|identify|describe|count|list|examine|what|where|which|who|whose|is|are|has|have|does|do you see|can you see)\b"):return false
	return true


static func inquiry(line:String)->bool:
	# "Have a drink" is an imperative. "Have we got anything to
	# drink?" is still a read. Qualify this before clause grouping.
	if _has(line,r"^(?:please )?have (?:an?|some|your|this|that|the) "):return false
	# Normal contractions and timetable/fit questions describe what
	# can be seen now. Quoted, conditional and past speech stay out.
	line=_rx(r"^(what|when|where|who|how|which)'s\b").sub(line,"$1 is")
	if _has(line,r"^(?:when (?:does|is|will) (?:the |our |a )?(?:next )?(?:train|express|departure)\b|where would [a-z ]+ (?:fit|go)\b|(?:are you able to|do you) see\b)") and not _has(line,NEGATIVE) and not _has(line,r"[.?!;] .+|[\x22\x60“”‘]|\b(?:if|then|and|asked|said|story|quote|yesterday)\b"):return true
	if _has(line,r"^(?:please )?(?:inspect|compare|measure|identify|describe|count|list|examine|is|are|has|have)\b|[.?!;] .+") and _observation_clauses(line):return true
	if not _has(line,r"^(?:(?:what|where|who|which|whose)\b|(?:can|could|would) you (?:see|tell|check|find out|inspect|look at)\b)"):return false
	if _has(line,NEGATIVE) or _has(line,r"(?:[\x22\x60“”‘]|(?:^| )'|'(?:$|[.,?!])|\b(?:says?|reads?|story|diary|letter|sign|quote|memory|asked|said|used to|suppose|if|was|were|would happen|did)\b)"):return false
	# Leave multi-part requests to the normal action ticket. A question
	# about a capability does not grant permission to use it.
	if _has(line,r"[.!?] .+|(?:[, ](?:then|otherwise|first|and then)\b)|\band (?:please |can you |could you |would you )?(?:go|move|sit|follow|face|cook|bring|show|tell|give|buy|walk|wait|place|put|step)\b"):return false
	if _has(line,r"^(?:can|could|would) you "):
		return _has(line,r"\b(?:who|what|when|how|where|which|whose|whether|anything|something|inside|nearby|around|holding|wearing)\b")
	return _has(line,r"\b(?:am|is|are|do|does|can|could|has|have|changed|nearby|visible)\b")


## A guide may offer a first walk to Town Hall. These labels only
## describe a direct request. They never grant the walk or give a house.
static func orientation(line:String)->Dictionary:
	var start:=r"^(?:(?:would|will|could|can) you (?:please )?|please )?"
	var ending:=r"(?:,? please)?[?.!]*$"
	if _has(line,start+r"(?:(?:show (?:me|us) around|give (?:me|us) a tour of) (?:the )?(?:town|village|ponyville|horseville)|show me how to get to town hall)"+ending):
		return {"kind":"guide","to":"town_hall","purpose":"tour"}
	if _has(line,start+r"(?:(?:take|lead|bring|walk|guide) (?:me|us) to (?:attend )?(?:the |a )?royal welcome(?: at town hall)?|(?:take me to meet|introduce me to) (?:princess )?(?:celestia|celeste) at town hall)"+ending):
		return {"kind":"guide","to":"town_hall","purpose":"welcome"}
	if _has(line,start+r"(?:show (?:me|us) where (?:the )?(?:produce )?market is|show me (?:where to buy food|where to get groceries)|take me grocery shopping)"+ending):
		return {"kind":"guide","to":"market","purpose":"supplies"}
	return {}


static func read(words:String,id:String,listener:String,group:bool,paired:bool,invited:bool,running:=false,profile:Dictionary={},audience:=0)->Dictionary:
	if words.is_empty() or words.length()>500:return {}
	var line:=plainly(_rx(r"\s+").sub(words.to_lower().replace("’","'").strip_edges()," ",true))
	var named:=_label(line,id,profile)
	if not named.is_empty():line=named
	# A direct question about the present may warrant a read, never a
	# physical instruction. Reported speech and memories retain no ticket.
	if not group and listener==id:
		var welcome:=orientation(line)
		if not welcome.is_empty():return welcome
		# A question about her own plans can prompt a spoken, optional
		# invitation to an existing event. It authorizes no movement.
		if _has(line,r"^(?:(?:what (?:are you (?:doing|up to)|plans do you have)|(?:do you )?have (?:any )?plans|are you free) (?:for )?(?:later|today|tonight|this (?:morning|afternoon|evening)))[?.!]*$"):
			return {"kind":"inquiry","plans":true}
		if _has(line,r"^(?:(?:would you (?:like to )?|could you |can you |please )?invite me (?:to|for) tea|(?:shall we|could we|can we|would you like to) (?:have|meet for|join me for) tea)(?: (?:later|today|this afternoon|at four))?[?.!]*$"):
			return {"kind":"inquiry","plans":true}
		if inquiry(line):return {"kind":"inquiry"}
	# An explicit end to company is local and immediate. A social
	# farewell alone still preserves existing duties.
	if paired and not group and listener==id and _has(line,r"^(?:(?:ok(?:ay)?|thanks|thank you|well)[, ]+)*(?:you (?:can|may) (?:go|head off|go back to (?:work|what you were doing))|(?:we can|let's) (?:part ways|split up))(?: here| now)*(?:[, ]+(?:thanks|thank you))?[.!]*$"):return {"kind":"cancel"}
	if paired and not group and listener==id and _has(line,r"^i(?:'m| am) (?:going|walking|heading|leaving|setting)(?: off| out| home)? (?:alone|on my own|by myself|without you)(?: now)?(?:[.!]+|$)"):
		var rest:=_rx(r"^[^.!]+[.!]*").sub(line,"").strip_edges()
		if rest.is_empty() or parting(rest):return {"kind":"cancel"}
	if parting(line):return {"kind":"farewell"}

	if _has(line,REPORT) and not _has(line,r"[.!?] (?:please |now |can you |could you |let's |will you |would you |come |walk |want |join |i need )"):
		return {"kind":"story"}
	if _has(line,r"\b(?:it|she|he|they|the (?:sign|letter|message|book|note)) (?:says?|reads?|said|told me|wrote)[,: ]+[\x22\x27“‘]"):return {"kind":"story"}
	var count:=ADDRESS.audience_count(line)
	var group_call:=count>0 or _has(line,PLURAL)
	if group_call:line=_rx("^(?:"+ADDRESS.COUNTED+"|every(?:one|pony|body)|all of you|you (?:guys|all)|friends)[, ]+").sub(line,"")
	var called:=_has(line,CALL) or _has(line,r"^(?:(?:please|now) )?follow(?: on foot)?(?:$|[,.!?])")
	var place:=_place(line)
	var showing:=_has(line,GUIDE)
	var stop:=_has(line,STOP)
	var bare:=_has(line,UNCERTAIN)
	var change:=paired and _has(line,CHANGE)
	var gaze:=_has(line,r"\b(?:look(?:ing)? (?:at|toward)|glanc(?:e|ing) (?:at|toward)|watch(?:ing)? |face |fac(?:ing|e) |turn (?:to |toward))") and _has(line,r"\b(?:(?:don\x27t|do not) (?:walk|move|budge)|just (?:look|face|turn)|no (?:walking|moving)|without (?:moving|getting up|walking)|from (?:here|where you are|right where you are)|keep (?:walking|doing|waiting))\b")
	var moving:=gaze or called or showing or stop or bare or place!="" or _has(line,FIRST)
	if not moving:return {}
	if count<0 or (count>0 and (not group or (audience>0 and count!=audience))):return {"kind":"unclear"}
	if named=="" and id!=listener and not group_call and not (group and _called_too(line,id,profile)):return {"kind":"other"}
	if named=="" and _has(line,r"^(?!(?:please|hey|well|okay|ok|actually|now|so|everypony|everyone|both of you|you two|you all|you both|friends|on second thought|all right|come on|(?:come|walk|go) (?:with me|along)|(?:would|could|will|can) you|if you (?:want|like|care)),)[a-z]+(?: [a-z]+){0,2}, ") and not _has(line,r"^(?:i |we |i'|we'|the |you |let's |there |what |here |(?:please |just )?(?:face|watch|look at|look toward|turn to|turn toward|hold|check|inspect|follow|approach|walk to|wait for|find) )") and _names_someone(line,words):return {"kind":"other"}
	if _has(line,r"[“”\x22‘\x60]|(?:^| )'|'(?:$|[.,?!])") or _has(line,r"\b(?:she|he|they) (?:said|asked|told|wanted|wants)\b"):return {"kind":"report"}
	if stop and (paired or running):return {"kind":"cancel"}
	if _has(line,NEGATIVE) or _has(line,r"\bif (?:i|we|you) (?:were|went|had|could|ever)|\bwould(?:n\x27t)? (?:you|it) .+ if (?:i|we) "):return {"kind":"report"}
	if gaze:return {"kind":"glance"}
	if bare:
		return {"kind":"along","to":"","prior":true} if invited or paired else {"kind":"unclear"}
	if place=="ambiguous":return {"kind":"unclear"} if called or showing or change else {"kind":"mention"}
	if showing and not place.is_empty():return {"kind":"guide","to":place}
	if showing and _has(line,r"\bcaf[eé](?:$|[.,?! ])"):return {"kind":"guide","to":"cafe"}
	if group_call and not place.is_empty() and _has(line,r"^(?:to|over to|off to|back to)\b"):return {"kind":"along","to":place,"change":change,"group":group}
	var together:=_has(line,r"\b(?:let's|we should|shall we|can we|could we) (?:walk|head|go|check|stop|visit|try)\b")
	if not (called or (not place.is_empty() and (_has(line,FIRST) and _has(line,r"\b(?:with (?:me|us)|come|join|along|company|showing you)\b") or together or change))):return {"kind":"mention"} if not place.is_empty() else {}
	if _has(line,r"\b(?:if|unless|when|until|once|after|before)\b") and not _has(line,r"\bif you (?:want|like|feel like it|care)\b"):return {}
	return {"kind":"along","to":place,"change":change,"group":group and group_call}


## A reply that answers first and then asks: "Sure! Where are we going?" Beside a plan that only walks along
## the question is small talk, not a no. The plan is hers, so nothing is guessed from her words: a lone
## question ("Shall I come along?") still waits for his answer, and a refusal is one with or without it.
const SPENDS:=["buy","use","purchase","transact","give_item","lend","return_copy","give_back"]
const WALKS:=["follow","regroup","lead","join","find_place","find_exit","stand","face","step"]

static func walk_only(steps:Array)->bool:
	var along:=false
	for item:Variant in steps:
		if not item is Dictionary or not item.get("tool","") in WALKS:return false
		along=along or item.tool in ["follow","regroup","lead"]
	return along


static func statement(text:String)->String:
	var line:=text.strip_edges()
	while line.ends_with("?") or line.ends_with("？"):
		var parts:=_rx(r"^(.*[.!…—–])[^.!?？…—–]*[?？]+$").search(line.replace("\n"," "))
		line=parts.get_string(1).strip_edges() if parts!=null else ""
	return line


## In the plain notation the list of steps is her answer, since a no leaves it empty. "Alright, I'm up. What's on your
## mind?" goes ahead. A plan behind a lone question or a no still waits, and so does spending while she asks something.
static func answered(text:String,steps:Array,written:=false)->bool:
	var first:=statement(text)
	if written and first!="" and not declined(first):
		return first==text.strip_edges() or not steps.any(func(row:Variant)->bool:return row is Dictionary and SPENDS.any(func(k:String)->bool:return '"tool":"'+k+'"' in JSON.stringify(row)))
	return first!=text.strip_edges() and walk_only(steps) and not declined(first)


static func declined(text:String)->bool:
	var line:=text.strip_edges().to_lower().replace("’","'")
	# "I'm not with you yet, so I'll come along" describes now and then
	# agrees. Only that remark is set aside. Every other word still counts.
	line=_rx(NOW_THEN).sub(line,"")
	line=_rx(r"^no (?:problem|worries|trouble|doubt|objections?)\b").sub(line,"yes")
	# "I can't promise toast, but I'll come along": what follows the last "but" is the answer.
	var parts:=line.split(" but ")
	if parts.size()>1:line=parts[-1].strip_edges()
	# "I can't cook here, so I'll come along" agrees too.
	var so:=line.split(", so i'll ")
	if so.size()>1:line="i'll "+so[-1].strip_edges()
	# "I'm not busy, but I'll stay here", "..., so I'll wave from here" and "..., so I'll not follow" do not.
	if (parts.size()>1 or so.size()>1) and _has(line,r"^i'll (?:just |only |rather )?(?:not\b|wave\b|stay (?:right )?here[.!]*$)"):return true
	return line.is_empty() or line.ends_with("?") or line.ends_with("？") or _has(line,REFUSAL) or _has(line,r"^(?:sorry[, ]+)?no(?:$|[,.!;:]| (?:thanks|thank|way|i|you|we|he|she|not|never|sorry|chance|sir|ma'am|need|please|deal|dice|more|can)\b)")


## Short prompts describe a single agreed walk, not an entire
## catalogue of unrelated activities. Keep the normal tools available
## for a longer request. The displayed example grants no permissions.
static func focus(words:String,t:Dictionary)->String:
	var key:String=t.walk.get("to","")
	var kind:String=t.walk.get("kind","")
	if key.is_empty() or not DIRECTORY.PUBLIC.has(key) or kind not in ["along","guide"]:return ""
	if t.has("touch") or t.has("offer") or words.length()>146:return ""
	var line:=words.to_lower().replace("’","'")
	if not t.walk.has("purpose") and _has(line,r"\d|\b(?:before|after|first|if|once|when|as long as|then|next|until|unless|stop|wait|hold|door|open|outside|inside|look|seat|sit|instead of|take a|buy|order|fetch|pick|bring|every|eat|cook|play|drink|pay|give|stay|meet|find|fly|save|call|remember how|shoulder|turn|run|book|borrow|ask|ask for|in case|otherwise|train|walk past|via|but|and)\b"):return ""
	if kind=="along" and not t.tools.has("follow"):return ""
	if kind=="guide" and (not t.tools.has("lead") or not t.tools.has("find_place")):return ""
	if DIRECTORY.address(t.actor.get_ref(),key).is_empty():return ""
	var purpose:="The player leads to "+key+". follow() remembers this destination. Optional side left, right or behind."
	var code:="follow()"
	if kind=="guide":
		purpose="The player asks you to lead to "+key+"."
		match t.walk.get("purpose",""):
			"tour":purpose+=" Start at Town Hall. The guest room stays available."
			"welcome":purpose+=" A daytime introduction can be requested on arrival. A visit depends on availability. Do not promise a visit or a house."
			"supplies":purpose+=" Just lead them to the stalls. Let them choose what to buy."
		code="lead(find_place("+key+"))"
	return "\n"+purpose+" Reply naturally. Only if accepting now, end with this separate HoofScript line. No action tags or second invitation.\n<plan>{\"hs\":\""+code+"\"}</plan>"


static func cue(frame:Dictionary)->String:
	var key:String=frame.get("to","")
	match frame.get("kind",""):
		"along":
			if key!="":return ". Player leads to "+key+". If joining, follow() remembers it. No proposal."
		"glance":return ". Gaze only. face(target) keeps current work. No wait()."
		"guide":return ". Player wants you to lead to "+key+"."
		"unclear":return ". No clear trip. Ask, no action."
		"story","farewell":return ". Just talk. No new actions."
		"other","report":return ". No travel request to you."
	return ""


## Never infer an action from a spoken yes. For a simple, voluntary
## walk the human can supply an omitted place. Check the unmodified
## program before binding. Never discard a payment, condition, timeout,
## explicit destination, requested side or a subroutine.
static func bind_trip(ticket:Dictionary,code:Dictionary)->String:
	var frame:Dictionary=ticket.get("walk",{})
	var kind:String=frame.get("kind","")
	if kind.is_empty() or ticket.origin!="request" or ticket.get("retries",0)>0:return ""
	var steps:Array=code.steps
	if kind=="inquiry":
		if frame.get("plans",false) and ticket.get("question",false) and steps.size()==1 and steps[0].get("tool")=="invite_tea" and not steps[0].has("fail"):return ""
		return "" if inquiry_steps(steps) or steps.size()==1 and steps[0].has("return") else "not_addressed"
	if kind=="glance":
		if not code.has("save") and not code.has("on") and steps.size()>1 and steps.back().get("tool")=="wait" and steps.back().size()==1:
			# An unqualified hold after an explicit glance used to turn
			# "just look" into five minutes of staying. Keep a gaze only.
			var rest:=steps.slice(0,-1)
			if only_gaze(rest):
				steps.pop_back()
				ticket.gaze_only=true
		return "" if only_gaze(steps) or steps[0].has("return") else "not_addressed"
	if kind=="story":return "not_addressed"
	if not travels(steps):return ""
	if kind in ["report","other","unclear","cancel"]:return "not_addressed"
	# A witnessed proposal asks the player for a decision. It is not
	# the pony agreeing to a walk, even when the player said "join me".
	if ticket.get("inviting",false) and ticket.get("question",false) and steps.front().get("tool","") in ["propose","travel","prepare_pan"]:return ""
	# A place in a question or anecdote isn't company. Stay out of
	# the way of other requests (a table inside that building, etc.).
	if kind=="mention":return "not_addressed" if company_action(steps) else ""
	if ticket.get("question",false) or ticket.get("walk_declined",false):return "declined"
	if code.has("save") or code.has("on") or code.has("preview"):return ""
	var key:String=frame.get("to","")
	var places:={}
	var accepted:=-1
	var last:=""
	for i in steps.size():
		var item:Dictionary=steps[i]
		var tool:String=item.get("tool","")
		var args:Dictionary=item.get("args",{})
		if item.has("fail") or tool.is_empty():return ""
		match tool:
			"find_place":
				if item.has("as"):places["$"+str(item["as"])]=args.place
			"follow":
				if kind=="guide":return "wrong_leader"
				if key!="" and args.get("to",key)!=key:return "wrong_destination"
				if accepted>=0:return ""
				accepted=i
				last=args.get("to",key)
			"lead":
				if kind=="along" and key!="":return "wrong_leader"
				if key!="" and places.get(args.target,key)!=key:return "wrong_destination"
			"wait_for":
				if args.event=="arrived" and args.has("target") and accepted>=0:
					if not places.has(args.target) or places[args.target]!=last:return "wrong_destination"
			"propose","find_exit","find_door","approach","hold_open","release","join","answer","delay":pass
			_:return ""
	if accepted<0:return ""
	ticket.walk_to=last
	var follow:Dictionary=steps[accepted]
	if key!="" and not follow.get("args",{}).has("to"):
		if not follow.has("args"):follow.args={}
		follow.args.to=key
		ticket.inherited=key
	# The player invited this speaker to this walk. An unconditional
	# company handshake before accepting the very same trip is redundant.
	# Do not generalise this to other activities or a later question.
	if accepted>=2 and not ticket.has("offer") and not key.is_empty() and kind=="along" and steps[0].get("tool")=="propose" and steps[0].args.activity=="company" and steps[1].get("tool")=="wait_for" and steps[1].args.size()==1 and steps[1].args.event=="accepted" and not steps[1].has("as"):
		steps.pop_front()
		steps.pop_front()
		ticket.accepted_invitation=true
	return ""


static func company_action(rows:Array)->bool:
	for item:Dictionary in rows:
		var key:String=item.get("tool","")
		if item.has("call") or key in ["follow","lead","join","regroup","leave","travel"] or (key=="propose" and item.get("args",{}).get("activity")=="company"):return true
		for branch in ["then","else","do","fail"]:
			if item.get(branch) is Array and company_action(item[branch]):return true
	return false


static func travels(rows:Array)->bool:
	for item:Dictionary in rows:
		if item.has("call") or item.get("tool","") in ["follow","lead","join","regroup","leave","approach","step","wait","visit","travel","propose","fly_to","trick","air_show","lie_down","sit_down","stand","hover","land","circle_over","call_pony","send_pony","go_home","go_to_bed","wake_up"]:return true
		for branch in ["then","else","do","fail"]:
			if item.get(branch) is Array and travels(item[branch]):return true
	return false

const READS:=preload("res://world/companions/program.gd")
const SENSE:=READS.SENSE


static func only_read(rows:Array)->bool:
	return READS.only_read(rows)


static func inquiry_steps(rows:Array)->bool:
	return READS.inquiry_steps(rows)


static func only_gaze(rows:Array)->bool:
	return READS.only_gaze(rows)
