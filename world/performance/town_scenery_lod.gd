extends Node
## The town's authored scenery already has ranges. A number of additions made
## when opening shops, homes and vehicles had none, leaving their contents
## visible from the mountain even after the exterior had gone.
const PLAYER_VIEW := preload("res://world/player_view.gd")
const RANGES := preload("res://world/performance/scenery_ranges.gd")
const OWN_END := RANGES.OWN_END
const SITE_ROOTS := [&"town_hall", &"sugarcube_corner", &"RNLScenery", &"OutdoorProps",
	&"Hayburger", &"TrixieWagon", &"PlazaGameTable", &"TownHallChest", &"PaintingStation"]
const SHELLS := RANGES.SHELLS
const SCHOOL := "RNLScenery/South/School/schoolhouse_01"
var _shells: Dictionary = {}
var _landmarks: Array[MeshInstance3D] = []
var _eye := Vector3.INF

static func attach(town: Node) -> void:
	if town.has_node("TownSceneryLOD"): return
	preload("res://world/look/landmarks.gd").attach(town) # the show's outsides (v0.5.1), before the shells are collected
	var helper := new()
	helper.name = "TownSceneryLOD"
	town.add_child(helper)

func _ready() -> void:
	# Run once after deferred shop assembly and the render budget's flowerbed merge.
	_collect.call_deferred()

func _collect() -> void:
	if not is_inside_tree(): return
	var town := get_parent()
	if not preload("res://world/perf/try_switch.gd").off("town_fittings"):
		_batch_table(town.get_node_or_null("PlazaGameTable/GameTable"))
	for branch in town.get_children():
		if branch.name in SITE_ROOTS: _scan(branch, branch.name)
		elif branch.name.begins_with("MergedFlowerbeds") and branch is MeshInstance3D:
			# One bounds centre serves the entire town's boxes.
			RANGES._limit(branch, 160.0 + branch.get_aabb().size.length() * 0.5)
	_reach_kit(town)
	# Only follow the branches which rebuild after setup. In particular, never
	# walk houses, residents, or a new scene-wide list on a camera update.
	var school := town.get_node_or_null(SCHOOL)
	if school != null: school.child_entered_tree.connect(_school_child)
	var board := town.get_node_or_null("PlazaGameTable/GameTable/Board/Pieces")
	if board != null: board.child_entered_tree.connect(_chess_piece)
	var farm := town.get_node_or_null("SweetAppleAcresDressing")
	if farm != null and farm.has_signal("orchard_ready"): farm.connect("orchard_ready", _farm_ranges)
	var quality := get_node_or_null("/root/Quality")
	if quality != null:
		quality.preset_changed.connect(_quality_changed, CONNECT_DEFERRED)
		_quality_changed(int(quality.preset))
	else:
		_farm_ranges()
	_process(0.0)

## The garden kit draws each kind of flower, fence or barrel in squares of 48 m, and the engine measures a draw's range to
## the middle of its square. So a daisy meant to stay until 45 m went 14 m from the player, and mailboxes at 60 instead of
## 90. Count from the farthest piece, and let the square fade instead of cutting it off. Only the kit's plain groups have
## this margin; the leaf bushes hand over from one level to the next and already count their reach.
static func _reach_kit(town: Node) -> void:
	for kit: Node in town.get_children():
		var code := kit.get_script() as Script
		if code == null or code.resource_path.get_file() != "kit_dressing.gd": continue
		for child: Node in kit.get_children():
			var group := child as MultiMeshInstance3D
			if group == null or group.multimesh == null or group.multimesh.mesh == null or group.has_meta(&"kit_reach"): continue
			if group.visibility_range_begin > 0.0 or group.visibility_range_end <= 0.0 or not is_equal_approx(group.visibility_range_end_margin, 8.0): continue
			var middle := group.get_aabb().get_center()
			var piece := group.multimesh.mesh.get_aabb().get_center()
			var reach := 0.0
			for i in group.multimesh.instance_count:
				reach = maxf(reach, (group.multimesh.get_instance_transform(i) * piece).distance_to(middle))
			group.set_meta(&"kit_reach", reach)
			group.visibility_range_end += reach
			group.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if group.has_meta(OWN_END) and float(group.get_meta(OWN_END)) > 0.0: group.set_meta(OWN_END, group.visibility_range_end)

