class_name WorldTerrain
extends Node3D
## The world's ground: one Terrain3D for the whole 15 km Equestria (WORLD.md), built at
## runtime so the game, the labs and the headless tools all get the same node.
##
## Data lives in world/terrain/data/ (gitignored; rebuilt from the generator tiles by
## tools/import_world_terrain.gd). Without data the node exists but has no regions, and
## ZoneManager keeps building the old per-zone terrain meshes.

const DATA_DIR := "res://world/terrain/data"
## 512-texel / 2 m regions with the sculpt and biome overlays baked in (tools/terrain/
## make_half_res_data.gd): the potato tier's `terrain_texel_m` 2.0 loads these instead.
const HALF_DATA_DIR := "res://world/terrain/data_half"
const TEXTURES := "res://world/terrain/textures.json"
const REGION := WorldBiomeField.REGION
const TEXELS := 1024
const FULL_COLLISION_REGIONS := 16
static var instance: WorldTerrain
var terrain: Node
var collision_enabled := true
var biomes: WorldBiomeField
var biome_surfaces: BiomeSurfaceStore
## The game supplies the city. Survey and terrain-only jobs can skip its rooms and occupants.
var district_script: Script
## Whole-zone cache revision, captured once on mount. Shipped grids and the normal
## per-chunk cache independently key nearby collision shapes and terrain texels.
## Keep the zone digest out of those keys so edits elsewhere cannot evict them.
var navigation_revision := ""
## The 288 full-resolution height/control pairs cost 2,304 MiB on the card.
## Keep every region touching the tier's window and retire it WINDOW_SLACK
## farther out. Ultra and headless fixtures retain the full map.
## FarLandscape discards fragments within 85% of the window. Refit after
## moving through half of that overlap, leaving the other half for clipmap
## vertices near the outermost resident tile, even on a diagonal.
const WINDOW_REFIT := 0.075
const WINDOW_SLACK := 800.0
const WINDOW_POLL := 0.5
const PARALLEL_REGION_LOADS := true
const FLAT_COLOUR := preload("res://world/terrain/flat_colour.gd")
# Each decoder temporarily holds compressed data and three full-size maps.
const REGION_LOAD_BATCH := 4
static var _parallel_loads := PARALLEL_REGION_LOADS and not ("--terrain-regions=serial" in OS.get_cmdline_user_args())
var _region_version := -1.0
var window_m := 0.0
var half_res := false
var _region_files := {}  # Vector2i location -> "terrain3d_00-01.res"
var _window_center := Vector2i(1 << 20, 1 << 20)
var _window_poll := 0.0
var _window_origin := Vector2.INF
var _window_anchor := Vector2.INF
var _high_window := false
## The three live towns are close enough to share most terrain pages.
## Their 4,250 m disks occupy 96 slots in the installed world. Three spare
## slots absorb edge motion. The player's and camera's own disks always win.
const TOWN_RADIUS := 4250.0
const TOWN_SLOTS := 99
var _town_centres: Array[Vector2] = []
var _town_cells := {}
var _local_radius := 0.0
var _refit := 0.0
## The last window move, by stage in ms (focus()); empty until the window first moves.
var window_stats := {}
var _stream_pages: RefCounted
var _reads: RefCounted
signal regions_loaded(locations: Array)

const RAIL_GROUND := preload("res://world/express/easement.gd")
const STREAM_GROUND := preload("res://world/terrain/stream_ground.gd")
const CANTER_GROUND := preload("res://world/cantertown/ground.gd")


## The single instance, created under `parent` when missing (ZoneManager.setup calls this).
static func ensure(parent: Node, district: Script = null) -> WorldTerrain:
	if is_instance_valid(instance) and instance.is_inside_tree():
		if district != null and instance.district_script == null:
			instance.district_script = district
			instance._mount_district()
		# On resume the game places the rig after its initial spawn focus.
		# ZoneManager.setup has just assigned the restored anchor. Cover it
		# before population and navigation ask for ground in the same tick.
		if district == null and instance.window_m > 0.0:
			var manager := instance.get_node_or_null("/root/ZoneManager")
			if manager != null and manager.get("container") == parent:
				var anchor: Node3D = manager.get("anchor")
				if is_instance_valid(anchor) and anchor.is_inside_tree(): instance.focus(anchor.global_position)
		return instance
	var node := WorldTerrain.new()
	node.district_script = district
	node.name = "WorldTerrain"
	parent.add_child(node)
	return node


func _mount_district() -> void:
	if district_script == null or has_node("Cantertown") or not has_data(): return
	var district: Node3D = district_script.new()
	district.name = "Cantertown"
	add_child(district)


func region_source(loc: Vector2i) -> String:
	return active_data_dir().path_join(str(_region_files[loc])) if _region_files.has(loc) else ""


static func has_data() -> bool:
	var dir := DATA_DIR
	if not DirAccess.dir_exists_absolute(dir):
		return false
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".res"):
			return true
	return false


## Terrain3D region resources are several gigabytes together, so navigation only hashes
## their sorted names and filesystem metadata. The importer replaces these files; a changed
## name, size, or mtime therefore invalidates height-derived walk-grid columns without
## reading their contents. Missing/empty directories deliberately match the old no-terrain
## cache behavior.
static func data_revision(data_dir := DATA_DIR) -> String:
	var dir := data_dir
	if not DirAccess.dir_exists_absolute(dir):
		return ""
	var entries := []
	var files := DirAccess.get_files_at(dir)
	files.sort()
	for file in files:
		if not file.ends_with(".res"):
			continue
		var path := data_dir.path_join(file)
		var handle := FileAccess.open(path, FileAccess.READ)
		if handle == null:
			continue
		entries.append([file, handle.get_length(), FileAccess.get_modified_time(path)])
	return "" if entries.is_empty() else var_to_bytes(entries).hex_encode().sha256_text()


