extends Node
## The Weather Factory at work. shift.gd keeps the rules, this moves the real fittings by them: the
## pedal and its bellows, the mixing wheel and its paddle, the colour wheels and what they pour.
## Anon and a resident use the same line. When nobody stands there, when a batch is lost and when
## the shift ends, every part eases back to the pose the art came in.
##
## For a resident's day:  var shift:=works.start(id, body)  then see the list in shift.gd.
const SHIFT:=preload("res://world/cloudsdale/shift.gd")
const SFX:=preload("res://world/audio/interaction_sounds.gd")
const JOB_SHIFT:=preload("res://world/mechanics/jobs/job_shift.gd")
const JOBS:=preload("res://world/mechanics/jobs/jobs.gd")
const CURRENCY:=preload("res://world/ui/currency.gd")
const LINE:="weather"
const JOB:="weather_factory"
## The game's one hourly wage, the same as behind the Hayburger counter.
const RATE:={"per_hour":10,"max_hours":8.}
const ON_DUTY:=30.
const TURN:=1.8326
const STROKES:=3.
const GRIP:=14.
const POURS:=.068
var city:Node3D
var art:Node3D
var fittings:Dictionary={}
## Material of a running basin or chute, and the strength the art gave it.
var basins:Dictionary={}
var surge:=1.
var _surge_to:=1.
var _surge_left:=.0
var _shift:SHIFT
var _duty:JOB_SHIFT
var _count:=.0
var _loop:=0
var _pouring:Node3D

func open(owner_:Node3D,scene:Node3D)->void:
	city=owner_
	art=scene.find_child("WeatherArt",true,false) as Node3D
	if art==null or not city.data.jobs.has(LINE):
		set_process(false)
		return
	for rows:Array in city.data.jobs[LINE].steps:
		for row:Dictionary in rows:_fit(row)
	for node:Node in art.get_children():_basin(node)
	for node:Node in scene.find_children("Flow *","MeshInstance3D",true,false):_basin(node)

func close()->void:
	set_process(false)
	_bind(null)
	for fit:Dictionary in fittings.values():
		fit.now=.0
		_pose(fit)
	_hush()
	for mat:ShaderMaterial in basins:mat.set_shader_parameter(&"flow",basins[mat])
	fittings.clear()
	basins.clear()
	surge=1.
	art=null

func _exit_tree()->void:
	# The whole world went at once: nobody called close().
	if art!=null:close()

# ---- the line, for whoever works here ----

func line()->Dictionary:
	return city.data.jobs.get(LINE,{}) if is_instance_valid(city) else {}

## The shift that runs now, or null.
func running()->SHIFT:
	var now:SHIFT=city.shift if is_instance_valid(city) else null
	return now if now!=null and not now.over else null

func open_now()->bool:
	return not line().is_empty() and SHIFT.hours_open(line(),city._hour())

func vacant()->bool:
	return open_now() and running()==null

## Begins a resident's shift, or null when the line is closed or taken. The body must be in the city.
func start(who:String,actor:Node3D)->SHIFT:
	if who=="" or who=="player" or not vacant() or not is_instance_valid(actor) or not actor.is_inside_tree():return null
	var next:=SHIFT.new()
	if not next.begin(line(),who,city._hour(),city.data.root,actor):return null
	city.shift=next
	_bind(next)
	return next

func outline(key:String)->Node3D:
	var fit:Dictionary=fittings.get(key,{})
	return fit.node if not fit.is_empty() and is_instance_valid(fit.node) else null

# ---- the fittings ----

func _part(kind:String,part:String)->Dictionary:
	for raw:Variant in art.get_meta("fittings",[]):
		if raw is Dictionary and raw.get("type")==kind and (part=="" or raw.get("part")==part):return raw
	return {}

static func _vector(raw:Variant)->Vector3:
	return Vector3(raw[0],raw[1],raw[2]) if raw is Array and raw.size()==3 else Vector3.ZERO

