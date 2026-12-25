extends RefCounted
## "Help me into my vest." "Could you take my cap off for me?" "May I help
## you out of your scarf?" One named piece, one direction, this turn only.
## close_request.gd has already refused quotes, hypotheticals, negatives and
## another time. Its reply rules decide whether she agreed.
const PIECE:=preload("res://world/customization/thread/piece.gd")
const VERB:="help_dress"
const GROUP:=&"dressing_help"
const THING:="(?:my|this|that|the) ([a-z -]{3,24}?)"
const MY:="my ([a-z -]{3,24}?)"
const HERS:="your ([a-z -]{3,24}?)"
## What Anon calls his own clothes, as cuts of the pieces he can own.
const MINE:={"vest":["vest"],"quilted vest":["vest"],"waistcoat":["vest"],"coat":["vest","suit"],"jacket":["suit","vest"],
	"suit jacket":["suit"],"suit":["suit"],"shirt":["shirt","suit"],"day shirt":["shirt"],"trousers":["pants"],"suit trousers":["pants"],
	"pants":["pants"],"shoes":["shoes"],"dress shoes":["shoes"],"cap":["cap"],"hat":["cap"],"propeller cap":["cap"]}
const ME_ON:=["help me (?:get |to get )?(?:into|in) %s","help me (?:to )?(?:put|get) on %s","help me (?:to )?(?:put|get) %s (?:back )?on","help me on with %s","put %s (?:back )?on(?: me)?","dress me in %s"]
const ME_OFF:=["help me (?:get |to get )?out of %s","help me (?:to )?(?:take|get) off %s","help me (?:to )?(?:take|get|slip) %s off","help me off with %s","(?:take|slip) %s off(?: me)?","(?:take|slip) off %s"]
const YOU_ON:=["help you (?:get )?(?:back )?(?:into|in) %s","help you (?:put|get) on %s","help you (?:put|get) %s (?:back )?on","help you on with %s","put %s (?:back )?on(?: you)?"]
const YOU_OFF:=["help you (?:get )?out of %s","help you (?:take|get) off %s","help you (?:take|get|slip) %s off","help you off with %s","(?:take|slip) %s off(?: you)?","(?:take|slip) off %s"]
## Only his own offer may touch her clothes. "Take off your scarf" stays her own act.
const OFFERED:=r"^(?:(?:can|could|may|shall|should) i |let me |(?:do you want|would you like|want) me to |(?:would you like|do you want|want|need) (?:some |a )?help (?:getting )?)(?:please )?"
static var _rx:={}


static func _find(line:String,forms:Array,thing:String)->String:
	for form:String in forms:
		# "The hat" may be hers. Without "me" in the sentence it has to be "my hat".
		var rule:="^"+form%(MY if thing==THING and not form.begins_with("help me") else thing)+"$"
		if not _rx.has(rule):_rx[rule]=RegEx.create_from_string(rule)
		var hit:RegExMatch=_rx[rule].search(line)
		if hit!=null:return hit.get_string(1).strip_edges()
	return ""


## `line` keeps who asked. `request` has "could you" and "please" removed.
static func read(line:String,request:String)->String:
	if not _rx.has(OFFERED):_rx[OFFERED]=RegEx.create_from_string(OFFERED)
	var mine:=_rx[OFFERED].search(line) as RegExMatch
	if mine!=null:
		var act:=line.substr(mine.get_end())
		if act.begins_with("into ") or act.begins_with("out of ") or act.begins_with("on with ") or act.begins_with("off with "):act="help you "+act
		for on:bool in [true,false]:
			var piece:=_find(act,YOU_ON if on else YOU_OFF,HERS)
			if piece!="":return "%s:you:%s:%s"%[VERB,"on" if on else "off",piece]
		return ""
	for on:bool in [true,false]:
		var piece:=_find(request,ME_ON if on else ME_OFF,THING)
		if MINE.has(piece):return "%s:me:%s:%s"%[VERB,"on" if on else "off",piece]
	return ""


static func short_name(item:String)->String:
	return {"suit":"suit jacket","pants":"trousers","shoes":"shoes","shirt":"shirt","vest":"vest","cap":"cap"}.get(PIECE.cut(item),"clothes")


static func _owner(service:Node)->Node:
	return service.get_tree().get_first_node_in_group(GROUP) if service.is_inside_tree() else null


## His own piece by that word: worn, or in his hand first and then his case.
static func _mine(help:Node,word:String,on:bool)->Dictionary:
	var ui:Node=help.inventory
	var cuts:Array=MINE.get(word,[])
	var worn:Dictionary=ui.inventory.tailoring.get("wear",{})
	if not on:
		for cut:String in cuts:
			for item:String in worn.values():
				if PIECE.cut(item)==cut:return {"item":item,"token":""}
		return {}
	for held:Variant in ui.held.values():
		if is_instance_valid(held) and PIECE.cut(str(held.get_meta("item_id",""))) in cuts:
			return {"item":held.get_meta("item_id"),"token":str(held.get_meta("token",""))}
	var found:=[]
	for item:String in help.RAIL.new(ui.inventory,ui.clothing).in_case():
		if PIECE.cut(item) in cuts:found.append(item)
	return {"item":found[0],"token":""} if found.size()==1 else {"many":true} if found.size()>1 else {}


static func offer(service:Node,t:Dictionary,request:String,menu:Dictionary)->String:
	var help:=_owner(service)
	var pony:Node3D=t.actor.get_ref()
	if help==null or not is_instance_valid(pony) or not help._open():return ""
	var on:=request.get_slice(":",2)=="on"
	var word:=request.get_slice(":",3)
	var way:="into" if on else "out of"
	if request.get_slice(":",1)=="you":
		var rows:Array=help.pieces(pony,t.id).filter(func(row:Dictionary)->bool:return row.on==on)
		var kinds:Array=help.WARDROBE.match_item(word,rows.map(func(row:Dictionary)->String:return row.kind))
		if kinds.size()!=1:return ". No one piece called %s to help you %s."%[word,way]
		t.dressing={"kind":kinds[0],"on":on}
		t.touch=VERB
		menu[VERB]={}
		return ". Anon offers to help you %s your %s with his own hands. Only if you agree, use help_dress() alone."%[way,help.piece_name(kinds[0])]
	var own:=_mine(help,word,on)
	if own.has("many"):return ". He has more than one. Ask him to hold the one he means."
	if own.is_empty():return ". He has no %s to be helped %s."%[word,way]
	var why:String="come closer" if help._gap(pony)>3.75 else help._reason(pony,t.id,on,own.item,own.token,true)
	if why!="":return ". You cannot help him with it now: %s."%why.trim_suffix(".")
	t.dressing={"item":own.item,"token":own.token,"on":on}
	t.touch=VERB
	menu[VERB]={}
	return ". Anon asks you to help him %s his %s. Only if you agree, use help_dress() alone."%[way,short_name(own.item)]


static func accept(service:Node,t:Dictionary)->bool:
	var help:=_owner(service)
	var pony:Node3D=t.actor.get_ref()
	if help==null or not t.has("dressing") or not is_instance_valid(pony):return false
	var plan:Dictionary=t.dressing
	if plan.has("kind"):return help.allow(pony,plan.kind,plan.on)
	return help.ask(pony,plan.on,plan.item,plan.token,true)==""


static func finish(service:Node,id:String)->bool:
	var help:=_owner(service)
	return help!=null and help.stop(id)