func _init() -> void:
	terrain = ClassDB.instantiate("Terrain3D")
	terrain.name = "Terrain3D"
	# No sun-shadow pass for the ground (dev 2026-10-23 triangle pass): the clipmap was drawn
	# again into every cascade, about half its ~520k triangles. Ponies, houses and trees still
	# shadow the ground; hills no longer shadow other ground at low sun.
	if terrain.has_method("set_cast_shadows"): terrain.set_cast_shadows(GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	add_child(terrain)


## The house metadata moved to the runtime tree. Only the authoring paths
## changed. These two exact revisions share their previous walk-grid keys.
## A later edit to either file invalidates the affected key as usual.
static func _house_revision(digest: String) -> String:
	match digest:
		"579eb65790a722b485efece53886478b": return "15147dd611a852022a90bd37d046dff0"
		"bd997bad5d2c72bac9743c7423269cfd": return "39e7c28343c4e5295939c92342647d17"
	return digest

## Hash the import the game actually loads. A scene GLB may contain many megabytes
## of pictures. Its imported PackedScene keeps those pictures in separate files.
## Exports also remap text scenes and scripts to their binary payloads.
static func _packed_navigation_digest(source: String) -> String:
	var descriptor := source + (".import" if source.ends_with(".glb") else ".remap")
	var remap := ConfigFile.new()
	if not FileAccess.file_exists(descriptor) or remap.load(descriptor) != OK: return ""
	var payload := str(remap.get_value("remap", "path", ""))
	if not payload.begins_with("res://") or not FileAccess.file_exists(payload): return ""
	return FileAccess.get_md5(payload)


## FurnitureAssets reads these dimensions to scale models and their solids.
## Credits, textures and review notes in the same catalogue cannot move a wall.
static func _furniture_size_revision() -> String:
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://world/props/household/manifest.json"))
	if not manifest is Dictionary: return ""
	var sizes := {}
	for asset: Dictionary in manifest.get("assets", []):
		var size: Dictionary = asset.get("suggested_size_m", {})
		if size.has("x"): sizes[asset.id] = Vector3(size.x, size.y_height, size.z)
	sizes.sort()
	return var_to_bytes(sizes).hex_encode().md5_text()


func _ready() -> void:
	instance = self
	navigation_revision = data_revision() + CANTER_GROUND.revision() + STREAM_GROUND.revision() + RAIL_GROUND.revision()
	# Replacing the town changes walkable geometry even when the heightmap stays.
	if FileAccess.file_exists("res://world/towns/horseville/layout.json"):
		navigation_revision += ":town:"+_house_revision(FileAccess.get_md5("res://world/towns/horseville/layout.json"))
	# Horseville overhaul (tools/town_planner): the town scene, its background houses, the ground's paint and vegetation and the
	# farm's fences shape the walk grid too.
	for overhaul: String in ["res://world/towns/horseville/town.tscn", "res://world/biomes/authored/bundle.json", "res://world/props/horseville/farm_layout.json", "res://world/props/horseville/farm_dressing.gd", "res://world/props/horseville/town_trees.scn"]:
		if FileAccess.file_exists(overhaul): navigation_revision += ":overhaul:" + FileAccess.get_md5(overhaul)
	# The town and both street dressing sets also move static bodies outside zone subtrees.
	for solid: String in ["world/towns/horseville/pad_lifts.json", "world/cantertown/street_dress.json", "world/cloudsdale/street_dress.json"]:
		var placement := "res://" + solid
		if FileAccess.file_exists(placement): navigation_revision += ":street:" + solid + ":" + FileAccess.get_md5(placement)
	# The town at its density (town_plan.gd): its own scene and gardens.
	var density: String = preload("res://world/towns/horseville/town_plan.gd").mounted_density()
	navigation_revision += ":street-boxes:" + preload("res://world/props/show_dressing/solid_layout.gd").revision(density)
	if density != "high":
		for path: String in ["res://world/towns/horseville/town_%s.tscn" % density, "res://world/props/horseville_kit/density/%s.json" % density,
				"res://world/props/horseville/town_trees_%s.scn" % density]:
			if FileAccess.file_exists(path): navigation_revision += ":density:" + FileAccess.get_md5(path)
	# Keep the park when its plot is empty. Restore each saved house's
	# original grade before collision is built, also after a window move.
	var cottage_ids: Array = preload("res://world/towns/horseville/town_plan.gd").restored_homes()
	if not cottage_ids.is_empty():
		var catalogue: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://world/towns/horseville/density/cottage_pads.json"))
		var pads: Dictionary = catalogue.get(density, {})
		var occupied := {}
		for address: String in cottage_ids:
			var plot := address.trim_suffix("_home")
			if pads.has(plot): occupied[plot] = pads[plot]
		if not occupied.is_empty():
			set_meta(&"cottage_pads", occupied)
			navigation_revision += ":pads:" + JSON.stringify(occupied).md5_text()
	var ground_suffix := "" if density == "high" else "_" + density
	for region: String in ["-1_-1", "0_-1", "-1_0", "0_0"]:
		var ground := "res://world/terrain/sculpt/%s/horseville_overhaul_20261113%s/height.f32" % [region, ground_suffix]
		if FileAccess.file_exists(ground): navigation_revision += ":ground:" + FileAccess.get_md5(ground)
	for design: String in ["a", "b", "c", "d", "e", "f", "g", "h"]:
		var background := "res://world/towns/horseville/background/house_" + design + "_bg.scn"
		if FileAccess.file_exists(background): navigation_revision += ":background:" + FileAccess.get_md5(background)
	for dependency: String in ["rnl_hall.scn", "hall_interior.gd"]:
		var path := "res://world/buildings/town_hall/" + dependency
		if FileAccess.file_exists(path): navigation_revision += ":town-hall:" + FileAccess.get_md5(path)
	for dependency: String in ["barn.scn", "barn_interior.gd"]:
		var path := "res://world/buildings/barn/" + dependency
		if FileAccess.file_exists(path): navigation_revision += ":barn:" + FileAccess.get_md5(path)
	# The loaded Barn floor follows this room surface when the matching shell is installed.
	if FileAccess.file_exists("res://world/buildings/show_rooms/barn.res"):
		navigation_revision += ":barn-room:" + FileAccess.get_md5("res://world/buildings/show_rooms/barn.res")
	navigation_revision += ":houses:"+_house_revision(FileAccess.get_md5("res://world/buildings/browser_houses.json"))
	navigation_revision += ":pub:"+FileAccess.get_md5("res://world/buildings/public_house/wayside.scn")+FileAccess.get_md5("res://world/buildings/public_house/public_house.gd")
	if FileAccess.file_exists("res://world/towns/horseville/stair_approaches.scn"):
		navigation_revision += ":stairs:"+FileAccess.get_md5("res://world/towns/horseville/stair_approaches.scn")
	# The window JSONs describe authoring cuts. The packed houses own the frames,
	# latches, floors and shell collision. B, C and D are instances of other scenes.
	for house: String in ["house_a.scn", "house_a.tscn", "house_b.tscn", "house_c.tscn", "house_d.tscn", "house_e.scn", "house_f.scn", "house_g.scn", "house_h.scn"]:
		var prefab := "res://world/towns/horseville/" + house
		navigation_revision += ":house:" + (FileAccess.get_md5(prefab) if FileAccess.file_exists(prefab) else _packed_navigation_digest(prefab))
	for part: String in ["house_b/house_b_structure.scn", "house_c/house_c_automatic.scn", "house_d/house_d_structure.scn", "house_nav_ceiling.gd", "show_rooms/room_art.gd", "stair_brush.gd"]:
		var structure := "res://world/buildings/" + part
		navigation_revision += ":structure:" + (FileAccess.get_md5(structure) if FileAccess.file_exists(structure) else _packed_navigation_digest(structure))
	var ceilings := preload("res://world/buildings/house_nav_ceiling.gd")
	navigation_revision += ":roof-cut:" + (str(ceilings.above_floor) if ceilings.ENABLED else "off")
	navigation_revision += ":beds:"+FileAccess.get_md5("res://world/buildings/house_interior.gd")
	navigation_revision += ":shell-repairs:"+FileAccess.get_md5("res://world/interiors/shell_repairs.gd")+FileAccess.get_md5("res://world/interiors/shell_repairs/g_collision.res")+FileAccess.get_md5("res://world/interiors/shell_repairs/c_collision.res")
	navigation_revision += ":a-inner-wall:"+FileAccess.get_md5("res://world/interiors/shell_repairs/a_inner_wall.gd")+FileAccess.get_md5("res://world/interiors/shell_repairs/a_inner_collision.scn")+FileAccess.get_md5("res://world/interiors/shell_repairs/a_window_parts.gd")+FileAccess.get_md5("res://world/interiors/shell_repairs/a_window_parts.json")
	navigation_revision += ":mare-home-lining:"+FileAccess.get_md5("res://world/interiors/mare_home_lining.gd")
	for design: String in ["house_a", "house_b", "house_c", "house_d", "house_e", "house_f", "house_g", "house_h"]:
		var lining := "res://world/interiors/linings/" + design + "_lining.scn"
		if FileAccess.file_exists(lining): navigation_revision += ":lining:" + FileAccess.get_md5(lining)
		var plan := "res://world/interiors/linings/" + design + "_lining.json"
		if FileAccess.file_exists(plan): navigation_revision += ":room:" + FileAccess.get_md5(plan)
		var closed := "res://world/interiors/horseville/scenery/" + design + "_bg.scn"
		if FileAccess.file_exists(closed): navigation_revision += ":closed:" + FileAccess.get_md5(closed)
	# Collision now follows each plot's lean. The closed models and their
	# sloping porches take the place of the old scenery boxes.
	for part: String in ["street_shell.gd", "house_lean.gd", "chimney.gd", "chimneys.res", "approaches.res", "cottage_access.gd", "room_plan.gd", "room_layout.gd", "fittings.gd", "bed_fitting.gd", "loft_plan.gd", "wall_bays.json"]:
		navigation_revision += ":cottage:" + FileAccess.get_md5("res://world/interiors/horseville/" + part)
	navigation_revision += ":linings-approved:" + FileAccess.get_md5("res://world/interiors/linings/approved.json")
	# The kit supplies bounds and trimeshes. Journal, cabinet and chimney solids
	# come from separate meshes. A shelf reservation can change a whole layout.
	for part: String in ["kit.res", "souvenirs.res", "cabinets.res", "cabinets.gd", "inkwell.res", "show_chimneys.res", "site_keys.json"]:
		var fitting := "res://world/interiors/horseville/" + part
		navigation_revision += ":fitting:" + (FileAccess.get_md5(fitting) if FileAccess.file_exists(fitting) else _packed_navigation_digest(fitting))
	navigation_revision += ":model-sizes:" + _furniture_size_revision()
	# Furniture stands in every house and blocks walking there.
	navigation_revision += ":furniture:"+FileAccess.get_md5("res://world/interiors/interior_furnisher.gd")+FileAccess.get_md5("res://world/interiors/interior_kit.json")
	# These helpers now own geometry, beds and routing formerly in the hashed facades.
	for dependency: String in ["authored_home.gd", "homes.json", "house_shell_ops.gd", "house_floor_fit.gd", "house_beds.gd", "interior_range.gd", "house_routing.gd", "cottage_paths.gd", "indoor_route_graph.gd", "stair_path_follower.gd", "bed_slot.gd"]:
		navigation_revision += ":home-helper:" + FileAccess.get_md5("res://world/buildings/" + dependency)
	for dependency: String in ["furniture_assets.gd", "furnish_style.gd", "occupancy_grid.gd", "furnish_candidates.gd", "furnish_surfaces.gd"]:
		navigation_revision += ":furniture-helper:" + FileAccess.get_md5("res://world/interiors/" + dependency)
	for dependency: String in ["world/cooking/cooking_fit.gd", "world/cooking/cooking_tools.scn", "world/props/household/kitchen-island.glb", "world/props/household/compact-kitchen.scn"]:
		navigation_revision += ":cooking:" + FileAccess.get_md5("res://" + dependency)
	navigation_revision += ":seats:"+FileAccess.get_md5("res://world/life/seating.gd")
	# Walk-in shops replace filled scenery collision and add furnished rooms.
	# Two current bed meshes determine mattress support. The display counters
	# have separate boxes in showcase.gd, independent of their painted meshes.
	for dependency: String in ["boutique.gd", "shell.gd", "layout.gd", "architecture.gd", "window_reveals.gd", "interior.gd", "props.gd", "home.gd", "shelves.gd", "shelves.scn", "atelier/approach.scn", "atelier/lacquer.res", "showcase.gd", "couture/mulberry.res", "couture/clover.res"]:
		var boutique := "res://world/buildings/boutique/" + dependency
		navigation_revision += ":boutique:" + (FileAccess.get_md5(boutique) if FileAccess.file_exists(boutique) else _packed_navigation_digest(boutique))
	for part: String in ["golden_oak/crown_fill.json", "golden_oak/furniture_kit.gd", "golden_oak/furniture_shelves.gd", "golden_oak/windows.gd", "cloudominium/architecture.gd", "cloudominium/architecture_mesh.gd", "cloudominium/architecture_stair.gd", "cloudominium/furniture_shapes.gd", "cloudominium/layout.gd", "cloudominium/shell.gd"]:
		var room := "res://world/buildings/" + part
		navigation_revision += ":room-solid:" + (FileAccess.get_md5(room) if FileAccess.file_exists(room) else _packed_navigation_digest(room))
	for dependency: String in ["res://world/buildings/sugarcube/rnl_bakery.scn", "res://world/buildings/sugarcube/bakery_interior.gd", "res://world/towns/horseville/sugarcube.scn", "res://world/buildings/golden_oak/home.gd", "res://world/buildings/golden_oak/shell.gd", "res://world/buildings/cloudominium/home.gd"]:
		if FileAccess.file_exists(dependency): navigation_revision += ":bakery:" + FileAccess.get_md5(dependency)
	for dependency:String in ["furniture.gd", "furniture_beds.gd", "furniture_lounge.gd", "furniture_music.gd", "furniture_display.gd", "architecture_ornament.gd", "room_props.gd", "models/room_pack/rd_lamp.scn"]:
		navigation_revision += ":cloudominium:"+FileAccess.get_md5("res://world/buildings/cloudominium/"+dependency)
	navigation_revision += ":physical-lamp:"+FileAccess.get_md5("res://world/props/lamps/lamp.gd")
	navigation_revision += ":wagon:"+FileAccess.get_md5("res://world/buildings/trixie_wagon.gd")+FileAccess.get_md5("res://world/buildings/wagon_visit.gd")
	navigation_revision += ":zecora-hut:"+FileAccess.get_md5("res://world/buildings/zecora/zecora_hut.gd")+FileAccess.get_md5("res://world/buildings/zecora/assets/shell.glb")
	for dependency: String in ["cottage.gd", "cottage_home.gd", "geometry.json", "shell.res"]:
		navigation_revision += ":flustershy:" + FileAccess.get_md5("res://world/buildings/flustershy/" + dependency)
	# The fitted room, solid set props and seating frames are measured from these imports.
	for model: String in ["cottage_interior", "small_table", "sofa_long", "armchair", "standing_lamp", "bird_cage", "desk", "chest", "kitchen_table", "kitchen_bench"]:
		var set_model := "res://world/buildings/flustershy/interior/" + model + ".glb"
		var imported := _packed_navigation_digest(set_model)
		navigation_revision += ":cottage-set:" + (imported if not imported.is_empty() else FileAccess.get_md5(set_model))
	for mesh: String in ["rnl_rarityboutique/mesh_0_gate_solid.res", "rnl_snazzys_fluttershy_cottage/mesh_0.res", "rnl_trixie_wagon/mesh_0.res"]:
		navigation_revision += ":shell-solid:" + FileAccess.get_md5("res://world/props/rnl/" + mesh)
	navigation_revision += ":river-dock:"+FileAccess.get_md5("res://world/minigames/fishing/fishing_dock.gd")+FileAccess.get_md5("res://world/minigames/fishing/dock_spec.json")
	for prop: String in ["outdoor_props", "bench", "table", "streetlamp", "flowerbed", "daisy", "town_trees", "rnl_scenery", "pony_bed"]:
		var prop_path := "res://world/props/horseville/"+prop+".scn"
		if FileAccess.file_exists(prop_path): navigation_revision += ":props:"+FileAccess.get_md5(prop_path)
	# The inherited placement defaults move collision without rebuilding the base scene.
	# Horseville kit dressing blocks walking around houses, roads and lawns.
	navigation_revision += ":horseville-kit:"+FileAccess.get_md5("res://world/props/horseville_kit/placements.json")+FileAccess.get_md5("res://world/props/horseville_kit/kit_dressing.gd")+FileAccess.get_md5("res://world/props/horseville_kit/activity/fit.json")
	navigation_revision += ":scenery-defaults:"+FileAccess.get_md5("res://world/props/horseville/rnl_scenery_defaults.tscn")
	for dependency: String in ["market_stalls.gd", "stalls/produce_collision.res", "stalls/bakery_collision.res", "stalls/pantry_collision.res", "stalls/goods_collision.res", "stalls/furniture_collision.res"]:
		navigation_revision += ":market:" + FileAccess.get_md5("res://world/shop/" + dependency)
	for source: String in ["interiors/furnish_lamps.gd", "props/lamps/kit_lamp.gd", "props/horseville_kit/kit_fits.gd", "props/horseville_kit/kit_lifts.gd", "props/rubbish_bin.gd", "props/rubbish_bins.gd"]:
		var prop_script := "res://world/" + source
		navigation_revision += ":prop-solid:" + (FileAccess.get_md5(prop_script) if FileAccess.file_exists(prop_script) else _packed_navigation_digest(prop_script))
	for lamp: String in ["table_lamp", "side_table_lamp", "cone_lamp", "pendant", "wall_sconce", "candle_niche", "wall_lantern"]:
		var light_model := "res://world/props/lamps/kit/" + lamp + ".glb"
		var imported := _packed_navigation_digest(light_model)
		navigation_revision += ":lamp-solid:" + (imported if not imported.is_empty() else FileAccess.get_md5(light_model))
	biomes = preload("res://world/biomes/biome_field.gd").new()
	add_to_group("world_terrain")
	# Terrain3D only accepts these once it is in the tree.
	half_res = _tier_texel_m() >= 2.0 and DirAccess.dir_exists_absolute(HALF_DATA_DIR) and not DirAccess.get_files_at(HALF_DATA_DIR).is_empty()
	var texels := TEXELS / 2 if half_res else TEXELS
	terrain.region_size = texels
	terrain.vertex_spacing = float(REGION) / float(texels)
	if half_res: navigation_revision += ":half-res"
	terrain.collision_layer = 1
	terrain.collision_mask = 0
	terrain.material.world_background = 0  # NONE: nothing outside the imported regions
	# Use Terrain3D's native cliff projection, including oblique hills (no custom
	# per-pixel noise/displacement or extra terrain render pass).
	terrain.material.set_shader_param("enable_projection", true)
	terrain.material.set_shader_param("projection_threshold", 0.85)
	_apply_quality(0)
	var quality := get_node_or_null("/root/Quality")
	if quality != null and not quality.preset_changed.is_connected(_apply_quality): quality.preset_changed.connect(_apply_quality)
	if quality != null and not quality.preset_changed.is_connected(_apply_window): quality.preset_changed.connect(_apply_window)
	terrain.assets = _build_assets()
	terrain.material.set_shader_param("macro_variation1", Color(0.90, 0.95, 0.86))
	terrain.material.set_shader_param("macro_variation2", Color(1.0, 0.98, 0.92))
	preload("res://world/terrain/gaea_material.gd").apply(terrain, _flat_normal_texture)
	FLAT_COLOUR.wear(terrain)
	# The ground's look worked out once and kept (2026-12-25).
	preload("res://world/terrain/ground_store.gd").wear(self, terrain)
	# The whole island past the loaded terrain, on every tier (2026-11-30).
	var far_land := preload("res://world/terrain/far_landscape.gd").new()
	var near_shader: Shader = terrain.material.shader_override
	far_land.painted_fields = near_shader != null and near_shader.code.contains("ALBEDO = show_ground(")
	far_land.name = "FarLandscape"; add_child(far_land)
	if has_data():
		_region_files = _scan_regions(active_data_dir())
		window_m = _tier_window()
		# A camera may already be drawing before the first process tick.
		if not far_land.is_queued_for_deletion(): far_land.place_rings()
		if window_m > 0.0:
			print("[terrain] world terrain: %d regions on disk%s, window %.0f m (loaded on focus)" % [_region_files.size(), " (half-res)" if half_res else "", window_m])
		else:
			terrain.data_directory = active_data_dir()
			var cells: Array = terrain.data.get_region_locations()
			var mountain := CANTER_GROUND.apply(terrain.data, cells, half_res)
			var fields := STREAM_GROUND.apply(terrain.data, cells, half_res)
			fields |= RAIL_GROUND.apply(terrain.data, cells, half_res)
			if mountain > 0 or fields & 1: terrain.data.update_maps(0, false, false)
			if fields & 2: terrain.data.update_maps(1, false, false)
			print("[terrain] world terrain: %d regions%s" % [terrain.data.get_region_count(), " (half-res)" if half_res else ""])
			FLAT_COLOUR.drop(terrain)
	biome_surfaces = preload("res://world/biomes/surface_store.gd").new(terrain, region_source)
	if not half_res: biome_surfaces.load_saved()  # baked into the half-res regions
	var vegetation_color: Node=load("res://world/foliage/vegetation_color_field.gd").new()
	vegetation_color.name="VegetationColor";add_child(vegetation_color);vegetation_color.bind(self)
	# Applied sculpt overlays load before collision/navigation; generated resources stay intact.
	var sculptor: Node = null
	if not half_res:  # the half-res regions carry the published sculpt already
		sculptor = load("res://world/terrain/terrain_sculptor.gd").new()
		sculptor.name = "TerrainSculptor"; add_child(sculptor); sculptor.bind(self, false)
	if window_m <= 0.0 and terrain.data != null:
		preload("res://world/terrain/resident_bytes.gd").share(terrain.data, _region_files.keys())
	var sculpt_index := "res://world/terrain/sculpt/index.json"
	if FileAccess.file_exists(sculpt_index): navigation_revision += ":" + FileAccess.get_md5(sculpt_index)
	# Global WorldWater is outside each zone's mesh subtree. Its canal boundary
	# still changes dry-bank routes, so include its authored input in zone caches.
	navigation_revision += ":canals:" + FileAccess.get_md5("res://world/water/horseville_canals.json")
	# Collision: heightmap shapes are cheap (4 MB per 1024 m region), so a small world or a
	# headless run (no camera for the dynamic window to follow) gets full collision; the big
	# world uses the dynamic window around the camera and the walk grid's height queries.
	var regions: int = terrain.data.get_region_count() if terrain.data != null else 0
	var headless := DisplayServer.get_name() == "headless"
	if not collision_enabled:
		terrain.collision_mode = 0  # DISABLED
	elif headless or (regions <= FULL_COLLISION_REGIONS and window_m <= 0.0):
		terrain.collision_mode = 3  # FULL_GAME
	else:
		terrain.collision_mode = 1  # DYNAMIC_GAME
	# Mount the district before the first foliage and navigation queries.
	_mount_district()
	if not headless and not ("--biome-foliage-off" in preload("res://world/dev_tools.gd").user_args()):
		var foliage := preload("res://world/foliage/biome_foliage.gd").new()
		foliage.name = "BiomeFoliage"; add_child(foliage)
		if "--terrain-grass-off" not in preload("res://world/dev_tools.gd").user_args():
			var grass: Node = load("res://world/foliage/grass/ground_grass.gd").new()
			grass.name = "GroundGrass"; add_child(grass)
	var placed: Node = load("res://world/props/model_placements.gd").new()
	placed.terrain_data = terrain.data
	placed.name = "ModelPlacements"; add_child(placed)
	placed.bounds_changed.connect(_model_bounds_changed)
	if sculptor != null: sculptor.height_changed.connect(placed.refresh_surface_contacts)
	placed.load_saved(false); placed.sync()

func _model_bounds_changed(bounds: AABB) -> void:
	var area := Rect2(Vector2(bounds.position.x, bounds.position.z), Vector2(bounds.size.x, bounds.size.z))
	var grass := get_node_or_null("GroundGrass")
	if grass != null: grass.notify_terrain_changed(area)
	var foliage := get_node_or_null("BiomeFoliage")
	if foliage != null: foliage._rebuild_generated(area, 1.0)
	for service in get_tree().get_nodes_in_group("pony_navigation"):
		if service.has_method("notify_geometry_changed"): service.notify_geometry_changed(bounds)


## The tier's window. Read through Settings: Quality applies the stored preset deferred, after
## the world's own _ready has already needed the ground. Headless fixtures keep everything.
func _tier_window(preset_index: int = -1) -> float:
	# Lane memory 2026-11-21: fixtures and the picture pairs for a High window pass
	# --terrain-window=<metres> (0 = whole world); it wins over the tier, headless included.
	_high_window = false
	var forced := _forced_window()
	if forced >= 0.0: return forced
	if DisplayServer.get_name() == "headless": return 0.0
	var quality := get_node_or_null("/root/Quality")
	var settings := get_node_or_null("/root/Settings")
	if quality == null: return 0.0
	var index: int = preset_index if preset_index >= 0 else quality.preset
	if preset_index < 0 and settings != null:
		var names: Array = quality.PRESET_NAMES
		var chosen := str(settings.get_value("video/quality"))
		var stored := names.find(str(settings.get_value("video/quality_base")) if chosen == "Custom" else chosen)
		if stored >= 0: index = stored
	# A missing survey or a mod disabling the far layer must not expose an
	# empty horizon in a High world. Explicit diagnostic windows still win.
	if quality.PRESET_NAMES[index] == "High":
		var far_land := get_node_or_null("FarLandscape")
		if far_land == null or far_land.is_queued_for_deletion() or not far_land.has_node("Ring0"): return 0.0
		_high_window = not "--shared-vram" in OS.get_cmdline_user_args()
	return shared_window(float(quality.CONFIG[index].get("terrain_window_m", 0.0)), OS.get_cmdline_user_args())


## Share memory with local speech without changing the saved tier. Keep
## a shorter reach when a low-memory preset already asks for one. Explicit
## terrain windows take precedence above. FarLandscape covers the rest.
static func shared_window(metres:float,args:PackedStringArray)->float:
	if not "--shared-vram" in args:return metres
	return minf(metres,3200.) if metres>0. else 3200.


static func _forced_window() -> float:
	for arg: String in preload("res://world/dev_tools.gd").user_args():
		if arg.begins_with("--terrain-window="): return maxf(0.0, float(arg.trim_prefix("--terrain-window=")))
	return -1.0


## Tier changed in-game: a window tier drops the far regions on the next focus; a
## whole-world tier loads everything back.
func _apply_window(preset: int) -> void:
	var previous_high := _high_window
	var wanted := _tier_window(preset)
	if is_equal_approx(wanted, window_m) and previous_high == _high_window: return
	window_m = wanted
	_window_center = Vector2i(1 << 20, 1 << 20)
	if _reads != null: _reads.stop()
	if _stream_pages != null: _stream_pages.invalidate()
	if window_m <= 0.0 and terrain.data != null:
		var missing: Array = []
		for loc in _region_files:
			if not terrain.data.has_region(loc): missing.append(loc)
		if not missing.is_empty():
			_load_regions(missing)
			CANTER_GROUND.apply(terrain.data,missing,half_res)
			STREAM_GROUND.apply(terrain.data, missing, half_res)
			RAIL_GROUND.apply(terrain.data, missing, half_res)
			terrain.data.update_maps(); _apply_overlays(missing)
			preload("res://world/terrain/resident_bytes.gd").share(terrain.data, missing)
			regions_loaded.emit(missing)
		print("[terrain] whole world resident: %d regions" % terrain.data.get_region_count())
		FLAT_COLOUR.drop(terrain)
	_window_poll = 0.0


func _process(delta: float) -> void:
	if window_m <= 0.0: return
	# A loaded save, spectator camera or teleport can move without first
	# calling focus(). The far rings follow the current camera every frame.
	var camera := get_viewport().get_camera_3d()
	var manager := get_node_or_null("/root/ZoneManager")
	var anchor: Node3D = manager.anchor if manager != null and "anchor" in manager else null
	if not is_instance_valid(anchor) or not anchor.is_inside_tree(): anchor = null
	var eye: Node3D = camera if camera != null else anchor
	if eye == null: return
	var here := eye.global_position
	if not here.is_finite(): return
	var at := Vector2(here.x, here.z)
	var other := Vector2.INF
	if anchor != null and anchor != eye:
		var player := anchor.global_position
		if player.is_finite(): other = Vector2(player.x, player.z)
	_fit_window(at, other)
	_window_poll -= delta
	if _window_poll > 0.0: return
	_window_poll = WINDOW_POLL
	if _reads != null and terrain.data != null:
		_reads.predict(at, _window_center, float(REGION), window_m if _local_radius > 4200.0 else _local_radius, active_data_dir(), _region_files, terrain.data)


## Explicit travel callers need the destination synchronously, before moving
## the body. The next frame reconciles it with the current camera and player.
func focus(pos: Vector3) -> void:
	if window_m <= 0.0 or not pos.is_finite(): return
	_fit_window(Vector2(pos.x, pos.z), Vector2.INF)


## The published map supplies the town positions, including replacements.
## Keep the normal moving window when data is absent or these towns no
## longer fit together. Only the desktop partial uploader uses this reserve.
func _town_window(at: Vector2, other: Vector2) -> bool:
	if _stream_pages == null: return false
	_stream_pages.preferred_capacity = 0
	if not _high_window or half_res or not is_equal_approx(window_m, 4500.0): return false
	if _town_centres.is_empty():
		for id: String in ["horseville", "cantertown", "cloudsdale"]:
			var p := WorldLayout.center(id)
			if p.is_finite(): _town_centres.append(Vector2(p.x, p.z))
		if _town_centres.size() == 3:
			for loc: Vector2i in _region_files:
				for point in _town_centres:
					if _region_distance(loc, point) <= TOWN_RADIUS:
						_town_cells[loc] = true
						break
	if _town_cells.is_empty() or _town_cells.size() > TOWN_SLOTS: return false
	_stream_pages.preferred_capacity = TOWN_SLOTS
	var near := INF
	var player := INF
	for point in _town_centres:
		near = minf(near, at.distance_to(point))
		if other.is_finite(): player = minf(player, other.distance_to(point))
	if other.is_finite(): near = maxf(near, player)
	# Hold 4.2 km at either view within town. Graduate back to 4.5 km
	# over the next 600 m instead of loading an extra ring in one frame.
	if near >= 1000.0: return false
	_local_radius = 4200.0 + maxf(0.0, near - 400.0) * .5
	# Preserve 300 m of overlap even at the furthest point in a 32 m
	# snap cell. A moving camera refits more often in the shared area.
	_refit = minf(_refit, _local_radius - window_m * .85 - 325.0)
	return true


func _fit_window(at: Vector2, other: Vector2) -> void:
	if terrain.data == null: return
	var center := Vector2i((at / float(REGION)).floor())
	var reach := _refit
	if center == _window_center and at.distance_squared_to(_window_origin) < reach * reach:
		if other == _window_anchor or other.distance_squared_to(_window_anchor) < reach * reach: return
	var jump := at.distance_squared_to(_window_origin) > float(REGION * REGION)
	_window_center = center
	_window_origin = at
	_window_anchor = other
	if _stream_pages == null and _reads == null and DisplayServer.get_name()!="headless":
		var flags:=OS.get_cmdline_user_args()
		# In embedded spectator mode the root window is flat even when
		# the player's own viewport is still drawing to a headset.
		var player_view := preload("res://world/player_view.gd").viewport(self)
		var desktop := OS.get_name() == "Linux" and not get_viewport().use_xr \
				and player_view != null and not player_view.use_xr and RenderingServer.get_rendering_device() != null
		if (desktop or "--terrain-stream" in flags) and not "--terrain-stream=off" in flags:
			if not "--terrain-upload=all" in flags:_stream_pages=preload("res://world/terrain/window_textures.gd").new()
			if _parallel_loads and not "--terrain-prefetch=off" in flags:_reads=preload("res://world/terrain/region_reads.gd").new()
	_local_radius = window_m
	_refit = window_m * WINDOW_REFIT
	var in_town := _town_window(at, other)
	var t0 := Time.get_ticks_usec()
	var added: Array = []
	var retired: Array[Vector2i] = []
	var spare: Array[Vector2i] = []
	# Plan the entire move before remove_regionl mutates the native list.
	# has_region() still uses old numeric IDs until the map update.
	var resident: Array = terrain.data.get_region_locations()
	for loc: Vector2i in resident:
		var distance := _window_distance(loc, at, other)
		if distance <= _local_radius: continue
		if distance <= window_m + WINDOW_SLACK or (in_town and _town_cells.has(loc)): spare.append(loc)
		else: retired.append(loc)
	for loc: Vector2i in _region_files:
		if _window_distance(loc, at, other) <= _local_radius and not resident.has(loc):
			added.append(loc)
	# Warm the shared pages on the initial focus or a cross-map arrival.
	# Local walking only requests newly needed pages. Keep some room for
	# active movement even when the layout is different in a content pack.
	if in_town and (resident.is_empty() or jump):
		var room := TOWN_SLOTS - (resident.size() - retired.size() - spare.size() + added.size())
		for loc: Vector2i in _town_cells:
			if room <= 0: break
			if resident.has(loc) or added.has(loc): continue
			added.append(loc)
			room -= 1
	# A High arrival may exceed the reserved texture depth by a few old
	# tiles. Evict the farthest optional tiles first. Never omit a tile
	# within reach of either view, even if that requires new arrays.
	if _high_window and _stream_pages != null and not spare.is_empty():
		var slots := int(_stream_pages.stats.get("capacity", 0))
		if in_town: slots = TOWN_SLOTS
		var excess := resident.size() - retired.size() + added.size() - slots
		if excess > 0 and excess <= spare.size():
			spare.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
				if in_town and _town_cells.has(a) != _town_cells.has(b): return not _town_cells.has(a)
				return _window_distance(a, at, other) > _window_distance(b, at, other))
			for i in excess: retired.append(spare[i])
	var removed := retired.size()
	if added.is_empty() and removed == 0: return
	for loc: Vector2i in retired:
		terrain.data.remove_regionl(loc, false)
		_forget(loc)
	var read_begin:=Time.get_ticks_usec()
	var prepared:Dictionary={}
	_load_regions(added, prepared, _high_window)
	var read_end:=Time.get_ticks_usec()
	# Markers introduced by the authored stamps are consumed by this same
	# upload. Preserve any edit another owner was already holding.
	var stamped:Array=[]
	var pending:Array=[]
	for loc:Vector2i in added:
		var loaded:Object=terrain.data.get_region(loc)
		if loaded!=null and prepared.get(loc)==loaded.get_instance_id():continue
		pending.append(loc)
		if _stream_pages!=null and loaded!=null and not loaded.is_edited():stamped.append(loaded)
	CANTER_GROUND.apply(terrain.data,pending,half_res)
	STREAM_GROUND.apply(terrain.data,pending,half_res)
	RAIL_GROUND.apply(terrain.data,pending,half_res)
	for region:Object in stamped:
		if region.is_edited():region.set_edited(false)
	var t1 := Time.get_ticks_usec()
	# Deleted regions keep their CPU maps for the editor's save path; the game never saves.
	var all: Dictionary = terrain.data.get_regions_all()
	for loc in all.keys():
		var region: Object = all[loc]
		if region != null and region.has_method("is_deleted") and region.is_deleted(): all.erase(loc)
	var plain := FLAT_COLOUR.share(terrain, added)
	if FLAT_COLOUR.small and not plain and _stream_pages != null: _stream_pages.invalidate()
	if _stream_pages!=null:
		_stream_pages.publish(terrain.data)
	else: terrain.data.update_maps()
	FLAT_COLOUR.shrink(terrain, plain)
	var t2 := Time.get_ticks_usec()
	if not added.is_empty():
		_apply_overlays(added)
		if _high_window: preload("res://world/terrain/resident_bytes.gd").share(terrain.data, added)
	var t3 := Time.get_ticks_usec()
	var collision: Object = terrain.get_collision() if terrain.has_method("get_collision") else null
	if collision != null and collision.has_method("update"): collision.update(true)
	var t4 := Time.get_ticks_usec()
	print("[terrain] window at %s: %d regions resident (+%d -%d)" % [center, terrain.data.get_region_count(), added.size(), removed])
	regions_loaded.emit(added)
	# Lane memory 2026-11-21: what one window move costs, by stage (read by fixtures).
	window_stats = {"moves": int(window_stats.get("moves", 0)) + 1, "added": added.size(), "removed": removed,
		"read_ms":(read_end-read_begin)*.001,"stamps_ms":(t1-read_end)*.001,
		"prepared":added.size()-pending.size(),"cells_added":added.duplicate(), "stream": _stream_pages.stats if _stream_pages!=null else {},
		"hits": _reads.hits if _reads!=null else 0, "reads": _reads.scheduled if _reads!=null else 0,
		"regions": terrain.data.get_region_count(), "load_ms": (t1 - t0) / 1000.0, "update_maps_ms": (t2 - t1) / 1000.0,
		"overlays_ms": (t3 - t2) / 1000.0, "collision_ms": (t4 - t3) / 1000.0, "signal_ms": (Time.get_ticks_usec() - t4) / 1000.0}


