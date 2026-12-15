extends Node3D
## A passenger car is one moving room. Its glass, hands, walking surfaces,
## cabinets and seats are all local to the same body frame.
const KIT := preload("res://world/express/workshop.gd")
const WAY := preload("res://world/express/diagram.gd")
const ROOM := preload("res://world/household/room.gd")
const GLASS := preload("res://world/express/glazing.gdshader")
const SFX := preload("res://world/audio/interaction_sounds.gd")
const MOVE := preload("res://world/household/motion.gd")
const PAGE := preload("res://world/cooking/book.gd")
var unit: Node3D
var railcar: int
var train_id: int
var host: Node
var spec: Dictionary
var state: Dictionary
var controls := {}
var art := {}
var furniture: ROOM
var ticket: Node3D
var text: Array[Label3D] = []
var last_copy := ""
var gate: StaticBody3D
var openings: Array[Dictionary]=[]
var gap := -1.
var lod := -1
var frame: StaticBody3D
var places: Array[Node3D]=[]
var moving_bodies:Array[StaticBody3D]=[]

func build(parent: Node3D, kit: KIT, service: Node, id: int, index: int, memory:Dictionary, ui:Node) -> void:
	name="PassengerRoom"
	parent.add_child(self)
	unit=parent
	host=service
	railcar=index
	train_id=id
	spec=kit.spec
	state=memory
	var glass:=ShaderMaterial.new()
	glass.shader=GLASS
	for key:String in spec.pieces:
		var data:Dictionary=spec.pieces[key]
		var kind:String=data.kind
		if kind=="low":continue
		var reach:=104.
		if kind in ["fine","galley"]:reach=34.
		elif kind in ["inside","articulated"]:reach=64.
		var m:=kit.mount(self,key,reach,false)
		m.position=KIT.FURNITURE.at(data.pivot)
		if kind in ["glass","door_glass"]:m.material_override=glass
		if data.get("off",false):m.hide()
		if kind in ["door","door_glass"]:
			openings.append({"node":m,"at":m.position,"travel":data.direction*data.get("stroke",.748)})
		art[key]=m
	frame=KIT.FURNITURE.shell(self,spec)
	frame.set_meta("audio_material","wood")
	for row:Dictionary in spec.seats:
		var bench:=KIT.bench(self,row.key,KIT.FURNITURE.at(row.center),row.yaw,row.height,row.width,row.depth,row.seats,false,row.back)
		if row.type=="sofa": KIT.FURNITURE.COUCH.install(bench)
		for seat:Node in bench.get_children():
			if seat.is_in_group("player_seats"): places.append(seat)
	if spec.car.door!=null:
		gate=KIT.FURNITURE.body(self,"ClosedDoors")
		KIT.FURNITURE.box(gate,Vector3(spec.car.width*.5-.093,WAY.FLOOR+1.11,-spec.car.door),Vector3(.171,2.295,1.452))
	if spec.has("ticket"):_labels()
	if spec.has("home"):
		var doc:Dictionary=spec.home
		set_meta("home",doc)
		furniture=ROOM.new()
		furniture.name="Galley"
		add_child(furniture)
		var saved:Dictionary=state.get_or_add("galley",{})
		furniture.setup(self,"express:"+str(id),saved,ui)
		for item:Node in furniture.items.values(): item.set_meta("mobile_table",true)
	for row:Dictionary in spec.controls:
		var pivot:=KIT.FURNITURE.at(row.center)
		var target:=KIT.target(self,row.id,pivot,KIT.FURNITURE.size(row.size))
		target.rotation.y=row.angle
		controls[row.id]=row
		if row.action in ["Lamp","Hearth","Blind","Pleat","Hatch"]:_pose(row,false)
	for solid:StaticBody3D in find_children("*","StaticBody3D",true,false):
		moving_bodies.append(solid)
		if solid.collision_layer&1:solid.set_meta("express_deck",true)
	door(.0)

## CharacterBody3D can step before the end-of-frame scene notification.
## Deliver nearby physics transforms before carrying a rider or aiming a hand.
func sync_physics() -> void:
	for b in moving_bodies:b.force_update_transform()

func activate(nearby:bool) -> void:
	if nearby==is_in_group("fixed_controls"):return
	if nearby:add_to_group("fixed_controls")
	else:remove_from_group("fixed_controls")

func shadows(quality:int) -> void:
	if quality==lod:return
	lod=quality
	for k:String in art:
		var info: Dictionary=spec.pieces[k]
		var m: MeshInstance3D=art[k]
		var on:bool=info.shadow==true and (quality>=3 or quality>=2 and info.kind=="shell")
		m.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func door(amount:float) -> void:
	if not gate or is_equal_approx(gap,amount):return
	gap=amount
	gate.collision_layer=0 if amount>.812 else 1
	for part: Dictionary in openings:
		var m:MeshInstance3D=part.node
		m.position=Vector3(part.at)+Vector3.FORWARD*part.travel*amount
		m.visible=amount<.994

