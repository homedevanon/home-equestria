extends Node3D
## The book in Town Hall records a ceremony the couple actually attended.
## The relationship owner alone records marriage and authorises an outing.
const ID := "civic:town_hall"
const KEY := "registry_signatures"
const NAMES := preload("res://world/names/names.gd")
const OBSERVED := preload("res://world/companions/observations.gd")
const INTENT := preload("res://world/relationships/relationship_intent.gd")
const CHIMES := preload("res://world/audio/soundscape/chimes.ogg")
const PEN := preload("res://world/relationships/registry/signing.gd")
const OWNER := "wedding:register"
const SPOT := Vector3(.69,0,.364)
const APPROACH := .347
var _pen := PEN.new()
const MAX_LINES := 128
const NEAR := 3.4
const TIMEOUT := 28.
const OFFER_SECONDS := 30.
const HAND := preload("res://world/books/fonts/Fondamento.res")
const LETTER := preload("res://world/books/fonts/AtkinsonHyperlegible-Bold.ttf")
var hall: Node3D
var runtime: Node
var _pages: Array[Label3D] = []
var _stamp: Label3D
var _offer := {}
var _pair := {}
var active := false
var _beat := 0.
var _chime: AudioStreamPlayer3D

static func find(tree: SceneTree) -> Node:
	return tree.get_first_node_in_group("town_register") if tree != null else null

static func register_words(text: String) -> bool:
	return INTENT.matches(text,"^(will you |would you like to |shall we |can we |could we |let's |let us )(sign (the |our )(marriage |wedding )?register|renew our vows|have our ceremony)( here| together| with me)?$")

func setup(room: Node3D) -> void:
	hall = room
	name = "MarriageRegister"
	room.add_child(self)
	add_to_group("town_register")
	# Keep metre dimensions under both the authored and bundled town transforms.
	global_transform = room.global_transform.orthonormalized() * Transform3D(Basis(Vector3.UP,-PI*.5),Vector3(3.91,.794,.23))
	var visual := MeshInstance3D.new()
	visual.name = "WeddingBower"
	visual.mesh = load("res://world/relationships/registry/bower_mesh.res")
	visual.visibility_range_end = 42.
	add_child(visual)
	add_child(_pen)
	# A small, shadowless bounce keeps the shaded page legible at dusk.
	var fill := OmniLight3D.new()
	fill.name = "PaperLight"
	fill.position = Vector3(0,2.58,1.01)
	fill.light_color = Color("ffdfa9")
	fill.light_energy = .93
	fill.omni_range = 3.94
	fill.omni_attenuation = .87
	fill.distance_fade_enabled = true
	fill.distance_fade_begin = 9.
	fill.distance_fade_length = 3.
	add_child(fill)
	var stand := StaticBody3D.new()
	stand.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = load("res://world/relationships/registry/bower_collision.res")
	stand.add_child(shape)
	add_child(stand)
	for x in [-.216,.216]:
		var ink := Label3D.new()
		ink.name = "Signature"
		ink.font = HAND
		ink.font_size = 64
		ink.modulate = Color("4a2946")
		ink.outline_size = 0
		ink.shaded = false
		ink.rotation.x = -PI*.5
		ink.position = Vector3(x,1.090,-.479)
		ink.visibility_range_end = 7.
		add_child(ink)
		_pages.append(ink)
	_stamp = Label3D.new()
	_stamp.font = LETTER
	_stamp.font_size = 58
	_stamp.pixel_size = .000417
	_stamp.modulate = Color("7b4130")
	_stamp.outline_size = 0
	_stamp.rotation.x = -PI*.5
	_stamp.position = Vector3(.216,1.091,-.374)
	_stamp.visibility_range_end = 6.
	add_child(_stamp)
	_chime = AudioStreamPlayer3D.new()
	_chime.name = "Signing"
	_chime.stream = CHIMES
	_chime.max_distance = 13.
	_chime.volume_db = -9.
	_chime.position = Vector3.UP*2.4
	add_child(_chime)
	_show_page("", "", "Town Hall")