## Decode independent resources on the pool. Terrain3D owns installation, in
## the same region order as its synchronous load_region() path.
func _load_regions(locations: Array, prepared: Dictionary = {}, prepare_demand := false) -> void:
	var folder := active_data_dir()
	if locations.is_empty(): return
	if not _parallel_loads or (locations.size() == 1 and (_reads == null or _region_version < 0.)):
		for loc: Vector2i in locations: terrain.data.load_region(loc, folder, false)
		return
	var first := 0
	if _region_version < 0.0:
		# Let this build of Terrain3D establish its region format and size.
		var loc: Vector2i = locations[0]
		terrain.data.load_region(loc, folder, false)
		var seed_region: Object = terrain.data.get_region(loc)
		if seed_region != null: _region_version = seed_region.get_version()
		first = 1
	# A direct cut has little time to predict. Reuse idle read-ahead
	# slots for its cold tasks, within the existing 4 + 8 decoder budget.
	# Observe the configured pool size and leave room for other owners.
	var batch := REGION_LOAD_BATCH
	if prepare_demand and _reads != null and locations.size() - first > batch:
		var workers := int(ProjectSettings.get_setting("threading/worker_pool/max_threads", -1))
		if workers < 0: workers = OS.get_processor_count()
		batch = clampi(workers / 2, batch, batch + int(_reads.unused_slots()))
	for start in range(first, locations.size(), batch):
		var count := mini(batch, locations.size() - start)
		var paths := PackedStringArray()
		var decoded: Array[Resource] = []
		decoded.resize(count)
		# A cold batch prepares independent images in the same order as a hit.
		# Takeover, installation and the published overlays stay on this thread.
		var demand: Array[RefCounted] = []
		if prepare_demand and _reads != null and count > 1: demand.resize(count)
		var cold := 0
		for i in count:
			var loc: Vector2i = locations[start + i]
			paths.append(folder.path_join(_region_files[loc]))
			if _reads != null: decoded[i] = _reads.take(paths[i], prepared)
			if decoded[i] != null: continue
			cold += 1
			if not demand.is_empty(): demand[i] = _reads.detached_read(paths[i], loc, half_res)
		var job := -1
		if cold > 0 and count > 1:
			var tasks := count - 1 if not demand.is_empty() else -1
			job = WorkerThreadPool.add_group_task(_decode_region.bind(paths, decoded, 1, demand), count - 1, tasks, true, "Terrain region load")
		_decode_region(0, paths, decoded, 0, demand)
		if job >= 0: WorkerThreadPool.wait_for_group_task_completion(job)
		for i in count:
			var loc: Vector2i = locations[start + i]
			var region: Resource = decoded[i]
			if _region_version < 0.0 or region == null or region.get_region_size() != terrain.region_size:
				terrain.data.load_region(loc, folder, false)
				continue
			if not demand.is_empty() and demand[i] != null and demand[i].ready:
				prepared[loc] = region.get_instance_id()
			region.take_over_path(paths[i])
			region.set_location(loc)
			region.set_version(_region_version)
			terrain.data.add_region(region, false)


