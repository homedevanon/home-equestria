extends "res://world/navigation/walk_grid_service.gd"
## The walk grid of Cloudsdale. The routes, the follower and the cache are the ordinary ones. Only
## the ground is found in another way: the streets are cloud (layer 18, which the ordinary sampler
## does not see), several streets lie over each other, and the land map answers for the valley six
## hundred metres below. So a column is sampled only where the city's own list has a floor, at that
## floor's height. Everywhere else there is nothing to stand on, and no route can leave a street.
## world/cloudsdale/ways.gd creates it with the loaded zone.
const MAP:=preload("res://world/cloudsdale/way_map.gd")
const CLOUD:=1<<18
const FORMAT:="cloud_grid_3"
## A great spiral stair lies over itself more often than a column has places (two). It is left out here:
## what lies above and below it keeps its cells, and a pony takes that way on her wings (ways.gd).
const SPIRAL:="stair_"
const FLAT:=1.6
const NO_WINGS:="Only ponies with wings can stand on the clouds"
const NO_WAY:="There is no way on foot between Cloudsdale and the land below"
var ways:RefCounted
var _shape:=""

func setup(map:RefCounted,body:Node3D)->void:
	ways=map
	name="Navigation"
	zone_id="cloudsdale"
	_content=body
	# The cloud is art that never moves. Its size and a few of its points stand for it in the key.
	var parts:Array=[FORMAT,ways.stamp]
	for hull:Node in body.find_children("*","StaticBody3D",true,false):
		if not (hull as StaticBody3D).collision_layer&CLOUD:continue
		for col:Node in hull.get_children():
			if not col is CollisionShape3D or not (col as CollisionShape3D).shape is ConcavePolygonShape3D:continue
			var faces:PackedVector3Array=(col.shape as ConcavePolygonShape3D).get_faces()
			parts.append([str(col.name),(col as CollisionShape3D).transform,faces.size()])
			for i:int in range(0,faces.size(),4999):parts.append(faces[i])
	_shape=var_to_str(parts).sha256_text()
	preset_geometry={"bounds":ways.box,"hashes":[_shape]}

func _setup_geometry()->void:
	super()
	var columns:=Columns.new()
	# A private, read-only snapshot. The worker never follows a reference to the city or its physics space.
	columns.plates.assign(ways.plates.filter(func(plate:Dictionary)->bool:return not str(plate.floor).begins_with(SPIRAL)).duplicate(true))
	_column_sampler=columns
	# The columns carry no land. The overhaul's copy would add the valley floor to each of them.
	set(&"_native_merge",true)
	_bounded_sampling=false
	# The roads painted on the land below are not roads up here.
	_terrain_paths.data=null

# ---- the ground ----

## A cloud sampler reads collider metadata and live Jolt state. Even the optional
## draw-window experiment must keep those reads in the physics callback.
func _draw_window_setup()->void:
	pass

func _prepare_columns(coord:Vector2i)->bool:
	return _column_sampler.prepare(coord,_queue[1] if _queue.size()>1 else null)

func _preview_wander_ground()->bool:
	return true

func _column_allowance(requested:bool,boosted:bool)->int:
	# Count street columns, not the empty sky between them.
	if boosted:return 384
	return 128 if requested else 24

func release()->bool:
	var ready_to_free:bool=super()
	return ready_to_free and (not _column_sampler is Columns or _column_sampler.drain(false))

func _exit_tree()->void:
	if _column_sampler is Columns:_column_sampler.drain(true)
	super()

