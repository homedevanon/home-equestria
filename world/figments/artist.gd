extends Node
## Asks the AI the game already talks to (world/ai/llm_client.gd) for a drawing. It asks once for each
## wish the player sends. After an answer that is no good the wish can go out again, with that answer
## and what was wrong with it: when the player says so, or by itself when Settings, World, "When a
## HoofScript fails" is on "Retry automatically" (at most MOST tries, and not after the same mistake).
const CLIENT:=preload("res://world/ai/llm_client.gd")
const DRAWING:=preload("res://world/figments/drawing.gd")
const ROOM:=6000
## What the AI may write a figment to do. The program it writes is HoofScript, checked by the game.
const DOES:='''"does":{"about":"one short sentence for the player","on":"wave","back":2,"looks":"the bristles stand on end and glow","effects":{"hiccups":{"text":"has loud hiccups that break up every sentence","hours":2}},"code":"affect(struck(),with=hiccups)"}
"on" is what sets it off: "wave" for a wave of the hand, "use" for drinking, pressing or blowing it, "touch" for somebody stepping on it or bumping into it, like a trap.
"back" is how many seconds it shows its other drawing, the one of it going off, before it looks as before. 0 means it stays that way until it is set off again.
"looks" says in a few words what that other drawing should show, so the player can be asked to draw it: a bear trap has "its jaws snapped shut".
"effects" are up to four story conditions, each with a one-word name. "text" says plainly what is so about the character while it lasts: how they talk, what they believe, how they feel, a rule they play by. Anything can be imagined. It never says what somebody has to do and gives no real wings, magic or belongings. Children never get anything romantic or sexual. Instead of "hours" (0.1 to 72) an effect can have "until":"morning" or "until":"undone".
"code" is a small program, its lines parted by semicolons, from these alone:
struck() is who it was pointed at or who stepped on it, wielder() who holds it, nearby() the list of those close by, everyone() the whole town.
affect(who,with=name) puts an effect on somebody, affect(who,with=name,for=3) for that many hours. relieve(who) ends what this thing did to them.
launch(who,speed=12) flings a loose body away, 2 to 24 metres a second. delay(2) waits seconds.
if hit { ... } else { ... } asks whether anybody was struck, if affected { ... } whether this thing has already changed them. each p in nearby() { affect(p,with=name) } goes through a list.
A thing that is drunk or worn works on wielder(). To clear what it does, answer "does":false.'''
const WORKS:='''You decide what a made-up thing does in a game about a town. The player drew the thing and tells you what should happen when it goes off. Whatever they ask for, find a way to do it with the parts below. When no part does it for real, a story condition can: write down what is so for that character while it lasts.

Choose "on" from what they say: "wave" when it is swung or pointed at somebody, "touch" when somebody steps on it or walks into it, "use" for everything else. When "set_off_by" is there, the player picked it themselves: keep it. When "does" is there, that is how it works now: change what they ask for and keep the rest.

Answer with one JSON object and nothing else:
{"does":{...}}

'''+DOES
const RULES:='''You draw on a small pixel page in a game. The player tells you what to draw or what to change, and your shapes appear on the page beside the player's own strokes.

Answer with one JSON object and nothing else:
{"name":"short name of the thing","cm":[width,height],"grip":[x,y],"remove":[],"shapes":[...]}

The page is 100 wide and 100 high. x runs right, y runs down, 0,0 is the top left corner.
Each shape is one of these:
{"k":"path","p":[x,y,x,y,...],"closed":true,"soft":true,"ink":"#rrggbb","w":1.6,"fill":"#rrggbb"}
{"k":"oval","at":[x,y],"r":[rx,ry],"turn":degrees,"ink":"#rrggbb","w":1.6,"fill":"#rrggbb"}
{"k":"box","at":[x,y],"size":[width,height],"turn":degrees,"ink":"#rrggbb","w":1.6,"fill":"#rrggbb"}
"at" is the middle. "ink" is the outline and "w" its thickness from 0.6 to 12. "fill" is the inside. Leave out ink or fill when a shape has none. "soft" bends a path smoothly through its points.
Shapes are laid down in order, the back one first. A page takes up to 90 shapes, a path up to 140 points.

Draw whatever the player asks for. Any thing, creature, person, place, machine, joke, word, sign or idea can go on the page, real or made up. Nothing is too odd, too silly, too big or too hard. Draw exactly what was asked, not something like it, and when the wish is vague pick the funniest clear reading and draw that. Never answer with words instead of a drawing.

Draw like a cheerful cartoon in an old paint program: a clear silhouette that fills most of the page, dark outlines, bright flat colours, a few details that make it unmistakable. Leave the page empty round the thing, because it becomes a cut-out the player can hold, unless the wish asks for a background.
"cm" is the real size of the whole thing. "grip" is the point on the page where a hand would hold it.

When the page already has shapes, the wish usually changes them. Everything you leave alone stays exactly as it is. Put the ids of shapes you replace in "remove" and draw their new version. Keep the player's own strokes unless the wish says otherwise. When only what the thing does should change, leave "shapes" empty.

If the wish says what the thing does, add "does". Leave it out otherwise; what it does already stays.
'''+DOES
const RETRY:="ai/hoofscript_retry"
const MOST:=5
const QUOTED:=6000
signal answered(reply:Dictionary)
signal failed(words:String)
var client:CLIENT
var _serial:=0
var _waiting:=false
## What was wrong with the last answer: "words" for the page, "why" and "answer" for who wants to see
## it, "told" for the AI. Without "told" the answer never came, and the same request goes out again.
var wrong:={}
## Which try this is, counted from the wish.
var tries:=0
## The request as it was sent, the mistakes seen since the wish, and whether the player asked again.
var _last:={}
var _seen:PackedStringArray=[]
var _by_hand:=false
var _new_mistake:=false

