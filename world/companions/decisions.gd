extends RefCounted
## A turn can carry one private program per speaker. Autonomous work shares
## the director's accounted connection and yields to the player's next turn.
const CONFIG := preload("res://world/ai/ai_config.gd")
const NAMES := preload("res://world/names/names.gd")
const INTENT:=preload("res://world/ai/pony_intent_consistency.gd")
const OUTING:=preload("res://world/companions/outing_request.gd")
const EDIT:=preload("res://world/companions/blocks/library_edit.gd")
const CLOSE_REQUEST:=preload("res://world/companions/close_request.gd")
const FORMAT := preload("res://world/companions/protocol.gd")
const PROGRAM := preload("res://world/companions/program.gd")
const BLOCKS:=preload("res://world/companions/blocks/compiler.gd")
const REFERENCE:=preload("res://world/companions/authoring/reference.gd")
const VOCAB:=preload("res://world/companions/blocks/vocabulary.gd")
## Saved code keeps its original format. The game chooses a notation
## for fresh requests only. Explicit command-line comparisons take priority.
var game_settings:=false
var configured_language:=""
var authoring:=""
const WIRE:=preload("res://world/companions/authoring/transport.gd")
const CORRECTION:=preload("res://world/companions/authoring/correction.gd")
const CHECKOUT:=preload("res://world/companions/checkout_consent.gd")
var orders:=preload("res://world/companions/shop_request.gd").new()
const TEACH:=preload("res://world/companions/authoring/teaching.gd")
var author_interface:={}
## A refused program is asked for once more in this notation. Blocks have
## no quotes, brackets or indentation to get wrong. "same" never switches.
var second_form:="readable"
var _asked:=""
var interface_example:=true
var last_problem:=""
## Where the second reading got stuck, for tests and /hsdebug.
var last_mend:=""
var inspect_blocks:Callable
var inspect_compilation:Callable
# Single transient trace for developer inspection. Never part of a
# game save, prompt or history. Keep only the bounded program field.
var last_compilation:={}
const PROGRAM_CHANNEL:=preload("res://world/companions/blocks/channel.gd")
const MEND:=preload("res://world/companions/authoring/mend.gd")
const CHAIN:=preload("res://world/companions/authoring/chain.gd")
## The short card with a list of plain tools. false brings back the long card of the chosen notation.
const PLAIN_TOOLS:=true
const TASTES := preload("res://world/mechanics/gifts/gifts.gd")
const EVENTS := """Choose an idea for your free moment. Return one JSON object only, no prose or fences. {"hs":"quiet"} to pass or {"hs":"..."} with executable HoofScript. Optional prefix inside hs: save name on EVENT. Own things only. Shared activities require propose then wait_for(accepted)."""
const INLINE := """Speak naturally. Only for an agreed task now, add one separate final line of executable HoofScript. Example:
<plan>{"hs":"..."}</plan>
No action tags, prose inside code, or plans for quotes, memories or factual questions. Ask proposals aloud. Don't claim success early."""
const GROUP_HS := """After speaking, each pony accepting work may add one separate final line of executable HoofScript e.g. <plan 1>{"hs":"..."}</plan> (1=speaker number). No action tags, plans for quotes, memories or factual questions. Speak only for yourself. Ask proposals aloud."""
const GROUP := """A pony who agrees to do something now gets her plan on the line right after her words, or she will not do it. Example
speaker_id: Sure, I'll get the door.
<plan 1>go(door); wait(20)</plan>
The number is her place in the list. Tools run in order and take plain words. No plan for quotes, memories, questions or a no, and never for somepony else. Ask proposals aloud."""
# A recovery has no authority to repeat an effect, replace a saved
# routine or introduce a new transaction. Re-observe, move, wait or ask.
# Unknown mod actions are excluded until deliberately classified.
const RECOVERY := ["find","find_seats","find_place","find_door","find_exit","find_item","find_copy","find_book",
	"find_surface","find_surfaces","inspect","check_pantry","find_stove","find_instrument","find_wheel",
	"approach","face","step","follow","regroup","lead","wait","wait_for","delay","sit","stand","release"]
const REPAIR := """Your action failed. Output one JSON object only {"hs":"..."} with remaining HoofScript or {"hs":"ask"}. Never repeat a purchase, gift or completed work."""
const HOURLY := 3600.
const MAX_REPLANS := 2
var service: Node
var director: Node
var mode := "off"
var classic := false
var ideas := 1
var interruptions := 1
var native_tools := false
var morning_enabled := false
var _morning := {}
var _window := 0
const PUBLIC_PLAN := preload("res://world/life/district/roster.gd")
const WINDOW := preload("res://world/life/district/day_window.gd")
var _chat := {}
var _acknowledged := ""
var _addressed_id := ""
var _studying:=false
var _revoked := {}
var _staged := {}
var _turn := -1
var _collective := false
var _instructions := ""
var _queue: Array[Dictionary] = []
var _active := {}
var _spent := {"idea":[],"repair":[],"interrupt":[]}
var _seen := {}
var _prior := {}
var _scan_at := 0.
var _cursor := 0
var _native_failed := false
var metrics := {"ideas":0,"planning":0,"plans_used":0,"plans_skipped":0,"repairs":0,"interruptions":0,"inline":0,"declined":0,"stale":0,"invalid":0,
	"input":0,"cached":0,"cache_created":0,"output":0,"estimated":0,"inline_chars":0,"reused":0,"peak_wait_ms":0}

func bind(owner: Node) -> void:
	service = owner
	author_interface=WIRE.settings(OS.get_cmdline_user_args())
	for word:String in OS.get_cmdline_user_args():
		if word.begins_with("--hoofscript-second="):second_form=word.get_slice("=",1)
	interface_example="--hoofscript-no-example" not in OS.get_cmdline_user_args()
	for arg:String in OS.get_cmdline_user_args():
		if arg in ["--hoofscript-blocks=readable","--hoofscript-blocks=compact"]:authoring=arg.get_slice("=",1)
	if not author_interface.is_empty():authoring="readable" if author_interface.form=="readable" else "compact"
	director = service.director
	if is_instance_valid(director) and is_instance_valid(director.get("llm")) and director.llm.has_signal("usage_reported"):
		if not director.llm.usage_reported.is_connected(_usage): director.llm.usage_reported.connect(_usage)
	configure()

func use_game_settings()->void:
	if not author_interface.is_empty() or authoring!="":return
	game_settings=true
	_language(director.get("config"))


func _plain_group()->bool:return PLAIN_TOOLS and game_settings and _collective and configured_language=="python"


func _language(config:Variant)->void:
	var selected:=CONFIG.companion_language(config)
	if not game_settings or configured_language==selected:return
	if not configured_language.is_empty():
		for id:String in _chat:_revoked[id]=_chat[id].turn
		clear_chat()
	configured_language=selected
	if selected=="v1":
		authoring=""
		author_interface={}
		return
	authoring="readable" if selected=="readable" else "compact"
	author_interface={"form":selected,"wire":"object","guide":true,"compact_names":false}
	if PLAIN_TOOLS and selected=="python":author_interface.flat=true


func configure(offline: Variant = null) -> void:
	var config: Variant = director.get("config") if is_instance_valid(director) else offline
	mode = CONFIG.usage_of(config) if config != null and is_instance_valid(director) else "off"
	if config==null and not service._manual_clock:
		config = CONFIG.load_config([CONFIG.USER_PATH])
	_language(config)
	var next: bool = CONFIG.system_of(config)=="classic"
	if next!=classic:
		classic=next
		for id in _chat: _revoked[id]=_chat[id].turn
		for t in service._tickets.values():
			if t.origin not in ["direct","resume"]: service.abandon(t)
		clear_chat()
		_cancel_background()
		_prior.clear()
		_scan_at=service.now+3.
		# Retain the library, history and completed transfers. A reply from
		# the earlier mode cannot start a purchase or change a handoff.
		for id in service.glances.keys():service._end_glance(id)
		for id in service.runs.keys():
			if service.runs.has(id) and service.runs[id].origin not in ["direct","resume"]:
				service.invalidate(id,"system_changed")
	if config != null:
		service.controls.shortcuts = config.get_value("companions/shortcuts",false)==true
		if not service.controls.shortcuts and is_instance_valid(service.controls.notice): service.controls.notice.stop()
		ideas = clampi(int(config.get_value("companions/ideas",1)),0,12)
		interruptions = clampi(int(config.get_value("companions/interruptions",1)),0,12)
		native_tools = config.get_value("companions/native",false)==true
		morning_enabled = config.get_value("companions/public_day",false)==true
		service.set_enabled(config.get_value("companions/enabled",true)!=false)
	if not morning_enabled:_stop_morning()
	if classic or mode != "full" or ideas == 0: _cancel_background()
	if mode == "off": clear_chat()

func _usage(row: Dictionary) -> void:
	if not str(row.get("purpose","")).begins_with("companion_"): return
	metrics.input += int(row.get("prompt_tokens",row.get("input_tokens",0)))
	metrics.output += int(row.get("completion_tokens",row.get("output_tokens",0)))
	metrics.cached += int(row.get("cache_read_input_tokens",row.get("cached_tokens",0)))
	metrics.cache_created += int(row.get("cache_creation_input_tokens",0))
	if row.has("input_tokens") and not row.has("prompt_tokens"):
		metrics.input += int(row.get("cache_read_input_tokens",0))+int(row.get("cache_creation_input_tokens",0))
	if row.get("estimated",false): metrics.estimated += 1

