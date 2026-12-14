extends "res://world/life/player_sleep.gd"
## Story Summary's bedtime steps, run before the game's own sleep flow.
##
## Going to bed (sleep()): today's open conversations close, Luna learns from
## the sleeping ponies, her notes on Anon are queued, and the review window
## shows today's events. Only then does the game's wake-time picker appear, so
## the review cannot be skipped by backing out of sleep.
## Any night (_pass_night(), including naps and fainting): Luna's dream clock
## learns the bed and wake times. Names are prefixed ss_ for the extension chain.

var _ss_busy := false


func sleep() -> void:
	if sleeping or picking or game == null or _ss_busy:
		return
	var dream: Node = get_tree().get_first_node_in_group("luna_dream")
	if dream != null and bool(dream.get("active")):
		return
	var mod := _ss_mod()
	if mod != null and mod.has_method("before_sleep"):
		_ss_busy = true
		var body: Node = game.player.get_node("Body") if bool(game.get("xr_active")) else game.player
		var was_locked := bool(body.get("controls_locked")) if is_instance_valid(body) else false
		if is_instance_valid(body) and "controls_locked" in body:
			body.controls_locked = true
		await mod.before_sleep()
		if is_instance_valid(body) and "controls_locked" in body:
			body.controls_locked = was_locked
		_ss_busy = false
		if not is_inside_tree():
			return
	await super.sleep()


func _pass_night(target: Array, message: String, in_bed: bool, luna: = false, cover: Node = null) -> void:
	var mod := _ss_mod()
	if mod != null and mod.has_method("on_pass_night"):
		mod.on_pass_night(target, in_bed, luna)
	await super._pass_night(target, message, in_bed, luna, cover)


func _ss_mod() -> Node:
	return get_tree().get_first_node_in_group("story_summary_mod") if is_inside_tree() else null
