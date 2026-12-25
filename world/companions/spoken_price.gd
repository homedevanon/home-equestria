extends RefCounted
## Read one unambiguous number of bits. Do not evaluate a fragment
## of a larger number, an alternative, a signed amount or a decimal.
const TRIP:=preload("res://world/companions/outing_request.gd")
const SMALL:=["zero","one","two","three","four","five","six","seven","eight","nine","ten","eleven","twelve","thirteen","fourteen","fifteen","sixteen","seventeen","eighteen","nineteen"]
const TENS:=["","","twenty","thirty","forty","fifty","sixty","seventy","eighty","ninety"]
const PRICE:=r"\b([1-9][0-9]{0,3}) bits?\b"


static func _number(literal:String)->int:
	if literal.is_valid_int():return int(literal)
	var words:=literal.replace("-"," ").split(" ")
	var n:=SMALL.find(words[0])
	if n!=-1:return n if words.size()==1 else -1
	var ten:=TENS.find(words[0])
	if ten<2:return -1
	if words.size()==1:return 10*ten
	var unit:=SMALL.find(words[1])
	return 10*ten+unit if unit>0 and unit<10 and words.size()==2 else -1


## The caller must still recognize an actual question, request or assent.
static func normalize(line:String)->String:
	if line.length()>1200 or TRIP._rx(r"\bbits?\b").search_all(line).size()!=1:return ""
	var atoms:="(?:"+"|".join(SMALL+TENS.slice(2))+"|hundred|thousand|million|[0-9]+)"
	var m:=TRIP._rx(r"\b("+atoms+r"(?:[- ]"+atoms+r")*) bits?\b").search(line)
	if m==null:return ""
	var prefix:=line.left(m.get_start()).strip_edges()
	if TRIP._has(prefix,r"(?:[0-9.,] *[0-9.,]+|[+.$/−-]|\b(?:minus|negative|plus|point|half|hundred and|thousand and))$"):return ""
	var literal:=m.get_string(1)
	var n:=_number(literal)
	if n<1 or n>9999 or literal.begins_with("0"):return ""
	return line.left(m.get_start())+str(n)+" bits"+line.substr(m.get_end())


static func asks(speech:String,total:int)->bool:
	var text:=TRIP._rx(r"\[[^\]]*\]").sub(speech,"",true).to_lower().replace("’","'").replace("？","?").strip_edges()
	var line:=normalize(text)
	if not line.ends_with("?") or TRIP.declined(line.left(-1)):return false
	# Earlier small talk cannot answer a price question. Only the final
	# question can concern the price, and a separate answer must name
	# the total when the speaker asked more than one thing.
	var earlier:=line.left(-1).rfind("?")
	if earlier>=0:
		var prefix:=line.left(earlier+1)
		if TRIP._has(prefix,r"\b(?:pay|pays|paying|money|price|buy|borrow|lend|owe|charge|wallet|share|split|spend|purse|bits?)\b"):return false
	if TRIP._has(line,r"\b(?:your (?:purse|money|bits|wallet|tab|pocket|treat)|you (?:pay|owe|give|lend|can pay)|pay (?:me|back)|repay|reimburse|spot me|lend me|instead|no way|i refuse|won't|can't|never (?:pay|spend|buy|agree|give|go|doing|going)|not going|plus|extra|more than|over [0-9]|another|apiece|per|split|refund|tip|if you)\b"):return false
	var price:=TRIP._rx(PRICE).search(line)
	if price==null or int(price.get_string(1))!=total:return false
	# A single question can follow a separate cost statement. Demand an
	# actual confirmation question in that case, never an unrelated favour.
	var question:=line.substr(maxi(earlier,maxi(line.rfind("!"),line.rfind(".")))+1).strip_edges()
	var priced_clause:=line.left(price.get_start())
	priced_clause=line.substr(maxi(earlier,maxi(priced_clause.rfind("!"),priced_clause.rfind(".")))+1)
	if TRIP._has(priced_clause,r"\b(?:or|[0-9]+ bits? (?:each|apiece|a |per)|each (?:one |burger )?(?:will |would )?(?:costs?|is|at)|for each)\b"):return false
	if not TRIP._has(priced_clause,r"\b(?:spend(?:ing)?|my (?:purse|bits|treat|wallet|pocket|tab|money)|i pay|i'll pay|my own|total|for both|from me|on me|cost me|run me)\b"):return false
	if TRIP._has(question,PRICE):return true
	return TRIP._has(question,r"^(?:(?:(?:are )?you |(?:is )?(?:that|this|it) |(?:does )?(?:that|this) sound |sounds? )?(?:good|cool|okay|ok|all right|alright|fine)(?: with (?:that|you|it|this))?|(?:does )?(?:that |this )?works?(?: for you)?|deal|shall i(?: go ahead)?|go ahead)\?$")
