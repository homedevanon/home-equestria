extends RefCounted
## The staircase and its hull always change together. A sleeping place
## in a household with a grounded member must remain walkable.
static var _can_fly := {}

static func _pegasus(home: Node3D, population: Node, id: String) -> bool:
	if id=="player": return home.get_meta("player_flies_home",false)==true

	if population==null: return false
	var actor: Node = population.live.get(id,{}).get("actor")
	if is_instance_valid(actor): return _winged(actor.get("identity"))
	# Reading the identity dependency avoids instancing an offscreen resident
	# or loading the meshes of the entire household at town startup.
	var scene: String = population.available.get(id,"")
	if scene.is_empty(): return false
	if _can_fly.has(scene): return _can_fly[scene]
	if not ResourceLoader.exists(scene): return false
	for ref in ResourceLoader.get_dependencies(scene):
		var path := ref.get_slice("::",ref.count("::"))
		if path.get_extension()!="tres": continue
		var data := ResourceLoader.load(path)
		if data!=null and data.has_method("has_wings") and data.get("id")==id:
			_can_fly[scene] = _winged(data)
			return _can_fly[scene]
	return false

static func _winged(identity: Resource) -> bool:
	return identity!=null and identity.get("race")==1 and identity.get("can_fly")==true

static func update(home: Node3D) -> void:
	var stair := home.get_node_or_null("AuthoredLining/Physics_Stairs") as StaticBody3D
	if not stair: return
	var only: bool = not home._sleepers.is_empty()
	var population := home.get_tree().get_first_node_in_group("pony_populations")
	for id: String in home._sleepers:
		if not _pegasus(home,population,id):
			only = false
			break
	if only==home.get_meta("flight_loft",false): return
	home.set_meta("flight_loft",only)
	var steps := home.get_node("AuthoredLining/Architecture_Stairs") as MeshInstance3D
	steps.visible = not only
	stair.collision_layer = 0 if only else 1
	if home.has_meta("cottage_paths"): home.get_meta("cottage_paths").reset()
