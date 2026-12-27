extends RefCounted
## An individual spoken invitation is one short-lived capability.
## Only the current line may use it. The saved and ambient
## routines never contain a standing permission for physical contact.
const TEXT:=preload("res://world/relationships/relationship_intent.gd")
const NAMES:=preload("res://world/names/names.gd")
const BED_ACTIONS:=["lie_beside","switch_sides"]
const VERBS:=preload("res://world/companions/blocks/catalogue.gd").REQUEST_ONLY
const DRESSING:=preload("res://world/customization/thread/dressing_request.gd")
# Accept a request frame, an action and its matching participants.
# Do not search for a keyword inside a story, negative or quotation.
const START:=r"^(?:hey[, ]+|okay[, ]+|ok[, ]+|please[, ]+|just |go ahead and )+"
const ASK:=r"^(?:(?:(?:would you like|do you want|want|care) to |(?:can|could|will|would) you (?:mind )?|(?:do you )?wanna |how about (?:you )?|feel like |you (?:can|could) |let's )(?:please )?)"
const HERE:=r"^(?:come(?: on)?(?: over| here| up here)?(?: and| to)? |go ahead and )"
const TAIL:=r"(?:,? (?:please|now|for (?:a |one )?(?:little )?(?:bit|moment|minute|while|second)|for now|for you|for me|right here|here|like a cat|thanks|thank you))+$"
const STOP:=r"^(?:stop(?: that| (?:touching|hugging|holding|cuddling) me| (?:hugging|cuddling|here|it))?|let me go|let go(?: of me)?|(?:give me|i need|can i have|can i get) (?:some )?space|(?:(?:that's|that is) )?enough|(?:i (?:want|need) to|let's) (?:get|stand) up|let me (?:up|stand up|get up)|get (?:up|off(?: my (?:lap|knees?))?)|off you go|back off|we're done|not anymore|no more (?:hugs|belly rubs|cuddles|cuddling)|(?:can|could) we stop(?: (?:here|now|hugging|cuddling))?|(?:i'm|i am) done|(?:please )?let go of my (?:arm|hand)|stop (?:the )?(?:hug|belly rub))$"
const ON_LAP:=r"^(?:sit(?:ting)?|curl(?:ing)?(?: up)?|climb(?:ing)?|hop(?:ping)?|get(?:ting)?|snuggl(?:e|ing)(?: up)?|lie(?: down)?|lying(?: down)?)(?: up)?(?: here| up here)? (?:on(?:to)?|in(?:to)?|across) my (?:lap|knees|legs|thighs)$"
const HEAD:=r"^(?:rest(?:ing)?|put(?:ting)?|settle|set(?:ting)?|lay(?:ing)?|lean(?:ing)?) your (?:head|chin|cheek|muzzle)(?: down)? (?:on(?:to)?|in|across|against|over) my (?:lap|knees?|legs?|thighs?)$"
const BACK:=r"^(?:roll(?:ing)? (?:all the way )?over(?: on(?:to)? your back)?|(?:roll(?:ing)?|lie|lay|turn(?:ing)?|flop(?:ping)?|lying)(?: down)? on(?:to)? your back)$"
const RUB:=r"^(?:(?:(?:can|may|could) i |let me |(?:want|like) me to |(?:do you want|would you like) me to )(?:(?:rub|scratch|pet) your (?:belly|tummy)|give your (?:belly|tummy) a (?:rub|scratch)|give you a (?:belly|tummy) (?:rub|scratch))|(?:(?:do you )?want |would you like |how about |up for )?a (?:belly|tummy) (?:rub|scratch)|(?:having|get(?:ting)?) your (?:belly|tummy) (?:rubbed|scratched))$"
# The subject of a request determines the object of an embrace.
# "Could I hug you" and "could you hug me" have opposite grammatical
# subjects. Stripping the subject first would allow either object.
const HUG:=r"^(?:(?:hug|cuddle)(?: me)?|hold me|cuddle (?:up )?with me|huddle with me|wrap your (?:arms|hooves|forelegs) around me|give (?:me|us) a (?:hug|cuddle)|(?:for )?a (?:hug|cuddle))$"
const GIVE:=r"^(?:(?:can|could|may) i |let me |(?:i'd|i would) like to |i (?:want|need) to |(?:would you like|do you want|want) me to )(?:(?:hug|cuddle|hold) you|give you a (?:hug|cuddle)|cuddle (?:up )?with you)$"
const SHARE:=r"^(?:(?:can|could|may) we |let's )(?:(?:have|share) a (?:hug|cuddle)|(?:hug|cuddle)(?: up| together| each other)?)$"
const RECEIVE:=r"^(?:(?:can|could|may) i (?:have|get) |(?:do you )?want |would you like |i (?:need|could (?:really )?use) |(?:i'd|i would) like )a (?:hug|cuddle)(?: from (?:you|me))?$"
const WITH:=r"^(?:(?:lie|lay|curl|snuggle)(?: down| up)?(?: here)? (?:beside|next to|with) me(?: in bed)?|join me in bed|come to bed with me|stay here beside me)$"
const SWITCH:=r"^(?:(?:can we )?(?:switch|swap|trade|change) (?:places|sides)|let me have the other side|can i have the other side)$"
static var _grammar:Dictionary={}


