extends RefCounted
## The streets of Cloudsdale as a graph: their middle lines, the crossings, and the way from a
## street to every door. It is read from the art's own list (city.gd data and places()), so it
## answers with or without the loaded zone. The walk grid (world/navigation/cloud_grid.gd) samples
## its ground only on `pads`; long walks and the map follow `route()`.
const CLOUD:=1<<18
## A strip is a street listed as one side and then the other side backwards.
const STRIP:=12.5
const STEP:=3.
## Two floors that do not meet are joined over the cloud between them.
const APRON:=7.
const HOME_APRON:=3.6
const REST_APRON:=2.6
## The plain cloud round a public building belongs to it. A bench or a post near its steps would
## close the way in otherwise.
const ROUND:=2.6
## A floor that climbs more than this has no single height. Other streets pass over and under it,
## so it is cut into short plates once its real heights are known.
const CLIMB:=3.2
## A storey above is much farther than it looks.
const RISE:=8.
## Half the width of the body a way is cleared for: a pony with room to spare, a grown pony, a small
## one, Anon alone. A straight way must have room for a grown pony, a bend takes the widest it finds.
const WIDE:=[.85,.58,.45,.36]
## A place somebody stands at may lie close to a counter or a bench: there a narrow body will do, wider
## with every step away from it.
const CLOSE:=.9
const SLIM:=.28
const TALL:=1.5
## Metres between two looks along a way, the highest step in a street, the highest one at a door, which
## Anon climbs too, and the side of a square when a way round is searched.
const LOOK:=.3
const KERB:=.13
const SILL:=.21
const CELL:=.4
const SEARCH:=1400
## How much longer a metre counts where only the second, third or fourth of these bodies has room.
const TIGHT:=[1.,1.5,3.,6.]
## The next point to walk to is never nearer than this.
const STRIDE:=1.5
var root:=Vector3.ZERO
## The air the city stands in. Nothing else of the world is up here.
var box:=AABB()
## {poly: PackedVector2Array, rect: Rect2, low, high, steep, floor}: everything that may be walked.
var pads:Array[Dictionary]=[]
## The ones that are the ground of a building, in the same order: room_of() asks no other.
var _buildings:Array[Dictionary]=[]
## The same ground with a slope cut into short level pieces. The walk grid samples these.
var plates:Array[Dictionary]=[]
## floor id -> the node ids on it, along the street or [middle, front].
var nodes:Dictionary={}
## floor id -> Vector3 in front of its way in.
var fronts:Dictionary={}
var stamp:=""
var _graph:=AStar3D.new()
var _strips:Dictionary={}
var _pad_at:Dictionary={}
var _drawn:Array[Dictionary]=[]
## Slope id -> the place in its outline of each of its nodes.
var _cuts:Dictionary={}
## Node in the middle of a public building -> true. A tower, a pillar or a counter may stand there.
var _middles:Dictionary={}
## The last step from each building to its street: [its last node, street, node of the street].
var _joins:Array[Array]=[]
## The loaded city, set by ways.gd. Without it nothing is known of walls and posts, and a way is the
## plain middle of the streets.
var body:Node3D
## Two nodes -> the points between them that lead round whatever stands there.
var _bends:Dictionary={}
## The same between a street and somebody's place.
var _spots:Dictionary={}
## Streets that nobody has cleared yet.
var _todo:Array=[]
var _survey:StreetSearch

## Only the prefetch may span frames. Keep the frontier between slices,
## never a physics space or a strong reference to an actor.
class StreetSearch:
	var open:Array=[]
	var height:={}
	var tilt:={}
	var wide:={Vector2i.ZERO:0}
	var cost:={Vector2i.ZERO:0.}
	var before:={}
	var done:={}
	var pending:=false
## Legs without room for a grown pony: [from, to, half the width that does get through, 0 for none].
var narrow:Array[Array]=[]
## Node in the middle of a house or a stall, and node on a doorstep -> true.
var _rooms:Dictionary={}
var _doorsteps:Dictionary={}
## House -> its room: {frame into the house, rect, y}.
var _inner:Dictionary={}
var _solid:=CapsuleShape3D.new()
var _probe:=PhysicsShapeQueryParameters3D.new()
var _down:=PhysicsRayQueryParameters3D.new()
var _tilt:=0.
var _kerb:=SILL
var _last_pad:Dictionary={}
# The A* fringe asks whether thousands of points could be on the road.
# Bucket the original outlines, including the aprons added by measure().
# Keep their order. A cell straddling two floors can contain both.
const PAD_WIDTH:=12.
var _district:Dictionary={}

static func _cell_of(p:Vector2)->Vector2i:
	return Vector2i(floori(p.x/PAD_WIDTH),floori(p.y/PAD_WIDTH))
var _looked:=-1

func _init(city:Node3D)->void:
	_probe.shape=_solid
	_probe.collision_mask=1|CLOUD
	_down.collision_mask=1|CLOUD
	_probe.margin=0.
	var data:Dictionary=city.data
	root=data.root
	var art:Dictionary=city.places()
	for level:Dictionary in data.floors.values():_floor(level,art)
	for a:String in data.links:
		for b:String in data.links[a]:
			if a<b:_link(data,art,a,b)
	for pad:Dictionary in pads:
		var tall:=AABB(Vector3(pad.rect.position.x,pad.low,pad.rect.position.y),Vector3(pad.rect.size.x,pad.high-pad.low,pad.rect.size.y))
		box=tall if box.size==Vector3.ZERO else box.merge(tall)
	box=AABB(box.position-Vector3(24,12,24),box.size+Vector3(48,40,48))
	for pad:Dictionary in pads:
		if not _strips.has(pad.floor) and not "|" in pad.floor:_buildings.append(pad)
	stamp=var_to_str([data.floors,data.links,5]).sha256_text()

