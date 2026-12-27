extends RefCounted
## Speculative reads for an approaching terrain boundary. Never mount, mutate
## or take over a path on a worker. Calls without a prediction use the normal
## synchronous path. One slot holds one independent, uncached Terrain3D region.
const MOUNTAIN:=preload("res://world/cantertown/ground.gd")
const WATER:=preload("res://world/terrain/stream_ground.gd")
const RAIL:=preload("res://world/express/easement.gd")
const OVERLAY:=preload("res://world/terrain/terrain_overlay.gd")
const PATIENT:=preload("res://world/perf/patient_wait.gd")
const LIMIT:=8
const PREDICTION_POLLS:=3
var _work:Dictionary={}
var _last:=Vector2.INF
var hits:=0
var misses:=0
var scheduled:=0
var retired:=0
var prepared:=0
var _prepare_fields:=false


func _init()->void:
	# Only the stock stamps operate on an isolated image. Extensions and
	# replacements still run on the main thread against real terrain data.
	var mods:Script=load("res://world/modding/mod_loader.gd")
	for script:Script in [MOUNTAIN,WATER,WATER.SHORES,RAIL,OVERLAY]:
		if mods.replaced_scripts.has(script.resource_path) or mods.extensions.has(script):return
	# Resolve the published manifest and choice of railway branch before a
	# worker can read either cache. Both are immutable for a running world.
	WATER.revision()
	RAIL.revision()
	_prepare_fields=not "--terrain-prefetch=raw" in OS.get_cmdline_user_args()


class Read:
	var path:String
	var task:=-1
	var result:Resource
	var cell:Vector2i
	var half:bool
	var apply_fields:=false
	var ready:=false

	# The three published stamp readers ask for this one local resource
	# by its world coordinates. They have no access to a scene or a RID.
	func get_region(at:Vector2i)->Object:
		return result if at==cell else null

	func decode()->void:
		result=ResourceLoader.load(path,"Terrain3DRegion",ResourceLoader.CACHE_MODE_IGNORE)
		if not apply_fields or result==null or not result.is_class("Terrain3DRegion"):return
		if result.get_region_size()!=(512 if half else 1024):return
		var incoming:bool=result.is_edited()
		MOUNTAIN.apply(self,[cell],half)
		WATER.apply(self,[cell],half)
		RAIL.apply(self,[cell],half)
		# The new tile will be published as a whole. Keep authored marker
		# flags, but clear the ones introduced by this preparation.
		if not incoming:result.set_edited(false)
		ready=true

	func finish()->Resource:
		if task>=0:
			var status:=PATIENT.job(task)
			task=-1
			if status!=OK:return null
		return result


## A demand miss can use the same detached preparation as a prediction.
## The caller owns its containing group task. Only speculative reads enter
## _work, and only stock stamps are permitted to run on a worker.
func detached_read(path:String,cell:Vector2i,half:bool)->Read:
	var job:=Read.new()
	job.path=path
	job.cell=cell
	job.half=half
	job.apply_fields=_prepare_fields
	return job


## The synchronous loader is the only publisher. Never lend out a
## speculative slot whose resource or worker is still live.
func unused_slots()->int:
	return maxi(0,LIMIT-_work.size())


func stop()->void:
	_last=Vector2.INF
	for job:Read in _work.values():job.finish()
	_work.clear()


func take(path:String,applied:Dictionary)->Resource:
	var job:Read=_work.get(path)
	if job==null:
		misses+=1
		return null
	_work.erase(path)
	var loaded:=job.finish()
	if loaded!=null:
		hits+=1
		if job.ready:
			applied[job.cell]=loaded.get_instance_id()
			prepared+=1
	else:misses+=1
	return loaded


func _refresh(paths:Dictionary,half:bool)->void:
	# Cancel by dropping completed results. A turn or teleport does not
	# wait for unrelated files, and running tasks still count against LIMIT.
	for key:String in _work.keys():
		if key in paths:continue
		var job:Read=_work[key]
		if job.task<0 or WorkerThreadPool.is_task_completed(job.task):
			job.finish()
			_work.erase(key)
			retired+=1
	for path:String in paths:
		if _work.has(path):continue
		if _work.size()>=LIMIT:break
		var job:=detached_read(path,paths[path],half)
		job.task=WorkerThreadPool.add_task(job.decode,false,"Read terrain ahead")
		if job.task>=0:
			_work[path]=job
			scheduled+=1


func predict(at:Vector2,center:Vector2i,region_size:float,reach:float,folder:String,files:Dictionary,data:Object)->void:
	var motion:=at-_last
	_last=at
	var request:Dictionary={}
	if motion.is_finite() and motion.length_squared()>.04 and motion.length_squared()<region_size*region_size*.25:
		var future:=at
		for i:int in PREDICTION_POLLS:
			future+=motion
			# A camera can now exhaust its far-land overlap inside a 1 km
			# region. Keep the first boundary prediction, and also look
			# three polls ahead when the next refit remains in this cell.
			if i+1<PREDICTION_POLLS and Vector2i((future/region_size).floor())==center:continue
			var radius:=reach+minf(motion.length()*.15,28.)
			var size:=Vector2.ONE*region_size
			for loc:Vector2i in files:
				var lower:=Vector2(loc)*region_size
				var nearest:=future.clamp(lower,lower+size)
				if future.distance_squared_to(nearest)>radius*radius or data.has_region(loc):continue
				request[folder.path_join(files[loc])]=loc
				if request.size()>=LIMIT:break
			break
	if not request.is_empty() or not _work.is_empty():_refresh(request,folder.ends_with("data_half"))
