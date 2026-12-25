extends RefCounted
## Shared ground test for supported movement outside the camera window.
const WATER_MASK := 1 << 15
const WATER_CONTACT := preload("res://world/water/water_contact.gd")


## Terrain3D streams collision in a small area around the viewer. A pony
## may walk or fly well outside it. Only an absent ray on an unloaded physics
## column may consult the same terrain map used by ground locomotion.
## Actual water, walls, roofs and ledges always win. Never guess a floor
## under an unloaded region, a hole, an elevated platform or a tunnel.
static func mapped_foot(point: Vector3, space: PhysicsDirectSpaceState3D, body_scale: float) -> Vector3:
	var world := WorldTerrain.instance
	if not is_instance_valid(world) or not world.collision_enabled: return Vector3.INF
	var land: Node = world.terrain
	if not is_instance_valid(land) or land.collision_mode != 1 or land.data == null: return Vector3.INF
	var collision: Object = land.get_collision()
	if not is_instance_valid(collision): return Vector3.INF
	var anchor: Vector3 = land.get_snapped_position()
	var radius: float = maxf(1., collision.get_radius()-collision.get_shape_size()) * land.get_vertex_spacing()
	if not anchor.is_finite() or (point-anchor).slide(Vector3.UP).length_squared() < radius*radius: return Vector3.INF
	var h: float = world.height_at(point)
	if not is_finite(h) or h <= WorldLayout.sea_level() or absf(point.y-h) > .45*body_scale: return Vector3.INF
	var normal: Vector3 = land.data.get_normal(point)
	if not normal.is_finite() or normal.y < cos(deg_to_rad(25.)): return Vector3.INF
	var ground := Vector3(point.x,h,point.z)
	if is_finite(WATER_CONTACT.surface_above(space,ground+Vector3.UP*.005)): return Vector3.INF
	return ground


static func footprint(pony:CharacterBody3D, at:Vector3, own:Array[RID], departing_roof:=false) -> Vector3:
	if not at.is_finite(): return Vector3.INF
	var centre := Vector3.INF
	var radius: float = .35 * pony.body_scale
	var space := pony.get_world_3d().direct_space_state
	for offset in [Vector3.ZERO,Vector3(radius,0,0),Vector3(-radius,0,0),Vector3(0,0,radius),Vector3(0,0,-radius)]:
		var sample: Vector3 = at+offset
		var query := PhysicsRayQueryParameters3D.create(sample+Vector3.UP, sample-Vector3.UP*2., pony.floor_mask | WATER_MASK, own)
		var hit := space.intersect_ray(query)
		var foot: Vector3
		if hit.is_empty():
			foot = mapped_foot(sample, space, pony.body_scale)
			if not foot.is_finite(): return Vector3.INF
		else:
			if hit.normal.y < cos(deg_to_rad(25.0)): return Vector3.INF
			if hit.collider is CollisionObject3D and hit.collider.collision_layer & WATER_MASK: return Vector3.INF
			if not departing_roof and pony.placement_recovery._roof(pony,hit):return Vector3.INF
			foot = hit.position
		if not centre.is_finite(): centre = foot
		elif absf(foot.y - centre.y) > .18 * pony.body_scale: return Vector3.INF
	return centre
