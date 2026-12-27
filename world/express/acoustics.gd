extends Node
## Two moving sound fields. The exact axle and crank events sit over
## independent long takes from inside a carriage and out on the line.
const BANK:=preload("res://world/express/recordings.gd")
const BEAT:=preload("res://world/express/rhythm.gd")
const STOCK:=preload("res://world/express/train.gd")
const ROUTE:=preload("res://world/express/diagram.gd")
const SOUNDS:=preload("res://world/audio/interaction_sounds.gd")
const VIEW:=preload("res://world/player_view.gd")
const SPEED:=13.47

class Consist:
	var beat:=BEAT.new()
	var loops:Dictionary={}
	var inside:=false
	var cover:=.0
	var coast:=.0
	var curve_at:=-200.
	var flagged:=false
	var last_speed:=.0
	var shot_count:=0
	var motion:=0.
	var quiet:=.0
	var following:=false

var collection:=BANK.new()
var line:Node
var ear:=Vector3.ZERO
var units:Array[Consist]=[]
var enabled:=true
var inspect:=false
var played:Dictionary={}
var missed:Dictionary={}

func setup(service:Node)->void:
	name="RailwaySounds"
	line=service
	service.add_child(self)
	collection.warm(self)
	for train:STOCK in line.trains:
		var data:=Consist.new()
		data.beat.setup(train.road)
		units.append(data)

func _exit_tree()->void:
	collection.collect(self,true)
	if is_instance_valid(line):
		for unit:STOCK in line.trains:
			if is_instance_valid(unit):far(unit,true)

func _view()->void:
	var lens:=VIEW.camera(self)
	if not is_instance_valid(lens):lens=line.rider.camera
	ear=lens.global_position

func _muted()->bool:
	return not enabled or line.silenced or not is_instance_valid(line.rider.body) or not ear.is_finite()

func collect()->void:
	if not collection.pending.is_empty():collection.collect(self)

func far(train:STOCK,hard:=false)->void:
	var data:=units[train.id]
	if not data.following:return
	data.following=false
	data.beat.line=null
	if not is_instance_valid(train.cars[0]):return
	for key:String in data.loops:
		SOUNDS.stop_loop(train.cars[0],data.loops[key],.0 if hard else .31)
	data.loops.clear()

func suspend()->void:
	for vehicle:STOCK in line.trains:far(vehicle)

## For a large sound source, project its nearest audible surface along
## the real bearing. The mixer uses the distance law of a hand-held prop.
func _bearing(at:Vector3,spread:float) -> Vector3:
	var diff:=at-ear
	var distance:=diff.length()
	if distance<.001:return ear+Vector3.DOWN*.76
	return ear+diff*maxf(.761/distance,1./spread)

func _moving(source:Node3D,local:Vector3,spread:float)->Vector3:
	if not is_instance_valid(source):return Vector3.INF
	_view()
	return _bearing(source.to_global(local),spread)

func _hit(source:Node3D,key:String,at:Vector3,volume:float,pitch:=1.,spread:=1.,wall:=.0,take:="")->bool:
	if volume<=.011 or not at.is_finite():return false
	var settings:Dictionary={"intensity":volume,"pitch":pitch,"occlusion":wall}
	if not take.is_empty():settings.material=take
	var did:=false
	if key in ["plate","crossing","shoe","curve"]:
		# The car moves away from the joint on impact.
		did=SOUNDS.play_event(source,BANK.PREFIX+key,settings,at)
	else:
		var locator:=_moving.bind(source,source.to_local(at),spread)
		did=SOUNDS.play_moving(source,BANK.PREFIX+key,locator,settings)
	if inspect:
		var tallies:=played if did else missed
		tallies[key]=tallies.get(key,0)+1
	return did

