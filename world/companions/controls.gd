extends RefCounted
## A wheel choice names the exact resident and invitation shown when it
## opened. A later press cannot fall through to a replacement or new offer.
const NAMES := preload("res://world/names/names.gd")
const OWNER := preload("res://player/desktop_action_owner.gd")
const NOTICE := preload("res://world/ui/gift_notice.gd")
const LABELS := {"follow":"Follow me","wait":"Wait here","regroup":"Regroup",
	"hold_rail":"Hold the loose end","water_flowers":"Water the flowers",
	"dine_here":"Invite to eat","offer_hooficure":"Offer a hooficure","end_visit":"Finish visit",
	"leave":"Leave","accept":"Accept","decline":"Decline",
	"find_copy":"Find a copy","fetch_copy":"Borrow copy","return_copy":"Return book",
	"share_book":"Read together","resume_book":"Resume together","read":"Read your copy",
	"give_page":"Your turn","take_page":"My turn","close_book":"Stop reading",
	"invite_trip":"Ride together","skip_trip":"Cancel trip",
	"join_wheel":"Make pottery","leave_wheel":"Leave wheel",
	"raise_mug":"Toast","get_cider":"Ask to join","offer_water":"Water break","stop_drink":"Stop round",
	"cook_shared":"Pony cooks","prep_shared":"I cook","stop_cooking":"Stop cooking",
	"wash_friend":"Wash together","stop_wash":"Stop washing","turn_around":"Turn around",
	"share_tub":"Share bath","leave_bath":"Leave bath",
	"quiet_company":"Quiet time","resume_talk":"End quiet time","play_music":"Play a tune","stop_music":"Stop playing",
	"show_item":"Show vase","lend_item":"Lend vase","return":"Take back"}
var shortcuts := false
var service: Node
var reach: Node
var notice: Control

func bind(owner: Node) -> void:
	service = owner
	service.changed.connect(_changed)
	service.hint.connect(_hint)

func available(wheel := false) -> bool:
	if not shortcuts: return false
	return input_ready(wheel)

func _visible(wheel:=false)->bool:
	return input_ready(wheel)

## Hands, taps, the brush and the handover of a granted item do not
## depend on the optional invitation shortcut. Text entry, restoration
## and the existing modal owners still have priority.
func input_ready(wheel := false) -> bool:
	var game: Node = service.game
	if not service.enabled or not is_instance_valid(game) or not game.is_inside_tree(): return false
	if game.get_tree().paused or game.get("title_active")==true or game.get("player_sleeping")==true or game.has_node("LoadingCover"): return false
	var settings := game.get_node_or_null("/root/Settings")
	if settings != null and is_instance_valid(settings.get("typing_guard")) and settings.typing_guard.active(): return false
	var ui: Node = game.get("inventory")
	var body: Node = ui.get("player_body") if is_instance_valid(ui) else game.get("player")
	if is_instance_valid(body) and (body.get("controls_locked")==true or (not wheel and body.has_meta("vr_action_wheel_open"))): return false
	if game.get("saves") != null and game.saves.get("restoring")==true: return false
	if not is_instance_valid(ui): return true
	if ui.get("hud_hidden")==true or ui.get("_quick_open")==true: return false
	if ui.has_method("_map_open") and ui._map_open(): return false
	for row in [["case","visible"],["inspector","active"],["customizer","opened"]]:
		var item: Variant = ui.get(row[0])
		if is_instance_valid(item) and item.get(row[1])==true: return false
	return true

func _free() -> bool:
	var ui: Node = service.game.get("inventory")
	if not OWNER.available(ui) or (is_instance_valid(reach) and is_instance_valid(reach.get("held"))): return false
	if is_instance_valid(reach) and is_instance_valid(reach.desktop_actions) and reach.desktop_actions.busy(): return false
	return not is_instance_valid(ui) or not ui.held.has("desktop")

func _interactor() -> Node:
	if not is_instance_valid(reach):
		var eye: Node = service.player()
		if eye != null:
			for child in eye.get_children():
				if child.has_method("_looking_at_pony"):
					reach = child
					break
	return reach

func resident(pony: Node3D) -> String:
	if not is_instance_valid(pony) or not pony.is_inside_tree() or not pony.is_visible_in_tree(): return ""
	var id := str(pony.get_meta("relationship_id",""))
	var identity: Variant = pony.get("identity")
	if id.is_empty() and is_instance_valid(identity): id = str(identity.get("id"))
	if not id.is_empty() and service.actor(id) == pony: return id
	var population: Node = service.game.get("population")
	if population != null:
		for key: String in population.live:
			if population.live[key].get("actor") == pony and service.actor(key) == pony: return key
	return ""

