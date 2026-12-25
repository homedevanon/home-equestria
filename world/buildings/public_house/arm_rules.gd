extends RefCounted
## One arm-wrestling bout, without a scene. You push while a button is held. A push costs wind, and
## costs far more against somepony who is heaving; an arm that rests is locked, gives ground slowly
## and gets its wind back. She gathers herself, heaves, then has to breathe, and shows all three, so
## the whole game is when to push and when to let go. Hammering the button is worse than holding it:
## every fresh push has to build up again. `lean` runs from -1 (she has you down) to 1.
const RATE := .62
const COST := .2
const AGAINST := .22
const REST := .26
const START := .06
const RAMP := 4.5
const LOCKED := .34
const LIMIT := 60.
const SETTLE := 1.8
## What a pony does with her side: how hard she leans in, and for how long.
const EFFORT := {"gather":.5,"heave":1.,"breathe":.12}
const SPAN := {"gather":Vector2(.8,1.4),"heave":Vector2(1.5,2.3),"breathe":Vector2(1.5,2.4)}
const NEXT := {"gather":"heave","heave":"breathe","breathe":"gather"}
const KNOWN := {"big_mcintosh":1.3,"applesack":1.22,"flustershy":.78}


## Her strength is her own and does not change to suit the player.
static func strength(id: String) -> float:
	return float(KNOWN.get(id,.86+.28*float(rand_from_seed(hash("arm/"+id))[0]%1000)/999.))


static func fresh(id: String, seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return {"id":id,"strength":strength(id),"state":"settle","wait":SETTLE,"lean":0.,"time":0.,"push":0.,"wind":1.,
		"her_push":0.,"her_wind":1.,"mood":"gather","left":rng.randf_range(1.,1.6),"held":false,"result":"","rng":rng}


## Advances the bout. True on the step that ends it.
static func step(bout: Dictionary, held: bool, delta: float) -> bool:
	if bout.state=="over" or delta<=0. or not is_finite(delta): return false
	# A long frame is several short ones, so a stutter decides nothing.
	var left := minf(delta,.25)
	while left>0.:
		var part := minf(left,1./60.)
		left -= part
		if _tick(bout,held,part): return true
	return false


static func _tick(bout: Dictionary, held: bool, delta: float) -> bool:
	if bout.state=="settle":
		bout.wait -= delta
		bout.held = held
		if bout.wait<=0.: bout.state = "on"
		return false
	if held and not bout.held: bout.wind = maxf(0.,bout.wind-START)
	bout.held = held
	bout.left -= delta
	if bout.left<=0.:
		bout.mood = NEXT[bout.mood]
		var span: Vector2 = SPAN[bout.mood]
		bout.left = bout.rng.randf_range(span.x,span.y)
	bout.push = move_toward(bout.push,1. if held else 0.,RAMP*delta)
	bout.her_push = move_toward(bout.her_push,float(EFFORT[bout.mood]),3.*delta)
	bout.wind = clampf(bout.wind+delta*(-(COST+(AGAINST if bout.mood=="heave" else 0.)) if held else REST),0.,1.)
	bout.her_wind = clampf(bout.her_wind+delta*(.16 if bout.mood=="breathe" else -.11 if bout.mood=="heave" else -.05),.25,1.)
	var mine: float = bout.push*(.3+.7*bout.wind)
	var hers: float = bout.her_push*bout.strength*(.45+.55*bout.her_wind)*(LOCKED if bout.push<.3 else 1.)
	bout.lean = clampf(bout.lean+RATE*(mine-hers)*delta,-1.,1.)
	bout.time += delta
	if bout.lean>=1.: return finish(bout,"player")
	if bout.lean<=-1.: return finish(bout,"pony")
	if bout.time>=LIMIT: return finish(bout,"draw")
	return false


## "player", "pony", "draw", or "stopped" when either of them let go.
static func finish(bout: Dictionary, result: String) -> bool:
	if bout.state=="over": return false
	bout.state = "over"
	bout.result = result
	bout.held = false
	return true
