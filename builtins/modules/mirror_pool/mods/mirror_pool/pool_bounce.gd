extends "res://world/characters/hybrid_mare/pinkie_bounce.gd"
## Pinkie's bounce (pinkie_bounce.gd) for her copies from the mirror pool (pool_clones.gd _dress): the
## game's own checks that the pony's id is pinkie_pie before each hop. Every other check is the game's:
## the copy is called pinkie_pie for the length of eligible() and has her own id back straight after.

func eligible() -> bool:
	var identity: Resource = pony.identity if pony != null else null
	if identity == null: return false
	var own := str(identity.id)
	identity.id = "pinkie_pie"
	# Untyped: should super() ever return something other than a bool, a typed local would error here and
	# leave her named pinkie_pie.
	var ok: Variant = super()
	identity.id = own
	return ok == true
