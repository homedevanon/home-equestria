extends "res://world/characters/background/background_tail_physics.gd"
## Some cut styles arch far off the six spring bones. Project their weighted
## underside against the same ground planes, with the existing bend limits.
## Keep spring integration native. The body contact pass stays off.
var _reach := PackedFloat32Array()
var _no_body: Array[Dictionary] = []

func _init() -> void:
	_project_limits = true

func _prepare_skin_kernel(samples: Array) -> void:
	super._prepare_skin_kernel(samples)
	_reach.resize(bones.size()+1)
	_reach.fill(0.)
	for contact: Array in samples:
		for item: Array in contact:
			var index := int(item[0])+1
			var offset: Vector3 = item[1]
			_reach[index] = maxf(_reach[index],offset.length())

func _contacts_native(pose: Array[Transform3D],mount: Transform3D,anchor: Vector3) -> void:
	# The native floor approximation tests a constant radius around
	# the chain. Request the weighted projection even with native springs.
	_contacts(pose,mount,anchor)

func _above_ground(frames: Array[Transform3D]) -> bool:
	# On one plane, every linear blend of points above it is also above it.
	# At steps, use the original per-segment floor selection.
	var normal:=Vector3.ZERO
	var height:float=0.
	for plane:Dictionary in _floor_planes:
		if plane.is_empty():continue
		var n:Vector3=plane.normal
		var h:=n.dot(plane.position)
		if normal==Vector3.ZERO:
			normal=n
			height=h
		elif n!=normal or absf(h-height)>.00001:return false
	if normal==Vector3.ZERO:return true
	for index in _reach.size():
		var frame:Transform3D=_contact_mount if index==0 else frames[index-1]
		var extent:=_reach[index]*(frame.basis.transposed()*normal).length()
		if frame.origin.dot(normal)-extent<=height+SKIN_MARGIN+.0001:return false
	return true

func _deepest(frames:Array[Transform3D],anchor:Vector3) -> Dictionary:
	var kernel:=_skin_kernel()
	if kernel==null or kernel.contacts.is_empty():return super._deepest(frames,anchor)
	if _above_ground(frames):return {}
	return kernel.deepest(frames,_contact_mount,anchor,_floor_planes,_no_body,SKIN_MARGIN)