func attach(owner_node: Node) -> void:
	if not is_instance_valid(owner_node) or runtime == owner_node: return
	if is_instance_valid(runtime):
		cancel()
		if is_instance_valid(runtime.bonds) and runtime.bonds.agreement.is_connected(_agreed):
			runtime.bonds.agreement.disconnect(_agreed)
	runtime = owner_node
	var bonds: Node = runtime.bonds
	if not is_instance_valid(bonds) or not bonds.has_signal("agreement"):
		runtime = null
		return
	if not bonds.agreement.is_connected(_agreed): bonds.agreement.connect(_agreed)
	var context: Node = runtime.game.world_context
	if context.has_signal("reopened") and not context.reopened.is_connected(_reopened): context.reopened.connect(_reopened)
	_restore_page()

func _reopened(_world: String) -> void:
	cancel()
	_restore_page.call_deferred()

func _exit_tree() -> void:
	cancel()

func _context() -> Node:
	if not is_instance_valid(runtime) or not is_instance_valid(runtime.game) or not is_instance_valid(runtime.bonds): return null
	var context: Node = runtime.game.get("world_context")
	if not is_instance_valid(context) or context != runtime.bonds.context: return null
	return context

func _show_page(first: String, second: String, stamp: String) -> void:
	if _pages.size()!=2: return
	for j in 2:
		var label := _pages[j]
		var text := (first if not j else second).replace("\n"," ").strip_edges().left(64)
		var w := HAND.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1.,label.font_size).x
		label.pixel_size = minf(.00115,.278/maxf(1.,w))
		label.text = text
	_stamp.text = stamp

func _names(id: String, stamp: String) -> void:
	_show_page(NAMES.display_name("player","Anon"),NAMES.display_name(id,id.replace("_"," ").capitalize()),stamp)

func _restore_page() -> void:
	var context := _context()
	if context != null:
		var entries: Variant = context.state.get(KEY)
		if entries is Array and entries.size()>0:
			var row: Variant = entries.back()
			if row is Dictionary and row.get("partner") is String and (row.get("day") is float or row.get("day") is int):
				_names(row.partner,"Day %d"%int(row.day))
				return
	_show_page("", "", "Town Hall")

func _eye() -> Camera3D:
	if _context()==null or not is_instance_valid(runtime.game.player): return null
	return runtime.game._find_camera(runtime.game.player) as Camera3D

func _present(actor: Node3D, eye: Node3D) -> bool:
	if not is_instance_valid(eye) or not is_instance_valid(actor) or not actor.is_inside_tree() or not eye.is_inside_tree(): return false
	var a := to_local(actor.global_position)
	var b := to_local(eye.global_position)
	if not a.is_finite() or not b.is_finite() or b.z<-.41 or b.z>NEAR or absf(b.x)>2.55 or b.y<.22 or b.y>2.86: return false
	if absf(a.y)>.52 or a.z<-.53 or a.z>5.5 or absf(a.x)>3.45: return false
	return hall.contains(actor.global_position) and hall.contains(eye.global_position) and OBSERVED.player_reach(actor,eye,5.55)==""

func _eligible(id: String) -> bool:
	var context := _context()
	if context==null or context._read_only or runtime.game.get("player_sleeping")==true: return false
	var b: Node=runtime.bonds
	var row: Dictionary=b.peek(id)
	if row.get("stage")!="married" or not b.eligible_for_romance(id) or b.friends_only(id):return false
	return b.now()>=float(row.get("cooldowns",{}).get("boundary",0.))

func withdraw(id: String, words: String) -> void:
	if id!=_pair.get("partner") and id!=_offer.get("partner"): return
	if words in ["stop","stop please","please stop","not now","no","let's stop","i changed my mind","i want to leave","cancel the ceremony","let's leave","never mind","nevermind","wait"] or INTENT.firm_boundary(words):
		cancel()

## A postponed signing requires its own invitation, no remembered permission.
func invite(id: String) -> String:
	if not _pair.is_empty() or not _offer.is_empty() or not _eligible(id):return ""
	var actor:Node3D=runtime._actor(id)
	if not _present(actor,_eye()) or not runtime.bonds.pending(id).is_empty(): return ""
	if not runtime.bonds.peek(id).get("plan",{}).is_empty():return ""
	var proposal: String=runtime.bonds.offer(id,"outing","player","place","",ID)
	if proposal.is_empty(): return ""
	_offer={"partner":id,"key":proposal,"actor":actor.get_instance_id(),"epoch":_context().epoch,"until":Time.get_ticks_msec()+int(OFFER_SECONDS*1000.)}
	active=true
	return proposal

