extends RefCounted
## All eight rooms are built to the same metres as their walls and doors in Blender.
## The town scales each plot. Undo only the authoring scale when installing the room.
const FRONTAGE := preload("res://world/interiors/horseville/frontage.gd")
const PAINT := preload("res://world/interiors/horseville/palette.gd")
const SLOPES := preload("res://world/interiors/horseville/approaches.res")
const GLOW := preload("res://world/buildings/window_glow/window_glow.gd")
static var _plans := {}
const LININGS := "res://world/interiors/linings/"
## Town scale each lining was measured at (tools/interiors/export_house_contracts.gd).
const REFERENCE_SCALE := {
	"house_a": 9.67520140845228, "house_b": 9.89124237962852, "house_c": 9.50402333358744,
	"house_d": 10.1157696416576, "house_e": 12.0199721190309, "house_f": 12.0543678071654,
	"house_g": 11.5527961975297, "house_h": 11.8801764427189,
}
static var _approved: Dictionary = {}
## Review fixtures (tools/interiors/capture_linings.gd) install every built lining unapproved.
static var review_all := false
static var _loaded := false

static func install(home: Node3D) -> void:
	var house: Node3D = home.get_parent()
	if home.has_node("AuthoredLining"): return
	var design := str(house.get_meta("horseville_cottage",house.scene_file_path.get_file().get_basename()))
	if _is_approved(design): _install_type(home, design)

static func _is_approved(design: String) -> bool:
	if not _loaded:
		_loaded = true
		var path := LININGS + "approved.json"
		if FileAccess.file_exists(path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary:
				for name: Variant in (parsed as Dictionary).get("approved", []): _approved[str(name)] = true
	return (review_all or _approved.has(design)) and REFERENCE_SCALE.has(design) and ResourceLoader.exists(LININGS + design + "_lining.scn")

static func _install_type(home: Node3D, design: String) -> void:
	var house := home.get_parent() as Node3D
	if not house.has_meta("horseville_cottage"): return
	if not _plans.has(design):
		var path := LININGS + design + "_lining.json"
		_plans[design] = JSON.parse_string(FileAccess.get_file_as_string(path))
	var plan: Dictionary = _plans[design]
	var k := 1.0 / float(plan.reference_scale)
	var lining := (load(LININGS + design + "_lining.scn") as PackedScene).instantiate() as Node3D
	lining.transform = home.transform.affine_inverse() * Transform3D(Basis.from_scale(Vector3.ONE*k),Vector3.ZERO)
	_mark_surfaces(lining)
	home.add_child(lining)
	if plan.has("loft"):
		home.set_meta(&"cottage_stairs",true)
		var deck: float = plan.loft.height
		if plan.loft.has("balcony"): deck = float(plan.loft.balcony[-1][1])
		home._loft_ceiling = float(home.floor_y)+(deck+1.94)*k
		home._reach_sq = -1.
		if not home._sleepers.is_empty(): preload("res://world/interiors/horseville/cottage_access.gd").update(home)
	var outer := PAINT.outside(str(home.place_id()))
	var inside := PAINT.interior(home,plan)
	var lean := preload("res://world/interiors/horseville/house_lean.gd").new(plan,str(home.place_id()))
	plan = lean.install(house,lining,plan,inside,outer)
	home.set_meta("cottage_plan",plan)
	# The outside art follows the same cuts. Shared window returns and the
	# inside face of a moving leaf retain their original finish.
	var walls: Array[MeshInstance3D] = []
	var trim: Array[MeshInstance3D] = []
	var frontage := FRONTAGE.finish(
		design.trim_prefix("house_"),str(home.place_id()),outer,plan)
	for mesh: MeshInstance3D in house.find_children("*","MeshInstance3D",true,false):
		if mesh.name==&"Exterior" or mesh.name==&"MergedGlass" or mesh.name==&"MergedFrames" or lining.is_ancestor_of(mesh):
			mesh.extra_cull_margin = 1.1
		if mesh.mesh != null and mesh.get_active_material(0) == PAINT.BASE:
			if mesh.name == &"Exterior" or mesh.name == &"OriginalDoorArtwork":
				mesh.material_override = frontage
				walls.append(mesh)
			else:
				mesh.material_override = inside if lining.is_ancestor_of(mesh) or mesh.name == &"InsideArtwork" else outer
				if mesh.material_override == outer and mesh.name in [&"MergedFrames",&"LeafThickness",&"StoneRamp"]:
					trim.append(mesh)
	FRONTAGE.bind_street(house.get_parent(),design,frontage,outer,walls,trim)
	preload("res://world/interiors/horseville/chimney.gd").install(home,lining.transform,lean,outer)
	_fit_stone(house,design,outer,k)
	# The ramps and door landings are part of the authored floor. Do not expand it to the
	# nearest physics hit. In particular this preserves the height change in each side room.
	home._fitted_rooms.assign(home.floors)
	home._room_tops.clear()
	for room: Dictionary in plan.rooms:
		home._room_tops.append(float(home.floor_y)+float(room.lift)*k)
	home._floor_fitted = true
	GLOW.add_house(house)

# Terrain keeps its pitch, transform and actual toe. A mod may have
# replaced a plot or fitted a different approach under the same name.
static func _fit_stone(house: Node3D, design: String, paint: ShaderMaterial, k: float) -> void:
	if not house.get_parent(): return
	var lots: Dictionary = SLOPES.get_meta("approaches")
	var plot := str(house.name)
	if not lots.has(plot) or lots[plot].design!=design: return
	var brush := house.get_parent().get_node_or_null("TerrainStairApproaches/"+plot)
	if brush==null or not brush.has_meta("stair_spec"): return
	var current: Dictionary = brush.get_meta("stair_spec")
	var spec: Dictionary = lots[plot].spec
	for field: String in spec:
		if not current.has(field) or not is_equal_approx(float(current[field]),float(spec[field])): return
	var path := brush.get_node_or_null("StoneRamp") as MeshInstance3D
	if path==null: return
	var fitting: Dictionary = lots[plot]
	if fitting.has("hull"):
		var holder := brush.get_node_or_null("RampAndLanding") as CollisionShape3D
		if holder==null: return
		holder.shape = fitting.hull
		var fitted := current.duplicate()
		for key: String in ["center_x","width","height","landing_z"]:
			fitted[key] = fitting[key]
		brush.set_meta("stair_spec",fitted)
	path.mesh = fitting.mesh
	path.scale = Vector3.ONE*k
	path.material_override = paint
	path.set_meta("cottage_stone",true)

## The room stops here. Coming back it draws again 6 m nearer (the margin below, at 54 m), so the
## window glow card is whole down to 50 m (window_glow.gdshader begin_distance).
const LINING_RANGE := 60.0
static func _mark_surfaces(lining: Node3D) -> void:
	for mesh: MeshInstance3D in lining.find_children("*", "MeshInstance3D", true, false):
		if str(mesh.name).begins_with("Architecture"):
			mesh.set_meta("interior_attachment_surface", true)
		# Walls and ceilings still cast: for several types the lining is the only inner wall or
		# floor above, and window sun must not leak through it. Paint, trim and decals cast none.
		var structural := str(mesh.name) in ["Architecture_Walls", "Architecture_Ceiling", "Architecture_Loft", "Architecture_Stairs"] or str(mesh.name).contains("Wall") or str(mesh.name).contains("Ceiling")
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if structural else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.visibility_range_end = LINING_RANGE
		mesh.visibility_range_end_margin = 6.0
		mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
