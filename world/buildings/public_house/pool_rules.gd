extends RefCounted
## Eight-ball without a scene: the balls themselves (metres on the cloth, x along the table, y
## across it, middle at zero) and the rules that read what they did. A shot is only ever the cue's
## touch on the cue ball. What is hit, what drops and whose turn it is all follow from the roll.
const R := .032
const HALF := Vector2(1.2,.6)
## Where the cue ball starts and may be put for the break.
const STRING := -.6
const SPOT := Vector2(.601,0.)
const POCKETS: Array[Vector3] = [Vector3(-1.227,-.627,.079),Vector3(1.227,-.627,.079),Vector3(-1.227,.627,.079),Vector3(1.227,.627,.079),Vector3(0.,-.647,.082),Vector3(0.,.647,.082)]
const GRAVITY := 9.81
const SLIDE := .2
const ROLL := .012
const SPIN := .044
const BOUNCE := .78
const GRIP := .14
const KISS := .95
const STEP := 1./240.
## The tip slips off beyond this share of the radius.
const MISCUE := .52
const FASTEST := 7.
const STILL := .004
static var _walls: Array[PackedVector2Array] = []


## The cushions between the pockets and the short jaws that lead into them.
static func walls() -> Array[PackedVector2Array]:
	if not _walls.is_empty(): return _walls
	for x: float in [-1.,1.]:
		for y: float in [-1.,1.]:
			var s := Vector2(x,y)
			_walls.append(PackedVector2Array([Vector2(.084,.6)*s,Vector2(1.094,.6)*s]))
			_walls.append(PackedVector2Array([Vector2(1.094,.6)*s,Vector2(1.165,.68)*s]))
			_walls.append(PackedVector2Array([Vector2(1.2,.494)*s,Vector2(1.28,.565)*s]))
			_walls.append(PackedVector2Array([Vector2(.084,.6)*s,Vector2(.081,.66)*s]))
		_walls.append(PackedVector2Array([Vector2(1.2*x,-.494),Vector2(1.2*x,.494)]))
	return _walls


## Fifteen in a triangle on the spot, the eight in its middle. `rack` may give the places by number.
static func racked(rack: Array = []) -> Array[Dictionary]:
	var balls: Array[Dictionary] = []
	var order := [1,4,10,11,8,6,2,9,5,13,14,7,12,3,15]
	var places: Array[Vector2] = [Vector2(STRING,0.)]
	places.resize(16)
	var i := 0
	for row in 5:
		for k in row+1:
			places[order[i]] = SPOT+Vector2(row*.0562,(k-row*.5)*.0649)
			i += 1
	for n in 16: balls.append({"n":n,"p":rack[n] if rack.size()==16 else places[n],"v":Vector2.ZERO,"w":Vector3.ZERO,"in":false})
	return balls


static func fresh(first: String, second := "", rack: Array = []) -> Dictionary:
	return {"players":[first,second],"turn":0,"groups":["",""],"phase":"break","in_hand":true,"winner":-1,"balls":racked(rack),
		"rack":rack,"shot":{},"said":"","rest":0.}


static func kind(n: int) -> String: return "cue" if n==0 else "eight" if n==8 else "solids" if n<8 else "stripes"
static func solo(game: Dictionary) -> bool: return "" in game.players
static func rolling(game: Dictionary) -> bool: return game.phase=="rolling"
static func left(game: Dictionary, side: int) -> int:
	return game.balls.filter(func(b: Dictionary) -> bool: return not b.in and kind(b.n)==game.groups[side]).size() if not str(game.groups[side]).is_empty() else 7


## What this side may touch first.
static func legal(game: Dictionary, n: int, side: int = -1) -> bool:
	if side<0: side = game.turn
	if n==0 or game.balls[n].in: return false
	var mine := str(game.groups[side])
	if mine.is_empty(): return n!=8
	return kind(n)==mine or (n==8 and left(game,side)==0)


# --- Putting the cue ball down --------------------------------------------------------------------

static func fits(game: Dictionary, at: Vector2) -> bool:
	if not at.is_finite() or absf(at.x)>HALF.x-R or absf(at.y)>HALF.y-R: return false
	if game.phase=="break" and at.x>STRING+.001: return false
	return game.balls.all(func(b: Dictionary) -> bool: return b.n==0 or b.in or b.p.distance_to(at)>=R*2.+.0005)


static func place(game: Dictionary, at: Vector2) -> bool:
	if not game.in_hand or game.phase not in ["break","aim"] or not fits(game,at): return false
	game.balls[0].p = at
	game.balls[0].in = false
	return true