# ---- reading the list ----

static func _middle(line:PackedVector2Array)->PackedVector2Array:
	var result:=PackedVector2Array()
	var n:=line.size()
	if n<8 or n%2==1:return result
	for i:int in n/2:
		var a:=line[i]
		var b:=line[n-1-i]
		if a.distance_to(b)>STRIP or a.distance_to(b)<3.:return PackedVector2Array()
		result.append((a+b)*.5)
	return result

func _pad(poly:PackedVector2Array,low:float,high:float,steep:bool,id:String)->void:
	var line:=PackedVector2Array()
	for p:Vector2 in poly:line.append(p+Vector2(root.x,root.z))
	var rect:=Rect2(line[0],Vector2.ZERO)
	for p:Vector2 in line:rect=rect.expand(p)
	_pad_at[id]={"poly":line,"rect":rect,"low":low+root.y,"high":high+root.y,"steep":steep,"floor":id}
	pads.append(_pad_at[id])
	var start:=_cell_of(rect.position)
	var end:=_cell_of(rect.end)
	for z:int in range(start.y,end.y+1):
		for x:int in range(start.x,end.x+1):
			var key:=Vector2i(x,z)
			if not _district.has(key):_district[key]=[]
			_district[key].append(_pad_at[id])

func _round(level:Dictionary,id:String)->void:
	for wide:PackedVector2Array in Geometry2D.offset_polygon(level.outline,ROUND):
		if Geometry2D.is_polygon_clockwise(wide)!=Geometry2D.is_polygon_clockwise(level.outline):continue
		_pad(wide,level.low,level.high,false,id+"|round")
		pads[-1]["hidden"]=true

func _node(id:String,at:Vector3)->int:
	var key:=_graph.get_point_count()
	_graph.add_point(key,at)
	if not nodes.has(id):nodes[id]=[]
	nodes[id].append(key)
	return key

## The gate a public building lists for itself. The stadium is one tall floor without a useful middle.
func _gate(art:Dictionary,id:String)->Vector3:
	for row:Dictionary in art.get("public",{}).get(id,{}).get("entry",[]):
		return root+Vector3(row.pos[0],row.pos[1],row.pos[2])
	# The bar stands with its closed side to the street. Its guests come round to the stools.
	for row:Dictionary in art.get("shops",{}).get(id,{}).get("stand",[]):
		if str(row.id).ends_with("/arrive"):return root+Vector3(row.pos[0],row.pos[1],row.pos[2])
	return Vector3.INF

func _floor(level:Dictionary,art:Dictionary)->void:
	var id:=str(level.id)
	var line:=_middle(level.outline)
	var steep:bool=not line.is_empty() and level.high-level.low>CLIMB
	_pad(level.outline,level.low,level.high,steep,id)
	if line.is_empty() and not art.get("homes",{}).has(id) and level.high-level.low<CLIMB:_round(level,id)
	if line.is_empty():
		var gate:=_gate(art,id)
		if gate.is_finite():
			_node(id,gate)
			return
		for row:Dictionary in art.get("homes",{}).get(id,{}).get("room",[]).slice(0,1):
			var size:Array=row.get("inside",[])
			if size.size()!=4:continue
			var house:Dictionary=art.homes[id].at
			var frame:=Transform3D(Basis(Vector3.UP,deg_to_rad(float(house.yaw))),root+Vector3(house.pos[0],house.pos[1],house.pos[2]))
			_inner[id]={"frame":frame.affine_inverse(),"rect":Rect2(size[0],-size[3],size[2]-size[0],size[3]-size[1]),"y":root.y+float(row.pos[1])}
			_node(id,root+Vector3(row.pos[0],row.pos[1],row.pos[2]))
			return
		var sum:=Vector2.ZERO
		for p:Vector2 in level.outline:sum+=p
		sum/=level.outline.size()
		# A flat floor lists a little room under and over its surface.
		var y:float=level.high if level.high-level.low<.5 else level.low+.3
		_node(id,root+Vector3(sum.x,y,sum.y))
		return
	_strips[id]=true
	if steep:_cuts[id]=PackedInt32Array()
	var last:=-1
	var gone:=.0
	for i:int in line.size():
		if i>0:gone+=line[i].distance_to(line[i-1])
		if last>=0 and i<line.size()-1 and gone<STEP:continue
		var key:=_node(id,root+Vector3(line[i].x,(level.low+level.high)*.5,line[i].y))
		if steep:_cuts[id].append(i)
		if last>=0:_graph.connect_points(last,key)
		last=key
		gone=.0

func _outline(id:String,data:Dictionary)->PackedVector2Array:
	return data.floors[id].outline

