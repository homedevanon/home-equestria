// BirdFlocksNative (CPU port 2026-12-07, unit birds): native base of world/vfx/bird_flocks.gd.
//
// place_flocks() is the per-bird loop of the script's _process (the script body is kept as
// _script_place_flocks() behind NATIVE_PLACE). For each flock in the script's `_flocks` array it
// moves the fade, takes a new place around the eye when the flock has faded out far away (calling
// the script's _ground()), moves the flock along its circle and writes each member's card transform
// and custom data. Same formulas, same double/float steps as the GDScript, same order of RNG draws
// and _ground calls, same Dictionary keys written. The flock state stays in the script's
// Dictionaries (tools/look/baseline_shots.gd and mods read `_flocks` by name); this class keeps only
// a reused upload buffer.
//
// With p_use_buffer (script switch NATIVE_BUFFER) the birds go to the engine in one
// MultiMesh.set_buffer call: the documented 12 + 4 float row-major layout, the same floats
// set_instance_transform / set_instance_custom_data would store. Slots not written this call keep
// what was uploaded last. Without it, or when the MultiMesh is not TRANSFORM_3D + custom data with no
// colours, each instance is set one by one, as the script does.
// Constants AWAY, LEASH and FADE repeat bird_flocks.gd: change both together. Main thread only.
#pragma once

#include <godot_cpp/classes/multi_mesh.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace godot {

class BirdFlocksNative : public Node3D {
	GDCLASS(BirdFlocksNative, Node3D)

	PackedFloat32Array upload;

protected:
	static void _bind_methods();

public:
	void place_flocks(const Array &p_flocks, MultiMesh *p_birds, RandomNumberGenerator *p_rng, double p_delta,
			const Vector3 &p_eye, double p_seconds, int64_t p_flocks_out, double p_shown, bool p_use_buffer);
};

} // namespace godot
