extends Node
## Show look (v0.5.1): the outsides of the special buildings of Horseville whose scenes keep their rooms, doors,
## floors and collision. The older outside is taken out of sight and the show model hangs in its place as "Exterior".
## Started by world/performance/town_scenery_lod.gd before it collects its shells, so the far view treats both alike.
const HALL_INSIDE := preload("res://world/look/landmark_inside.gdshader")
const ROOM_INSIDE := preload("res://world/look/landmark_room.gdshader")
const HALL := "res://world/buildings/town_hall/show_shell"
const BARN := "res://world/buildings/barn/show_shell.res"
const BURGER := "res://world/buildings/hayburger/show_shell"
const COTTAGE := "res://world/buildings/flustershy/show_shell"
const LEAVES := preload("res://world/look/landmark_leaves.gdshader")
const PUB := "res://world/buildings/public_house/show_dress.res"
const ART := preload("res://world/buildings/show_rooms/room_art.gd")
const DYE := preload("res://world/look/landmark_dye.gdshader")
const CART := "res://world/props/apple_cart/show_"
const STATION := "res://world/props/rnl/rnl_ponyville_trainstation/mesh_0"
const CLOCK := Vector3(-0.05, 7.92, 3.7) # middle of the station clock in the space of its model
const ROOM_FAR := 130.0 # metres: beyond this the rooms behind the new outsides are not drawn
const WAIT := 120 # looks, half a second apart, for a place that is built later
var _open: Array[Callable] = [_hall, _barn, _burger, _burger_frames, _cottage, _spa, _pub, _station_clock]
var _looks := 0
var _timer := 0.0
var _doors: Array[Dictionary] = []
var _hands: Array[Node3D] = []
var _wagon: Node3D

static func attach(town: Node) -> void:
	if town == null or town.has_node("LandmarkLook"): return
	var look := new(); look.name = "LandmarkLook"
	town.add_child(look)

func _ready() -> void:
	_dress()

func _process(delta: float) -> void:
	for door: Dictionary in _doors: _swing(door, delta)
	_timer += delta
	if _timer < 0.5: return
	_timer = 0.0
	_looks += 1
	if not _open.is_empty():
		_dress()
		if _looks > WAIT: _open.clear()
	if _looks % 4 == 0: # these are built, and may be built again, while the town runs
		_carts()
		_turn_hands()
	_ask_doors()

func _dress() -> void:
	var later: Array[Callable] = []
	for site: Callable in _open:
		if not site.call(): later.append(site)
	_open = later

## The new outside in the space of `where`.
static func _put(where: Node3D, path: String, title := "Exterior", at := Transform3D.IDENTITY) -> MeshInstance3D:
	if not ResourceLoader.exists(path): return null
	var view := MeshInstance3D.new(); view.name = title
	view.mesh = load(path); view.transform = at
	where.add_child(view)
	return view