func _link(data:Dictionary,art:Dictionary,a:String,b:String)->void:
	if _strips.has(a) and _strips.has(b):
		# The heights of a slope are only known at its ends, where the next street is level.
		var pair:=_nearest_pair(nodes[a],nodes[b])
		_graph.connect_points(pair.x,pair.y)
		return
	if not _strips.has(a) and not _strips.has(b):
		var gate:=Vector3.INF
		for row:Dictionary in data.doors.values():
			if row.floor in [a,b] and row.to in [a,b]:gate=root+row.pos
		var one:int=nodes[a][0]
		var two:int=nodes[b][0]
		if not gate.is_finite():
			_graph.connect_points(one,two)
			return
		var middle:=_node(a+"|"+b,gate)
		_graph.connect_points(one,middle)
		_graph.connect_points(middle,two)
		return
	var street:=a if _strips.has(a) else b
	var house:=b if _strips.has(a) else a
	var step:=_front(data,art,house,street)
	var goal:=_nearest(nodes[street],step)
	var turn:=_graph.get_point_position(goal)
	var width:=HOME_APRON if art.get("homes",{}).has(house) else REST_APRON if house.begins_with("rest_") else APRON
	fronts[house]=step
	var door:=_node(house,step)
	_rooms[nodes[house][0]]=true
	_doorsteps[door]=true
	_graph.connect_points(nodes[house][0],door)
	if not art.get("homes",{}).has(house):_middles[nodes[house][0]]=true
	var y:=step.y-root.y
	var line:=PackedVector2Array([Vector2(step.x-root.x,step.z-root.z)])
	var to:=Vector2(turn.x-root.x,turn.z-root.z)
	line.append_array(_past(art,house,line[0],to,y))
	line.append(to)
	var last:=door
	for i:int in line.size()-1:
		var next:=goal if i==line.size()-2 else _node(house,root+Vector3(line[i+1].x,y,line[i+1].y))
		_graph.connect_points(last,next)
		if next==goal:_joins.append([last,street,goal])
		last=next
		if line[i].distance_to(line[i+1])<.5:continue
		var ahead:=(line[i+1]-line[i]).normalized()
		var side:=ahead.orthogonal()*width*.5
		var back:=line[i]-ahead*1.2
		_pad(PackedVector2Array([back+side,line[i+1]+side,line[i+1]-side,back-side]),y-.7,y+.7,false,house+"|"+street+("" if i==0 else "|%d"%i))

## The walls of a home on the map, `out` metres wider on every side.
static func _walls(home:Dictionary,out:float)->PackedVector2Array:
	var line:=PackedVector2Array()
	for row:Dictionary in home.get("room",[]).slice(0,1):
		var size:Array=row.get("inside",[])
		if size.size()!=4:break
		var half:=Vector2(size[2]-size[0],size[3]-size[1])*.5+Vector2.ONE*out
		for side:Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
			line.append(Vector2(row.pos[0],row.pos[2])+(side*half).rotated(-deg_to_rad(float(row.yaw))))
	return line

static func _meets(a:Vector2,b:Vector2,poly:PackedVector2Array)->bool:
	return not Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a,b]),poly).is_empty()

## House 20 lies behind another one. The corners to pass when a home stands between a door and its
## street, or nothing.
func _past(art:Dictionary,house:String,from:Vector2,to:Vector2,level:float)->PackedVector2Array:
	var homes:Dictionary=art.get("homes",{})
	for id:String in homes:
		if id==house or absf(float(homes[id].at.pos[1])-level)>3.:continue
		var solid:=_walls(homes[id],.7)
		if solid.is_empty() or not _meets(from,to,solid):continue
		var posts:=_walls(homes[id],1.)
		var best:=PackedVector2Array()
		var short:=INF
		for i:int in 4:
			var a:=posts[i]
			var b:=posts[(i+1)%4]
			for bends:PackedVector2Array in [PackedVector2Array([a]),PackedVector2Array([a,b]),PackedVector2Array([b,a])]:
				var line:=PackedVector2Array([from])
				line.append_array(bends)
				line.append(to)
				var far:=0.
				for k:int in line.size()-1:far+=INF if _meets(line[k],line[k+1],solid) else line[k].distance_to(line[k+1])
				if far<short:
					short=far
					best=bends
		return best
	return PackedVector2Array()

## Where a building is entered from its street: the listed threshold, or the middle of the side
## that faces the street, one step outside.
func _front(data:Dictionary,art:Dictionary,house:String,street:String)->Vector3:
	var gate:=_gate(art,house)
	if gate.is_finite():return gate
	var flat:=float(data.floors[house].low)+.3
	var home:Dictionary=art.get("homes",{}).get(house,{})
	for row:Dictionary in home.get("stand",[]):
		if str(row.id).ends_with("threshold"):return root+Vector3(row.pos[0],row.pos[1],row.pos[2])
	var line:=_outline(house,data)
	var best:=INF
	var found:=Vector2.ZERO
	var way:Array=nodes[street]
	for i:int in line.size():
		var p:=(line[i]+line[(i+1)%line.size()])*.5
		var near:=_nearest(way,root+Vector3(p.x,flat,p.y))
		var at:=_graph.get_point_position(near)-root
		var gap:=p.distance_to(Vector2(at.x,at.z))
		if gap<best:
			best=gap
			found=p+(Vector2(at.x,at.z)-p).normalized()*minf(1.,gap*.5)
	return root+Vector3(found.x,flat,found.y)

func _nearest(keys:Array,at:Vector3)->int:
	var best:=-1
	var gap:=INF
	for key:int in keys:
		var p:=_graph.get_point_position(key)
		var d:=Vector2(p.x-at.x,p.z-at.z).length_squared()
		if d<gap:
			gap=d
			best=key
	return best

func _nearest_pair(one:Array,two:Array)->Vector2i:
	var best:=Vector2i(one[0],two[0])
	var gap:=INF
	for a:int in one:
		var b:=_nearest(two,_graph.get_point_position(a))
		var p:=_graph.get_point_position(a)
		var q:=_graph.get_point_position(b)
		var d:=Vector2(p.x-q.x,p.z-q.z).length_squared()
		if d<gap:
			gap=d
			best=Vector2i(a,b)
	return best

# ---- the real heights ----

## The list knows a slope's ends only. Once the zone is loaded each point takes the height of the
## real surface. Returns the points without one, for the log and the lab.
func measure(space:PhysicsDirectSpaceState3D)->Array[String]:
	var missed:Array[String]=[]
	_bends.clear()
	_spots.clear()
	_todo.clear()
	_survey=null
	narrow.clear()
	for id:String in nodes:
		if "|" in id:continue
		var pad:Dictionary=_pad_at[id]
		for key:int in nodes[id]:
			var at:=_graph.get_point_position(key)
			var y:=surface(space,Vector2(at.x,at.z),pad.high+1.,pad.low-1.,CLOUD) if pad.steep else surface(space,Vector2(at.x,at.z),at.y+1.,at.y-1.6,1|CLOUD)
			if is_finite(y):_graph.set_point_position(key,Vector3(at.x,y,at.z))
			else:missed.append(id)
	for id:String in fronts:fronts[id]=_graph.get_point_position(nodes[id][1])
	_go_round(space)
	_cut_slopes()
	return missed

