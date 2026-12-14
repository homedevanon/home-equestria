extends "res://mods/pegasus_ride_v2/main.gd"
## devanon patch 1.0.1 for Pegasus Ride 2.2.1 (Anon, adapted by modChad). The author's pack is
## unchanged: this extends its main.gd (mod.json "patches" and "extends", world/modding/mod_loader.gd),
## and loads only with exactly 2.2.1.
## - Typing: N, V and P are letters while a text field has the keyboard (the chat box, the console,
##   a mod's text line). 2.2.1 polled the keys every tick, so typing a word with an "n" in the chat
##   put Anon on the nearest winged friend (the 1.4.0 report, still there in 2.2.1).
## - Only a pony who can fly carries him: Scootaloo has wings but cannot fly (pony_identity.gd
##   can_fly; hybrid_mare.gd request_flight refuses her). 2.2.1 asked only for wings.
## - Take-off asks the game (hybrid_mare.gd request_flight -> pony_flight.gd request): held, a hoof
##   held, in a physical interaction, sitting or lying ("Stand before takeoff": she is asked to stand
##   and N works again once she does), recovering from a throw, already flying, indoors, or no clear
##   way up. Where neither her spot nor his passes as an even landing (a deck or a step is a roof to
##   the game) but every guard did, the ride's own hover lifts her as in 2.2.1. 2.2.1 wrote its hover
##   straight into her flight controller, past all of those. While she
##   carries him, a hold, a throw or an interaction ends the ride instead of being flown over by the
##   mod's hover and route writes.
## - Idle cost: what he says is checked for ride words only when it changes.
## - No player: 2.2.1 searched the whole scene tree for him on every physics tick (two full-tree
##   searches, about 3 ms a tick in a 5000-node tree). Now nothing runs while no world is loaded
##   (title screen, loading: Mods.game), and in a world without him yet it looks once a second.

## Seconds between searches for the player while a world has none.
const PATCH_SEARCH_EVERY := 1.0
var _patch_next_search := 0.0


func _physics_process(delta: float) -> void:
	if not _mounted and not is_instance_valid(_player):
		if not is_instance_valid(Mods.game):
			return
		var now := Time.get_ticks_msec() / 1000.0
		if now < _patch_next_search:
			return
		_patch_next_search = now + PATCH_SEARCH_EVERY
	super(delta)


func _check_input() -> void:
	if _patch_typing():
		# A key still down when the field lets go is not a fresh press.
		_key = true
		return
	super()


## A LineEdit or TextEdit has the keyboard, or the chat box says he is typing (chat_box.gd).
func _patch_typing() -> bool:
	var viewport := get_viewport()
	var focus: Control = viewport.gui_get_focus_owner() if viewport != null else null
	if focus is LineEdit or focus is TextEdit:
		return true
	return is_instance_valid(_player) and _player.has_meta("chat_typing") and _player.get_meta("chat_typing") == true


## What he said, as the director holds it: 2.2.1 copied, trimmed and lower-cased it every physics tick
## to see whether it changed; the unchanged text is passed over first.
var _patch_said: Variant = null

func _check_voice_commands() -> void:
	var director := get_tree().get_first_node_in_group("conversation_director")
	if director == null:
		return
	var said: Variant = director.get("_player_text")
	if typeof(said) == typeof(_patch_said) and said == _patch_said:
		return
	_patch_said = said
	super()


func _is_pegasus(p: Node) -> bool:
	if not _patch_can_fly(p):
		return false
	return super(p)


func _patch_can_fly(p: Node) -> bool:
	var ident: Variant = p.get("identity") if is_instance_valid(p) else null
	if ident is Object and (ident as Object).get("can_fly") == false:
		return false
	return true


func _mount() -> void:
	var refusal := _patch_takeoff_refusal()
	if not refusal.is_empty():
		push_warning("[PegasusRide] %s can't take off: %s." % [_pid(), refusal])
		_mount_block_until = Time.get_ticks_msec() / 1000.0 + MOUNT_RETRY_SECONDS
		return
	super()


