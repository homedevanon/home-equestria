extends "res://mods/princess_teleport/main.gd"
## devanon patch 1.0.2 for Princess Teleport 1.2.0 (modChad; 1.0.0 and 1.0.1 were for 1.0.0 and 1.1.0, same
## fixes; 1.1.0 added that Anon must ask or say yes, or be in danger; 1.2.0 added Russian asking and
## consent words; both kept the rest). The author's pack is unchanged: this
## extends its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd) and loads only
## with exactly 1.2.0.
## - Debug mode only (dev 2026-11-08, D-36): with the developer tools off (world/dev_tools.gd) it
##   hooks nothing and every trip is walked. Checked once a second; switching debug mode on works
##   at once.
## - Who may go: 1.0.0 looked only at distance. A pony Anon is holding, a pony sitting or lying
##   (she must be standing, or getting up, when she accepts, and standing when the flash comes), a
##   pony an encounter has reserved, and an Anon who is seated, locked in place or riding in the
##   balloon all walk instead.
## - Never stranded: 1.0.0 hid her, moved Anon, and when the console could not bring her beside him
##   ("no safe clear floor", navigation not ready, no console) put her down at Anon's side with no
##   floor, navigation or residence check, and left her hidden when a wait was cut short. Now she
##   is only ever placed by the console's own safe spawn (floor support, navigation service and
##   residence moved with her); when that refuses, she stays where she stood, visible, and walks
##   the trip. Without a console she is not teleported at all.
## - Waits end at shutdown (world/shutdown_waits.gd), as the game's own coroutines do.

const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const DEV_TOOLS := preload("res://world/dev_tools.gd")
## Seconds she may take to finish getting up once the flash is due.
const STAND_WAIT := 3.0
## Tests: -1 follows debug mode, 0 forces it off, 1 forces it on.
var debug_override := -1
var _patch_gate := false
var _patch_gate_in := 0.0


## True while trips may become teleports (debug mode, D-36).
func allowed() -> bool:
	if debug_override >= 0: return debug_override == 1
	return DEV_TOOLS.enabled()


func _physics_process(delta: float) -> void:
	_patch_gate_in -= delta
	if _patch_gate_in <= 0.0:
		_patch_gate_in = 1.0
		_patch_gate = allowed()
		if not _patch_gate: _patch_unhook()
	if _patch_gate: super(delta)


func _patch_unhook() -> void:
	for executor: Variant in _hooked.keys():
		if is_instance_valid(executor):
			var bound := _on_outcome.bind(executor)
			if executor.outcome.is_connected(bound): executor.outcome.disconnect(bound)
	_hooked.clear()


## Why she and Anon cannot go together now ("" when they can). `strict`: she must be standing
## already, not only getting up.
func refusal(actor: Node3D, anon: Node3D, strict := false) -> String:
	if not is_instance_valid(actor) or not is_instance_valid(anon): return "gone"
	if actor.get("_held") == true: return "Anon is holding her"
	if actor.has_method("posture_status"):
		var status: Dictionary = actor.call("posture_status")
		if str(status.get("requested", "stand")) != "stand": return "she is sitting or lying"
		if strict and (str(status.get("kind", "stand")) != "stand" or not bool(status.get("settled", true))): return "she is still getting up"
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null and not str(nav.get("reserved_by")).is_empty(): return "an encounter needs her"
	var seat: Variant = anon.get("seat")
	if seat is Node and is_instance_valid(seat): return "Anon is sitting"
	if anon.get("controls_locked") == true: return "Anon cannot move"
	if is_inside_tree():
		for balloon: Node in get_tree().get_nodes_in_group("hot_air_balloons"):
			if balloon.has_method("holds_player") and bool(balloon.call("holds_player", anon)): return "Anon is in the balloon"
	return ""


## After the console's spawn: true when it brought her beside Anon. Otherwise she is shown again
## where she stood (nothing has moved her) and walks the trip.
func place_beside(actor: Node3D, anon: Node3D, reply: String) -> bool:
	if not is_instance_valid(actor): return false
	actor.visible = true
	if reply.begins_with("Brought"): return true
	print("[princess_teleport] %s stays where she stood and walks: %s" % [str(actor.name), reply if not reply.is_empty() else "no console"])
	return false


func _teleport(id: String, executor: Node, actor: Node3D, anon: Node3D, goal: Vector3, place: String) -> void:
	var why := refusal(actor, anon)
	var console := _console()
	if why.is_empty() and (console == null or not console.has_method("execute") or not console.has_method("_place")): why = "no console to place her"
	if not why.is_empty():
		print("[princess_teleport] %s walks to %s: %s" % [id, place, why])
		return
	_busy = true
	print("[princess_teleport] %s teleports Anon and herself to %s (%d m)" % [id, place, roundi(actor.global_position.distance_to(goal))])
	executor.set_physics_process(false)
	if actor.has_method("cast_magic"): actor.call("cast_magic", CHARGE + 1.5)
	var color := _color(actor)
	_glow(actor.global_position + Vector3.UP * 0.9, color, CHARGE, 0.9)
	_glow(anon.global_position + Vector3.UP * 0.9, color, CHARGE, 0.9)
	if not await SHUTDOWN.seconds(self, CHARGE): return
	var waited := 0.0
	while _still(actor, anon) and not refusal(actor, anon, true).is_empty() and waited < STAND_WAIT and refusal(actor, anon).is_empty():
		if not await SHUTDOWN.seconds(self, 0.25): return
		waited += 0.25
	if not _still(actor, anon) or not refusal(actor, anon, true).is_empty() or not is_instance_valid(console) or console.get("_busy") == true:
		print("[princess_teleport] %s walks after all: %s" % [id, refusal(actor, anon, true) if _still(actor, anon) else "gone"])
		_done(executor); return
	_flash(actor.global_position + Vector3.UP * 0.8, color)
	_flash(anon.global_position + Vector3.UP * 0.9, color)
	# Anon first: the world around the far end loads around him.
	console.call("_place", goal + Vector3.UP * 0.3, "")
	actor.visible = false
	_flash(goal + Vector3.UP * 0.9, color)
	# Then her, beside him, once the ground there can be walked.
	waited = 0.0
	while waited < READY_WAIT and not _walkable(goal):
		if not await SHUTDOWN.seconds(self, 0.25): return
		waited += 0.25
		if not _still(actor, anon): break
	var reply := ""
	if _still(actor, anon) and is_instance_valid(console) and console.get("_busy") != true:
		reply = str(await console.call("execute", "spawn " + id))
	if not is_instance_valid(actor): _done(executor); return
	if place_beside(actor, anon, reply):
		_flash(actor.global_position + Vector3.UP * 0.8, color)
		if actor.has_method("cast_magic"): actor.call("cast_magic", 1.0)
	_done(executor)