static func _decode_region(index: int, paths: PackedStringArray, decoded: Array[Resource], offset: int, demand: Array[RefCounted] = []) -> void:
	var i := index + offset
	if decoded[i] != null: return
	if not demand.is_empty() and demand[i] != null:
		demand[i].decode()
		decoded[i] = demand[i].result
	else:
		decoded[i] = ResourceLoader.load(paths[i], "Terrain3DRegion", ResourceLoader.CACHE_MODE_IGNORE)


## Sculpt heights, authored biome controls, prop contacts and walk-grid columns for regions
## that just came in; nothing else knows a region was missing before.
func _apply_overlays(locations: Array) -> void:
	var sculptor := get_node_or_null("TerrainSculptor")
	if sculptor != null: sculptor.load_saved(false, locations)
	if biome_surfaces != null and not half_res: biome_surfaces.load_saved(false, locations)
	var placed := get_node_or_null("ModelPlacements")
	if placed != null and placed.has_method("refresh_surface_contacts"): placed.refresh_surface_contacts()
	for service in get_tree().get_nodes_in_group("pony_navigation"):
		if not service.has_method("notify_geometry_changed"): continue
		for loc in locations:
			service.notify_geometry_changed(AABB(Vector3(loc.x * REGION, -10000, loc.y * REGION), Vector3(REGION, 20000, REGION)))


