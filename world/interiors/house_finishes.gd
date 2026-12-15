extends RefCounted
## A single, already open shell per cottage. The same external resource backs every plot
## of that design, including previews loaded before the home is in the tree.
const MESHES := {
	"house_a":[preload("res://world/interiors/finishes/house_a_outside.res")],
	"house_b":[preload("res://world/interiors/finishes/house_b_outside.res")],
	"house_c":[preload("res://world/interiors/finishes/house_c_outside.res")],
	"house_d":[preload("res://world/interiors/finishes/house_d_outside.res")],
	"house_e":[preload("res://world/interiors/finishes/house_e_outside.res")],
	"house_f":[preload("res://world/interiors/finishes/house_f_outside.res")],
	"house_g":[preload("res://world/interiors/finishes/house_g_outside.res")],
	"house_h":[preload("res://world/interiors/finishes/house_h_outside.res")],
}
static var enabled := true

static func apply(house: Node3D) -> void:
	if not enabled or not house.has_meta("horseville_cottage"): return
	var design: String = house.get_meta("horseville_cottage")
	var shell := house.get_node("Exterior") as MeshInstance3D
	if shell.mesh != MESHES[design][0]: shell.mesh = MESHES[design][0]
	shell.set_meta("complete_exterior", true)
