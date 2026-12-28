extends Node3D
## The small open stage and its mic (docs/DAY_PLANS.md). One pony at a time may get up for a short
## turn of her own accord, or because the player called for one. She walks up, tells three bits from
## stage_lines.gd over her head, and walks off again. Whoever felt like listening makes up her own
## mind about each bit. The tables by the quiet wall are never asked to come over or to be silent.
## Nothing runs while the stage is empty except one slow look round the room.
const LINES := preload("res://world/buildings/public_house/stage_lines.gd")
const OVERHEAD := preload("res://world/ai/overhead_dialogue.gd")
const HELD := preload("res://world/mechanics/stations/held_items.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const CONFIG := preload("res://world/population/pony_population_config.gd")
const VIEW := preload("res://world/player_view.gd")
const GROUP := "public_house_stage"
const MIC := Vector3(6.571,.177,-4.958)
## Beside the mic, so the stand does not cross her face from the floor.
const SPOT := Vector3(6.2,.177,-5.3)
const OFF := Vector3(5.,0.,-2.65)
const LOOK := Vector3(6.2,.75,-1.)
## Places to listen from. All clear of the dart lane, the oche and the card table.
const PLACES: Array[Vector3] = [Vector3(6.25,0.,-2.95),Vector3(7.25,0.,-3.1),Vector3(8.25,0.,-3.15),Vector3(6.1,0.,-1.9),Vector3(9.2,0.,-3.2),Vector3(2.833,0.,-3.439)]
const EARSHOT := 9.
const EVENING := Vector2(17.8,22.5)
const COMPANY := 3
const CALL_REST := 25.
## Temperament of the few everypony knows; the rest have their own by name.
const NERVE := {"flustershy":.04,"marble_pie":.02,"big_mcintosh":.12,"maud_pie":.96,"ponka_po":.97,"trixie":.93,"berry_punch":.8}
const BEST := {"maud_pie":"dry","ponka_po":"daft","trixie":"town"}

## A line over her head. The caption at the foot of the view is only for a player who came to listen.
class Words extends OVERHEAD:
	var near := Callable()
	func _update_fallback(show_words: bool) -> void:
		super(show_words and near.is_valid() and bool(near.call()))


var performer := ""
## "called" (on her way), "on" (talking) or "" (the stage is free).
var phase := ""
var cues: Array[Dictionary] = []
## id -> {"spot", "here", "sum", "heard", "face"}
var watchers := {}
var told := 0
var last_line := ""
var last_mood := ""
var _left := 0.
var _saved := false
var _evening := -1
var _rest := 0.
var _missed := 0
var _words: Node3D
var _words_left := 0.
var _mouth := -1.
var _faces: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("mechanics_station_nodes")
	add_to_group(GROUP)
	var timer := Timer.new()
	timer.name = "LookRound"
	timer.wait_time = 5.3
	add_child(timer)
	timer.timeout.connect(_look_round)
	timer.start()
	set_process(false)


func room() -> Node3D: return get_parent() as Node3D
func at(point: Vector3) -> Vector3: return room().to_global(point)
func title(id: String) -> String: return CONFIG.pony_name(id)
func _service() -> Node: return get_tree().get_first_node_in_group("pony_companions")
func _runner() -> Node: return get_tree().get_first_node_in_group("day_runner")
func _actor(id: String) -> Node3D:
	var s := _service()
	var body: Variant = s.actor(id) if is_instance_valid(s) and not id.is_empty() else null
	return body as Node3D if is_instance_valid(body) and body.is_inside_tree() else null


# --- Who feels like it ----------------------------------------------------------------------------

## Names that look alike must not think alike, so the hash is stirred once more.
static func _roll(text: String) -> float: return float(rand_from_seed(hash(text))[0]%1000)/999.
static func nerve(id: String) -> float: return float(NERVE.get(id,_roll("stage nerve/"+id)))
static func best(id: String) -> String: return str(BEST.get(id,LINES.KINDS[absi(hash("stage kind/"+id))%LINES.KINDS.size()]))

## What she makes of one bit: 0 leaves her cold, 1 has her in stitches. Her own taste comes first.
static func liking(id: String, bit: Dictionary, teller: String) -> float:
	var taste := _roll("stage taste/%s/%s"%[id,bit.kind])
	var words := _roll("stage bit/%s/%s"%[id,bit.told[0]])
	var knack := _roll("stage knack/"+teller)-.5
	return clampf(taste*.55+words*.32+(.1 if best(teller)==bit.kind else 0.)+knack*.28,0.,1.)

## Laughing, smiling, nothing at all, or not for her.
static func verdict(score: float) -> String:
	return "laugh" if score>=.66 else "smile" if score>=.46 else "still" if score>=.24 else "cold"


## Grown visitors with nothing on but their drink.
func visitors() -> Array[String]:
	var found: Array[String] = []
	var runner := _runner()
	if not is_instance_valid(runner): return found
	for id: String in runner.cards:
		var card: Dictionary = runner.cards[id]
		var action: Variant = card.get("action")
		if action==null or int(card.index)>=card.steps.size() or str(card.steps[card.index].get("handler",""))!="pub_visit": continue
		if str(action.phase)!="stay" or runner._talking(id) or not is_instance_valid(_actor(id)): continue
		if is_instance_valid(action.board) and action.board.asked==id: continue
		found.append(id)
	return found


static func by_the_wall(action: Variant) -> bool:
	return is_instance_valid(action.seat) and action.seat.get_meta("pub_group","")=="quiet"


## Every few seconds of an evening: whether somepony gets up by herself. At most one a night.
func _look_round() -> void:
	_rest = maxf(0.,_rest-5.3)
	if not performer.is_empty():
		# The handler looks after her. This only catches one who is gone altogether.
		# Her day takes up a new step within a second or so; two looks without one is gone.
		_missed = 0 if _turn_of(performer)!=null and is_instance_valid(_actor(performer)) else _missed+1
		if _missed>=2: _finish()
		elif phase=="called": _gather()
		return
	var s := _service()
	if not is_instance_valid(s) or s.day()==_evening or s.hour()<EVENING.x or s.hour()>EVENING.y or room().get("room_lit")!=true: return
	var day: int = s.day()
	if _roll("stage night/%d"%day)>.6: return
	var here := visitors()
	if here.size()<COMPANY: return
	var who := _volunteer(here,"night/%d"%day,.6)
	if not who.is_empty() and call_up(who): _evening = day


func _volunteer(from: Array[String], salt: String, least: float) -> String:
	var chosen := ""
	var top := least
	for id: String in from:
		var keen := nerve(id)*.8+_roll("stage keen/%s/%s"%[id,salt])*.2
		if keen>=top:
			top = keen
			chosen = id
	return chosen


func _turn_of(id: String) -> Variant:
	var runner := _runner()
	var action: Variant = runner.cards.get(id,{}).get("action") if is_instance_valid(runner) else null
	return action if action!=null and action.has_method("on_stage_business") else null


## Her visit waits on her card while she is up here, and goes on from her seat afterwards.
func _borrow(id: String, step: Dictionary) -> bool:
	var runner := _runner()
	if not is_instance_valid(runner) or not runner.can_inject(id,true): return false
	var card: Dictionary = runner.cards.get(id,{})
	var action: Variant = card.get("action")
	if action==null or int(card.index)>=card.steps.size() or str(card.steps[card.index].handler)!="pub_visit": return false
	var rest: Dictionary = card.steps[card.index].duplicate(true)
	rest.minutes = maxf(25.,float(rest.minutes)*(1.-clampf(action.seconds/maxf(1.,action._until),0.,1.)))
	rest.hours = 3.
	return runner.inject_now(id,rest) and runner.inject_now(id,step)


static func _step(role: String, phrase: String) -> Dictionary:
	return {"action":"pub_"+role,"handler":"pub_show","target":"house:pub","phrase":phrase,"reason":"","minutes":20.,"hours":2.,"stage_role":role}


## She agreed; the ones who like a turn come over while she walks up.
func call_up(id: String) -> bool:
	if not performer.is_empty() or id in CONFIG.FILLIES: return false
	var crowd := visitors()
	if id not in crowd: return false
	performer = id
	phase = "called"
	_missed = 0
	watchers.clear()
	if not _borrow(id,_step("turn","do a turn on the stage at the Public House")):
		performer = ""
		phase = ""
		return false
	_gather()
	set_process(true)
	return true


## Whoever has settled with a drink, likes a turn and is not at a table by the wall.
func _gather() -> void:
	var runner := _runner()
	for other: String in visitors():
		if other==performer or watchers.has(other) or by_the_wall(runner.cards[other].action) or _roll("stage ears/"+other)<.3: continue
		var taken: Array = watchers.values().map(func(one: Dictionary) -> int: return one.spot)
		var free: Array = range(PLACES.size()).filter(func(i: int) -> bool: return i not in taken)
		if free.is_empty(): return
		watchers[other] = {"spot":free[0],"here":false,"sum":0.,"heard":0,"face":""}
		if not _borrow(other,_step("watch","listen to the turn on the stage at the Public House")): watchers.erase(other)


# --- The turn -------------------------------------------------------------------------------------

func gathered() -> bool:
	for id: String in watchers:
		if not watchers[id].here: return false
	return true


func open() -> void:
	var body := _actor(performer)
	var identity: Variant = body.get("identity") if is_instance_valid(body) else null
	var breed := "pegasus" if identity is Resource and identity.has_wings() else "unicorn" if identity is Resource and identity.has_horn() else "earth"
	var day: int = _service().day() if is_instance_valid(_service()) else 0
	_rng.seed = hash("turn/%s/%d/%d"%[performer,day,told])
	told += 1
	var brave := nerve(performer)
	cues.clear()
	cues.append({"text":LINES.pick(LINES.HELLO.bold if brave>.75 else LINES.HELLO.shy if brave<.35 else LINES.HELLO.plain,_rng),"kind":"hello"})
	for bit: Dictionary in LINES.turn(breed,best(performer),_rng):
		cues.append({"text":bit.told[0],"kind":"bit"})
		cues.append({"text":bit.told[1],"kind":"end","bit":bit})
	cues.append({"text":"","kind":"bye"})
	phase = "on"
	_saved = false
	_left = .6


## One step of her turn, from her own day action. False once she has said goodnight.
func perform(delta: float) -> bool:
	if phase!="on": return false
	_left -= delta
	if _left>0.: return true
	if cues.is_empty():
		_record()
		return false
	var cue: Dictionary = cues.pop_front()
	match str(cue.kind):
		"end":
			_say(cue.text)
			var pleased := _hear(cue.bit)
			_left = LINES.seconds(cue.text)+(2.3 if pleased>0 else 1.4)
			if pleased==0 and not _saved and not watchers.is_empty():
				_saved = true
				cues.push_front({"text":LINES.pick(LINES.FLAT,_rng),"kind":"aside"})
		"bye":
			_say(LINES.pick(LINES.BYE[mood()],_rng))
			_face(performer,"happy",.2,3.2)
			for id: String in watchers:
				if watchers[id].heard>0 and watchers[id].sum/watchers[id].heard>=.46: _thump(id,_rng.randf_range(.5,1.6))
			_left = LINES.seconds(last_line)+.6
		_:
			_say(cue.text)
			_left = LINES.seconds(cue.text)+.35
	return true


## How it went over with the ones who came: "warm", "split", "quiet" or "empty".
func mood() -> String:
	var liked := 0
	var heard := 0
	for id: String in watchers:
		var one: Dictionary = watchers[id]
		if one.heard==0: continue
		heard += 1
		if one.sum/one.heard>=.46: liked += 1
	if heard==0: return "empty" if not player_near() else "quiet"
	var share := float(liked)/heard
	return "warm" if share>=.7 else "quiet" if share<=.25 else "split"


## Each listener by herself, a moment apart. Returns how many were pleased.
func _hear(bit: Dictionary) -> int:
	var pleased := 0
	for id: String in watchers:
		var one: Dictionary = watchers[id]
		if not one.here or not is_instance_valid(_actor(id)): continue
		var score := liking(id,bit,performer)
		one.sum += score
		one.heard += 1
		var way := verdict(score)
		one.face = way
		var after := LINES.seconds(bit.told[1])*.55+_rng.randf_range(.0,.7)
		match way:
			"laugh":
				pleased += 1
				_face(id,"silly" if _roll("stage laugh/"+id)<.4 else "delighted",after,2.8)
				if _roll("stage hoof/"+id)<.5: _thump(id,after+.3)
			"smile":
				pleased += 1
				_face(id,"amused" if _roll("stage laugh/"+id)<.5 else "happy",after,2.2)
			"cold": _face(id,"pain" if bit.kind=="groan" else "confused",after,1.7)
	_face(performer,"amused" if pleased>0 else "shy",LINES.seconds(bit.told[1])*.8,2.)
	return pleased


## Leaving, for whatever reason, never holds anypony else.
func leave(id: String) -> void:
	if id==performer: _finish()
	else: watchers.erase(id)


func _finish() -> void:
	_hush()
	performer = ""
	phase = ""
	cues.clear()
	watchers.clear()
	_faces = _faces.filter(func(row: Dictionary) -> bool: return row.rev>=0)


func _record() -> void:
	last_mood = mood()
	var s := _service()
	if not is_instance_valid(s) or not is_instance_valid(s.game): return
	var memory: Variant = s.game.get("world_context")
	if not is_instance_valid(memory): return
	var seen: Array = [performer]
	for id: String in watchers:
		if watchers[id].heard>0: seen.append(id)
	var how: String = {"warm":"Most of the ponies listening laughed.","split":"Some of the ponies listening laughed and some did not.","quiet":"Hardly anypony laughed.","empty":"Nopony came over to listen."}[last_mood]
	if player_near(): how += " Anon was there."
	memory.record("day","%s did a short stand-up turn on the stage at the Horseville Public House. %s"%[title(performer),how],seen,[performer],"","house:pub")


# --- Seen and heard -------------------------------------------------------------------------------

func _view() -> Vector3:
	var camera := VIEW.camera(self)
	return camera.global_position if is_instance_valid(camera) and camera.is_inside_tree() else Vector3.INF

func player_inside() -> bool:
	var eye := _view()
	return eye.is_finite() and room().contains(eye)

func player_near() -> bool:
	return player_inside() and room().to_local(_view()).distance_to(MIC)<EARSHOT


func _say(text: String) -> void:
	_hush()
	last_line = text
	var body := _actor(performer)
	_words_left = LINES.seconds(text)
	if not is_instance_valid(body) or not player_inside(): return
	_words = Words.new()
	_words.near = player_near
	_words.set_fallback_labels(null,null,title(performer))
	_words.text = text
	_words.caption_full = text
	add_child(_words)
	_words.show_for(body,VIEW.camera(self))
	_mouth = 0.


func _hush() -> void:
	if is_instance_valid(_words): _words.queue_free()
	_words = null
	_words_left = 0.
	if _mouth>=0.: _shape("X")
	_mouth = -1.


## Her mouth goes with the words. There is no voice behind them.
func _shape(letter: String) -> void:
	var body := _actor(performer)
	if not is_instance_valid(body) or not is_instance_valid(body.get("head")) or body.is_speaking(): return
	var lips: Variant = body.head.get("mouth")
	if is_instance_valid(lips): lips.set_viseme(letter)


static func lips(text: String, time: float) -> String:
	var place := int(time*15.)
	if place<0 or place>=text.length(): return "X"
	var c := text[place].to_lower()
	if c in "mbp": return "A"
	if c in "fv": return "G"
	if c in "l": return "H"
	if c in "ai": return "D"
	if c in "e": return "C"
	if c in "o": return "E"
	if c in "uw": return "F"
	return "X" if c in " .,?!\"" else "B"


func _face(id: String, face: String, after: float, keep: float) -> void:
	_faces.append({"id":id,"face":face,"wait":after,"keep":keep,"rev":-1})

func _thump(id: String, after: float) -> void:
	_faces.append({"id":id,"face":"","wait":after,"keep":.62,"rev":-1})


func _process(delta: float) -> void:
	if _words_left>0.:
		_words_left -= delta
		if _words_left<=0. or not player_inside(): _hush()
		elif _mouth>=0.:
			_mouth += delta
			_shape(lips(last_line,_mouth))
	for row: Dictionary in _faces.duplicate():
		var body := _actor(row.id)
		if not is_instance_valid(body) or body.get("expressions")==null:
			_faces.erase(row)
			continue
		if row.rev<0:
			row.wait -= delta
			if row.wait>0.: continue
			if str(row.face).is_empty():
				# A hoof on the boards is how ponies clap. Somepony sitting down just laughs.
				row.rev = 0 if body.get("hoof_hold")!=null and body.hoof_hold.raise(absi(hash(row.id))%2,.38) else -2
			else: row.rev = body.expressions.notice(row.face)
			if row.rev<0: _faces.erase(row)
			continue
		row.keep -= delta
		if row.keep>0.: continue
		if str(row.face).is_empty(): SOUND.play_event(body,"env_hoof_land",{"material":"wood","intensity":.9},body.global_position-body.global_basis.z.normalized()*.3)
		else: body.expressions.end_notice(row.rev)
		_faces.erase(row)
	if performer.is_empty() and _faces.is_empty() and not is_instance_valid(_words): set_process(false)


# --- The player -----------------------------------------------------------------------------------

func _tell(text: String) -> void:
	var s := _service()
	var ui: Variant = s.game.get("inventory") if is_instance_valid(s) and is_instance_valid(s.game) else null
	var bar: Variant = ui.get("hotbar") if is_instance_valid(ui) else null
	if is_instance_valid(bar): bar.set_message(text)


func _at_mic(ui: Node, side: String) -> bool:
	var top := at(MIC+Vector3.UP*1.2)
	if side!="desktop":
		var sample: Dictionary = ui.hand_sample(side)
		if not sample.get("active",false): return false
		var palm: Vector3 = sample.get("grip_position",sample.pose.origin)
		return palm.distance_to(top)<.3
	return HELD.looking_at(ui,top,.24,2.3) or HELD.looking_at(ui,at(MIC+Vector3.UP*.8),.2,2.3)


func station_hint(ui: Node, side: String) -> Dictionary:
	if not performer.is_empty() or _rest>0. or not _at_mic(ui,side): return {}
	return {"target":self,"point":at(MIC+Vector3.UP*1.2),"text":("Click" if side=="desktop" else "Grip")+" · Tap the mic and ask for a turn"}


## The player taps the mic and asks the room. Whoever is brave enough comes, or nopony does.
func station_use(ui: Node, side: String, down: bool) -> bool:
	if not down: return true
	if not performer.is_empty() or _rest>0. or not _at_mic(ui,side): return false
	_rest = CALL_REST
	SOUND.play_event(self,"prop_impact",{"intensity":.6},at(MIC+Vector3.UP*1.25))
	var here := visitors()
	if here.is_empty():
		_tell("There is nopony here with a minute to spare.")
		return true
	var s := _service()
	var who := _volunteer(here,"call/%d/%d"%[s.day(),int(s.hour())],.52)
	if who.is_empty() or not call_up(who): _tell("Nopony fancies the stage just now.")
	else: _tell(title(who)+" gets up to do a turn.")
	return true
