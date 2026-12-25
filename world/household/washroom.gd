extends RefCounted
## Clothes stay in the wardrobe and their visibility follows the bather. A seat in the
## hollow tub uses normal stand controls. Walking out of a shower restores the outfit.
const SEAT := preload("res://world/life/seat.gd")
const MOTION := preload("res://world/household/motion.gd")
const PLACES := preload("res://world/household/bath_places.gd")
const SURFACES := preload("res://world/household/surfaces.gd")
var participants := {}
var body: Node3D
var place: StaticBody3D
var cloth: RefCounted
var chair: Node3D
var session := ""
var moving := false

func start(key:String, fixture:StaticBody3D,ui:Node,tub:bool) -> bool:
	if not is_instance_valid(ui) or not is_instance_valid(ui.player_body):return false
	if not session.is_empty():stop()
	body=ui.player_body
	place=fixture
	if tub:
		chair=place.get_node_or_null("BathSeat")
		if not is_instance_valid(chair):
			var target:=SEAT.new()
			target.name="BathSeat"
			target.position=Vector3(0,.176,0)
			target.rotation.y=PI
			target.depth=.419
			target.for_ponies=false
			target.for_player=false
			place.add_child(target)
			chair=target
		var plan := {}
		var pair: RefCounted
		if place.has_meta("bath_invitation"):
			pair=place.get_meta("bath_invitation").get_ref()
			if pair!=null: plan=pair.entry(place,body)
			if plan.is_empty():
				body=null;place=null;chair=null
				return false
		chair.position=plan.get("player",Vector3(0.,.176,0.))
		chair.rotation.y=-signf(plan.get("side",0.))*PI*.5 if not plan.is_empty() else PI
		if not plan.is_empty(): chair.set_meta("bathing_exit",plan.exit)
		else: chair.remove_meta("bathing_exit")
		if not body.has_method("sit_on") or not body.sit_on(chair):
			body=null;place=null;chair=null
			return false
		if not plan.is_empty() and not _seat_guest(plan):
			body.stand_up()
			body=null;place=null;chair=null
			return false
		if not plan.is_empty(): pair.entered(plan,self)
		var return_at: Variant=plan.get("exit",body.get("_seat_return"))
		if return_at is Vector3 and return_at.is_finite(): body.set_meta("bathing_exit",return_at)
	# Clear a previous shower without relying on a global singleton.
	if body.has_meta("washing"):
		var former:RefCounted=body.get_meta("washing")
		if former and former!=self:former.stop()
	session=key
	participants.player={"body":weakref(body)}
	body.set_meta("washing",self)
	cloth=ui.get("clothing")
	if cloth and cloth.has_method("set_bathing"):cloth.set_bathing(true)
	moving=not tub
	return true

func _seat_guest(plan: Dictionary) -> bool:
	var pony: Node3D=plan.pony
	var seats: Node=plan.seats
	var target:=SEAT.new()
	target.name="GuestSeat"
	target.position=plan.guest
	target.rotation.y=signf(plan.side)*PI*.5
	target.depth=.419
	target.for_player=false
	target.for_ponies=false
	place.add_child(target)
	var rest:=Transform3D(target.global_basis.orthonormalized(),target.global_position)
	if not seats.sit(pony,2.6,target,{"owner":plan.owner,"front":plan.front,"rest":rest}):
		target.queue_free()
		return false
	# The tub's middle collider is touch-only. Match the bottom of the
	# hollow under the guest so her usual seated posture has real support.
	var bottom:=SURFACES.body(place,"BathSupport")
	SURFACES.box(bottom,plan.guest-Vector3.UP*.046,Vector3(.60,.054,.57))
	target.reparent(bottom,true)
	# As with a bench backrest, the full rise/lower box includes the
	# space behind her. Only her own rim can overlap that swept box.
	var rim:=place.get_node("Rim") as StaticBody3D
	if pony is PhysicsBody3D: pony.add_collision_exception_with(rim)
	var wardrobe: Array=[]
	for piece in pony.find_children("Wear_*","Node3D",true,false):
		wardrobe.append({"piece":weakref(piece),"visible":piece.visible})
		piece.hide()
	pony.set_meta("bathing_exit",plan.front)
	pony.set_meta("bathing_owner",plan.owner)
	participants.guest={"id":plan.id,"actor":weakref(pony),"seats":weakref(seats),"seat":weakref(target),
		"exit":plan.front,"tail":PLACES.support_tail(pony,place),"bottom":weakref(bottom),"rim":weakref(rim),"wardrobe":wardrobe,"owner":plan.owner,"leaving":false}
	return true

