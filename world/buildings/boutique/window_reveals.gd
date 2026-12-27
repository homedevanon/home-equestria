extends RefCounted
## Interior linings run out to the six oval panes of the outside model.
const STAIR := preload("res://world/buildings/cloudominium/architecture_stair.gd")
const CENTERS := [45.0,90.0,135.0,225.0,270.0,315.0]
## Twelve corners per window (radians along the wall, metres): the authored gold frames inside sit on them.
const CORNERS := [
	[Vector2(-0.2196,1.659),Vector2(-0.1442,1.144),Vector2(-0.0402,0.954),Vector2(0.0643,1.142),Vector2(0.1396,1.656),Vector2(0.1678,2.358),Vector2(0.1402,3.062),Vector2(0.0652,3.578),Vector2(-0.0392,3.767),Vector2(-0.1434,3.579),Vector2(-0.2192,3.065),Vector2(-0.2468,2.362)],
	[Vector2(-0.2009,1.650),Vector2(-0.1239,1.135),Vector2(-0.0208,0.945),Vector2(0.0886,1.132),Vector2(0.1664,1.646),Vector2(0.1952,2.348),Vector2(0.1671,3.052),Vector2(0.0899,3.568),Vector2(-0.0194,3.758),Vector2(-0.1226,3.570),Vector2(-0.2002,3.057),Vector2(-0.2289,2.354)],
	[Vector2(-0.1695,1.640),Vector2(-0.0925,1.125),Vector2(0.0144,0.935),Vector2(0.1215,1.123),Vector2(0.1998,1.637),Vector2(0.2283,2.340),Vector2(0.2002,3.043),Vector2(0.1224,3.559),Vector2(0.0155,3.748),Vector2(-0.0915,3.561),Vector2(-0.1688,3.047),Vector2(-0.1977,2.344)],
	[Vector2(-0.2275,2.340),Vector2(-0.1990,1.637),Vector2(-0.1205,1.123),Vector2(-0.0132,0.935),Vector2(0.0939,1.125),Vector2(0.1710,1.640),Vector2(0.1993,2.344),Vector2(0.1704,3.047),Vector2(0.0929,3.561),Vector2(-0.0142,3.748),Vector2(-0.1213,3.559),Vector2(-0.1994,3.043)],
	[Vector2(-0.1916,2.348),Vector2(-0.1628,1.646),Vector2(-0.0854,1.132),Vector2(0.0190,0.945),Vector2(0.1258,1.135),Vector2(0.2024,1.650),Vector2(0.2301,2.354),Vector2(0.2017,3.057),Vector2(0.1246,3.570),Vector2(0.0175,3.757),Vector2(-0.0867,3.568),Vector2(-0.1635,3.052)],
	[Vector2(-0.1667,2.358),Vector2(-0.1387,1.656),Vector2(-0.0637,1.142),Vector2(0.0402,0.954),Vector2(0.1436,1.144),Vector2(0.2186,1.659),Vector2(0.2457,2.362),Vector2(0.2183,3.065),Vector2(0.1429,3.579),Vector2(0.0392,3.767),Vector2(-0.0647,3.578),Vector2(-0.1392,3.062)],
]
## Inner face of the oval panes of the outside model, as in its Blender source.
const PANE_RADIUS := 5.105
const PANE_HALF := Vector2(.197,1.60)
const PANE_HEIGHT := 2.33
static func ovals() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for window: int in CENTERS.size():
		var outline := PackedVector2Array(CORNERS[window])
		var center := Vector2.ZERO
		for point: Vector2 in outline: center += point/outline.size()
		var glass: Array[Vector3] = []
		for point: Vector2 in outline:
			var pane := ((point-center)/Vector2(.208,1.41)).normalized()*PANE_HALF
			glass.append(STAIR.polar(PANE_RADIUS,deg_to_rad(CENTERS[window])+pane.x,PANE_HEIGHT+pane.y))
		result.append({"degrees":CENTERS[window],"outline":outline,"glass":glass})
	return result

static func build(mesh: RefCounted, radius: float, windows: Array) -> void:
	for window: Dictionary in windows:
		var polygon: PackedVector2Array = window.outline
		var center := Vector2.ZERO
		for point: Vector2 in polygon: center += point
		center /= polygon.size()
		# Overlap the segmented lining edges by 1 cm, avoiding cracks between chord grids.
		var half_width := deg_to_rad(15.15)
		var corners := PackedVector2Array([Vector2(-half_width,.69),Vector2(half_width,.69),Vector2(half_width,4.06),Vector2(-half_width,4.06)])
		var angles: Array[float] = []
		for point: Vector2 in polygon: angles.append((point-center).angle())
		for point: Vector2 in corners: angles.append((point-center).angle())
		for column in range(-6,7):
			for y: float in [.69,4.06]: angles.append((Vector2(deg_to_rad(column*2.5),y)-center).angle())
		angles.sort()
		var inner: Array[Vector3] = []; var outer: Array[Vector3] = []; var glass: Array[Vector3] = []
		for angle: float in angles:
			var direction := Vector2.from_angle(angle)
			var end := center+direction*10
			for n in polygon.size():
				var crossing: Variant = Geometry2D.segment_intersects_segment(center,end,polygon[n],polygon[(n+1)%polygon.size()])
				if crossing == null: continue
				var point: Vector2 = crossing
				var t := polygon[n].distance_to(point)/polygon[n].distance_to(polygon[(n+1)%polygon.size()])
				inner.append(STAIR.polar(radius,deg_to_rad(window.degrees)+point.x,point.y))
				glass.append(Vector3(window.glass[n]).lerp(window.glass[(n+1)%polygon.size()],t))
				break
			for n in corners.size():
				var crossing: Variant = Geometry2D.segment_intersects_segment(center,end,corners[n],corners[(n+1)%corners.size()])
				if crossing == null: continue
				var point: Vector2 = crossing
				outer.append(STAIR.polar(radius,deg_to_rad(window.degrees)+point.x,point.y))
				break
		assert(inner.size()==angles.size() and outer.size()==angles.size())
		for n in inner.size():
			var next := (n+1)%inner.size()
			var normal := -STAIR.outward(deg_to_rad(window.degrees))
			mesh.quad("wall",outer[n],outer[next],inner[next],inner[n],normal)
			# Jambs face the opening, not the room's radial normal. The oval's tapered
			# depth can otherwise turn an oblique jamb away and expose a daylight sliver.
			var opening := STAIR.polar(radius,deg_to_rad(window.degrees)+center.x,center.y)
			var reveal_normal := opening-(inner[n]+inner[next])*.5
			mesh.quad("cream",inner[n],inner[next],glass[next],glass[n],reveal_normal)
