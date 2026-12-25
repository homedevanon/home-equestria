extends RefCounted
## Tells a wave from carrying a thing about: three quick turns back and forth. One wave counts once.
## The hand has to come to rest before the next. Works on a pointer in pixels and a hand in metres,
## with `reach` as the smallest swing that counts.
const SPAN:=.9
const TURNS:=3
const REST:=.3
var reach:float
var _turns:Array[float]=[]
var _from:=Vector3.INF
var _way:=Vector3.ZERO
var _last:=Vector3.INF
var _still:=0.
var _spent:=false

func _init(reach_:float)->void:reach=reach_

func reset()->void:
	_turns.clear()
	_from=Vector3.INF
	_last=Vector3.INF
	_way=Vector3.ZERO
	_still=0.
	_spent=false

## True in the one moment a wave is complete.
func feed(at:Vector3,time:float,delta:float)->bool:
	if not _last.is_finite():
		_last=at
		_from=at
		return false
	var step:=at-_last
	_last=at
	_still=_still+delta if step.length()<reach*.6*delta else 0.
	if _still>=REST:
		_spent=false
		_turns.clear()
		_way=Vector3.ZERO
		_from=at
		return false
	var run:=at-_from
	if _way==Vector3.ZERO:
		if run.length()>=reach:_way=run.normalized()
		return false
	if step.dot(_way)>=0.:
		if run.dot(_way)>0.:_from=at
		return false
	if run.dot(_way)>-reach:return false
	_way=run.normalized()
	_from=at
	_turns.append(time)
	while not _turns.is_empty() and time-_turns[0]>SPAN:_turns.pop_front()
	if _spent or _turns.size()<TURNS:return false
	_spent=true
	_turns.clear()
	return true
