extends RefCounted
## A player response is only meaningful for the question they just heard.
## No line of model output gets to speak for the player. Reuse the game's
## existing whole-answer grammar only inside a live, addressed question.
const ANSWER := preload("res://world/relationships/relationship_intent.gd")
const JOURNAL := preload("res://world/ai/memory/story_store.gd")
const NAMES := preload("res://world/names/names.gd")
const VIEW := preload("res://world/companions/observations.gd")
const TOPICS := {"company":"spend time together","reading":"read together","seat":"sit together",
	"meal":"share a meal","cooking":"cook together","journey":"travel together by train",
	"wheel":"make pottery together","music":"play music","drink":"share a drink",
	"wash":"help wash your coat","bath":"share the bath","loan":"lend you the vase"}
var service: Node
var _last_id := ""
var _last_key := -1
var _addressed := false


## The words the player heard must be asking about the same activity.
## Check both the proposed reply and the final TTS line. Never use a
## mention in a quote, refusal or a question on a different subject.
const QUESTIONS:={
	"company":r"come (?:along|with)|walk|join (?:you|me|us)|tag along|company|hang out|spend (?:some )?time",
	"seat":r"sit|seat|bench", "wash":r"wash(?:ing)?|shampoo|scrub(?:bing)?|brush(?:ing)? (?:my|the) (?:mane|coat)",
	"bath":r"bath(?:e|ing)?|soak|tub", "wheel":r"pottery|potter's wheel|clay|vase",
	"meal":r"eat|meal|snack|breakfast|lunch|dinner|supper|pancakes|food",
	"drink":r"cider|toast|raise (?:a|our|your) (?:mugs?|glasses?)",
	"music":r"music|play (?:a |the |some )?(?:song|tune|music|harp|piano)|sing",
	"journey":r"express|train|railway", "cooking":r"cook(?:ing)?|pan|stove|kitchen"
}


static func asks(scope:String,line:String)->bool:
	if not QUESTIONS.has(scope):return false
	var text:=ANSWER.normalize(line)
	if text=="" or ANSWER.matches(text,r"\b(?:never|not|don't|won't|can't|wouldn't|couldn't|instead|rather|or|no)\b"):return false
	if not ANSWER.matches(text,r"\b(?:(?:could|can|may|would|should|shall|will|do|want|care) (?:we|i|you|to)|how about|fancy (?:a|some|joining))\b"):return false
	return ANSWER.matches(text,r"\b(?:"+QUESTIONS[scope]+r")\b")


func _init(owner: Node) -> void:
	service=owner


func _valid(id: String, key: int) -> bool:
	var offer: Dictionary=service.offers.get(id,{})
	if offer.get("key")!=key or offer.from_player or offer.expires<=service.now: return false
	var actor: Node3D=service.actor(id)
	return actor!=null and actor==offer.actor.get_ref() and not service.interrupted(id,actor) and VIEW.near(actor,service.player(),6.)


func heard(id: String, key: int, group := false) -> void:
	if not _valid(id,key): return
	if service.offers[id].has("voice"):
		var director:Node=service.director
		var last:Variant=director.get("_partner") if is_instance_valid(director) else null
		if not last is Dictionary or last.get("turn")!=service.turn() or last.get("id")!=id or last.get("question")!=true:return
	_last_id=id
	_last_key=key
	_addressed=group
	var row: Dictionary=service.offers[id]
	row.heard=service.turn()
	row.expires=minf(service.now+60.,row.get("wait_deadline",INF))


func present(id: String, offer: Dictionary) -> bool:
	var director: Node=service.director
	var run: Variant=service.runs.get(id)
	if run!=null and run.spoken_turn==service.turn() and service.now-run.spoken_at<5.:
		if not run.asked_aloud:return false
		# Explicit proposals, and inline tools such as travel() or
		# share_book() that asked aloud, already have a witnessed line.
		# A later step in a long routine needs its own new invitation.
		heard(id,offer.key,run.spoken_group)
		return offer.has("heard")
	if offer.scope=="tea": return false
	if service.controls.shortcuts or service._manual_clock: return true
	if not is_instance_valid(director) or service.brain.mode!="full" or service.brain.classic: return false
	if not director.has_method("queue_generated_intent") or not _valid(id,offer.key): return false
	# A previously learned routine has no recorded voice line or consent.
	# Spend at most the town's invitation allowance on a new spoken question.
	var purpose := "Ask the player in one short question whether they would like to "+str(TOPICS[offer.scope])+". Wait for their answer. No actions."
	var tag: String="company_offer_%s_%d" % [id,offer.key]
	offer.voice=tag
	return director.queue_generated_intent(id,purpose,tag,_valid.bind(id,offer.key),heard.bind(id,offer.key),true)


func respond(id: String, words: String, group: bool) -> String:
	var current:Dictionary=service.offers.get(id,{})
	if current.get("scope")=="purchase":
		if _last_key==current.key:_last_key=-1
		return preload("res://world/companions/checkout_consent.gd").reply(service,id,current,words,group)
	if id!=_last_id or words.is_empty() or not _valid(id,_last_key): return ""
	var offer: Dictionary=service.offers[id]
	var label := NAMES.display_name(id,id.replace("_"," ").capitalize())
	var reply := words.strip_edges()
	# A group "yes" and an answer to a later question grant nothing.
	if not offer.has("heard") or service.turn()!=int(offer.heard)+1: return ""
	if (_addressed or group) and not reply.to_lower().begins_with(label.to_lower()+", "): return ""
	if "?" in reply or "？" in reply or reply.length()>128: return ""
	var text:=ANSWER.normalize(reply,label)
	# A postponement clears this one invitation. It cannot authorize
	# anything, and there is no reminder scheduled for the player.
	if JOURNAL.asks_for_later(reply) or (not text.is_empty() and JOURNAL.asks_for_later(text)):
		if not service.defer_offer(id,_last_key):return ""
		_last_key=-1
		return "postponed"
	var result:=ANSWER.short_reply(text)
	if result.is_empty() and offer.scope in ["company","journey"] and ANSWER.matches(text,"^((yes|sure|okay|ok|yeah),? )?let's go( together)?$"):
		result={"type":"answer","accept":true}
	if result.get("type")!="answer": return ""
	var yes: bool = result.accept
	if not service.answer(id,_last_key,yes,true): return ""
	_last_key=-1
	return "accepted" if yes else "declined"


## A slow reply and active typing do not spend the player's answer time.
## Still bound the extension. No changes to the world clock or other ponies.
func pause(id: String, delta: float) -> void:
	var row: Dictionary=service.offers[id]
	if row.from_player or float(row.get("held",0.))>=180.: return
	var director: Node=service.director
	if not is_instance_valid(director): return
	var settings: Node = service.get_node_or_null("/root/Settings")
	var guard: Variant = settings.get("typing_guard") if settings!=null else null
	var speaking: bool=director.get("_current")==id and director.get("state") in ["thinking","rendering","speaking"]
	if not speaking and not (guard!=null and guard.active()): return
	row.held=float(row.get("held",0.))+delta
	row.expires+=delta
	if row.has("wait_deadline"):row.wait_deadline+=delta
	var run: Variant=service.runs.get(id)
	if run!=null and run.invitation==row.key and not run.op.is_empty(): run.op.deadline+=delta
