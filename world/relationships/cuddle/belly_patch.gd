extends RefCounted
## A fitted belly patch, sampled on the posed skin in Blender. Every point
## retains the source triangle's skin weights. We only skin the centre and
## four adjacent samples under a moving palm, while the invitation is active.
const COLUMNS:=9
const ROWS:=11
const MIDDLE:=Vector2(4.,5.)
const CELL:=.01
var _source:Dictionary
var _frames:Array[Transform3D]=[]
var _used:=PackedInt32Array()
var _cell:=MIDDLE
var center:=Vector3.INF
var point:=Vector3.INF
var _goal:=Vector3.INF
var _last_hand:=Vector3.INF
var distance:=0.
var _travel:=0.
var _pause:=2.
var _onset:=2.
var _energy:=0.
var _side:=0.
var _near:=0.
var _sweep:=0.
var _tip:=0.
var catch:=0.
var lean:=0.
var direction:=0.
var along:=0.


func bind(data:Dictionary)->void:
	_source=data
	for slot:int in data.bones:
		if not _used.has(slot):_used.append(slot)


func update(rig:Skeleton3D,order:PackedInt32Array)->void:
	if _source.is_empty():return
	if _frames.size()!=order.size():_frames.resize(order.size())
	for i:int in _used:_frames[i]=rig.global_transform*rig.get_bone_global_pose(order[i])
	center=_at(4,5)
	if not _goal.is_finite():return
	var delta:=rig.global_basis.inverse()*(_goal-center)/CELL
	_cell=(MIDDLE+Vector2(delta.x,delta.z)).clamp(Vector2.ZERO,MIDDLE*2.)
	var x:=mini(COLUMNS-2,int(_cell.x))
	var z:=mini(ROWS-2,int(_cell.y))
	var first:=_at(x,z).lerp(_at(x+1,z),_cell.x-x)
	var second:=_at(x,z+1).lerp(_at(x+1,z+1),_cell.x-x)
	point=first.lerp(second,_cell.y-z)


func _at(x:int,z:int)->Vector3:
	var i:=x+z*COLUMNS
	var result:=Vector3.ZERO
	for j in range(_source.start[i],_source.start[i+1]):
		result+=(_frames[_source.bones[j]]*Vector3(_source.positions[j]))*float(_source.weights[j])
	return result


func guide(player:Node3D,mare:Node3D,where:Vector3)->void:
	var size:float=mare.body_scale
	var axis:=mare.global_basis.orthonormalized()
	var local:Vector3=axis.inverse()*(where-center)/size
	_goal=where
	if not _last_hand.is_finite():
		distance=0.
		point=center
		_near=signf((axis.inverse()*(player.global_position-center)).x)
		_side=_near
		_tip=0.
		_sweep=0.
	else:
		# The world-space hand drives the stroke. Breathing and coat
		# movement under a stationary hand cannot manufacture strokes.
		var offset:=axis.inverse()*(where-_last_hand)/size
		var step:=Vector2(offset.x,offset.z).length()
		if step>.00035:
			_travel+=minf(step,.04)
			distance+=minf(step,.04)
			_sweep=clampf(offset.z*125.,-1.,1.)
	_last_hand=where
	_tip=clampf(local.z/.056,-1.,1.)
	if absf(local.x)>.006:_near=clampf(local.x/.037,-1.,1.)


func clear()->void:
	_last_hand=Vector3.INF
	_goal=Vector3.INF
	point=Vector3.INF
	_travel=0.
	distance=0.
	_sweep=0.


func step(dt:float,held:bool,pressure:float)->void:
	_onset+=dt
	_pause+=dt
	if held and _travel>.006:
		if _pause>.43 and _onset>.8:_onset=0.
		_pause=0.
		_energy=minf(1.,_energy+_travel*8.)
		_travel=0.
	if _pause>.12 or not held:
		_energy=move_toward(_energy,0.,dt*(1.7 if held else 2.6))
		_sweep=move_toward(_sweep,0.,dt*5.)
	var opening:=smoothstep(.0,.145,_onset)*(1.-smoothstep(.145,.53,_onset))
	catch=opening*pressure*.85
	_side=lerpf(_side,_near,1.-exp(-6.*dt))
	direction=(_side+1.)*.5
	along=lerpf(along,.5+.32*_tip+.18*_sweep,1.-exp(-9.*dt))
	var yield_to_hand:float=(.12+.88*_energy)*pressure
	lean=lerpf(lean,yield_to_hand,1.-exp(-dt*(6. if held else 7.)))