## The initial board is only a display. Starting or resuming a game calls
## show_position(), which replaces every child of Pieces, including these
## two draws. In play each piece has its original picker, animation and VR grip.
static func _batch_table(table: Node) -> void:
	if table == null or not table.has_method(&"show_position"): return
	const MERGE := preload("res://world/buildings/static_mesh_merge.gd")
	var tray := table.get_node_or_null("CheckersBox") as Node3D
	if tray: MERGE.merge(tray, [], [], "CheckerTray")
	# Thirty-two tiny rank/file letters otherwise cost a draw each even
	# across the plaza. At 40 m a 14 mm letter is below one pixel at 4K.
	var board := table.get_node_or_null("Board")
	if board:
		for label in board.get_children():
			if label is Label3D and label.text.length() == 1 and label.pixel_size * label.font_size <= 0.015:
				RANGES._limit(label, 40.0)
	var pieces := table.get_node_or_null("Board/Pieces") as Node3D
	if not pieces or table.get("session") != null or pieces.get_child_count() != 32: return
	for child in pieces.get_children():
		if not child is MeshInstance3D or not child.has_meta(&"height") or child.is_queued_for_deletion(): return
	MERGE.merge(pieces, [], [], "WaitingChess", 0.0, &"height")


func _school_child(child: Node) -> void:
	if child.name == &"SchoolInterior": _scan.call_deferred(child, &"RNLScenery")

func _chess_piece(child: Node) -> void:
	if child is MeshInstance3D: RANGES._limit(child, 48.0 if RANGES.detail_ranges else 120.0)

## On High and Ultra keep two distinctive silhouettes across the valley.
## Only the exterior meshes get the extra distance. Apply the effective cap
## now too, since FarLandscape can run before us on a preset change.
func _quality_changed(preset: int) -> void:
	if not is_inside_tree(): return
	var quality := get_node_or_null("/root/Quality")
	if quality == null: return
	var reach := 3000.0 if preset >= 3 else 1400.0
	var cap := float(quality.get_value("draw_distance", reach))
	for shell in _landmarks:
		if not is_instance_valid(shell): continue
		if shell.has_meta(OWN_END): shell.set_meta(OWN_END, reach)
		shell.visibility_range_end = minf(reach, cap)
	_farm_ranges(preset)

func _farm_ranges(preset := -1) -> void:
	if not is_inside_tree(): return
	var farm := get_parent().get_node_or_null("SweetAppleAcresDressing")
	if farm == null: return
	# The orchard has its own quality listener. Let that run first and keep
	# its shorter Very Low fades. Fruit should not outlast the orchard.
	for child in farm.get_children():
		if not child is MultiMeshInstance3D: continue
		var distance: float
		if child.name == &"FarmApples": distance = 136.0 if preset == 0 else 350.0
		elif child.name in [&"FarmFencePosts", &"FarmFenceRails"]:
			distance = 214.0 if preset == 0 else 550.0
			child.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			child.visibility_range_end_margin = 22.0 if preset == 0 else 60.0
		else: continue
		# A per-preset range must never become a permanent cached cap.
		if child.visibility_range_end <= 0.0 or child.visibility_range_end > distance:
			child.visibility_range_end = distance

func _scan(node: Node, site: StringName) -> void:
	if not is_instance_valid(node) or node.is_queued_for_deletion(): return
	if node is CharacterBody3D:
		if not node.is_in_group("hot_air_balloons"): return
		# The envelope has a 450 m range. Apply that to the separate boards,
		# ropes and control fittings too, without touching the vehicle body.
		site = &"SkyBalloon"
	if node is Skeleton3D or node is RigidBody3D: return
	if node is MeshInstance3D and node.mesh != null and node.skin == null:
		_mesh(node, site)
	elif node is MultiMeshInstance3D or node is Label3D:
		RANGES._limit(node, 450.0 if site == &"SkyBalloon" else 180.0)
	for child in node.get_children(): _scan(child, site)