## One private raster per task. Only numeric data, no node, space, chunk or shape.
class Coverage extends RefCounted:
	const SIDE:=64
	const ALL:=4096
	const CELL:=.25
	var _coord:Vector2i
	var _here:Array[Dictionary]=[]
	var _over:=PackedInt64Array()
	var _order:=PackedInt32Array()
	var _twins:=PackedInt64Array()

	## Which columns of this chunk have a floor in the list.
	func build(plates:Array[Dictionary])->void:
		_over.resize(ALL)
		_over.fill(0)
		var corner:=Vector2(_coord)*SIDE*CELL
		var area:=Rect2(corner,Vector2.ONE*SIDE*CELL)
		for plate:Dictionary in plates:
			if not area.intersects(plate.rect) or _here.size()>=62:continue
			var bit:=1<<_here.size()
			# A square and its rounded rim share the same vertical ray.
			var twins:=0
			for i:int in _here.size():
				var other:=_here[i]
				if plate.has("low") and other.has("low") and plate.low==other.low and plate.high==other.high and plate.steep==other.steep:
					_twins[i]|=bit
					twins|=1<<i
			_twins.append(twins)
			_here.append(plate)
			var line:PackedVector2Array=plate.poly
			var rect:Rect2=plate.rect
			for row:int in range(maxi(0,floori((rect.position.y-corner.y)/CELL)),mini(SIDE,ceili((rect.end.y-corner.y)/CELL)+1)):
				var z:=corner.y+(row+.5)*CELL
				var cuts:=PackedFloat32Array()
				var b:=line[line.size()-1]
				for a:Vector2 in line:
					if (a.y>z)!=(b.y>z):cuts.append(a.x+(z-a.y)*(b.x-a.x)/(b.y-a.y))
					b=a
				cuts.sort()
				for k:int in range(0,cuts.size()-1,2):
					var first:=maxi(0,ceili((cuts[k]-corner.x)/CELL-.5))
					var last:=mini(SIDE-1,floori((cuts[k+1]-corner.x)/CELL-.5))
					for x:int in range(first,last+1):_over[row*SIDE+x]|=bit
		if _here.is_empty():return
		for column:int in ALL:
			if _over[column]!=0:_order.append(column)