## The list has no benches, urns or posts. When one stands between a building and its street, the
## way starts from another point of the same street.
func _go_round(space:PhysicsDirectSpaceState3D)->void:
	for join:Array in _joins:
		var at:=_graph.get_point_position(join[0])
		if _open(space,at,_graph.get_point_position(join[2])):continue
		var best:=-1
		var gap:=20.
		for key:int in nodes[join[1]]:
			var p:=_graph.get_point_position(key)
			var d:=_apart(at,p)
			if d<gap and _open(space,at,p):
				gap=d
				best=key
		if best<0 or best==join[2]:continue
		_graph.disconnect_points(join[0],join[2])
		_graph.connect_points(join[0],best)
		join[2]=best
		# The new way needs its floor as well.
		var to:=_graph.get_point_position(best)
		var from:=Vector2(at.x-root.x,at.z-root.z)
		var ahead:=(Vector2(to.x-root.x,to.z-root.z)-from).normalized()
		var side:=ahead.orthogonal()*APRON*.5
		var far:=Vector2(to.x-root.x,to.z-root.z)
		_pad(PackedVector2Array([from+side,far+side,far-side,from-side]),minf(at.y,to.y)-root.y-.7,maxf(at.y,to.y)-root.y+.7,false,"way|%d"%join[0])
		pads[-1]["hidden"]=true

## Room for a body on the straight line between two points, at the height of a seat and of a chest.
static func _open(space:PhysicsDirectSpaceState3D,a:Vector3,b:Vector3)->bool:
	var way:=(b-a).slide(Vector3.UP)
	if way.length()<.6:return true
	var side:=way.normalized().cross(Vector3.UP)*.42
	for up:float in [.45,1.1]:
		for aside:Vector3 in [Vector3.ZERO,side,-side]:
			var ray:=PhysicsRayQueryParameters3D.create(a+aside+Vector3.UP*up,b+aside+Vector3.UP*up,1)
			if not space.intersect_ray(ray).is_empty():return false
	return true

# ---- room for a body ----

## Whether this body has room on a floor at `at`, over a step it can climb. On a slope a round body
## stands a little higher, up to the slope a pony walks.
func _fits(space:PhysicsDirectSpaceState3D,at:Vector3,radius:float,grade:=0.)->bool:
	grade=minf(grade,.7)
	_solid.radius=radius
	_solid.height=TALL
	_probe.transform.origin=at+Vector3.UP*(TALL*.5+_kerb+.01+radius*(sqrt(1.+grade*grade)-1.))
	return space.intersect_shape(_probe,1).is_empty()

## Inside the outline of a street, a doorstep or a building at this height.
func _paved(p:Vector2,y:float)->bool:
	if not _last_pad.is_empty() and y>=_last_pad.low-1.2 and y<=_last_pad.high+2.6 and _last_pad.rect.has_point(p) \
			and Geometry2D.is_point_in_polygon(p,_last_pad.poly):return true
	var key:=_cell_of(p)
	if not _district.has(key):return false
	for pad:Dictionary in _district[key]:
		if y<pad.low-1.2 or y>pad.high+2.6 or not pad.rect.has_point(p) or not Geometry2D.is_point_in_polygon(p,pad.poly):continue
		_last_pad=pad
		return true
	return false

## Half the width asked for at `p`: all of it, or less close to an end that is somebody's place.
static func _girth(p:Vector3,a:Vector3,b:Vector3,radius:float,loose_a:bool,loose_b:bool)->float:
	var far:=CLOSE
	if loose_a:far=minf(far,Vector2(p.x-a.x,p.z-a.z).length())
	if loose_b:far=minf(far,Vector2(p.x-b.x,p.z-b.z).length())
	return radius if far>=CLOSE else minf(radius,SLIM+far*.35)

## The most the floor may rise or fall over a pace: as the slope has it and a low step, and nowhere steeper
## than the ramps of the city are.
func _rise(slope:float,pace:float)->float:
	return minf(slope*pace+_kerb,maxf(pace*.8,_kerb))

## The floor at `p` close to the height y, NAN where there is none a body stands on. `_tilt` is its slope.
func _ground(space:PhysicsDirectSpaceState3D,p:Vector2,y:float,reach:=.6)->float:
	_down.from=Vector3(p.x,y+reach,p.y)
	_down.to=Vector3(p.x,y-reach,p.y)
	var hit:=space.intersect_ray(_down)
	if hit.is_empty() or hit.normal.y<=.7:return NAN
	_tilt=Vector2(hit.normal.x,hit.normal.z).length()/hit.normal.y
	return hit.position.y

