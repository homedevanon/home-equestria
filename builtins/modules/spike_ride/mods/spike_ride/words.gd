extends RefCounted
## Spike Rides Along: what the words mean. Everything is matched on lower-case text.

const RIDE := "\\b(ride|riding|rides|piggyback|piggy-back|piggy back|(hop|climb|jump)( back)? (on|up|onto)|get( back)? (on|onto)|get up on|sit on|carry me|give me a lift|give me a ride)\\b"
const BACK := "\\b(back|piggyback|piggy-back|piggy back)\\b"
const INVITE := "\\b(hop|climb|jump)\\s+(back\\s+)?(on|up|aboard|onto)\\b|\\b(get|come)\\s+(back\\s+)?(on|aboard|onto|on up|up here)\\b|\\bup you (go|get)\\b|\\b(ride|sit) on my back\\b"
const YES := "\\b(sure|okay|ok|alright|all right|of course|yes|yeah|yep|yay|go ahead|why not|absolutely|certainly|gladly|happy to|love to|you bet|hop on|climb on|climb up|up you go|here i come|here i go|woo-?hoo|let'?s go|deal)\\b"
const NO := "\\b(no|nope|not now|not right now|maybe later|another time|i can'?t|rather not|not today|too tired|not a good time)\\b"
const NOT_NO := "\\b(no problem|no trouble|no worries|no wonder)\\b"
const SEND_OFF := "\\b(leave us|give us (some |a |a little |a bit of )?(space|privacy|time|room|moment|minute|peace)|(run|head|go|scurry|trot|wander) (along|home|off|away)|go (away|home|play|have fun|find something)|scram|beat it|off you go|shoo|alone time|time alone|on our own|just the two of us|you can go|you may go|(could|can|would) you (please )?(go|leave)|please (go|leave)|leave (me|her|twilight) (and|with)|give (me|her|twilight) and)\\b"
const US := "\\b(leave us|give us|two of us|alone|on our own|privacy)\\b"
const DOWN := "\\b(hop|hopping|hopped|jump|jumping|climb|climbing|get|getting|slide|sliding|step|stepping)\\s+(down|off)\\b|\\bdismount"


static func _has(pattern: String, text: String) -> bool:
	return RegEx.create_from_string(pattern).search(text) != null


static func _spike(t: String) -> bool: return t.contains("spike")
static func _twilight(t: String) -> bool: return t.contains("twilight") or t.contains("twi ")


## Anon asks for the ride: a riding word and either a back, or both of them named.
static func anon_asks(text: String) -> bool:
	var t := text.to_lower()
	return _has(RIDE, t) and (_has(BACK, t) or (_spike(t) and _twilight(t)))


## Spike asks Twilight for a ride.
static func spike_asks(text: String) -> bool:
	var t := text.to_lower()
	return _has(RIDE, t) and (_has(BACK, t) or t.contains("ride on you") or t.contains("carry me") or t.contains("a lift") or t.contains("a ride"))


## Twilight offers it herself ("Hop on, Spike!", "Climb up on my back").
static func twilight_invites(text: String) -> bool:
	var t := text.to_lower()
	return _has(INVITE, t) and (_spike(t) or t.contains("my back"))


static func agrees(text: String) -> bool:
	return _has(YES, text.to_lower())


static func refuses(text: String) -> bool:
	var t := RegEx.create_from_string(NOT_NO).sub(text.to_lower(), "", true)
	return _has(NO, t)


static func says_down(text: String) -> bool:
	return _has(DOWN, text.to_lower())


## Anon or Twilight saying he should get down (Spike's own "I'll hop down" needs no name).
static func tells_down(text: String) -> bool:
	var t := text.to_lower()
	return says_down(t) and (_spike(t) or _twilight(t) or t.contains("back"))


## Anon (or Twilight) sends Spike off to leave them to themselves: a sending-off phrase and Spike named, or a phrase
## that can only mean "us two" ("give us some time", "just the two of us").
static func sends_off(text: String) -> bool:
	var t := text.to_lower()
	return _has(SEND_OFF, t) and (_spike(t) or _has(US, t))