static func _within(node: Node3D, root: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var step: Node = node
	while step != root and step is Node3D:
		t = (step as Node3D).transform * t; step = step.get_parent()
	return t

static func _hide(root: Node, title: String) -> void:
	var node := root.find_child(title, true, false) as Node3D
	if node != null: node.visible = false

static func _tone(root: Node, title: String, colour: Color) -> void:
	var view := root.find_child(title, true, false) as MeshInstance3D
	if view == null: return
	var paint := StandardMaterial3D.new(); paint.albedo_color = colour; paint.roughness = 1.0; paint.metallic_specular = 0.0
	view.material_override = paint

## Older outside and room in one mesh: keep what lies between low and high (in the space of `root`).
static func _room_only(view: MeshInstance3D, root: Node3D, low: Vector3, high: Vector3) -> void:
	var place := _within(view, root)
	for s: int in view.mesh.get_surface_count():
		var old := view.get_active_material(s)
		var paint := ShaderMaterial.new(); paint.shader = ROOM_INSIDE
		paint.set_shader_parameter("to_room", place)
		paint.set_shader_parameter("low", low); paint.set_shader_parameter("high", high)
		if old is BaseMaterial3D:
			var flat := old as BaseMaterial3D
			if flat.albedo_texture != null: paint.set_shader_parameter("picture", flat.albedo_texture)
			paint.set_shader_parameter("tint", flat.albedo_color)
			paint.set_shader_parameter("uv_size", flat.uv1_scale); paint.set_shader_parameter("uv_shift", flat.uv1_offset)
			paint.set_shader_parameter("painted", 1.0 if flat.vertex_color_use_as_albedo else 0.0)
		view.set_surface_override_material(s, paint)
	view.visibility_range_end = ROOM_FAR

## The mesh of `view` without the triangles that reach into `gone` (its own space).
static func _without(view: MeshInstance3D, gone: AABB) -> void:
	if view.mesh == null or view.mesh.get_surface_count() != 1: return
	var paint := view.get_active_material(0)
	var arrays := view.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_INDEX] == null: return
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var out := PackedByteArray(); out.resize(points.size())
	for i: int in points.size():
		if gone.has_point(points[i]): out[i] = 1
	var kept := PackedInt32Array()
	for i: int in range(0, index.size() - 2, 3):
		if out[index[i]] + out[index[i + 1]] + out[index[i + 2]] > 0: continue
		kept.append(index[i]); kept.append(index[i + 1]); kept.append(index[i + 2])
	if kept.is_empty() or kept.size() == index.size(): return
	arrays[Mesh.ARRAY_INDEX] = kept
	var maker := ImporterMesh.new()
	maker.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, paint)
	maker.generate_lods(60.0, 25.0, [])
	view.mesh = maker.get_mesh()

func _hall() -> bool:
	var hall := get_parent().get_node_or_null("town_hall") as Node3D
	if hall == null: return false
	var shell := hall.get_node_or_null("Shell") as MeshInstance3D
	if shell == null or shell.mesh == null or hall.has_node("Exterior"): return true
	var wall := _put(hall, HALL + ".res")
	if wall == null: return true
	preload("res://world/look/glazing/leadwork.gd").bind(wall)
	# Transfer a little light to the bars only on this rose window. Other
	# lanterns and painted interiors share the original emissive material.
	if wall.has_meta(&"leadwork_finish") and wall.mesh.get_surface_count() > 1:
		var glass := wall.get_active_material(1) as ShaderMaterial
		if glass and glass.shader and "pane_rolloff" in glass.shader.code:
			var panes := glass.duplicate() as ShaderMaterial
			panes.set_shader_parameter(&"pane_rolloff", .34)
			wall.set_surface_override_material(1, panes)
	var metres := Transform3D(Basis.from_scale(Vector3.ONE * 26.0), Vector3(-0.013, 0.0, 0.74)) * _within(shell, hall)
	for s: int in shell.mesh.get_surface_count():
		var old := shell.get_active_material(s) as ShaderMaterial
		var paint := ShaderMaterial.new(); paint.shader = HALL_INSIDE
		paint.set_shader_parameter("to_metres", metres)
		if old != null and old.get_shader_parameter("source_layers") != null:
			paint.set_shader_parameter("source_layers", old.get_shader_parameter("source_layers"))
		else: paint.set_shader_parameter("rooms", Vector4(0, 0, 0, -99)) # the older panes: the new outside has its own
		shell.set_surface_override_material(s, paint)
	shell.visibility_range_end = ROOM_FAR
	for side: float in [-1.0, 1.0]:
		var hinge := Node3D.new(); hinge.name = "HallDoorLeft" if side < 0.0 else "HallDoorRight"
		hinge.position = Vector3(side * 0.95, 0.0, 5.40 - 0.74) / 26.0 + Vector3(0.0005, 0, 0)
		hall.add_child(hinge)
		_put(hinge, HALL + ("_leaf_hall_door_left.res" if side < 0.0 else "_leaf_hall_door_right.res"), "Leaf", Transform3D(Basis.IDENTITY, -hinge.position))
		_doors.append({"hinge": hinge, "side": side, "at": hall, "point": Vector3(0, 2.0, 4.9) / 26.0, "goal": 0.0, "now": 0.0})
		# The back door opens out on the deck; indoors a curtain hangs in it.
		var rear := Node3D.new(); rear.name = "HallBackLeft" if side < 0.0 else "HallBackRight"
		rear.position = Vector3(side * 0.95, 0.0, -5.40 - 0.74) / 26.0 + Vector3(0.0005, 0, 0)
		hall.add_child(rear)
		if _put(rear, HALL + ("_leaf_back_door_left.res" if side < 0.0 else "_leaf_back_door_right.res"), "Leaf", Transform3D(Basis.IDENTITY, -rear.position)) != null:
			_doors.append({"hinge": rear, "side": side, "at": hall, "point": Vector3(0, 2.0, -6.4) / 26.0, "goal": 0.0, "now": 0.0})
	return true