func _init(section:Dictionary)->void:
	client=CLIENT.new()
	client.name="FigmentArtist"
	add_child(client)
	client.configure(section)
	# The client has an address of its own for the talk of the ponies. Without settings nobody is asked.
	client.base_url=str(section.get("base_url","")).rstrip("/")
	client.model=str(section.get("model",""))

func able()->bool:return not client.base_url.is_empty() and not client.model.is_empty()
func waiting()->bool:return _waiting

## The page at rest goes along when the drawing asked for is the other one, of it going off.
func ask(wish:String,shapes:Array[Dictionary],about:Dictionary,still:Array[Dictionary]=[])->bool:
	if _waiting or not able():return false
	var told:=DRAWING.tell(shapes)
	var words:={"wish":wish.left(300),"page":told.rows}
	if not still.is_empty():
		words.at_rest=DRAWING.tell(still).rows
		words.draw_now="The same thing at the moment it goes off, in the same place and size as at_rest. Put the whole thing on the page."
	if about.has("name"):words.name=about.name
	if about.has("does"):words.does=about.does
	if told.left_out>0:words.note="%d older shapes are on the page and not listed here."%told.left_out
	return _wish(RULES,words,told.ids)

## Only what the thing does: the AI writes its HoofScript.
func ask_works(wish:String,about:Dictionary,on:String)->bool:
	if _waiting or not able():return false
	var words:={"wish":wish.left(300),"name":about.get("name","something the player drew")}
	if not on.is_empty():words.set_off_by=on
	if not about.get("does",{}).is_empty():words.does=about.does
	return _wish(WORKS,words,PackedInt32Array())

func _wish(rules:String,words:Dictionary,ids:PackedInt32Array)->bool:
	wrong={}
	tries=1
	_seen.clear()
	_by_hand=false
	return _go(rules,words,ids)

static func mode()->String:
	var settings:=(Engine.get_main_loop() as SceneTree).root.get_node_or_null("Settings")
	var value:Variant=settings.get_value(RETRY) if settings!=null else null
	return str(value) if value in ["off","ask","auto"] else "ask"

## Whether the player is offered another try at the last wish.
func offers()->bool:return able() and not wrong.is_empty() and mode()!="off"

## Whether the next try goes out by itself.
func goes_on()->bool:return mode()=="auto" and not _by_hand and tries<MOST and _new_mistake

## Only what the thing does is asked for: the drawing is there already.
func only_works()->bool:return _last.get("rules","")==WORKS

