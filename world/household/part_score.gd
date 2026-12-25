extends RefCounted
## A physical score can drive several installed instruments. No owner of
## menu, input or conversation is needed to wind it or stop it.
const SONGS := "res://world/household/scores.json"
const LIMIT := 96
static var library := {}
var desk:Node3D
var caller:=""
var title:=""
var clock:Tween
var performers:Dictionary={}
var notes:Dictionary={}
var period:=.0
var count:=0
var meter:=0


static func lookup(data:Dictionary)->Dictionary:
	var score:Variant=data.get("score")
	if score is Dictionary:return score
	if not score is String or score.is_empty():return {}
	if library.is_empty():
		var shelf:Variant=JSON.parse_string(FileAccess.get_file_as_string(SONGS))
		if shelf is Dictionary:library=shelf
	var result:Variant=library.get(score)
	return result if result is Dictionary else {}


static func free_instrument(player:Node)->bool:
	return is_instance_valid(player) and player.is_inside_tree() and not player.is_queued_for_deletion() \
		and not player.music_mode and not is_instance_valid(player.practice) and not is_instance_valid(player.ensemble) \
		and is_instance_valid(player.frame) and not player.frame.is_queued_for_deletion() and not player.frame.has_meta("pony_music")


static func _whole(x:Variant,low:int,high:int)->bool:
	return (x is int or x is float) and is_finite(x) and x>=low and x<=high and x==int(x)


func prepare(owner:Node3D,details:Dictionary)->bool:
	var piece:=lookup(details)
	if not piece.get("name") is String or piece.name.is_empty() or piece.name.length()>60:return false
	if not _whole(piece.get("bpm"),60,168) or not _whole(piece.get("meter"),2,6):return false
	if not piece.get("parts") is Dictionary or piece.parts.is_empty() or piece.parts.size()>4:return false
	title=piece.name
	meter=int(piece.meter)
	period=60./float(piece.bpm)
	desk=owner
	for voice:Variant in piece.parts:
		if not voice is String or not details.get(voice) is String:return false
		var id:String=details[voice]
		var board:Node=desk.room.instruments.get(id)
		if not free_instrument(board) or performers.has(id) or board.frame!=desk.room.items.get(id):return false
		var part:Variant=piece.parts[voice]
		if not part is Array or part.size()>LIMIT or part.size()<meter or part.size()%meter!=0:return false
		if count and part.size()!=count:return false
		var midi:=PackedInt32Array()
		var audible:=false
		for pitch:Variant in part:
			if not _whole(pitch,0,127):return false
			if pitch!=0:
				if not board.keys.has(int(pitch)) or not is_instance_valid(board.keys[int(pitch)].node):return false
				audible=true
			midi.append(int(pitch))
		if not audible:return false
		performers[id]=board
		notes[id]=midi
		count=part.size()
	return true


func start(actor:String)->bool:
	if count==0 or actor.is_empty() or clock!=null:return false
	for player:Node in performers.values():
		if not free_instrument(player):return false
	caller=actor
	desk.concert=self
	for player:Node in performers.values():player.ensemble=self
	clock=desk.create_tween()
	# Sound the downbeat now. A nominally accepted turn must not count
	# if the stand or its players are already gone.
	_beat(0)
	if clock==null:return false
	for i in range(1,count):
		clock.tween_interval(period)
		clock.tween_callback(_beat.bind(i))
	clock.tween_interval(period)
	clock.tween_callback(stop)
	return true


func _beat(index:int)->void:
	if not is_instance_valid(desk) or not desk._current() or desk.concert!=self:
		stop()
		return
	for id:String in performers:
		var player:Node=performers[id]
		if not is_instance_valid(player) or player!=desk.room.instruments.get(id) or player.ensemble!=self \
			or player.music_mode or player.is_queued_for_deletion() or not is_instance_valid(player.frame) \
			or player.frame!=desk.room.items.get(id) or player.frame.has_meta("pony_music"):
			stop()
			return
	for id:String in notes:
		var pitch:int=notes[id][index]
		if pitch!=0 and not performers[id].play(pitch,.87 if index%meter==0 else .62):
			stop()
			return


func stop()->void:
	if is_instance_valid(clock) and clock.is_valid():clock.kill()
	clock=null
	for player:Variant in performers.values():
		if is_instance_valid(player) and player.ensemble==self:player.ensemble=null
	if is_instance_valid(desk) and desk.concert==self:desk.concert=null
	performers.clear()
	notes.clear()
	count=0
