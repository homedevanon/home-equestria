extends RefCounted
## A full bed for one resident, a couple or an overnight guest. In busier
## households, pairs of independent singles use the same clear floor area.
const SINGLES := preload("res://world/interiors/horseville/singles.res")
const ROOMS := preload("res://world/interiors/horseville/room_layout.gd")
const PAINT := preload("res://world/interiors/horseville/palette.gd")

static func _pose(home: Node3D, rooms: ROOMS, bed: Node3D, index: int) -> void:
	var use: Dictionary = rooms.beds[index]
	var scale := home.global_basis.x.length()
	var at := ROOMS.xyz(use.pos,use.get("upper",rooms.level[use.room]))/scale
	at.y += float(home.floor_y)
	var frame := Basis(Vector3.UP,atan2(use.front.x,use.front.y))
	var pose := Transform3D(home.global_basis.orthonormalized()*frame,home.to_global(at))
	if bed.is_inside_tree():
		bed.global_transform = pose
	else:
		bed.transform = (home.get_parent() as Node3D).global_transform.affine_inverse()*pose
	bed.set_meta("slot",use.slot)
	bed.set_meta("side_local",use.side_local)

	_fit(home,rooms,bed,index)

static func _couple(home: Node3D) -> bool:
	var ids: Array = home._sleepers
	var partner := str(home.get_meta("player_partner",""))
	return ids.size()>=2 and ids[0]=="player" and not partner.is_empty() and ids[1]==partner

static func household_changed(home: Node3D) -> bool:
	if not home.has_meta("cottage_layout"): return false
	var rooms: ROOMS = home.get_meta("cottage_layout")
	if rooms.residents==maxi(1,home._sleepers.size()) and rooms.shared==_couple(home):
		return false
	return _plan(home)!=null

static func _plan(home: Node3D) -> ROOMS:
	var rooms := ROOMS.new()
	var scale := home.global_basis.x.length()
	var inside: Vector3 = home.doorway
	inside.z -= maxf(.20,float(home.door_width)+.06)
	rooms.setup(home.get_meta("cottage_plan"),scale,home.place_id(),ROOMS.xz(inside)*scale)
	if rooms.sleep_places(home._sleepers.size(),_couple(home))==0: return null
	rooms.begin()
	# Publish the same clear spots used by the furniture and by local routes.
	home.set_meta("cottage_layout",rooms)
	if home.has_meta("cottage_paths"): home.remove_meta("cottage_paths")
	var points := PackedVector3Array()
	for i in rooms.hubs.size():
		points.append(ROOMS.xyz(rooms.hubs[i],rooms.level[i])/scale+Vector3.UP*float(home.floor_y))
	home.set_meta("room_centres",points)
	home.set_meta("inside_stop",ROOMS.xyz(rooms.entry)/scale+Vector3.UP*float(home.floor_y))
	if rooms.passage.is_finite():
		home._passage = ROOMS.xyz(rooms.passage)/scale+Vector3.UP*float(home.floor_y)
		home._passage_done = true
		home._passage_open_all = false
	home._around_cache.clear()
	# A late household notification may require a different corner. Reuse
	# each existing bed, including its occupant and the player's references.
	if is_instance_valid(home.bed): _pose(home,rooms,home.bed,0)
	while home._extra_beds.size()>=rooms.beds.size():
		var old: Node3D = home._extra_beds.pop_back()
		if is_instance_valid(old):
			old.get_parent().remove_child(old)
			old.queue_free()
	for i in home._extra_beds.size():
		_pose(home,rooms,home._extra_beds[i],i+1)
	return rooms

static func create(home: Node3D, index: int, scene: PackedScene) -> Node3D:
	var rooms: ROOMS
	if home.has_meta("cottage_layout"): rooms = home.get_meta("cottage_layout")
	if rooms==null: rooms = _plan(home)
	if rooms==null or index>=rooms.beds.size(): return null
	var bed := scene.instantiate() as Node3D
	_pose(home,rooms,bed,index)
	home.get_parent().add_child(bed)
	return bed

static func _fit(home: Node3D, rooms: ROOMS, bed: Node3D, index: int) -> void:
	var design := rooms.quilt(index)
	if str(bed.get_meta("quilt",""))==design: return
	var single := rooms.beds[index].has("single")
	var width := .924 if single else 1.94
	var visual := bed.get_node("Bed") as MeshInstance3D
	visual.mesh = SINGLES.get_meta("models")[design].body if single else ROOMS.models[design].body
	visual.material_override = PAINT.of(home)
	visual.visibility_range_end = 60.
	var i := 0
	for holder: CollisionShape3D in bed.find_children("*","CollisionShape3D",true,false):
		var box := BoxShape3D.new()
		box.size = Vector3(width,.60,1.94) if i==0 else Vector3(width,1.067,.123)
		holder.position = Vector3(0,.30,.066) if i==0 else Vector3(0,.5335,-.979)
		holder.shape = box
		i += 1
	bed.set_meta("house",home)
	bed.set_meta("mattress_top",.60)
	bed.set_meta("bed_size",Vector3(.976 if single else 2.05,1.10,2.1))
	bed.set_meta("quilt",design)
