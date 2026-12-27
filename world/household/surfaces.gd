extends RefCounted
## Distances in the authored room schedule are east, north, up. Native meshes, seat
## transforms and physics all use east, up, south. There is no runtime mesh generation.
const TOUCH := 1 << 27
const SEAT := preload("res://world/life/seat.gd")
const COUCH := preload("res://world/life/couch.gd")
const WALL := 1
const REST := ["bench","chair","cushion","sofa","stool","bed","single"]

static func at(v: Array) -> Vector3:
	return Vector3(v[0],v[2],-v[1])

static func size(v: Array) -> Vector3:
	return Vector3(v[0],v[2],v[1])

static func body(parent: Node3D, label: String, layer := WALL, pose := Transform3D.IDENTITY, supplied:StaticBody3D=null) -> StaticBody3D:
	var node := supplied if supplied!=null else StaticBody3D.new()
	node.name = label
	node.collision_layer = layer
	node.collision_mask = 0
	node.transform = pose
	parent.add_child(node)
	return node

static func box(parent: CollisionObject3D, center: Vector3, extent: Vector3, yaw := 0.) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = extent.abs().max(Vector3.ONE*.006)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.transform = Transform3D(Basis(Vector3.UP,yaw),center)
	parent.add_child(collision)
	return collision

static func shell(home: Node3D, data: Dictionary) -> StaticBody3D:
	# Give Jolt the finished static body once. Adding one shape at a time
	# to an active house rebuilds its compound over and over.
	var solid := StaticBody3D.new()
	for b: Array in data.boxes:
		var tag: String = b[3]
		if tag.contains("@") or tag in ["rest_back","tub","glass"]: continue
		box(solid,at(b[0]),size(b[1]),b[2])
	# One backface-proof Jolt surface covers the plates, quiet ramps and stair turns.
	var vertices := PackedVector3Array()
	for t: Array in data.ramps:
		for i in [0,2,1]: vertices.append(at(t[i]))
	if not vertices.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision=true
		shape.set_faces(vertices)
		var collision := CollisionShape3D.new()
		collision.name = "Footfall"
		collision.shape = shape
		solid.add_child(collision)
	return body(home,"Structure",WALL,Transform3D.IDENTITY,solid)

static func seat_parts(piece: StaticBody3D, spec: Dictionary) -> void:
	var w: float=spec.width
	var d: float=spec.depth
	var high: float=spec.seat
	var k: String=spec.fixture
	piece.collision_layer=WALL
	box(piece,Vector3.UP*high*.5,Vector3(.948*w,high,.944*d))
	if k in ["bed","single"]:
		piece.set_meta("mattress_top",high)
		piece.set_meta("bed_size",Vector3(w,1.14,d))
		piece.set_meta("size",Vector3(w,1.14,d))
		piece.set_meta("ai_label","bed")
		piece.add_to_group("ai_observable")
		var head := body(piece,"SeatUpper")
		box(head,Vector3(0,.622,-d*.5+.062),Vector3(w-.081,.551,.128))
		# The regular bed rest calculates safe bedding lanes from the hit on first use.
		return
	if k in ["chair","sofa"]:
		var back := body(piece,"SeatUpper")
		box(back,Vector3(0,.603,-d*.5+.102),Vector3(w-.044,.487,.158))
	var count:int = int(spec.capacity)
	for i in count:
		var target := SEAT.new()
		target.name="Rest%d"%i
		target.depth=d
		target.rotation.y=PI
		target.position=Vector3(w*((i+.5)/count-.5),high,.047 if k in ["chair","sofa"] else 0.)
		piece.add_child(target)
	if k=="sofa": COUCH.install(piece)

static func joinery(piece: StaticBody3D, o: Dictionary) -> void:
	var kind:String=o.action
	var w:float=o.get("width",.32)
	var h:float=o.get("height",.28)
	match kind:
		"window","door":
			var hinge := -float(o.get("hinge",-1))
			piece.collision_layer=WALL|TOUCH
			box(piece,Vector3(hinge*w*.5,h*.488,0.),Vector3(w-.035,h*.963,.065))
		"shutter":
			box(piece,Vector3(float(o.side)*w*.5,h*.5,.017),Vector3(w,h,.101))
		"drape":
			box(piece,Vector3(-float(o.side)*w*.125,h*.48,.009),Vector3(w*.226,h*.763,.092))
		"lamp","pendant": box(piece,Vector3(.0,-.295,0.),Vector3(.36,.933,.36))
		"stair_drawer": box(piece,Vector3(0,0,.037),Vector3(w,h,.083))
		"picture","towel","pantry","clock":
			box(piece,Vector3(.0,.02,.075),Vector3(w,h,.117))
		"trellis": box(piece,Vector3.UP*.46,Vector3(1.82,1.376,.299))
		"rain_chain":box(piece,Vector3.UP*.237,Vector3(.198,2.04,.197))
		"fruit","herb":box(piece,Vector3.UP*(.104 if kind=="herb" else .0),Vector3(.218,.258,.216))
		"vent":box(piece,Vector3.ZERO,Vector3(.562,.301,.153))
		_: box(piece,Vector3.ZERO,Vector3(.239,.275,.248))