func _bed(vehicle:STOCK,key:String,position:Vector3,gain:float,rate:float,span:float,wall:float)->void:
	var data:=units[vehicle.id]
	var source:=vehicle.cars[0]
	var id:int=data.loops.get(key,0)
	if gain<=.009:
		if id:
			SOUNDS.stop_loop(source,id,.32)
			data.loops.erase(key)
		return
	if not collection.loaded.has(key):return
	var params:Dictionary={"intensity":gain,"pitch":rate,"occlusion":wall}
	var at:=_bearing(position,span)
	if id:
		if SOUNDS.update_loop(source,id,params,at):return
		data.loops.erase(key)
	var start:float=(vehicle.wheels+vehicle.chain)/SPEED
	if key=="idle":start=line.sheet.elapsed
	params.start_seconds=start+vehicle.id*337.48
	id=SOUNDS.start_loop(source,BANK.PREFIX+key,params)
	if id:
		data.loops[key]=id
		SOUNDS.update_loop(source,id,params,at)

func play(which:int,what:String,source:Node3D=null)->void:
	_view()
	if _muted() or which<0 or which>=units.size():return
	var vehicle:STOCK=line.trains[which]
	var data:=units[which]
	if what=="crossing":
		if is_instance_valid(source):_hit(source,"crossing",source.global_position+Vector3.UP*2.,.94,.994,7.3)
		return
	var id:=vehicle.id
	if what=="call" or what=="skip":
		# The same bell, a light request followed by a lower, firmer strike.
		var strong:=what=="skip"
		var point:=source.global_position if is_instance_valid(source) else ear+Vector3.DOWN*.74
		_hit(line.rider.body,"bell",point,.94 if strong else .76,1.04 if strong else 1.353,1.16)
		return
	if not vehicle.active:return
	var car:=vehicle.cars[0]
	var engine:=car.to_global(Vector3(.0,3.443,-1.43))
	var onboard:bool=line.rider.train==id
	var volume:=1.-smoothstep(87.,156.,ear.distance_to(engine))
	if volume<=.01:return
	var muted:=.0 if not onboard or line.rider.mount==car else .32
	match what:
		"whistle":
			var song:="whistle" if id==0 else "double"
			_hit(car,song,engine,volume,1. if id==0 else .81,27.,muted)
		"callout":_hit(car,"toot",engine,.84*volume,1. if id==0 else .856,22.,muted)
		"bell":_hit(car,"bell",engine,volume,1. if id==0 else .86,16.,muted)
		"arrive","closing":
			var at:=vehicle.nearest_door(ear)
			var where:=at.platform(1.373)+Vector3.UP*.91
			var type:="closing" if what=="closing" else "opening"
			_hit(at,type,where,.872,1.,4.)
			if what=="arrive":_hit(car,"exhale",engine,volume*.91,.922,11.,muted)
		"ticket":_hit(line.rider.body,"punch",ear+Vector3.DOWN*.91,.884,1.32,1.44)
		"lever","brake":_hit(car,what,car.to_global(Vector3(.0,2.29,2.43)),.97,.98,2.7)
	data.shot_count+=1