func _barn() -> bool:
	var scenery := get_parent().get_node_or_null("RNLScenery")
	if scenery == null: return false
	var body := scenery.find_child("BarnShellCollision", true, false)
	if body == null: return false
	var barn := body.get_parent() as Node3D
	var shell := barn.get_node_or_null("Exterior") as MeshInstance3D
	if shell == null or not ResourceLoader.exists(BARN): return true
	for s: int in shell.get_surface_override_material_count(): shell.set_surface_override_material(s, null)
	shell.material_override = null
	shell.mesh = load(BARN)
	_hide(barn, "OriginalDoorsSlidOpen")
	_tone(barn, "BarnApproach", Color("e3cba2"))
	return true

func _burger() -> bool:
	var burger := get_parent().get_node_or_null("Hayburger") as Node3D
	if burger == null: return false
	var building := burger.get("building") as Node3D
	var front := burger.get("front") as Node3D
	if building == null or front == null or not building.has_meta(&"hayburger_shell_prepared"): return false
	if building.has_node("Exterior"): return true
	if _put(building, BURGER + ".res") == null: return true
	var state: Dictionary = building.get_meta(&"hayburger_shell_prepared")
	for part: Variant in [state.get("view"), state.get("surround")]:
		if part is MeshInstance3D: (part as MeshInstance3D).visible = false
	_hide(burger, "OutsideTrim")
	# The two leaves keep their hinges, grips and collision; the shop sign hangs on the right one.
	for door: Variant in front.get("doors"):
		var leaf := door as Node3D
		var art := leaf.get_node_or_null("OriginalDoorArtwork") as Node3D
		var jamb := leaf.get_parent() as Node3D
		var side := "left" if leaf.name == &"LeftDoor" else "right"
		if _put(leaf, BURGER + "_leaf_burger_" + side + ".res", "ShowLeaf", jamb.transform.affine_inverse()) != null and art != null: art.visible = false
	# The hours hang on the post beside the door.
	_tone(front, "OpeningHoursBoard", Color("a8506a"))
	for title: String in ["OpeningHoursBoard", "OpeningHours"]:
		var note := front.find_child(title, true, false) as Node3D
		if note != null: note.scale = Vector3.ONE * 0.72; note.position.z -= 0.10
	return true

func _cottage() -> bool:
	var scenery := get_parent().get_node_or_null("RNLScenery")
	if scenery == null: return false
	var room := scenery.find_child("UsableCottage", true, false) as Node3D
	if room == null or not ResourceLoader.exists(COTTAGE + ".res"): return false
	var site := room.get_parent() as Node3D
	if site.has_node("Exterior"): return true
	for old: Node in site.find_children("*", "MeshInstance3D", true, false):
		var view := old as MeshInstance3D
		if room.is_ancestor_of(view) or view.mesh == null or view.mesh.get_surface_count() < 10: continue
		view.visible = false
	_put(site, COTTAGE + ".res")
	# The leaves are one-sided, or they would hang as sheets in the room below.
	var roof := _put(site, COTTAGE + "_leaf_cottage_roof.res", "ExteriorLeaves")
	if roof != null:
		var paint := ShaderMaterial.new(); paint.shader = LEAVES
		roof.material_override = paint
	var door := room.find_child("FrontDoor", true, false) as Node3D
	if door == null: return true
	var frame := door.get_parent() as Node3D
	if _put(door, COTTAGE + "_leaf_cottage_door.res", "ShowLeaf", (frame.transform * door.transform).affine_inverse()) != null:
		for title: String in ["OriginalDoorArtwork", "InsideArtwork"]: _hide(door, title)
	return true