static func _free_spot(game: Dictionary, wanted: Vector2) -> Vector2:
	for i in 60:
		for way: float in ([1.,-1.] if i>0 else [1.]):
			var at := wanted+Vector2(way*i*.02,0.)
			if absf(at.x)<=HALF.x-R and game.balls.all(func(b: Dictionary) -> bool: return b.in or b.p.distance_to(at)>=R*2.+.0005 or b.p==wanted and b.in): return at
	return wanted


# --- The cue --------------------------------------------------------------------------------------

## `way` along the cloth, `speed` of the cue (m/s), `touch` on the ball's face (right, up; 1 is the
## edge). Returns "" or why nothing was struck.
static func strike(game: Dictionary, way: Vector2, speed: float, touch := Vector2.ZERO) -> String:
	if game.phase not in ["break","aim"]: return "wait"
	if game.balls[0].in or not way.is_finite() or way.length()<.0001 or not is_finite(speed) or speed<=.02 or not touch.is_finite(): return "nothing"
	if game.in_hand and not fits(game,game.balls[0].p): return "place"
	var cue: Dictionary = game.balls[0]
	way = way.normalized()
	speed = minf(speed,FASTEST)
	var slipped := touch.length()>MISCUE
	if slipped:
		# The tip skids off the side of the ball: little speed, and not where it was meant to go.
		way = way.rotated(signf(touch.x if touch.x!=0. else 1.)*.35)
		speed *= .25
		touch = touch.normalized()*.2
	var gain := 1.75/(1.+.17/.54+2.5*touch.length_squared())
	cue.v = way*speed*gain
	# Height gives follow or draw, the side gives English. Two fifths up is a natural roll.
	var roll: float = 2.5*cue.v.length()*touch.y/R
	cue.w = Vector3(way.y*roll,2.5*cue.v.length()*touch.x/R,-way.x*roll)
	game.shot = {"by":game.turn,"was":game.phase,"first":-1,"rails":{},"after":0,"sunk":[],"miscue":slipped,"time":0.}
	game.phase = "rolling"
	game.in_hand = false
	game.rest = 0.
	return ""


# --- The roll -------------------------------------------------------------------------------------

## Advances the balls. True on the step the table comes to rest, with the shot already judged.
static func advance(game: Dictionary, delta: float, heard: Array = []) -> bool:
	if game.phase!="rolling" or delta<=0. or not is_finite(delta): return false
	game.rest += minf(delta,.25)
	while game.rest>=STEP:
		game.rest -= STEP
		game.shot.time += STEP
		if not _move(game,heard) or game.shot.time>40.:
			for b: Dictionary in game.balls: _stop(b)
			_judge(game)
			return true
	return false


static func _stop(b: Dictionary) -> void:
	b.v = Vector2.ZERO
	b.w = Vector3.ZERO


static func _move(game: Dictionary, heard: Array) -> bool:
	var live: Array[Dictionary] = []
	var top := 0.
	for b: Dictionary in game.balls:
		if b.in: continue
		live.append(b)
		top = maxf(top,b.v.length())
	var parts := maxi(1,ceili(top*STEP/(R*.2)))
	var dt := STEP/parts
	for part in parts:
		for b: Dictionary in live:
			if b.v!=Vector2.ZERO: b.p += b.v*dt
		for i in live.size():
			for j in range(i+1,live.size()):
				if live[i].v!=Vector2.ZERO or live[j].v!=Vector2.ZERO: _kiss(game,live[i],live[j],heard)
		for b: Dictionary in live:
			if b.v==Vector2.ZERO or b.in: continue
			if absf(b.p.x)>HALF.x-R-.001 or absf(b.p.y)>HALF.y-R-.001:
				_drop(game,b,heard)
				if not b.in: _cushion(game,b,heard)
	var moving := false
	for b: Dictionary in live:
		if b.in: continue
		_cloth(b,STEP)
		moving = moving or b.v!=Vector2.ZERO
	return moving


## Friction with the cloth: a ball slides until its spin matches its speed, then rolls to a stop.
static func _cloth(b: Dictionary, dt: float) -> void:
	b.w.y = move_toward(b.w.y,0.,SPIN*2.5*GRAVITY/R*dt)
	if b.v==Vector2.ZERO and Vector2(b.w.x,b.w.z).length()*R<STILL:
		b.w = Vector3(0.,b.w.y,0.)
		return
	var slip := Vector2(b.v.x+R*b.w.z,b.v.y-R*b.w.x)
	var ease := 3.5*SLIDE*GRAVITY*dt
	if slip.length()>ease:
		var push := -slip.normalized()*SLIDE*GRAVITY*dt
		b.v += push
		b.w.x -= 2.5*push.y/R
		b.w.z += 2.5*push.x/R
		return
	b.v -= slip*(2./7.)
	b.v = b.v.move_toward(Vector2.ZERO,ROLL*GRAVITY*dt)
	if b.v.length()<STILL: b.v = Vector2.ZERO
	b.w.x = b.v.y/R
	b.w.z = -b.v.x/R