func _labels() -> void:
	var pose:Array=spec.ticket
	ticket=Node3D.new()
	ticket.name="TravelCard"
	ticket.transform=Transform3D(Basis(Vector3.UP,pose[1]),KIT.FURNITURE.at(pose[0]))
	add_child(ticket)
	text.append(KIT.label(ticket,"",Vector3(0,.271,.0),.411,.093,"ffde91",true))
	text.append(KIT.label(ticket,"",Vector3(0,.139,.0),.491,.062,"ffefd6"))
	text.append(KIT.label(ticket,"",Vector3(0,-.026,.0),.398,.076,"512338"))
	text.append(KIT.label(ticket,"",Vector3(0,-.256,.0),.395,.074,"113e39"))
	for item:Label3D in text:item.visibility_range_end=7.45

func display(headline:String,journey:String,primary:String,secondary:String) -> void:
	if not ticket:return
	var id:=headline+journey+primary+secondary
	if last_copy==id:return
	last_copy=id
	var lines:=[headline,journey,primary,secondary]
	for i in text.size():KIT.set_copy(text[i],lines[i])

func outline(id:String) -> Node:
	if not controls.has(id):return null
	var tag:String=controls[id].part
	var m:MeshInstance3D=art[tag]
	if controls[id].action=="Door" and gap>.71:return art.Step
	return m if m.visible else null

func prompt(key:String,_at:Vector3,_handle:="") -> String:
	if not controls.has(key):return ""
	var entry:Dictionary=controls[key]
	var on:=_on(entry)
	match str(entry.action):
		"Lamp":return "Switch off light" if on else "Switch on light"
		"Blind":return "Raise blind" if on else "Lower blind"
		"Pleat":return "Draw curtain back" if on else "Close curtain"
		"Hatch":return "Close firebox" if on else "Look into firebox"
		"Hearth":return "Dampen the fire" if on else "Kindle the stove"
		"Pantry":return "Check ingredients"
	if not is_instance_valid(host):return ""
	return host.car_prompt(train_id,railcar,entry.action)

func _on(entry:Dictionary) -> bool:
	return state.get(entry.part,entry.action in ["Lamp","Hearth"])

func _pose(row:Dictionary, animated:bool) -> void:
	var value:=_on(row)
	var node:=art[row.part] as MeshInstance3D
	var t:=Transform3D(Basis.IDENTITY,KIT.FURNITURE.at(spec.pieces[row.part].pivot))
	match str(row.action):
		"Blind": t.basis=t.basis.scaled_local(Vector3(1.,1. if value else .065,1.))
		"Pleat": t.basis=t.basis.scaled_local(Vector3(1.,1.,1. if value else .193))
		"Hatch": t.basis=Basis(Vector3.UP,1.951 if value else 0.)
		"Lamp","Hearth":
			node.set_instance_shader_parameter("warmth",1. if value else .0)
			if row.action=="Hearth":node.visible=value
			return
	MOVE.play(node,t,.328 if animated else .0)

func use_control(key:String, inventory:Node, _side:String, at:Vector3, _handle:="")->bool:
	if not controls.has(key):return false
	var row:Dictionary=controls[key]
	var action:String=row.action
	if action in ["Blind","Pleat","Hatch","Lamp","Hearth"]:
		state[row.part]=not _on(row)
		_pose(row,true)
		SFX.play_at(get_node(NodePath(key)),"select" if action=="Lamp" else "cover")
		return true
	if action=="Pantry":
		return PAGE.open(inventory,get_node(NodePath(key)),[],true)
	if not is_instance_valid(host):return false
	return host.car_action(train_id,railcar,action,at)

func cab(speed:float, wanted:float, slow:bool, brake:bool, ring:float, call:float, clock:float) -> void:
	if not art.has("Needle"):return
	art.Needle.rotation.z=lerpf(2.356,-2.356,clampf(speed*.04,.0,1.))
	var level:=clampf(.421+.322*wanted-.144*call+.008*sin(clock*2.43),.05,.95)
	art.Steam.rotation.z=lerpf(2.356,-2.356,level)
	art.Brake.rotation.x=.583 if brake else -.153
	art.Regulator.rotation.x=.65 if slow else -.312
	art.Chime.rotation.x=.713*ring*sin(clock*13.)
	art.Bell.position.y=spec.pieces.Bell.pivot[2]-.196*ring
	art.Whistle.position.y=spec.pieces.Whistle.pivot[2]-.233*call
