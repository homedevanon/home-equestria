extends RefCounted
## A score can carry a few short phrases for one particular instrument.
## Progress belongs to the desk. The example uses the same keys as a
## live musician. Only physical player input contributes to the answer.
const LABELS:=["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B","C5"]
const KEYS:=["A","W","S","E","D","F","T","G","Y","H","U","J","K"]
const REST:=.39
var host:Node3D
var desk:Node3D
var player:Node3D
var key:=""
var part:=0
var total:=0
var phrase:=PackedInt32Array()
var cursor:=0
var listening:=false
var example:Tween
var release:Tween
var old_progress:=0


func offer(room:Node3D,id:String)->void:
	var spec:Variant=room.rows[id].get("lesson")
	if not spec is Dictionary or not spec.get("instrument") is String or not spec.get("parts") is Array:return
	var group:String=spec.instrument
	var playlist:Array=spec.parts
	if playlist.is_empty() or playlist.size()>12 or not room.instruments.has(group):return
	var board:Node3D=room.instruments[group]
	var spot:Node3D=room.items[group]
	if is_instance_valid(board.practice):
		var replay:bool=board.practice.listening
		board.practice.finish()
		if not replay:
			room.notice(id,"Practice stopped.")
			return
	if board.music_mode or is_instance_valid(board.ensemble) or spot.has_meta("pony_music") or room.has_meta("company_music"):
		room.notice(id,"Someone is playing. Try again after the song.")
		return
	var saved:Variant=room.state.get("echo/"+id,0)
	old_progress=clampi(int(saved),0,playlist.size()) if saved is int or saved is float else 0
	total=playlist.size()
	part=old_progress%total
	var notes:Variant=playlist[part]
	if not notes is Array or notes.is_empty() or notes.size()>16:return
	for x:Variant in notes:
		if not (x is int or x is float) or x!=int(x) or x<60 or x>72 or not board.keys.has(int(x)):return
		phrase.append(int(x))
	host=room
	key=id
	desk=host.items[key]
	player=board
	player.practice=self
	example=desk.create_tween()
	example.tween_interval(.22)
	for note:int in phrase:
		example.tween_callback(_show.bind(note))
		example.tween_interval(REST)
	example.tween_callback(_turn)
	host.notice(key,"Listen for "+str(phrase.size())+" notes. Then play them back.")


func _active()->bool:
	return is_instance_valid(host) and host.is_inside_tree() and is_instance_valid(player) and player.is_inside_tree() and player.practice==self


func _show(note:int)->void:
	if not _active() or player.frame.has_meta("pony_music") or not player.play(note,.88):
		finish()


func _turn()->void:
	example=null
	if not _active():return
	listening=true
	# A reader who leaves the score behind must not reserve the piano.
	release=desk.create_tween()
	release.tween_interval(50.)
	release.tween_callback(finish)
	host.notice(key,guide(false))
	player._guide()


func guide(desktop:bool)->String:
	if not listening:return "Listen…"
	var names:=PackedStringArray()
	for n:int in phrase:names.append(LABELS[n-60]+" ("+KEYS[n-60]+")" if desktop else LABELS[n-60])
	return "Play back  "+str(part+1)+"/"+str(total)+"    "+"   ".join(names)+"    "+str(cursor)+"/"+str(phrase.size())


func answer(note:int)->void:
	if not listening or not _active():return
	if note!=phrase[cursor]:
		cursor=1 if note==phrase[0] else 0
		host.notice(key,"Try again.  "+guide(false))
	elif cursor+1==phrase.size():
		host.state["echo/"+key]=maxi(old_progress,part+1)
		host.notice(key,"All the phrases are yours!" if part+1==total else "That’s it! Try the next phrase at the desk.")
		finish()
		return
	else:
		cursor+=1
		host.notice(key,guide(false))
	player._guide()


func finish()->void:
	listening=false
	if example and example.is_valid():example.kill()
	example=null
	if release and release.is_valid():release.kill()
	release=null
	if is_instance_valid(player) and player.practice==self:
		player.practice=null
		player._guide()