func reset() -> void:
	clear_chat()
	_cancel_background()
	_prior.clear()
	_revoked.clear()
	_seen.clear()
	for key in _spent: _spent[key].clear()
	_scan_at = service.now + 4.

func revoked(id: String, turn: int) -> bool:
	return _revoked.get(id) == turn

func invalidate(id: String) -> void:
	if _chat.has(id): _revoked[id] = _chat[id].turn
	_staged.erase(id)
	_chat.erase(id)
	_queue = _queue.filter(func(e: Dictionary) -> bool: return e.id != id)
	if _active.get("id") == id: _cancel_request()

func clear_chat() -> void:
	for t: Dictionary in _chat.values(): service.abandon(t)
	_chat.clear()
	_staged.clear()
	_instructions = ""
	_asked = ""
	_acknowledged = ""
	_addressed_id = ""
	_studying=false
	_turn = -1

func _cancel_background() -> void:
	_queue.clear()
	_cancel_request()

func _cancel_request() -> void:
	_stop_morning()
	if _active.is_empty(): return
	service.abandon(_active)
	_active = {}
	if is_instance_valid(director) and is_instance_valid(director.llm) and director.llm.busy and str(director.llm.last_purpose).begins_with("companion_"):
		director.llm.cancel()

## A private director's note selects the API documentation for this turn.
## It isn't a spoken answer, invitation, spending limit, loan, or permission.
func begin_direction(id: String, words: String) -> bool:
	if classic or not service.enabled or mode == "off" or words.strip_edges().is_empty(): return false
	_cancel_request()
	clear_chat()
	var t: Dictionary = service.ticket(id, "request")
	if t.is_empty(): return false
	_turn = service.turn()
	_revoked.erase(id)
	_collective = false
	_addressed_id = id
	t.slot = 0
	t.walk = {}
	t.direction = true
	orders.previous(service,t,words)
	return _prepare_request(t,words)


## The existing player reply is the only opportunity to plan after
## a spoken price. Nothing here makes an inference request or replays
## a private direction. Reacquire all tools for the current actor.
func _prepare_request(t:Dictionary,words:String)->bool:
	var id:String=t.id
	t.blocks = true
	t.interface = author_interface.duplicate() if not author_interface.is_empty() else {"form":"python","wire":"object","guide":true,"compact_names":false}
	var tools := {}
	_context(t, tools, false)
	var actor: Node3D = t.actor.get_ref()
	for domain: String in ["reading", "kitchen", "visits", "stations"]:
		if service.allowed(domain): tools.merge(service.adapters[domain].available(id, actor, false))
	# Directing a scene may never answer a pending offer on either person's behalf.
	for shared: String in ["offer_copy","accept_copy","hand_back","collect_return","buy","answer","propose","borrow_player","travel","meet","offer_portion","note"]: tools.erase(shared)
	t.erase("offer")
	orders.bind_order(t,tools)
	t.tools = tools
	_chat[id] = t
	_instructions = TEACH.render(service, t, words, t.interface, interface_example)
	return true


## The player's words of this turn, for _supply_walk.
var _words := ""

func begin_chat(ids: Array, words := "", listener := "") -> void:
	_words=words
	_cancel_request()
	clear_chat()
	var contact:=CLOSE_REQUEST.read(words,listener) if listener in ids and ids.size()==1 else ""
	# Local release is always available. No plan, reply or active
	# provider is required to revoke an ongoing request.
	var released:=contact=="end" and CLOSE_REQUEST.finish(service,listener)
	# "Get up please" to a pony on a chair, "stop here" on a walk: with no contact to end, these are ordinary requests.
	if contact=="end" and not released and OUTING.ordinary_halt(words,service,listener):contact=""
	var ride:Dictionary=service.passengers.read(words,listener) if listener in ids and ids.size()==1 else {}
	var homeward:bool=ride.get("home",false)
	if ride.get("stop",false):
		if service.passengers.cancel(listener):released=true
		ride={}
	if not ride.is_empty():contact="give_ride"
	orders.last={}
	var trips:={}
	var booking:={}
	if service.enabled and ids.size()==1 and (listener=="" or listener==ids[0]):
		var who:String=ids[0]
		if not released and service.promises.back_out(who,words):released=true
		elif not released and not classic and mode!="off" and contact=="":booking=service.promises.invitation(who,words)
	if not classic and service.enabled and not words.is_empty():
		# The names the listener reads can come from outside the table: everypony the director knows, and who is here.
		OUTING.learn_names(ids)
		if is_instance_valid(service.director) and "characters" in service.director:OUTING.learn_names(service.director.characters.keys())
		for id:String in ids.slice(0,4):
			if released and ids.size()==1:continue
			var prior:Dictionary=service.offers.get(id,{})
			var invited:bool=prior.get("from_player",false) and prior.get("scope")=="company" and prior.get("expires",0.)>service.now
			var addressed:String=listener if listener!="" or ids.size()!=1 else id
			var already:bool=service.paired(id) or service.runs.has(id) and not service.runs[id].walk_to.is_empty()
			# A spoken stop must reach an accepted program while a
			# prerequisite is still running, before follow() has joined
			# the party. Do not confer an invitation on a later turn.
			var active:RefCounted=service.runs.get(id)
			var running:bool=active!=null and active.origin=="request"
			var profile:Dictionary={}
			if "," in words and is_instance_valid(service.director) and "characters" in service.director:
				var known:Variant=service.director.characters.get(id,{}).get("profile")
				if known is Dictionary:profile=known
			var trip:=OUTING.read(words,id,addressed,ids.size()>1,already,invited,running,profile,ids.size())
			if trip.get("kind")=="cancel":
				service.withdraw(id,"spoken_stop")
				released=true
			trips[id]=trip
	if classic or not service.enabled or mode=="off": return
	_turn = service.turn()
	_revoked.clear()
	_collective = ids.size()>1
	if not released and ids.any(func(id:String)->bool:return service.passengers.steered(id,service.actor(id))):return
	if released:
		_addressed_id=listener
		_acknowledged="You are casting off now to fly the player home in the balloon, as they asked. No actions." if homeward else "The player stopped the activity. Give them space. No actions."
		_revoked[listener]=_turn
		return
	# An unused stop still closes the action channel. A new request cannot
	# be smuggled in through the answer to a boundary, even with an open offer.
	if contact=="end":
		_addressed_id=listener
		_revoked[listener]=_turn
		return
	if listener in ids and not words.is_empty():
		var pending:Dictionary=service.offers.get(listener,{})
		var reply: String=service.speech.respond(listener,words,_collective)
		if reply=="plan_order":
			_addressed_id=listener
			var fresh:Dictionary=service.ticket(listener,"request")
			if fresh.is_empty():return
			fresh.slot=0
			fresh.walk={}
			fresh.customer=pending.viewer
			fresh.order=pending.request.duplicate(true)
			fresh.order.limit=pending.limit
			fresh.order.after_price=true
			_prepare_request(fresh,fresh.order.topic)
			return
		if not reply.is_empty():
			_addressed_id=listener
			_acknowledged="The player "+reply+" the invitation they just heard. The game has recorded the answer. Respond in character without instructions or action tags."
			_revoked[listener]=_turn
			return
	# An unavailable or hypothetical later meal is never an order to
	# spend today's stock. Ordinary speech remains with the speaker.
	if booking.is_empty() and contact=="" and service.promises.future_meal(words):
		_addressed_id=listener
		_revoked[listener]=_turn
		return
	var archive:={}
	if not _collective and ids.size()==1 and booking.is_empty() and contact=="" and listener in ["",ids[0]]:
		var reference:String=service.library.explain_request(service,ids[0],words)
		if reference!="":
			_addressed_id=ids[0]
			_studying=true
			_instructions=reference
			return
		archive=EDIT.request(ids[0],words,service.library)
		if archive.has("missing"):
			_addressed_id=ids[0]
			_studying=true
			_instructions="There is no matching personal definition for that change. No edit or action has been made."
			return
		if archive.has("op"):
			var edit:Dictionary=service.ticket(ids[0],"request")
			if edit.is_empty():return
			edit.slot=0
			edit.walk={}
			edit.tools={}
			edit.edit=archive
			if not author_interface.is_empty():edit.interface=author_interface.duplicate()
			_chat[ids[0]]=edit
			_instructions=EDIT.instruction(edit)
			metrics.inline_chars+=_instructions.length()
			return
	# Ordinary conversation keeps the normal game dialogue owner. No
	# program ticket, inventory scan or grammar card for small talk.
	if game_settings and archive.is_empty() and not ids.is_empty() and booking.is_empty() and contact=="":
		var needed:=false
		for id:String in ids.slice(0,4):
			if service.offers.has(id) or TEACH.program_request(words,trips.get(id,{}),service,id):
				needed=true
				break
		if not needed:
			if not _collective:_addressed_id=ids[0]
			return
	var details := PackedStringArray()
	var menus := []
	for i in mini(ids.size(),4):
		var id: String = ids[i]
		var t: Dictionary = service.ticket(id,"request")
		if t.is_empty(): continue
		t.slot = i
		if archive.has("revision"):t.revise=archive
		t.walk=trips.get(id,{})
		if not _collective and OUTING.asked_to_stay(words):
			t.stay_there=true
			t.hold_there=OUTING.told_to_hold(words)
		if not _collective and booking.is_empty() and service.allowed("stations") and t.walk.get("kind") not in ["story","other","report","farewell"]:
			var budget:Dictionary=service.adapters.stations.spending(words)
			if not budget.is_empty():t.spending=budget
		if not _collective and id==listener and contact=="" and booking.is_empty() and archive.is_empty():
			var labels:Dictionary={}
			if is_instance_valid(service.director) and "characters" in service.director:
				var raw:Variant=service.director.characters.get(id,{}).get("profile")
				if raw is Dictionary:labels=raw
			orders.remember(service,t,words,labels)
		_chat[id] = t
		if not booking.is_empty():
			t.booking=booking
			t.tools=service.promises._menu(booking)
			if booking.get("scope") in ["garden","handoff"]:
				t.blocks=true
				_instructions=VOCAB.card(service,t,words,"compact" if authoring!="readable" else authoring,native_tools)
			else:_instructions=service.promises.language_card(booking)
			continue
		var personal := {}
		var cues := _context(t,personal,false)
		if id==listener and not _collective and contact=="" and service.allowed("music") and service.allowed("stations") and service.get_tree().has_group("record_players"):
			var control:=preload("res://world/household/gramophone.gd").permission(words)
			if control!="":
				t.music_control=control
				cues+=". A placed gramophone is a station. Check type and choices in reach. Requested action "+control+"."
		if id==listener and not _collective and service.allowed("reading"):
			service.adapters.reading.exchange.bind_turn(id,t)
			var grant:Dictionary=service.adapters.reading.readers.page_request(id,words)
			if not grant.is_empty():
				t.page_request=grant
				personal.turn_page=service.schema.turn_page
		if t.has("spending") and service.allowed("kitchen") and contact=="":
			var offer:Dictionary=service.adapters.kitchen.order(id,t.actor.get_ref(),t.spending)
			if not offer.is_empty():
				t.spending.quote=offer
				personal.buy={"item":[t.spending.item]}
				cues+=". Buy one "+str(t.spending.item)+" for "+str(offer.price)+" bits from your purse, once."
		if not _collective and id==listener and personal.has("travel") and not t.get("departure",{}).is_empty():
			t.named_departure=service.adapters.rail.discussing(words,t.departure)
		cues+=OUTING.cue(t.walk)
		if id==listener and not contact.is_empty():
			personal.clear()
			if contact=="give_ride":cues+=service.passengers.offer(service,t,ride,personal)
			else:cues+=CLOSE_REQUEST.offer(service,t,contact,personal)
			if t.has("touch") and service.library.blocks.current(id).has(t.touch):
				personal.erase(t.touch)
				t.erase("touch")
		var actor:Node3D=t.actor.get_ref()
		if personal.has("follow") and service.company.can_fly(actor):
			cues+=". follow(via=air) allows one flight to catch up if invited to fly."
		orders.bind_order(t,personal)
		if t.has("order"):cues+=". "+orders.instructions(t.order)
		t.tools = personal
		if (personal.has("cook") or personal.has("serve") or personal.has("set_out")) and service.adapters.kitchen.hold_serving(words):
			t.store_only=true
			for key:String in ["offer_portion","serve","set_out"]:personal.erase(key)
		menus.append(t)
		var prefix := "%d %s "%[i+1,NAMES.display_name(id,id)] if _collective else ""
		details.append(prefix+cues)
	if not _chat.is_empty():
		if not _collective and not contact.is_empty() and not author_interface.is_empty():
			var contact_ticket:Dictionary=_chat.values()[0]
			contact_ticket.blocks=true
			contact_ticket.interface=author_interface.duplicate()
			_asked=words
			_instructions=TEACH.contact(contact_ticket,contact_ticket.interface)
		elif not _collective and authoring in ["readable","compact"] and contact=="":
			var ticket:Dictionary=_chat.values()[0]
			if not ticket.has("booking"):
				var owner:Node3D=ticket.actor.get_ref()
				# Available facts and the ability to observe a fact are
				# independent. Empty flour is still a valid pantry query.
				for domain:String in ["reading","kitchen","visits"]:
					if service.allowed(domain):ticket.tools.merge(service.adapters[domain].available(ticket.id,owner,false))
				if ticket.get("store_only",false):
					for key:String in ["offer_portion","serve","set_out"]:ticket.tools.erase(key)
			ticket.blocks=true
			if author_interface.is_empty():_instructions=VOCAB.card(service,ticket,words,authoring,native_tools)
			else:
				ticket.interface=author_interface.duplicate()
				_asked=words
				_instructions=TEACH.render(service,ticket,words,ticket.interface,interface_example)
		if not _collective and _instructions.is_empty():
			var t:Dictionary=_chat.values()[0]
			var brief:=OUTING.focus(words,t)
			if not brief.is_empty():
				var now:=PackedStringArray()
				for detail:String in details[0].split(". "):
					if detail.begins_with("Now ") or detail.begins_with("Company ") or detail.begins_with("Declined today "):
						now.append(detail)
				_instructions=("\n"+". ".join(now) if not now.is_empty() else "")+brief
		if _instructions.is_empty():
			for i in menus.size():
				menus[i]=_reference(menus[i],words)
			_instructions = "\n"+(GROUP if _plain_group() else GROUP_HS if _collective else INLINE)+"\n"+(TEACH.FLAT.group(menus,details,words) if _plain_group() else FORMAT.catalogue(menus,details))
			if not _collective:_instructions+=FORMAT.hint(words,menus.front())
		if booking.is_empty() and (_collective or (not game_settings and not _chat.values()[0].has("blocks"))):_instructions+="\nOptional expression holds: [face:shy 5s] or [face:sad 2t] (two of your own replies). [face:mask] hides it for this reply. [face:clear] ends it."
		metrics.inline_chars += _instructions.length()

