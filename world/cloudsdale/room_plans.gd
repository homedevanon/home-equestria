extends RefCounted
## The rooms of Cloudsdale in the art's own measures. Homes of one design are the same house, so each
## design is listed once, in metres, in the frame of its site node: +Z looks out of the front door.
## The outlines are the inner faces of the listed walls. Every point has room for a standing body,
## and `lines` names the pairs with a clear straight way between them, also past the open door.
## homes.gd tries floor, bed and walls against the loaded city and leaves out a house that differs.
const PLANS:={
	"stair":{
		"floor":1.3,
		"rooms":[[[Vector2(-1.7,-7.74),Vector2(-1.87,-7.54),Vector2(-1.94,-7.27),Vector2(-1.98,-3.12),Vector2(-1.91,-2.86),Vector2(-1.68,-2.45),Vector2(-1.42,-2.3),Vector2(-0.98,-2.3),Vector2(-0.84,-2.34),Vector2(-0.74,-2.46),Vector2(-0.5,-2.99),Vector2(0,-3.32),Vector2(0.43,-3.32),Vector2(1.66,-3.32),Vector2(1.97,-3.32),Vector2(2.09,-3.37),Vector2(2.14,-3.49),Vector2(2.21,-7.19),Vector2(2.14,-7.5),Vector2(1.93,-7.71),Vector2(1.62,-7.8),Vector2(-1.34,-7.86),Vector2(-1.45,-7.85)],2.78]],
		"door":Vector3(1.05,1.3,-3.33),
		"width":1.21,
		"height":2.22,
		"front":Vector3(1.05,0,0.8),
		"points":[Vector2(1.05,-4.6),Vector2(0.5,-5.2),Vector2(0.3,-6.2),Vector2(-1,-5),Vector2(0.9,-6.7),Vector2(0.02,-6.4)],
		"lines":[[0,1],[0,2],[0,4],[0,5],[1,2],[1,3],[1,4],[1,5],[2,3],[2,4],[2,5],[3,4],[4,5]],
		"inside":0,
		"centre":1,
		"slots":[1, 3, 2, 4],
		"bed":{"at":Vector3(-1.27,1.3,-6.78),"yaw":0.,"size":Vector2(1.15,1.85),"top":0.53,"side":Vector2(0.02,-6.4),"solid":"home_bed bed"},
		"ramp":{"x":1.05,"width":1.28,"line":[Vector2(0.33,0),Vector2(-1.95,1.3),Vector2(-3.2,1.3)]},
	},
	"tower":{
		"floor":0.16,
		"rooms":[[[Vector2(-1.3,-4.63),Vector2(-1.67,-4.54),Vector2(-1.93,-4.3),Vector2(-2.04,-3.93),Vector2(-2.08,-2.85),Vector2(-2.15,-1.29),Vector2(-2.16,-1.06),Vector2(-2.07,-0.67),Vector2(-1.81,-0.4),Vector2(-1.43,-0.3),Vector2(-0.64,-0.3),Vector2(0.63,-0.3),Vector2(1.53,-0.3),Vector2(1.95,-0.41),Vector2(2.24,-0.69),Vector2(2.37,-1.1),Vector2(2.5,-3.61),Vector2(2.44,-3.98),Vector2(2.26,-4.29),Vector2(1.97,-4.49),Vector2(1.6,-4.57),Vector2(0.24,-4.6)],5.8],[[Vector2(-2,-4.33),Vector2(-3.81,-4.26),Vector2(-4.31,-4.12),Vector2(-4.67,-3.76),Vector2(-4.82,-3.26),Vector2(-4.85,-2.29),Vector2(-4.77,-1.8),Vector2(-4.52,-1.39),Vector2(-4.12,-1.12),Vector2(-3.64,-1.01),Vector2(-2,-0.99)],3.1]],
		"door":Vector3(0,0.16,-0.31),
		"width":1.25,
		"height":2.32,
		"front":Vector3(0,0,1.35),
		"points":[Vector2(0.05,-1.65),Vector2(0,-2.25),Vector2(-0.9,-2.5),Vector2(-1.6,-2.2),Vector2(-2.55,-2.15),Vector2(-3.5,-1.55),Vector2(-0.5,-3.5)],
		"lines":[[0,1],[0,2],[0,6],[1,2],[1,3],[1,4],[1,5],[1,6],[2,3],[2,4],[2,5],[2,6],[3,4],[3,5],[3,6]],
		"inside":0,
		"centre":1,
		"slots":[1, 2, 6, 5],
		"bed":{"at":Vector3(-3.72,0.16,-3.05),"yaw":0.,"size":Vector2(1.2,1.85),"top":0.53,"side":Vector2(-2.55,-2.15),"solid":"home_bed wing"},
		"ramp":{"x":0,"width":2,"line":[Vector2(1.26,0),Vector2(0.9,0.15),Vector2(-0.2,0.16)]},
	},
	"low":{
		"floor":0.3,
		"rooms":[[[Vector2(-0.91,-5.12),Vector2(-1.28,-5.05),Vector2(-1.59,-4.86),Vector2(-1.81,-4.56),Vector2(-1.89,-4.19),Vector2(-2.01,-0.98),Vector2(-1.93,-0.63),Vector2(-1.7,-0.4),Vector2(-1.36,-0.32),Vector2(-0.62,-0.32),Vector2(0.63,-0.3),Vector2(3.8,-0.22),Vector2(4.31,-0.27),Vector2(4.79,-0.41),Vector2(5.22,-0.65),Vector2(5.61,-0.98),Vector2(5.91,-1.37),Vector2(6.13,-1.82),Vector2(6.26,-2.31),Vector2(6.28,-2.81),Vector2(6.24,-3.65),Vector2(6.15,-4.07),Vector2(5.95,-4.43),Vector2(5.65,-4.72),Vector2(5.28,-4.91),Vector2(4.86,-4.99),Vector2(3.79,-5.01)],2.66]],
		"door":Vector3(0,0.3,-0.33),
		"width":1.23,
		"height":2.2,
		"front":Vector3(0,0,2.4),
		"points":[Vector2(0.05,-1.65),Vector2(0.45,-2.3),Vector2(0.05,-3.55),Vector2(2.2,-2.5),Vector2(4,-3.7),Vector2(3.3,-1.35)],
		"lines":[[0,1],[0,2],[0,3],[0,4],[0,5],[1,2],[1,3],[1,4],[1,5],[2,3],[2,4],[2,5],[3,4],[3,5]],
		"inside":0,
		"centre":3,
		"slots":[3, 4, 5, 1],
		"bed":{"at":Vector3(-1.18,0.3,-3.95),"yaw":0.,"size":Vector2(1.25,1.9),"top":0.53,"side":Vector2(0.05,-3.55),"solid":"home_bed bed"},
		"ramp":{"x":0,"width":3.3,"line":[Vector2(2.33,0),Vector2(1.57,0.3),Vector2(-0.2,0.3)]},
	},
	"pale":{
		"floor":0.45,
		"rooms":[[[Vector2(-1.76,-4.97),Vector2(-2.25,-4.91),Vector2(-2.7,-4.72),Vector2(-3.09,-4.43),Vector2(-3.38,-4.04),Vector2(-3.57,-3.6),Vector2(-3.64,-3.11),Vector2(-3.65,-1.73),Vector2(-3.58,-1.26),Vector2(-3.38,-0.84),Vector2(-3.05,-0.52),Vector2(-2.64,-0.3),Vector2(-2.18,-0.23),Vector2(-0.63,-0.33),Vector2(0.63,-0.33),Vector2(2.18,-0.23),Vector2(2.64,-0.3),Vector2(3.05,-0.52),Vector2(3.38,-0.84),Vector2(3.58,-1.26),Vector2(3.65,-1.73),Vector2(3.64,-3.11),Vector2(3.57,-3.6),Vector2(3.38,-4.04),Vector2(3.09,-4.43),Vector2(2.7,-4.72),Vector2(2.25,-4.91),Vector2(1.76,-4.97),Vector2(0,-4.97)],2.77]],
		"door":Vector3(0,0.45,-0.34),
		"width":1.23,
		"height":2.2,
		"front":Vector3(0,0,3.6),
		"points":[Vector2(0,-1.65),Vector2(0,-2.5),Vector2(1.6,-3.6),Vector2(-2,-1.7),Vector2(-1.3,-2.3),Vector2(-1.3,-3.2)],
		"lines":[[0,1],[0,2],[0,5],[1,2],[1,3],[1,4],[1,5],[2,3],[2,4],[2,5],[3,4],[4,5]],
		"inside":0,
		"centre":1,
		"slots":[1, 2, 3, 4],
		"bed":{"at":Vector3(-2.55,0.45,-3.55),"yaw":0.,"size":Vector2(1.3,1.9),"top":0.53,"side":Vector2(-1.3,-3.2),"solid":"home_bed bed"},
		"ramp":{"x":0,"width":5.2,"line":[Vector2(3.41,0),Vector2(2.34,0.45),Vector2(-0.3,0.45)]},
	},
	"shy":{
		"frame":[Vector3(105.25,20.045,25.617),-19.],
		"floor":0.,
		"rooms":[[[Vector2(-6.81,-4.62),Vector2(6.81,-4.62),Vector2(6.81,4.61),Vector2(-6.81,4.61)],7.5]],
		"door":Vector3(-4.49,0.04,4.62),
		"width":2.02,
		"height":3.16,
		"front":Vector3(-4.53,-0.03,6.4),
		"points":[Vector2(-4.45,3),Vector2(-3.5,0.8),Vector2(-1.9,0.8),Vector2(0.4,0.9),Vector2(-0.6,-1.9),Vector2(3,-1.75),Vector2(5.6,-1.9),Vector2(0.4,2.9),Vector2(-1.35,-2.6)],
		"lines":[[0,1],[0,2],[0,3],[0,5],[1,2],[1,3],[1,7],[2,3],[2,4],[2,7],[3,7],[3,8],[4,5],[4,6],[4,7],[4,8],[5,6],[5,8],[7,8]],
		"inside":0,
		"centre":3,
		"slots":[3, 4, 1, 6],
		"loft":{"floor":3.15,"points":[Vector2(6,-3.75),Vector2(5.9,-2.2),Vector2(4,-2.2),Vector2(3.45,-2.2),Vector2(5.4,-1.6)],"lines":[[0,1],[0,4],[1,2],[1,3],[1,4],[2,3]]},
		"climb":[Vector3(-1.35,0,-3.75),Vector3(5.04,3.151,-3.75),Vector3(6,3.15,-3.75)],
		"bed":{"at":Vector3(1.61,3.15,-1.75),"yaw":90.,"size":Vector2(1.55,2.51),"top":.6,"side":Vector2(3.45,-2.2),"solid":"east-01_bed-body"},
		"flight":{"foot":Vector3(-1.26,0,-3.78),"head":Vector3(5.04,3.151,-3.78),"width":1.665},
	},
}
## The rotunda, the hall behind it and the mixing room of the Weather Factory, in the frame of WeatherArt.
const FACTORY:={
	"floor":115.1,
	"rooms":[[[Vector2(-64.39,-90.19),Vector2(-68,-93.3),Vector2(-72.69,-94.19),Vector2(-77.19,-92.61),Vector2(-80.3,-89),Vector2(-81.19,-84.31),Vector2(-79.61,-79.81),Vector2(-76,-76.7),Vector2(-71.31,-75.81),Vector2(-66.81,-77.39),Vector2(-63.7,-81),Vector2(-62.81,-85.69)],4.5],[[Vector2(-77.5,-95.2),Vector2(-74.05,-96.45),Vector2(-73,-93.4),Vector2(-76.5,-92.2)],4.5],[[Vector2(-88.85,-104.5),Vector2(-73.5,-109.85),Vector2(-69.35,-97.8),Vector2(-84.7,-92.45)],4.5]],
	"points":[Vector2(-64.72,-87.55),Vector2(-66.6,-86.7),Vector2(-69.6,-86.4),Vector2(-72.4,-86.4),Vector2(-74.5,-91.6),Vector2(-75.25,-94),Vector2(-76.3,-96.7),Vector2(-77.6,-100.4),Vector2(-77.6,-103.6),Vector2(-73.6,-81.9),Vector2(-75.2,-83.6),Vector2(-75.6,-85.9),Vector2(-75.6,-88.4),Vector2(-70.6,-80.2),Vector2(-70.9,-91)],
	"lines":[[0,1],[0,2],[1,2],[1,3],[1,11],[2,3],[2,4],[2,9],[2,11],[2,12],[2,13],[3,4],[3,5],[3,6],[3,7],[3,8],[3,9],[3,11],[3,12],[3,13],[4,5],[4,6],[4,7],[4,8],[4,10],[4,11],[4,12],[4,13],[4,14],[5,6],[5,7],[5,8],[5,10],[5,11],[5,12],[5,13],[5,14],[6,7],[6,8],[6,13],[7,8],[7,13],[8,13],[9,10],[9,13],[10,11],[10,12],[10,13],[11,12],[12,13],[12,14]],
	"door":Vector3(-63.488,115.1,-87.979),"front":Vector3(-61.32,115.1,-88.74),"width":3.07,"height":4.3,
	"inside":0,"centre":3,"slots":[2,9,12,14],
}

static func of(kind:String)->Dictionary:
	return PLANS.get(kind,{})

## Where the house of this design stands in its site node. Only the parents' house is turned.
static func frame(kind:String)->Transform3D:
	var row:Array=of(kind).get("frame",[])
	return Transform3D(Basis(Vector3.UP,deg_to_rad(row[1])),row[0]) if row.size()==2 else Transform3D.IDENTITY

static func point(plan:Dictionary,index:int)->Vector3:
	var p:Vector2=plan.points[index]
	return Vector3(p.x,plan.floor,p.y)
