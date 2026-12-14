extends "res://player/xr_grounded_body.gd"

# Menu direction is local to the wheel. Leave gravity, head tracking and the
# game's shared controls_locked flag under the ownership of the player rig.
func _on_thruster(value: Vector2) -> void:
	super(Vector2.ZERO if has_meta("vr_action_wheel_open") else value)

func _process_turn(delta: float, cam: XRCamera3D) -> void:
	if not has_meta("vr_action_wheel_open"):
		super(delta, cam)