## Filter only the documentation. Runtime permission and validation
## still use the exact unabridged, per-actor ticket.
func _reference(t:Dictionary,words:String,event:Dictionary={})->Dictionary:
	var page:=REFERENCE.documented(t,words,service,event)
	t.display_reference={"form":"v1","signatures":FORMAT.signatures(page),"owners":page.keys()}
	return page


func answered_offer(id: String, turn: int) -> bool:
	return turn==_turn and id==_addressed_id and (not _acknowledged.is_empty() or _chat.get(id,{}).get("order",{}).get("after_price",false))

func instructions(id: String, group: bool) -> String:
	if classic or not service.enabled or _turn != service.turn() or _collective != group: return ""
	if not _acknowledged.is_empty(): return "\n"+_acknowledged if group or id==_addressed_id else ""
	if _studying:return "\n"+_instructions if id==_addressed_id else ""
	if _chat.is_empty():
		if not group and not id.is_empty() and id==_addressed_id and service.allowed("perception"):
			# Already observed data only. The journal verifies observer
			# identity and expiry. Never issue an action ticket to recall it.
			var prior:String=service.adapters.perception.observe(id,service.actor(id),null)
			if prior!="":return "\n"+prior
		return ""
	if not group and not _chat.has(id): return ""
	return _instructions

## Only a live, single-actor program response gets a dedicated channel.
## An invalidated proposal cannot regain control via legacy action tags.
func authoring_turn(id:String)->bool:
	if classic or _collective or _turn!=service.turn():return false
	if _studying:return id==_addressed_id
	return _chat.has(id) and (_chat[id].has("interface") or game_settings)


func group_program()->bool:
	return not classic and _collective and _turn==service.turn() and not _chat.is_empty()


func budget(id: String, limits: Dictionary) -> void:
	if _studying and id==_addressed_id:limits.max_attempts=1
	if _chat.has(id) and _acknowledged.is_empty() and not instructions(id,false).is_empty():
		# Ordinary chat keeps its short cap. One-off tasks must fit the
		# source program as well as the model's normal response.
		var extra:=2180 if _chat.get(id,{}).has("booking") else 240
		limits.extra_output=int(limits.get("extra_output",0))+extra
		if _chat.get(id,{}).has("interface"):
			limits.companion_interface=_chat[id].interface.duplicate()
			limits.max_attempts=1
		elif native_tools and _chat.get(id,{}).has("blocks"):limits.block_tool=true

## What to tell her when a complete answer held no usable program. Empty if
## the request is over, or if the answer was her decision.
func correction(draft:String)->String:
	if _collective or _chat.size()!=1 or not service.fresh(_chat.values()[0]):return ""
	return CORRECTION.request(last_compilation,draft)


## The one further request after a refusal. The ticket, its permissions and
## her words to the player stay the same. Only the notation may change, and
## the reply is then read in the notation it was asked for.
func second_try(draft:String,prompt:String)->Dictionary:
	if game_settings or (_chat.size()==1 and (_chat.values()[0].has("touch") or _chat.values()[0].has("edit"))):return {}
	var note:=correction(draft)
	if note.is_empty():return {}
	var t:Dictionary=_chat.values()[0]
	var card:=_instructions
	if t.has("interface") and second_form!=t.interface.form and WIRE.supported(second_form,t.interface.wire) and not card.is_empty() and prompt.count(card)==1:
		t.interface=t.interface.duplicate()
		t.interface.form=second_form
		_instructions=TEACH.render(service,t,_asked,t.interface,interface_example)
		prompt=prompt.replace(card,_instructions)
		note=CORRECTION.request(last_compilation,draft,true)
	return {"prompt":prompt+note,"interface":t.get("interface",{}).duplicate()}


