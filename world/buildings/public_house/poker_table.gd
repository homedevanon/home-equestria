extends "res://world/buildings/public_house/table_station.gd"
## The card table. Anon sits down, asks one, two or three ponies over and deals. Everything he does he
## does on the table: he lifts his own cards to look at them, puts chips in, knocks to check, throws
## his cards in. Getting up is leaving the game. The chips are the table's own; nopony plays for bits.
##
## Held cards stay in poker_rules.gd. A pony decides from her own `view`, another player's cards are
## drawn with the unmarked mesh and not as themselves face down, and what is said aloud is only what
## lies open on the table.
const RULES := preload("res://world/buildings/public_house/poker_rules.gd")
const KEY := "poker"
const KEEN := {"applesack":.85,"rare":.7,"flustershy":.3,"blue_fast":.75,"berry_punch":.9,"big_mcintosh":.8,"maud_pie":.95}
## Places on the table before a player: x to her right, z towards her.
const HOLE := .6
const CHIPS := Vector3(.2,0.,.56)
const BET := Vector3(0.,0.,.37)
const KNOCK := Vector3(-.2,0.,.52)
const POT := Vector3(-.237,0.,-.223)
const WORTH := [20,5,1]
const MESH := ["Chip2","Chip1","Chip0"]
const THICK := .0061
const EMPTY := 90.

var game := {}
## Pony id -> the chair she was asked to. Those who already sit are also in `sat`.
var guests := {}
var sat: Array[String] = []
var looking := false
var _props := {}
var _stock := Vector3.ZERO
var _pieces := {}
var _since := 0.
var _think := -1.
var _faces := {}
var _told := ""
var _rng := RandomNumberGenerator.new()


func configure(data: Dictionary, seats: Array[Node3D], props: Dictionary) -> void:
	position = _point(data.pos)
	_stock = _point(data.stock)-position
	_props = props
	for index: int in data.seat_ids: chairs.append(seats[index])


func _ready() -> void:
	add_to_group("mechanics_station_nodes")
	add_to_group("interaction_hint_sources")
	does = "play cards"
	_rng.randomize()
	set_process(false)


## The table before this chair: x to the sitter's right, z towards her.
func before(chair: int) -> Transform3D:
	var out := to_local(chairs[chair].global_position)
	return Transform3D(Basis(Vector3.UP,atan2(out.x,out.z)),Vector3.ZERO)

func _chair(id: String) -> int: return player_seat() if id==PLAYER else int(guests.get(id,-1))
func _name(id: String) -> String: return "Anon" if id==PLAYER else title(id)


# --- Company --------------------------------------------------------------------------------------

func _asking(view: Node) -> String:
	if not game.is_empty() or guests.size()>=chairs.size()-1: return ""
	var friend := _candidate(view)
	return "" if guests.has(friend) else friend


func ask(id: String) -> void:
	if not _willing(id,float(KEEN.get(id,fancy(KEY,id)))>=.3): return
	var body := _actor(id)
	var seating := _seating()
	var mine := player_seat()
	if body==null or seating==null or mine<0: return
	var best := -1
	var gap := INF
	for i in chairs.size():
		if i==mine or i in guests.values() or not seating._free(chairs[i],body): continue
		var far := chairs[i].global_position.distance_to(body.global_position)
		if far<gap:
			gap = far
			best = i
	if best<0:
		_tell("Every chair is taken.")
		return
	if _service().occupied(id) or not TABLE.borrow(_runner(),id,TABLE.step(KEY,"play cards at the Public House")):
		_tell(title(id)+" is busy just now.")
		return
	guests[id] = best
	_since = 0.
	set_process(true)
	_tell(title(id)+" will play a hand or two.")


## What her day action asks (pub_table.gd).
func wants(id: String) -> bool: return guests.has(id)
func chair_for(id: String) -> Node3D: return chairs[int(guests[id])]
func busy_with(_id: String) -> bool: return false

func arrived(id: String) -> void:
	if not guests.has(id) or id in sat: return
	sat.append(id)
	_since = 0.
	if game.is_empty(): _tell(title(id)+" sits down. Deal when you are ready.")


## She goes: her cards are thrown in, the chips she put in stay in the pot.
func leave(id: String) -> void:
	if not guests.has(id): return
	guests.erase(id)
	sat.erase(id)
	_face(id,"")
	if not game.is_empty() and RULES.leave(game,id):
		_think = -1.
		_after()


## He gets up, or nopony has touched the cards for a long time.
func close() -> void:
	for id: String in guests.keys():
		_face(id,"")
		guests.erase(id)
	sat.clear()
	game = {}
	looking = false
	_think = -1.
	_show()


# --- The game -------------------------------------------------------------------------------------

