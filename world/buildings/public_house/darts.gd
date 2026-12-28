extends Node3D
## The dart board, its caddy and the chalk score. Nothing runs while no dart is out. A dart
## scores where its own flight meets the face, so a throw that is blocked, falls short or goes
## wide is simply a miss. All positions are in the room's metres (public_house.gd's frame).
const RULES := preload("res://world/buildings/public_house/darts_rules.gd")
const HELD := preload("res://world/mechanics/stations/held_items.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const STOCK := preload("res://world/companions/provisions.gd")
const CONFIG := preload("res://world/population/pony_population_config.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const GROUP := "public_house_darts"
const FACE := Vector3(9.883,1.515,-1.772)
const CADDY := Vector3(7.287,.934,-.657)
const CHALK := Vector3(9.923,1.493,-.423)
const LINE := 7.596
const STAND := Vector3(6.95,0.,-1.772)
const WAIT := Vector3(6.9,0.,-3.)
const PICK := Vector3(9.02,0.,-1.772)
const STOW := Vector3(6.35,0.,-.657)
const FALL := 9.8
const PACE := 8.5
const TAP := .15
const HAND_PACE := Vector2(4.,14.)
const LIMIT := 3.
const PLAYER := "player"
const FORGOTTEN := 8.

var darts: Array[Dictionary] = []
var game := {}
## "throw", "collect" (the thrower fetches the darts) or "over".
var phase := ""
## The pony the player has asked to play and who has not answered yet.
var asked := ""
var field: Node3D
var chalk: Label3D
var aiming := -1.
var _asked_for := 0.
var _away := 0.
var _last := ""
var _tracks := {}


func configure(red: Mesh, green: Mesh) -> void:
	field = Node3D.new()
	field.name = "Field"
	add_child(field)
	for side in 2:
		for i in 3:
			var node := MeshInstance3D.new()
			node.name = "%s%d"%[["Red","Green"][side],i]
			node.mesh = [red,green][side]
			node.visibility_range_end = 24.
			node.visibility_range_end_margin = 2.
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			field.add_child(node)
			var rest := Transform3D(Basis(Vector3.RIGHT,-PI/2.),CADDY+Vector3([-.093,.093][side],0.,.154*(i-1)))
			node.transform = rest
			darts.append({"node":node,"side":side,"rest":rest,"state":"caddy","hand":"","v":Vector3.ZERO,"spent":false,"age":0.,"skip":[]})
	chalk = Label3D.new()
	chalk.name = "Chalk"
	chalk.pixel_size = .0011
	chalk.font_size = 78
	chalk.outline_size = 0
	chalk.modulate = Color("e9e6da")
	chalk.width = .67/.0011
	chalk.autowrap_mode = TextServer.AUTOWRAP_WORD
	chalk.visibility_range_end = 14.
	field.add_child(chalk)
	chalk.transform = Transform3D(Basis(Vector3.UP,-PI/2.),CHALK)


func _ready() -> void:
	add_to_group("mechanics_station_nodes")
	add_to_group(GROUP)
	# The station node sits where the router can find it; its darts stay in the room's frame.
	field.transform = transform.affine_inverse()
	_write()
	set_physics_process(false)
	set_process(false)


func at(point: Vector3) -> Vector3: return field.to_global(point)
func inside(point: Vector3) -> Vector3: return field.to_local(point)
## The mark at the line, or just beside it while the player stands on it.
func mark() -> Vector3:
	var s := _service()
	var viewer: Node3D = s.player() if is_instance_valid(s) else null
	if is_instance_valid(viewer):
		var p := inside(viewer.global_position)
		if Vector2(p.x-STAND.x,p.z-STAND.z).length()<.95: return at(STAND+Vector3(0.,0.,.8 if p.z<STAND.z-.25 else -.8))
	return at(STAND)
func title(id: String) -> String: return "You" if id==PLAYER else CONFIG.pony_name(id)
func seated(id: String) -> int: return (game.players as Array).find(id) if not game.is_empty() and not id.is_empty() else -1
func partner(id: String) -> String:
	var side := seated(id)
	return str(game.players[1-side]) if side>=0 else ""
func solo() -> bool: return not game.is_empty() and "" in game.players
func open_table() -> bool: return game.is_empty() or (solo() and seated(PLAYER)<0)


## A pony may start alone, join a pony who is practising, or play the player who asked her.
func join(id: String) -> bool:
	if id.is_empty(): return false
	if seated(id)>=0: return true
	if _flying(): return false
	var host := ""
	if not game.is_empty():
		if not solo(): return false
		host = game.players[0]
		if host==PLAYER and id!=asked: return false
		if id==PLAYER and host.is_empty(): return false
	if id==asked: asked = ""
	_begin(host if not host.is_empty() else id, id if not host.is_empty() else "")
	return true


func _begin(first: String, second: String) -> void:
	var kept: Array = []
	for d: Dictionary in darts:
		if first==PLAYER and d.side==0 and d.state=="hand": kept.append(d)
	_rack(kept)
	game = RULES.fresh(first,second)
	phase = "throw"
	aiming = -1.
	_last = ""
	_away = 0.
	set_physics_process(true)
	_post(seated(PLAYER)>=0)
	_write()


## Leaving never strands the other player: she keeps the board to herself.
func leave(id: String) -> void:
	if asked==id: asked = ""
	if seated(id)<0: return
	var other := partner(id)
	if other.is_empty():
		_clear()
	else:
		var carried := false
		if other==PLAYER: carried = darts.any(func(d: Dictionary) -> bool: return d.hand=="desktop")
		_begin(other,"")
		if carried: _take("desktop")
		if other==PLAYER: _tell(title(id)+" had to stop. The board is yours.")


func _clear() -> void:
	_rack()
	game = {}
	phase = ""
	asked = ""
	aiming = -1.
	_away = 0.
	_tracks.clear()
	set_physics_process(false)
	set_process(false)
	_post(false)
	_write()


## While the player holds the board, looking at a pony shows the click that asks her to play. Her
## own greeting (boop, carry) would otherwise hide it (interaction_hints.gd).
func _post(on: bool) -> void:
	if on and not is_in_group("interaction_hint_sources"): add_to_group("interaction_hint_sources")
	elif not on and is_in_group("interaction_hint_sources"): remove_from_group("interaction_hint_sources")


func interaction_hint() -> Dictionary:
	var s := _service()
	var ui: Variant = s.game.get("inventory") if is_instance_valid(s) and is_instance_valid(s.game) else null
	if not is_instance_valid(ui) or not ui.get("_desktop") or not is_instance_valid(ui.camera): return {}
	var offer := _offer(ui,"desktop")
	if offer.get("do")!="ask": return {}
	return {"target":s.actor(offer.id),"point":offer.point,"text":offer.text,"outline":null,"visible_pick":true}


func _rack(keep: Array = []) -> void:
	for d: Dictionary in darts:
		if d in keep: continue
		d.state = "caddy"
		d.hand = ""
		d.node.transform = d.rest
		d.node.visible = true


func _flying() -> bool:
	return darts.any(func(d: Dictionary) -> bool: return d.state=="fly")


func turn_of() -> String:
	return str(game.players[game.turn]) if not game.is_empty() and phase!="over" else ""


## True when this player may let go of a dart now.
func ready_for(id: String) -> bool:
	return not game.is_empty() and phase=="throw" and turn_of()==id and int(game.thrown)<RULES.DARTS and not _flying()


## Nopony between the line and the board.
func lane_clear(service: Node, except := "") -> bool:
	var points: Array[Vector3] = []
	if is_instance_valid(service):
		if except!=PLAYER:
			var viewer: Node3D = service.player()
			if is_instance_valid(viewer): points.append(viewer.global_position)
		var population: Variant = service.game.get("population") if is_instance_valid(service.game) else null
		if is_instance_valid(population):
			for id: String in population.live:
				var body: Variant = population.live[id].get("actor")
				if id!=except and is_instance_valid(body) and body.is_inside_tree(): points.append(body.global_position)
	for point: Vector3 in points:
		var p := inside(point)
		if p.x>LINE-.25 and p.x<FACE.x+.2 and absf(p.z-FACE.z)<.75 and p.y>-.5 and p.y<2.6: return false
	return true


func _side_dart(side: int, state: String) -> Dictionary:
	for d: Dictionary in darts:
		if d.side==side and d.state==state: return d
	return {}


# --- Flight -------------------------------------------------------------------------------------

## The velocity that carries a dart from one point to another at an ordinary throwing pace.
static func toss(from: Vector3, to: Vector3, pace := PACE) -> Vector3:
	var time := maxf(.05,Vector2(to.x-from.x,to.z-from.z).length()/pace)
	return (to-from)/time+Vector3.UP*FALL*time*.5


static func pointing(way: Vector3) -> Basis:
	if way.length_squared()<.0001: return Basis.IDENTITY
	return Basis.looking_at(way.normalized(),Vector3.RIGHT if absf(way.normalized().y)>.98 else Vector3.UP)


func launch(d: Dictionary, from: Vector3, velocity: Vector3, skip: Array = []) -> void:
	d.state = "fly"
	d.hand = ""
	d.v = velocity
	d.age = 0.
	d.spent = false
	d.skip = skip
	d.node.visible = true
	d.node.transform = Transform3D(pointing(velocity),from)
	d.node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	d.node.reset_physics_interpolation()
	set_physics_process(true)


func _advance(d: Dictionary, step: float) -> void:
	d.age += step
	var here: Vector3 = d.node.position
	var next: Vector3 = here+d.v*step+Vector3.DOWN*FALL*.5*step*step
	d.v += Vector3.DOWN*FALL*step
	if not d.spent:
		var obstacle := _obstacle(here,next,d.skip)
		if not obstacle.is_empty() and obstacle.at.x<FACE.x-.03:
			_deflect(d,obstacle.at,obstacle.normal)
			return
		if here.x<=FACE.x and next.x>=FACE.x:
			var hit := here.lerp(next,(FACE.x-here.x)/maxf(.00001,next.x-here.x))
			var spot := Vector2(hit.z-FACE.z,hit.y-FACE.y)
			if spot.length()<=RULES.FACE:
				d.state = "board"
				d.node.transform = Transform3D(pointing(d.v),hit+Vector3.RIGHT*.012)
				_sound("prop_impact",hit)
				_landed(d,RULES.score(spot))
			else:
				_deflect(d,hit,Vector3.LEFT)
			return
	if next.y<=.014 or d.age>LIMIT:
		next.y = .014
		d.state = "floor"
		d.node.transform = Transform3D(Basis(Vector3.UP,atan2(-d.v.x,-d.v.z)),next)
		_sound("prop_place",next)
		if not d.spent: _landed(d,RULES.score(Vector2.INF))
		return
	d.node.transform = Transform3D(pointing(d.v),next)


## A dart that strikes anything but the face drops, and its throw is already a miss.
func _deflect(d: Dictionary, point: Vector3, normal: Vector3) -> void:
	d.spent = true
	d.node.position = point+normal*.02
	d.v = d.v.bounce(normal)*.16
	_sound("prop_place",point)
	_landed(d,RULES.score(Vector2.INF))


func _obstacle(from: Vector3, to: Vector3, skip: Array) -> Dictionary:
	if not is_inside_tree() or from.distance_squared_to(to)<.000001: return {}
	var query := PhysicsRayQueryParameters3D.create(at(from),at(to),1)
	var exclude: Array[RID] = []
	for body: Variant in skip:
		if is_instance_valid(body) and body is CollisionObject3D: exclude.append(body.get_rid())
	query.exclude = exclude
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty(): return {}
	return {"at":inside(hit.position),"normal":(field.global_basis.inverse()*hit.normal).normalized()}


func _landed(d: Dictionary, hit: Dictionary) -> void:
	if game.is_empty() or phase!="throw": return
	var who := turn_of()
	var outcome: String = RULES.land(game,hit.points)
	_last = RULES.called(hit)
	var left: int = game.left[game.turn]
	match outcome:
		"won":
			phase = "over"
			_tell("%s · %s"%[_last,"You win" if who==PLAYER else title(who)+" wins"])
			_record(who)
		"bust":
			phase = "collect"
			_last += " · too many"
			if who==PLAYER: _tell("Too many. Still %d to go. Collect your darts."%left)
		"next":
			phase = "collect"
			if who==PLAYER: _tell("%s · %d to go. Collect your darts."%[_last,left])
		_:
			if who==PLAYER: _tell("%s · %d to go"%[_last,left])
	if hit.points>=50 or outcome=="won": _cheer()
	_write()


# --- Collecting ---------------------------------------------------------------------------------

func collectable(id: String) -> bool:
	return not game.is_empty() and phase in ["collect","over"] and not _flying() and (turn_of()==id or (phase=="over" and seated(id)>=0))


## One reach gathers the three, including any that dropped.
func collect(id: String, hand := "") -> bool:
	if not collectable(id): return false
	if phase=="over":
		var other := partner(id)
		_begin(id,"") if id==PLAYER else _clear()
		if id==PLAYER and not hand.is_empty(): _take(hand)
		if other==PLAYER: _tell("Take the darts for another game.")
		return true
	var side: int = game.turn
	for d: Dictionary in darts:
		if d.side!=side or d.state not in ["board","floor"]: continue
		# A pony carries hers back to the caddy (lay).
		d.state = "caddy" if id==PLAYER else "mouth"
		d.node.visible = id==PLAYER
		d.node.transform = d.rest
	if solo():
		game.opened = game.left[side]
		game.thrown = 0
	else:
		RULES.pass_turn(game)
	phase = "throw"
	if id==PLAYER and not hand.is_empty(): _take(hand)
	_sound("prop_pickup",FACE)
	if turn_of()==PLAYER and id!=PLAYER: _tell("Your throw · %d to go"%int(game.left[game.turn]))
	_write()
	return true


func _take(hand: String) -> bool:
	var side := maxi(0,seated(PLAYER))
	var taken := false
	for d: Dictionary in darts:
		if d.side!=side or d.state!="caddy": continue
		d.state = "hand"
		d.hand = hand
		d.node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		taken = true
		if hand!="desktop": break
	set_process(is_processing() or taken)
	return taken


func _in_hand(hand: String) -> Dictionary:
	for d: Dictionary in darts:
		if d.state=="hand" and d.hand==hand: return d
	return {}


# --- A pony's throw -----------------------------------------------------------------------------

## Takes one of her darts out of the caddy. Its mesh goes to her mouth or magic.
func give(id: String) -> Dictionary:
	if not ready_for(id): return {}
	var d := _side_dart(seated(id),"caddy")
	if d.is_empty(): return {}
	d.state = "mouth"
	d.node.visible = false
	return d


## She sets the ones she fetched back in the caddy.
func lay(id: String) -> void:
	var side := seated(id)
	for d: Dictionary in darts:
		if d.side==side: give_back(d)


func give_back(d: Dictionary) -> void:
	if d.is_empty() or d.state!="mouth": return
	d.state = "caddy"
	d.node.visible = true
	d.node.transform = d.rest


## Her steadiness is her own and stays the same from day to day. Cider widens it.
static func steadiness(id: String, drunk := 0.) -> float:
	return lerpf(.038,.115,float(absi(hash("darts/"+id))%1000)/1000.)*(1.+maxf(0.,drunk)*.55)


func throw_for(id: String, d: Dictionary, from: Vector3, spread: float, skip: Array, rng: RandomNumberGenerator) -> bool:
	if d.get("state")!="mouth" or not ready_for(id):
		give_back(d)
		return false
	var left: int = game.left[seated(id)]
	var aim: Vector2 = RULES.choose(left,spread<.075)
	aim += Vector2(rng.randfn(0.,spread),rng.randfn(0.,spread))
	var start := inside(from)
	launch(d,start,toss(start,FACE+Vector3(0.,aim.y,aim.x)),skip)
	return true


# --- The player ---------------------------------------------------------------------------------

func _service() -> Node: return get_tree().get_first_node_in_group("pony_companions")

func _tell(text: String) -> void:
	var s := _service()
	var ui: Variant = s.game.get("inventory") if is_instance_valid(s) and is_instance_valid(s.game) else null
	var bar: Variant = ui.get("hotbar") if is_instance_valid(ui) else null
	if is_instance_valid(bar): bar.set_message(text)


func _behind_line(ui: Node) -> bool:
	return is_instance_valid(ui.get("camera")) and inside(ui.camera.global_position).x<=LINE+.12


## Where the view meets the plane of the face, or INF when it points elsewhere.
func _view_spot(ui: Node) -> Vector2:
	var eye := inside(ui.camera.global_position)
	var ahead: Vector3 = field.global_basis.inverse()*(-ui.camera.global_basis.z)
	if ahead.x<=.05: return Vector2.INF
	var hit := eye+ahead*((FACE.x-eye.x)/ahead.x)
	var spot := Vector2(hit.z-FACE.z,hit.y-FACE.y)
	return spot if spot.length()<1.4 else Vector2.INF


## Which pony the player is looking at who could play.
func _candidate(ui: Node, nearest := false) -> String:
	if game.is_empty() or not solo() or seated(PLAYER)<0 or not asked.is_empty(): return ""
	var s := _service()
	if not is_instance_valid(s) or not is_instance_valid(s.game): return ""
	var population: Variant = s.game.get("population")
	if not is_instance_valid(population): return ""
	var best := ""
	var gap := 6.
	for id: String in population.live:
		var body := s.actor(id) as Node3D
		if not is_instance_valid(body) or not STOCK.adult(id,body): continue
		var p := inside(body.global_position)
		if absf(p.x)>10.2 or absf(p.z)>7. or absf(p.y)>1.2: continue
		if nearest:
			if p.distance_to(STAND)<gap:
				gap = p.distance_to(STAND)
				best = id
			continue
		if HELD.looking_at(ui,body.global_position+Vector3.UP*.8,.42,3.2): return id
	return best


func _offer(ui: Node, side: String) -> Dictionary:
	if not game.is_empty() and not open_table() and seated(PLAYER)<0: return {}
	var press := "Click" if side=="desktop" else "Grip"
	var gather := phase in ["collect","over"] and collectable(PLAYER)
	if side!="desktop":
		var sample: Dictionary = ui.hand_sample(side)
		if not sample.get("active",false): return {}
		var palm := inside(sample.get("grip_position",sample.pose.origin))
		if gather and palm.distance_to(FACE)<.55: return {"do":"collect","text":press+" · Collect the darts","point":at(FACE)}
		if palm.distance_to(CADDY)<.3 and _can_take(): return {"do":"take","text":press+" · Take a dart","point":at(CADDY)}
		if palm.distance_to(CHALK)<.4:
			var near := _candidate(ui,true)
			if not near.is_empty(): return {"do":"ask","id":near,"text":"%s · Ask %s to play darts"%[press,title(near)],"point":at(CHALK)}
		return {}
	if gather and HELD.looking_at(ui,at(FACE),.62,2.1): return {"do":"collect","text":press+" · Collect the darts","point":at(FACE)}
	var holding := not _in_hand("desktop").is_empty()
	if HELD.looking_at(ui,at(CADDY),.24,2.4):
		if holding: return {"do":"return","text":press+" · Put the darts back","point":at(CADDY)}
		if _can_take():
			var alone: String = "" if game.is_empty() else str(game.players[0])
			return {"do":"take","text":press+(" · Play darts with "+title(alone) if not alone.is_empty() and alone!=PLAYER else " · Take the darts"),"point":at(CADDY)}
	var friend := _candidate(ui)
	if not friend.is_empty():
		return {"do":"ask","id":friend,"text":"%s · Ask %s to play darts"%[press,title(friend)],"point":_service().actor(friend).global_position+Vector3.UP*.9}
	if holding and ready_for(PLAYER) and _view_spot(ui).is_finite():
		if not _behind_line(ui): return {"do":"","text":"Throw from behind the line","point":at(FACE)}
		return {"do":"aim","text":"Hold to aim, release to throw","point":at(FACE)}
	return {}


func _can_take() -> bool:
	if _flying(): return false
	if game.is_empty(): return true
	if seated(PLAYER)<0: return solo() and phase=="throw"
	return phase=="throw" and turn_of()==PLAYER and not _side_dart(seated(PLAYER),"caddy").is_empty()


func station_hint(ui: Node, side: String) -> Dictionary:
	if aiming>=0. and side=="desktop": return {}
	var offer := _offer(ui,side)
	if offer.is_empty(): return {}
	return {"target":self,"point":offer.point,"text":offer.text}


func station_use(ui: Node, side: String, down: bool) -> bool:
	if not down:
		if side=="desktop": _release_desktop(ui)
		else: _release_hand(ui,side)
		return true
	var offer := _offer(ui,side)
	match str(offer.get("do","")):
		"take":
			if seated(PLAYER)<0 and not join(PLAYER): return false
			_away = 0.
			return _take(side)
		"return":
			leave(PLAYER)
			return true
		"collect": return collect(PLAYER,"desktop" if side=="desktop" else "")
		"ask":
			_ask(offer.id)
			return true
		"aim":
			aiming = 0.
			return true
	return false


## What a pony can find out and choose here through the shared station words.
func station_entries(id: String) -> Array:
	if id==PLAYER or field==null: return []
	var free := open_table() and not _flying()
	return [{"key":"dart_board","kind":"station","point":at(CADDY),"front":at(STAND),
		"facts":{"type":"dart_board","available":free,"state":"free" if free else "in_use"},
		"choices":[{"action":"play","mode":"local","available":free,"allowed":true}]}]


## The game itself is an ordinary step of her day, taken up as soon as she is free to walk.
func station_apply(id: String, key: String, action: String) -> String:
	if id==PLAYER or key!="dart_board" or action!="play" or not open_table() or _flying(): return "unavailable"
	if not is_instance_valid(_runner()) or not _runner().can_inject(id): return "busy"
	_start_soon(id)
	return ""


func _runner() -> Node: return get_tree().get_first_node_in_group("day_runner")


func _start_soon(id: String) -> void:
	for attempt in 12:
		if not await SHUTDOWN.seconds(self,.5): return
		if not is_instance_valid(_runner()) or not open_table(): return
		if _runner().can_inject(id,true) and _runner().inject_now(id,_outing()): return


static func _outing() -> Dictionary:
	return {"action":"pub_darts","handler":"pub_visit","target":"house:pub","phrase":"play darts at the Public House",
		"reason":"for a game","minutes":60.,"hours":1.5,"ai":true}


## An invitation to one pony. Her own day card decides whether she can come.
func _ask(id: String) -> void:
	var s := _service()
	var runner := _runner()
	if not is_instance_valid(runner) or not is_instance_valid(s.actor(id)): return
	var visiting := _step(runner,id)
	asked = id
	_asked_for = 0.
	if visiting.get("handler")=="pub_visit":
		# Her visit goes on under the chat, so she can answer.
		visiting.ai = true
		_tell("You ask %s to play."%title(id))
		return
	if not would(id):
		answer(id,false)
		return
	if s.occupied(id) or not runner.can_inject(id,true) or not runner.inject_now(id,_outing()):
		asked = ""
		_tell(title(id)+" is busy just now.")


static func _step(runner: Node, id: String) -> Dictionary:
	var card: Dictionary = runner.cards.get(id,{})
	if card.is_empty() or card.get("action")==null or card.index>=card.steps.size(): return {}
	return card.steps[card.index]


## She says no when she is cross with him, has asked to be let alone, or is due somewhere. The
## same marks decide the shared words (companions/sessions.gd willing).
func would(id: String) -> bool:
	var s := _service()
	if not is_instance_valid(s) or not is_instance_valid(s.game): return true
	var context: Variant = s.game.get("world_context")
	var bonds: Variant = context.get("player_bonds") if is_instance_valid(context) else null
	if is_instance_valid(bonds) and bonds.has_method("record_for"):
		var record: Dictionary = bonds.record_for(id)
		if bonds.anger(id)>=35. or bonds.now()<float(record.get("cooldowns",{}).get("boundary",0.)): return false
	var runner := _runner()
	var step: Dictionary = _step(runner,id) if is_instance_valid(runner) else {}
	return step.get("handler")=="pub_visit" or not step.get("fixed",false)


## Her answer, from the action that is doing the walking.
func answer(id: String, yes: bool) -> void:
	if asked!=id: return
	if not yes:
		asked = ""
		var step: Dictionary = _step(_runner(),id) if is_instance_valid(_runner()) else {}
		if step.get("handler")=="pub_visit": step.ai = step.get("injected",false)
		_tell(title(id)+" would rather sit this one out.")
	elif join(id): _tell(title(id)+" is up for a game. You throw first.")


# --- Desktop aim --------------------------------------------------------------------------------

func _drunk() -> float:
	var needs: Node = get_tree().get_first_node_in_group("player_needs")
	return clampf(float(needs.get("drunk")),0.,4.) if is_instance_valid(needs) else 0.


## The hand settles over a second, is steadiest for about two, then tires. The dart shows it.
static func sway(time: float, drunk: float) -> Vector2:
	var size := .017+.075*exp(-time*2.6)+.02*maxf(0.,time-3.2)
	size = minf(size,.15)*(1.+drunk*.7)
	return Vector2(sin(time*2.9)+.35*sin(time*7.1+1.),cos(time*2.3)+.35*sin(time*6.3))*size


func _release_desktop(ui: Node) -> void:
	var time := aiming
	aiming = -1.
	if time<TAP or not is_instance_valid(ui) or not is_instance_valid(ui.camera): return
	var d := _in_hand("desktop")
	var spot := _view_spot(ui)
	if d.is_empty() or not ready_for(PLAYER) or not spot.is_finite() or not _behind_line(ui): return
	if not lane_clear(_service(),PLAYER):
		_tell("Wait for the board to clear.")
		return
	spot += sway(time,_drunk())
	var from: Vector3 = d.node.position
	launch(d,from,toss(from,FACE+Vector3(0.,spot.y,spot.x)),[ui.get("player_body")])
	_sound("prop_cast",from)


func _process(delta: float) -> void:
	var s := _service()
	var ui: Variant = s.game.get("inventory") if is_instance_valid(s) and is_instance_valid(s.game) else null
	if not is_instance_valid(ui): return
	var held := false
	var slot := 0
	for d: Dictionary in darts:
		if d.state!="hand": continue
		held = true
		if d.hand!="desktop":
			var sample: Dictionary = ui.hand_sample(d.hand)
			if sample.get("active",false):
				var aim: Transform3D = sample.get("aim",sample.pose)
				var basis := field.global_basis.inverse()*aim.basis.orthonormalized()
				d.node.transform = Transform3D(basis,inside(sample.get("grip_position",sample.pose.origin))-basis.z*.11)
			continue
		if not is_instance_valid(ui.camera): continue
		var eye: Transform3D = field.global_transform.affine_inverse()*ui.camera.global_transform.orthonormalized()
		var place := Vector3(.2+.035*slot,-.2-.012*slot,-.46)
		var way := -eye.basis.z
		if slot==0 and aiming>=0.:
			aiming += delta
			var spot := _view_spot(ui)
			place = Vector3(.075,-.075,-.4)
			if spot.is_finite():
				spot += sway(aiming,_drunk())
				way = FACE+Vector3(0.,spot.y,spot.x)-eye*place
		d.node.transform = Transform3D(pointing(way),eye*place)
		slot += 1
	if not held:
		aiming = -1.
		set_process(false)


# --- Tracked hands ------------------------------------------------------------------------------

func _track(ui: Node, step: float) -> void:
	for side: String in ["left","right"]:
		if _in_hand(side).is_empty():
			_tracks.erase(side)
			continue
		var sample: Dictionary = ui.hand_sample(side)
		if not sample.get("active",false):
			# A lost controller never throws.
			_tracks.erase(side)
			continue
		var trail: Array = _tracks.get_or_add(side,[])
		trail.append([inside(sample.get("grip_position",sample.pose.origin)),step])
		if trail.size()>6: trail.pop_front()


func hand_velocity(side: String) -> Vector3:
	var trail: Array = _tracks.get(side,[])
	if trail.size()<3: return Vector3.ZERO
	var time := 0.
	for i in range(1,trail.size()): time += trail[i][1]
	return (trail[-1][0]-trail[0][0])/maxf(.001,time)


func _release_hand(ui: Node, side: String) -> void:
	var d := _in_hand(side)
	if d.is_empty(): return
	var speed := hand_velocity(side)
	_tracks.erase(side)
	if speed.x<.9 or not ready_for(PLAYER) or not _behind_line(ui) or not lane_clear(_service(),PLAYER):
		d.state = "caddy"
		d.hand = ""
		d.node.transform = d.rest
		return
	var pace := clampf(speed.length()*1.5,HAND_PACE.x,HAND_PACE.y)
	var from: Vector3 = d.node.position
	var way := speed.normalized()
	# Half of the drop is made up for, along the line the hand itself drew.
	var spot := from+way*((FACE.x-from.x)/maxf(.1,way.x))
	var velocity := (way*pace).lerp(toss(from,spot,pace),.5)
	launch(d,from,velocity,[ui.get("player_body")])
	_sound("prop_cast",from)


func _physics_process(delta: float) -> void:
	for d: Dictionary in darts:
		if d.state=="fly": _advance(d,delta)
	if game.is_empty():
		if not _flying(): set_physics_process(false)
		return
	if seated(PLAYER)<0: return
	if not asked.is_empty():
		# An invitation nopony could answer lapses instead of blocking the next one.
		_asked_for += delta
		if _asked_for>25.: answer(asked,false)
	var s := _service()
	var ui: Variant = s.game.get("inventory") if is_instance_valid(s) and is_instance_valid(s.game) else null
	if is_instance_valid(ui) and not ui.get("_desktop"): _track(ui,delta)
	var viewer: Node3D = s.player() if is_instance_valid(s) else null
	if not is_instance_valid(viewer): return
	var here := inside(viewer.global_position)
	var gone := here.distance_to(Vector3(8.2,1.4,-1.6))
	_away = _away+delta if gone>6.5 else 0.
	if gone>14. or _away>FORGOTTEN: leave(PLAYER)


# --- Chalk, sound and company -------------------------------------------------------------------

func _write() -> void:
	if chalk==null: return
	if game.is_empty():
		chalk.text = "301"
		return
	var lines := PackedStringArray(["301",""])
	for i in 2:
		var id: String = game.players[i]
		if id.is_empty(): continue
		lines.append(title(id))
		lines.append("%s%d"%["> " if phase!="over" and game.turn==i and not solo() else "",int(game.left[i])])
	if not _last.is_empty():
		lines.append("")
		lines.append(_last)
	chalk.text = "\n".join(lines)


func _sound(event: String, point: Vector3) -> void:
	if is_inside_tree(): SOUND.play_event(self,event,{"intensity":.8},at(point))


## Ponies close by smile at a fine throw, for a moment.
func _cheer() -> void:
	var s := _service()
	if not is_instance_valid(s) or not is_instance_valid(s.game): return
	var population: Variant = s.game.get("population")
	if not is_instance_valid(population): return
	for id: String in population.live:
		var body := s.actor(id) as Node3D
		if not is_instance_valid(body) or body.get("expressions")==null or body.get("sleeping")==true: continue
		if inside(body.global_position).distance_to(STAND)>4.5: continue
		var key := "darts:%d"%get_instance_id()
		body.expressions.touch(key,.8,.0)
		var who: WeakRef = weakref(body)
		get_tree().create_timer(2.6).timeout.connect(func() -> void:
			var still: Variant = who.get_ref()
			if is_instance_valid(still) and still.get("expressions")!=null: still.expressions.release_touch(key))


## A finished match is something the two of them, and whoever watched, can remember.
func _record(winner: String) -> void:
	var other := partner(winner)
	var s := _service()
	if other.is_empty() or not is_instance_valid(s) or not is_instance_valid(s.game): return
	var memory: Variant = s.game.get("world_context")
	if not is_instance_valid(memory): return
	var seen: Array = []
	for id: String in [winner,other]:
		if id!=PLAYER: seen.append(id)
	var names: Array = []
	for id: String in [winner,other]: names.append("Anon" if id==PLAYER else title(id))
	memory.record("day","%s beat %s at darts, 301, in the Horseville Public House."%names,seen,seen.duplicate(),"","house:pub")
