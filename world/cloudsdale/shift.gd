extends RefCounted
## One worker's shift at real stations. A batch moves on only while the worker
## stands at the station that has it. Left alone it spoils. The last step sends
## it down a coloured channel, and the wrong one wastes the batch.
##
## A resident's day drives the same line, in this order:
##   works.start(id, body)   city.part("works"). Begins and makes it the city's running shift.
##   next_station()          "" while a station is busy, its channel is blocked or the shift is over
##   stand(key)              where she stands, on the floor, facing the work (-Z)
##   use(key)                once she is there. The city ticks it, progress() says how far it is.
##   leave()                 when something else calls her away. `finished` always fires once.
signal moved(station:String,batch:Dictionary)
signal finished(report:Dictionary)
const NEAR:=1.9
const WILT:=40.
const LOST:=3
## This far from every station for this long is a shift left behind.
const STRAY:=45.
const GONE:=75.
var job:Dictionary={}
var worker:=""
var over:=true
var base:=Vector3.ZERO
var step:=0
var busy:=false
var station:=""
var work:=.0
var idle:=.0
var made:=0
var spoiled:=0
var blocked:Array[String]=[]
## The resident who has the shift. Anon needs none, the city passes the camera.
var body:WeakRef
## Who stands at the busy station. Anon may lend a hoof on somebody else's line.
var by:=""
var hand:WeakRef
var helped:=0
var left:=false
var away:=.0

## A usable line needs every step and, when it has colours, a station for each.
static func assemble(raw:Variant,stations:Array)->Dictionary:
	if not raw is Dictionary or not raw.get("hours") is Array or raw.hours.size()!=2:return {}
	for h:Variant in raw.hours:
		if not typeof(h) in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(h)):return {}
	var steps:Array=[]
	for row:Dictionary in stations:
		var n:Variant=row.raw.get("step")
		if not typeof(n) in [TYPE_FLOAT,TYPE_INT] or n<0 or n>12:return {}
		while steps.size()<=int(n):steps.append([])
		steps[int(n)].append(row)
	if steps.is_empty() or steps.any(func(s:Array)->bool:return s.is_empty()):return {}
	var colours:Array=[]
	for row:Dictionary in steps[-1]:
		if row.raw.get("channel") is String and row.raw.channel!="":colours.append(row.raw.channel)
	if not colours.is_empty() and colours.size()!=steps[-1].size():return {}
	return {"title":str(raw.get("title","Weather")),"from":float(raw.hours[0]),"to":float(raw.hours[1]),
		"steps":steps,"colours":colours,"quota":clampi(int(raw.get("quota",3)) if typeof(raw.get("quota",3)) in [TYPE_FLOAT,TYPE_INT] else 3,1,40)}

static func hours_open(row:Dictionary,hour:float)->bool:
	return hour>=row.from and hour<row.to if row.from<=row.to else hour>=row.from or hour<row.to

func begin(line:Dictionary,who:String,hour:float,root:Vector3,actor:Node3D=null)->bool:
	if not over or who=="" or line.is_empty() or not hours_open(line,hour):return false
	job=line
	body=weakref(actor) if actor!=null else null
	helped=0
	left=false
	away=.0
	worker=who
	base=root
	over=false
	step=0
	made=0
	spoiled=0
	_drop()
	return true

func colour()->String:
	return "" if job.colours.is_empty() else job.colours[(made+spoiled)%job.colours.size()]

func _row(key:String)->Dictionary:
	for row:Dictionary in job.steps[step]:
		if row.id==key:return row
	return {}

# ---- for whoever works here ----

func find(key:String)->Dictionary:
	for rows:Array in job.get("steps",[]):
		for row:Dictionary in rows:
			if row.id==key:return row
	return {}

## The station that has the batch now, with the right channel for its colour.
func next_station()->String:
	if over or busy:return ""
	var want:=colour() if step==job.steps.size()-1 else ""
	if want!="" and want in blocked:return ""
	for row:Dictionary in job.steps[step]:
		if want=="" or row.raw.get("channel")==want:return row.id
	return ""

func stand(key:="")->Transform3D:
	var row:=find(key if key!="" else next_station())
	if row.is_empty():return Transform3D(Basis(),Vector3.INF)
	return Transform3D(Basis(Vector3.UP,row.yaw),base+row.pos)

