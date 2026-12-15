extends RefCounted
## Pivot from the two axle contacts. A driver turns once per circumference.
## The connecting rod has constant length. Its far end slides in the cylinder.
const ROUTE := preload("res://world/express/diagram.gd")
const SHOP := preload("res://world/express/workshop.gd")
const RADIUS := .379
const DRIVER := .66
const OFFSET := .273
const BAR := 1.176
const AXLE := .556
const DRIVES := [-.385,1.156]
var bogies: Array[Node3D] = []
var leading: Array[float] = []
var small: Array[Node3D] = []
var driving: Array[Node3D] = []
var side_rods: Array[Node3D] = []
var mains: Array[Node3D] = []
var pistons: Array[Node3D] = []
var root: Node3D
var engine := false

func fit(car: Node3D, index:int, span:float, model:SHOP, simple:bool) -> void:
	root=Node3D.new()
	root.name="Wheels"
	car.add_child(root)
	engine=index==0
	var tender:=index==1
	for side in [-1.,1.]:
		var axle:=Node3D.new()
		axle.name="Fore" if side>0. else "Aft"
		root.add_child(axle)
		bogies.append(axle)
		leading.append(span*.5*side)
		if not tender and not (engine and side>0.):
			model.mount(axle,"Bogie",49.,false)
		for j in (1 if tender else 2):
			var wheel:=model.mount(axle,"TrailerLow" if simple else "Running",99.,false)
			wheel.name="Axle"+str(j)
			wheel.position=Vector3(0.,ROUTE.RAIL+RADIUS,.0 if tender else (j*2.-1.)*AXLE)
			small.append(wheel)
		if engine:
			var support:=Node3D.new()
			support.name="Valve"+str(side>0.)
			root.add_child(support)
			driving.append(model.mount(support,"DriverLow" if simple else "Driving",99.,false))
			side_rods.append(model.mount(support,"Coupler",99.,false))
			mains.append(model.mount(support,"Connecting",99.,false))
			pistons.append(model.mount(support,"Crosshead",99.,false))

func travel(rail:ROUTE, at:float, roll:float, near:bool) -> void:
	if not near:
		root.hide()
		return
	root.show()
	for j in bogies.size():
		bogies[j].global_transform=rail.pose(at+leading[j],AXLE*2.)
	var spin:=-fposmod(roll/RADIUS,TAU)
	for wheel in small:wheel.rotation.x=spin
	if not engine:return
	var a:=fposmod(roll/DRIVER,TAU)
	for j in 2:
		var wheel:=driving[j]
		wheel.position=Vector3(0.,ROUTE.RAIL+DRIVER,-float(DRIVES[j]))
		wheel.rotation.x=-a
		var s:=1. if j==0 else -1.
		var crank:=a if j==0 else a+PI*.5
		var z:=OFFSET*cos(crank)
		var y:=OFFSET*sin(crank)
		var stroke:=sqrt(BAR*BAR-z*z)
		side_rods[j].position=Vector3(1.182*s,ROUTE.RAIL+DRIVER+z,-DRIVES[0]-y)
		var front:=float(DRIVES[1])+y
		mains[j].transform=Transform3D(Basis(Vector3.RIGHT,atan2(-z,stroke)).scaled_local(Vector3(1.,1.,BAR)),
			Vector3(1.311*s,ROUTE.RAIL+DRIVER+z,-front))
		pistons[j].position=Vector3(1.311*s,ROUTE.RAIL+DRIVER,-front-stroke)
