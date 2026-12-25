extends RefCounted
## Each socket is the contact tracing of one actual ridge, in Blender metres.
## Plots choose a socket and an independently fired crown. Only the flashing
## follows the roof pitch. The stack still rises vertically from its seat.
const KIT := preload("res://world/interiors/horseville/chimneys.res")

static func install(home: Node3D, frame: Transform3D, lean: RefCounted, paint: ShaderMaterial) -> void:
	var letter := str(home.get_parent().get_meta("building_design"))
	var seed := ("pot:"+str(home.place_id())).sha256_buffer()
	var socket := int(seed[0]%8)
	var style := int(seed[1]%8)
	var position: Array = KIT.get_meta("seats")[letter][socket]
	var seat := Vector3(position[0],position[1],position[2])
	var skew := Basis.IDENTITY
	skew.y.x = lean.slope(seat.y)
	seat.x += lean.offset(seat.y)
	var angle := float(seed[2]%4)*PI*.5+lerpf(-.094,.094,seed[3]/255.)
	var rise := lerpf(.79,1.033,seed.decode_u16(4)/65535.)
	var crown := Basis(Vector3.UP,angle).scaled(Vector3(1.,rise,1.))
	var models: Dictionary = KIT.get_meta("models")
	var boot: Array = models["Socket_%s_%d"%[letter,socket]]
	var pot: Array = models["Stack_%d"%style]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hull := PackedVector3Array()
	for part: Array in [boot,pot]:
		var tx := Transform3D(skew if part==boot else crown,Vector3.ZERO)
		tool.append_from(part[0],0,tx)
		hull.append_array(tx*(part[1] as PackedVector3Array))
	tool.set_material(paint)
	var chimney := StaticBody3D.new()
	chimney.name = "Chimney"
	chimney.collision_mask = 0
	chimney.transform = frame*Transform3D(Basis.IDENTITY,seat)
	var mesh := MeshInstance3D.new()
	mesh.name = "FlashingAndPots"
	mesh.mesh = tool.commit()
	# At 108 m, where they used to go, a stack is still ten pixels tall against the sky. At 700 m it is one and a half.
	mesh.visibility_range_end = 700.
	mesh.visibility_range_end_margin = 40.
	mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	chimney.add_child(mesh)
	var fitted := ConcavePolygonShape3D.new()
	fitted.set_faces(hull)
	fitted.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.name = "RoofContact"
	collider.shape = fitted
	chimney.add_child(collider)
	home.add_child(chimney)