class Columns extends RefCounted:
	const SIDE:=64
	const ALL:=4096
	const CELL:=.25
	const BOTH:=1|(1<<18)
	## Grid steps from the edge of a street that cost a little more, so walkers keep off the brink.
	const BRINK:=4
	const BRINK_COST:=95
	## Nobody stands between two floors that are closer than this.
	const ROOM:=1.
	var plates:Array[Dictionary]=[]
	var _coord:=Vector2i(2147483647,2147483647)
	## Column -> bits of the plates over it. A chunk touches a dozen at most.
	var _over:=PackedInt64Array()
	var _here:Array[Dictionary]=[]
	var _order:=PackedInt32Array()
	var _down:=PhysicsRayQueryParameters3D.new()
	var _up:=PhysicsRayQueryParameters3D.new()

	var _twins:=PackedInt64Array()
	var _pending:Coverage
	var _task:=-1
	var _none:Array[RID]=[]

	func _init()->void:
		_down.collision_mask=BOTH
		_down.hit_back_faces=true
		_up.collision_mask=BOTH
		_up.hit_back_faces=true
		_up.hit_from_inside=true

	## Keep one plan ahead of the current chunk. Queue changes can discard a
	## prediction. A mask depends only on the fixed outlines, never on a live door.
	func _post(coord:Vector2i)->void:
		_pending=Coverage.new()
		_pending._coord=coord
		_task=WorkerThreadPool.add_task(_pending.build.bind(plates),false,"Cloud street coverage")
		if _task<0:_pending.build(plates)

	func drain(block:bool)->bool:
		if _task<0:return true
		if not block and not WorkerThreadPool.is_task_completed(_task):return false
		WorkerThreadPool.wait_for_task_completion(_task)
		_task=-1
		return true

	func _install(plan:Coverage)->void:
		_coord=plan._coord
		_here=plan._here
		_over=plan._over
		_order=plan._order
		_twins=plan._twins

	func prepare(coord:Vector2i,following:Variant)->bool:
		if coord!=_coord:
			if not drain(false):return false
			if _pending==null or _pending._coord!=coord:
				_post(coord)
				return false
			_install(_pending)
			_pending=null
		if following!=null and _pending==null:_post(following)
		return true

	## Offline tools also call sample() directly without the live queue.
	func _plan(coord:Vector2i)->void:
		var plan:=Coverage.new()
		plan._coord=coord
		plan.build(plates)
		_install(plan)

	func _brink(column:int)->bool:
		var x:=column%SIDE
		var z:=column/SIDE
		return x>=BRINK and _over[column-BRINK]==0 or x<SIDE-BRINK and _over[column+BRINK]==0 \
			or z>=BRINK and _over[column-BRINK*SIDE]==0 or z<SIDE-BRINK and _over[column+BRINK*SIDE]==0

	## The same call as the native sampler: columns done from `first`, until the deadline.
	func sample(space:PhysicsDirectSpaceState3D,_ray:PhysicsRayQueryParameters3D,volume:PhysicsShapeQueryParameters3D,chunk:WalkChunk,
			first:int,most:int,deadline:int,_bounds:AABB,blockers:Array,_terrain:Object)->int:
		if chunk.coord!=_coord:_plan(chunk.coord)
		if _order.is_empty():return ALL-first
		# A packed array of another object is copied by each write. These go back once, at the end.
		var floors:=chunk.floor_y
		var slopes:=chunk.slope_deg
		var rooms:=chunk.headroom
		var flags:=chunk.flags
		var costs:=chunk.paint_cost
		volume.collision_mask=BOTH
		var i:=_order.bsearch(first)
		# The cursor includes empty sky. Charge only occupied columns against
		# the query cap, returning the next occupied index for exact resumption.
		var begin:=i
		var limit:=mini(_order.size(),i+most)
		var done:=ALL
		var hits:Array[Vector2]=[]
		while i<_order.size():
			var column:=_order[i]
			if i>=limit or (i>begin and Time.get_ticks_usec()>=deadline):
				done=column
				break
			i+=1
			var x:=(chunk.coord.x*SIDE+column%SIDE+.5)*CELL
			var z:=(chunk.coord.y*SIDE+column/SIDE+.5)*CELL
			hits.clear()
			var bits:=_over[column]
			while bits!=0:
				var index:=_lowest(bits)
				_storey(space,x,z,_here[index],hits)
				bits&=bits-1
				# A four-hit return can leave more surfaces on the ray. In
				# that case preserve the original repeated query and its order.
				if hits.size()<4:bits&=~_twins[index]
			if hits.is_empty():continue
			if hits.size()>1:hits.sort_custom(func(a:Vector2,b:Vector2)->bool:return a.x>b.x)
			# A column has two places. The cloud right below the floor of a house took the second one, and the street
			# far below that house had none left.
			var k:=1
			while k<hits.size():
				if hits[k-1].x-hits[k].x<ROOM:hits.remove_at(k)
				else:k+=1
			for span:int in mini(hits.size(),2):
				var y:=hits[span].x
				var slot:=column*2+span
				floors[slot]=y
				slopes[slot]=ceili(hits[span].y-.001)
				flags[slot]=1
				_up.from=Vector3(x,y+.03,z)
				_up.to=Vector3(x,y+14.,z)
				var roof:=space.intersect_ray(_up)
				var room:float=INF if roof.is_empty() else roof.position.y-y
				volume.transform.origin=Vector3(x,y+.237,z)
				if room>.3 and not space.intersect_shape(volume,1).is_empty():room=.0
				for box:AABB in blockers:
					if box.grow(.18).has_point(Vector3(x,y+.3,z)):room=.0
				rooms[slot]=room
			if _brink(column):costs[column]=BRINK_COST
		volume.collision_mask=1
		chunk.floor_y=floors
		chunk.slope_deg=slopes
		chunk.headroom=rooms
		chunk.flags=flags
		chunk.paint_cost=costs
		return done-first

	static func _lowest(bits:int)->int:
		var n:=0
		while bits&1==0:
			bits>>=1
			n+=1
		return n

	## Everything to stand on within one floor's own height: (height, slope in degrees).
	func _storey(space:PhysicsDirectSpaceState3D,x:float,z:float,plate:Dictionary,hits:Array[Vector2])->void:
		_down.from=Vector3(x,plate.high+(FLAT if plate.steep else 1.),z)
		_down.to=Vector3(x,plate.low-(.5 if plate.steep else .9),z)
		_down.exclude=_none
		for attempt:int in 5:
			var hit:=space.intersect_ray(_down)
			if hit.is_empty():return
			_down.from.y=hit.position.y-.025
			if hit.collider.get_meta("navigation_ceiling",false):
				var open:Array[RID]=_down.exclude
				open.append(hit.rid)
				_down.exclude=open
				continue
			if hit.normal.y<=.01:continue
			# Two lists of one storey, or two sheets of cloud on each other, are one floor.
			var known:=false
			for old:Vector2 in hits:known=known or absf(old.x-hit.position.y)<.1
			if known:continue
			hits.append(Vector2(hit.position.y,rad_to_deg(acos(clampf(hit.normal.y,-1.,1.)))))
			if hits.size()>=4:return

