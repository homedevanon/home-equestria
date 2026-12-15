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

func forward(id:int)->bool:
	return (id==0)!=swapped

func door_gap() -> float:
	if seconds>=0.:return .0
	var arriving:=smoothstep(-WAY.LAYOVER+.231,-WAY.LAYOVER+1.853,seconds)
	return arriving*(1.-smoothstep(SHUT,DEPART,seconds))

func open() -> bool:
	return seconds<SHUT and door_gap()>.898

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
	blocked=doorway and seconds<0. and seconds>=READY
	if blocked:
		seconds=READY
		return
	# Rate limits apply to the clock, so one train can never run ahead
	# into the single-track section. The grade profile limits speed too.
	var target:=.0 if brake else (SLOW if slow else 1.)
	var acceleration:=1.32 if brake else .821
	pace=move_toward(pace,target,dt*acceleration/maxf(1.62,maximum))
	seconds+=dt*pace
	if seconds>=WAY.RUN:arrive(seconds-WAY.RUN)

func arrive(overshoot:=.0) -> void:
	seconds=-WAY.LAYOVER+clampf(overshoot,.0,1.857)
	swapped=not swapped
	slow=false
	brake=false
	pace=1.
	blocked=false
	changed=true
	circuit+=1

func leave() -> bool:
	if not open():return false
	seconds=maxf(seconds,READY)
	brake=false
	pace=1.
	return true

func summon() -> bool:
	if seconds<.0 or seconds>=WAY.RUN-SUMMON:return false
	seconds=WAY.RUN-SUMMON
	brake=false
	slow=false
	pace=1.
	return true

func pack() -> Dictionary:
	return {"version":MODEL_VERSION,"time":seconds,"swapped":swapped,
		"rate":pace,"slow":slow,"brake":brake,"round":circuit}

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
	return true
