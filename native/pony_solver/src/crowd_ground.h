// One uninterrupted group of native ground rays on the main thread. Borrow the
// bound query only until the next script call. No hit, world or floor survives
// the group, so moving supports and newly streamed collision are sampled live.
#pragma once

#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace godot {

class PhysicsDirectSpaceState3D;
class PonySolverNative;

class PonyGroundRays {
	PhysicsDirectSpaceState3D *space = nullptr;
	const Ref<PhysicsRayQueryParameters3D> *bound_query = nullptr;
	double hip_height = 0.0;
	double min_normal_y = 0.0;

public:
	void begin(PonySolverNative &solver, double height, int64_t mask, double max_slope_degrees);
	bool ready() const { return space != nullptr; }
	void reset() { space = nullptr; bound_query = nullptr; }
	Dictionary probe(const Vector3 &point, double rise) const;
};

} // namespace godot
