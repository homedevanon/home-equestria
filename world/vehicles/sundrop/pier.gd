extends RefCounted
## Fit the collision-only walk ramp and guards to the authored trestle.
## The step faces remain visible. Lane heights are in the ship's frame.
const KIT:=preload("res://world/express/workshop.gd")
const SHAPE:=preload("res://world/household/surfaces.gd")
const DIRECTORY:="res://world/vehicles/sundrop/"
const START:=16.
const END:=38.56
const DROP:=10.24


static func mount(parent:Node3D,key:String,distance:float)->MeshInstance3D:
	var piece:=MeshInstance3D.new()
	piece.name=key.to_pascal_case()
	piece.mesh=load(DIRECTORY+key+".res")
	piece.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	piece.visibility_range_end=distance
	piece.visibility_range_end_margin=6.
	parent.add_child(piece)
	return piece


static func slope(floor_node:StaticBody3D,a:Vector3,b:Vector3,h:float,width:float)->void:
	var axis:=Basis(Vector3.BACK,atan2(b.y-a.y,b.x-a.x))
	var hull:=SHAPE.box(floor_node,(a+b)*.5-axis.y*(h*.5),Vector3(a.distance_to(b),h,width))
	hull.transform.basis=axis


static func build(meadow:Node3D)->void:
	mount(meadow,"meadow",920.)
	var wall:=SHAPE.body(meadow,"Timbers")
	SHAPE.box(wall,Vector3(11.034,-.193,.0),Vector3(9.94,.423,5.841))
	slope(wall,Vector3(15.969,.018,0),Vector3(END+.11,-DROP-.06,0),.31,3.97)
	for d:float in [-1.,1.]:
		SHAPE.box(wall,Vector3(11.04,.546,d*2.767),Vector3(9.563,1.09,.201))
		for end:float in [6.33,15.792]:
			SHAPE.box(wall,Vector3(end,.546,d*2.373),Vector3(.21,1.09,.833))
		for end:float in [9.93,15.064]:
			SHAPE.box(wall,Vector3(end,1.636,d*2.361),Vector3(.296,3.257,.296))
		slope(wall,Vector3(START,1.081,d*1.934),Vector3(END,1.081-DROP,d*1.934),1.055,.185)
		for x:float in [7.04,11.78,15.47,20.52,25.06,29.5,34.06]:
			var top:float=minf(.0,(START-x)*DROP/(END-START))-.245
			SHAPE.box(wall,Vector3(x,(top-11.5)*.5,d*(2.27 if x<16. else 1.664)),Vector3(.514,11.5+top,.514))
	SHAPE.box(wall,Vector3(12.52,3.24,.0),Vector3(6.23,.31,5.94))
	KIT.label(meadow,"Meadow Landing",Vector3(15.756,3.351,.0),2.579,.49,"ffe397",true,PI*.5)
	var foot:=Node3D.new()
	foot.name="NavigationAnchor"
	meadow.add_child(foot)
	foot.position=Vector3(39.845,-DROP+.04,0.)
	meadow.set_meta("ai_id","meadow_landing")
	meadow.set_meta("ai_label","Meadow Landing")
	meadow.add_to_group("ai_observable")
	meadow.add_to_group("public_berths")


class Rail extends Node3D:
	var board:StaticBody3D
	func block(on:bool)->void:
		if visible==on and board.collision_layer==int(on):return
		visible=on
		board.collision_layer=1 if on else 0


static func gate(frame:Node3D,at:Vector3)->Rail:
	var item:=Rail.new()
	item.name="BoardingRail"
	frame.add_child(item)
	item.position=at
	mount(item,"bridle",144.)
	item.board=SHAPE.body(item,"ClosedGate")
	SHAPE.box(item.board,Vector3(.0,.55,.0),Vector3(.21,1.124,3.99))
	return item