static func _pattern(template:String)->RegEx:
	if not _grammar.has(template):_grammar[template]=RegEx.create_from_string(template)
	return _grammar[template]


static func _strip(line:String,template:String)->String:
	return _pattern(template).sub(line,"").strip_edges()


static func read(words:String,id:String)->String:
	if words.length()>180:return ""
	var raw:=words.strip_edges().to_lower().replace("’","'")
	if raw.is_empty():return ""
	# In this one invitation frame "if" describes the present request.
	# Keep the ordinary hypothetical and reported-speech guard elsewhere.
	raw=_pattern(r"^(?:would you |do you )?mind if i ").sub(raw,"may i ")
	if raw.begins_with("may i "):
		for past:String in ["gave","hugged","held","rubbed","scratched","cuddled"]:
			if raw.begins_with("may i "+past+" "):
				var base:String={"gave":"give","hugged":"hug","held":"hold","rubbed":"rub","scratched":"scratch","cuddled":"cuddle"}[past]
				raw="may i "+base+" "+raw.trim_prefix("may i "+past+" ")
				break
	var line:=TEXT.normalize(raw,NAMES.display_name(id,id.replace("_"," ").capitalize()))
	if line=="":return ""
	line=_strip(_strip(line,START),TAIL)
	if _pattern(STOP).search(line):return "end"
	if _pattern(r"\b(?:don't|do not|won't|can't|cannot|not|never|without|instead|rather|later|tomorrow|yesterday|earlier)\b").search(line):return ""
	var request:=_strip(_strip(line,ASK),START)
	if _pattern(STOP).search(request):return "end"
	var clothes:=DRESSING.read(line,request)
	if clothes!="":return clothes
	var action:=_strip(request,HERE)
	if action=="" or action=="here":return ""
	# Asking whether they feel like cuddling leaves the type of contact
	# open (sofa, bed, hug). A specific invitation is still actionable.
	if action=="cuddle" and _pattern(r"^(?:would you like|do you want|want|care) to ").search(line):return ""
	if _pattern(ON_LAP).search(action) or _pattern(r"^(?:climb|hop|get) up(?: here)? and (?:sit|curl up) (?:in|on|across) my (?:lap|knees)$").search(action):return "sit_lap"
	if _pattern(HEAD).search(action):return "rest_head"
	if _pattern(BACK).search(action):return "roll_over"
	if _pattern(RUB).search(action) or _pattern(RUB).search(line):return "belly_rub"
	if _pattern(GIVE).search(line) or _pattern(RECEIVE).search(line) or _pattern(SHARE).search(line):return "hug"
	if _pattern(HUG).search(action) and (action!="for a hug" or action!=request):return "hug"
	if _pattern(WITH).search(action) or _pattern(WITH).search(request):return "lie_beside"
	if _pattern(SWITCH).search(action):return "switch_sides"
	return ""


## Only a witnessed affirmative performance may spend the current
## invitation. An executable tag cannot contradict a spoken decline.
static func declined(words:String)->bool:
	var line:=words.to_lower().strip_edges().replace("’","'")
	if line.is_empty() or "?" in line or "？" in line:return true
	line=_pattern(r"^no (?:problem|worries|trouble|objections?)\b").sub(line,"okay")
	# "I can't fly, but I can carry you": the answer is what follows the last "but".
	if " but " in line:line=line.get_slice(" but ",line.get_slice_count(" but ")-1)
	line=_pattern(r"\bno (?:time(?: flat| at all)?|problem|worries|trouble)\b").sub(line,"")
	line=_pattern(r"\bi'm no (?:pegasus|unicorn|alicorn|racer|expert)\b").sub(line,"")
	return _pattern(r"\b(?:no(?:pe)?|no thanks|not now|not (?:today|ready|comfortable|this time)|never|don't|can't|cannot|won't|wouldn't|shouldn't|rather (?:not|keep|wait|stay|just|go)|another time|maybe(?: later)?|let's not|please stop|i decline|i pass|pass on that|i'm (?:uncomfortable|busy|unsure)|i need (?:some )?space|leave me alone|not (?:yet|here|sure|really|interested|in the mood|up for)|some other time|do not|wait a (?:minute|moment|second)|only if|please wait)\b").search(line)!=null


