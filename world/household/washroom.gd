extends RefCounted
## Clothes stay in the wardrobe and their visibility follows the bather. A seat in the
## hollow tub uses normal stand controls. Walking out of a shower restores the outfit.
const SEAT := preload("res://world/life/seat.gd")
const MOTION := preload("res://world/household/motion.gd")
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
		if not body.has_method("sit_on") or not body.sit_on(chair):
			body=null;place=null;chair=null
			return false
	# Clear a previous shower without relying on a global singleton.
	if body.has_meta("washing"):
		var former:RefCounted=body.get_meta("washing")
		if former and former!=self:former.stop()
	session=key
	body.set_meta("washing",self)
	cloth=ui.get("clothing")
	if cloth and cloth.has_method("set_bathing"):cloth.set_bathing(true)
	moving=not tub
	return true

func stop() -> void:
	if is_instance_valid(body) and body.has_meta("washing") and body.get_meta("washing")==self:
		body.remove_meta("washing")
		if is_instance_valid(chair) and body.get("seat")==chair and body.has_method("stand_up"):body.stand_up()
	if cloth and cloth.has_method("set_bathing"):cloth.set_bathing(false)
	place=null
	body=null
	chair=null
	cloth=null
	session=""
	moving=false

func finished() -> bool:
	if session.is_empty():return false
	if not is_instance_valid(body) or not is_instance_valid(place):return true
	if moving:
		var offset:=place.to_local(body.global_position)
		return absf(offset.x)>1.38 or absf(offset.z)>1.82 or absf(offset.y)>1.42
	return not is_instance_valid(chair) or body.get("seat")!=chair

