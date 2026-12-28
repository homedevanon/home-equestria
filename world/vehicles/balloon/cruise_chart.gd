extends RefCounted
## High approach corridors for the two long sightseeing circuits from
## the valley. The last point is a lookout above the named region,
## never a landing point. No permission to stand on a cloud is implied.
const WORLD:=preload("res://world/world_layout.gd")
const SKY:=preload("res://world/cloudsdale/sky_day.gd")
const KEYS:=["town","canterlot","cloudsdale"]
const LABELS:=["Valley circuit","Cantertown","Cloudsdale"]
const CRUISE:=25.
const VERTICAL:=14.
const STOPPING:=4.1
const HOVER:=38.
## The one chart that ends on a floor. It exists only while the city has a proven balloon pad.
const HARBOUR:="cloudsdale_harbour"
## The last chart point stands this far above the pad.
const OVER_PAD:=18.
## The basket with its ramp down.
const BASKET:=2.9


## The balloon pad of the city and the art's lane down to it, or nothing.
static func harbour(node:Node)->Dictionary:
	var city:=SKY.city()
	if city==null or not node.is_inside_tree():return {}
	var found:Dictionary=city.arrival()
	var way:Array[Vector3]=city.lane()
	if found.is_empty() or way.is_empty():return {}
	var raw:Dictionary=city.data.landings[found.id].raw
	var pad:Vector3=found.front
	if city._number(raw.get("radius"),0.)<BASKET or way[-1].distance_to(pad)>OVER_PAD:return {}
	return {"pad":pad,"lane":way,"city":city}


static func keys(node:Node)->Array:
	return KEYS+[HARBOUR] if not harbour(node).is_empty() else KEYS


static func label(key:String)->String:
	return "Cloudsdale harbour" if key==HARBOUR else str(LABELS[KEYS.find(key)])


## The corridor to the city, then its own lane. The lookout over the roofs is left out.
static func landing_path(home:Vector3,place:Dictionary)->PackedVector3Array:
	var result:=path("cloudsdale",home)
	if result.is_empty() or place.is_empty():return PackedVector3Array()
	result.remove_at(result.size()-1)
	var pad:Vector3=place.pad
	for p:Vector3 in place.lane:
		if p.y>pad.y+OVER_PAD+10.:result.append(p)
	result.append(pad+Vector3.UP*OVER_PAD)
	return result


static func path(key:String,home:Vector3)->PackedVector3Array:
	var result:=PackedVector3Array()
	if not key in KEYS or key=="town" or not home.is_finite():return result
	var town:=WORLD.region("horseville")
	if town.is_empty() or not WORLD.footprint(town).has_point(Vector2(home.x,home.z)):return result
	var city:=WORLD.region("cantertown" if key=="canterlot" else "cloudsdale")
	if city.is_empty():return result
	result.append(home+Vector3.UP*59.)
	if key=="canterlot":
		result.append(Vector3(-161.,367.,-883.))
		# Between the sky city on the left and the airship's line below on the right.
		result.append(Vector3(-215.,800.,-1880.))
		result.append(Vector3(-319.,914.,-2570.))
		result.append(Vector3(-19.,977.,-2471.))
		result.append(WORLD.center("cantertown")+Vector3(-88.,189.,54.))
	else:
		# Up beside the city with its harbour side in view all the way, clear of the airship's line,
		# then in over the corner to the beginning of the city's own lane.
		result.append(Vector3(-140.,330.,-640.))
		result.append(Vector3(-360.,790.,-1060.))
		result.append(Vector3(-400.,1060.,-1170.))
		var point:=WORLD.center(key)
		point.y=float(city.get("elevation",point.y))+49.
		# The city that stands there now fills this old lookout: its square lies 11 m above the point, and
		# both the balloon and a pegasus gave up under it. The view is from the open end of the city's own
		# lane instead, beside the harbour and higher than every roof.
		var stands:=SKY.city()
		if stands!=null:
			var lane:Array[Vector3]=stands.lane()
			if not lane.is_empty():point=lane[0]
		result.append(point)
	for p:Vector3 in result:
		if not p.is_finite():return PackedVector3Array()
	return result


## Conservative wall-clock allowance for an ordinary unshortened ride.
## The duty owner compares it with the actor's remaining schedule.
static func budget(key:String)->float:
	match key:
		"cloudsdale":return 380.
		"canterlot":return 432.
		# Two minutes at the harbour are the least she offers.
		HARBOUR:return 545.
	return .0


static func leg_seconds(a:Vector3,b:Vector3)->float:
	var diff:=b-a
	return maxf(Vector2(diff.x,diff.z).length()/CRUISE,absf(diff.y)/VERTICAL)+4.


static func approach(diff:Vector3)->Vector3:
	var n:=diff.length()
	if n<.04:return Vector3.ZERO
	var forward:=diff/n
	var speed:=minf(CRUISE,sqrt(maxf(.0,2.*STOPPING*(n-.46))))
	if absf(forward.y)>.02:speed=minf(speed,VERTICAL/absf(forward.y))
	return forward*speed
