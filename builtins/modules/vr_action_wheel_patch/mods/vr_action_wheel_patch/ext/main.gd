extends "res://mods/vr_action_wheel/main.gd"
## Preserve the original mod's input thresholds, extension filter, movement
## ownership, cancel-on-tracking-loss path and quick slot transactions.
func toggle() -> void:
	super()
	if not is_instance_valid(wheel): return
	# Keep the same angular size. Supersample the thin ring and lettering,
	# only when the clock, stick selection, page or inventory changes.
	viewport.size_2d_override = FACE.CANVAS
	viewport.size_2d_override_stretch = true
	viewport.size = FACE.CANVAS * 3 / 2
	wheel.pixel_size *= 2./3.
	wheel.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	wheel.double_sided = false
	_refresh()

func _highlight(index: int) -> void:
	var changed := is_instance_valid(face) and face.selected!=index
	super(index)
	if not changed or keyboard_mode or not is_instance_valid(game): return
	var hand := game.inventory.controllers.get("left") as XRController3D
	if hand!=null and hand.get_is_active() and hand.get_has_tracking_data():
		hand.trigger_haptic_pulse("haptic",0.,.13,.025,0.)