## What this request needs to be asked again (program_retry.gd): the ticket as
## it was granted, before an answer touched it, and the card she was shown.
func pledge()->Dictionary:
	if _collective or _chat.size()!=1 or not service.fresh(_chat.values()[0]):return {}
	var t:Dictionary=_chat.values()[0].duplicate(true)
	t.view=t.view.copy()
	return {"ticket":t,"card":_instructions,"asked":_asked,"listener":_addressed_id}


## Puts that request back for the director's current turn. False when the world,
## her body, an agreement or a setting has changed since then. A retry never has
## more than the player allowed the first time. What was switched off stays off.
func reopen(held:Dictionary)->bool:
	if classic or not service.enabled or mode=="off" or held.is_empty() or not service.renewable(held.ticket):return false
	_cancel_request()
	clear_chat()
	var t:Dictionary=held.ticket.duplicate(true)
	t.view=t.view.copy()
	for tool:String in t.get("tools",{}).keys():
		var owner:Variant=service.handlers.get(tool)
		if owner!=null and not service.allowed(str(service.adapters.find_key(owner))):t.tools.erase(tool)
	if not service.renew(t):return false
	_turn=service.turn()
	_revoked.erase(t.id)
	_collective=false
	_addressed_id=held.listener
	_instructions=held.card
	_asked=held.asked
	_chat[t.id]=t
	return true


## An accepted request came to its end, or never started (run is null). True
## when the retry message tells the player and offers another try.
func ended(nonce:int,reason:String,run:RefCounted=null)->bool:
	var retry:Variant=director.get("program_retry") if is_instance_valid(director) else null
	return retry!=null and retry.ended(nonce,reason,run)


## A genuine invitation is itself a question. It cannot be used
## to commit an unrelated action or answer on behalf of the player.
static func _invitation(doc:Dictionary,t:Dictionary,line:String)->bool:
	if t.has("order"):return CHECKOUT.question(doc,t,line)
	if not _question(line) or t.get("direction",false) or t.has("booking") or not t.has("tools"):return false
	var steps:Array=doc.get("steps",[])
	if steps.is_empty() or steps.back().has("fail") or doc.has("save") or doc.has("on") or doc.has("once"):return false
	# A wait followed by an if, loop or variable can end in a control
	# node. Check the proposing operation here, and the full program
	# including every branch in the normal typed validator.
	var tool:String=steps.back().get("tool","")
	if not t.tools.has(tool) and not (tool=="" and steps.front().get("tool")=="propose"):return false
	if tool=="borrow_player" or (tool=="propose" and steps.back().get("args",{}).get("activity")=="loan"):
		if t.get("walk",{}).get("kind","") in ["inquiry","story","glance","other","farewell","report"]:return false
		if steps.size()>1 and not OUTING.only_read(steps.slice(0,-1)):return false
		var question:=line.to_lower().strip_edges().replace("’","'")
		if OUTING.declined(question.left(-1)):return false
		return RegEx.create_from_string(r"\b(?:(?:may|could|can|shall|should) i (?:borrow|hold|take care of)|(?:would|could|will|can) you lend me|(?:would you like|do you want) me to hold)\b[^?]*\bvase\b").search(question)!=null
	var proposal:String=steps.front().get("tool","")
	if proposal in ["propose","travel","prepare_pan"]:
		if proposal not in t.tools or t.get("walk",{}).get("kind","") in ["inquiry","story","glance","other","farewell","report"]:return false
		var scope:String="journey" if proposal=="travel" else "cooking" if proposal=="prepare_pan" else steps.front().get("args",{}).get("activity","")
		# An explicit proposal can prefix a larger routine only if the
		# very next step waits for the very same player's answer.
		if steps.size()>1:
			if proposal!="propose" or steps.front().has("fail") or steps[1].get("tool")!="wait_for" or steps[1].get("args",{}).get("event")!="accepted" or steps[1].has("fail"):return false
			if scope in ["loan","reading"]:return false
		if scope not in ["loan","reading"]:
			if OUTING.declined(line.left(-1)):return false
			if proposal=="travel" and preload("res://world/companions/adapters/rail.gd").refers_to_departure(line,t):return true
			return preload("res://world/companions/spoken_offers.gd").asks(scope,line)
	if steps.size()!=1:return false
	if tool=="share_book" or (tool=="propose" and steps.back().get("args",{}).get("activity")=="reading"):
		if t.get("walk",{}).get("kind","") in ["inquiry","story","glance","other","farewell","report"]:return false
		var question:=line.to_lower().strip_edges().replace("’","'")
		if OUTING.declined(question.left(-1)):return false
		return RegEx.create_from_string(r"\b(?:(?:may|can|could|shall|should) (?:i|we)|(?:would|do|can|could|will) you (?:like|want|care|join)|want to|how about)\b[^?]*\b(?:read|reading|share (?:that|this|the|your) book)\b").search(question)!=null
	if tool=="invite_tea":
		if not t.get("walk",{}).get("plans",false):return false
		var words:=line.to_lower().strip_edges().replace("’","'")
		if OUTING.declined(words.left(-1)) or RegEx.create_from_string(r"\btea\b").search(words)==null:return false
		return RegEx.create_from_string(r"\b(?:(?:would|do|will|can|could|won't) you (?:like|care|want|come|join|be joining|stop by)|(?:want|care) to (?:come|join|have|stop by)|how about|shall we|fancy (?:joining|coming|some|a cup))\b").search(words)!=null
	return false


func _read_program(text:String,complete:bool)->Dictionary:
	var channel:=PROGRAM_CHANNEL.new()
	var ticket:Dictionary=_chat.values()[0]
	if game_settings and complete and ticket.get("interface",{}).get("form")=="python" and ticket.interface.wire=="object" and not ticket.has("edit"):
		var plain:=CHAIN.rewrite(text,ticket.tools,_now(ticket))
		ticket.written=plain!=text and not CHAIN._record(CHAIN.plain(text)).get("steps",[]).is_empty()
		text=plain
	var wire:=WIRE.new() if ticket.has("interface") else null
	var reply:Dictionary=wire.read(text,complete,ticket,service,channel) if wire!=null else channel.frame(text,complete)
	if game_settings and wire!=null and wire.error=="" and wire.raw!="" and ticket.interface.form=="python" and not ticket.has("edit"):
		var sensible:=MEND.sense(wire.raw)
		if sensible!=wire.raw:
			wire=WIRE.new()
			channel=PROGRAM_CHANNEL.new()
			reply=wire.read(JSON.stringify({"speech":reply.speech,"program":sensible}),true,ticket,service,channel)
			channel.report.repairs.append("seat search")
	var decoded:={"speech":reply.speech,"programs":{}}
	var field:String=reply.body
	var live:bool=service.fresh(ticket) and ticket.origin=="request" and ticket.get("retries",0)==0
	var doc:Dictionary=channel.read(field,ticket,service,ticket.has("blocks")) if live and not field.is_empty() else {}
	if doc.is_empty() and live and complete and game_settings and wire!=null and wire.error+channel.report.reason!="" and ticket.interface.form=="python" and not ticket.has("edit"):
		var again:=_mended(text,ticket)
		if not again.is_empty():
			reply=again.reply
			decoded.speech=reply.speech
			doc=again.doc
			if not doc.is_empty():
				channel=again.channel
				wire=null
			field=reply.body
	if live and (not field.is_empty() or not doc.is_empty()):
		var compiler:RefCounted=channel.compiler
		if compiler!=null and inspect_blocks.is_valid():inspect_blocks.call(compiler)
		if not doc.is_empty():
			var repaired:bool=not channel.report.repairs.is_empty()
			if (ticket.has("blocks") or repaired) and not _audible(reply.speech):
				channel.report.reason="missing_speech"
			elif ticket.get("walk",{}).get("kind") in ["story","other","farewell"]:
				channel.report.reason="not_addressed"
			elif CHECKOUT.lacks_transfer(ticket,doc):
				channel.report.reason="missing_handoff"
			elif ticket.get("walk",{}).get("plans",false) and not doc.get("steps",[]).is_empty() and doc.steps[0].get("tool")=="invite_tea" and not _invitation(doc,ticket,reply.speech):
				channel.report.reason="no_invitation"
			elif OUTING.answered(reply.speech,doc.get("steps",[]),ticket.get("written",false) and not ticket.has("touch")):
				decoded.programs[0]=doc
				if repaired:ticket.repaired=true
			elif (ticket.has("blocks") or repaired) and not ticket.has("booking") and (OUTING.declined(reply.speech) or _question(reply.speech)) and not _invitation(doc,ticket,reply.speech):
				channel.report.reason="no_agreement"
			else:
				decoded.programs[0]=doc
				if compiler!=null and ticket.has("blocks"):
					compiler.pin_dependencies(ticket,service.library)
					ticket.block_markers=compiler.markers
					ticket.block_proposals=compiler.proposals
				if repaired:ticket.repaired=true
	if wire!=null:wire.finish(channel.report)
	last_problem=channel.report.reason
	last_compilation=channel.report
	# Her spoken no stands, even beside a program the game can't read. It is an
	# answer, not a mistake to correct. The report keeps the program's error.
	if decoded.programs.is_empty() and CORRECTION.applies(last_problem) and _audible(reply.speech) \
			and not reply.speech.strip_edges().right(1) in ["?","？"] and OUTING.declined(reply.speech):last_problem="no_agreement"
	if not channel.report.original.is_empty() and inspect_compilation.is_valid():inspect_compilation.call(last_compilation)
	return decoded


