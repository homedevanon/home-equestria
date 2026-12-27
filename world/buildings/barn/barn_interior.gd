extends "res://world/buildings/authored_home.gd"
## Public working barn: the existing house portal/travel contract, no residential allocation.
func _ready() -> void:
	super._ready()
	# Keep both floor spans available beneath the tall public shell.
	preload("res://world/buildings/house_nav_ceiling.gd").after_mount(self)
	set_process(false); set_physics_process(false)
	_dress()

const ART := preload("res://world/buildings/show_rooms/room_art.gd")
const FLOOR := .15
const BOARDS := .196
# Only this farmyard has the surveyed pad above the old interior slab.
# The earlier farm's ramp toe is embedded by just 32 mm.
const FARM_YARD := Vector3(-27.4, -10.918, 51.52)
const TOE_HULL := [
	Vector3(-.443,.15,10.85), Vector3(4.157,.15,10.85), Vector3(4.157,-.5,14), Vector3(-.443,-.5,14),
	Vector3(-.443,-.8,10.85), Vector3(4.157,-.8,10.85), Vector3(4.157,-.8,14), Vector3(-.443,-.8,14),
]
const THRESHOLD := preload("res://world/buildings/barn/barn_floor.gdshader")
## The parts of barn.scn that stay to be seen. Its old posts, bales, barrels, table and seat are drawn anew
## in show_rooms/barn.res at the same places; their solids, seats and names stay as they are.
const SEEN := ["Exterior", "OriginalDoorsSlidOpen", "InnerWindowGlass", "BarnApproach", "InnerRoofVault"]

# BarnRoom stops at Z 9.36. The two timber boxes below the door continue
# to the approach at 10.85 and share a batch with the retired wall lining.
func _fit_floorboards(room: MeshInstance3D) -> void:
	var barn := get_parent() as Node3D
	var view := get_node_or_null("BatchedTimber") as MeshInstance3D
	var body := barn.get_node_or_null("BarnFloorAndBeams") as StaticBody3D
	var ramp := barn.get_node_or_null("BarnApproach") as MeshInstance3D
	if view == null or body == null or ramp == null or ramp.mesh == null: return
	var painted := room.mesh as ArrayMesh
	var boards := view.mesh as ArrayMesh
	if painted == null or painted.get_surface_count() != 2 or painted.surface_get_array_len(0) != 83097: return
	if boards == null or boards.get_surface_count() != 1 or boards.surface_get_array_len(0) != 408: return
	if boards.surface_get_array_index_len(0) != 612 or not is_equal_approx(floor_y, FLOOR): return
	if not doorway.is_equal_approx(Vector3(1.857,FLOOR,10.02)) or not approach.is_equal_approx(Vector3(1.857,-.5,14)): return
	for part: Node3D in [self,view,body,ramp,room]:
		if not part.transform.is_equal_approx(Transform3D.IDENTITY): return
	var original := view.get_active_material(0) as BaseMaterial3D
	if original == null or original.albedo_texture == null or not original.uv1_triplanar: return
	if original.albedo_texture.resource_path != "res://world/buildings/textures/wood_floor.res": return
	var bounds := ramp.mesh.get_aabb()
	if not bounds.position.is_equal_approx(TOE_HULL[4]) or not bounds.size.is_equal_approx(Vector3(4.6,.95,3.15)): return
	var room_floor: CollisionShape3D
	var landing: CollisionShape3D
	var slope: CollisionShape3D
	for node in body.get_children():
		var part := node as CollisionShape3D
		if part == null or part.disabled or not part.basis.is_equal_approx(Basis.IDENTITY): continue
		var box := part.shape as BoxShape3D
		if box != null:
			if box.size.is_equal_approx(Vector3(11.1,.12,21.5)) and part.position.is_equal_approx(Vector3(1.85,.09,-.95)):
				room_floor = part
			elif box.size.is_equal_approx(Vector3(4.6,.12,1.2)) and part.position.is_equal_approx(Vector3(1.857,.09,10.25)):
				landing = part
		var hull := part.shape as ConvexPolygonShape3D
		if hull == null or not part.position.is_zero_approx(): continue
		var points := hull.points
		if points.size() != TOE_HULL.size(): continue
		for i in points.size():
			if not points[i].is_equal_approx(TOE_HULL[i]): return
		slope = part
	if room_floor == null or landing == null or slope == null: return
	# Both shipping terrain resolutions reach local Y .172732 across the
	# entire doorway. Move the original two slabs, landing and incline
	# together to the painted top. No shared mesh or shape is modified.
	if barn.global_position.distance_squared_to(FARM_YARD) < .0001 and barn.global_basis.is_equal_approx(Basis(Vector3.UP, 2.3562)):
		for part: Node3D in [room_floor,landing,slope,ramp,view]:
			part.position.y += BOARDS-FLOOR
		floor_y = BOARDS
		doorway.y = BOARDS
		approach.y += BOARDS-FLOOR
		_reach_sq = -1.
	var paint := ShaderMaterial.new()
	paint.shader = THRESHOLD
	paint.set_shader_parameter("timber", original.albedo_texture)
	paint.set_shader_parameter("tint", original.albedo_color)
	paint.set_shader_parameter("scale_xz", Vector2(original.uv1_scale.x, original.uv1_scale.z))
	paint.set_shader_parameter("floor_y", FLOOR)
	view.material_override = paint
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	view.visible = true

