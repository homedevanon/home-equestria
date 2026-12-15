extends SceneTree
## Background House Culling (anon mod, /mlp/ 2026-12-05, u.pone.rs/zkofwfoa.pck) against the bundled
## Horseville Overhaul's background houses: mounts both packs, runs the mod's _apply on each of the 7
## house types and counts the Exterior triangles before and after. The mod's script is compiled from
## its pack with the Mods.on_node hook taken out (no Mods autoload in a SceneTree script).
## Args: <ponyville_overhaul.pck> <background_house_cull.pck>. Prints HOUSE_CULL_OK when every type
## was reduced.

const SCENES := ["a", "b", "c", "e", "f", "g", "h"]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2: print("HOUSE_CULL_FAIL args"); quit(1); return
	for pack in args.slice(0, 2):
		if not ProjectSettings.load_resource_pack(pack, true): print("HOUSE_CULL_FAIL mount ", pack); quit(1); return
	var source := FileAccess.get_file_as_string("res://mods/background_house_cull_test/main.gd")
	if source.is_empty(): print("HOUSE_CULL_FAIL no main.gd"); quit(1); return
	var script := GDScript.new()
	script.source_code = source.replace("Mods.on_node(_is_candidate, _apply)", "pass")
	if script.reload() != OK: print("HOUSE_CULL_FAIL compile"); quit(1); return
	var cull: Node = script.new()
	root.add_child(cull)
	var holder := Node3D.new(); holder.name = "BackgroundHouses"; root.add_child(holder)
	var all_ok := true
	for t: String in SCENES:
		var path := "res://world/towns/horseville/background/house_%s_bg.scn" % t
		var packed := load(path) as PackedScene
		if packed == null: print("[cull] %s missing" % t); all_ok = false; continue
		var house := packed.instantiate()
		holder.add_child(house)
		var exterior := house.get_node_or_null("Exterior") as MeshInstance3D
		var before := _tris(exterior.mesh if exterior != null else null)
		if not cull.call("_is_candidate", house): print("[cull] %s not a candidate" % t); all_ok = false; continue
		cull.call("_apply", house)
		var after := _tris(exterior.mesh if exterior != null else null)
		print("[cull] house_%s_bg: %d -> %d triangles (-%d, %.0f%%)" % [t, before, after, before - after, 100.0 * (before - after) / maxf(1.0, before)])
		if after >= before: all_ok = false
	cull.queue_free()
	print("HOUSE_CULL_OK" if all_ok else "HOUSE_CULL_FAIL some types unchanged")
	quit(0 if all_ok else 1)

static func _tris(mesh: Mesh) -> int:
	if mesh == null: return 0
	var n := 0
	for s in mesh.get_surface_count():
		var index_len: int = mesh.surface_get_array_index_len(s)
		n += (index_len if index_len > 0 else mesh.surface_get_array_len(s)) / 3
	return n