static func _kiss(game: Dictionary, a: Dictionary, b: Dictionary, heard: Array) -> void:
	var line: Vector2 = b.p-a.p
	var gap := line.length()
	if gap>=R*2. or gap<.000001: return
	line /= gap
	a.p -= line*(R*2.-gap)*.5
	b.p += line*(R*2.-gap)*.5
	var closing: float = (a.v-b.v).dot(line)
	if closing<=0.: return
	var push := line*closing*(1.+KISS)*.5
	a.v -= push
	b.v += push
	if closing>.03: heard.append({"what":"kiss","at":(a.p+b.p)*.5,"force":closing})
	var shot: Dictionary = game.shot
	if shot.first<0 and (a.n==0 or b.n==0): shot.first = b.n if a.n==0 else a.n


static func _cushion(game: Dictionary, b: Dictionary, heard: Array) -> void:
	for wall: PackedVector2Array in walls():
		var near := Geometry2D.get_closest_point_to_segment(b.p,wall[0],wall[1])
		var away: Vector2 = b.p-near
		var gap := away.length()
		if gap>=R or gap<.000001: continue
		away /= gap
		b.p = near+away*R
		var into: float = -b.v.dot(away)
		if into<=0.: continue
		var along := Vector2(-away.y,away.x)
		# English bites on the rubber: the ball's own turning changes how it leaves.
		var slip: float = b.v.dot(along)-R*b.w.y
		var bite := clampf(-slip*2./7.,-GRIP*(1.+BOUNCE)*into,GRIP*(1.+BOUNCE)*into)
		b.v += away*into*(1.+BOUNCE)+along*bite
		b.w.y -= 2.5*bite/R
		if into>.03: heard.append({"what":"rail","at":near,"force":into})
		var shot: Dictionary = game.shot
		shot.rails[b.n] = true
		if shot.first>=0: shot.after += 1


static func _drop(game: Dictionary, b: Dictionary, heard: Array) -> void:
	for hole: Vector3 in POCKETS:
		if b.p.distance_to(Vector2(hole.x,hole.y))>=hole.z: continue
		b.in = true
		heard.append({"what":"drop","n":b.n,"at":Vector2(hole.x,hole.y),"force":b.v.length()})
		_stop(b)
		b.p = Vector2(hole.x,hole.y)
		game.shot.sunk.append(b.n)
		return


# --- What it was worth ----------------------------------------------------------------------------

## The one place that changes whose turn it is. `said` is the reason in a few words.
static func _judge(game: Dictionary) -> void:
	var shot: Dictionary = game.shot
	var side: int = shot.by
	var balls: Array = game.balls
	var sunk: Array = shot.sunk
	var scratch: bool = 0 in sunk
	var mine := str(game.groups[side])
	game.phase = "aim"
	var foul := ""
	if scratch: foul = "The cue ball went down."
	elif shot.first<0: foul = "No ball was touched."
	elif shot.was=="break":
		if sunk.is_empty() and shot.rails.keys().filter(func(n: int) -> bool: return n!=0).size()<4: foul = "The break was too soft."
	elif mine.is_empty() and shot.first==8: foul = "The eight was touched first."
	elif not mine.is_empty() and kind(shot.first)!=mine and not (shot.first==8 and _cleared_before(game,side)): foul = "The wrong ball was touched first."
	elif sunk.is_empty() and shot.after==0: foul = "Nothing reached a cushion."
	if 8 in sunk:
		if shot.was=="break":
			balls[8].p = _free_spot(game,SPOT)
			balls[8].in = false
		elif solo(game):
			game.phase = "over"
			game.winner = side if foul.is_empty() and _cleared_before(game,side) else -1
			game.said = "The eight is down."
			return
		else:
			var won: bool = foul.is_empty() and _cleared_before(game,side)
			game.phase = "over"
			game.winner = side if won else 1-side
			game.said = "The eight is down." if won else "The eight went down too soon." if foul.is_empty() else foul+" The eight is down."
			return
	if not foul.is_empty():
		game.said = foul
		game.in_hand = true
		if scratch:
			balls[0].in = false
			balls[0].p = _free_spot(game,Vector2(STRING,0.))
		_pass(game)
		return
	var good: Array = sunk.filter(func(n: int) -> bool: return n not in [0,8])
	if mine.is_empty() and shot.was!="break" and not good.is_empty():
		mine = kind(good[0])
		game.groups[side] = mine
		game.groups[1-side] = "stripes" if mine=="solids" else "solids"
		game.said = "%s it is."%mine.capitalize()
	else: game.said = ""
	var again: bool = not good.is_empty() if shot.was=="break" else good.any(func(n: int) -> bool: return kind(n)==mine)
	if not again: _pass(game)


