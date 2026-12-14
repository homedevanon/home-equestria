extends "res://mods/horn_glow/glow.gd"
## Receive the first cast or held spell directly. A reader of an older
## magic script can still use the unmodified always-on glow.

func _ready() -> void:
	if not is_instance_valid(magic) or not magic.has_signal(&"lighting_started"): return
	magic.connect(&"lighting_started", _wake)
	if not magic.is_processing() and _outside <= 0.0: set_process(false)


func _wake() -> void:
	set_process(true)


func glow_from_outside(level: float) -> void:
	super(level)
	if _outside > 0.0 and not is_processing(): _wake()


func _process(delta: float) -> void:
	super(delta)
	if not is_instance_valid(magic) or magic.is_processing() or _outside > 0.0: return
	if is_instance_valid(_shell) and _shell.visible: return
	if is_instance_valid(_hum) and _hum.playing: return
	if magic.has_signal(&"lighting_started") and not is_instance_valid(magic.get("_aura")):
		set_process(false)