func deal() -> bool:
	if game.is_empty():
		if sat.is_empty(): return false
		var ids: Array = [PLAYER]
		ids.append_array(sat)
		ids.sort_custom(func(a: String, b: String) -> bool: return _chair(a)<_chair(b))
		game = RULES.fresh(ids)
	looking = false
	_told = ""
	if not RULES.deal(game,_rng): return false
	for id: String in sat: _face(id,"")
	_sound("prop_place",_stock)
	_think = -1.
	_since = 0.
	_after()
	return true


func _act(id: String, what: String) -> bool:
	var owed: int = RULES.view(game,id).owed
	if not RULES.act(game,id,what): return false
	_sound("prop_place",before(_chair(id))*BET)
	if id==PLAYER and what=="fold": looking = false
	if id!=PLAYER: _tell("%s %s."%[title(id),{"fold":"throws her cards in","check":"knocks","call":"puts in %d"%owed,"raise":"raises"}[what]])
	_think = -1.
	_since = 0.
	_after()
	return true


## The table as it now stands, and one word when it is his move or a hand is over.
func _after() -> void:
	_show()
	if game.phase in ["done","over"]:
		looking = false
		var words := RULES.words(game,_name)
		if words!=_told and not game.won.is_empty():
			_told = words
			_tell(words)
			for id: String in sat: _face(id,"happy" if game.won.has(id) else "")
			if game.phase=="over": _record()
	elif game.turn>=0 and game.seats[game.turn].id==PLAYER:
		var seen := RULES.view(game,PLAYER)
		_tell("Your turn. Knock to check, or put chips in." if int(seen.owed)==0 else "Your turn. %d to stay in."%int(seen.owed))


func _process(delta: float) -> void:
	_move(delta)
	_since += delta
	if player_seat()<0:
		if not guests.is_empty() or not game.is_empty(): close()
		if _pieces.is_empty(): set_process(false)
		return
	if guests.is_empty() and game.is_empty():
		if _pieces.is_empty(): set_process(false)
		return
	if game.is_empty() or game.phase in ["idle","done","over"]:
		if _since>(9. if not game.is_empty() and game.phase=="over" else EMPTY): close()
		return
	var turn: String = game.seats[game.turn].id
	if turn==PLAYER:
		# He may take his time, but not the evening.
		if _since>EMPTY*2.: _act(PLAYER,"check" if "check" in RULES.legal(game,PLAYER) else "fold")
		return
	if _think<0.: _think = _rng.randf_range(1.6,3.8)
	_think -= delta
	if _think<=0. and not _act(turn,RULES.choose(RULES.view(game,turn),fancy("poker nerve",turn),_rng)): leave(turn)


func _face(id: String, face: String) -> void:
	var body := _actor(id)
	if body==null or body.get("expressions")==null: return
	if _faces.has(id): body.expressions.end_notice(int(_faces[id]))
	_faces.erase(id)
	if not face.is_empty(): _faces[id] = body.expressions.notice(face)


## Who took every chip, once. Never what anypony held.
func _record() -> void:
	var s := _service()
	var memory: Variant = s.game.get("world_context") if is_instance_valid(s) and is_instance_valid(s.game) else null
	if not is_instance_valid(memory) or sat.is_empty(): return
	var winner := ""
	for seat: Dictionary in game.seats:
		# A game somepony got up from has no winner.
		if seat.gone: return
		if int(seat.chips)>0: winner = seat.id
	if winner.is_empty(): return
	var others: Array = []
	for seat: Dictionary in game.seats:
		if seat.id!=winner: others.append(_name(seat.id))
	memory.record("day","%s won all the chips from %s at cards in the Horseville Public House."%[_name(winner)," and ".join(others)],sat.duplicate(),sat.duplicate(),"","house:pub")


# --- What lies on the table -----------------------------------------------------------------------

## Key -> [mesh name, place]. The only thing that is ever drawn.
func layout() -> Dictionary:
	var out := {}
	if game.is_empty() or player_seat()<0: return out
	var bets := 0
	for s: Dictionary in game.seats:
		if s.gone or _chair(s.id)<0: continue
		var place := before(_chair(s.id))
		var open: Array = game.shown.get(s.id,[])
		bets += int(s.bet)
		for k in 2:
			var x := -.05+.1*k
			var spot := Transform3D(Basis.IDENTITY,Vector3(x,.0015,HOLE))
			var key := "hole/%s/%d"%[s.id,k]
			if s["in"] and s.hole.size()==2:
				if s.id==PLAYER and looking: out[key] = [RULES.prop(s.hole[k]),place*Transform3D(Basis(Vector3.RIGHT,1.05),Vector3(x,.1,.5))]
				else: out[key] = ["CardBack",place*spot]
			elif open.size()==2: out[key] = [RULES.prop(open[k]),place*spot]
		_stack(out,"own/"+s.id,int(s.chips),place*CHIPS)
		_stack(out,"bet/"+s.id,int(s.bet),place*BET)
	_stack(out,"pot",RULES.pot(game)-bets,POT)
	var mine := before(player_seat())
	for i: int in game.board.size(): out["board/%d"%i] = [RULES.prop(game.board[i]),mine*Transform3D(Basis.IDENTITY,Vector3((i-2)*.093,.0015,0.))]
	for i in 4: out["stock/%d"%i] = ["CardBack",Transform3D(Basis.IDENTITY,_stock+Vector3.UP*.0014*i)]
	return out


