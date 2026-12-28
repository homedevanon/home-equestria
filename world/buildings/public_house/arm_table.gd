extends "res://world/buildings/public_house/table_station.gd"
## The arm-wrestling table. Anon sits down on one bench, looks at a pony and asks; she decides. She
## comes over, sits opposite and puts her hoof up. He takes it, holds the button to push and lets go
## to rest (arm_rules.gd). His hand is on her hoof and both elbows are on their pads the whole time.
## Standing up, a pause, a lost controller or her leaving all let go at once; nothing drags an arm.
## The node only exists when the building has a table that both of them can reach across
## (`fittings.arm`, table_games.gd).
const RULES := preload("res://world/buildings/public_house/arm_rules.gd")
const HOOF := preload("res://world/buildings/public_house/arm_hoof.gd")
const KEY := "arm"
## Both sit at the front of their bench (metres from the middle of the table).
const PERCH := .51
## Where the joined hoof and hand go, for the player's side: his win, the middle, her win.
const HOOF_WAY: Array[Vector3] = [Vector3(-.245,.1,-.017),Vector3(-.089,.225,-.052),Vector3(.051,.113,-.065)]
const PALM_WAY: Array[Vector3] = [Vector3(-.206,.135,-.01),Vector3(-.052,.22,-.026),Vector3(.112,.104,-.059)]
## She slides in and turns her right side to the table once she sits, and back before she gets up.
const SEATED := Vector3(-.04,0.,-.382)
const TURN := .49
## She puts her shoulder into it when she is ahead: only turned this much further does she reach.
const PRESS := .42
## He leans in this far.
const LEAN_IN := .085
const GRASP := .3
const DRIFT := .5
const AGAIN := 14.
## How much some of them like it; the others have their own liking by name.
const KEEN := {"applesack":.98,"blue_fast":1.,"big_mcintosh":.9,"flustershy":.08,"marble_pie":.03,"maud_pie":.95,"berry_punch":.8}
const FACES := {"gather":"suspicious","heave":"angry","breathe":"gasp"}

var asked := ""
## "coming" (on her way), "ready" (her hoof is up), "bout", "over" (somepony's arm is down) or "".
var phase := ""
var bout := {}
var hoof: RefCounted
var hand := ""
var side := 0
var shown := 0.
var _middle := Vector3.ZERO
var _pads: Array[Vector3] = []
var _since := 0.
var _palm := Transform3D.IDENTITY
var _face := -1
var _mood := ""
var _rounds := 0
var _slid := 0.
var _slider: Node3D
var _from := Transform3D.IDENTITY
var _near := 0.
## Seated ponies whose knees are under the table: her body and the furniture may overlap.
var _under: Array[Node3D] = []


func configure(data: Dictionary, seats: Array[Node3D]) -> void:
	_middle = _point(data.center)
	for row: Array in data.pads: _pads.append(_point(row))
	for index: int in data.seats:
		var chair := seats[index]
		var way := signf(chair.position.z-_middle.z)
		chair.position.z = _middle.z+way*PERCH
		chairs.append(chair)
	position = _middle


func _ready() -> void:
	add_to_group("mechanics_station_nodes")
	add_to_group("interaction_hint_sources")
	does = "arm wrestle"
	process_physics_priority = 10
	set_physics_process(false)


## A place given for the player on the +Z bench, in the world, for whichever bench he is on.
func at(point: Vector3) -> Vector3:
	return room().to_global(_middle+(point if side==0 else Vector3(-point.x,point.y,-point.z)))

static func along(way: Array[Vector3], lean: float) -> Vector3:
	return way[1].lerp(way[0],smoothstep(0.,1.,lean)) if lean>=0. else way[1].lerp(way[2],smoothstep(0.,1.,-lean))


# --- Asking ---------------------------------------------------------------------------------------

static func keen(id: String) -> float: return float(KEEN.get(id,float(rand_from_seed(hash("arm keen/"+id))[0]%1000)/999.))
static func would(id: String) -> bool: return id not in CONFIG.FILLIES and keen(id)>=.34


func _asking(view: Node) -> String: return _candidate(view) if phase.is_empty() else ""