## True when a body with this half width walks from a to b in a straight line: floor under it all the
## way and never too steep, the whole body free of walls and posts, and with `kept` never past the edge
## of a street. It looks at every step, not only at the ends: a cast goes through a wall from behind.
func passable(space:PhysicsDirectSpaceState3D,a:Vector3,b:Vector3,radius:float,loose_a:=false,loose_b:=false,kept:=true)->bool:
	var flat:=Vector2(b.x-a.x,b.z-a.z)
	var count:=maxi(1,ceili(flat.length()/LOOK))
	var pace:=flat.length()/count
	var side:=flat.normalized().orthogonal()*.28
	var y:=_ground(space,Vector2(a.x,a.z),a.y,.9)
	if not is_finite(y) or not _fits(space,Vector3(a.x,y,a.z),_girth(a,a,b,radius,loose_a,loose_b),.5):return false
	var slope:=_tilt
	for i:int in range(1,count+1):
		var p:=Vector2(a.x,a.z)+flat*(float(i)/count)
		var next:=_ground(space,p,y)
		# As much higher as the slope makes it, and a low step. More is a kerb or the edge of a ramp.
		if not is_finite(next) or absf(next-y)>_rise(maxf(slope,_tilt),pace):return false
		slope=_tilt
		# Where two ramps meet, a steep edge runs across the corner. Both feet, and a closer look.
		if absf(next-y)>pace*.2:
			for foot:Vector2 in [p-side,p+side,p-flat*(.5/count)-side,p-flat*(.5/count),p-flat*(.5/count)+side]:
				var under:=_ground(space,foot,next)
				if not is_finite(under) or absf(under-next)>_rise(maxf(slope,_tilt),maxf(pace,.28)*1.42):return false
		var foot:=Vector3(p.x,next,p.y)
		if kept and i%3==0 and not (_paved(p+side,next) and _paved(p-side,next)) and not on_way(foot,.1):return false
		if not _fits(space,foot,_girth(foot,a,b,radius,loose_a,loose_b),slope):return false
		y=next
	return absf(y-b.y)<1.

## The way round whatever stands between two points: the points between them, or null. It looks square
## by square, only where there is a street, and so far round as is sensible. Every square knows the
## widest body it has room for, and a tight one counts as a longer walk. `least` gets the tightest.
func _round_it(space:PhysicsDirectSpaceState3D,a:Vector3,b:Vector3,loose_a:bool,loose_b:bool,least:Array,search:StreetSearch=null,until:=0)->Variant:
	var start:=Vector2(a.x,a.z)
	var goal:=Vector2(b.x,b.z)
	# A doorway wants a closer look than a square.
	var cell_:=CELL if start.distance_to(goal)>7. else CELL*.6
	var area:=Rect2(start,Vector2.ZERO).expand(goal).grow(9.)
	if search==null:search=StreetSearch.new()
	if search.open.is_empty():
		var first:=_ground(space,start,a.y,.9)
		search.height[Vector2i.ZERO]=first if is_finite(first) else a.y
		search.tilt[Vector2i.ZERO]=_tilt
		# The nearest square last, so it can be taken off the end.
		search.open.append([-start.distance_to(goal),Vector2i.ZERO])
	var height:=search.height
	var wide:=search.wide
	var tilt:=search.tilt
	var cost:=search.cost
	var before:=search.before
	var done:=search.done
	var open:=search.open
	search.pending=false
	while not open.is_empty() and done.size()<SEARCH:
		# The old timer only ran between roads. One blocked street could
		# trace 1,400 squares in a single frame during a flight into town.
		if until>0 and (done.size()&7)==0 and Time.get_ticks_usec()>=until:
			search.pending=true
			return null
		var cell:Vector2i=open.pop_back()[1]
		if done.has(cell):continue
		done[cell]=true
		var y:float=height[cell]
		if (start+Vector2(cell)*cell_).distance_to(goal)<cell_ and absf(y-b.y)<1.:
			var line:=PackedVector3Array([b])
			var girth:=PackedInt32Array([wide[cell]])
			while before.has(cell):
				line.append(Vector3(a.x+cell.x*cell_,height[cell],a.z+cell.y*cell_))
				girth.append(wide[cell])
				cell=before[cell]
			line.append(a)
			girth.append(0)
			line.reverse()
			girth.reverse()
			least.append(WIDE[Array(girth).max()])
			return _stretched(space,line,girth,loose_a,loose_b)
		for dx:int in [-1,0,1]:
			for dz:int in [-1,0,1]:
				var other:=cell+Vector2i(dx,dz)
				if other==cell or done.has(other):continue
				var p:=start+Vector2(other)*cell_
				if not height.has(other):
					height[other]=NAN
					if not area.has_point(p) or not _paved(p,y):continue
					var floor_:=_ground(space,p,y)
					if not is_finite(floor_):continue
					tilt[other]=_tilt
					var foot:=Vector3(p.x,floor_,p.y)
					for i:int in WIDE.size():
						if not _fits(space,foot,_girth(foot,a,b,WIDE[i],loose_a,loose_b),tilt[other]):continue
						wide[other]=i
						height[other]=floor_
						break
				var pace:=Vector2(dx,dz).length()*cell_
				if not is_finite(height[other]) or absf(height[other]-y)>_rise(maxf(tilt[cell],tilt[other]),pace):continue
				# Higher or lower: between the two squares may be the edge of a ramp.
				if absf(height[other]-y)>.08:
					var half:=(p+start+Vector2(cell)*cell_)*.5
					var under:=_ground(space,half,y)
					if not is_finite(under) or not _fits(space,Vector3(half.x,under,half.y),_girth(Vector3(half.x,under,half.y),a,b,WIDE[maxi(wide[cell],wide[other])],loose_a,loose_b),_tilt):continue
				var sum:float=cost[cell]+pace*TIGHT[wide[other]]
				if sum>=cost.get(other,INF):continue
				cost[other]=sum
				before[other]=cell
				var row:=[-sum-p.distance_to(goal),other]
				open.insert(open.bsearch_custom(row,func(one:Array,two:Array)->bool:return one[0]<two[0]),row)
	return null

## The same way with the fewest turns: each point as far on as the body still walks to straight, as wide
## as the squares in between have room for.
func _stretched(space:PhysicsDirectSpaceState3D,line:PackedVector3Array,girth:PackedInt32Array,loose_a:bool,loose_b:bool)->PackedVector3Array:
	var kept:=PackedVector3Array()
	var from:=0
	var last:=line.size()-1
	while from<last:
		var next:=from+1
		var tight:=maxi(1,maxi(girth[from],girth[next]))
		for i:int in range(from+2,last+1):
			tight=maxi(tight,girth[i])
			if not passable(space,line[from],line[i],WIDE[tight],loose_a and from==0,loose_b and i==last):break
			next=i
		from=next
		if from<last:kept.append(line[from])
	return kept