func _pending(id: String) -> bool:
	return service.paired(id) or service.runs.has(id) or service.offers.has(id) or service._tickets.has(id)

func active_ids() -> Array:
	var ids: Array = service.members.keys()
	for id in service.offers.keys()+service._tickets.keys()+service.runs.keys():
		if id not in ids and (service.offers.has(id) or service._tickets.get(id,{}).get("origin") == "request" or service.runs.get(id) != null and service.runs[id].origin == "request"):
			ids.append(id)
	return ids

func _context(id: String, pony: Node3D) -> Dictionary:
	if pony==null or not OWNER.available(service.game.get("inventory")): return {}
	if is_instance_valid(reach) and is_instance_valid(reach.get("held")): return {}
	var alternative := {}
	var nearest := INF
	for domain in service.adapters:
		if domain=="rail" or not service.allowed(domain): continue
		var data: Dictionary = service.adapters[domain].choices(id,pony)
		if data.is_empty() or data.get("alternate",false) or data.get("verbs",[]).is_empty(): continue
		data.domain = domain
		var distance := float(data.get("distance",0.))
		# Walking a few centimetres cannot invalidate the same wheel choice.
		# The object, recipient and operation must still match.
		data.erase("distance")
		if data.get("held",false): return data
		if distance<nearest and _free():
			alternative=data
			nearest=distance
	return alternative

func snapshot(id: String) -> Dictionary:
	var pony: Node3D = service.actor(id)
	if id.is_empty() or (pony == null and not _pending(id)): return {}
	var offer: Dictionary = service.offers.get(id,{})
	var verbs := []
	var context := {}
	var label := NAMES.display_name(id,id.replace("_"," ").capitalize())
	var recipient := label
	if not offer.is_empty() and not offer.from_player:
		if offer.scope!="purchase":verbs.append_array(["accept","decline"])
		label += " · "+offer.scope.capitalize()
	elif pony != null:
		context = _context(id,pony)
		if not context.is_empty():
			verbs.append_array(context.verbs)
			if context.has("title"):label+=" · "+context.title
		var mode: String = service.members.get(id,{}).get("mode","")
		if service.runs.has(id) and service.runs[id].origin == "direct": mode = service.runs[id].goal
		verbs.append("wait" if mode in ["follow","regroup"] else "regroup" if service.paired(id) else "follow")
		if "wait" not in verbs: verbs.append("wait")
		if service.paired(id) and "regroup" not in verbs: verbs.append("regroup")
	if context.get("held",false):
		verbs = context.verbs.duplicate()
	var trip := {}
	if pony!=null and offer.is_empty() and service.allowed("rail"):
		trip = service.adapters.rail.choices(id,pony)
		if not trip.is_empty(): verbs.append_array(trip.verbs)
	if trip.is_empty() and pony!=null and offer.is_empty() and service.paired(id) and service.allowed("music") and verbs.size()<6:
		var quiet: bool=service.adapters.music.quiet.has(id)
		trip={"domain":"music","verbs":["resume_talk" if quiet else "quiet_company"]}
		verbs.append_array(trip.verbs)
	if _pending(id) or service.occupied(id): verbs.append("leave")
	return {"id":id,"label":label,"recipient":recipient,"scope":offer.get("scope","company"),"verbs":verbs,"context":context,"trip":trip,"actor":pony.get_instance_id() if pony!=null else 0,
		"epoch":service.epoch,"rev":service.revision(id),"key":offer.get("key",0)}

func aimed() -> Dictionary:
	if _interactor() == null: return {}
	return snapshot(resident(reach._looking_at_pony()))

func press(choice: Dictionary, verb: String) -> bool:
	if choice.is_empty() or verb not in choice.verbs or not available(): return false
	var id: String = choice.id
	var current := snapshot(id)
	if current.is_empty() or current.actor!=choice.actor or current.epoch!=choice.epoch or current.rev!=choice.rev or current.key!=choice.key or verb not in current.verbs: return false
	if verb in ["accept","decline"]:
		return service.answer(id,choice.key,verb=="accept",true)
	if verb in current.trip.get("verbs",[]):
		if current.trip!=choice.get("trip") or not OWNER.available(service.game.get("inventory")): return false
		return service.adapters[current.trip.get("domain","rail")].choose(id,verb)
	if verb in current.context.get("verbs",[]):
		if current.context!=choice.get("context"): return false
		return service.adapters[current.context.domain].choose(id,verb)
	if verb != "leave" and not _free(): return false
	var result: String = service.direct(id,verb)
	if result not in ["ok","declined"]: _hint(id,"Can't do that right now.")
	return result=="ok"

