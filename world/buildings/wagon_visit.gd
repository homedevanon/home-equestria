extends Node3D
## A visit to Trixie's wagon. Two floor cushions stand on the open side of
## the aisle, so a guest and she can sit side by side and talk. The cushions
## are hers: they are offered while she is in, or while she keeps Anon
## company, and never while she is out or asleep. Nobody who already sits is
## put out. She sits down beside him when she is free, and gets up as soon as
## a planned duty is due, he leaves, or anything else needs her.
## Walking, seats and duties stay with their own systems.
const KIT:=preload("res://world/buildings/golden_oak/furniture_kit.gd")
const ART:=preload("res://world/buildings/show_rooms/room_art.gd")
const FIX:=preload("res://world/companions/fixtures.gd")
const KEY:="wagon_visit"
## Wagon metres from the middle of the floor. The door is at -Z.
const PLACES:=[Vector3(.95,0,-2.06),Vector3(.95,0,-.93)]
const TURN:=.3          # each cushion turns this far toward the other
const SETTLE:=1.2       # he has sat for this long before she joins him
const EVERY:=.2
var home:Node3D
var resident:=""
var seats:Array[Node3D]=[]
var _timer:=0.
var _sat:=0.
var _again:=0.          # after a failed or ended rest she is not asked at once
var _host:Node3D        # the resident this visit has seated


func setup(house:Node3D,id:String)->void:
	home=house
	resident=id
	name="Visit"
	# House space is a tenth of a metre with +Z toward the door.
	transform=Transform3D(Basis(Vector3.UP,PI).scaled(Vector3.ONE*.1),Vector3(0,house.floor_y,0))
	house.add_child(self)
	var kit:=KIT.new()
	for i in PLACES.size():
		# The prop faces +Z. Both look across the aisle (-X).
		var toward:=-PI*.5+(TURN if i==0 else -TURN)
		var cushion:Node3D=kit.prop("floor-cushion",PLACES[i],toward)
		cushion.name="VisitCushion%d"%i
		cushion.set_meta("house",house)
		add_child(cushion)
		_brighten(cushion)
		for seat:Node in cushion.find_children("Seat*","Node3D",true,false):
			if seat.is_in_group("player_seats"):
				seats.append(seat)
				seat.for_player=false
				seat.for_ponies=false


## The show's clear colours (v0.5.1): the cushion's cloth in a light violet of its own.
static func _brighten(cushion:Node3D)->void:
	ART.grade(cushion,{"*":{"soft":1.0}});ART.grade_prop(cushion,"floor-cushion")
	for view:MeshInstance3D in cushion.find_children("*","MeshInstance3D",true,false):
		for s:int in view.get_surface_override_material_count():
			var paint:=view.get_surface_override_material(s) as ShaderMaterial
			if paint==null or paint.shader!=ART.GRADE:continue
			paint=paint.duplicate() as ShaderMaterial
			paint.set_shader_parameter("tint",Color(.8,.7,1.))
			view.set_surface_override_material(s,paint)


func _game()->Node:
	var runner:=get_tree().get_first_node_in_group("day_runner")
	return runner.get_parent() if runner!=null else null


func owner_body(game:Node)->Node3D:
	var service:Variant=game.get("companions")
	return service.actor(resident) if is_instance_valid(service) else null


## She is in, awake and able to have company.
func receiving(game:Node,pony:Node3D)->bool:
	if not is_instance_valid(pony) or not pony.is_inside_tree() or not pony.is_visible_in_tree() or pony.get("sleeping")==true:return false
	return home.contains(pony.global_position) or game.companions.paired(resident)


func guest_seat(player:Node)->Node3D:
	for seat:Node3D in seats:
		var who:Variant=seat.get_meta("occupant") if seat.has_meta("occupant") else null
		if is_instance_valid(who) and who==player:return seat
	return null


func _physics_process(delta:float)->void:
	_timer+=delta
	if _timer<EVERY:return
	var dt:=_timer
	_timer=0.
	step(dt)


func step(dt:float)->void:
	var game:=_game()
	if game==null or not is_instance_valid(game.get("companions")) or not is_instance_valid(game.get("player")):return
	var pony:=owner_body(game)
	var open:=receiving(game,pony)
	var inside:bool=open and home.contains(pony.global_position)
	for seat:Node3D in seats:
		seat.for_player=open
		# Other ponies do not walk in to rest here. Her own rest needs her inside.
		if seat.for_ponies!=inside:seat.for_ponies=inside
	var taken:=guest_seat(game.player)
	_again=maxf(0.,_again-dt)
	if _host!=null:
		if not is_instance_valid(_host) or _host!=pony or taken==null or not _keeps(game,pony):finish()
		return
	_sat=_sat+dt if taken!=null else 0.
	if _sat<SETTLE or _again>0. or not inside or not game.companions.willing(resident):return
	if not _join(pony,taken):_again=6.


## Her own duties come first. willing() also covers a boundary, anger and
## anything that has already claimed her.
func _keeps(game:Node,pony:Node3D)->bool:
	var nav:=pony.get_node_or_null("Navigator")
	return nav!=null and nav.command_owner==KEY and pony.has_meta("seating") and game.companions.willing(resident)


func _join(pony:Node3D,taken:Node3D)->bool:
	var seating:=get_tree().get_first_node_in_group("pony_seating")
	if seating==null or pony.has_meta("seating"):return false
	var place:Node3D=seats[1] if taken==seats[0] else seats[0]
	if not FIX.take(pony,place,KEY):return false
	FIX.clear_focus(pony,KEY)
	if not seating.sit(pony,4.,place,{"owner":KEY}):
		FIX.release(pony,KEY)
		return false
	_host=pony
	return true


## Letting go of her is enough: Seating stands her up and steps her down.
func finish()->void:
	var pony:Variant=_host
	_host=null
	_sat=0.
	_again=6.
	if is_instance_valid(pony):FIX.release(pony,KEY)


func _exit_tree()->void:finish()