func _fit(row:Dictionary)->void:
	var node:=art.get_node_or_null(str(row.raw.get("part",""))) as MeshInstance3D
	if node==null:
		push_warning("[cloudsdale] the weather line has no part for "+row.id)
		return
	var fit:={"node":node,"rest":node.transform,"now":.0,"beat":-1}
	fittings[row.id]=fit
	var tread:=_part("treadle",str(node.name))
	if not tread.is_empty():
		fit.throw=float(tread.get("throw",.136))
		var sleeve:=art.get_node_or_null(str(tread.get("sleeve",""))) as MeshInstance3D
		if sleeve!=null:
			var bag:=_part("bellows",str(sleeve.name))
			fit.sleeve=sleeve
			fit.sleeve_rest=sleeve.transform
			fit.foot=sleeve.get_aabb().position.y
			fit.squeeze=clampf(float(bag.get("compressed",.071))/maxf(float(bag.get("rest",.207)),.01),.05,1.)
		return
	var flow:MeshInstance3D=art.get_node_or_null(str(row.raw.get("flow",""))) as MeshInstance3D if row.raw.has("flow") else null
	if flow!=null:
		fit.flow=flow
		return
	# The mixing wheel works the paddle of the nearest vat.
	var near:=9.
	for raw:Variant in art.get_meta("fittings",[]):
		if not raw is Dictionary or raw.get("type")!="tool":continue
		var paddle:=art.get_node_or_null(str(raw.get("part",""))) as MeshInstance3D
		var grip:=_vector(raw.get("position"))
		if paddle==null or grip.distance_to(node.position)>=near:continue
		near=grip.distance_to(node.position)
		var axes:Array=raw.get("axes",[])
		var tip:=_vector(raw.get("tip"))
		if axes.size()!=3:continue
		fit.paddle=paddle
		fit.paddle_rest=paddle.transform
		fit.grip=grip
		fit.tip=_vector(axes[0])*tip.x+_vector(axes[1])*tip.y+_vector(axes[2])*tip.z
		fit.radius=float(raw.get("radius",.179))
		fit.phase=.0

func _basin(node:Node)->void:
	if not node is MeshInstance3D or not str(node.name).begins_with("Flow "):return
	var mat:=(node as MeshInstance3D).material_override as ShaderMaterial
	if mat==null or basins.has(mat):return
	var flow:Variant=mat.get_shader_parameter(&"flow")
	if flow is float:basins[mat]=flow

static func _held(p:float)->float:
	return smoothstep(.0,.2,p)*(1.-smoothstep(.78,1.,p))

func _process(delta:float)->void:
	if city.shift!=_shift:_bind(city.shift)
	var key:=_shift.station if _shift!=null and _shift.working() else ""
	for id:String in fittings:
		var fit:Dictionary=fittings[id]
		var goal:=.0
		if id==key:
			var p:=_shift.progress()
			goal=.5-.5*cos(TAU*STROKES*p) if fit.has("throw") else _held(p)
			_sound(fit,p)
		elif fit.now==.0:continue
		else:fit.beat=-1
		fit.now=lerpf(fit.now,goal,1.-exp(-delta*GRIP))
		if absf(fit.now-goal)<.002:fit.now=goal
		if fit.has("phase"):fit.phase=fposmod(fit.phase+delta*3.31*fit.now,TAU)
		_pose(fit)
	_run_basins(delta)
	_on_duty(delta)

func _pose(fit:Dictionary)->void:
	if not is_instance_valid(fit.node):return
	var node:Node3D=fit.node
	var now:float=fit.now
	if fit.has("throw"):
		node.transform=(fit.rest as Transform3D).translated(Vector3.DOWN*fit.throw*now)
		if fit.has("sleeve") and is_instance_valid(fit.sleeve):
			var s:=lerpf(1.,fit.squeeze,now)
			fit.sleeve.transform=fit.sleeve_rest*Transform3D(Basis.from_scale(Vector3(1.,s,1.)),Vector3(.0,fit.foot*(1.-s),.0))
		return
	node.transform=fit.rest*Transform3D(Basis(Vector3.BACK,TURN*now),Vector3.ZERO)
	if fit.has("flow") and is_instance_valid(fit.flow):
		fit.flow.visible=now>POURS
		if fit.flow.visible:_pour(fit.flow,now)
		elif _pouring==fit.flow:_hush()
	if fit.has("paddle") and is_instance_valid(fit.paddle):
		var tip:Vector3=fit.tip
		var sweep:=Vector3(cos(fit.phase),.0,sin(fit.phase))*float(fit.radius)*now
		var turn:=Basis(Quaternion(tip.normalized(),(tip+sweep).normalized())) if now>.0 else Basis()
		var grip:Vector3=fit.grip
		fit.paddle.transform=Transform3D(turn,grip-turn*grip)*(fit.paddle_rest as Transform3D)