## The points to pass between a and b, none when the straight way is free. Null when nobody gets through.
func _bend(space:PhysicsDirectSpaceState3D,a:Vector3,b:Vector3,loose_a:bool,loose_b:bool,kept:bool,search:StreetSearch=null,until:=0)->Variant:
	if (search==null or not search.pending) and passable(space,a,b,WIDE[1],loose_a,loose_b,kept):return PackedVector3Array()
	var least:Array=[]
	var found:Variant=_round_it(space,a,b,loose_a,loose_b,least,search,until)
	if search!=null and search.pending:return null
	var room:float=least[0] if found!=null else 0.
	if room<WIDE[1] and narrow.size()<200:narrow.append([a,b,room])
	return found

func _space()->PhysicsDirectSpaceState3D:
	if not is_instance_valid(body) or not body.is_inside_tree():return null
	# One question asks this several times. No door and no basket comes or goes within a step.
	if _looked!=Engine.get_physics_frames():
		_looked=Engine.get_physics_frames()
		_probe.exclude=_movable()
		_down.exclude=_probe.exclude
	return body.get_world_3d().direct_space_state

## What does not close a way: a door, which whoever comes opens, and a basket at the quay, a visitor.
func _movable()->Array[RID]:
	var found:Array[RID]=[]
	for node:Node in body.get_tree().get_nodes_in_group(&"house_doors"):
		if node is CollisionObject3D and body.is_ancestor_of(node):found.append((node as CollisionObject3D).get_rid())
	for ship:Node in body.get_tree().get_nodes_in_group(&"hot_air_balloons"):
		if ship is CollisionObject3D:found.append((ship as CollisionObject3D).get_rid())
		for solid:Node in ship.find_children("*","CollisionObject3D",true,false):found.append((solid as CollisionObject3D).get_rid())
	return found

## The street from one of its nodes to the next, once and for all. Inside a house its own floor counts.
func _street_bend(space:PhysicsDirectSpaceState3D,a:int,b:int)->Variant:
	var key:=Vector2i(mini(a,b),maxi(a,b))
	if not _bends.has(key):
		_kerb=KERB
		for end:int in [a,b]:
			if _rooms.has(end) and not _middles.has(end):_kerb=SILL
		_bends[key]=_bend(space,_graph.get_point_position(key.x),_graph.get_point_position(key.y),_doorsteps.has(key.x),_doorsteps.has(key.y),false)
		_kerb=SILL
	var found:Variant=_bends[key]
	if found==null or a==key.x:return found
	var back:PackedVector3Array=found.duplicate()
	back.reverse()
	return back

## Clears the streets a little at a time, so that no first walk has to. False when all are done.
func warm(budget_usec:int)->bool:
	var space:=_space()
	if space==null:return false
	if _todo.is_empty():
		for id:int in _graph.get_point_ids():
			for other:int in _graph.get_point_connections(id):
				if other>id and not _rooms.has(id) and not _rooms.has(other):_todo.append(Vector2i(id,other))
	var end:=Time.get_ticks_usec()+budget_usec
	while not _todo.is_empty() and Time.get_ticks_usec()<end:
		var leg:Vector2i=_todo.back()
		# A real journey always has priority. It can complete a pending
		# leg synchronously from the live space while the survey waits.
		if not _bends.has(leg):
			if _survey==null:_survey=StreetSearch.new()
			_kerb=KERB
			var route:Variant=_bend(space,_graph.get_point_position(leg.x),_graph.get_point_position(leg.y),
					_doorsteps.has(leg.x),_doorsteps.has(leg.y),false,_survey,end)
			_kerb=SILL
			if _survey.pending:return true
			_bends[leg]=route
		_survey=null
		_todo.pop_back()
	return not _todo.is_empty()

func _cut_slopes()->void:
	plates.clear()
	for pad:Dictionary in pads:
		if not pad.steep:
			plates.append(pad)
			continue
		var line:PackedVector2Array=pad.poly
		var cuts:PackedInt32Array=_cuts[pad.floor]
		for k:int in cuts.size()-1:
			var piece:=line.slice(cuts[k],cuts[k+1]+1)
			piece.append_array(line.slice(line.size()-1-cuts[k+1],line.size()-cuts[k]))
			var a:=_graph.get_point_position(nodes[pad.floor][k]).y
			var b:=_graph.get_point_position(nodes[pad.floor][k+1]).y
			var rect:=Rect2(piece[0],Vector2.ZERO)
			for p:Vector2 in piece:rect=rect.expand(p)
			plates.append({"poly":piece,"rect":rect,"low":minf(a,b),"high":maxf(a,b),"steep":true,"floor":pad.floor})

## The highest thing to stand on between two heights.
static func surface(space:PhysicsDirectSpaceState3D,at:Vector2,top:float,bottom:float,mask:int)->float:
	var ray:=PhysicsRayQueryParameters3D.create(Vector3(at.x,top,at.y),Vector3(at.x,bottom,at.y),mask)
	for i:int in 4:
		var hit:=space.intersect_ray(ray)
		if hit.is_empty():return NAN
		if hit.normal.y>.7:return hit.position.y
		ray.from.y=hit.position.y-.05
	return NAN

# ---- questions ----

## The floor under somebody's eyes. The maps know where he looks from, and a way begins at his feet.
## In the air, with no floor below, the point itself.
func standing(at:Vector3)->Vector3:
	var space:=_space()
	if space==null or not holds(at):return at
	var y:=surface(space,Vector2(at.x,at.z),at.y+.1,at.y-2.6,_down.collision_mask)
	return at if is_nan(y) else Vector3(at.x,y,at.z)

