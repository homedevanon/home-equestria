extends SkeletonModifier3D
## Spike Rides Along: Spike's tail while he rides (0.5.0; user: his tail pointed straight down through Twilight's rump;
## in the show it lies loosely on top of her tail).
## His "sit" clip (made for the floor) hangs the tail straight down. This modifier runs after his animation, only while
## he sits on her back, and lays the tail back over the root of her tail and down along it, in a fixed pose: it doesn't
## follow her tail's sway (a little overlap with her hair is fine). His clips are untouched; off her back he looks
## exactly as before. Fades in and out over FADE_S.
## Each tail bone is turned (shortest arc from its rest direction) to point backward at PITCH_DEG below level in his
## skeleton space (his model faces +Z, backward is -Z; negative = upward). Checked on the real models with
## tools/check/probe_ride_tail.gd (pictures in spike_ride_v1/inspect/).

const CHAIN := ["Tail1", "Tail2", "Tail3", "Tail4"]
const FADE_S := 0.3

var pitch_deg: Array = [-20.0, 5.0, 15.0, 40.0]
var spike: Node                  ## his body: sr_seated() turns us on
var _bones: Array = []


func _ready() -> void:
	influence = 0.0


func _process(delta: float) -> void:
	var on := is_instance_valid(spike) and bool(spike.call("sr_seated"))
	influence = move_toward(influence, 1.0 if on else 0.0, delta / FADE_S)


func _process_modification_with_delta(_delta: float) -> void:
	if influence <= 0.0: return
	var sk := get_skeleton()
	if sk != null: apply(sk)


## Lays the tail back (also called by the probe on a bare skeleton).
func apply(sk: Skeleton3D) -> void:
	if _bones.is_empty():
		for name: String in CHAIN: _bones.append(sk.find_bone(name))
	if _bones.has(-1): return
	var parent_new := Transform3D()
	for i in _bones.size():
		var bone: int = _bones[i]
		var rest: Transform3D = sk.get_bone_global_rest(bone)
		var along: Vector3
		if i + 1 < _bones.size(): along = sk.get_bone_global_rest(_bones[i + 1]).origin - rest.origin
		else: along = rest.origin - sk.get_bone_global_rest(_bones[i - 1]).origin
		var pitch := deg_to_rad(float(pitch_deg[i]))
		var turn := Quaternion(along.normalized(), Vector3(0.0, -sin(pitch), -cos(pitch)))
		var origin: Vector3 = sk.get_bone_global_pose(bone).origin if i == 0 else parent_new * sk.get_bone_pose_position(bone)
		parent_new = Transform3D(Basis(turn) * rest.basis, origin)
		sk.set_bone_global_pose(bone, parent_new)