## "" when the game lets her take off from where she stands (the flight it starts is then replaced
## by the mod's hover, as before); otherwise why not.
func _patch_takeoff_refusal() -> String:
	if not is_instance_valid(_pony):
		return "she is gone"
	if not _patch_can_fly(_pony):
		return "she cannot fly"
	if not _pony.has_method("request_flight"):
		return ""
	if _pony.has_method("_indoors") and bool(_pony.call("_indoors", _pony.global_position)):
		return "she is indoors"
	var fly_before: Variant = _pony.get("flight")
	if fly_before is Object and bool((fly_before as Object).call("active")):
		return "Already flying"
	if bool(_pony.call("request_flight", _pony.global_position, HOVER_SECONDS, false)):
		return ""
	var fly: Variant = _pony.get("flight")
	var why := str((fly as Object).get("reason")) if fly is Object else ""
	# The game asks for an even landing at the far end too; where she stands may be a deck or a step
	# (a roof to the game). The ride does not land there: ask for a flight to where he stands instead.
	if why == "No safe landing footprint" and is_instance_valid(_player) \
			and bool(_pony.call("request_flight", _player.global_position, HOVER_SECONDS, false)):
		return ""
	if fly is Object: why = str((fly as Object).get("reason"))
	# Still only the footing: request() asks it after every guard (thrown, airborne, held, a held hoof,
	# an interaction, posture), so she is free to go; the ride climbs out with its own hover, as 2.2.1
	# did, rather than never taking off from uneven ground.
	if why == "No safe landing footprint":
		return ""
	if why == "Stand before takeoff" and _pony.has_method("request_posture"):
		_pony.call("request_posture", "stand")
		return "she stands up first; press N again"
	return why if not why.is_empty() else "no room to take off here"


## Why she may not stay in the air with him now, or "".
func _patch_air_blocker() -> String:
	if not is_instance_valid(_pony):
		return ""
	var thrown: Variant = _pony.get("thrown")
	if thrown is Object and (thrown as Object).has_method("active") and bool((thrown as Object).call("active")):
		return "Recovering from a throw"
	if _pony.get("_held") == true:
		return "Being held"
	var hoof: Variant = _pony.get("hoof_hold")
	if hoof is Object and (hoof as Object).has_method("active") and bool((hoof as Object).call("active")):
		return "Player holding a hoof"
	var interaction: Variant = _pony.get("_interaction")
	if (interaction is String or interaction is StringName) and not str(interaction).is_empty():
		return "Physical interaction"
	if interaction is Dictionary and not (interaction as Dictionary).is_empty():
		return "Physical interaction"
	return ""


func _keep_hover_alive() -> void:
	if not _patch_air_blocker().is_empty():
		return
	super()


func _manual_route(spot: Vector3, label: String, hover_for := 0.0) -> bool:
	if not _patch_air_blocker().is_empty():
		return false
	return super(spot, label, hover_for)


func _cruise() -> void:
	if not _patch_air_blocker().is_empty():
		return
	super()


## 1.0.1 (audit 2026-11-20). 2.2.1 lists her colliders and Anon's by searching three whole node
## subtrees, on every physics tick of a flight and several hundred times for one route command
## (each height sample asks again). The list is now kept for PATCH_COLLIDERS_MS and made again
## when the pony changes. A collider freed in between only leaves a dead entry in a ray's exclude
## list. Callers get their own copy, as before.
const PATCH_COLLIDERS_MS := 1000
var _patch_colliders: Array[RID] = []
var _patch_colliders_until := 0
var _patch_colliders_pony := 0


func _own_colliders() -> Array[RID]:
	var now := Time.get_ticks_msec()
	var pony_id: int = _pony.get_instance_id() if is_instance_valid(_pony) else 0
	if now >= _patch_colliders_until or pony_id != _patch_colliders_pony:
		_patch_colliders = super()
		_patch_colliders_until = now + PATCH_COLLIDERS_MS
		_patch_colliders_pony = pony_id
	return _patch_colliders.duplicate()