func roll(train:STOCK,dt:float,eye:Vector3,jump:bool)->void:
	ear=eye
	var data:=units[train.id]
	if _muted() or eye.distance_squared_to(train.cars[2].global_position)>169.*169.:
		far(train)
		return
	if not collection.request:collection.approach()
	var before:=data.beat.line
	var shifted:=jump or not data.following or train.road!=before
	data.following=true
	data.inside=line.rider.train==train.id
	data.beat.step(train.road,train.chain,train.wheels+train.chain,shifted)
	if shifted:
		data.curve_at=train.chain-80.
		data.last_speed=train.speed
		data.flagged=train.seconds>3.
		data.cover=.0
		data.coast=.0
		data.motion=.0
		for key:String in data.loops:SOUNDS.stop_loop(train.cars[0],data.loops[key],.0)
		data.loops.clear()
	if dt<=.0:return
	var car:=train.cars[0]
	var stack:=car.to_global(Vector3(.0,3.68,-2.48))
	var centre:=train.road.point(train.chain)
	var forward:Vector3=-train.cars[3].global_basis.z
	var chainage:=train.chain+clampf((eye-centre).dot(forward),-17.3,33.4)
	var feet:=train.road.point(chainage)
	var distance:=ear.distance_to(stack)
	var track_distance:=ear.distance_to(feet)
	var speed:=train.speed
	var nearest:float=train.road.cover(chainage)
	var echo:=smoothstep(-9.,7.,nearest)
	var inside:float=.0
	if data.inside:
		inside=.876
		if car==line.rider.mount or train.cars[1]==line.rider.mount:inside=.187
		elif train.cars[5]==line.rider.mount and train.cars[5].to_local(ear).z>2.493:inside=.285
	data.cover=lerpf(data.cover,inside,1.-exp(-dt*6.8))
	var shutting:bool=line.sheet.brake or speed<data.last_speed-dt*.17
	data.coast=move_toward(data.coast,float(shutting),dt*1.18)
	data.last_speed=speed
	var motion:=smoothstep(.08,1.88,speed)*(.35+.65*clampf(speed/13.,.0,1.))
	var drive:=clampf(speed/SPEED,.5,1.83)
	var audible:=1.-smoothstep(61.,159.,distance)
	var wall:=data.cover*(1.-.33*echo)
	_bed(train,"idle",stack,audible*(1.-.784*motion),1.+.019*sin(line.sheet.elapsed*.39),7.,wall)
	var tread:=motion*(1.-smoothstep(72.,145.,track_distance))
	_bed(train,"running",feet,tread*lerpf(.57,.91,echo)*(1.-.397*wall),drive,4.58,.51*wall)
	_bed(train,"saloon",ear,motion*data.cover*(.849+.128*echo),drive,.92,.072*wall)
	if data.beat.beats>0 and audible>.0 and speed>.026:
		var working:=clampf(.681+(-car.global_basis.z.y)*2.55,.336,1.)*(1.-.729*data.coast)
		var weight:float=[1.,.798,.926,.734][data.beat.quarter%4]
		var clip:="pull" if speed<4.78 else "beat"
		if train.id==1 and clip=="beat":clip="answer"
		var tune:=clampf(.885+.018*speed,.894,1.294)*(1. if train.id==0 else .951)
		_hit(car,clip,stack,audible*working*weight,tune,11.,wall)
	if data.beat.hit_count>0:
		for j in data.beat.hit_count:
			var spot:=train.road.point(data.beat.impact(j))
			var near:=ear.distance_to(spot)
			# The continuous take carries the distant clatter. Only model each
			# axle separately when the listener is close enough to distinguish it.
			var size:=13.5 if data.inside else 10.7
			if near>size:continue
			var axle:=data.beat.contacts[j]
			var id:=data.beat.axle_car[axle]
			var first:=data.beat.leading[axle]!=0
			var own:bool=data.inside and train.cars[id]==line.rider.mount
			var hard:=(.412+.479*motion+.071*echo)*(.847 if first else 1.)
			if own:
				# The floor carries a pair straight to the passenger. Retain
				# its bearing, but limit attenuation under their own coach.
				spot=ear+(spot-ear).limit_length(1.59)
				hard=minf(1.,hard*1.207)
			else:
				hard*=1.-smoothstep(2.4,size,near)
				if data.inside:hard*=.31
			var tone:=(1.018 if first else .892)*clampf(.849+.0092*speed,.86,1.044)
			_hit(train.cars[id],"plate",spot,hard,tone,3.3,.127*wall,"lead" if first else "trail")
	data.motion+=dt
	if data.motion<.095:return
	data.motion=.0
	if train.seconds>1.47 and train.seconds<3.791 and not data.flagged:
		data.flagged=true
		play(train.id,"callout")
	if train.seconds>=-5. and train.seconds<.0:data.flagged=false
	if not data.inside and train.seconds>0. and speed>7.5 and train.chain-data.curve_at>415. and track_distance<19.:
		var ahead:=train.road.point(chainage+8.)-feet
		var aft:=feet-train.road.point(chainage-8.)
		if ahead.angle_to(aft)>.153:
			data.curve_at=train.chain
			_hit(car,"curve",feet,.586+.356*echo,clampf(speed*.057,.773,1.106),3.719,wall*.718)
	if train.seconds>ROUTE.RUN-6.7 and train.seconds<ROUTE.RUN-3.9 and data.quiet<.1:
		data.quiet=24.
		_hit(car,"shoe",feet,.681,.871,4.62,wall*.633)
	data.quiet=maxf(.0,data.quiet-.097)

