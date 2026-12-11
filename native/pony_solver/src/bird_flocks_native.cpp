// BirdFlocksNative: see bird_flocks_native.h. Port of bird_flocks.gd _script_place_flocks(), statement
// for statement. GDScript scalars are doubles and Vector3/Color components are floats: each scalar
// step is done in double and rounded to float only where the script builds a Vector3 or a Color or
// multiplies a vector by a scalar, as the GDScript Variant operators do.
#include "bird_flocks_native.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <cmath>

using namespace godot;

namespace {

// bird_flocks.gd constants (keep in step).
const float AWAY_MIN = 30.0f; // AWAY.x
const float AWAY_MAX = 95.0f; // AWAY.y
const double LEASH = 150.0;
const double FADE = 0.4;
const double GD_TAU = 6.283185307179586; // GDScript TAU
const int64_t STRIDE = 16; // TRANSFORM_3D (12 floats) + custom data (4), no colours

// GDScript's global move_toward (Math::move_toward, double).
inline double move_toward_d(double p_from, double p_to, double p_delta) {
	const double diff = p_to - p_from;
	if (std::abs(diff) <= p_delta) {
		return p_to;
	}
	return p_from + (diff > 0 ? 1.0 : (diff < 0 ? -1.0 : 0.0)) * p_delta;
}

} // namespace

void BirdFlocksNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("place_flocks", "flocks", "birds", "rng", "delta", "eye", "seconds", "flocks_out", "shown",
								 "use_buffer"),
			&BirdFlocksNative::place_flocks);
}

void BirdFlocksNative::place_flocks(const Array &p_flocks, MultiMesh *p_birds, RandomNumberGenerator *p_rng,
		double p_delta, const Vector3 &p_eye, double p_seconds, int64_t p_flocks_out, double p_shown, bool p_use_buffer) {
	ERR_FAIL_NULL(p_birds);
	ERR_FAIL_NULL(p_rng);
	// Same keys the script reads with `flock.centre` (StringName and String keys are one key in a
	// Dictionary).
	static const Variant k_centre(StringName("centre"));
	static const Variant k_fade(StringName("fade"));
	static const Variant k_ground(StringName("ground"));
	static const Variant k_height(StringName("height"));
	static const Variant k_radius(StringName("radius"));
	static const Variant k_turn(StringName("turn"));
	static const Variant k_angle(StringName("angle"));
	static const Variant k_speed(StringName("speed"));
	static const Variant k_members(StringName("members"));
	static const Variant k_lag(StringName("lag"));
	static const Variant k_out(StringName("out"));
	static const Variant k_up(StringName("up"));
	static const Variant k_bob(StringName("bob"));
	static const Variant k_beat(StringName("beat"));
	static const StringName ground_method("_ground");

	const int64_t count = p_birds->get_instance_count();
	bool buffer = p_use_buffer && p_birds->get_transform_format() == MultiMesh::TRANSFORM_3D &&
			p_birds->is_using_custom_data() && !p_birds->is_using_colors();
	float *w = nullptr;
	if (buffer) {
		if (upload.size() != count * STRIDE) {
			// First call, or the instance count changed: start from what the engine holds.
			upload = p_birds->get_buffer();
		}
		if (upload.size() == count * STRIDE) {
			w = upload.ptrw();
		} else {
			buffer = false;
		}
	}

	int64_t index = 0;
	const int64_t flock_count = p_flocks.size();
	for (int64_t number = 0; number < flock_count; number++) {
		Dictionary flock = p_flocks[number];
		Vector3 centre = flock[k_centre];
		const bool far = !centre.is_finite() ||
				double(Vector2(real_t(double(centre.x) - double(p_eye.x)), real_t(double(centre.z) - double(p_eye.z))).length()) > LEASH;
		const double fade = move_toward_d(double(flock[k_fade]), far ? 0.0 : 1.0, p_delta * FADE);
		if (far && fade <= 0.0) {
			// First time, or the player has left it behind: a new place somewhere around them.
			const double bearing = p_rng->randf_range(0.0f, float(GD_TAU));
			const Vector3 way(real_t(std::cos(bearing)), 0.0f, real_t(std::sin(bearing)));
			centre = p_eye + way * real_t(p_rng->randf_range(AWAY_MIN, AWAY_MAX));
			flock[k_ground] = call(ground_method, centre, double(p_eye.y));
		}
		flock[k_fade] = fade;
		centre.y = real_t(double(flock[k_ground]) + double(flock[k_height]));
		flock[k_centre] = centre;
		const double radius = flock[k_radius];
		const double turn = flock[k_turn];
		const double flock_angle = double(flock[k_angle]) + turn * double(flock[k_speed]) / radius * p_delta;
		flock[k_angle] = flock_angle;
		const double visible_flock = number < p_flocks_out ? 1.0 : 0.0;
		const real_t shown_fade = real_t(p_shown * visible_flock * fade);
		const Array members = flock[k_members];
		const int64_t member_count = members.size();
		for (int64_t m = 0; m < member_count; m++) {
			const Dictionary member = members[m];
			const double angle = flock_angle - turn * double(member[k_lag]);
			const double reach = radius + double(member[k_out]);
			const double phase = p_seconds * 1.3 + double(member[k_bob]);
			const double bob = std::sin(phase) * 0.5;
			const Vector3 at = centre +
					Vector3(real_t(std::cos(angle) * reach), real_t(double(member[k_up]) + bob), real_t(std::sin(angle) * reach));
			// Beak along the way it flies; the card turns about that line to face the eye.
			Vector3 forward = Vector3(real_t(-std::sin(angle)), real_t(std::cos(phase) * 0.06), real_t(std::cos(angle))) *
					real_t(turn);
			forward = forward.normalized();
			const Vector3 to_eye = p_eye - at;
			Vector3 normal = to_eye - forward * to_eye.dot(forward);
			normal = double(normal.length_squared()) > 0.0001 ? normal.normalized() : Vector3(0.0f, 1.0f, 0.0f);
			Vector3 up = normal.cross(forward);
			// Seen from its other side the bird is mirrored, never upside down.
			if (double(up.y) < 0.0) {
				up = -up;
			}
			const Transform3D t(Basis(forward, up, forward.cross(up)), at);
			const Color custom(real_t(double(member[k_beat])), shown_fade, 0.0f, 0.0f);
			if (!buffer) {
				p_birds->set_instance_transform(int32_t(index), t);
				p_birds->set_instance_custom_data(int32_t(index), custom);
			} else if (index < count) {
				// The layout set_instance_transform / set_instance_custom_data store.
				float *d = w + index * STRIDE;
				d[0] = t.basis.rows[0][0];
				d[1] = t.basis.rows[0][1];
				d[2] = t.basis.rows[0][2];
				d[3] = t.origin.x;
				d[4] = t.basis.rows[1][0];
				d[5] = t.basis.rows[1][1];
				d[6] = t.basis.rows[1][2];
				d[7] = t.origin.y;
				d[8] = t.basis.rows[2][0];
				d[9] = t.basis.rows[2][1];
				d[10] = t.basis.rows[2][2];
				d[11] = t.origin.z;
				d[12] = custom.r;
				d[13] = custom.g;
				d[14] = custom.b;
				d[15] = custom.a;
			}
			index += 1;
		}
	}
	if (buffer) {
		p_birds->set_buffer(upload);
	}
}