## The same finished reply once more after the strict reader refused it. No new
## request. Every corrected version goes through the full reader and compiler.
func _mended(text:String,ticket:Dictionary)->Dictionary:
	var record:=MEND.envelope(text)
	if record.is_empty():return {}
	var out:={"reply":{"speech":record.speech,"body":""},"doc":{}}
	var fix:=MEND.new()
	var source:String=record.program
	for i in MEND.LIMIT:
		if source.is_empty():break
		var again:=WIRE.new()
		var channel:=PROGRAM_CHANNEL.new()
		var reply:Dictionary=again.read(JSON.stringify({"speech":record.speech,"program":source}),true,ticket,service,channel)
		var doc:Dictionary=channel.read(reply.body,ticket,service,true) if reply.body!="" else {}
		if not doc.is_empty() and fix.lost and MEND.idles(doc.get("steps",[])):return out
		if not doc.is_empty():
			again.finish(channel.report)
			channel.report.repairs.append_array(fix.notes)
			channel.report.repairs.append("second reading")
			return {"reply":reply,"channel":channel,"doc":doc}
		last_mend=str(channel.report.reason)+" "+str(channel.report.get("where",""))+"\n"+source
		source=fix.next(source,channel.report,ticket.tools)
	return out


static func _audible(value:String)->bool:
	# Face controls, whitespace and punctuation alone are not speech.
	var bare:=RegEx.create_from_string(r"\[[^\]]*\]").sub(value,"",true)
	return RegEx.create_from_string(r"[\p{L}\p{N}]").search(bare)!=null


## Does this label in a group reply mean this pony? Her key, her name or her number.
func _labelled(id:String,label:String)->bool:
	var name:=label.strip_edges().trim_prefix("speaker").trim_prefix("pony").strip_edges().trim_prefix("=").trim_prefix("#").strip_edges()
	name=name.trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'").trim_prefix("*").trim_suffix("*").trim_prefix("*").trim_suffix("*").strip_edges()
	if name.is_empty():return false
	if name.is_valid_int():return int(name)-1==int(_chat[id].get("slot",-1))
	if name.to_lower().replace(" ","_")==id:return true
	var group:Variant=director.get("group") if is_instance_valid(director) else null
	return group is Object and group.has_method("_member") and group._member(name)==id


## Plans in a group reply that name their pony, or stand right under her line,
## get the number the reader wants. A plan nobody can be matched to stays as it is
## and runs nothing.
func _numbered(text:String)->String:
	var out:=""
	var at:=0
	for m:RegExMatch in RegEx.create_from_string(r"(?ms)^[ \t]*<plan\b[ \t:]*([^>\n]*)>(.*?)</plan[^>\n]*>").search_all(text):
		out+=text.substr(at,m.get_start()-at)
		at=m.get_end()
		var label:=m.get_string(1).strip_edges()
		if label=="":
			var above:=out.strip_edges().get_slice("\n",out.strip_edges().count("\n"))
			label=above.left(above.find(":")).trim_prefix("-") if above.find(":")>0 else ""
		var owner:=""
		for id:String in _chat:
			if _labelled(id,label):owner=id
		if owner=="" or "<plan" in m.get_string(2):
			out+=m.get_string()
			continue
		var body:=m.get_string(2).strip_edges()
		var chained:=_chained(body,_chat[owner])
		if chained!="":body=chained
		elif PROGRAM.decode(body).is_empty():body=MEND.group_body(body)
		out+="<plan %d>%s</plan>"%[int(_chat[owner].slot)+1,body]
	return out+text.substr(at)


func _now(t:Dictionary)->Dictionary:
	var speaker:Node3D=t.actor.get_ref()
	return {"indoors":is_instance_valid(speaker) and speaker.has_method("_indoors") and speaker._indoors(speaker.global_position),
		"following":service.paired(t.id) and service.members[t.id].mode=="follow","spending":t.get("spending",{}),
		"seated":is_instance_valid(speaker) and speaker.has_meta("seated"),"staying":OUTING.asked_to_stay(_words),"words":_words}


## One pony's plan in a group, written as plain tools, as a checked document. "" for the other notations.
func _chained(body:String,ticket:Dictionary)->String:
	var text:=CHAIN.halfwidth(body).strip_edges()
	if text.begins_with("{") and not "\"do\"" in text and not "\"steps\"" in text or not text.begins_with("{") and not text.begins_with("[") and not CHAIN._flat(text):return ""
	var rows:Variant=CHAIN._json(text) if text[0] in ["{","["] else text
	if rows is Dictionary:rows=rows.get("do",rows.get("steps"))
	if rows is Dictionary or rows is Array and rows.any(func(r:Variant)->bool:return r is Dictionary and r.has("args") and r.get("tool") in ticket.tools and not CHAIN.WORDS.has(r.tool)):return ""
	var source:String=CHAIN.new().know(_now(ticket)).translate(CHAIN._list(rows),ticket.tools)
	if source=="":return ""
	ticket.written=true
	var trial:=ticket.duplicate()
	trial.interface={"form":"python","wire":"object","guide":true,"compact_names":false}
	var found:=_mended(JSON.stringify({"speech":"Sure.","program":source}),trial)
	return JSON.stringify(found.doc) if not found.get("doc",{}).is_empty() else ""


## What this speaker says in the reply. A group reply is one line per beat, "speaker: words".
func _line_of(id:String,text:String)->String:
	if not _collective:return text
	var group:Variant=director.get("group") if is_instance_valid(director) else null
	var said:=PackedStringArray()
	for row:String in text.split("\n",false):
		var line:=row.strip_edges().trim_prefix("-").strip_edges()
		var colon:=line.find(":")
		if colon<=0:continue
		var label:=line.left(colon).strip_edges()
		if label.to_lower().replace(" ","_")==id or group is Object and group.has_method("_member") and group._member(label)==id:
			said.append(line.substr(colon+1).strip_edges())
	return RegEx.create_from_string(r"\[[^\]]*\]").sub(" ".join(said),"",true).strip_edges()


## He asked her along and she comes, but her plan is missing or unreadable. follow() is the whole plan of such
## a walk, so she just comes. She must have chosen it: her own broken program calls follow, or her words agree
## by the check that used to end the turn with an error (pony_intent_consistency.gd).
const FOLLOW:={"version":1,"goal":"follow","steps":[{"tool":"follow","args":{}}]}

func _supply_walk(id:String,t:Dictionary,line:String)->bool:
	if not game_settings:return false   # The notation comparisons count her own plans only.
	if t.get("walk",{}).get("kind","") not in ["along",""] or not t.get("tools",{}).has("follow") or t.has("touch") or t.has("order") or t.has("booking"):return false
	if not service.fresh(t) or not _audible(line) or last_problem in ["no_agreement","not_addressed"]:return false
	var spoken:=OUTING.statement(line)
	if spoken=="" or OUTING.declined(spoken):return false
	var tried:bool=not _collective and last_problem!="" and RegEx.create_from_string(r"\bfollow\s*\(").search(str(last_compilation.get("original","")))!=null
	if not tried and INTENT.missing(_words,spoken,[])=="":return false
	_staged[id]=FOLLOW.duplicate(true)
	t.agreed_walk=true
	t.question=false
	t.walk_declined=false
	service.quietly(id,"follow","supplied")
	return true


func _debug_event(ticket: Dictionary, stage: String, value: String) -> void:
	if is_instance_valid(director) and "program_debug" in director and ticket.has("nonce"):
		director.program_debug.event(ticket.epoch,ticket.nonce,stage,value)


func _debug_reply(text: String, group: bool, complete: bool, decoded: Dictionary) -> void:
	if not is_instance_valid(director) or not "program_debug" in director: return
	var journal: RefCounted = director.get("program_debug")
	if journal == null: return
	var raw := ""
	var client: Node = director.get("llm")
	if is_instance_valid(client) and "assistant_output" in client: raw = client.assistant_output
	var who: String = str(director.get("_current")) if not group else "group"
	var status := "No program" if decoded.programs.is_empty() else "Compiled · Awaiting delivery"
	if last_problem != "": status = last_problem
	if not complete: status = "Incomplete reply"
	var report := last_compilation
	if report.is_empty() and not decoded.programs.is_empty(): report = {"instructions":decoded.programs}
	var channel := "Group" if group else "Dialogue"
	if not group and "_direction_turn" in director and director._direction_turn == service.turn(): channel = "OOC"
	journal.record(who,service.turn(),channel,raw,text,status,report,_chat.values())