func _forget(loc: Vector2i) -> void:
	var sculptor := get_node_or_null("TerrainSculptor")
	if sculptor != null and sculptor.has_method("forget"): sculptor.forget(loc)
	if biome_surfaces != null: biome_surfaces.forget(loc)


static func _window_distance(loc: Vector2i, at: Vector2, other: Vector2) -> float:
	var d := _region_distance(loc, at)
	return minf(d, _region_distance(loc, other)) if other.is_finite() else d


## Metres from `at` to the nearest edge of region `loc` (0 inside it).
static func _region_distance(loc: Vector2i, at: Vector2) -> float:
	var origin := Vector2(loc.x * REGION, loc.y * REGION)
	var nearest := Vector2(clampf(at.x, origin.x, origin.x + REGION), clampf(at.y, origin.y, origin.y + REGION))
	return at.distance_to(nearest)


## Terrain3D names regions terrain3d_XX_YY.res, with "-" replacing the separator before a
## negative coordinate: terrain3d_00-01.res is (0, -1).
func active_data_dir() -> String:
	return HALF_DATA_DIR if half_res else DATA_DIR


## The tier's terrain texel size in metres (1 full, 2 half-res), read like the window.
func _tier_texel_m() -> float:
	if DisplayServer.get_name() == "headless": return 1.0
	var quality := get_node_or_null("/root/Quality")
	var settings := get_node_or_null("/root/Settings")
	if quality == null: return 1.0
	var index: int = quality.preset
	if settings != null:
		var names: Array = quality.PRESET_NAMES
		var chosen := str(settings.get_value("video/quality"))
		var stored := names.find(str(settings.get_value("video/quality_base")) if chosen == "Custom" else chosen)
		if stored >= 0: index = stored
	return float(quality.CONFIG[index].get("terrain_texel_m", 1.0))