## She answers for herself, and nothing keeps on at her: a no holds for the day.
func ask(id: String) -> void:
	var s := _service()
	if not _willing(id,would(id)): return
	var seat := player_seat()
	var seating := _seating()
	if seat<0 or seating==null: return
	var opposite := chairs[1-seat]
	if not seating._free(opposite,_actor(id)):
		_tell("Somepony is sitting there.")
		return
	side = seat
	if s.occupied(id) or not TABLE.borrow(_runner(),id,TABLE.step(KEY,"arm wrestle at the Public House")):
		_tell(title(id)+" is busy just now.")
		return
	asked = id
	phase = "coming"
	_since = 0.
	_rounds = 0
	set_physics_process(true)
	_tell(title(id)+" is up for it.")


## What her day action asks (pub_table.gd).
func wants(id: String) -> bool: return id==asked and not phase.is_empty()

func chair_for(id: String) -> Node3D:
	var body := _actor(id)
	if body!=null and body not in _under:
		_under.append(body)
		body.add_collision_exception_with(_furniture())
	return chairs[1-side]

func _furniture() -> PhysicsBody3D: return room().get_parent().get_node("FittingsBody")


## Still sliding back or putting her foreleg down: she does not get up yet.
func busy_with(id: String) -> bool:
	return is_instance_valid(_slider) and _slider==_actor(id) and _slid>0.


## Moves her along her bench. Her seat, not her legs, carries her.
func _slide(delta: float) -> void:
	if not is_instance_valid(_slider) or _slider.get("_held")==true or not _slider.get_meta("seated",false):
		_slider = null
		_slid = 0.
		return
	var out := not asked.is_empty() and phase!="coming"
	_slid = move_toward(_slid,1. if out else 0.,delta/.8)
	var share := smoothstep(0.,1.,_slid)
	var goal := at(SEATED)
	goal.y = _from.origin.y
	_slider.global_transform = Transform3D(Basis(Vector3.UP,(TURN+PRESS*smoothstep(0.,1.,-shown))*share)*_from.basis,_from.origin.lerp(goal,share))
	if _slid<=0. and not out: _slider = null


func _lean_in(delta: float) -> void:
	var viewer := _viewer()
	var wanted: float = 1. if phase in ["bout","over"] and hand=="desktop" and viewer!=null and player_seat()==side else 0.
	if _near==wanted: return
	_near = move_toward(_near,wanted,delta/.6)
	var way := signf(chairs[side].position.z-_middle.z)
	chairs[side].position.z = _middle.z+way*(PERCH-LEAN_IN*smoothstep(0.,1.,_near))


func _clear_under() -> void:
	for body: Variant in _under.duplicate():
		if not is_instance_valid(body): _under.erase(body)
		elif not body.get_meta("seating",false) and body!=_actor(asked):
			body.remove_collision_exception_with(_furniture())
			_under.erase(body)
		elif body.get_meta("seated",false) and body.posture!=null and body.posture.active() and not body.pivot.basis.y.is_equal_approx(Vector3.UP*body.pivot.basis.y.length()):
			# The benches are level. pony_posture.gd feels for the ground around her and takes the
			# table top close in front of her for a slope.
			body.posture._slope = Basis.IDENTITY
			body._set_pivot_scaled(Transform3D.IDENTITY)

func arrived(id: String) -> void:
	if id!=asked or phase!="coming": return
	var body := _actor(id)
	hoof = HOOF.new()
	if player_seat()!=side or not hoof.take(body):
		leave(id)
		return
	phase = "ready"
	_since = 0.
	shown = 0.
	_slider = body
	_from = body.global_transform
	_slid = 0.
	_aim(0.)
	if body.has_method("set_action_gaze"): body.set_action_gaze(_viewer())


## She is free from this moment. A bout that was still going ends without a winner.
func leave(id: String) -> void:
	if id!=asked: return
	_release()
	if hoof!=null: hoof.let_go()
	var body := _actor(id)
	if body!=null and body.has_method("set_action_gaze"): body.set_action_gaze(null)
	_show_face("")
	asked = ""
	phase = ""
	bout = {}


# --- The bout -------------------------------------------------------------------------------------

## Close enough together, and nothing in the way of her reaching: only then can it start.
func can_join() -> bool:
	return phase=="ready" and hoof!=null and hoof.held() and hoof.weight>=1. and hoof.miss<.05 and player_seat()==side