func extract(text: String, group: bool, complete: bool) -> String:
	last_problem=""
	for t:Dictionary in _chat.values():
		for k:String in ["skill_versions","block_versions","block_proposals","block_markers","repaired"]:t.erase(k)
	last_compilation={}
	var decoded:Dictionary
	if not group and not _collective and not classic and service.enabled and service.turn()==_turn and _chat.size()==1:
		decoded=_read_program(text,complete)
	else:
		if game_settings and not group and complete:text=CHAIN.spoken(text)
		decoded=FORMAT.split(_numbered(text) if group and _collective and complete and game_settings else text,group,complete)
		# A group reply has one numbered v1 program per speaker. Use
		# that speaker's full checked menu, never a union or the shorter
		# reference list. Do not stage malformed or unaddressed slots.
		var admitted:={}
		if group and _collective and complete and not classic and service.enabled and service.turn()==_turn:
			for t:Dictionary in _chat.values():
				if not decoded.programs.has(t.slot) or not service.fresh(t):continue
				var plan:Dictionary=decoded.programs[t.slot]
				var why:=PROGRAM.new().start(plan,t.tools,service.predicates,service.library.current(t.id),t.view.handles(),service.result_types)
				if why=="":
					admitted[t.slot]=plan
				else:
					last_problem=why
					_debug_event(t,"Validation",why)
		decoded.programs=admitted
	_debug_reply(text,group,complete,decoded)
	_staged.clear()
	if classic or not service.enabled or _turn != service.turn() or _collective != group: return decoded.speech
	if not decoded.programs.is_empty() and not group and not _audible(decoded.speech):return decoded.speech
	for id: String in _chat:
		var t: Dictionary = _chat[id]
		var price_only:bool=not group and complete and last_problem=="" and t.has("order") and not decoded.programs.has(t.slot) and CHECKOUT.question({},t,str(decoded.speech))
		if not decoded.programs.has(t.slot) and not price_only:continue
		if not service.fresh(t):
			metrics.stale += 1
			continue
		_staged[id] = {} if price_only else decoded.programs[t.slot]
		t.question=not group and _question(str(decoded.speech))
		t.proposed=not group and (t.question or t.has("order")) and _invitation(_staged[id],t,str(decoded.speech))
		if t.has("order"):t.single_price=t.question and t.proposed
		if t.has("booking"):t.deferred_decline=service.promises.refusal(decoded.speech)
		if not group and not t.walk.is_empty():t.walk_declined=OUTING.declined(str(decoded.speech))
		t.agreed_walk=not price_only and OUTING.answered(_line_of(id,str(decoded.speech)),_staged[id].get("steps",[]),t.get("written",false) and not t.has("touch") and not t.has("order"))
		if t.agreed_walk:
			t.question=false
			t.walk_declined=false
		if t.has("touch"):t.declined_contact=CLOSE_REQUEST.declined(str(decoded.speech))
	if complete:
		for id:String in _chat:
			if not _staged.has(id) and _supply_walk(id,_chat[id],_line_of(id,str(decoded.speech))) and not group:last_problem=""
	# In the game's talk she still says her line when her plan is unreadable. The plan is dropped and logged.
	# The notation comparisons (second_try) keep the refusal.
	if game_settings and not group and complete and last_problem!="" and CORRECTION.applies(last_problem) and last_problem!="not_addressed" and _audible(decoded.speech) \
			and preload("res://world/companions/program_retry.gd").hushed(is_instance_valid(director) and director.get("_direction_turn")==_turn):
		service.quietly(str(_chat.keys()[0]) if not _chat.is_empty() else "","plan",last_problem)
		last_problem=""
	return decoded.speech

func staged(id: String) -> bool:
	return not classic and _staged.has(id) and _turn == service.turn()

static func _question(line:String)->bool:
	var words:=line.strip_edges()
	return (words.ends_with("?") or words.ends_with("？")) and words.count("?")+words.count("？")==1


## The speech owner can split one reply into several voiced sentences.
## Only completed beats heard by this listener on this ticket count.
func heard_part(id:String,witnessed:bool,words:String)->void:
	if _collective or not staged(id):return
	var t:Dictionary=_chat.get(id,{})
	if not t.has("order") or t.get("missed_offer",false):return
	var prior:String=t.get("offer_lines","")
	var line:=words.strip_edges()
	if not witnessed or not _audible(line) or prior.length()+line.length()>1200 or OUTING.declined(line.trim_suffix("?").trim_suffix("？")):
		t.missed_offer=true
		return
	t.offer_lines=prior+line+" "


func delivered(id: String, witnessed: bool, last_spoken:Variant=null) -> void:
	if not staged(id): return
	var data: Dictionary = _staged[id]
	_staged.erase(id)
	var ticket: Dictionary = _chat.get(id,{})
	_chat.erase(id)
	if ticket.get("missed_offer",false):witnessed=false
	if ticket.has("offer_lines") and last_spoken is String:
		var last:String=last_spoken.strip_edges()
		if not _audible(last) or OUTING.declined(last.trim_suffix("?").trim_suffix("？")):witnessed=false
		else:last_spoken=ticket.offer_lines+last
	if not witnessed or not service.fresh(ticket) or last_spoken is String and not _audible(last_spoken):
		_debug_event(ticket,"Delivery","Interrupted or stale")
		service.abandon(ticket)
		metrics.stale += 1
		return
	ticket.spoken_turn=_turn
	ticket.spoken_group=_collective
	# Check the words that survived voice splitting, action tags and
	# repeat filtering. Another speaker's question is never shared.
	var agreed:bool=ticket.get("agreed_walk",false) and (not last_spoken is String or OUTING.statement(last_spoken)=="" or not OUTING.declined(OUTING.statement(last_spoken)))
	if last_spoken is String:ticket.question=_question(last_spoken) and not agreed
	elif _collective:ticket.question=false
	if last_spoken is String and ticket.get("walk",{}).get("plans",false) and not data.get("steps",[]).is_empty() and data.steps[0].get("tool")=="invite_tea" and not _invitation(data,ticket,last_spoken):
		service.abandon(ticket)
		_debug_event(ticket,"Delivery","No invitation heard")
		return
	# The spoken refusal wins in every program format. In a group
	# evaluate only this speaker's heard line, never the shared text.
	if (ticket.has("edit") or ticket.has("revise")) and not EDIT.agreed(last_spoken):
		service.abandon(ticket)
		_debug_event(ticket,"Delivery","No edit agreed")
		return
	if game_settings or last_spoken is String or ticket.has("interface") or ticket.has("block_versions") or ticket.get("repaired",false):
		var invitation:bool=(_collective or ticket.get("proposed",false)) and last_spoken is String and _invitation(data,ticket,last_spoken)
		ticket.inviting=invitation
		if ticket.has("order"):ticket.price_question=invitation and ticket.get("single_price",false) and _question(last_spoken)
		if not invitation and (ticket.get("proposed",false) or ((game_settings or ticket.has("blocks")) and not last_spoken is String) or ticket.question or (last_spoken is String and not agreed and not ticket.has("booking") and OUTING.declined(last_spoken))):
			service.abandon(ticket)
			_debug_event(ticket, "Delivery", "Declined")
			service.trace(id,"plan","declined")
			return
	if ticket.has("order") and ticket.get("inviting",false) and CHECKOUT.proposal_only(data):
		var offered:=CHECKOUT.propose_price(service,ticket,data)
		service.abandon(ticket)
		_debug_event(ticket,"Delivery","Price proposed" if offered else "Interrupted or stale")
		return
	if ticket.has("booking"):
		ticket.confirmed=service.promises.confirms(ticket,last_spoken)
	if not ticket.get("walk",{}).is_empty():
		if last_spoken is String:ticket.walk_declined=not agreed and (ticket.get("walk_declined",false) or OUTING.declined(last_spoken))
		elif _collective:ticket.walk_declined=true
	if ticket.has("passage") and not last_spoken is String:
		service.abandon(ticket)
		_debug_event(ticket,"Delivery","No ride agreement heard")
		return
	if ticket.has("touch") and last_spoken is String:
		ticket.declined_contact=ticket.get("declined_contact",true) or CLOSE_REQUEST.declined(last_spoken)
	var result: String = service.submit(ticket,data)
	if data.get("steps",[]).size()==1 and data.steps[0].get("tool")=="answer":
		_debug_event(ticket,"Delivery","Decision recorded" if result=="ok" else result)
	else:_debug_event(ticket, "Start", result)
	if result in ["ok","valid"]:
		metrics.inline += 1
	elif result in ["not_addressed","wrong_destination","wrong_leader"] or (result=="declined" and not ticket.get("walk",{}).is_empty()):
		service.trace(id,"outing",result)
		ended(ticket.nonce,result)
	elif ticket.has("touch") and result in ["declined","busy"]:
		service.trace(id,ticket.touch,result)
	else:
		metrics.invalid += 1
		service.trace(id,"plan",result)
		if not ended(ticket.nonce,result) and result!="carrying":service.quietly(id,"plan",result)