static func _scan_regions(dir: String = DATA_DIR) -> Dictionary:
	var found := {}
	var pattern := RegEx.create_from_string("^terrain3d([_-])(\\d+)([_-])(\\d+)\\.res$")
	for file in DirAccess.get_files_at(dir):
		var m := pattern.search(file)
		if m == null: continue
		var x := int(m.get_string(2)) * (-1 if m.get_string(1) == "-" else 1)
		var y := int(m.get_string(4)) * (-1 if m.get_string(3) == "-" else 1)
		found[Vector2i(x, y)] = file
	return found


func _exit_tree() -> void:
	if _reads!=null:_reads.stop()
	if instance == self:
		instance = null


func _build_assets() -> Object:
	var assets: Object = ClassDB.instantiate("Terrain3DAssets")
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEXTURES))
	if not (doc is Dictionary):
		return assets
	var list: Array = []
	# Terrain3D needs one compressed format for every layer: once any layer carries a painted
	# height (DXT5), the others get a flat mid height instead of opaque alpha (DXT1).
	var any_height := false
	for entry in doc.get("textures", []):
		any_height = any_height or bool(entry.get("height_alpha", false))
	for entry in doc.get("textures", []):
		var asset: Object = ClassDB.instantiate("Terrain3DTextureAsset")
		asset.name = String(entry.name)
		asset.id = int(entry.id)
		asset.uv_scale = float(entry.get("uv_scale", 0.1))
		var tint: Array = entry.get("albedo_color", [1.0, 1.0, 1.0])
		asset.albedo_color = Color(float(tint[0]), float(tint[1]), float(tint[2]))
		asset.detiling_rotation = float(entry.get("detiling_rotation", 0.0))
		asset.detiling_shift = float(entry.get("detiling_shift", 0.0))
		asset.albedo_texture = _load_albedo(String(entry.file), bool(entry.get("height_alpha", false)), any_height)
		# Terrain3D otherwise generates a raw RGBA8 flat normal per layer (5 MB each, 22 layers).
		asset.normal_texture = _flat_normal()
		list.append(asset)
	assets.set_texture_list(list)
	return assets


