extends Node
## "Your size": the player's pony drawn at a factor on the game's Pony size preset, through the game's own
## set_body_scale on the player's pony (world/characters/locomotion/pony_locomotion.gd: model, collision capsule,
## gait calibration), with the view's eye height and the rig's capsule kept with it as the game keeps them for the preset
## (player/pony_form.gd _on_setting_changed "ponies/size": eye height, then _resize_rig_capsule, which the hinged doors
## and the seat exits read). The game draws its adult stallions at the preset times world/game.gd STALLION_SIZE
## (pony_scale_for) but the player's pony at the preset alone (pony_form.gd _pony_scale), so a stallion player comes out
## mare-sized; the setting's "stallion" step is that factor, read from the game. Adults only (the game's own factor
## leaves foals out). Checked twice a second: the game puts the preset back when the player changes it, and this puts
## the factor on again. Taken off (the preset alone) when the mod is switched off or the form goes.

const PONY_FORM := preload("res://player/pony_form.gd")
const PLAYER_FORM := preload("res://world/life/player_form.gd")
const CHECK_SECONDS := 0.5
## world/game.gd STALLION_SIZE when the game's script does not say (1.2 in the game's 0.3.2 to 0.3.3.5).
const STALLION_FALLBACK := 1.2
## The setting's top step: at least this, and never below the stallion step.
const CAP := 1.25

var game: Node
var form: Node
var settings: Object
## The factor on now, and the scale the body took from the last write (for tests and debugging too).
var factor := 1.0
var applied := 0.0
## The scale last written. A young pony's body takes only the game's share of it (hybrid_mare.gd FILLY_SCALE), so a
## check compares the body with what that write gave, not with what it asked.
var _asked := 0.0
var _wait := 0.0


func _ready() -> void:
	process_priority = -11
	_apply()


## The game's own stallion factor (world/game.gd STALLION_SIZE), read from its script.
static func stallion_factor(world: Node) -> float:
	var script: Variant = world.get_script() if is_instance_valid(world) else null
	if script is Script:
		var value: Variant = (script as Script).get_script_constant_map().get("STALLION_SIZE")
		if value is float or value is int: return float(value)
	return STALLION_FALLBACK


## The factor the setting asks for (1 for a foal, or with no setting).
func wanted() -> float:
	if settings == null or not is_instance_valid(form): return 1.0
	var chosen: Variant = form.get("form")
	if chosen is Dictionary and PLAYER_FORM.is_young(chosen): return 1.0
	var step := str(settings.call("get_value", "your_size"))
	var notch := stallion_factor(game)
	if step == "stallion": return notch
	if step == "1.25": return maxf(CAP, notch)
	return clampf(step.to_float(), 1.0, maxf(CAP, notch))


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0: return
	_wait = CHECK_SECONDS
	_apply()


func _apply(want_factor := -1.0) -> void:
	if not is_instance_valid(form): return
	var avatar: Variant = form.get("avatar")
	if not (avatar is Node3D) or not is_instance_valid(avatar) or not (avatar as Node).has_method("set_body_scale"): return
	factor = wanted() if want_factor < 0.0 else want_factor
	var want := PONY_FORM._pony_scale() * factor
	var now := float((avatar as Node).get("body_scale"))
	if is_equal_approx(now, want) or now <= 0.0 or (is_equal_approx(want, _asked) and is_equal_approx(now, applied)):
		applied = now
		return
	(avatar as Node).call("set_body_scale", want)
	_asked = want
	applied = float((avatar as Node).get("body_scale"))
	# The view's standing eye height goes with the body (the game learns it from her head afterwards), then the rig's
	# capsule from it, as the game does for its own size setting.
	var eye: Variant = form.get("_eye_height")
	if eye is float and now > 0.0: form.set("_eye_height", float(eye) * applied / now)
	if form.has_method("_resize_rig_capsule"): form.call("_resize_rig_capsule")
	print("[pony_player_interactions] your size: %.3f (factor %.3f on the game's %.3f)" % [applied, factor, PONY_FORM._pony_scale()])


func _exit_tree() -> void:
	_apply(1.0)
