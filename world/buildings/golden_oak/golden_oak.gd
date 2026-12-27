extends Node3D
## Existing Golden Oak exterior, doubled once, with a walk-in library and sleeping loft.
const SHELL := preload("res://world/buildings/golden_oak/shell.gd")
const INTERIOR := preload("res://world/buildings/golden_oak/interior.gd")
const HOME := preload("res://world/buildings/golden_oak/home.gd")
const WINDOWS := preload("res://world/buildings/golden_oak/windows.gd")
const STATIC_MERGE := preload("res://world/buildings/static_mesh_merge.gd")
const TRY := preload("res://world/perf/try_switch.gd")
const ART := preload("res://world/buildings/show_rooms/room_art.gd")
var home: Node3D
var interior: Node3D

static func attach(existing: Node3D) -> Node3D:
	var installed := existing.get_node_or_null("UsableLibrary") as Node3D
	if installed != null: return installed
	var prepared: Dictionary = SHELL.prepare(existing)
	var runtime := load("res://world/buildings/golden_oak/golden_oak.gd").new() as Node3D
	runtime.name = "UsableLibrary"
	runtime.top_level = true
	existing.add_child(runtime)
	runtime.global_transform = prepared.frame
	runtime.interior = INTERIOR.new()
	runtime.interior.name = "LibraryInterior"
	runtime.add_child(runtime.interior)
	runtime.interior.build(prepared.layout)
	# Perf 0.1.0 (geometry): the shell's still pieces (lining, floor, ceiling, window trims,
	# mullions, curtains) as one mesh per look, like the furnishings (interior.gd MERGE_STATIC).
	if INTERIOR.MERGE_STATIC:
		STATIC_MERGE.merge(prepared.frame_node, [], [preload("res://world/buildings/golden_oak/reference_surface.gdshader")], "MergedShell",
			STATIC_MERGE.town_shadow_floor(existing))
	preload("res://world/props/candles/candles.gd").scatter(runtime.interior, "golden_oak")
	_dress(runtime)
	_dress_door(runtime, prepared)
	runtime.home = HOME.new()
	runtime.home.name = "HouseInterior"
	runtime.add_child(runtime.home)
	runtime.home.configure(prepared.layout, runtime.interior, prepared.door)
	if OCCLUDE_ROOM: runtime.add_child(_room_occluder())
	# Doorway plug (perf trial of 2026-11-24, default since 2026-11-25; off for one launch with
	# --try=no_library_door_occluder): see entrance_occluder.gd.
	if OCCLUDE_ROOM and not TRY.off("library_door_occluder"): runtime.add_child(preload("res://world/buildings/golden_oak/entrance_occluder.gd").create(runtime.home, prepared.door, OCCLUDER_RADIUS, OCCLUDER_TOP, OCCLUDER_OPEN))
	existing.set_meta("golden_oak_interior", true)
	return runtime

## What the show's library has and this floor lacked: piles of books, ladder, globe, scroll basket, the carved horse
## head, an owl's perch, two charts and candles.
static func _dress(room: Node3D) -> void:
	if not ResourceLoader.exists(ART.DIR + "golden_oak.res"): return
	ART.piece(room, "golden_oak", Vector3.ZERO, 0., 40., "LibraryDressing")
	ART.grade(room.interior, {"*": {"gentle": 1.0, "soft": 1.0}})
	ART.grade_prop(room.interior, "round-cafe-table")
	for solid: Array in [   # degrees from the door toward +x, distance, size
			[31.5, 4.62, Vector3(.36, .5, .36)], [35.5, 4.34, Vector3(.34, .25, .34)], [26.5, 4.22, Vector3(.5, 1.3, .5)],
			[42.5, 4.36, Vector3(.48, .5, .48)], [124.5, 4.42, Vector3(.6, 1.5, .6)], [68., 4.12, Vector3(.45, 2.6, .3)],
			[216., 4.5, Vector3(.7, .5, .4)], [219.3, 4.81, Vector3(.3, 1.3, .3)]]:
		var turn := deg_to_rad(solid[0] as float)
		ART.block(room, Vector3(sin(turn), 0., cos(turn)) * (solid[1] as float) + Vector3.UP * (solid[2] as Vector3).y * .5, solid[2], turn, "LibrarySolid")

## The entrance as the show has it, on both sides: a warm wooden frame through the whole tunnel and the red leaf with
## yellow hinges and the candle sign. The leaf hangs on the hinge it had.
static func _dress_door(room: Node3D, prepared: Dictionary) -> void:
	if not ResourceLoader.exists(ART.DIR + "golden_oak_leaf_door.res"): return
	# The outer arch and the tunnel share the last 30 cm of both jambs.
	# Let the wood sit just proud of the tunnel, keeping its foot at grade.
	var frame := ART.piece(room, "golden_oak_leaf_frame", Vector3.ZERO, 0., 400., "EntranceFrame")
	frame.scale = Vector3(0.9985, 0.9995, 1.0)
	var leaf := (prepared.door as Node).find_child("OriginalDoorArtwork", true, false) as MeshInstance3D
	if leaf != null: leaf.mesh = load(ART.DIR + "golden_oak_leaf_door.res")
	var outside := (prepared.frame_node as Node).get_node_or_null("ShowEntrance") as MeshInstance3D
	if outside != null: _keep_out(outside.mesh as ArrayMesh)