func _dress() -> void:
	for old: Node in get_parent().get_children():
		if old is MeshInstance3D and not SEEN.has(str(old.name)): (old as MeshInstance3D).visible = false
	for old: Node in get_children():
		if not old is MeshInstance3D: continue
		var view := old as MeshInstance3D
		view.visible = false
	var room := ART.piece(self, "barn", Vector3.ZERO, 0., 38., "BarnRoom")
	_fit_floorboards(room)
	for solid: Array in [
			[Vector3(2.36, .52, -9.72), Vector3(5.25, 1.03, .96)], [Vector3(2.37, 1.55, -9.72), Vector3(3.5, 1.03, .96)], [Vector3(2.35, 2.58, -9.72), Vector3(1.74, 1.03, .96)],
			[Vector3(-.52, .56, -8.6), Vector3(.16, 1.12, 3.3)], [Vector3(-2.46, .32, -4.55), Vector3(.92, .64, 2.72)], [Vector3(-2.4, .45, 8.1), Vector3(.86, .9, 1.6)],
			[Vector3(6.05, .22, 1.35), Vector3(.56, .44, .56)], [Vector3(6.12, .2, 2.15), Vector3(.48, .4, .48)], [Vector3(5.4, .18, 2.0), Vector3(.44, .36, .44)],
			[Vector3(-2.35, .22, -.4), Vector3(.58, .44, .58)], [Vector3(-2.45, .2, .42), Vector3(.48, .4, .48)]]:
		ART.block(self, solid[0] + Vector3.UP * FLOOR, solid[1], 0., "BarnSolid")
	ART.block(self, Vector3(-.085, FLOOR + .52, -6.52), Vector3(1.2, 1.04, .14), deg_to_rad(-44.), "StallGate")

func fits(profile:Resource) -> bool:return door_width>profile.radius*2+.08 and 3.20>profile.clearance+.1
func inside() -> Vector3:return to_global(Vector3(1.857,floor_y,8.5))
func center() -> Vector3:return to_global(Vector3(1.857,floor_y,0))
func slots() -> Array[Vector3]:
	return [to_global(Vector3(.4,floor_y,0)),to_global(Vector3(3.3,floor_y,0)),to_global(Vector3(.4,floor_y,-2)),to_global(Vector3(3.3,floor_y,-2))]

func _init() -> void:
	home_kind = "barn"