## Her group was already gone when she played this shot.
static func _cleared_before(game: Dictionary, side: int) -> bool:
	var mine := str(game.groups[side])
	if mine.is_empty(): return false
	return left(game,side)==0 and not game.shot.sunk.any(func(n: int) -> bool: return kind(n)==mine)


static func _pass(game: Dictionary) -> void:
	if not solo(game): game.turn = 1-int(game.turn)


## One of them goes. The other keeps the table as it lies and plays on alone.
static func quit(game: Dictionary, side: int) -> void:
	var was: String = game.phase
	game.players[side] = ""
	if game.players[1-side]=="":
		game.phase = "over"
		game.winner = -1
		return
	if was=="over": return
	game.turn = 1-side
	if was=="rolling": game.shot.by = 1-side


# --- A pony's eye ---------------------------------------------------------------------------------

## Her best honest shot: the ball that is nearest to a straight line into a pocket with nothing in
## the way. {} never happens while a legal ball is on the table; without a pot she plays safe.
static func choose(game: Dictionary) -> Dictionary:
	var from: Vector2 = game.balls[0].p
	if game.phase=="break": return {"way":(SPOT-from).normalized(),"speed":5.2,"ball":1,"pocket":-1,"worth":0.}
	var best := {}
	var soft := {}
	for b: Dictionary in game.balls:
		if not legal(game,b.n): continue
		if _open(game,from,b.p,[0,b.n]) and (soft.is_empty() or from.distance_to(b.p)<soft.gap):
			soft = {"way":(b.p-from).normalized(),"speed":1.9,"ball":b.n,"pocket":-1,"worth":0.,"gap":from.distance_to(b.p)}
		for i in POCKETS.size():
			var hole := _mouth(i)
			var in_line: Vector2 = (hole-b.p).normalized()
			var ghost: Vector2 = b.p-in_line*R*2.
			var way := (ghost-from).normalized()
			var cut := way.dot(in_line)
			if cut<.32 or absf(ghost.x)>HALF.x-R or absf(ghost.y)>HALF.y-R: continue
			# A side pocket takes nothing that runs along the rail.
			if i>3 and absf(in_line.y)<.62: continue
			if not _open(game,from,ghost,[0,b.n]) or not _open(game,b.p,hole,[0,b.n]): continue
			var far: float = from.distance_to(ghost)+b.p.distance_to(hole)*1.4
			var worth := cut*cut/(.5+far)
			if best.is_empty() or worth>best.worth:
				best = {"way":way,"speed":clampf(.95+.62*(b.p.distance_to(hole)/cut+from.distance_to(ghost)*.35),1.1,4.4),"ball":b.n,"pocket":i,"worth":worth}
	if not best.is_empty(): return best
	if not soft.is_empty(): return soft
	# Everything is hidden: she goes for the nearest of hers and hopes.
	for b: Dictionary in game.balls:
		if legal(game,b.n) and (best.is_empty() or from.distance_to(b.p)<best.gap): best = {"way":(b.p-from).normalized(),"speed":2.4,"ball":b.n,"pocket":-1,"worth":0.,"gap":from.distance_to(b.p)}
	return best if not best.is_empty() else {"way":Vector2.RIGHT,"speed":1.5,"ball":-1,"pocket":-1,"worth":0.}


## A ball into a corner is played at the opening, not at the middle of the hole.
static func _mouth(i: int) -> Vector2:
	var hole := Vector2(POCKETS[i].x,POCKETS[i].y)
	return hole*Vector2(.975,.95) if i<4 else hole*Vector2(1.,.96)


static func _open(game: Dictionary, a: Vector2, b: Vector2, but: Array) -> bool:
	for other: Dictionary in game.balls:
		if other.in or other.n in but: continue
		if Geometry2D.get_closest_point_to_segment(other.p,a,b).distance_to(other.p)<R*1.98: return false
	return true


## Where she puts the cue ball when it is in her hoof.
static func choose_place(game: Dictionary) -> Vector2:
	if game.phase=="break": return Vector2(STRING,.08) if fits(game,Vector2(STRING,.08)) else game.balls[0].p
	var kept: Vector2 = game.balls[0].p
	var best := kept
	var top := -1.
	for x in range(-7,8):
		for y in range(-3,4):
			var at := Vector2(x*.15,y*.165)
			if not fits(game,at): continue
			game.balls[0].p = at
			var worth: float = choose(game).worth
			if worth>top:
				top = worth
				best = at
	game.balls[0].p = kept
	return best