func guidance(id: String) -> String:
	if id==_offer.get("partner"):
		return "\nYou are beside the marriage register in Town Hall. Anon asked you to sign together. The pending outing is this ceremony. Only accept if you want to sign now. You can decline."
	if id==_pair.get("partner"): return "\nYou both agreed to the ceremony. You are approaching the open register together. You can still stop."
	return ""

func owns_visit(id:String, plan:Dictionary) -> bool:
	return _pair.get("kind")=="outing" and id==_pair.get("partner") and plan.get("id")==_pair.get("visit") and plan.get("place")==ID and plan.get("activity")=="place"


func _agreed(id: String, kind: String, key: String) -> void:
	if not _pair.is_empty(): return
	if kind=="outing":
		if key.is_empty() or _offer.get("key")!=key or _offer.get("partner")!=id or not _same_offer(): return
	elif kind!="marriage":return
	var context := _context()
	if context==null or not _eligible(id):return
	var actor:Node3D=runtime._actor(id)
	var eye:=_eye()
	if not _present(actor,eye):return
	var history: Variant=context.state.get(KEY,[])
	if not history is Array or history.size()>=MAX_LINES:return
	for prior in history:
		if prior is Dictionary and prior.get("key")==key and prior.get("partner")==id:return
	var plan:Dictionary=runtime.bonds.peek(id).get("plan",{})
	if kind=="outing" and (plan.get("place")!=ID or plan.get("activity")!="place" or str(plan.get("id","")).is_empty()):return
	_offer.clear()
	var side := 1. if to_local(eye.global_position).x<0 else -1.
	_pair={"partner":id,"actor":actor.get_instance_id(),"key":key,"kind":kind,"visit":plan.get("id",""),"epoch":context.epoch,"elapsed":0.,"posed":0.,"claimed":false,
		"spot":to_global(Vector3(side*SPOT.x,0,SPOT.z))}
	_beat=0.
	active=true

func _same_offer() -> bool:
	var ctx := _context()
	if ctx==null or ctx.epoch!=_offer.get("epoch") or int(_offer.get("until",0))<Time.get_ticks_msec():return false
	var actor: Node3D=runtime._actor(_offer.partner)
	return _present(actor,_eye()) and actor.get_instance_id()==_offer.actor

func advance(delta:float) -> void:
	if get_tree().paused:return
	_beat+=delta
	# Only the short pen stroke animates at render rate.
	if float(_pair.get("posed",0.))>0.:_pen.pose(_pair.posed+_beat)
	if _beat<.1:return
	var dt:=_beat
	_beat=0.
	if _pair.is_empty():
		if _offer.is_empty() or not _same_offer() or runtime.bonds.pending(_offer.partner).get("id")!=_offer.key:cancel()
		return
	_tick(dt)

func _tick(dt:float) -> void:
	var id:String=_pair.partner
	var ctx:=_context()
	if ctx==null or ctx.epoch!=_pair.epoch or not _eligible(id):cancel();return
	if _pair.kind=="outing" and not owns_visit(id,runtime.bonds.peek(id).get("plan",{})):cancel();return
	var actor:Node3D=runtime._actor(id)
	var eye:=_eye()
	if not _present(actor,eye) or actor.get_instance_id()!=_pair.actor or actor.get("sleeping")==true or actor.get("_held")==true:cancel();return
	_pair.elapsed+=dt
	if _pair.elapsed>TIMEOUT:cancel();return
	var nav:=actor.get_node_or_null("Navigator")
	if nav==null:cancel();return
	if not _pair.claimed:
		if actor.is_speaking():return
		# A newer command, a seat or a physical hold outranks the ceremony.
		# Use the normal day owner's release path. Do not take a mount,
		# another person's action or a route requested by the player.
		if actor.has_meta("seating") or actor.has_meta("express_passenger"):return
		if actor.has_method("action_interruption_reason") and not actor.action_interruption_reason().is_empty():return
		if actor.get("flight")!=null and actor.flight.active():return
		var owner := str(nav.command_owner)
		if not owner.is_empty() and not owner.begins_with("life:") and owner!="day:"+id and owner!="rest_after_command":return
		var day := get_tree().get_first_node_in_group("day_runner")
		if owner=="day:"+id and day!=null and day.cards.has(id) and day._ai_step(day.cards[id]):return
		var goal:Vector3=nav.command_target_floor(_pair.spot)
		if not goal.is_finite() or absf(goal.y-_pair.spot.y)>.29:cancel();return
		_pair.spot=goal
		_pair.nav=weakref(nav)
		_pair.wander=nav.wander_enabled
		_pair.old_face=nav.face_point
		nav.command_owner=OWNER
		nav.wander_enabled=false
		_pair.claimed=true
		nav.stay()
		if _distance(actor)>APPROACH and not nav.command_destination(goal,"walk"):cancel();return
	elif nav.command_owner!=OWNER:cancel();return
	if _distance(actor)>APPROACH:
		if _pair.posed>0.: cancel()
		return
	var player:=to_local(eye.global_position)
	if player.z>1.91 or absf(player.x)>1.88:
		if _pair.posed>0.:cancel()
		return
	if _pair.posed==0.:
		nav.stay()
		_names(id,"")
		_pen.begin(_pages)
		if not actor.has_meta("awareness_activity"):
			actor.set_meta("awareness_activity","signing_the_register")
			_pair.signer=weakref(actor)
		if actor.has_method("set_action_gaze") and not is_instance_valid(actor.get("action_gaze_target")):
			_pair.gaze=weakref(actor)
			actor.set_action_gaze(_pen)
	_pair.posed+=dt
	var signing:bool=_pair.posed<PEN.COMPLETE
	if not signing:_look_up()
	nav.face_point=_pen.global_position if signing else eye.global_position
	if _pair.posed<PEN.COMPLETE+1.18:return
	_record(actor,ctx,id)