func _mesh(view: MeshInstance3D, site: StringName) -> void:
	if RANGES.detail_ranges and site in [&"TownHallChest", &"PaintingStation", &"PlazaGameTable", &"SkyBalloon"]:
		var size := view.mesh.get_aabb().size * view.global_basis.get_scale().abs()
		var width := size[size.max_axis_index()]
		if site == &"SkyBalloon":
			# Preserve the envelope, basket, and its supporting ropes.
			if width < 1.5 and view.name != &"LiftLine": RANGES.detail(view, 108.)
		elif width > 0. and width < 3.:
			RANGES.detail(view, 48. if width < .5 else 84.)
	if view.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: return
	# Range is part of the batch key. Keep already bounded props identical
	# regardless of yaw or variation in scale, so they can still share a draw.
	var own := float(view.get_meta(OWN_END, view.visibility_range_end))
	# The schoolhouse's roof goes with its walls; canopy, door and sign keep their own reach.
	var outside := RANGES.school_outside(view) if site == &"RNLScenery" else -1.0
	var roof := outside > 0.0 and view.name == &"Roof"
	if outside > 0.0 and not roof:
		RANGES._limit(view, outside)
		return
	if own > 0.0 and own <= 600.0 and view.name not in SHELLS: return
	if site == &"SkyBalloon":
		RANGES._limit(view, 450.0)
		return
	if site == &"TrixieWagon":
		RANGES._limit(view, 1350.0 if view.name == &"Exterior" else 150.0)
		if view.name != &"Exterior": return
	var extent := (view.global_transform * view.mesh.get_aabb()).size
	var span := extent[extent.max_axis_index()]
	# This wooded hollow has no city-distance skyline. The old size
	# rule kept all 25 surfaces eligible from over a kilometre away.
	if view.name == &"ZecoraHut_shell" and site == &"RNLScenery" and view.visibility_range_begin == 0.:
		if own <= 0. or own > 1010.:
			var radius := extent.length() * .5
			if radius < 45. and view.global_position.distance_to(view.global_transform * view.mesh.get_aabb().get_center()) <= 45.:
				RANGES._limit(view, 960. + radius)
				view.visibility_range_end_margin = 100.
				view.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if view.name == &"SchoolhouseShell" and site == &"RNLScenery":
		_school_draws(view)
	if view.name in SHELLS or roof or (site == &"RNLScenery" and view.name == &"Mesh1" and span > 10.0):
		if view.name == &"Mesh1" and own == 1400.0 and view.get_parent().name in [&"goldenoaklibrary_01", &"rarityboutique_01"]:
			_landmarks.append(view)
		_shells[view] = view.lod_bias
		_eye = Vector3.INF
		return
	if site in [&"town_hall", &"sugarcube_corner"] and view.name in [&"Foundation", &"InsetBakeryFoundation", &"StoneRamp"]: return
	if view.name in [&"FittedFoundation", &"FarWindowPanes"]:
		RANGES._limit(view, 1400.0)
	elif site in [&"TownHallChest", &"PaintingStation", &"PlazaGameTable"]:
		RANGES._limit(view, 120.0)
	elif site == &"Hayburger" and view.find_parent("RestaurantInterior") != null:
		RANGES._limit(view, 180.0)
	elif view.find_parent("ShowInterior") != null or view.find_parent("Interior") != null:
		RANGES._limit(view, 180.0)
	elif view.name == &"Bunting":
		RANGES._limit(view, 650.0)
	else:
		# Allow 110 m per metre of trim, with a 150 m minimum for small details.
		RANGES._limit(view, clampf(span * 110.0, 150.0, 800.0))

## Keep the actual landmark silhouettes and their generated mesh LODs.
## Bias only distant shells. No extra meshes, materials or camera-facing cards.
func _process(_delta: float) -> void:
	var camera := PLAYER_VIEW.camera(self)
	if camera == null: return
	var eye := camera.global_position
	if not eye.is_finite() or eye.distance_squared_to(_eye) < 16.0 * 16.0: return
	_eye = eye
	for key: Variant in _shells:
		if not is_instance_valid(key): continue
		var shell := key as MeshInstance3D
		if not shell.is_inside_tree(): continue
		var d2 := eye.distance_squared_to(shell.global_position)
		var bias := float(_shells[shell])
		if d2 > 1400.0 * 1400.0: bias *= 0.035
		elif d2 > 750.0 * 750.0: bias *= 0.12
		elif d2 > 260.0 * 260.0: bias *= 0.4
		elif d2 > 90.0 * 90.0: bias *= 0.60
		if not is_equal_approx(shell.lod_bias, bias): shell.lod_bias = bias

## One opaque cutout pass per ten original texture sheets. A replacement
## scene, changed material, other renderer or mod override keeps its own
## geometry. No change to doors, the building node or classroom physics.
func _school_draws(shell: MeshInstance3D) -> void:
	const ASSET := "res://world/towns/horseville/schoolhouse/models/building.scn"
	const PACK := "res://world/performance/school_draws.res"
	if RenderingServer.get_current_rendering_method() != "forward_plus" or not shell.mesh is ArrayMesh: return
	if shell.material_override or shell.material_overlay or shell.skin or shell.mesh.get_surface_count()!=30: return
	if not shell.mesh.resource_path.begins_with(ASSET+"::") or FileAccess.get_sha256(ASSET)!="f02e760ff9f6a4297ca0e07ac3585546beaa73aa14700f68dc044421b72060cc": return
	if not ResourceLoader.exists(PACK): return
	var batch := load(PACK) as ArrayMesh
	if batch == null or not batch.has_meta(&"sheets"): return
	var sheets: PackedStringArray = batch.get_meta(&"sheets")
	if sheets.size()!=30: return
	for i in 30:
		if shell.get_surface_override_material(i): return
		var mat := shell.mesh.surface_get_material(i) as StandardMaterial3D
		if mat==null or mat.albedo_texture==null or mat.next_pass or mat.albedo_color!=Color.WHITE: return
		if mat.albedo_texture.resource_path!=sheets[i] or mat.transparency!=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR: return
		if mat.specular_mode!=BaseMaterial3D.SPECULAR_DISABLED or not is_equal_approx(mat.alpha_scissor_threshold,.5): return
	shell.mesh = batch
