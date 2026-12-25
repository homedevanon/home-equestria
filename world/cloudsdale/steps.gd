extends Node
## The steps of the public buildings. A pony climbs a tenth of a metre, and the plinths and stairs of
## the art are higher, so the walking ground ended at them: nobody could reach the bar, the temple,
## the arcade or the upper hall. A smooth slope lies on their noses, as on the stairs of every home
## (home.gd _lay_steps). Nobody sees it, everybody walks on it. Measured on the art's own colliders.
const BODIES:=preload("res://world/household/surfaces.gd")
## Under the floor by this much, so the floor itself stays what one stands on.
const UNDER:=.004
## foot: the first riser in the middle. along: the way the steps run. line: from the foot inward and up.
const STAIRS:={
	"hall":{"foot":Vector3(21.286,211,-2.601),"along":Vector2(-.963291,.268458),"into":Vector2(.268458,.963291),
		"width":3.,"line":[Vector2(-.36,-.02),Vector2(1.92,1.26),Vector2(2.6,1.26)]},
	"arcade":{"foot":Vector3(39.589,211,-6.221),"along":Vector2(-.997269,.073853),"into":Vector2(.073853,.997269),
		"width":4.4,"line":[Vector2(-.46,-.02),Vector2(.36,.34),Vector2(.8,.34)]}}
## A plinth one can step onto from every side: its floor, and how far and how deep the slope runs out.
const PLINTHS:={
	"pie":{"top":210.785,"run":1.2,"drop":.5,"outline":[Vector2(12.7492,13.2807),Vector2(6.3791,11.5738),Vector2(4.7473,17.6611),Vector2(11.1174,19.368)]},
	"rotunda-square":{"top":210.967,"run":1.1,"drop":.43,"middle":Vector2(-1.085,16.945),"reach":3.11,"yaw":-22.}}
var city:Node3D
var slopes:Node3D

func open(owner_:Node3D,_body:Node3D)->void:
	city=owner_
	slopes=Node3D.new()
	slopes.name="Slopes"
	add_child(slopes)
	slopes.global_position=city.data.root
	for id:String in STAIRS:
		var row:Dictionary=STAIRS[id]
		var hull:=PackedVector3Array()
		var line:Array=row.line.duplicate()
		line.append(Vector2(line[-1].x,-.02))
		for side:float in [-.5,.5]:
			for p:Vector2 in line:
				var flat:Vector2=row.along*side*float(row.width)+row.into*p.x
				hull.append(row.foot+Vector3(flat.x,p.y-UNDER,flat.y))
		_slope(id,hull)
	for id:String in PLINTHS:
		var row:Dictionary=PLINTHS[id]
		var rim:=PackedVector2Array(row.get("outline",[]))
		if row.has("middle"):
			# Eight sides. The reach is to the middle of a side.
			for i:int in 8:rim.append(row.middle+Vector2.from_angle(deg_to_rad(float(row.yaw)+22.5+i*45.))*float(row.reach)/cos(PI/8.))
		var middle:=Vector2.ZERO
		for p:Vector2 in rim:middle+=p/rim.size()
		var hull:=PackedVector3Array()
		for p:Vector2 in rim:hull.append(Vector3(p.x,row.top-UNDER,p.y))
		for wide:Vector2 in _out(rim,middle,float(row.run)):hull.append(Vector3(wide.x,row.top-UNDER-float(row.drop),wide.y))
		_slope(id,hull)

## Every side of the outline moved out by the same distance.
static func _out(rim:PackedVector2Array,middle:Vector2,by:float)->PackedVector2Array:
	var found:=PackedVector2Array()
	var n:=rim.size()
	for i:int in n:
		var before:=(rim[i]-rim[posmod(i-1,n)]).normalized().orthogonal()
		var after:=(rim[(i+1)%n]-rim[i]).normalized().orthogonal()
		if before.dot(rim[i]-middle)<0.:before=-before
		if after.dot(rim[i]-middle)<0.:after=-after
		var both:=(before+after).normalized()
		found.append(rim[i]+both*by/maxf(both.dot(after),.3))
	return found

func _slope(id:String,hull:PackedVector3Array)->void:
	var body:=BODIES.body(slopes,id.capitalize().replace(" ",""))
	body.set_meta("footstep_surface","stone")
	var holder:=CollisionShape3D.new()
	var shape:=ConvexPolygonShape3D.new()
	shape.points=hull
	holder.shape=shape
	body.add_child(holder)

func close()->void:
	if is_instance_valid(slopes):slopes.queue_free()
