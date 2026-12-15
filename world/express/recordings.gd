extends RefCounted
## One-shot effects go through the same bounded mixer as other interactions.
## The three Vorbis field recordings stay compressed. Request them once,
## in the background, only when a route comes within earshot.
const SOUNDS:=preload("res://world/audio/interaction_sounds.gd")
const STORE:="res://world/express/recordings/"
const PREFIX:="rail_"
# Overall trim in dB, voice limit, mixer priority, retrigger time, pitch variation.
const CLIPS:={
	"pull":[-10.,4,1,.0,.041], "beat":[-14.,6,1,.0,.055],
	"plate":[-11.5,6,1,.0,.037], "curve":[-38.,1,0,16.,.038],
	"bell":[-12.,3,2,.24,.031], "crossing":[-16.,2,2,.5,.02],
	"exhale":[-16.,2,1,2.,.045], "brake":[-16.,2,2,.235,.046],
	"opening":[-17.,2,1,.626,.017], "closing":[-16.,2,1,.821,.019],
	"shoe":[-29.,1,1,2.,.031], "lever":[-11.,2,2,.105,.115],
	"punch":[-14.,2,2,.153,.054], "whistle":[-8.,2,2,1.81,.017],
	"double":[-13.,1,2,6.,.009], "toot":[-13.,2,2,1.21,.024],
	"echo":[-15.,1,1,2.9,.012]}
const BEDS:={"idle":-18.,"running":-16.,"saloon":-19.}
var bank:=false
var request:=false
var loaded:Dictionary={}
var pending:Dictionary={}

func warm(parent:Node)->void:
	var cuts:Resource=load(STORE+"effects.res")
	var takes:Dictionary=cuts.get_meta("cuts")
	var items:Dictionary={}
	for cue:String in CLIPS:
		var values:Array=CLIPS[cue]
		items[PREFIX+cue]={"streams":takes[cue],"volume_db":values[0],"distance":110.,
			"priority":values[2],"concurrency":values[1],"cooldown":values[3],
			"pitch_min":1.-values[4],"pitch_max":1.+values[4]}
	# The first axle clicks, the second one lands deeper under the carriage.
	# Both sets are real wheel recordings, chosen independently per truck.
	items[PREFIX+"plate"].materials={"lead":takes.plate.slice(0,8),"trail":takes.plate.slice(8,16)}
	# Keep separate per-engine admission at the passing place. The recordings
	# are shared and the mixer's scene-wide voice limit is unchanged.
	items[PREFIX+"answer"]=items[PREFIX+"beat"].duplicate()
	SOUNDS.register_catalogue(parent,items)
	bank=true

func approach()->void:
	if request:return
	request=true
	for id:String in BEDS:
		var label:=STORE+id+".res"
		if ResourceLoader.load_threaded_request(label,"AudioStreamOggVorbis")==OK:
			pending[id]=label

func collect(parent:Node,drain:=false)->void:
	for id:String in pending.keys():
		var key:String=pending[id]
		var status:=ResourceLoader.load_threaded_get_status(key)
		if status==ResourceLoader.THREAD_LOAD_IN_PROGRESS and not drain:continue
		pending.erase(id)
		if status==ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:continue
		var file:AudioStreamOggVorbis=ResourceLoader.load_threaded_get(key)
		if not file or drain:continue
		var spec:Dictionary={"streams":[file],"loop":true,"bus":"Ambience","distance":122.,
			"volume_db":BEDS[id],"concurrency":2,"priority":1,"pitch_min":1.,"pitch_max":1.,
			"spatial":id!="saloon"}
		SOUNDS.register_catalogue(parent,{(PREFIX+id):spec})
		loaded[id]=file.get_length()