static func fixture(piece: StaticBody3D, spec: Dictionary) -> void:
	var k: String=spec.fixture
	var w:float=spec.width
	var h:float=spec.height
	var d:float=spec.depth
	if k=="bookcase" and spec.has("shelf"):
		# Keep a continuous back and side boards. A solid front here would
		# steal the hand ray and cover the empty spaces between the books.
		piece.collision_layer=WALL
		box(piece,Vector3(0.,h*.5,-d*.5+.016),Vector3(w,.992*h,.032))
		for s in [-1.,1.]:box(piece,Vector3(s*(w*.5-.019),h*.5,0.),Vector3(.038,h,d))
		for row:Array in spec.shelf.levels:
			box(piece,Vector3(.0,float(row[0])-.022,.0),Vector3(w-.041,.036,d-.009))
		box(piece,Vector3(0.,h-.071,0.),Vector3(w+.051,.14,d+.022))
		box(piece,Vector3(0.,.084,0.),Vector3(w,.168,d))
		return
	if k in REST:
		seat_parts(piece,spec)
		return
	if k=="rug":
		box(piece,Vector3.UP*.018,Vector3(w*.857,.016,d*.854))
		return
	if k=="bath" or k=="shower":
		var rim := body(piece,"Rim")
		if k=="shower":
			for s in [-1.,1.]: box(rim,Vector3(s*(w*.5-.039),.835,-d*.12),Vector3(.041,1.62,d*.696))
			box(piece,Vector3(0.,.853,-d*.412),Vector3(w*.938,1.712,.169))
			box(piece,Vector3(0.,.062,.0),Vector3(w*.929,.084,d*.949))
		else:
			for s in [-1.,1.]:
				box(rim,Vector3(0.,.307,d*.436*s),Vector3(w*.745,.456,.097))
				box(rim,Vector3(.401*w*s,.303,.0),Vector3(.13,.457,d*.519))
			box(piece,Vector3(0.,.335,.0),Vector3(w*.889,.494,d*.967))
		return
	piece.collision_layer=WALL|TOUCH
	if spec.action in ["harp","telescope","orrery","pottery","cistern"]:
		var high:= minf(h,.681)
		box(piece,Vector3.UP*high*.5,Vector3(w*.728,high,d*.728))
		if spec.action=="orrery":box(piece,Vector3.UP*.933,Vector3(w*.77,.682,d*.77))
		if spec.action=="harp": box(piece,Vector3.UP*.863,Vector3(1.096,1.644,.173))
		elif spec.action=="telescope":box(piece,Vector3.UP*.889,Vector3(.272,.493,.983))
		elif spec.action=="pottery":box(piece,Vector3.UP*.828,Vector3(.355,.44,.364))
		return
	if spec.has("reading"):
		box(piece,Vector3(.173*w,h+.052,.0),Vector3(.509*w,.141,.728*d))
	elif spec.action=="puzzle":
		box(piece,Vector3.UP*(h+.037),Vector3(.506,.075,.418))
	elif spec.action in ["night_chart","letters","patterns","puzzlebook","journal","music","score","notes","sketch"]:
		box(piece,Vector3(0,h+.051,0),Vector3(.773*w,.141,.728*d))
	elif spec.action in ["lamp_table","prism","ground_lens","optical","glaze","sample","linen_press","dye","seed","cut","baking","wash_brush","pigment","recipe_book"]:
		box(piece,Vector3.UP*(h+.137),Vector3(.87*w,.48 if spec.action=="lamp_table" else .27,.735*d))
	if k=="piano":
		box(piece,Vector3(0,h*.5,-d*.228),Vector3(w*.981,h,d*.542))
		box(piece,Vector3(0,.624,d*.23),Vector3(w*.99,.144,d*.511))
		return
	box(piece,Vector3.UP*h*.5,Vector3(.948*w,h,.944*d))

static func connect_piece(home: Node3D, o: Dictionary, control:StaticBody3D=null) -> StaticBody3D:
	var pose := Transform3D(Basis(Vector3.UP,o.angle),at(o.p))
	var piece := body(home,"Use_"+str(o.group),TOUCH,pose,control)
	piece.set_meta("fixture_id",o.group)
	piece.set_meta("action",o.action)
	if o.action in ["pottery","piano","harp","bath","basin","sink","shower","towel","hob"]:
		piece.add_to_group("household_"+str(o.action))
	if "fixture" in o: fixture(piece,o)
	else: joinery(piece,o)
	return piece