func _distance(actor:Node3D) -> float:
	var d:Vector3=actor.global_position-_pair.spot
	return Vector2(d.x,d.z).length()

func _record(actor:Node3D,ctx:Node,id:String) -> void:
	if ctx==null or ctx._read_only or not _eligible(id) or _distance(actor)>APPROACH:cancel();return
	var history:Variant=ctx.state.get(KEY,[])
	if not history is Array or history.size()>=MAX_LINES:cancel();return
	var day:=int(get_node("/root/TimeOfDay").day_number())
	var record:={"partner":id,"key":str(_pair.key),"day":day,"location":ID}
	history.append(record)
	ctx.state[KEY]=history
	ctx._changed()
	ctx.record("wedding","You and Anon stood together under the flowers in Town Hall and signed the marriage register.",[id,"player"],[id,"player"],"register:"+str(_pair.key))
	if ctx.has_method("save_soon"):ctx.save_soon()
	var boop:Node=actor.get("boop_node")
	if is_instance_valid(boop) and boop.has_method("celebrate"):boop.celebrate()
	if _chime.stream!=null:
		_chime.play()
		preload("res://world/ai/awareness_events/audible.gd").publish(_chime,"chimes",_chime.global_position)
	if _pair.kind=="outing":runtime.bonds.experience(id,"place","register_"+str(_pair.key))
	cancel()

func _look_up() -> void:
	if not _pair.has("gaze"):return
	var actor:Node3D=_pair.gaze.get_ref()
	_pair.erase("gaze")
	if is_instance_valid(actor) and actor.get("action_gaze_target")==_pen:actor.set_action_gaze(null)


func cancel() -> void:
	_look_up()
	_pen.park()
	if _pair.has("signer"):
		var signer:Node3D=_pair.signer.get_ref()
		if is_instance_valid(signer) and signer.get_meta("awareness_activity","")=="signing_the_register":
			signer.remove_meta("awareness_activity")
	if _pair.get("nav") is WeakRef:
		var nav:Node=_pair.nav.get_ref()
		if is_instance_valid(nav) and nav.command_owner==OWNER:
			nav.stay()
			nav.face_point=_pair.old_face
			nav.wander_enabled=_pair.wander
			nav.command_owner=""
	var ctx:=_context()
	if _pair.get("kind")=="outing" and ctx!=null and ctx.epoch==_pair.epoch:
		var id:String=_pair.partner
		if owns_visit(id,runtime.bonds.peek(id).get("plan",{})):
			runtime.bonds.cancel_plan(id,"The visit to the register ended before both people signed.")
	if not _offer.is_empty() and ctx!=null and ctx.epoch==_offer.epoch:
		runtime.bonds.retract_question(str(_offer.partner),str(_offer.key))
	_offer.clear()
	_pair.clear()
	active=false
	if is_inside_tree():_restore_page()