func command(secondary: bool, regroup := false, travel := false) -> bool:
	if not available(): return false
	var choice := aimed()
	if choice.is_empty() and (secondary or regroup):
		var ids := active_ids()
		if ids.size()==1: choice = snapshot(ids[0])
	if choice.is_empty() or choice.verbs.is_empty(): return false
	var verb: String = choice.verbs[0]
	if secondary: verb = "decline" if "decline" in choice.verbs else "leave"
	elif travel:
		if choice.trip.is_empty(): return false
		verb = choice.trip.verbs[0]
	elif regroup:
		var extra: Array = choice.context.get("verbs",[])
		verb = extra[1] if extra.size()>1 else "regroup"
	return press(choice,verb)

func stick(grip: bool, trigger: bool, other: bool) -> bool:
	if grip and trigger:
		var choice:=aimed()
		if choice.is_empty(): return false
		if not choice.trip.is_empty() and (other or choice.context.get("verbs",[]).size()<2):
			return press(choice,choice.trip.verbs[0])
		return command(false,true)
	return grip!=trigger and command(grip)

func interaction_hint() -> Dictionary:
	if not available(): return {}
	var selection := aimed()
	if selection.is_empty() or selection.verbs.is_empty(): return {}
	if not _free() and not "accept" in selection.verbs and selection.context.is_empty(): return {}
	var actor: Node3D = service.actor(selection.id)
	var text: String = "R · "+LABELS[selection.verbs[0]]+"   "+str(selection.label)
	if selection.context.get("verbs",[]).size()>1: text += "   Ctrl+R · "+LABELS[selection.context.verbs[1]]
	if not selection.trip.is_empty(): text += "   Alt+R · "+LABELS[selection.trip.verbs[0]]
	if "decline" in selection.verbs: text += "   Shift+R · Decline"
	elif "leave" in selection.verbs: text += "   Shift+R · Leave"
	if service.game.get("xr_active")==true:
		if service.has_node("/root/Mods/vr_action_wheel"): text = "Ponies · Company · "+str(selection.label)
		else:
			text = "Left trigger + stick click · "+LABELS[selection.verbs[0]]+" · "+str(selection.label)
			if selection.context.get("verbs",[]).size()>1:
				text += "   Both + click · "+LABELS[selection.context.verbs[1]]
			elif not selection.trip.is_empty():
				text += "   Both + click · "+LABELS[selection.trip.verbs[0]]
			if "leave" in selection.verbs or "decline" in selection.verbs: text += "   Grip + click · "+("Decline" if "decline" in selection.verbs else "Leave")
	return {"target":actor,"point":actor.global_position+Vector3.UP*.72,"outline":null,"text":text}

func _changed(id: String, reason: String) -> void:
	if reason == "invited" and shortcuts and service.offers.has(id) and not service.offers[id].from_player:
		var detail := "R · Accept    Shift+R · Decline"
		if service.game.get("xr_active")==true: detail = "Ponies · Company" if service.has_node("/root/Mods/vr_action_wheel") else "Look at me · Left trigger + stick click"
		_hint(id,detail," · "+str(service.offers[id].get("label",service.offers[id].scope.capitalize()))+"?")
	elif reason == "follow" and int(service.members.get(id,{}).get("tries",0))>0:
		return   # She catches up again on the same walk. He was told once.
	elif reason == "save_failed" or (shortcuts and reason in ["declined","accepted","expired","withdrawn","follow","wait","wait_over"]):
		var lines := {"declined":"Invitation declined","accepted":"Invitation accepted","expired":"Invitation ended",
			"withdrawn":"Left company","follow":"Following you","wait":"Waiting here","wait_over":"Finished waiting",
			"save_failed":"Couldn't save. Nothing transferred."}
		_hint(id,lines[reason])
	elif reason in ["world_changed","disabled"] and is_instance_valid(notice): notice.stop()

func _hint(id: String, line: String, suffix := "") -> void:
	var camera := service.player() as Camera3D
	if camera==null or not camera.current or not input_ready(): return
	if not shortcuts and ("R ·" in line or "R to " in line or "Shift+R" in line): return
	if not is_instance_valid(notice):
		notice = NOTICE.new()
		notice.attach(service,camera,service.game.get("xr_active")==true)
	var book: Node3D = service.adapters.reading.readers.held() if service.allowed("reading") else null
	notice.below_book = book!=null and book.opened
	notice.present(NAMES.display_name(id,id.capitalize())+suffix,line,"info","")
	notice.tick(0.,{})

func tick(delta: float) -> void:
	if is_instance_valid(notice) and notice.visible:
		if not input_ready(): notice.stop()
		else: notice.tick(delta,{})
