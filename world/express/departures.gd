extends Node3D
## A station clock shows civil time. Text below it gives real minutes to
## boarding, independent of the player's chosen length of day.
const KIT := preload("res://world/express/workshop.gd")
const DIAGRAM := preload("res://world/express/diagram.gd")
const SCHEDULE := preload("res://world/express/timetable.gd")
const RACK := 0
const ALCOVE := 1
const CABINET := 2
var high:=false
var mode:=RACK
var host:Node
var anchor:Node3D
var nameplate:Label3D
var due:Label3D
var call:Label3D
var bell:MeshInstance3D
var short:MeshInstance3D
var long_hand:MeshInstance3D
var target:StaticBody3D
var last_minute:=-1
var last_eta:=-10000
var nearby:=false
var skip_ready:=false
var _gleam:ShaderMaterial
var _strike:Tween

func install(service: Node, where: Node3D, upper: bool, model: int, pose: Transform3D) -> void:
	high=upper
	host=service
	mode=model
	name="Departures"+str(mode)
	where.add_child(self)
	transform=pose
	var mount:=Vector3.ZERO
	var wide:=2.084
	var h:=1.
	var kit:=KIT.new("booking",.28)
	match mode:
		RACK:
			anchor=kit.mount(self,"Cabinet",195.)
			short=kit.mount(self,"Hour",72.,false)
			short.position=Vector3(0.,2.92,0.)
			long_hand=kit.mount(self,"Minute",72.,false)
			long_hand.position=short.position
			bell=kit.mount(self,"Press",53.,false)
			mount=KIT.FURNITURE.at(kit.spec.board)
			target=KIT.target(self,"Board",Vector3(0.,1.448,.011),Vector3(2.662,1.816,.527),true)
			KIT.FURNITURE.box(target,Vector3(0.,-.667,.352),Vector3(.496,.34,.293))
		ALCOVE:
			wide=2.111
			target=KIT.target(self,"Board",Vector3(0.,0.,-.014),Vector3(2.437,1.38,.096))
			mount.z=.024
		CABINET:
			anchor=kit.mount(self,"Window",91.)
			h=.522
			wide=1.032
			mount=Vector3(0.,1.101,.104)
			target=KIT.target(self,"Board",Vector3(0.,1.112,.038),Vector3(1.255,.935,.239),true)
			KIT.FURNITURE.box(target,Vector3(0.,-.313,.184),Vector3(.399,.278,.283))
	nameplate=KIT.label(self,KIT.station(not high),mount+Vector3.UP*.301*h,wide,.292*h,"ffe292",true)
	due=KIT.label(self,"",mount-Vector3.UP*.04*h,wide,.184*h,"fff5d9")
	call=KIT.label(self,"",mount-Vector3.UP*.342*h,wide-.102,.143*h,"98e2c7")
	var registry:=get_node_or_null("/root/Names")
	if registry:registry.changed.connect(_rename)
	update(0.,-1.)

func _rename(_key:String) -> void:
	KIT.set_copy(nameplate,KIT.station(not high))

static func clock_text(total:int) -> String:
	return "%d:%02d"%[maxi(0,total)/60,maxi(0,total)%60]

func update(hours:float,seconds:float) -> void:
	var minute:=floori(hours*60.)
	if short and minute!=last_minute:
		last_minute=minute
		long_hand.rotation.z=-TAU*(minute%60)/60.
		short.rotation.z=-TAU*(minute%720)/720.
	var eta:=ceili(DIAGRAM.RUN-seconds) if seconds>=0. else -ceili(-seconds)
	var ready_to_skip:bool=nearby and eta>=0 and eta<=SCHEDULE.SUMMON and host.travel.can_skip(high,self)
	if eta==last_eta and ready_to_skip==skip_ready:return
	last_eta=eta
	_signal(ready_to_skip)
	if seconds< -58.4:
		KIT.set_copy(due,"Opening doors")
		KIT.set_copy(call,"Please let riders off")
	elif seconds< -3.:
		KIT.set_copy(due,"Departs in "+clock_text(-eta))
		KIT.set_copy(call,"Board the Express")
	elif seconds<0.:
		KIT.set_copy(due,"Closing doors")
		KIT.set_copy(call,"Hold the doors")
	elif skip_ready:
		KIT.set_copy(due,"Arrives in "+clock_text(eta))
		KIT.set_copy(call,"Skip wait")
	elif seconds<DIAGRAM.RUN-4.:
		KIT.set_copy(due,"Arrives in "+clock_text(eta))
		KIT.set_copy(call,"Call the next train" if eta>SCHEDULE.SUMMON else "Approaching platform")
	else:
		KIT.set_copy(due,"Arriving now")
		KIT.set_copy(call,"Stand clear of the edge")

func _signal(ready_to_skip:bool)->void:
	if skip_ready==ready_to_skip:return
	skip_ready=ready_to_skip
	call.modulate=Color("ffdc82") if skip_ready else Color("98e2c7")
	if bell:
		if skip_ready and _gleam==null:_gleam=KIT.brass(false)
		KIT.light_bell(bell,_gleam,skip_ready)


func focus(eye:Vector3) -> void:
	var close:=eye.distance_squared_to(global_position)<16.*16.
	if close==nearby:return
	nearby=close
	if not nearby and skip_ready:
		_signal(false)
		last_eta=-10000
	if nearby:add_to_group("fixed_controls")
	else:remove_from_group("fixed_controls")

func prompt(_key:String,_point:Vector3,_handle:="") -> String:
	if not is_instance_valid(host):return ""
	return host.board_prompt(high,self)

func outline(_key:String) -> Node:
	return bell if bell else anchor

func use_control(_key:String, _inventory:Node, _side:String, _point:Vector3, _handle:="") -> bool:
	if not is_instance_valid(host) or _inventory!=host.game.inventory:return false
	var finish:bool=host.travel.can_skip(high,self)
	if not host.at_booking(high,self):return false
	if finish:_signal(false)
	if bell:
		if _strike and _strike.is_valid():_strike.kill()
		_strike=bell.create_tween()
		_strike.tween_property(bell,"position:y",-.061,.057 if finish else .071)
		_strike.tween_property(bell,"position:y",.0,.176 if finish else .121)
	return true