static func _player_body(game:Node)->Node:
	var body:Node=game.get("player")
	if not is_instance_valid(body):return null
	if game.get("xr_active")==true:body=body.get_node_or_null("Body")
	if not is_instance_valid(body) or not body is CharacterBody3D:return null
	return body


static func _rest(game:Node)->Node:
	var body:=_player_body(game)
	if body==null:return null
	var pose:Node=body.get("_couch_rest")
	if not is_instance_valid(pose) or not is_instance_valid(pose.get("couch")) or not pose.couch.has_method("request_beside"):return null
	return pose


static func changing_places(game:Node,actor:Node3D,ticket:Dictionary)->bool:
	if ticket.get("touch")!="switch_sides":return false
	var rest:=_rest(game)
	return rest!=null and ticket.get("rest",-1)==rest.get_instance_id() and rest.couch.partner(rest.seat)==actor


static func finish(service:Node,id:String)->bool:
	var actor:Node3D=service.actor(id)
	if not is_instance_valid(actor):return false
	if DRESSING.finish(service,id):return true
	var input:Node=service.game.get("kisser")
	if is_instance_valid(input) and input.has_method("let_go_hug") and input.let_go_hug(actor):return true
	var cuddle:=actor.get_node_or_null("CuddleSession")
	if is_instance_valid(cuddle) and cuddle.has_method("finish_requested") and cuddle.finish_requested():return true
	var pose:=_rest(service.game)
	return pose!=null and pose.couch.leave_beside(actor)


static func offer(service:Node,ticket:Dictionary,request:String,menu:Dictionary)->String:
	if request.begins_with(DRESSING.VERB):return DRESSING.offer(service,ticket,request,menu)
	if not request in VERBS or request=="give_ride":return ""
	var actor:Node3D=ticket.actor.get_ref()
	if not is_instance_valid(actor):return ""
	var input:Node=service.game.get("kisser")
	if request in BED_ACTIONS:
		var pose:=_rest(service.game)
		if pose==null or not actor is CharacterBody3D or not pose.couch.request_beside(actor,pose.player,request,false):return ""
		ticket.rest=pose.get_instance_id()
	elif request=="hug":
		if not is_instance_valid(input) or not input.has_method("spoken_hug"):return ""
	else:
		var cuddle:=actor.get_node_or_null("CuddleSession")
		if not is_instance_valid(cuddle) or not cuddle.has_method("can_offer") or not cuddle.can_offer(service.game,request):return ""
	if request in ["sit_lap","rest_head"]:
		var body:Node=_player_body(service.game)
		if is_instance_valid(body) and is_instance_valid(body.get("seat")):
			ticket.contact_seat=body.seat.get_instance_id()
	ticket.touch=request
	menu[request]={}
	return ". Player asks for "+request+"(). Only if you agree, use it alone."


static func standalone(data:Dictionary)->bool:
	var rows:Variant=data.get("steps")
	return rows is Array and rows.size()==1 and rows[0] is Dictionary and rows[0].get("tool") in VERBS and not rows[0].has("fail") and not rows[0].has("as") and not data.has("save") and not data.has("on")


static func accept(service:Node,ticket:Dictionary,verb:String,args:Dictionary={})->String:
	if ticket.get("touch")!=verb or ticket.origin!="request" or ticket.get("spoken_turn",-1)!=service.turn() or ticket.get("spoken_group",false) or ticket.get("question",false) or ticket.get("retries",0)!=0:return "permission_revoked"
	var id:String=ticket.id
	var actor:Node3D=ticket.actor.get_ref()
	if not is_instance_valid(actor) or service.actor(id)!=actor or service.occupied(id) or service.offers.has(id):return "busy"
	if ticket.get("declined_contact",true):return "declined"
	if verb=="give_ride":return service.passengers.accept(service,ticket,args)
	if ticket.has("contact_seat"):
		var body:=_player_body(service.game)
		if not is_instance_valid(body) or not is_instance_valid(body.get("seat")) or body.seat.get_instance_id()!=ticket.contact_seat:return "permission_revoked"
	var ok:=false
	if verb in BED_ACTIONS:
		var pose:=_rest(service.game)
		if pose==null or ticket.get("rest",-1)!=pose.get_instance_id():return "permission_revoked"
		ok=pose.couch.request_beside(actor,pose.player,verb,true)
	elif verb==DRESSING.VERB:ok=DRESSING.accept(service,ticket)
	elif verb=="hug":
		var input:Node=service.game.get("kisser")
		if is_instance_valid(input) and input.has_method("spoken_hug"):ok=input.spoken_hug(actor)
	else:
		var cuddle:=actor.get_node_or_null("CuddleSession")
		if is_instance_valid(cuddle) and cuddle.has_method("requested_pose"):ok=cuddle.requested_pose(service.game,verb)
	service.trace(id,verb,"agreed" if ok else "declined")
	return "ok" if ok else "declined"