## Nothing up here is painted on the land, and the cost of the brink must stay.
func _apply_paint_run(_chunk:WalkChunk,first:int,_deadline:int)->int:
	return WalkGrid.CHUNK_CELLS*WalkGrid.CHUNK_CELLS-first

func _apply_paint(_chunk:WalkChunk,_column_:int)->void:
	pass

func _merge_terrain(_chunk:WalkChunk,_column_:int,_water_y:=NAN)->void:
	pass

func _terrain_controls_changed(_locations:Array)->void:
	pass

## Land that streams in reports a column from the sea to the sky, and models on the land report
## their own box. Neither changes a street. A door or a stall up here does.
func notify_geometry_changed(changed:AABB)->void:
	if changed.size.y<4000. and changed.intersects(ways.box):super(changed)

func _chunk_key(c:Vector2i)->String:
	var key:String=_keys.chunk_key(c,bounds,null)
	return (_shape+"|"+key).sha256_text() if not key.is_empty() else ""

# ---- who may ask, and for what ----

## A pony below the city, or above the balloon lane, belongs to another grid.
func serves(at:Vector3)->bool:
	return ways!=null and ways.holds(at)

func include_supported_ground(at:Vector3)->bool:
	return serves(at)

## On the land a follower may step on ground that is not sampled yet. Up here it can be open air.
func segment_unknown_or_clear(from:Vector3,to:Vector3,profile:Resource,respect_trails:=false)->bool:
	ensure_near(to,1.)
	return steering_segment_clear(from,to,profile,respect_trails)

func _refusal(callback:Callable,from:Vector3,to:Vector3)->String:
	var asker:=callback.get_object()
	var pony:Variant=asker.get("pony") if is_instance_valid(asker) else null
	if is_instance_valid(pony) and not winged(pony):return NO_WINGS
	return "" if serves(from) and serves(to) else NO_WAY

func request_path(from:Vector3,to:Vector3,profile:Resource,callback:Callable,any_floor:=false,relaxed:=false,extra:Dictionary={})->int:
	var no:=_refusal(callback,from,to)
	if no=="":return super(from,to,profile,callback,any_floor,relaxed,extra)
	_next_request+=1
	callback.call_deferred({"path":PackedVector3Array(),"reason":no},_next_request,revision)
	return _next_request

func request_wander(from:Vector3,radius:float,profile:Resource,callback:Callable,spot:="",home:Vector3=Vector3.INF,leash:=INF,context:Dictionary={})->int:
	var no:=_refusal(callback,from,from)
	if no=="":return super(from,radius,profile,callback,spot,home,leash,context)
	_next_request+=1
	callback.call_deferred({"path":PackedVector3Array(),"reason":no},_next_request,revision)
	return _next_request

static func winged(pony:Variant)->bool:
	if not is_instance_valid(pony):return false
	var who:Variant=pony.get("identity")
	return who!=null and who.has_method("has_wings") and who.has_wings()