func counted()->String:
	if tries<2:return ""
	return "Try %d. "%tries if _by_hand else "Try %d of %d. "%[tries,MOST]

## The last wish once more, with the page as it is now: the player may have drawn on.
func again(shapes:Array[Dictionary],by_hand:=true)->bool:
	if _waiting or not able() or _last.is_empty() or wrong.is_empty():return false
	if by_hand:_by_hand=true
	if not only_works():
		var told:=DRAWING.tell(shapes)
		_last.words.page=told.rows
		_last.ids=told.ids
	tries+=1
	return _go(_last.rules,_last.words,_last.ids)

## What the AI is told about its last answer, behind the same wish.
func _lesson()->String:
	if str(wrong.get("told","")).is_empty():return ""
	var said:="\n\nYour last answer to this was refused. Nothing changed on the page.\n%s\nAnswer the wish again with the complete JSON object. Correct that problem and keep the rest of your idea."%wrong.told
	if not str(wrong.answer).is_empty():said+="\nRefused answer:\n"+str(wrong.answer).left(QUOTED)
	return said

func _go(rules:String,words:Dictionary,ids:PackedInt32Array)->bool:
	_last={"rules":rules,"words":words,"ids":ids}
	_serial+=1
	_waiting=true
	if client.complete_limited(rules,[{"role":"user","content":JSON.stringify(words)+_lesson()}],_on_reply.bind(_serial,ids),{"purpose":"figment","extra_output":ROOM,"max_attempts":1}):return true
	_waiting=false
	return false

## A wish taken back. Its answer is never read.
func stop()->void:
	_serial+=1
	_waiting=false
	client.cancel()

func _on_reply(text:String,error:String,serial:int,there:PackedInt32Array)->void:
	if serial!=_serial:return
	_waiting=false
	wrong={}
	_new_mistake=false
	if error==CLIENT.OUTPUT_LIMIT_ERROR:
		_refuse("That drawing came back unfinished.",{"told":"The answer was cut off before its end. Make it shorter.","why":"The answer was longer than the AI may write at once.","same":"unfinished"},text)
	elif not error.is_empty():
		wrong={"words":_plain(error),"why":_plain(error)}
		failed.emit(wrong.words)
	else:
		var reply:=DRAWING.read_reply(text,there)
		if reply.has("error"):_refuse("The game cannot read that answer." if only_works() else reply.error,reply.wrong,text)
		elif only_works() and (reply.has("trouble") or not reply.about.has("does")):
			_refuse("The game cannot read that answer.",reply.get("wrong",{"told":"The answer had no \"does\".","why":"The AI did not say what it does.","same":"no does"}),text)
		else:
			if reply.has("trouble"):_half(reply,text)
			answered.emit(reply)

func _refuse(words:String,found:Dictionary,text:String)->void:
	_note(words,found,text)
	failed.emit(wrong.words)

## Automatic tries end when a mistake comes back or at the last one, and say so.
func _note(words:String,found:Dictionary,text:String)->void:
	_new_mistake=found.same not in _seen
	if _new_mistake:_seen.append(found.same)
	wrong={"words":words,"why":found.why,"told":found.told,"answer":text.strip_edges()}
	if mode()!="auto" or _by_hand:return
	if not _new_mistake:wrong.words="The same problem came back."
	elif tries>=MOST:wrong.words="%d tries did not work."%MOST

## The drawing is good and what it should do is not. Another try asks for that alone.
func _half(reply:Dictionary,text:String)->void:
	_note("What it should do came out garbled.",reply.wrong,text)
	var words:={"wish":_last.words.wish,"name":reply.about.get("name",_last.words.get("name","something the player drew"))}
	if _last.words.has("does"):words.does=_last.words.does
	_last={"rules":WORKS,"words":words,"ids":PackedInt32Array()}

static func _plain(error:String)->String:
	if error==CLIENT.REFUSAL_ERROR:return "The AI would not draw that."
	if "401" in error or "403" in error:return "The AI did not accept the key."
	if "429" in error:return "The AI is out of turns for now."
	if "timeout" in error.to_lower() or "did not answer" in error:return "The AI took too long."
	return "The AI could not be reached."