## Terrain3D packs every albedo into one texture array, so all of them must share one size
## and carry mipmaps. The native layer textures are mixed sizes without mipmaps, so they are
## loaded as images, resized and mipmapped here rather than through the import pipeline.
const ALBEDO_SIZE := 1024


func _load_albedo(path: String, height_alpha := false, flat_height := false) -> Texture2D:
	var image := preload("res://world/resource_image.gd").read(path)
	if image == null:
		push_warning("[terrain] missing texture %s" % path)
		image = Image.create(ALBEDO_SIZE, ALBEDO_SIZE, false, Image.FORMAT_RGBA8)
		image.fill(Color(0.4, 0.6, 0.3))
	if image.is_compressed():
		image.decompress()
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	# Terrain3D reads the albedo alpha as a height/blend channel; native textures with a stray
	# alpha (or none) must not turn black. Painted layers carry a real height (height_alpha).
	if not height_alpha:
		image.convert(Image.FORMAT_RGB8)
		image.convert(Image.FORMAT_RGBA8)
		if flat_height:
			var data := image.get_data()
			for i in range(3, data.size(), 4): data[i] = 128
			image.set_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, data)
	if image.get_width() != ALBEDO_SIZE or image.get_height() != ALBEDO_SIZE:
		image.resize(ALBEDO_SIZE, ALBEDO_SIZE, Image.INTERPOLATE_LANCZOS)
	# Every layer must share one format: DXT5 keeps the alpha height channel and costs a
	# quarter of RGBA8 in the packed array and in the kept source texture.
	return preload("res://world/resource_image.gd").upload(image)


