extends RefCounted

const OWN_END := &"far_cap_own_end"
const SHELLS := [&"Shell", &"Exterior", &"spa_shell", &"ZecoraHut_shell", &"SchoolhouseShell"]
## Parts of the schoolhouse's outside that stand in one branch with its furniture (classroom.gd), and how far
## they are drawn: 0 = as far as its walls. The room's short range took them away at 40 to 50 m.
const SCHOOL_OUTSIDE := {&"Roof": 0.0, &"DoorCanopy": 600.0, &"Door": 220.0, &"SchoolSign": 82.0}

## Do not lengthen a hand-authored cutoff or split a pair of LODs. FarLandscape
## reads each object's own range again whenever the player changes quality.
static func _limit(view: GeometryInstance3D, distance: float) -> void:
	if view.visibility_range_begin > 0.0 and view.name != &"FarWindowPanes": return
	if view.has_meta(OWN_END):
		var own := float(view.get_meta(OWN_END))
		if own <= 0.0 or own > distance: view.set_meta(OWN_END, distance)
	if view.visibility_range_end <= 0.0 or distance < view.visibility_range_end:
		view.visibility_range_end = distance

## Every range is measured from the geometry bounds centre by the renderer,
## independently for each view. Keep geometry, ownership and interaction
## available to the game even when the object is too distant to draw.
static var detail_ranges := not preload("res://world/perf/try_switch.gd").off("scene_ranges")

static func detail(view: GeometryInstance3D, distance: float) -> void:
	if view.visibility_range_begin > 0.0 or not view.visibility_parent.is_empty(): return
	if view.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_DEPENDENCIES: return
	if view.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: return
	# The global cap is reapplied on a quality change. Keep its own-end
	# record in step even if the current view range is already shorter.
	_limit(view, distance)

static func _span(view: MeshInstance3D) -> float:
	var size := view.mesh.get_aabb().size * view.global_basis.get_scale().abs()
	return size[size.max_axis_index()]

## The walls of a landmark.
static func shell_reach(view: MeshInstance3D) -> float:
	return maxf(1000., _span(view) * 60.)

## Metres for a part of SCHOOL_OUTSIDE, -1 for everything else: only what stands directly under
## SchoolInterior or its Building counts, not any other node of that name.
static func school_outside(view: Node) -> float:
	var part := view
	var at := view.get_parent()
	while at != null and at.name != &"SchoolInterior":
		if at.name != &"Building": part = at
		at = at.get_parent()
	if at == null or not SCHOOL_OUTSIDE.has(part.name): return -1.0
	var metres: float = SCHOOL_OUTSIDE[part.name]
	if metres > 0.0: return metres
	var walls := part.get_parent().get_node_or_null(^"SchoolhouseShell") as MeshInstance3D
	return shell_reach(walls) if walls != null and walls.mesh != null else 1000.0

## A shared size band for identical props keeps the batch key independent
## of placement and yaw. The budget adds the reach of the entire group.
static func prop_range(view: MeshInstance3D, town: Node3D) -> void:
	if view.mesh == null or view.skin != null or view.visibility_range_begin > 0.: return
	if view.has_meta(&"indoor_cap_before") or view.has_meta(&"window_dressing"): return
	var at := view.get_parent()
	var room := false
	var sale := false
	var shell: bool = view.name in SHELLS
	while at != null and at != town:
		if at.name == &"RNLScenery" or at.name == &"OutdoorProps": break
		if at is CharacterBody3D or at is Skeleton3D: return
		if at is RigidBody3D:
			if not (at as RigidBody3D).freeze or not at.is_in_group(&"shop_items") or not at.get_meta(&"for_sale", false): return
			sale = true
		if at.name in [&"SchoolInterior", &"LibraryInterior", &"SpaInterior", &"RestaurantInterior", &"Interior", &"ShowInterior"]: room = true
		if at.name in [&"OriginalTreeExterior", &"SpaShell"]: shell = true
		at = at.get_parent()
	if at == null or at == town or at.get_parent() != town: return
	if view.name in [&"FittedFoundation", &"FarWindowPanes", &"Foundation", &"StoneRamp"]: return
	var size := view.mesh.get_aabb().size * view.global_basis.get_scale().abs()
	var span := size[size.max_axis_index()]
	if span <= 0. or not is_finite(span): return
	if shell or (view.name == &"Mesh1" and span > 10.):
		# The landmark exception belongs to _quality_changed.
		if view.get_parent().name not in [&"goldenoaklibrary_01", &"rarityboutique_01"]:
			detail(view, shell_reach(view))
		return
	if room:
		var outside := school_outside(view)
		detail(view, outside if outside > 0. else 38. + size.length() * .5)
	elif sale:
		detail(view, clampf(72. * span, 38., 100.))
	elif view.name != &"Bunting" and span <= 10.:
		var distance := 620.
		if span <= .24: distance = 36.
		elif span <= .6: distance = 52.
		elif span <= 1.2: distance = 82.
		elif span <= 2.5: distance = 138.
		elif span <= 4.: distance = 220.
		elif span <= 7.5: distance = 380.
		detail(view, distance)