# Recorded sounds the game already has: steam for the bellows, metal for a wheel, running water.
func _sound(fit:Dictionary,p:float)->void:
	var beat:=int(p*STROKES+.72) if fit.has("throw") else 0
	if beat==fit.beat:return
	fit.beat=beat
	if fit.has("throw"):
		if beat>0:SFX.play_event(fit.node,"prop_vent",{"intensity":.62},fit.node.to_global(fit.node.get_aabb().get_center()))
	else:SFX.play_event(fit.node,"prop_impact",{"material":"metal","intensity":.38})

func _pour(flow:Node3D,now:float)->void:
	if _pouring!=flow:_hush()
	if _loop==0:
		_loop=SFX.start_loop(flow,"env_water_edge",{"intensity":.4*now})
		_pouring=flow
	elif not SFX.update_loop(flow,_loop,{"intensity":.4*now}):_loop=0

func _hush()->void:
	if _loop!=0 and is_instance_valid(_pouring):SFX.stop_loop(_pouring,_loop,.3)
	_loop=0
	_pouring=null

func _run_basins(delta:float)->void:
	if _surge_left>.0:
		_surge_left-=delta
		if _surge_left<=.0:_surge_to=1.
	if surge==_surge_to:return
	surge=move_toward(surge,_surge_to,delta*.6)
	for mat:ShaderMaterial in basins:mat.set_shader_parameter(&"flow",float(basins[mat])*surge)

func _surge(strength:float,seconds:float)->void:
	_surge_to=strength
	_surge_left=seconds

# ---- the shift ----

func _bind(next:SHIFT)->void:
	if _shift==next:return
	if _shift!=null:
		if _shift.moved.is_connected(_on_moved):_shift.moved.disconnect(_on_moved)
		if _shift.finished.is_connected(_on_finished):_shift.finished.disconnect(_on_finished)
	_shift=next
	_duty=null
	if next==null or next.over:return
	next.moved.connect(_on_moved)
	next.finished.connect(_on_finished)
	if next.worker=="player":
		_duty=JOB_SHIFT.new()
		_duty.start(JOB,_clock())

func _on_moved(station:String,batch:Dictionary)->void:
	if batch.get("step")!=-1:return
	if station=="":_surge(.42,7.)
	else:_surge(1.75,11.)

func _clock()->float:
	var clock:=get_node_or_null("/root/TimeOfDay")
	return float(clock.day)*24.+float(clock.hours) if clock!=null else -1.

func _on_duty(delta:float)->void:
	if _duty==null:return
	_count+=delta
	if _count<.7:return
	_count=.0
	_tally()

func _tally()->void:
	var eye:=preload("res://world/player_view.gd").camera(self)
	var near:=false
	if eye!=null:
		for rows:Array in _shift.job.steps:
			for row:Dictionary in rows:near=near or eye.global_position.distance_to(_shift.base+row.pos)<ON_DUTY
	_duty.count(_clock(),near,RATE.max_hours)

func _on_finished(report:Dictionary)->void:
	if _duty==null or not is_inside_tree():
		_duty=null
		return
	_tally()
	var duty:=_duty
	_duty=null
	if report.left:return
	var text:="Shift over · %d of %d batches poured"%[report.made,report.quota]
	# A line that lost its batches, or never sent one out, earns nothing.
	if report.spoiled>=SHIFT.LOST or report.made==0:
		_say(text+". The rest was spoiled." if report.spoiled>0 else text+".")
		return
	var hub:=get_tree().get_first_node_in_group("mechanics")
	var game:Node=hub.get("game") as Node if hub!=null else null
	if game==null:
		_say(text+".")
		return
	var jobs:Node=JOBS.of(get_tree())
	var pay:Dictionary=duty.end(game,["town"],int(jobs.next_serial()) if jobs!=null else -1,RATE)
	if pay.paid and pay.wage>0:
		SFX.play_purchase(art)
		text+=" · "+CURRENCY.amount(pay.wage)+" paid"
	_say(text+".")

func _say(text:String)->void:
	var hub:=get_tree().get_first_node_in_group("mechanics")
	var game:Node=hub.get("game") as Node if hub!=null else null
	var bag:Variant=game.get("inventory") if game!=null else null
	if is_instance_valid(bag) and is_instance_valid(bag.get("hotbar")):bag.hotbar.set_message(text)