## Moss of the outside that reached through the round wall (radius 5.01, up to the ceiling) moves back behind it.
static func _keep_out(moss: ArrayMesh) -> void:
	if moss == null or moss.has_meta("behind_wall"): return
	moss.set_meta("behind_wall", true)
	for s: int in moss.get_surface_count():
		if moss.surface_get_format(s) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES: continue
		var points: PackedVector3Array = moss.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		for i: int in points.size():
			var p := points[i]
			if p.y < -.1 or p.y > 8.6: continue
			var far := p.x * p.x + p.z * p.z
			if far > 25.6 or far < 1.: continue
			var out := 5.12 / sqrt(far)
			moss.surface_update_vertex_region(s, i * 12, PackedVector3Array([Vector3(p.x * out, p.y, p.z * out)]).to_byte_array())

## Perf 0.1.0 (geometry): the library's round wall and ceiling as an occluder, like the Hayburger
## room's (2026-10-23). Inside, the town behind the trunk stopped drawing nothing: the bench view
## at the door drew 0.95 M triangles for a 0.1 M-triangle room. Outside, the furnished room (~350
## draws before merging) drew whenever the trunk was in view within 45 m. The occluder sits just
## behind everything in the room (shelf recess backs reach 5.40 m, the lining 5.01 m) and inside
## the bark (5.5 m and more). The entrance sector and both oval windows stay open, cut wider than
## the real openings (window size x1.25 + 0.35 m; entrance -27..31 degrees, full height), so
## nothing visible through them can be culled. The ceiling disc stops inside the real ceiling.
## Room frame metres (the runtime frame). false = no occluder (rollback / A-B).
const OCCLUDE_ROOM := true
const OCCLUDER_RADIUS := 5.45
const OCCLUDER_TOP := 7.30
const OCCLUDER_CEILING_RADIUS := 5.1
## The entrance gap in the room occluder, degrees. Was -27..31 (render budget 2026-12-08): the logged
## door mouth spans -1.52..1.96 m at the 5.45 m occluder, -15.5..19.6 degrees; the gap keeps about
## 0.35 m of margin on each side, so nothing seen through the doorway is culled.
const OCCLUDER_OPEN := Vector2(-19.0, 23.0)

static func _room_occluder() -> OccluderInstance3D:
	var holes: Array[Rect2] = []   # x: angle (radians, 0..TAU), y: height
	for window: Dictionary in WINDOWS.definitions():
		var centre: Vector3 = window.centre
		var angle := fposmod(atan2(centre.x, centre.z), TAU)
		var half := Vector2((float(window.w) * 1.25 + .35) / OCCLUDER_RADIUS, float(window.h) * 1.25 + .35)
		holes.append(Rect2(Vector2(angle, centre.y) - half, half * 2.0))
	var first := deg_to_rad(OCCLUDER_OPEN.y)
	var last := TAU + deg_to_rad(OCCLUDER_OPEN.x)
	var angles: Array[float] = []
	for i in 81: angles.append(lerpf(first, last, i / 80.0))
	var heights: Array[float] = [0.0, OCCLUDER_TOP]
	for hole: Rect2 in holes:
		for edge: float in [hole.position.x, hole.end.x]:
			if edge > first and edge < last: angles.append(edge)
		for edge: float in [hole.position.y, hole.end.y]:
			if edge > 0.0 and edge < OCCLUDER_TOP: heights.append(edge)
	angles.sort(); heights.sort()
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in angles.size() - 1:
		var middle := (angles[i] + angles[i + 1]) * .5
		for j in heights.size() - 1:
			var cell := Vector2(middle, (heights[j] + heights[j + 1]) * .5)
			var open := false
			for hole: Rect2 in holes:
				if hole.has_point(cell): open = true; break
			if open: continue
			var base := vertices.size()
			for corner: Vector2 in [Vector2(angles[i], heights[j]), Vector2(angles[i + 1], heights[j]), Vector2(angles[i + 1], heights[j + 1]), Vector2(angles[i], heights[j + 1])]:
				vertices.append(Vector3(sin(corner.x) * OCCLUDER_RADIUS, corner.y, cos(corner.x) * OCCLUDER_RADIUS))
			indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var centre := vertices.size()
	vertices.append(Vector3(0, OCCLUDER_TOP, 0))
	for i in 49:
		var angle := TAU * i / 48.0
		vertices.append(Vector3(sin(angle) * OCCLUDER_CEILING_RADIUS, OCCLUDER_TOP, cos(angle) * OCCLUDER_CEILING_RADIUS))
		if i > 0: indices.append_array([centre, centre + i, centre + i + 1])
	var shape := ArrayOccluder3D.new()
	shape.set_arrays(vertices, indices)
	var occluder := OccluderInstance3D.new()
	occluder.name = "RoomOccluder"
	occluder.occluder = shape
	return occluder
