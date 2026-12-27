extends Node3D
## Attach once to the EXISTING zecorahut_2_01 node. No new hut or moved saved actor.
## All coordinates are metres in its original, +Z-facing RNL frame.
const ASSET := preload("res://world/characters/zecora/source_asset.gd")
const HOME := preload("res://world/buildings/zecora/zecora_home.gd")
const DOOR := preload("res://world/buildings/hinged_door.gd")
const HOUSE := preload("res://world/buildings/house_interior.gd")
const SOURCE_ID := "zecorahut_2_01"
const ART := preload("res://world/buildings/show_rooms/room_art.gd")
const FLOOR := .08
## The round room in the hollow trunk: middle and half widths, in metres. Its walls are drawn in show_rooms/zecora.res.
const MIDDLE := Vector3(-.42, FLOOR, -1.05)
const HALF := Vector2(2.72, 2.66)
## The land rebuild of 6 December raised this end of the forest by forty
## metres. The scenery survey still has the hut in the old hollow, with its
## door under the hill. It now stands on the nearest level shoulder, with the
## door toward the trail. A hut that a mod has put elsewhere stays there.
const OLD_SEAT := Vector3(-33.73, -39.0, 991.58)
const SEAT := Vector3(-54.0, 9.2, 1030.0)
const TURN := PI * 75.0 / 180.0
## The plants that came with it, on the ground at their new places.
const GROVE := {&"ss_everfree_shroom_01_02": 8.56, &"ss_everfree_shroom_01_huge_02": 10.0, &"ss_everfree_plant_02_02": 8.98,
	&"ss_everfree_plant_01_02": 10.24, &"ss_everfree_thorns_01_02": 8.84}
var home: Node3D

static func attach(existing: Node3D) -> Node3D:
	assert(existing != null and str(existing.name) == SOURCE_ID)
	var installed := existing.get_node_or_null("UsableHut")
	if installed != null: return installed
	_seat(existing)
	# Preload the replacement before disabling the source's fifteen filled boxes.
	var shell: PackedScene = ASSET.scene("res://world/buildings/zecora/assets/shell.glb")
	assert(shell != null)
	for collider: CollisionObject3D in existing.find_children("*", "CollisionObject3D", true, false):
		collider.collision_layer = 0
		collider.collision_mask = 0
	for mesh: MeshInstance3D in existing.find_children("*", "MeshInstance3D", true, false):
		mesh.visible = false
	var hut: Node3D = load("res://world/buildings/zecora/zecora_hut.gd").new()
	hut.name = "UsableHut"
	existing.add_child(hut)
	existing.set_meta("zecora_interior", true)
	return hut

static func _seat(hut: Node3D) -> void:
	if not hut.is_inside_tree(): return
	var from := hut.global_position
	if from.distance_to(OLD_SEAT) > 2.0: return
	var turn := Basis(Vector3.UP, TURN)
	var grove := hut.get_parent()
	for id: StringName in GROVE:
		var plant := grove.get_node_or_null(NodePath(id)) as Node3D
		if plant == null: continue
		var to := SEAT + turn * (plant.global_position - from)
		to.y = GROVE[id]
		plant.global_transform = Transform3D(turn * plant.global_basis, to)
	hut.global_transform = Transform3D(turn * hut.global_basis, SEAT)