func _release_player() -> void:
	if is_instance_valid(body) and body.has_meta("washing") and body.get_meta("washing")==self:
		if body.is_inside_tree() and is_instance_valid(chair) and body.get("seat")==chair and body.has_method("stand_up"):
			if not chair.is_inside_tree(): body.seat=null
			body.stand_up()
		body.remove_meta("washing")
		body.remove_meta("bathing_exit")
	if cloth and cloth.has_method("set_bathing"):
		if is_instance_valid(body) and body.is_inside_tree(): cloth.set_bathing(false)
		elif "bathing" in cloth: cloth.bathing=false
	participants.erase("player")
	body=null
	chair=null
	cloth=null

func _release_guest() -> void:
	var row: Dictionary=participants.get("guest",{})
	if row.is_empty(): return
	participants.erase("guest")
	PLACES.restore_tail(row.tail)
	var pony: Node3D=row.actor.get_ref()
	if pony!=null and pony.get_meta("bathing_owner","")==row.owner:
		var rim: StaticBody3D=row.rim.get_ref()
		if pony is PhysicsBody3D and rim!=null: pony.remove_collision_exception_with(rim)
		pony.remove_meta("bathing_owner")
		pony.remove_meta("bathing_exit")
		for layer in row.wardrobe:
			var piece: Node3D=layer.piece.get_ref()
			if piece!=null: piece.visible=layer.visible
		var nav:=pony.get_node_or_null("Navigator")
		if nav!=null and nav.command_owner==row.owner: nav.command_owner=""
	var bottom: Node=row.bottom.get_ref()
	if bottom!=null: bottom.queue_free()

func leave_guest(force:=false) -> void:
	if not participants.has("guest"): return
	var row: Dictionary=participants.guest
	var pony: Node3D=row.actor.get_ref()
	var seats: Node=row.seats.get_ref()
	row.leaving=true
	if pony==null or seats==null or not pony.is_inside_tree() or not seats.is_inside_tree(): _release_guest(); return
	var entry: Dictionary=seats._users.get(pony.get_instance_id(),{})
	if entry.get("owner")!=row.owner: _release_guest(); return
	if force or entry.phase in ["approach","climbing"]:
		var landed: bool=entry.phase in ["sitting_down","seated","leaving"]
		seats._release(entry)
		if landed and pony.is_inside_tree() and not pony.get("_held"):
			pony.request_posture("stand")
			pony.reset_motion(Transform3D(pony.global_basis,row.exit))
		_release_guest()
		return
	if entry.phase=="sitting_down": seats._hop_off(entry,pony,entry.seat)
	elif entry.phase=="seated": pony.request_posture("stand")

func stop() -> void:
	leave_guest(true)
	_release_player()
	place=null
	session=""
	moving=false

func finished() -> bool:
	if session.is_empty():return false
	if not is_instance_valid(place):return true
	if moving:
		if not is_instance_valid(body): return true
		var offset:=place.to_local(body.global_position)
		return absf(offset.x)>1.38 or absf(offset.z)>1.82 or absf(offset.y)>1.42
	if participants.has("player") and (not is_instance_valid(body) or not is_instance_valid(chair) or body.get("seat")!=chair): _release_player()
	if participants.has("guest"):
		var row: Dictionary=participants.guest
		var pony: Node3D=row.actor.get_ref()
		var seats: Node=row.seats.get_ref()
		if pony==null or seats==null or seats._users.get(pony.get_instance_id(),{}).get("owner")!=row.owner: _release_guest()
	return participants.is_empty()

