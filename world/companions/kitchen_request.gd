extends RefCounted
## A household request narrows a one-off ticket. This code never turns
## the player's words into a program or a list of actions. The eventual
## program and its serving choices must still come from the speaker.
const PREPARE:=r"(?:cook|bake|fix|make|prepare|feed|serve|set out|get|provide|rustle up|whip up|handle|take care of|pack|organize|offer|help me (?:with|cook|make)|do (?:our |my |the )?(?:breakfast|dinner|lunch))"
const OBSERVE:=r"(?:check|count|inspect|look in|look at|see if)"
const REQUEST:=r"(?:can you|could you|would you|will you|would you be able to|will you be able to|(?:would you )?mind|please|i need you to|i want you to|i'd like you to)"
const NON_TASK:=r"\b(?:imagine|story|fiction|quote[sd]?|tell me about|reading|said|says?|heard|read|told|dream(?:ed)?|pretend|if i asked|how (?:would|does|long)|you asked|asked (?:you|her)|no need to|don't bother|skip|not tomorrow|are you going to)\b|[\x22“”\x60]"
const QUIET:=r"\b(?:quiet(?:ly)?|silent(?:ly)?|no noise|let .{1,32} sleep|without (?:wak(?:ing|ening)|disturbing)|(?:never|don't|do not|not to) (?:wake|awaken|disturb))\b"
const YES:=r"\b(?:i will|i'll|i shall|i can|i promise|i'd be happy to|sure|yes|yep|yup|of course|absolutely|certainly|consider it done|leave it to me|you got it|you've got it|count on me|you bet(?:cha)?|happy to|no problem|gladly|sounds good|can do|alright|all right|ok(?:ay)?)\b"
const HEDGE:=r"\b(?:if i (?:can|could|remember)|won't|will not|cannot|can't|not sure|already (?:cooked|did|made|prepared|finished)|haven't agreed|i'd rather|i refuse|not able|no promises|might|i'll (?:see|think about)|not going to|i (?:will|can) not)\b"
const QUIET_ASSURANCE:=r"\b(?:i )?(?:won't|will not) (?:wake (?:up )?(?:anyone|anypony|anybody|them|you|the guests)|disturb (?:anyone|anypony|anybody|them|you|the guests)|make (?:any |a )?noise)\b"
const FIELDS:=["store_only","read_only","require_quiet"]


static func _has(line:String,pattern:String)->bool:
	return RegEx.create_from_string(pattern).search(line)!=null


static func _asked(line:String,action:String)->bool:
	if _has(line,r"\b"+REQUEST+r"\s+(?:please\s+)?(?:just\s+|quietly\s+|only\s+)?"+action+r"\b"):return true
	# Direct requests can follow a name, a time or another instruction.
	return _has(line,r"(?:^|[,.!?]\s*|\b(?:and|then)\s+)(?:please\s+)?(?:just\s+|quietly\s+|only\s+)?"+action+r"\b")


static func _preparation(line:String)->bool:
	if _asked(line,PREPARE):return true
	return _has(line,r"\b(?:would you mind|do you mind|mind) (?:making|preparing|baking|cooking|getting|fixing)\b")


static func requested(line:String)->bool:
	return not _has(line,NON_TASK) and (_preparation(line) or _asked(line,OBSERVE))


static func conditions(line:String,keep:bool)->Dictionary:
	var flags:={}
	if keep:flags.store_only=true
	if not _preparation(line):flags.read_only=true
	if _has(line,QUIET):flags.require_quiet=true
	return flags


static func assent(line:String)->bool:
	if not _has(line,YES):return false
	var speech:=RegEx.create_from_string(QUIET_ASSURANCE).sub(line,"",true)
	return not _has(speech,HEDGE)


static func refusal_text(line:String)->String:
	# Remove a narrow assurance only for an otherwise affirmative reply.
	# A refusal in any other clause still overrides the agreement.
	if _has(line,YES):return RegEx.create_from_string(QUIET_ASSURANCE).sub(line,"",true)
	return line