func holds(at:Vector3)->bool:
	return at.is_finite() and box.has_point(at)

## On a street, in a doorway or inside a building, `slack` metres past the edge allowed.
func on_way(at:Vector3,slack:=0.)->bool:
	var p:=Vector2(at.x,at.z)
	for pad:Dictionary in pads:
		if at.y<pad.low-1.2 or at.y>pad.high+2.6 or not pad.rect.grow(slack).has_point(p):continue
		if Geometry2D.is_point_in_polygon(p,pad.poly):return true
		if slack<=0.:continue
		var line:PackedVector2Array=pad.poly
		for i:int in line.size():
			if Geometry2D.get_closest_point_to_segment(p,line[i],line[(i+1)%line.size()]).distance_to(p)<=slack:return true
	return false

## On the stands of the stadium. They have no stairs, so nobody walks down from there.
func perched(at:Vector3)->bool:
	return fronts.has("stadium") and at.y>fronts["stadium"].y+1.4 and room_of(at)=="stadium"

## The building a point lies in, or "".
func room_of(at:Vector3)->String:
	# The place directory asks for every house of the land too.
	if not holds(at):return ""
	var p:=Vector2(at.x,at.z)
	for pad:Dictionary in _buildings:
		if at.y<pad.low-1.2 or at.y>pad.high+4.:continue
		if pad.rect.has_point(p) and Geometry2D.is_point_in_polygon(p,pad.poly):return pad.floor
	return ""

## The plan of the city for the maps, the lowest level first: {poly, y, room}.
func outlines()->Array[Dictionary]:
	if _drawn.is_empty():
		for pad:Dictionary in pads:
			if pad.has("hidden") or Geometry2D.triangulate_polygon(pad.poly).is_empty():continue
			_drawn.append({"poly":pad.poly,"y":pad.low,"room":not _strips.has(pad.floor) and not "|" in pad.floor})
		_drawn.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.y<b.y)
	return _drawn

func _apart(a:Vector3,b:Vector3)->float:
	return Vector2(a.x-b.x,a.z-b.z).length()+maxf(absf(a.y-b.y)-1.5,0.)*RISE

## The ground of a house is wider than its walls. The list has the room itself.
func _indoors(at:Vector3,id:String)->bool:
	if not _inner.has(id):return true
	var room:Dictionary=_inner[id]
	var p:Vector3=room.frame*at
	return room.rect.has_point(Vector2(p.x,p.z)) and at.y>room.y-.6

## The node somebody stands beside. A house next door is not a way to her own.
func entry(at:Vector3)->int:
	var best:=-1
	var gap:=INF
	var p:=Vector2(at.x,at.z)
	for id:String in nodes:
		if "|" in id:continue
		var bias:=.0
		if not _strips.has(id):
			var pad:Dictionary=_pad_at[id]
			var inside:bool=at.y>pad.low-1.2 and at.y<pad.high+2.6 and Geometry2D.is_point_in_polygon(p,pad.poly)
			if not inside:bias=6.
			elif id in fronts and (_middles.has(nodes[id][0]) or _indoors(at,id)):
				# From a room the way out is always the front.
				return nodes[id][0]
		for key:int in nodes[id]:
			# Nobody in the street begins or ends her way in the middle of somebody's house.
			if _rooms.has(key) and not _middles.has(key):continue
			var d:=_apart(at,_graph.get_point_position(key))+bias
			if d<gap:
				gap=d
				best=key
	return best

## The way along the streets from one point to the other, both ends included. A body walks straight
## from each point to the next. Empty when either is outside the city or no street joins them.
func route(from:Vector3,to:Vector3)->PackedVector3Array:
	var result:=PackedVector3Array()
	if not holds(from) or not holds(to):return result
	var a:=entry(from)
	var b:=entry(to)
	if a<0 or b<0:return result
	var space:=_space()
	if space!=null and _apart(from,to)<14. and passable(space,from,to,WIDE[1],true,true):return PackedVector3Array([from,to])
	var keys:Array=Array(_graph.get_id_path(a,b))
	if keys.is_empty():return result
	if _middles.has(b):keys.remove_at(keys.size()-1)
	if _middles.has(a) and not keys.is_empty():keys.remove_at(0)
	if space==null or keys.is_empty():
		# Join the street where she stands, not at the last corner behind her.
		while keys.size()>1 and _ahead(from,_graph.get_point_position(keys[0]),_graph.get_point_position(keys[1])):keys.remove_at(0)
		while keys.size()>1 and _ahead(to,_graph.get_point_position(keys[-1]),_graph.get_point_position(keys[-2])):keys.remove_at(keys.size()-1)
		result.append(from)
		for key:int in keys:result.append(_graph.get_point_position(key))
		if space!=null:result.append_array(_place_bend(space,from,to))
		result.append(to)
		return result
	for i:int in keys.size():
		if i>0:
			var bends:Variant=_street_bend(space,keys[i-1],keys[i])
			if bends!=null:result.append_array(bends)
		result.append(_graph.get_point_position(keys[i]))
	result=_joined(space,from,result)
	result.reverse()
	result=_joined(space,to,result)
	result.reverse()
	return result

