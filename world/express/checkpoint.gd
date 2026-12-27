extends RefCounted
## Additive to game saves. The ordinary saved position is a station for
## older readers. A current reader resolves the car and its local position
## from the working clock, even if the mounted valley layout changed.
const TRAIN:=preload("res://world/express/train.gd")
const WAY:=preload("res://world/express/diagram.gd")
const RUN:=preload("res://world/express/timetable.gd")
const TRACK:=preload("res://world/express/easement.gd")
var saved_seat:Node3D
var landing:=Vector3.INF

static func _vector(p:Vector3) -> Array:return [p.x,p.y,p.z]

static func _slot(node:Node3D,train:TRAIN) -> int:
	if not is_instance_valid(node):return -1
	for i in train.cars.size():
		if node==train.cars[i]:return i
	for i in train.joins.size():
		if node==train.joins[i]:return WAY.UNITS+i
	return -1

static func save(line:Node,doc:Dictionary) -> void:
	if not line.initialized:return
	var data:Dictionary=line.sheet.pack()
	data.valley=TRACK.valley()
	data.rooms=[]
	for train:TRAIN in line.trains:data.rooms.append(train.cabin_flags.duplicate(true))
	doc.express=data
	line.party.save_standing(doc)
	var feet:Vector3=line.rider.feet()
	var seat:Node3D=line.rider.current_seat()
	for train:TRAIN in line.trains:
		var item:=train.aboard(feet,seat)
		var index:=_slot(item,train)
		if index<0:continue
		var local:=item.to_local(feet)
		var spot:=-1
		if seat and index<WAY.UNITS:spot=train.cars[index].room.places.find(seat)
		data.passenger={"train":train.id,"floor":index,"seat":spot,"local":_vector(local)}
		var fallback:=train.road.at_platform(line.sheet.seconds<WAY.RUN*.5)
		doc.position=_vector(fallback*Vector3(2.941,.067,-2.))
		line.party.save(data,doc)
		break
	line.visits.save(data,doc)
	if is_instance_valid(line.get("airship")):line.airship.save(data,doc)

static func _flags(raw:Variant) -> Dictionary:
	var clean:Dictionary={}
	if not raw is Dictionary or raw.size()>128:return clean
	for id:Variant in raw:
		if not id is String or id.length()>93:continue
		if raw[id] is bool:clean[id]=raw[id]
	return clean

static func _restore_carriages(train:TRAIN,raw:Variant) -> void:
	if not raw is Dictionary:return
	if train.close:train._stow()
	for i in TRAIN.COACHES.size():
		var k:String=TRAIN.COACHES[i]
		var state:Dictionary=train.cabin_flags[k]
		state.clear()
		var part:Variant=raw.get(k)
		if not part is Dictionary:continue
		var allowed:=_flags(part)
		for row:Dictionary in train.cars[i].spec.controls:
			if not row.action in ["Lamp","Blind","Pleat","Hatch","Hearth"]:continue
			if allowed.has(row.part):state[row.part]=allowed[row.part]
		if k=="buffet":state["galley"]=_flags(part.get("galley"))

static func _index(value:Variant,limit:int)->int:
	if not typeof(value) in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(value)):return -1
	return int(value) if value>=0 and value<limit and floorf(value)==value else -1

func restore(line:Node,raw:Variant,fallback:Vector3,residents:Dictionary={}) -> Vector3:
	line.party.reset()
	line.visits.reset()
	saved_seat=null
	landing=Vector3.INF
	if not line.initialized or not raw is Dictionary or not line.sheet.restore(raw):
		if is_instance_valid(line.get("airship")):line.airship.reset()
		return fallback
	line.rider.let_go()
	if raw.get("rooms") is Array and raw.rooms.size()==2:
		for train:TRAIN in line.trains:_restore_carriages(train,raw.rooms[train.id])
	line.visits.restore(raw)
	var spot:Variant=raw.get("passenger")
	if is_instance_valid(line.get("airship")):
		fallback=line.airship.restore(raw,fallback,not raw.has("passenger"))
	if not spot is Dictionary:
		line.refresh(fallback,true,.0)
		return fallback
	var id:=_index(spot.get("train"),2)
	var index:=_index(spot.get("floor"),2*WAY.UNITS-1)
	var local:Variant=spot.get("local")
	if id<0 or index<0 or not local is Array or local.size()!=3:
		line.refresh(fallback,true,.0)
		return fallback
	for n:Variant in local:
		if not typeof(n) in [TYPE_FLOAT,TYPE_INT] or not is_finite(float(n)) or absf(n)>9.:
			line.refresh(fallback,true,.0)
			return fallback
	var path:WAY=line.diagrams[(id+int(line.sheet.swapped))%2]
	var train:TRAIN=line.trains[id]
	var here:=path.point(path.distance(line.sheet.seconds))
	line.refresh(here,true,.0)
	if not train.close:return fallback
	var item:Node3D=train.cars[index] if index<WAY.UNITS else train.joins[index-WAY.UNITS]
	var seat:=-1
	if index<WAY.UNITS:
		seat=_index(spot.get("seat"),item.room.places.size())
		if seat>=0:saved_seat=item.room.places[seat]
	var off:=Vector3(local[0],WAY.FLOOR+.043,local[2])
	if seat>=0:off=Vector3(.0,WAY.FLOOR+.053,item.to_local(saved_seat.global_position).z)
	elif not typeof(spot.get("seat")) in [TYPE_INT,TYPE_FLOAT] or spot.seat!=-1:
		# A removed or corrupt seat could put a standing visitor inside upholstery.
		off.x=.0
	var next:=item.to_global(off)
	if not item.contains(next) or absf(off.x)>1.614:
		next=train.cars[2].free_spot()
		saved_seat=null
	line.visits.keep_clear(train,saved_seat)
	line.party.restore(train,saved_seat,raw.get("party"),residents)
	landing=next
	return next

func settle(line:Node)->void:
	if not landing.is_finite():return
	var body:CharacterBody3D=line.rider.body
	if is_instance_valid(saved_seat) and body.has_method("sit_on") and line.rider.feet().distance_to(landing)<.61:
		var facing:=body.rotation.y
		if body.sit_on(saved_seat) and not line.tracked:body.rotation.y=facing
	line.rider.hitch(line.trains)
	landing=Vector3.INF
	saved_seat=null