static var _flat_normal_texture: ImageTexture


## One shared flat normal (alpha = roughness 1, Terrain3D's own default) in the albedo's
## size and DXT5 format, so the normal array packs compressed like the albedo array.
static func _flat_normal() -> ImageTexture:
	if _flat_normal_texture == null:
		var image := Image.create(ALBEDO_SIZE, ALBEDO_SIZE, false, Image.FORMAT_RGBA8)
		image.fill(Color(0.5, 0.5, 1.0, 1.0))
		_flat_normal_texture = preload("res://world/resource_image.gd").upload(image)
	return _flat_normal_texture


## Ground height at a world position, NAN where no region exists.
func height_at(pos: Vector3) -> float:
	if terrain.data == null:
		return NAN
	return terrain.data.get_height(pos)


func normal_at(pos: Vector3) -> Vector3:
	if terrain.data == null:
		return Vector3.UP
	var n: Vector3 = terrain.data.get_normal(pos)
	return n if n.is_finite() and n.length_squared() > 0.5 else Vector3.UP


func has_ground(pos: Vector3) -> bool:
	return is_finite(height_at(pos))


## Terrain3D clipmap detail from the quality tier: mesh_size (vertices per clipmap ring, 48
## default, Low 32, Very Low 16), mesh_lods (7, Very Low 6) and the triplanar cliff projection
## (off on Very Low). The separate region window controls map residency.
func _apply_quality(_preset: int) -> void:
	var quality := get_node_or_null("/root/Quality")
	if quality == null or terrain == null: return
	var size := int(quality.get_value("terrain_mesh_size", 48))
	var lods := int(quality.get_value("terrain_mesh_lods", 7))
	if "mesh_size" in terrain and int(terrain.mesh_size) != size: terrain.mesh_size = size
	if "mesh_lods" in terrain and int(terrain.mesh_lods) != lods: terrain.mesh_lods = lods
	if terrain.material != null:
		terrain.material.set_shader_param("enable_projection", bool(quality.get_value("terrain_projection", true)))
		if terrain.has_meta(&"gaea_paint"):
			terrain.material.set_shader_param("highland_fine", int(quality.get("preset")) >= 2)