## Such a line of street, begun at `at`: on to it as far ahead as she can walk to in a straight line,
## counted from the point of it nearest to her. So whoever follows it never turns back.
func _joined(space:PhysicsDirectSpaceState3D,at:Vector3,line:PackedVector3Array)->PackedVector3Array:
	var near:=line[0]
	var leg:=1
	var best:=_apart(at,near)
	var far:=0.
	for i:int in range(1,line.size()):
		if far>30.:break
		far+=line[i-1].distance_to(line[i])
		var p:=Geometry3D.get_closest_point_to_segment(at,line[i-1],line[i])
		if _apart(at,p)>best:continue
		best=_apart(at,p)
		near=p
		leg=i
	var rest:=PackedVector3Array([near])
	rest.append_array(line.slice(leg))
	for on:float in [9.,4.,2.,.8,0.]:
		var p:=_along(rest,on)
		_kerb=KERB
		var free:=passable(space,at,p,WIDE[1],true)
		_kerb=SILL
		if not free:continue
		var result:=PackedVector3Array([at,p])
		for i:int in range(1,rest.size()):
			on-=rest[i-1].distance_to(rest[i])
			if on<-.05:result.append(rest[i])
		return result
	var round_:=PackedVector3Array([at])
	round_.append_array(_place_bend(space,at,near))
	round_.append_array(rest)
	return round_

## The same, round whatever is in the way. Remembered, because the maps ask again for the same place.
func _place_bend(space:PhysicsDirectSpaceState3D,at:Vector3,node:Vector3)->PackedVector3Array:
	var key:=[Vector3i((at*4.).round()),Vector3i((node*4.).round())]
	if not _spots.has(key):
		if _spots.size()>400:_spots.clear()
		# By the ramp when there is one, over a high step when there is not.
		for step:float in [KERB,SILL]:
			_kerb=step
			_spots[key]=_bend(space,at,node,true,true,true)
			if _spots[key]!=null:break
		_kerb=SILL
	return _spots[key].duplicate() if _spots[key]!=null else PackedVector3Array()

## The point farthest along such a way that somebody at its start can walk to in a straight line. Never
## nearer than a stride or two while there is more to walk: the maps ask again after a metre.
func ahead(line:PackedVector3Array,reach:=16.)->Vector3:
	var space:=_space()
	var whole:=length(line)
	if whole<STRIDE:return line[-1]
	if space==null:return line[1]
	var most:=minf(whole,reach)
	var good:=0.
	for radius:float in [WIDE[2],SLIM+.05]:
		var next:=minf(4.,most)
		var bad:=most
		while good<most:
			if not _sees(space,line,next,radius):
				bad=next
				break
			good=next
			next=minf(next*2.,most)
		while good<most and bad-good>.6:
			var half:=(good+bad)*.5
			if _sees(space,line,half,radius):good=half
			else:bad=half
		if _apart(line[0],_along(line,good))>=STRIDE or good>=whole:return _along(line,good)
	# A tight corner close by: past it in the same direction, and round it with the next answer.
	var aim:=_along(line,good)
	var over:=line[0]+((aim-line[0])*Vector3(1,0,1)).normalized()*STRIDE
	if _apart(line[0],aim)>.4 and passable(space,line[0],over,SLIM+.05,true,true):return Vector3(over.x,aim.y,over.z)
	while good<whole and _apart(line[0],_along(line,good))<STRIDE:good+=.3
	return _along(line,good)

func _sees(space:PhysicsDirectSpaceState3D,line:PackedVector3Array,far:float,radius:float)->bool:
	var end:=_along(line,far)
	# On a ramp he keeps to its middle: across its corners the ground is steep.
	if absf(end.y-line[0].y)>1.:
		var gone:=0.
		for i:int in range(1,line.size()):
			gone+=line[i-1].distance_to(line[i])
			if gone>far:break
			if line[i].distance_to(Geometry3D.get_closest_point_to_segment(line[i],line[0],end))>.7:return false
	return passable(space,line[0],end,radius,true,far>=length(line)-CLOSE)

static func _along(line:PackedVector3Array,far:float)->Vector3:
	for i:int in range(1,line.size()):
		var leg:=line[i].distance_to(line[i-1])
		if far<=leg:return line[i-1].lerp(line[i],far/maxf(leg,.001))
		far-=leg
	return line[-1]

## True when `at` already lies between the first point and the next, or past the first.
static func _ahead(at:Vector3,first:Vector3,next:Vector3)->bool:
	var way:=Vector2(next.x-first.x,next.z-first.z)
	if way.length_squared()<.01:return true
	return Vector2(at.x-first.x,at.z-first.z).dot(way)>0. and absf(at.y-first.y)<2.5

static func length(line:PackedVector3Array)->float:
	var sum:=.0
	for i:int in range(1,line.size()):sum+=line[i].distance_to(line[i-1])
	return sum

## Metres on foot between two points of the city, INF without a street.
func on_foot(from:Vector3,to:Vector3)->float:
	var line:=route(from,to)
	return INF if line.is_empty() else length(line)

## Points to pass, for a walk in legs: as few as keep every leg inside its street.
static func corners(line:PackedVector3Array,reach:=44.,bow:=2.6)->Array:
	var kept:Array=[]
	if line.size()<3:return kept
	var from:=0
	while from<line.size()-1:
		var next:=from+1
		for i:int in range(from+2,line.size()):
			if line[from].distance_to(line[i])>reach or not _straight(line,from,i,bow):break
			next=i
		from=next
		if from<line.size()-1:kept.append(line[from])
	return kept

static func _straight(line:PackedVector3Array,a:int,b:int,bow:float)->bool:
	var p:=Vector2(line[a].x,line[a].z)
	var q:=Vector2(line[b].x,line[b].z)
	for i:int in range(a+1,b):
		var m:=Vector2(line[i].x,line[i].z)
		if Geometry2D.get_closest_point_to_segment(m,p,q).distance_to(m)>bow:return false
	return true

## The nearest point in the middle of a street, for somebody who has left it.
func road(at:Vector3)->Vector3:
	var best:=Vector3.INF
	var gap:=INF
	for id:String in _strips:
		for key:int in nodes[id]:
			var p:=_graph.get_point_position(key)
			var d:=_apart(at,p)
			if d<gap:
				gap=d
				best=p
	return best
