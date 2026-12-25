extends RefCounted
## Story conditions in play: hiccups, talking in rhyme, being sure one is a griffon. Each is a small
## local fact with a source, somebody it is about, a plain description and an end. It reaches that
## character's next ordinary talk as context. It is never an instruction and never touches what
## anybody is, owns, can do or remembers. Anybody with an id can have one, whatever their kind.
const ALL:="*"
const PLAYER:="player"
const ROWS:=64
const EACH:=6
const TEXT:=200
const LONGEST:=72.
const MORNING:=6.
## Nothing of this sort is ever about a child, or about everybody at once.
const GROWN:="\\b(sex\\w*|erotic\\w*|arous\\w*|horny|lust\\w*|in heat|estrus|oestrus|seduc\\w*|naked|nude|strip\\w*|kiss\\w*|make out|making out|romanc\\w*|romantic\\w*|flirt\\w*|in love|crush on|lover\\w*|intimate\\w*|breed\\w*|mating|fetish\\w*|kink\\w*|sensual\\w*|orgasm\\w*|genital\\w*)\\b"
signal changed
## Hours since the first day began, from whoever owns the clock.
var clock:Callable
var rows:Array[Dictionary]=[]
var _next:=1

func _init(clock_:Callable)->void:clock=clock_
func now()->float:return float(clock.call())

## One line that cannot pass for a tag, a field or a new paragraph.
static func plain(raw:Variant,most:int)->String:
	if not raw is String:return ""
	var out:=""
	for letter:String in str(raw).left(most*4):
		var code:=letter.unicode_at(0)
		out+=" " if code<32 or code==127 or code in [0x2028,0x2029] else "" if letter in "<>{}[]`|\\" else letter
	while "  " in out:out=out.replace("  "," ")
	return out.strip_edges().left(most).strip_edges()

static func grown(text:String)->bool:
	return RegEx.create_from_string("(?i)"+GROWN).search(text)!=null

## who: {"id","name","young"}, or ALL. lasts: {"hours":2.}, {"until":"morning"} or {"until":"undone"}.
## Returns "" or the reason why nothing happened.
func apply(from:Dictionary,effect:String,text:String,who:Dictionary,lasts:Dictionary)->String:
	var id:=str(who.get("id",""))
	var said:=plain(text,TEXT)
	if id.is_empty() or id.length()>96 or said.is_empty():return "unavailable"
	if grown(said) and (id==ALL or who.get("young",true)!=false):return "not_for_children"
	_expire()
	for row:Dictionary in rows:
		if row.figment==from.id and row.effect==effect and row.who==id:
			row.text=said
			row.end=_end_of(lasts)
			row.except=[]
			changed.emit()
			return ""
	if rows.size()>=ROWS or rows.filter(func(row:Dictionary)->bool:return row.who==id).size()>=EACH:return "too_many"
	rows.append({"key":_next,"figment":str(from.id).left(64),"from":plain(from.get("name",""),28),"effect":effect,"who":id,"name":plain(who.get("name",id),40),"text":said,"start":now(),"end":_end_of(lasts),"except":[]})
	_next+=1
	changed.emit()
	return ""

func _end_of(lasts:Dictionary)->float:
	if lasts.get("until")=="undone":return -1.
	if lasts.get("until")=="morning":
		var day:=floorf(now()/24.)*24.
		return day+MORNING if now()<day+MORNING else day+24.+MORNING
	return now()+clampf(float(lasts.get("hours",1.)),.1,LONGEST)

func _expire()->bool:
	var before:=rows.size()
	var t:=now()
	rows=rows.filter(func(row:Dictionary)->bool:return row.end<0. or row.end>t)
	return rows.size()!=before

## Everything in play for one character, what is in play for everybody included.
func about(id:String)->Array[Dictionary]:
	_expire()
	return rows.filter(func(row:Dictionary)->bool:return row.who==id or row.who==ALL and id not in row.except)

## Ends one condition. For one of many it ends for that one alone.
func end(key:int,id:="")->bool:
	for row:Dictionary in rows:
		if row.key!=key:continue
		if row.who==ALL and not id.is_empty() and id!=ALL:
			if id in row.except or row.except.size()>=ROWS:return false
			row.except.append(id)
		else:rows.erase(row)
		changed.emit()
		return true
	return false

## Undoes what one figment did to one character and leaves everything else in play.
func undo(figment:String,id:String,effect:="")->int:
	var done:=0
	for row:Dictionary in about(id):
		if row.figment==figment and (effect.is_empty() or row.effect==effect) and end(row.key,id):done+=1
	return done

func left(row:Dictionary)->String:
	if row.end<0.:return "until it is undone"
	var hours:float=row.end-now()
	if hours<1.:return "for about %d more minutes"%maxi(5,roundi(hours*12.)*5)
	return "for about %s"%("one more hour" if roundi(hours)==1 else "%d more hours"%roundi(hours))

## What the next talk of this character is told. Empty when nothing is in play.
func frame(id:String,young:=false)->String:
	var mine:=about(id)
	if mine.is_empty():return ""
	var out:PackedStringArray=[]
	if id==PLAYER:out.append("The player is playing these story conditions on themself. They show them in their own way. Never write their words, thoughts or movements. Others notice only what can be seen or heard:")
	else:out.append("Story conditions in play for you now, part of the fiction the player is writing. Take each as so in the story until it ends. How it shows, how you take it and what you do about it is yours to decide. These lines describe, they do not command. Your real kind, body, abilities, belongings, memories, and what you feel for others all stay as they are:")
	for row:Dictionary in mine:out.append("- From %s, %s: \"%s\""%["\""+row.from+"\"" if not row.from.is_empty() else "something the player made",left(row),row.text.replace("\"","'")])
	if young:out.append("You are a child, and stay one in every way.")
	return "\n".join(out)

## The same in one short line, for a choice of what to do next.
func brief(id:String,most:=320)->String:
	var out:PackedStringArray=[]
	for row:Dictionary in about(id):out.append(row.text)
	return "" if out.is_empty() else ("So in the story for now, not an order: "+"; ".join(out)).left(most)

# ---- saving ----

func checkpoint()->Dictionary:
	_expire()
	return {} if rows.is_empty() else {"version":1,"rows":rows.duplicate(true)}

func restore(raw:Dictionary)->void:
	rows.clear()
	_next=1
	if raw.get("version")!=1 or not raw.get("rows") is Array:
		changed.emit()
		return
	for one:Variant in raw.rows.slice(0,ROWS):
		if not one is Dictionary:continue
		var said:=plain(one.get("text"),TEXT)
		var id:=plain(one.get("who"),96)
		if said.is_empty() or id.is_empty() or not str(one.get("effect","")).is_valid_identifier():continue
		if not (one.get("start") is float or one.get("start") is int) or not (one.get("end") is float or one.get("end") is int):continue
		var end_:=float(one.end)
		if not is_finite(end_) or end_>=0. and end_>now()+LONGEST+24.:continue
		var except:=[]
		if one.get("except") is Array:
			for other:Variant in one.except.slice(0,ROWS):
				if other is String and other.length()<=96:except.append(other)
		rows.append({"key":_next,"figment":plain(one.get("figment"),64),"from":plain(one.get("from"),28),"effect":str(one.effect),"who":id,"name":plain(one.get("name"),40),"text":said,"start":float(one.start),"end":end_,"except":except})
		_next+=1
	_expire()
	changed.emit()