func _ready() -> void:
	var shell: Node3D = ASSET.scene("res://world/buildings/zecora/assets/shell.glb").instantiate()
	shell.name = "OriginalTreeExterior"; add_child(shell)
	for mesh: MeshInstance3D in shell.find_children("*", "MeshInstance3D", true, false):
		mesh.mesh = _clear_room(mesh)
		var body := StaticBody3D.new(); body.name = "CarvedBarkCollision"; body.collision_mask = 0
		var shape := CollisionShape3D.new()
		var triangles := mesh.mesh.create_trimesh_shape(); triangles.backface_collision = true
		shape.shape = triangles; body.add_child(shape); mesh.add_child(body)
	_round_room()
	# Original knob and leaf share a hinge at the right jamb and swing outwards.
	var door := DOOR.new(); door.name = "FrontDoor"; door.position = Vector3(.69,.08,2.31)
	door.handle = Vector3(-1.47,1.42,.18)
	door.navigation_box = AABB(Vector3(-1.85,0,-.1),Vector3(1.85,2.83,.25))
	ART.piece(door, "zecora_leaf_door", Vector3.ZERO, 0., 90., "SourceDoorLeaf")
	var holder := CollisionShape3D.new(); holder.name = "LeafCollision"; var leaf := BoxShape3D.new(); leaf.size = Vector3(1.85,2.83,.14)
	holder.shape = leaf; holder.position = Vector3(-.925,1.415,0); door.add_child(holder)
	add_child(door)
	home = HOME.new(); home.name = "HouseInterior"; home.scale = Vector3.ONE * 10.0
	home.furnish = false; home.floor_y = FLOOR / 10.0
	home.floors.append(Rect2(-.225,-.335,.37,.485))
	home.floors.append(Rect2(-.1075,.15,.168,.085))
	home.doorway = Vector3(-.0235,FLOOR/10.0,.231)
	home.approach = Vector3(-.0235,FLOOR/10.0,.845)
	home.door_width = .168
	home.set_meta("reserved_for", "zecora")
	var bed := _spot("Bed", "zecora_leaf_bed", Vector3(-1.65,FLOOR,-2.28))
	bed.set_meta("mattress_top", .424)
	bed.set_meta("bed_size", Vector3(1.16,.12,2.06))
	bed.set_meta("side_local", Vector3(1.0,0,0))
	bed.set_meta("house", home); bed.set_meta("slot", "zecora_native_bed")
	_collider(bed,Vector3(0,.212,0),Vector3(1.05,.424,1.96))
	home.bed = bed
	add_child(home)
	home.set_sleepers(["zecora"])
	var kitchen := Node3D.new(); kitchen.name = "Kitchen"; kitchen.position = Vector3(-2.58,FLOOR,.15)
	kitchen.rotation.y = PI*.5; add_child(kitchen)
	kitchen.add_child((load("res://world/props/household/compact-kitchen.scn") as PackedScene).instantiate())
	kitchen.add_to_group("house_furniture"); kitchen.set_meta("kitchen",true); kitchen.set_meta("house",home)
	_collider(kitchen,Vector3(0,.52,0),Vector3(1.28,1.04,.65))
	# The fire, the logs and the stones belong to the kettle's piece; the glowing brew is in the room's own lamp surface.
	var hearth := Node3D.new(); hearth.name = "Hearth"; hearth.position = Vector3(.65,FLOOR,-1.75); add_child(hearth)
	var cauldron := _spot("Cauldron", "zecora_leaf_cauldron", Vector3(.65,FLOOR,-1.75))
	_collider(cauldron,Vector3(0,.39,0),Vector3(.98,.78,.98))
	cauldron.set_meta("activity", "herbal_brewing"); cauldron.set_meta("house", home)
	var light := OmniLight3D.new(); light.name = "HearthGlow"; light.position = Vector3(.65,.55,-1.75)
	light.light_color = Color("ffc986"); light.light_energy = .65; light.omni_range = 6; add_child(light)
	var brew := OmniLight3D.new(); brew.name = "BrewGlow"; brew.position = Vector3(.65,1.05,-1.75)
	brew.light_color = Color("a8ff6e"); brew.light_energy = .5; brew.omni_range = 1.7; brew.shadow_enabled = false; add_child(brew)
	ART.grade(kitchen, {"*": {"soft": 1.0}})
	# Indoor props only (house_interior.gd PROP_RANGE); the hut is 1.3 km from town.
	for prop: Node in [kitchen]:
		HOUSE.limit_range(prop, HOUSE.PROP_RANGE, true)

## The old bark dips into the round room at a few places. Its points there move out, just behind the new wall.
const CURVE := [Vector2(0, .935), Vector2(.22, .975), Vector2(.7, .998), Vector2(1.7, 1.), Vector2(2.3, .975), Vector2(2.8, .925),
	Vector2(3.3, .83), Vector2(3.7, .69), Vector2(4., .5), Vector2(4.2, .27)]

