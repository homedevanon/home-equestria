extends Node3D
## Closed cottages in background-only slots. The town supplies both the plot
## transform and lean. Each design still batches into one shared mesh per cell.
const FRONTAGE := preload("res://world/interiors/horseville/frontage.gd")
static var _shared := {}
@export var lean := Vector2.ZERO

func _ready() -> void:
	var key := str(get_meta(&"building_design"))
	var shell := $Exterior as MeshInstance3D
	if not _shared.has(key):
		_shared[key] = FRONTAGE.scenery(key)
	shell.material_override = _shared[key]
	if lean.is_zero_approx(): return
	var skew := Basis(Vector3.RIGHT,Vector3(lean.x,1.,lean.y),Vector3.BACK)
	shell.basis = skew*shell.basis
	# Jolt needs the sloping faces themselves. Shearing a body transform
	# would leave a vertical wall where the timber actually leans away.
	var holder := $Walls/Closed as CollisionShape3D
	var points := (holder.shape as ConcavePolygonShape3D).get_faces()
	var shaped := ConcavePolygonShape3D.new()
	shaped.set_faces(Transform3D(skew,Vector3.ZERO)*points)
	shaped.backface_collision = true
	holder.shape = shaped