func join(which: String) -> bool:
	if not can_join(): return false
	var s := _service()
	_rounds += 1
	bout = RULES.fresh(asked,hash("arm/%s/%d/%d/%d"%[asked,s.day(),int(s.hour()*60.),_rounds]))
	hand = which
	phase = "bout"
	_since = 0.
	_mood = ""
	var avatar := _avatar()
	_palm = Transform3D(Basis.IDENTITY,at(PALM_WAY[1]))
	if which=="desktop" and avatar!=null:
		var now: Dictionary = avatar.avatar.interaction_hand("right")
		if now.has("palm_center"): _palm.origin = now.palm_center
	SOUND.play_event(self,"prop_pickup",{"intensity":.6},at(HOOF_WAY[1]))
	return true


func _avatar() -> Node3D:
	var body := _player()
	var shown_body: Variant = body.get_node_or_null("DesktopPresentation") if body!=null else null
	return shown_body as Node3D if is_instance_valid(shown_body) and shown_body.has_method("set_hold_target") else null


## Both let go. The table and the arms are left as they are; her foreleg goes down by itself.
func _release() -> void:
	if bout.get("state","over")!="over": RULES.finish(bout,"stopped")
	var avatar := _avatar()
	if hand=="desktop" and avatar!=null: avatar.clear_hold_target("right")
	hand = ""


func stop(why := "") -> void:
	if asked.is_empty(): return
	var was := phase
	leave(asked)
	if was=="bout" and not why.is_empty(): _tell(why)


func _notification(what: int) -> void:
	if what==NOTIFICATION_PAUSED and phase=="bout": stop()


func _aim(lean: float) -> void:
	var way := along(HOOF_WAY,lean)
	var push := 0.
	if phase=="bout" and bout.mood=="heave": push = .5+.5*sin(bout.time*31.)
	hoof.hoof = at(way+Vector3(0.,0.,.003)*push)
	var pad := room().to_global(_pads[1-side]+Vector3(0.,.05,0.))
	# Her knee rides a little with the hoof, as an elbow does on a pad.
	hoof.pad = pad+(at(way)-at(HOOF_WAY[1]))*Vector3(.3,.08,.22)


func _physics_process(delta: float) -> void:
	_slide(delta)
	_lean_in(delta)
	_clear_under()
	if hoof!=null and not hoof.tick(delta):
		hoof = null
		if not asked.is_empty() and phase!="coming":
			stop(title(asked)+" had to stop.")
	if asked.is_empty():
		if hoof==null and _slider==null and _under.is_empty() and _near==0.: set_physics_process(false)
		return
	_since += delta
	if player_seat()!=side:
		stop()
		return
	match phase:
		"coming":
			if _since>70.: leave(asked)
		"ready":
			shown = move_toward(shown,0.,delta)
			_aim(shown)
			if _since>(AGAIN if _rounds>0 else 45.): leave(asked)
		"bout": _bout(delta)
		"over":
			_aim(shown)
			if hand=="desktop": _carry(delta)
			if _since>1.5:
				_release()
				_show_face("")
			if _since>2.6:
				phase = "ready"
				_since = 0.


func _bout(delta: float) -> void:
	var push := false
	if hand=="desktop":
		var ui := _ui()
		if ui==null or not ui.get("_desktop"):
			stop()
			return
		push = bout.held
	else:
		var sample: Dictionary = _ui().hand_sample(hand) if _ui()!=null else {}
		var palm: Vector3 = sample.get("grip_position",Vector3.INF)
		# A lost controller, an open hand or a hand that has gone elsewhere is letting go.
		if not sample.get("active",false) or float(sample.get("grip",1.))<.2 or palm.distance_to(at(along(PALM_WAY,shown)))>DRIFT:
			stop()
			return
		push = float(sample.get("trigger",0.))>.5
	var ended := RULES.step(bout,push,delta)
	if hand=="desktop" and not ended: bout.held = push
	shown = move_toward(shown,bout.lean,delta*2.4)
	_aim(shown)
	if hand=="desktop": _carry(delta)
	if bout.state=="on" and bout.mood!=_mood:
		_mood = bout.mood
		_show_face(FACES[_mood])
	if ended: _ended()


