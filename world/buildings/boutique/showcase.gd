extends RefCounted
## A day shift uses the right-hand aisle. The foot of the stair, two
## clothing departments, a physical wardrobe and the lobby stay separate.
const KIT:=preload("res://world/buildings/golden_oak/furniture_kit.gd")
const SPOT:=preload("res://world/customization/thread/station.gd")
const CLOTH:=preload("res://world/customization/thread/weave.gd")
const POST:=Vector3(.05,0,-1.86)
const CUSTOMER:=Vector3(-.19,0,1.00)
const RAIL:=Vector3(-2.563,0,-.92)
const SHIRT:=preload("res://world/buildings/boutique/couture/mariner.res")
const VEST:=preload("res://world/buildings/boutique/couture/gilet.res")
const HAT:=preload("res://world/customization/thread/Propeller.res")
const BENCH:=preload("res://world/buildings/boutique/couture/comptoir.res")
const CABINET:=preload("res://world/buildings/boutique/couture/brocade.res")


static func _sample(room:Node3D,cut:String,mesh:Mesh,center:Vector3,size:Vector3)->void:
	var label:String=CLOTH.PIECE.LABELS[cut].to_pascal_case()
	var visible:MeshInstance3D=room._piece(label,mesh,Vector3.ZERO)
	visible.set_meta("sample",cut)
	if cut=="cap":
		visible.position=Vector3(.0,.608-mesh.get_aabb().position.y,-.596)
		var style:=CLOTH.PIECE.defaults(cut)
		style.fabric="bb4151"
		style.trim="e8b064"
		style.print=0
		visible.material_override=CLOTH.paint(style)
	var touch:=KIT.box_body(room,label+"Sample",size,center)
	SPOT.install(touch,"",cut,visible)


static func install(room:Node3D)->void:
	room.add_to_group("boutique_workrooms")
	# The arcade, trim and floor behind each bolt are one draw group.
	for i in 7:
		var a:=deg_to_rad(125.+9.*i)
		var base:=KIT.box_body(room,"Satins"+str(i),Vector3(.467,.961,.47),Vector3(2.952*sin(a),.48,2.952*cos(a)))
		base.rotation.y=a+PI
	var cabinet:MeshInstance3D=room._piece("LookingGlass",CABINET,Vector3.ZERO)
	cabinet.set_meta("wardrobe",true)
	var rack:=KIT.box_body(room,"FittingWardrobe",Vector3(1.899,2.227,.866),RAIL+Vector3.UP*1.114)
	rack.rotation.y=deg_to_rad(50.)
	SPOT.install(rack,SPOT.FITTING,"",cabinet)
	var bonnet:=KIT.box_body(room,"StripedCrown",Vector3(1.932,.491,1.206),RAIL+Vector3.UP*2.473)
	bonnet.rotation.y=rack.rotation.y
	room._piece("CuttingDesk",BENCH,Vector3.ZERO)
	KIT.box_body(room,"WorkTable",Vector3(2.105,.589,.793),Vector3(0,.2945,-.51))
	_sample(room,"shirt",SHIRT,Vector3(-.607,.750,-.51),Vector3(.494,.339,.427))
	_sample(room,"vest",VEST,Vector3(.607,.795,-.51),Vector3(.471,.409,.428))
	_sample(room,"cap",HAT,Vector3(0,.693,-.51),Vector3(.448,.204,.414))
	for side in [-1.,1.]:
		KIT.box_body(room,"Pins",Vector3(.153,.174,.153),Vector3(.924*side,.697,-.653))
