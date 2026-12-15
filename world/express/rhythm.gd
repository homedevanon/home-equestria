extends RefCounted
## One pair of double-acting cylinders, cranks a quarter turn apart.
## Joint ticks come from the same splice positions that dress the rails.
const GEAR:=preload("res://world/express/running_gear.gd")
const PATH:=preload("res://world/express/diagram.gd")
const STROKE:=GEAR.DRIVER*TAU*.25
var line:PATH
var axle_car:=PackedInt32Array()
var leading:=PackedByteArray()
var offsets:=PackedFloat64Array()
var next:=PackedInt32Array()
var contacts:=PackedInt32Array()
var hit_count:=0
var beats:=0
var quarter:=-1
var last:=INF
var exhaust:=0
var crossings:=0

func setup(road:PATH) -> void:
	for i in road.cars.size():
		var car:Dictionary=road.cars[i]
		for side:float in [-1.,1.]:
			if i==0 and side<.0:
				for shaft:float in GEAR.DRIVES:
					leading.append(int(shaft==GEAR.DRIVES[-1]))
					axle_car.append(i)
					offsets.append(car.center+shaft)
			else:
				for axle:float in ([.0] if i==1 else [-GEAR.AXLE,GEAR.AXLE]):
					leading.append(int(side>.0 if i==1 else axle>.0))
					axle_car.append(i)
					offsets.append(car.center+side*car.axles*.5+axle)
	next.resize(offsets.size())
	contacts.resize(offsets.size())

func seek(road:PATH,d:float,rolled:float)->void:
	last=d
	line=road
	quarter=floori(rolled/STROKE)
	beats=0
	hit_count=0
	for i in next.size():
		next[i]=line.joints.bsearch(d+offsets[i],false)

func step(road:PATH,d:float,rolled:float,jump:bool)->void:
	var ticks:=floori(rolled/STROKE)
	hit_count=0
	beats=0
	if jump or line!=road or d<last or d>last+6. or ticks<quarter:
		seek(road,d,rolled)
		return
	if last==d:return
	last=d
	beats=ticks-quarter
	exhaust+=beats
	quarter=ticks
	var seams:=line.joints
	for i in next.size():
		var index:=next[i]
		if index==seams.size() or d+offsets[i]<seams[index]:continue
		contacts[hit_count]=i
		hit_count+=1
		next[i]=index+1
	crossings+=hit_count

func impact(at:int)->float:
	var wheel:=contacts[at]
	return line.joints[next[wheel]-1]

