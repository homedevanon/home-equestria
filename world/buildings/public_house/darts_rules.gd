extends RefCounted
## The board's measured rings and the 301 count, without a scene. A throw is scored from the
## point its flight reached on the face: x to the thrower's right, y up, metres from the centre.
const ORDER := [20,1,18,4,13,6,10,15,2,17,3,19,7,16,8,11,14,9,12,5]
const BULL := .017
const OUTER := .035
const TREBLE := Vector2(.195,.214)
const DOUBLE := Vector2(.317,.335)
const FACE := .456
const START := 301
const DARTS := 3


static func score(at: Vector2) -> Dictionary:
	var gap := at.length()
	if not is_finite(gap) or gap > DOUBLE.y: return {"points":0,"number":0,"ring":"miss"}
	if gap <= BULL: return {"points":50,"number":25,"ring":"bull"}
	if gap <= OUTER: return {"points":25,"number":25,"ring":"outer"}
	var number: int = ORDER[posmod(roundi(atan2(at.x,at.y)/(TAU/20.)),20)]
	var ring := "single"
	if gap >= TREBLE.x and gap <= TREBLE.y: ring = "treble"
	elif gap >= DOUBLE.x: ring = "double"
	return {"points":number*({"single":1,"double":2,"treble":3}[ring] as int),"number":number,"ring":ring}


## The middle of a bed, for a pony choosing where to aim.
static func aim(number: int, ring: String) -> Vector2:
	if number == 25: return Vector2.ZERO
	var slot := ORDER.find(number)
	if slot < 0: return Vector2.ZERO
	var reach: float = {"treble":(TREBLE.x+TREBLE.y)*.5,"double":(DOUBLE.x+DOUBLE.y)*.5}.get(ring,.265)
	return Vector2(sin(slot*TAU/20.),cos(slot*TAU/20.))*reach


static func called(hit: Dictionary) -> String:
	match hit.ring:
		"miss": return "Miss"
		"bull": return "Bullseye"
		"outer": return "Outer bull"
		"single": return str(hit.number)
	return "%s %d"%[str(hit.ring).capitalize(),hit.number]


static func fresh(first: String, second: String) -> Dictionary:
	return {"players":[first,second],"left":[START,START],"turn":0,"opened":START,"thrown":0,"winner":""}


## One landed dart. "next" and "bust" end the turn, "won" ends the game.
static func land(game: Dictionary, points: int) -> String:
	if not str(game.winner).is_empty(): return "over"
	var side: int = game.turn
	var left: int = int(game.left[side])-points
	game.thrown += 1
	if left < 0:
		game.left[side] = game.opened
		return "bust"
	game.left[side] = left
	if left == 0:
		game.winner = game.players[side]
		return "won"
	return "next" if game.thrown >= DARTS else "again"


static func pass_turn(game: Dictionary) -> void:
	game.turn = 1-int(game.turn)
	game.opened = game.left[game.turn]
	game.thrown = 0


## Any single finishes, so a low count aims at exactly what is left.
static func choose(left: int, bold: bool) -> Vector2:
	if left <= 20: return aim(left,"single")
	if left == 50: return Vector2.ZERO
	if left <= 40 and left%2 == 0: return aim(left/2,"double")
	if left < 60: return aim(clampi(left-20,1,20),"single")
	return aim(20 if bold else 19,"treble" if bold else "single")