## The frames of the big street windows were black-brown.
func _burger_frames() -> bool:
	var burger := get_parent().get_node_or_null("Hayburger")
	if burger == null: return false
	var windows := burger.find_child("StreetWindows", true, false)
	if windows == null or windows.get_child_count() == 0: return false
	var paint := StandardMaterial3D.new(); paint.albedo_color = Color("e2809f"); paint.roughness = 1.0; paint.metallic_specular = 0.0
	for part: Node in windows.find_children("*", "MeshInstance3D", true, false):
		var view := part as MeshInstance3D
		if view.mesh == null or view.mesh is BoxMesh: continue # the box is a clear pane
		var old := view.get_active_material(0)
		var clear := str(windows.get_path_to(view)).contains("Glass")
		if old is BaseMaterial3D: clear = clear or (old as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
		elif old is ShaderMaterial and (old as ShaderMaterial).shader != null: clear = clear or (old as ShaderMaterial).shader.code.contains("ALPHA")
		if not clear: view.material_override = paint
	return true

## The pub keeps its body; the straw roofs and the roses on its back wall are new.
func _pub() -> bool:
	var pub := get_parent().get_node_or_null("PublicHouse") as Node3D
	if pub == null: return false
	if pub.has_node("Exterior") or _put(pub, PUB) == null: return true
	_hide(pub, "Roof")
	# The older porch gable ran back through the room's ceiling; the new straw roof covers its place.
	var street := pub.find_child("Street", true, false) as MeshInstance3D
	if street != null: _without(street, AABB(Vector3(-6.0, 3.9, -8.0), Vector3(12.0, 6.0, 14.95)))
	# Its own paint pot: petrol becomes aqua, oxblood becomes rosewood. The timber framing stays dark.
	for title: String in ["Street", "Shell", "Trimming", "OriginalDoorArtwork"]:
		var view := pub.find_child(title, true, false) as MeshInstance3D
		var old := view.get_active_material(0) as ShaderMaterial if view != null and view.mesh != null else null
		var pots: Variant = old.get_shader_parameter("pigments") if old != null else null
		if not pots is PackedVector4Array: continue
		var colours: PackedVector4Array = (pots as PackedVector4Array).duplicate()
		for i: int in colours.size():
			if i in ART.TIMBER: continue
			var c := Color(colours[i].x, colours[i].y, colours[i].z).linear_to_srgb()
			if c.v > 0.68 or c.s < 0.2: continue
			var cool := c.b > c.r
			c = Color.from_hsv(c.h, c.s * (0.62 if cool else 0.78), lerpf(0.70, 0.78, c.v)).srgb_to_linear()
			colours[i] = Vector4(c.r, c.g, c.b, colours[i].w)
		var paint := old.duplicate() as ShaderMaterial
		paint.set_shader_parameter("pigments", colours)
		for s: int in view.mesh.get_surface_count(): view.set_surface_override_material(s, paint)
	return true

## The spa has the outline of the show, only its roof was purple: slate blue checks and a navy cloth edge.
func _spa() -> bool:
	var venue := get_parent().find_child("SpaVenue", true, false) as Node3D
	var shell := venue.get_node_or_null("SpaShell") if venue != null else null
	if shell == null: return false
	for node: Node in shell.find_children("*", "MeshInstance3D", true, false):
		var view := node as MeshInstance3D
		if view.mesh == null: continue
		for s: int in view.mesh.get_surface_count():
			var old := view.get_active_material(s) as BaseMaterial3D
			if old == null or old.albedo_texture == null or not old.resource_name in ["rnl_spa1", "rnl_spa2", "rnl_spa7"]: continue
			var paint := ShaderMaterial.new(); paint.shader = DYE
			var cloth := old.resource_name != "rnl_spa1"
			paint.set_shader_parameter("picture", old.albedo_texture)
			paint.set_shader_parameter("deep", Color("56659c") if cloth else Color("5f97bd"))
			paint.set_shader_parameter("light", Color("8792cc") if cloth else Color("93c9dd"))
			view.set_surface_override_material(s, paint)
	return true

## The apple wagon of the farmyard, whole and with its broken wheel, and the spare wheel (world/mechanics/wagon_wheel).
func _carts() -> void:
	if not is_instance_valid(_wagon):
		var scenery := get_parent().get_node_or_null("RNLScenery")
		_wagon = scenery.find_child("appleacres_wagon_01", true, false) as Node3D if scenery != null else null
		if _wagon == null: return
	for kind: String in ["AppleCart", "BrokenAppleCart"]:
		var body := _wagon.get_node_or_null(kind + "/RnlAppleacresWagon") as Node3D
		if body == null or body.has_node("Exterior"): continue
		var old := body.find_child("Mesh1", true, false) as MeshInstance3D
		var load_ := body.find_child("Apple_Mound", true, false) as MeshInstance3D
		var view := _put(body, CART + ("wagon.res" if kind == "AppleCart" else "wagon_broken.res"))
		var heap := _put(body, CART + "wagon_leaf_show_apples.res", "ExteriorApples")
		if view == null or old == null: continue
		for part: MeshInstance3D in [view, heap]:
			if part == null: continue
			part.visibility_range_end = old.visibility_range_end
			part.visibility_range_end_margin = old.visibility_range_end_margin
			part.visibility_range_fade_mode = old.visibility_range_fade_mode
		old.visible = false
		if load_ != null and heap != null: load_.visible = false
	for spare: Node in get_tree().get_nodes_in_group("grab_providers"):
		var wheel := spare.get_node_or_null("CartWheel") as Node3D
		if wheel == null or wheel.has_node("Exterior"): continue
		var views := wheel.find_children("*", "MeshInstance3D", true, false)
		if _put(wheel, CART + "wagon_leaf_cart_wheel.res", "Exterior", Transform3D(Basis.IDENTITY, Vector3(-4.0, 0.0, 0.0))) == null: continue
		for view: Node in views: (view as MeshInstance3D).visible = false

## The round clock of the station goes with the time of the world.
func _station_clock() -> bool:
	var scenery := get_parent().get_node_or_null("RNLScenery")
	var station := scenery.find_child("trainstation_01", true, false) as Node3D if scenery != null else null
	if station == null: return false
	if station.has_node("HourHand"): return true
	for kind: String in ["Hour", "Minute"]:
		var hand := Node3D.new(); hand.name = kind + "Hand"; hand.position = CLOCK
		station.add_child(hand)
		var leaf := _put(hand, STATION + "_leaf_clock_" + kind.to_lower() + ".res", "Leaf", Transform3D(Basis.IDENTITY, -CLOCK))
		if leaf != null: leaf.visibility_range_end = 160.0
		_hands.append(hand)
	_turn_hands()
	return true

func _turn_hands() -> void:
	if _hands.is_empty(): return
	var clock := get_node_or_null("/root/TimeOfDay")
	var hour := float(clock.get("hours")) if clock != null else 12.0
	for i: int in _hands.size():
		if is_instance_valid(_hands[i]): _hands[i].rotation.z = -TAU * (fposmod(hour, 12.0) / 12.0 if i == 0 else fposmod(hour, 1.0))

## Show doors without a body: they stand shut and swing in for whoever comes near.
func _ask_doors() -> void:
	if _doors.is_empty(): return
	var camera := preload("res://world/player_view.gd").camera(self)
	for door: Dictionary in _doors:
		if not is_instance_valid(door.at): continue
		var point: Vector3 = (door.at as Node3D).global_transform * (door.point as Vector3)
		var near := camera != null and camera.global_position.distance_squared_to(point) < 20.0
		if not near and camera != null and camera.global_position.distance_squared_to(point) < 3600.0:
			for pony: Node in get_tree().get_nodes_in_group("sim_ponies"):
				if pony is Node3D and (pony as Node3D).global_position.distance_squared_to(point) < 9.0: near = true; break
		door.goal = 1.0 if near else 0.0

func _swing(door: Dictionary, delta: float) -> void:
	if is_equal_approx(door.now, door.goal) or not is_instance_valid(door.hinge): return
	door.now = move_toward(door.now, door.goal, delta * 1.6)
	var turn := smoothstep(0.0, 1.0, float(door.now)) * PI * 0.47
	(door.hinge as Node3D).rotation.y = turn * -float(door.side)