func _context(t: Dictionary, offered: Dictionary, personal: bool) -> String:
	var lines := PackedStringArray()
	var id: String = t.id
	var pony: Node3D = t.actor.get_ref()
	var shared:bool=_collective and t.origin=="request"
	var facts: Dictionary = {} if shared else service.facts(id,pony)
	var active := PackedStringArray()
	for key in facts:
		if facts[key] == true: active.append(key)
	if not active.is_empty(): lines.append("Now "+",".join(active))
	if personal:
		var tastes := TASTES.taste(id)
		var likes := PackedStringArray(tastes.get("love",[])+tastes.get("like",[]))
		if not likes.is_empty(): lines.append("You enjoy "+", ".join(likes.slice(0,5)))
	if service.paired(id):
		var member: Dictionary = service.members[id]
		lines.append("Company "+str(member.mode)+(" to "+str(member.destination) if member.has("destination") else ""))
	if service.offers.has(id): lines.append("Invitation "+str(service.offers[id].scope)+(" from player" if service.offers[id].from_player else " unanswered"))
	var declined: Array = service.declined(id)
	if not declined.is_empty(): lines.append("Declined today "+", ".join(declined))
	for domain in service.adapters:
		if not service.allowed(domain): continue
		# Mention a hosted gathering only in reply to a question about
		# plans. Never suggest it just because the host is nearby.
		if domain=="occasion" and not t.get("walk",{}).get("plans",false):continue
		var adapter: RefCounted = service.adapters[domain]
		var cue: String = adapter.observe(id,pony,t.view)
		if domain=="rail": t.departure=adapter.departure(pony)
		if domain=="reading":t.reading_source=adapter.readers.shared_source(id)
		if not shared and not cue.is_empty():
			var detail := cue.left(330)
			if cue.length()>330 and detail.rfind(". ")>100: detail=detail.left(detail.rfind(". ")+1)
			lines.append(detail)
		if domain in ["places","company","perception","abilities"] or (domain=="stations" and authoring in ["compact","readable"]) or not cue.is_empty():
			offered.merge(adapter.available(id,pony,personal))
	service.library.blocks.reserve_names(id,offered)
	# No learned names, previous outcomes, observation handles, private
	# holdings, past refusals or remembered information in a group card.
	if shared:return ""
	var shortlist: Array = t.view.visible()
	if not shortlist.is_empty(): lines.append("Nearby "+JSON.stringify(shortlist).left(380))
	var book: Dictionary = service.library.current(id)
	if not book.is_empty():
		lines.append("call(name) "+", ".join(PackedStringArray(book.keys())))
		if personal:
			var recent: Array = service.library.history.get(id,[])
			var routine: Dictionary = book.get(recent.back().goal if not recent.is_empty() else "",book.values()[-1])
			var code := JSON.stringify(routine)
			if code.length()<=1500:
				lines.append("One you know "+code)
				t.reviewing=routine
	var history: Array = service.library.history.get(id,[])
	if not history.is_empty():
		var last: Dictionary = history.back()
		lines.append("Last "+last.goal+" "+last.result+" "+last.reason)
	return ". ".join(lines)

func _available(key: String, limit: int) -> bool:
	var times: Array = _spent[key]
	while not times.is_empty() and times[0] <= service.now-HOURLY: times.pop_front()
	return times.size() < limit

func _ready_for(id: String, p: Node3D) -> bool:
	if service.allowed("music") and service.adapters.music.personal.has(id): return false
	if p == null or service.interrupted(id,p) or service.occupied(id) or service.runs.has(id) or service._tickets.has(id) or service.paired(id) or service.offers.has(id): return false
	var nav := p.get_node_or_null("Navigator")
	if nav == null or p.has_meta("seating") or p.has_meta("express_passenger"): return false
	var day: Node = service.game.get_node_or_null("DayRunner")
	if day!=null and (day.held.has(id) or day._starts.has(id) or day._talking(id)): return false
	if day!=null and day.cards.has(id):
		var card: Dictionary = day.cards[id]
		if card.get("action")!=null: return false
		if card.index < card.steps.size():
			var step: Dictionary = card.steps[card.index]
			if step.get("fixed",false) and float(step.start)<=day._card_hours()+.25: return false
	var owner := str(nav.command_owner)
	return owner.is_empty() or owner.begins_with("life:") or owner=="rest_after_command"

## Only the perception owner supplies the short-lived serial. Neither
## an observation's text nor another resident's conclusion is a program.
func observed(id:String,observer:Node3D,row:Dictionary)->void:
	if classic or row.is_empty() or not service.allowed("perception") or service.glances.has(id):return
	var event:=""
	if row.kind=="arrival" and row.source=="sight" and row.witnessed:
		var other:String=row.other
		if other.is_empty() or other=="player":return
		if row.state in ["expected","returning","customer","present"] and service.library.listens(id,"friend_arrived") and service.neighbours.access.friend_of(id,other):
			event="friend_arrived"
		elif row.state!="returning" and service.library.listens(id,"visitor_arrived"):event="visitor_arrived"
	elif row.kind in ["sound","knock","disturbance"] and row.source=="hearing" and service.library.listens(id,"heard_sound"):
		event="heard_sound"
	if event.is_empty() or observer!=service.actor(id) or quiet_requested() or _chat.has(id):return
	if not is_same(service.neighbours.book.lookup(id,observer,row.serial),row):return
	_opportunity(id,event,row.serial)


func opportunity(id: String, event: String) -> bool:
	# Keep existing, explicit gameplay and mod opportunities separate
	# from ambient observations. Public events cannot mint a stimulus.
	if event in PROGRAM.INQUIRY_EVENTS:return false
	return _opportunity(id,event,0)


func _opportunity(id:String,event:String,stimulus:int)->bool:
	if classic or not service.enabled or event not in PROGRAM.EVENTS or event=="manual": return false
	var pony: Node3D = service.actor(id)
	if stimulus>0 and event in PROGRAM.INQUIRY_EVENTS:
		# A private read may run alongside an existing job. Leave any
		# unresolved answer, current glance and physical reservation alone.
		if service.interrupted(id,pony) or service._tickets.has(id) or service.glances.has(id) or service.offers.has(id):return false
	elif not _ready_for(id,pony):return false
	var key := id+"/"+event
	if _seen.get(key) == service.day(): return false
	var reuse: Dictionary = service.library.take_trial(id,event)
	if reuse.is_empty(): reuse = service.library.for_event(id,event)
	if not reuse.is_empty():
		_seen[key] = service.day()
		var t:Dictionary=service.ticket(id,"routine")
		if stimulus>0:
			t.stimulus=stimulus
			t.event=event
		var result: String = service.submit(t,reuse)
		if result == "ok": metrics.reused += 1
		else: service.trace(id,"routine",result)
		return result == "ok"
	if stimulus>0:return false
	if quiet_requested() or mode != "full" or not _available("idea",ideas) or not _queue.is_empty() or not _active.is_empty(): return false
	if not service.VIEW.near(pony,service.player(),22.): return false
	_seen[key] = service.day()
	_queue.append({"id":id,"event":event,"since":service.now,"retries":0,"rev":service.revision(id)})
	return true

## No timer per resident. Two already-live residents per sample at most.
func _sample() -> void:
	var population: Node = service.game.get("population")
	if population == null or population.live.is_empty(): return
	var live: Dictionary = population.live
	var ids := live.keys()
	for i in mini(ids.size(),2):
		_cursor = (_cursor+1)%ids.size()
		var id: String = ids[_cursor]
		var pony: Node3D = service.actor(id)
		if pony == null: continue
		var near: bool = service.VIEW.near(pony,service.player(),9.)
		var was: Dictionary = _prior.get(id,{})
		if not near and service.library.current(id).is_empty():
			_prior[id] = {"near":false}
			continue
		var nav := pony.get_node_or_null("Navigator")
		var on_shift := nav != null and str(nav.command_owner).begins_with("day:")
		var home: bool = service.facts(id,pony).at_home
		var trip := pony.has_meta("express_passenger")
		_prior[id] = {"near":near,"home":home,"busy":on_shift,"trip":trip}
		if not _ready_for(id,pony): continue
		var event := ""
		if was.get("busy",false) and not on_shift: event = "shift_end"
		elif was.get("trip",false) and not trip: event = "after_trip"
		elif home and service.hour() >= 6. and service.hour() < 11. and _seen.get(id+"/free_morning")!=service.day(): event = "free_morning"
		elif home and was.has("home") and not was.home: event = "home_arrival"
		# Simply crossing the proximity radius is never an invitation.
		# An explicit friend_arrived event is still available to a real visit.
		elif home and not was.is_empty(): event = "quiet"
		if event != "": opportunity(id,event)

func after(run: RefCounted, result: String) -> void:
	if run.directed or not run.order.is_empty(): return
	if result in ["decline","declined"]: metrics.declined += 1
	# A replay always ends locally. Its observed failure can inform a
	# separate, budgeted future opportunity or explicit conversation.
	if classic or run.origin in ["routine","promise"]: return
	if result not in ["occupied","unreachable","too_narrow","target_changed","out_of_sight","out_of_reach","no_seats","no_door","no_ingredients","missing_copy","no_space","ask","busy"]: return
	if run.one_shot or run.origin in ["direct","resume"] or mode!="full" or ideas<=0 or run.retries >= MAX_REPLANS or not _available("repair",MAX_REPLANS):
		if run.origin in ["request","repair"]: service.quietly(run.id,"plan",result)
		return
	if _queue.size() >= 4: return
	_queue.push_front({"id":run.id,"event":result,"goal":run.goal,"last":run.last_op,"since":service.now,
		"rev":service.revision(run.id),"retries":run.retries+1,"actor":weakref(run.actor),"turn":service.turn(),"own":run.origin in ["routine","self"]})