## His hand goes to her hoof and stays on it.
func _carry(delta: float) -> void:
	var avatar := _avatar()
	if avatar==null: return
	var turn := room().global_basis.orthonormalized()*Basis(Vector3.UP,0. if side==0 else PI)
	var goal := Transform3D(turn*Basis(Vector3.BACK,shown*.95)*Basis(Vector3.RIGHT,.62),at(along(PALM_WAY,shown)))
	_palm = _palm.interpolate_with(goal,1.-exp(-delta*(9. if _since<.7 else 26.)))
	avatar.set_hold_target("right",_palm,"hold")


func _show_face(face: String) -> void:
	var body := _actor(asked)
	if body==null or body.get("expressions")==null: return
	if _face>=0: body.expressions.end_notice(_face)
	_face = body.expressions.notice(face) if not face.is_empty() else -1


func _ended() -> void:
	phase = "over"
	_since = 0.
	var who := title(asked)
	match str(bout.result):
		"player":
			_tell("Her hoof is down. You win.")
			_show_face("surprised")
		"pony":
			_tell("Your hand is down. %s wins."%who)
			_show_face("happy")
		_:
			_tell("Neither of you will go down. Call it a draw.")
			_show_face("amused")
	SOUND.play_event(self,"prop_impact" if bout.result!="draw" else "prop_place",{"intensity":.8},at(along(HOOF_WAY,bout.lean)))
	_record()


func _record() -> void:
	var s := _service()
	var memory: Variant = s.game.get("world_context") if is_instance_valid(s) and is_instance_valid(s.game) else null
	if not is_instance_valid(memory): return
	var text: String = {"player":"Anon beat %s at arm wrestling in the Horseville Public House.","pony":"%s beat Anon at arm wrestling in the Horseville Public House.",
		"draw":"Anon and %s arm wrestled in the Horseville Public House and neither went down."}[str(bout.result)]
	memory.record("day",text%title(asked),[asked],[asked],"","house:pub")


# --- The player's hand ----------------------------------------------------------------------------

func _at_hoof(ui: Node, which: String) -> bool:
	var point := at(HOOF_WAY[1])
	if which=="desktop": return HELD.looking_at(ui,point,.22,1.4)
	var sample: Dictionary = ui.hand_sample(which)
	return sample.get("active",false) and Vector3(sample.get("grip_position",sample.pose.origin)).distance_to(point)<GRASP


func station_hint(ui: Node, which: String) -> Dictionary:
	if player_seat()<0: return {}
	var press := "Click" if which=="desktop" else "Grip"
	if phase=="bout":
		return {"target":self,"point":at(HOOF_WAY[1]),"text":"Hold · Push     Let go · Rest" if which=="desktop" else "Trigger · Push     Let go · Rest"} if which==hand and bout.time<7. else {}
	if phase=="ready" and _at_hoof(ui,which) and can_join():
		return {"target":self,"point":at(HOOF_WAY[1]),"text":press+(" · Take her hoof" if _rounds==0 else " · Again")}
	if not phase.is_empty(): return {}
	var friend := _candidate(ui) if which=="desktop" else _nearest()
	if friend.is_empty(): return {}
	return {"target":self,"point":_actor(friend).global_position+Vector3.UP*.9,"text":"%s · Ask %s to arm wrestle"%[press,title(friend)]}


## Her raised hoof is for taking and not for stroking. Anywhere else on her a touch stays a touch.
func station_owns_touch(ui: Node, which: String) -> bool:
	if player_seat()<0: return false
	return phase=="bout" or (phase=="ready" and _at_hoof(ui,which))


## With a headset he asks whoever he is facing.
func _nearest() -> String:
	var ui := _ui()
	return _candidate(ui) if ui!=null and ui.get("camera") is Node3D else ""


func station_use(ui: Node, which: String, down: bool) -> bool:
	if not down:
		if phase=="bout" and which==hand:
			if which=="desktop": bout.held = false
			else: stop()
		return true
	if player_seat()<0: return false
	if phase=="bout":
		if which=="desktop" and which==hand: bout.held = true
		return which==hand
	if phase=="ready" and _at_hoof(ui,which): return join(which)
	if not phase.is_empty(): return false
	var friend := _candidate(ui) if which=="desktop" else _nearest()
	if friend.is_empty(): return false
	ask(friend)
	return true


func _exit_tree() -> void:
	if hoof!=null: hoof.drop()
	_release()
