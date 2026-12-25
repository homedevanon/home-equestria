extends Node
## The menu's sounds: which file belongs to what, and when one may be heard. The page only names the
## file. Whoever opened the page plays it, as it is. The files are never part of the game, and without
## their folder the page is quiet. See sounds/README.txt.
## Nothing sounds while the hand is still busy (a stroke, a drag through the colours, typing).
signal played(file:String)
const LIST:={
	"colour":"snd_splat","mixed":"snd_splat","size":"snd_squeaky","eraser":"snd_squeaky","undo":"snd_reverse_splat","redo":"snd_splat","new":"snd_paper_surf",
	"send":"snd_lancerwhistle","stop":"snd_bump","arrive":"snd_lancerlaugh","fail":"snd_awkward","empty":"snd_cantselect",
	"create":"snd_lancerhonk","a":"snd_bwaap","figment":"snd_laz_c","press":"snd_mouse","drop":"snd_bluh","tick":"snd_scorecollect",
	"hit":"snd_board_splat","miss":"snd_slidewhistle","fly":"snd_jump"}
## Shortest time between two sounds, in milliseconds.
const GAP:=90
var hush:=false
var _there:={}
var _next:=""
var _last:=-1000

func _init(folder:="")->void:
	if folder.is_empty():return
	for file:String in LIST.values():_there[file]=FileAccess.file_exists(folder.path_join(file+".wav")) or FileAccess.file_exists(folder.path_join(file+".ogg"))

## One press is one sound. When it sets off several things, the last one is what happened.
func play(what:String)->void:
	if hush or not _there.get(LIST.get(what,""),false):return
	if _next.is_empty():_say.call_deferred()
	_next=LIST[what]

func _say()->void:
	var file:=_next
	_next=""
	if Time.get_ticks_msec()-_last<GAP:return
	_last=Time.get_ticks_msec()
	played.emit(file)
