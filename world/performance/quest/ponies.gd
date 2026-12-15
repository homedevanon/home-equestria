extends RefCounted
## Quest profile package: residents. The reach (150 m) and the cap (24) are in
## world/population/pony_population.gd and autoload/settings.gd; this is the crowd tier pin.
##
## crowd_near_distance: the headset rule was 30 m for the NEAR tier (clip animation with a live
## head). 18 m keeps everyone the player can talk to or touch on that tier; the HERO tier (4 m,
## full solver, hooves on the ground, boops) is not changed.


static func pins() -> Dictionary:
	return {
		"crowd_near_distance": [18.0, "crowd_near"],
	}
