extends RefCounted
## Both trains share one working clock. They meet at the only passing
## loop. A brake request, an occupied doorway or a stop applies to both.
const WAY := preload("res://world/express/diagram.gd")
const READY := -4.
const SHUT := -3.
const DEPART := -.8
## Ringing the bell can bring the next arrival forward, never postpone it.
const SUMMON := 60.
const SLOW := .49
const MODEL_VERSION := 1
## A request stop holds the shared clock at one surveyed instant, so the
## other train also waits and the single line stays safe.
const STAY := 48.
const EASE := .9
var seconds := -54.
var swapped := false
var pace := 1.
var slow := false
var brake := false
var elapsed := .0
var blocked := false
var changed := false
var circuit := 0
var paused_for_guest:=false
var halts:={}
var booked:Array[bool]=[]
var standing:=0
var waited:=.0
var _brisk:=1.62

func forward(id:int)->bool:
	return (id==0)!=swapped

func door_gap() -> float:
	if seconds>=0.:return .0
	var arriving:=smoothstep(-WAY.LAYOVER+.231,-WAY.LAYOVER+1.853,seconds)
	return arriving*(1.-smoothstep(SHUT,DEPART,seconds))

func open() -> bool:
	return seconds<SHUT and door_gap()>.898

## Only the train at the request stop opens. The other waits with shut doors.
func halted(up:bool)->bool:
	return standing==(1 if up else -1)

func halt_gap()->float:
	return smoothstep(.2,1.9,waited)*(1.-smoothstep(STAY-2.2,STAY,waited))

func boarding(up:bool)->bool:
	return open() or (halted(up) and waited<STAY-2.2 and halt_gap()>.898)

func leaving()->float:
	return maxf(.0,STAY-waited)

## Keep an open or closing door available for at least this long.
func hold(at_least:float)->void:
	if standing!=0:waited=minf(waited,STAY-at_least)
	else:seconds=minf(seconds,-at_least)

## Clock time needed to brake from the current pace to a stand.
func stopping()->float:
	return pace*pace*_brisk*.5/EASE+1.5

func called(up:bool)->bool:
	return up in booked and halts.get(up,-INF)>seconds

## A skip or a nap may never run past a stop that somebody asked for.
func until(up:bool,target:float)->float:
	return minf(target,halts[up]-13.) if called(up) else target

func regulate(scale:bool,stop:bool) -> void:
	slow=scale
	brake=stop

func step(dt:float, maximum:float, doorway:bool, passenger:bool) -> void:
	if not is_finite(dt) or dt<=0.:return
	changed=false
	elapsed+=dt
	if not passenger:
		slow=false
		brake=false
	_brisk=maxf(1.62,maximum)
	if standing!=0:
		pace=.0
		blocked=doorway and waited>=STAY-3.2 and waited<STAY-2.2
		if not blocked:waited+=dt
		if waited>=STAY:standing=0
		return
	blocked=doorway and seconds<0. and seconds>=READY
	if blocked:
		seconds=READY
		return
	# Rate limits apply to the clock, so one train can never run ahead
	# into the single-track section. The grade profile limits speed too.
	var target:=.0 if brake else (SLOW if slow else 1.)
	var acceleration:=1.32 if brake else .821
	pace=move_toward(pace,target,dt*acceleration/maxf(1.62,maximum))
	var stop:=INF
	for up:bool in booked:
		if called(up):stop=minf(stop,halts[up])
	if stop<INF:pace=minf(pace,sqrt(2.*EASE/_brisk*(stop-seconds)))
	seconds+=dt*pace
	if seconds>=stop-.0002:
		seconds=stop
		standing=1 if called_at(true,stop) else -1
		booked.erase(standing>0)
		waited=.0
		pace=.0
		slow=false
		brake=false
	if seconds>=WAY.RUN:arrive(seconds-WAY.RUN)

func called_at(up:bool,moment:float)->bool:
	return up in booked and is_equal_approx(halts[up],moment)

func arrive(overshoot:=.0) -> void:
	standing=0
	seconds=-WAY.LAYOVER+clampf(overshoot,.0,1.857)
	swapped=not swapped
	slow=false
	brake=false
	pace=1.
	blocked=false
	changed=true
	circuit+=1

func leave() -> bool:
	if standing!=0:
		if not boarding(standing>0):return false
		waited=maxf(waited,STAY-3.2)
		return true
	if not open():return false
	seconds=maxf(seconds,READY)
	brake=false
	pace=1.
	return true

func summon() -> bool:
	if seconds<.0 or seconds>=WAY.RUN-SUMMON:return false
	seconds=WAY.RUN-SUMMON
	standing=0
	brake=false
	slow=false
	pace=1.
	return true

func pack() -> Dictionary:
	var row:={"version":MODEL_VERSION,"time":seconds,"swapped":swapped,
		"rate":pace,"slow":slow,"brake":brake,"round":circuit}
	if standing!=0 or not booked.is_empty():
		row.halt={"up":true in booked,"down":false in booked,"standing":standing,"waited":waited}
	return row

static func valid(d:Dictionary) -> bool:
	if not typeof(d.get("version")) in [TYPE_FLOAT,TYPE_INT]:return false
	if d.version!=MODEL_VERSION or not d.get("swapped") is bool:return false
	if not d.get("brake") is bool or not d.get("slow") is bool:return false
	for key in ["time","rate","round"]:
		if not typeof(d.get(key)) in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(d[key])):return false
	return d.time>=-WAY.LAYOVER and d.time<WAY.RUN and d.rate>=.0 and d.rate<=1. and d.round>=0 and d.round<=100000000 and d.round==floorf(d.round)

func restore(d:Dictionary) -> bool:
	if not valid(d):return false
	seconds=d.time
	swapped=d.swapped
	slow=d.slow
	brake=d.brake
	pace=d.rate
	circuit=int(d.round)
	changed=false
	blocked=false
	_recall(d.get("halt"))
	return true

## Optional. A save from before the request stop, or a damaged row, has no call.
func _recall(row:Variant)->void:
	booked.clear()
	standing=0
	waited=.0
	if halts.is_empty() or not row is Dictionary:return
	for up:bool in [true,false]:
		var on:Variant=row.get("up" if up else "down")
		if on is bool and on:booked.append(up)
	for key in ["standing","waited"]:
		if not typeof(row.get(key)) in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(row[key])):return
	if absf(row.standing)!=1. or row.waited<0. or row.waited>=STAY:return
	# The two valley layouts reach the same grass a few seconds apart.
	if absf(seconds-float(halts[row.standing>0.]))>9.:return
	standing=int(row.standing)
	waited=row.waited
	seconds=halts[standing>0]
	pace=.0