func _stack(out: Dictionary, key: String, amount: int, at: Vector3) -> void:
	for sort in WORTH.size():
		var n: int = amount/WORTH[sort]
		amount -= n*int(WORTH[sort])
		for i in n: out["%s/%d/%d"%[key,sort,i]] = [MESH[sort],Transform3D(Basis.IDENTITY,at+Vector3((sort-1)*.05,THICK*i,0.))]


func _show() -> void:
	var wanted := layout()
	for key: String in _pieces.keys():
		if wanted.has(key): continue
		_pieces[key].node.queue_free()
		_pieces.erase(key)
	for key: String in wanted:
		var mesh: Mesh = _props[wanted[key][0]]
		if not _pieces.has(key):
			var node := MeshInstance3D.new()
			node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_end = 14.
			add_child(node)
			# Cards come from the pack, chips from the hoof that puts them in.
			node.transform = Transform3D(Basis.IDENTITY,_stock) if not key.contains("own/") and not key.contains("bet/") and not key.begins_with("pot") else wanted[key][1]
			_pieces[key] = {"node":node,"goal":wanted[key][1]}
		_pieces[key].node.mesh = mesh
		_pieces[key].goal = wanted[key][1]


func _move(delta: float) -> void:
	for key: String in _pieces:
		var node: MeshInstance3D = _pieces[key].node
		var goal: Transform3D = _pieces[key].goal
		if not node.transform.is_equal_approx(goal): node.transform = node.transform.interpolate_with(goal,1.-exp(-delta*9.))


# --- His hands ------------------------------------------------------------------------------------

func _offer(ui: Node, which: String) -> Dictionary:
	var chair := player_seat()
	if chair<0: return {}
	var press := "Click" if which=="desktop" else "Grip"
	var mine := before(chair)
	var pack := to_global(_stock)
	if not game.is_empty() and game.phase=="bets":
		var can := RULES.legal(game,PLAYER)
		var seen := RULES.view(game,PLAYER)
		var cards := to_global(mine*(Vector3(0.,.1,.5) if looking else Vector3(0.,.01,HOLE)))
		var playing: bool = seen.seats.any(func(s: Dictionary) -> bool: return s.id==PLAYER and s["in"])
		if playing and _reached(ui,which,cards,.1): return {"do":"look","text":press+(" · Put your cards down" if looking else " · Look at your cards"),"point":cards}
		if can.is_empty(): return {}
		var chips := to_global(mine*CHIPS)
		if _reached(ui,which,chips,.09):
			if "call" in can: return {"do":"call","text":"%s · Put in %d"%[press,int(seen.owed)],"point":chips}
			if "raise" in can: return {"do":"raise","text":"%s · Bet %d"%[press,int(seen.unit)],"point":chips}
		var pot := to_global(POT)
		if "raise" in can and int(seen.owed)>0 and _reached(ui,which,pot,.11): return {"do":"raise","text":"%s · Raise by %d"%[press,int(seen.unit)],"point":pot}
		if "fold" in can and _reached(ui,which,pack,.11): return {"do":"fold","text":press+" · Throw your cards in","point":pack}
		var felt := to_global(mine*KNOCK)
		if "check" in can and _reached(ui,which,felt,.13): return {"do":"check","text":press+" · Knock to check","point":felt}
		return {}
	# Before the first hand he looks at the bare table, after that at the pack.
	var fresh_table := game.is_empty()
	var spot := to_global(Vector3.UP*.01) if fresh_table else pack
	var able: bool = not sat.is_empty() if fresh_table else game.phase in ["idle","done"]
	if able and _reached(ui,which,spot,.3 if fresh_table else .16): return {"do":"deal","text":press+" · Deal","point":spot}
	var friend := _asking(ui)
	if not friend.is_empty(): return {"do":"ask","id":friend,"text":"%s · Ask %s to play cards"%[press,title(friend)],"point":_actor(friend).global_position+Vector3.UP*.9}
	return {}


func station_hint(ui: Node, which: String) -> Dictionary:
	var offer := _offer(ui,which)
	return {} if offer.is_empty() else {"target":self,"point":offer.point,"text":offer.text}


func station_use(ui: Node, which: String, down: bool) -> bool:
	if not down: return true
	var offer := _offer(ui,which)
	match str(offer.get("do","")):
		"ask": ask(offer.id)
		"deal": return deal()
		"look":
			looking = not looking
			_show()
		"call","raise","check","fold": return _act(PLAYER,offer.do)
		_: return false
	return true


func _sound(event: String, point: Vector3) -> void:
	if is_inside_tree(): SOUND.play_event(self,event,{"intensity":.5},to_global(point))