func tick(now: float) -> void:
	if not _morning.is_empty() and (now >= _morning.due or quiet_requested()): _stop_morning()
	if classic: return
	if not _active.is_empty() and not service.fresh(_active): _cancel_request()
	if now >= _scan_at and not service._manual_clock:
		_scan_at = now+3.
		_sample()
	if quiet_requested() or mode != "full" or ideas<=0 or _queue.is_empty() or not _active.is_empty() or not is_instance_valid(director): return
	if director.state != "idle" or director.llm.busy or director.get("_authored_active") or director.get("_pending_speech"): return
	if is_instance_valid(director.get("speech")) and director.speech.get("state") == "hearing": return
	var event: Dictionary = _queue.pop_front()
	var id: String = event.id
	if now-event.since>20. or service.revision(id)!=event.rev or service.runs.has(id) or service._tickets.has(id): return
	var repair: bool = event.retries>0
	if repair and (event.actor.get_ref()!=service.actor(id) or service.turn()!=event.turn):return
	var category := "repair" if repair else "idea"
	if not _available(category,MAX_REPLANS if repair else ideas): return
	if not repair and not _ready_for(id,service.actor(id)): return
	if not service.VIEW.near(service.actor(id),service.player(),24.): return
	var t: Dictionary = service.ticket(id,"self" if event.get("own",not repair) else "repair",event.retries)
	if t.is_empty(): return
	var available := {}
	var situation := _context(t,available,t.origin=="self")
	if repair:
		for tool:String in available.keys():
			if tool not in RECOVERY:available.erase(tool)
	t.tools = available
	if not repair: t.event = event.event
	var page:=_reference(t,"",event)
	var prompt: String
	if repair:
		prompt = REPAIR+"\n"+FORMAT.catalogue([page],PackedStringArray())
	else:
		prompt = EVENTS.replace("EVENT",event.event)+"\n"+FORMAT.catalogue([page],PackedStringArray())
		if authoring in ["compact","readable"] and available.has("survey"):
			prompt+="\nYou may instead investigate locally. An observation alone is useful. One program, e.g. HB each x in survey(nearby) {check(x)}. Choose people, furniture, objects or changes. Your own observations can inform a later turn."
		if event.event=="quiet" and available.has("find") and available.has("inspect"):
			prompt+='\nOptional personal observation instead of acting now: {"hs":"save listen_here on heard_sound hits=find(event,trigger); for e in hits { r=inspect(e) }"}. heard_sound and visitor_arrived are read-only. Pass if nothing matters.'
		if not service.library.current(id).is_empty():
			prompt += '\ncall(name) reuses a routine. Save the same name to revise after success. Keep its original event to defer. To retire or restore use {"version":1,"retire":"name"} or {"version":1,"restore":"name"}.'
	var cue := "You are %s. %02d:%02d. Event %s. %s" % [NAMES.display_name(id,id),int(service.hour()),int(fmod(service.hour(),1.)*60.),event.event,situation]
	if repair: cue += "\nGoal "+event.goal+", last step "+event.last+"."
	var limits := {"purpose":"companion_"+category,"max_attempts":1,"output_tokens":420,"extra_output":320,
		"input_bytes":8192,"reasoning_room":1024,"routine_tool":native_tools and not _native_failed}
	_active = t
	metrics.peak_wait_ms = maxi(metrics.peak_wait_ms,int(1000*(now-float(event.since))))
	_spent[category].append(now)
	if director.llm.complete_limited(prompt,[{"role":"user","content":cue}],_reply.bind(t),limits):
		if repair: metrics.repairs += 1
		else: metrics.ideas += 1
	else:
		_active = {}
		service.abandon(t)
		_spent[category].pop_back()

## Preemptible, like an idea. Spend at most the shared morning allowance,
## with no catch-up or hidden retry after an older save is opened.
func morning(town: Node) -> void:
	if not morning_enabled or mode!="full" or classic or not service.enabled or ideas<1:return
	if not _morning.is_empty() or not _active.is_empty() or not _chat.is_empty() or not _queue.is_empty():return
	if not is_instance_valid(director) or not is_instance_valid(director.get("llm")) or not town.ready_today():return
	if director.state!="idle" or director.llm.busy or director.get("_authored_active") or director.get("_pending_speech"):return
	if is_instance_valid(director.get("speech")) and director.speech.get("state")=="hearing":return
	if not _available("idea",ideas) or quiet_requested() or town.menu.is_empty():return
	var row: Dictionary=town.data()
	if row.batch!="local" or row.has("asked") or service.day()!=row.day or service.hour()<5. or service.hour()>=9.2:return
	if not town.menu.groups.values().any(func(options: Array)->bool:return options.size()>1):return
	var packet:=PUBLIC_PLAN.packet(town.menu,town.roles)
	row.asked=true
	town.changed()
	if packet.to_utf8_buffer().size()>1800 or not WINDOW.take(town.context,service.day()):
		metrics.plans_skipped+=1
		return
	_window+=1
	var serial:=_window
	_morning={"town":weakref(town),"epoch":service.epoch,"day":service.day(),"serial":serial,"due":service.now+42.}
	row.batch="pending"
	var limits:={"purpose":"companion_public_day","max_attempts":1,"output_tokens":100,"extra_output":64,"input_bytes":2560,"reasoning_room":512}
	_spent.idea.append(service.now)
	if director.llm.complete_limited(PUBLIC_PLAN.SYSTEM,[{"role":"user","content":packet}],_plan_ready.bind(serial),limits):
		metrics.planning+=1
	else:
		_spent.idea.pop_back()
		_plan_ready("","unavailable",serial)


func _stop_morning() -> void:
	if _morning.is_empty():return
	_plan_ready("","cancelled",_morning.serial)
	if is_instance_valid(director) and is_instance_valid(director.get("llm")) and director.llm.busy and director.llm.last_purpose=="companion_public_day":
		director.llm.cancel()


func _plan_ready(text: String,error: String,serial: int) -> void:
	if _morning.get("serial")!=serial:return
	var window:=_morning
	_morning={}
	var town: Node=window.town.get_ref()
	if town==null or not town.ready_today() or window.epoch!=service.epoch or window.day!=service.day():return
	var row: Dictionary=town.data()
	if row.get("batch")!="pending":return
	var used:=false
	if error.is_empty() and service.enabled and not classic and mode=="full" and morning_enabled and service.now<window.due:
		var picks:=PUBLIC_PLAN.decode(town.menu,text)
		used=PUBLIC_PLAN.apply(town.menu,row,town.roster(window.day),picks,service.hour())
	if used:metrics.plans_used+=1
	else:
		row.batch="local"
		metrics.plans_skipped+=1
	town.changed()


func _reply(text: String, error: String, t: Dictionary) -> void:
	if _active.get("nonce") != t.nonce or not service.fresh(t):
		metrics.stale += 1
		return
	_active = {}
	if classic or not error.is_empty() or mode!="full":
		if native_tools: _native_failed = true
		service.abandon(t)
		service.trace(t.id,"decision","model_offline")
		return
	var doc:Dictionary
	# The autonomous channel has no spoken text. Permit read-only
	# investigations even when the actor has no assigned job. Reuse an
	# already budgeted opportunity. Never schedule a model turn per look.
	if authoring in ["compact","readable"] and FORMAT.is_blocks(text.strip_edges()) and t.origin=="self":
		var compiler:=BLOCKS.new()
		doc=compiler.compile(text,t.tools,service.predicates,service.result_types,service.library.blocks.current(t.id),service.library.visible_skills(t.id,t.tools))
		compiler.pin_dependencies(t,service.library)
		if doc.has("once") or not compiler.proposals.is_empty():doc={}
	else:doc=FORMAT.decision(text)
	var result: String = service.submit(t,doc)
	if is_instance_valid(director) and "program_debug" in director:
		director.program_debug.record(t.id,service.turn(),"Autonomous","",text,result,{"instructions":doc},[t])
	if result not in ["valid","ok"]:
		metrics.invalid += 1
		service.trace(t.id,"decision",result)

func quiet_requested() -> bool:
	return is_instance_valid(service) and service.allowed("music") and not service.adapters.music.quiet.is_empty()

func may_interrupt() -> bool:
	return not quiet_requested() and _available("interrupt",interruptions)

func count_interrupt() -> void:
	_spent.interrupt.append(service.now)
	metrics.interruptions += 1

func checkpoint() -> Dictionary:
	var remaining := {}
	for key in _spent:
		var rows := []
		for instant in _spent[key]:
			if instant > service.now-HOURLY: rows.append(instant+HOURLY-service.now)
		remaining[key] = rows
	return {"budget":remaining,"events":_seen.duplicate()}

func restore(data: Dictionary) -> void:
	if data.get("events") is Dictionary:
		for key in data.events:
			if key is String and key.length()<=128 and PROGRAM.number(data.events[key],0,999999): _seen[key]=int(data.events[key])
	if data.get("budget") is Dictionary:
		for key in _spent:
			var rows: Variant = data.budget.get(key)
			if not rows is Array: continue
			for amount in rows.slice(0,12):
				if PROGRAM.number(amount,0.,HOURLY): _spent[key].append(service.now+float(amount)-HOURLY)
			_spent[key].sort()
