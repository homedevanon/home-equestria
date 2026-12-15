extends RefCounted
## Quest profile package: small things in the air and behind doors. Each is a few draws, a
## particle system or a light; together they are the part of the frame the eye does not miss.
##   interior_range      house interiors stop drawing past 14 m while the door is shut (was 20 m)
##   lamp_fade_begin     street lamps' own lights fade from 18 m (was 25 m); the lamp glow stays
##   air_motes_scale     a third of the dust motes
##   town_warmth_smokes  two chimney smokes near the player (was 6)
##   town_warmth_pools   16 warm light pools at night (was 40)


static func pins() -> Dictionary:
	return {
		"interior_range": [14.0, "interior_range"],
		"lamp_fade_begin": [18.0, "lamp_reach"],
		"air_motes_scale": [0.35, "ambience"],
		"town_warmth_smokes": [2, "ambience"],
		"town_warmth_pools": [16, "ambience"],
	}
