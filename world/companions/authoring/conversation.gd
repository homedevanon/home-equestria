extends RefCounted
## Keep a single reply owner. Analyse the leading request and who is
## doing it, before subject words such as "work", "game", "book" or "buy"
## can advertise an unrelated ability. This selects a format only.
const OUTING:=preload("res://world/companions/outing_request.gd")

# The speaker wants to acquire or sell an item now. A purchase delegated
# to the NPC at a stall, even with a price in bits, goes through HoofScript.
const CUSTOMER:=r"^(?:(?:(?:can|could|may|might|shall) (?:i|we)|i(?:'d| would) (?:like|love) to|i want to|let me) (?:please )?(?:buy|sell|purchase|order|trade|shop|rent)\b|(?:buy|purchase|take) (?:my|our)\b|(?:sell|trade|rent) (?:me|us|you)\b|(?:buy|purchase) (?:it|this|that) from (?:you|me)\b|(?:what|how much) (?:will|would|can) you (?:pay|give|offer) (?:me |us )?for\b)"
const HANDOUT:=r"^(?:(?:give|lend|pay|spare|gift|hand|send) (?:me|us)|(?:(?:may|can|could|might) (?:i|we)|i(?:'d| would) like to) (?:please )?(?:have|get|borrow|take))\b"
const GIFT:=r"\b(?:present|gift|money|coins?|bits?|cash|change|wages|pocket money|(?:one|some|any) of your|your)\b"
const RETURNING:=r"\b(?:back|borrowed|owe|lent|checked out|return|give back|pass back|copy|what you (?:cooked|made))\b"
const JOB:=r"\b(?:hire|job|hiring|employment|employ me|my wages|work for (?:me|you|us)|work (?:available|to do)|find work|errand (?:for|you)|(?:do|owe) (?:me|us|you) a favou?r|(?:(?:cancel|stop|abandon|call off) (?:the |that |this |our |my |your )?(?:errand|task|job|favou?r)))\b"
const HOME:=r"\b(?:teleport|move (?:in|house)|rent|(?:grant|give|find|offer|sell|get) (?:me |us |you )?(?:(?:a|an|the|empty|free|vacant|some|house) )*(?:house|home|housing|permit|place to (?:live|stay))|house permit)\b"
const DATE:=r"\b(?:marry|marriage|marefriend|girl\s?friend|boy\s?friend|coltfriend|special somepony|engaged|dating|on a date|kiss|smooch|romance|cuddle|give (?:me|us) (?:a little |some )?space)\b"
const DIARY:=r"\b(?:meet (?:up|at|tomorrow|me)|appointment|(?:reschedule|cancel|call off|postpone|move) (?:that |the |our |my |this )?meeting|invitation to|invite (?:me|us) to (?:the |a |an )?(?:[a-z]+ )?(?:gala|festival|party|wedding|dance|ball|concert))\b"
const MAIL:=r"\b(?:send (?:a |me a )?letter|write (?:me |to me|a letter)|letter to|mail (?:me|a))\b"
const GAME:=r"\b(?:play|round of|join|game of|challenge|match|start|invite)\b.*\b(?:chess|draughts|checkers|poker|board ?games?|cards?)\b"
const TALK:=r"^(?:tell (?:me|us) (?:about|a story|a joke|your|how you feel)|(?:do you |can you |could you |would you )?remember (?:when|that|how we)|explain (?:to (?:me|us) )?(?:how|why|the story|what happened)|talk|chat|have a chat|say (?:hi|hello|goodbye)|(?:how|what) (?:are you feeling|was your|do you think))\b"
const POLITE:=r"^(?:(?:hey|well|say|please|just|kindly|now|let's|(?:could|can|would|will|shall) (?:you|we)|do you (?:want to|mind)|like to|i(?:'d| would) like you to|i need you to)[, ]+)+"

static func owns(line:String,id:String)->bool:
	var direct:=OUTING._label(line,id)
	if direct.is_empty():direct=line
	var request:=OUTING._rx(POLITE).sub(direct,"")
	# A topic in someone's explanation, a second actor's business or
	# the name of a destination is not the action requested of this pony.
	if OUTING._has(request,TALK):return true
	if OUTING._has(request,CUSTOMER):return true
	if OUTING._has(request,HANDOUT) and not OUTING._has(request,RETURNING) and not OUTING._has(request,r"\b(?:ride|hug|hoof|hand|tour|help)\b"):
		if OUTING._has(request,GIFT) or request.begins_with("pay "):return true
	if OUTING._has(request,r"^(?:follow|fly|walk|go(?! on a date)|lead|come with|inspect|check|find out|look at|watch|wait|stand|sit|hold|bring|deliver|fetch|put|approach|compare|use|take me to|move to|show me the way)\b"):return false
	for topic:String in [GAME,DATE,DIARY,JOB,HOME,MAIL]:
		if OUTING._has(request,topic):return true
	return OUTING._has(request,r"\b(?:pay me|pay you|sell me|sell you|magic show)\b")
