extends RefCounted
## A reversible, playful reading of the original. Work a line at a time
## so the printed credit, paragraph anchors and saved edition stay intact.
const WORDS := {
	"hello":"hail", "hi":"hail", "hey":"hark", "goodbye":"farewell", "bye":"farewell",
	"please":"prithee", "yes":"aye", "yeah":"aye", "nope":"nay", "indeed":"verily",
	"really":"truly", "before":"ere", "often":"oft", "soon":"anon", "perhaps":"perchance",
	"maybe":"mayhap", "tonight":"this night", "today":"this day",
	"later":"hereafter", "tomorrow":"on the morrow", "always":"ever", "nothing":"naught",
	"anything":"aught", "sometimes":"at times", "among":"amongst", "until":"till",
	"it's":"’tis", "that's":"that is", "there's":"there is", "isn't":"is not", "wasn't":"was not",
	"i'm":"I am", "i'll":"I shall", "i've":"I have", "we're":"we are", "he's":"he is",
	"she's":"she is", "don't":"do not", "can't":"cannot", "won't":"will not",
	"didn't":"did not", "doesn't":"doth not", "does":"doth", "has":"hath",
	"you're":"thou art", "you've":"thou hast", "you'll":"thou wilt", "you'd":"thou wouldst",
	"yourself":"thyself", "yours":"thine", "friends":"companions",
	"amazing":"wondrous", "beautiful":"beauteous", "very":"exceedingly", "quickly":"with haste",
	"immediately":"forthwith", "hurry":"make haste", "money":"coin",
	"let's":"let us", "okay":"very well", "ok":"very well", "happened":"befell",
	"wow":"marry", "oh":"O", "seems":"seemeth", "says":"saith", "knows":"knoweth",
	"comes":"cometh", "takes":"taketh", "goes":"goeth", "gives":"giveth", "wants":"desires",
}
const SECOND := {
	"are":"art","were":"wert","have":"hast","had":"hadst","do":"dost","did":"didst",
	"will":"wilt","would":"wouldst","shall":"shalt","should":"shouldst","can":"canst",
	"could":"couldst","may":"mayst","might":"mightst","must":"must","don't":"dost not",
	"didn't":"didst not","can't":"canst not","won't":"wilt not","know":"knowest",
	"want":"desirest","need":"needest","see":"seest","look":"lookest","hear":"hearest",
	"say":"sayest","love":"lovest","like":"likest","go":"goest","come":"comest",
	"think":"thinkest","feel":"feelest","take":"takest","ask":"askest","find":"findest",
	"get":"gettest","make":"makest","give":"givest","mean":"meanest","speak":"speakest",
	"walk":"walkest","stand":"standest","turn":"turnest","cast":"castest","pull":"pullest",
	"watch":"watchest","hold":"holdest","live":"livest","wish":"wishest","read":"readest",
	"remember":"rememberest","understand":"understandest","believe":"believest",
}
const INVERT := {"are":"art","were":"wert","have":"hast","had":"hadst","do":"dost",
	"did":"didst","can":"canst","will":"wilt","would":"wouldst","could":"couldst",
	"shall":"shalt","should":"shouldst","may":"mayst","might":"mightst"}
const OBJECT := ["to","for","by","of","with","from","at","about","without","on","behind","beside","around","after","before","over","against","between","thank","tell","help","show","love","miss","warn","saw","see","hear","ask","give","let","bring","find","told","like","need","want","meet","bless","upon"]
static var _word: RegEx

static func render(line: String) -> String:
	if _word==null: _word = RegEx.create_from_string("[A-Za-z]+(?:['’][A-Za-z]+)*")
	var words := _word.search_all(line)
	var pieces := PackedStringArray()
	var cursor := 0
	for i in words.size():
		var token := words[i]
		var gap := line.substr(cursor,token.get_start()-cursor)
		pieces.append(gap)
		var raw := token.get_string()
		var key := raw.to_lower().replace("’","'")
		var prev := words[i-1].get_string().to_lower() if i>0 and gap.strip_edges().is_empty() else ""
		var next := ""
		if i+1<words.size() and line.substr(token.get_end(),words[i+1].get_start()-token.get_end()).strip_edges().is_empty():
			next = words[i+1].get_string().to_lower().replace("’","'")
		var changed: String = WORDS.get(key,raw)
		if key=="your": changed = "thine" if not next.is_empty() and next[0] in "aeiou" else "thy"
		elif key=="you":
			if next in ["all","both","two"]: changed = "ye"
			elif prev in OBJECT and not SECOND.has(next): changed = "thee"
			elif SECOND.has(next) or INVERT.has(prev): changed = "thou"
			elif next.is_empty(): changed = "thee"
		elif prev=="you" and SECOND.has(key):
			# In a question the auxiliary already carries the ending.
			if i<2 or not INVERT.has(words[i-2].get_string().to_lower()): changed = SECOND[key]
		elif next=="you" and INVERT.has(key): changed = INVERT[key]
		elif key=="my" and not next.is_empty() and next[0] in "aeiou": changed = "mine"
		elif key=="look" and next.is_empty(): changed = "behold"
		if raw!=changed:
			if raw.length()>1 and raw==raw.to_upper(): changed = changed.to_upper()
			elif raw[0]==raw[0].to_upper(): changed = changed.left(1).to_upper()+changed.substr(1)
		pieces.append(changed)
		cursor = token.get_end()
	pieces.append(line.substr(cursor))
	return "".join(pieces)
