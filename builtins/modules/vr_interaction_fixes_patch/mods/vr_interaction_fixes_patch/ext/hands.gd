extends "res://player/pony_grabber.gd"
## Installed after VR Interaction Fixes 0.1.2. Each base physics step resets
## the off hand and aims the other at the ordinary upright grip. Render updates
## alone leave a gap when two simulation ticks share one rendered frame.
func _physics_step(delta: float) -> void:
	super(delta)
	# The mod loader chains this onto the carry extension at runtime. A
	# standalone load sees only the ordinary grabber, without that API.
	if is_processing() and is_instance_valid(_anon) and has_method(&"wheel_cradled") and call(&"wheel_cradled") != null:
		# Reuse the author's support and tracking checks. This presentation
		# callback does not advance the carry motor or claim either hand.
		call(&"_process", 0.)