func _clear_room(view: MeshInstance3D) -> ArrayMesh:
	var frame := view.transform
	var up := view.get_parent()
	while up is Node3D and up != self:
		frame = (up as Node3D).transform * frame
		up = up.get_parent()
	var back := frame.affine_inverse()
	var out := ArrayMesh.new()
	for s: int in view.mesh.get_surface_count():
		var arrays := view.mesh.surface_get_arrays(s)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i: int in points.size():
			var p := frame * points[i]
			var high := p.y - FLOOR
			if high < .03 or high > 4.2: continue
			var part := 1.
			for k: int in CURVE.size() - 1:
				if high <= CURVE[k + 1].x:
					part = remap(high, CURVE[k].x, CURVE[k + 1].x, CURVE[k].y, CURVE[k + 1].y)
					break
			var flat := Vector2(p.x - MIDDLE.x, p.z - MIDDLE.z)
			var far := flat.length()
			if far < .3: continue
			var wall := part * pow(pow(absf(flat.x) / far / HALF.x, 3.) + pow(absf(flat.y) / far / HALF.y, 3.), -1. / 3.)
			if far >= wall: continue
			flat *= wall * 1.03 / far
			points[i] = back * Vector3(MIDDLE.x + flat.x, p.y, MIDDLE.z + flat.y)
		arrays[Mesh.ARRAY_VERTEX] = points
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(s, view.get_active_material(s))
	return out

func _collider(parent: Node3D, at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new(); body.collision_mask = 0
	var shape := CollisionShape3D.new(); var box := BoxShape3D.new(); box.size = size
	shape.position = at; shape.shape = box; body.add_child(shape); parent.add_child(body)

func _spot(label_text: String, art: String, at: Vector3) -> Node3D:
	var spot := Node3D.new(); spot.name = label_text; spot.position = at; add_child(spot)
	ART.piece(spot, art, Vector3.ZERO, 0., 40., "Art")
	spot.add_to_group("house_furniture")
	return spot

func _round_room() -> void:
	ART.piece(self, "zecora", Vector3.ZERO, 0., 60., "RoundRoom")
	ART.block(self, Vector3(-.425,.01,-1.05), Vector3(6.2,.14,6.0), 0., "RoomFloor")
	ART.block(self, Vector3(-.235,.02,5.0), Vector3(1.68,.12,7.0), 0., "EntryDeck")
	var deck := MeshInstance3D.new(); deck.name = "EntryDeckBoards"; deck.position = Vector3(-.235,.02,5.1)
	var plank := BoxMesh.new(); plank.size = Vector3(1.68,.12,5.6); deck.mesh = plank
	var wood := StandardMaterial3D.new(); wood.albedo_color = Color("c4935c"); wood.roughness = 1.0; wood.metallic_specular = 0.; deck.material_override = wood
	add_child(deck)
	ART.block(self, Vector3(-.42,4.4,-1.05), Vector3(4.6,.3,4.6), 0., "RoomCeiling")
	# Eighteen straight blocks follow the drawn wall; the two at the door stay out.
	for i in 18:
		var turn := TAU * (i + .5) / 18.
		var at := _wall(turn, .16)
		if at.z > 1.1 and absf(at.x + .235) < 1.1: continue
		var a := _wall(turn - PI / 18., .16); var b := _wall(turn + PI / 18., .16)
		var along := b - a
		ART.block(self, Vector3(at.x, 1.7, at.z), Vector3(along.length() + .1, 3.4, .3), atan2(-along.z, along.x), "RoomWall%d" % i)
	for side: Array in [[-1.45, .75], [.98, .75]]:
		ART.block(self, Vector3(side[0], 1.45, 1.86), Vector3(side[1], 2.9, .8), 0., "DoorSide")
	# Stumps with the blue jug and the book, and the pots along the wall.
	for solid: Array in [[Vector3(1.74,.37,-.62), Vector3(.52,.74,.52)], [Vector3(1.52,.38,.62), Vector3(.60,.76,.60)],
			[Vector3(-1.62,.26,1.18), Vector3(.36,.52,.36)], [Vector3(-.38,.28,-3.12), Vector3(.5,.5,.5)]]:
		ART.block(self, solid[0], solid[1], 0., "RoomPiece")
	# The sun stops at the trunk.
	var shade := MeshInstance3D.new(); shade.name = "TrunkShade"
	var trunk := CylinderMesh.new(); trunk.top_radius = 2.3; trunk.bottom_radius = 3.0; trunk.height = 4.4; trunk.radial_segments = 12; trunk.rings = 1
	shade.mesh = trunk; shade.position = Vector3(-.42, 2.2, -1.05); shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(shade)

## A point of the drawn wall. 0 = toward the door.
func _wall(turn: float, out: float) -> Vector3:
	var r := pow(pow(absf(sin(turn)) / HALF.x, 3.) + pow(absf(cos(turn)) / HALF.y, 3.), -1. / 3.) + out
	return MIDDLE + Vector3(sin(turn), 0, cos(turn)) * r
