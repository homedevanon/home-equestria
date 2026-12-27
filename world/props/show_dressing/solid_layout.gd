extends RefCounted
## One source for the boxes in the town and for the legacy navigation signature.
const HERE := "res://world/props/show_dressing/"
const TOWNS := {"minimum": 1, "low": 2, "medium": 4, "high": 8}
const PLAN := "res://world/props/show_dressing/placements.json"
## Solid things: [size, middle] of their one box. Nothing else here stops a pony.
const BOXES := {
	"street_leaf_cypress_a": [Vector3(0.8, 2.4, 0.8), Vector3(0.0, 1.2, 0.0)],
	"street_leaf_cypress_b": [Vector3(0.8, 2.4, 0.8), Vector3(0.0, 1.2, 0.0)],
	"street_leaf_cypress_c": [Vector3(0.8, 2.4, 0.8), Vector3(0.0, 1.2, 0.0)],
	"furn_leaf_bench": [Vector3(1.56, 0.92, 0.62), Vector3(0.0, 0.46, -0.05)],
	"furn_leaf_planter": [Vector3(1.47, 0.80, 0.71), Vector3(0.0, 0.40, 0.0)],
	"furn_leaf_table": [Vector3(1.20, 0.60, 1.20), Vector3(0.0, 0.30, 0.0)],
	"cart_leaf_cart_flowers": [Vector3(2.45, 1.10, 1.06), Vector3(0.0, 0.55, 0.0)],
	"cart_leaf_cart_produce": [Vector3(2.45, 1.10, 1.06), Vector3(0.0, 0.55, 0.0)],
}

static func placement(row: Array) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, float(row[4])).scaled(Vector3.ONE * float(row[5])), Vector3(float(row[1]), float(row[2]), float(row[3])))


static func present(kind: String) -> bool:
	return BOXES.has(kind) and ResourceLoader.exists(HERE + kind + ".res")


static func box_transform(kind: String, place: Transform3D) -> Transform3D:
	return place.orthonormalized() * Transform3D(Basis.IDENTITY, BOXES[kind][1])


## Only active blockers contribute. Flowers, wildlife, fabric and paint can change freely.
static func revision(density: String) -> String:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLAN))
	if not parsed is Dictionary: return ""
	var size := int(TOWNS.get(density, 8))
	var names: Array = parsed.kinds
	var solids := []
	for row: Array in parsed.rows:
		if int(row[6]) & size == 0: continue
		var kind := str(names[int(row[0])])
		if present(kind): solids.append([BOXES[kind][0], box_transform(kind, placement(row))])
	return var_to_bytes(solids).hex_encode().md5_text()