## Where a hoof touches the pedal or the wheel.
func contact(key:String)->Vector3:
	var row:=find(key)
	if row.is_empty():return Vector3.INF
	var reach:Variant=row.raw.get("reach",1.)
	return stand(key)*Vector3(0,float(reach) if typeof(reach) in [TYPE_FLOAT,TYPE_INT] else 1.,-.6)

func seconds(key:String)->float:
	var row:=find(key)
	return .0 if row.is_empty() else clampf(float(row.raw.get("seconds",6.)),.5,120.)

## 0 to 1 at the busy station.
func progress()->float:
	return clampf(work/seconds(station),.0,1.) if busy else .0

## True while the worker really stands there and the work goes on.
func working()->bool:
	return busy and idle==.0

## The place that counts: whoever uses the busy station, between batches the worker.
func place(camera:Node3D)->Vector3:
	if (by if busy else worker)=="player":
		return camera.global_position if is_instance_valid(camera) and camera.is_inside_tree() else Vector3.INF
	var mare:=_here(hand if busy and hand!=null else body)
	return mare.global_position if mare!=null else Vector3.INF

static func _here(who:WeakRef)->Node3D:
	var found:Node3D=who.get_ref() as Node3D if who!=null else null
	return found if found!=null and found.is_inside_tree() and not found.is_queued_for_deletion() else null

func _drop()->void:
	busy=false
	station=""
	by=""
	hand=null
	work=.0
	idle=.0

func prompt(key:String)->String:
	if over or busy:return ""
	var row:=_row(key)
	if row.is_empty():return ""
	var name:=str(row.raw.get("action","Work"))
	if step==job.steps.size()-1 and colour()!="":
		if row.raw.channel in blocked:return ""
		return "Send the "+colour()+" batch down "+row.raw.channel
	return name

## `who` and `actor` only when somebody helps on another's line.
func use(key:String,who:="",actor:Node3D=null)->bool:
	if prompt(key).is_empty():return false
	busy=true
	station=key
	by=who if who!="" else worker
	hand=weakref(actor) if actor!=null else null
	work=.0
	idle=.0
	moved.emit(key,{"step":step,"colour":colour()})
	return true

func tick(delta:float,hour:float,at:Vector3)->void:
	if over:return
	if not hours_open(job,hour):
		close()
		return
	if body!=null and _here(body)==null or _strayed(delta,at):
		leave()
		return
	if not busy:
		if step>0:_wait(delta)
		return
	var row:=_row(station)
	var gap:Vector3=at-(base+row.pos)
	# Another storey straight above the station is not at the station.
	if not at.is_finite() or Vector2(gap.x,gap.z).length()>NEAR or gap.y< -.6 or gap.y>2.4:
		_wait(delta)
		return
	idle=.0
	work+=delta
	if work<clampf(float(row.raw.get("seconds",6.)),.5,120.):return
	var last:bool=step==job.steps.size()-1
	var wrong:bool=last and colour()!="" and row.raw.channel!=colour()
	if by!=worker:helped+=1
	_drop()
	if not last:
		step+=1
		return
	step=0
	if wrong:_spoil()
	else:
		made+=1
		moved.emit(row.id,{"step":-1,"colour":str(row.raw.get("channel",""))})
		if made>=job.quota:close()

## Between batches nothing is waiting for her, so only the distance tells.
func _strayed(delta:float,at:Vector3)->bool:
	var here:=busy
	if not busy and at.is_finite():
		for rows:Array in job.steps:
			for row:Dictionary in rows:here=here or at.distance_squared_to(base+row.pos)<STRAY*STRAY
	away=.0 if here else away+delta
	return away>GONE

func leave()->Dictionary:
	if over:return {}
	left=true
	return close()

func _wait(delta:float)->void:
	idle+=delta
	if idle<WILT:return
	_drop()
	step=0
	_spoil()

func _spoil()->void:
	spoiled+=1
	moved.emit("",{"step":-1,"colour":""})
	if spoiled>=LOST:close()

func close()->Dictionary:
	if over:return {}
	over=true
	var report:={"worker":worker,"made":made,"spoiled":spoiled,"quota":job.quota,"passed":made>=job.quota,"helped":helped,"left":left}
	_drop()
	body=null
	finished.emit(report)
	return report
