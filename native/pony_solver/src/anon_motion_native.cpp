// Native base of player/anon_motion.gd; see anon_motion_native.h.
#include "anon_motion_native.h"

#include "engine_math.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cmath>

using namespace godot;

namespace {

// anon_motion.gd constants.
constexpr double WALK_FULL = 1.0;
constexpr double WALK_TOP = 5.6;
constexpr double JOG_SPEED = 6.8;
constexpr double SPRINT_SPEED = 8.0;
constexpr double WALK_MAX_RATE = 2.2;
constexpr double GAIT_PACE = 0.8;
constexpr double CROUCH_WALK_FULL = .6;
constexpr double MIN_RATE = .7;
constexpr double MAX_RATE = 2.2;
constexpr double BLEND_TIME = .14;
constexpr double IDLE_RATE = .7;
constexpr double AIR_GRACE = .12;
constexpr double MAX_LEG_TURN = 0.8727;
constexpr double GD_PI = 3.1415926535897932384626433833;
constexpr double GD_TAU = 6.2831853071795864769252867666;

// GDScript's helpers on doubles (core/math/math_funcs.h, core/typedefs.h).
inline double gd_move_toward(double from, double to, double delta) {
	const double d = to - from;
	return std::abs(d) <= delta ? to : from + (d == 0 ? 0.0f : (d < 0 ? -1.0f : 1.0f)) * delta;
}
inline double gd_lerp_angle(double from, double to, double weight) {
	const double difference = std::fmod(to - from, GD_TAU);
	const double distance = std::fmod(2.0 * difference, GD_TAU) - difference;
	return from + distance * weight;
}
inline double gd_fposmod(double x, double y) {
	double value = std::fmod(x, y);
	if ((value < 0 && y > 0) || (value > 0 && y < 0)) {
		value += y;
	}
	value += 0.0;
	return value;
}
inline double gd_smoothstep(double from, double to, double s) {
	// from != to for every call here, so the engine's equal-ends branch never applies.
	const double x = pony::clamp_double((s - from) / (to - from), 0.0, 1.0);
	return x * x * (3.0 - 2.0 * x);
}

} // namespace

bool AnonMotionNative::native_bind(Skeleton3D *p_skeleton, const PackedInt32Array &p_ids, const PackedInt32Array &p_parent,
		const PackedVector3Array &p_rest_origin, const Array &p_rest_rotation, const Dictionary &p_clips) {
	bound = false;
	const int64_t count = p_ids.size();
	if (p_skeleton == nullptr || count == 0 || p_parent.size() != count || p_rest_origin.size() != count ||
			p_rest_rotation.size() != count || int64_t(globals.size()) != count) {
		return false;
	}
	static const Variant k_animation(String("animation"));
	static const Variant k_tracks(String("tracks"));
	static const Variant k_hips(String("hips"));
	static const Variant k_contact(String("contact"));
	static const Variant k_contact_fps(String("contact_fps"));
	static const Variant k_speed(String("speed"));
	static const Variant k_strike(String("strike"));
	std::vector<Clip> built;
	const Array keys = p_clips.keys();
	for (int64_t k = 0; k < keys.size(); k++) {
		const Variant key = keys[k];
		if (key.get_type() != Variant::STRING) {
			return false;
		}
		const Variant entry_value = p_clips[key];
		if (entry_value.get_type() != Variant::DICTIONARY) {
			return false;
		}
		const Dictionary entry = entry_value;
		Clip c;
		c.name = key;
		c.animation = entry.get(k_animation, Variant());
		if (c.animation.is_null()) {
			return false;
		}
		const PackedInt32Array tracks = entry.get(k_tracks, PackedInt32Array());
		if (tracks.size() != count) {
			return false;
		}
		c.tracks.assign(tracks.ptr(), tracks.ptr() + count);
		c.hips = int32_t(int64_t(entry.get(k_hips, -1)));
		const PackedByteArray contact = entry.get(k_contact, PackedByteArray());
		if (contact.size() > 0) {
			c.contact.assign(contact.ptr(), contact.ptr() + contact.size());
		}
		c.contact_fps = double(entry.get(k_contact_fps, 30.0));
		c.speed = double(entry.get(k_speed, 1.0));
		c.strike = double(entry.get(k_strike, 0.0));
		c.length = c.animation->get_length();
		c.loops = c.animation->get_loop_mode() != Animation::LOOP_NONE;
		c.gait = c.name == "walk" || c.name == "jog" || c.name == "sprint" || c.name == "crouch_walk";
		c.time_rate = (c.name == "idle" || c.name == "crouch_idle") ? IDLE_RATE : 1.0;
		built.push_back(c);
	}
	skeleton = ObjectID(p_skeleton->get_instance_id());
	ids.assign(p_ids.ptr(), p_ids.ptr() + count);
	parent.assign(p_parent.ptr(), p_parent.ptr() + count);
	rest_origin.assign(p_rest_origin.ptr(), p_rest_origin.ptr() + count);
	rest_rotation.resize(count);
	for (int64_t i = 0; i < count; i++) {
		rest_rotation[i] = p_rest_rotation[i];
	}
	clips.swap(built);
	auto index_of = [this](const char *name) {
		for (size_t i = 0; i < clips.size(); i++) {
			if (clips[i].name == name) {
				return int(i);
			}
		}
		return -1;
	};
	i_idle = index_of("idle");
	i_walk = index_of("walk");
	i_jog = index_of("jog");
	i_sprint = index_of("sprint");
	i_crouch_idle = index_of("crouch_idle");
	i_crouch_walk = index_of("crouch_walk");
	i_sit_idle = index_of("sit_idle");
	i_jump_loop = index_of("jump_loop");
	i_jump_land = index_of("jump_land");
	wanted.assign(clips.size(), 0.0);
	rotations.assign(count, Quaternion());
	bound = true;
	return true;
}

// anon_motion.gd _clip_time().
double AnonMotionNative::clip_time(const Clip &c) const {
	if (c.gait) {
		return gd_fposmod(c.strike + phase * c.length, c.length);
	}
	const double t = c.time;
	return c.loops ? gd_fposmod(t, c.length) : pony::clamp_double(t, 0.0, c.length);
}

// anon_motion.gd update().
void AnonMotionNative::native_update(double p_delta, const Dictionary &p_state) {
	ERR_FAIL_COND(!bound);
	static const Variant k_scale(String("scale"));
	static const Variant k_speed(String("speed"));
	static const Variant k_on_floor(String("on_floor"));
	static const Variant k_seated(String("seated"));
	static const Variant k_crouch(String("crouch"));
	static const Variant k_move_angle(String("move_angle"));
	static const Variant v_one(1.0);
	static const Variant v_zero(0.0);
	static const Variant v_true(true);
	static const Variant v_false(false);

	const double delta = pony::clamp_double(p_delta, 0.0, .1);
	const bool on = !p_state.is_empty();
	amount = gd_move_toward(amount, on ? 1.0 : 0.0, delta / .2);
	const double scale = pony::maxf(double(p_state.get(k_scale, v_one)), .05);
	const double speed = double(p_state.get(k_speed, v_zero)) / scale;
	const bool on_floor = bool(p_state.get(k_on_floor, v_true));
	const bool sitting = bool(p_state.get(k_seated, v_false));
	crouch = gd_move_toward(crouch, pony::clamp_double(double(p_state.get(k_crouch, v_zero)), 0.0, 1.0), delta / .15);
	air = (on_floor || sitting) ? 0.0 : air + delta;
	const bool airborne = air > AIR_GRACE;
	if (was_airborne && !airborne && !sitting) {
		land = 0.0;
	}
	was_airborne = airborne;
	const size_t n = clips.size();
	for (size_t c = 0; c < n; c++) {
		wanted[c] = 0.0;
	}
	const double angle = pony::wrapf_double(double(p_state.get(k_move_angle, v_zero)), -GD_PI, GD_PI);
	const bool backward = std::abs(angle) > pony::deg_to_rad(110.0) && speed > .1;
	double leg_target = 0.0;
	if (sitting) {
		if (i_sit_idle >= 0) {
			wanted[i_sit_idle] = 1.0;
		}
	} else if (airborne) {
		if (i_jump_loop >= 0) {
			wanted[i_jump_loop] = 1.0;
		}
	} else {
		// _stand_weights(speed), then wanted[clip] = stand[clip] * (1.0 - _crouch).
		const double stand_share = 1.0 - crouch;
		auto stand = [&](int index, double value) {
			if (index >= 0) {
				wanted[index] = value * stand_share;
			}
		};
		if (speed < WALK_FULL) {
			stand(i_idle, 1.0 - speed / WALK_FULL);
			stand(i_walk, speed / WALK_FULL);
		} else if (speed < WALK_TOP) {
			stand(i_walk, 1.0);
		} else if (speed < JOG_SPEED) {
			const double t = (speed - WALK_TOP) / (JOG_SPEED - WALK_TOP);
			stand(i_walk, 1.0 - t);
			stand(i_jog, t);
		} else {
			const double u = pony::clamp_double((speed - JOG_SPEED) / (SPRINT_SPEED - JOG_SPEED), 0.0, 1.0);
			stand(i_jog, 1.0 - u);
			stand(i_sprint, u);
		}
		const double crouch_idle = 1.0 - pony::clamp_double(speed / CROUCH_WALK_FULL, 0.0, 1.0);
		const double crouch_walk = 1.0 - crouch_idle;
		if (i_crouch_idle >= 0) {
			wanted[i_crouch_idle] = wanted[i_crouch_idle] + crouch_idle * crouch;
		}
		if (i_crouch_walk >= 0) {
			wanted[i_crouch_walk] = wanted[i_crouch_walk] + crouch_walk * crouch;
		}
		if (speed > .1) {
			leg_target = pony::clamp_double(backward ? pony::wrapf_double(angle + GD_PI, -GD_PI, GD_PI) : angle, -MAX_LEG_TURN, MAX_LEG_TURN);
		}
		if (land >= 0.0) {
			const double land_weight = (1.0 - pony::clamp_double(speed / 1.5, 0.0, 1.0)) * (1.0 - gd_smoothstep(.55, .85, land));
			for (size_t c = 0; c < n; c++) {
				wanted[c] = wanted[c] * (1.0 - land_weight);
			}
			if (i_jump_land >= 0) {
				wanted[i_jump_land] = land_weight;
			}
		}
	}
	seated = gd_move_toward(seated, sitting ? 1.0 : 0.0, delta / BLEND_TIME);
	leg_yaw = gd_lerp_angle(leg_yaw, leg_target, 1.0 - pony::engine_exp(-delta / .2));
	const double blend = 1.0 - pony::engine_exp(-delta / BLEND_TIME);
	double total = 0.0;
	for (size_t c = 0; c < n; c++) {
		Clip &clip = clips[c];
		clip.weight = pony::lerpf(clip.weight, wanted[c], blend);
		if (clip.weight < .002) {
			clip.weight = 0.0;
		}
		total += clip.weight;
	}
	if (total > 0.0) {
		for (size_t c = 0; c < n; c++) {
			clips[c].weight = clips[c].weight / total;
		}
	}
	// Shared gait phase (GAITS order).
	double frequency = 0.0;
	double gait_weight = 0.0;
	const int gaits[4] = { i_walk, i_jog, i_sprint, i_crouch_walk };
	for (int g = 0; g < 4; g++) {
		if (gaits[g] < 0) {
			continue;
		}
		const Clip &clip = clips[gaits[g]];
		const double w = clip.weight;
		if (w <= 0.0) {
			continue;
		}
		const double rate = pony::clamp_double(speed / pony::maxf(clip.speed, .05), MIN_RATE, g == 0 ? WALK_MAX_RATE : MAX_RATE) * GAIT_PACE;
		frequency += w * rate / clip.length;
		gait_weight += w;
	}
	if (gait_weight > 0.0) {
		phase = gd_fposmod(phase + (backward ? -1.0 : 1.0) * frequency / gait_weight * delta, 1.0);
	}
	for (size_t c = 0; c < n; c++) {
		Clip &clip = clips[c];
		if (clip.gait) {
			continue;
		}
		clip.time = clip.time + delta * clip.time_rate;
	}
	if (land >= 0.0) {
		land += delta;
		if (i_jump_land >= 0) {
			clips[i_jump_land].time = .08 + land;
		}
		if (land > 1.0) {
			land = -1.0;
		}
	}
	if (!airborne && i_jump_loop >= 0) {
		clips[i_jump_loop].time = 0.0;
	}
	const double idle_feet = (i_idle >= 0 ? clips[i_idle].weight : 0.0) + (i_jump_land >= 0 ? clips[i_jump_land].weight : 0.0);
	feet_amount = amount * pony::clamp_double(1.0 - idle_feet, 0.0, 1.0);
	sample();
}

// anon_motion.gd _sample() (its scale argument is unused there).
void AnonMotionNative::sample() {
	const size_t count = ids.size();
	for (size_t i = 0; i < count; i++) {
		rotations[i] = rest_rotation[i];
	}
	Vector3 hips = rest_origin[0];
	double accumulated = 0.0;
	for (const Clip &clip : clips) {
		const double w = clip.weight;
		if (w <= 0.0) {
			continue;
		}
		Animation *animation = clip.animation.ptr();
		const double t = clip_time(clip);
		accumulated += w;
		const double share = w / accumulated;
		for (size_t i = 0; i < count; i++) {
			if (clip.tracks[i] < 0) {
				continue;
			}
			const Quaternion q = animation->rotation_track_interpolate(clip.tracks[i], t);
			rotations[i] = share >= 1.0 ? q : pony::slerp(rotations[i], q, share);
		}
		if (clip.hips >= 0) {
			const Vector3 p = animation->position_track_interpolate(clip.hips, t);
			hips = share >= 1.0 ? p : hips.lerp(p, real_t(share));
		}
	}
	Skeleton3D *target = skeleton.is_valid() ? Object::cast_to<Skeleton3D>(ObjectDB::get_instance(uint64_t(skeleton))) : nullptr;
	ERR_FAIL_NULL_MSG(target, "AnonMotionNative: skeleton freed");
	for (size_t i = 0; i < count; i++) {
		const Quaternion q = amount < 1.0 ? pony::slerp(rest_rotation[i], rotations[i], amount) : rotations[i];
		const Vector3 origin = i == 0 ? rest_origin[0].lerp(hips, real_t(amount)) : rest_origin[i];
		target->set_bone_pose_rotation(ids[i], q);
		if (i == 0) {
			target->set_bone_pose_position(ids[0], origin);
		}
		const Transform3D local(Basis(q), origin);
		globals[i] = parent[i] >= 0 ? globals[parent[i]] * local : local;
	}
}

// anon_motion.gd contact().
double AnonMotionNative::native_contact(int64_t p_foot) const {
	double value = 0.0;
	for (const Clip &clip : clips) {
		const double w = clip.weight;
		if (w <= 0.0) {
			continue;
		}
		if (clip.contact.empty()) {
			value += w;
			continue;
		}
		int64_t frame = int64_t(std::round(clip_time(clip) * clip.contact_fps));
		const int64_t last = int64_t(clip.contact.size()) - 1;
		frame = frame < 0 ? 0 : (frame > last ? last : frame);
		if (int64_t(clip.contact[frame]) & (int64_t(1) << p_foot)) {
			value += w;
		}
	}
	return value;
}

// anon_motion.gd weights(): _weights.duplicate() (same keys, same order).
Dictionary AnonMotionNative::native_weights() const {
	Dictionary result;
	for (const Clip &clip : clips) {
		result[clip.name] = clip.weight;
	}
	return result;
}

Transform3D AnonMotionNative::global_at(int64_t p_index) const {
	ERR_FAIL_INDEX_V(p_index, int64_t(globals.size()), Transform3D());
	return globals[p_index];
}

void AnonMotionNative::set_globals(const TypedArray<Transform3D> &p_value) {
	globals.resize(p_value.size());
	for (int64_t i = 0; i < p_value.size(); i++) {
		globals[i] = p_value[i];
	}
}

TypedArray<Transform3D> AnonMotionNative::get_globals() const {
	TypedArray<Transform3D> result;
	result.resize(globals.size());
	for (size_t i = 0; i < globals.size(); i++) {
		result[i] = globals[i];
	}
	return result;
}

void AnonMotionNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("native_bind", "skeleton", "ids", "parent", "rest_origin", "rest_rotation", "clips"), &AnonMotionNative::native_bind);
	ClassDB::bind_method(D_METHOD("native_update", "delta", "state"), &AnonMotionNative::native_update);
	ClassDB::bind_method(D_METHOD("native_contact", "foot"), &AnonMotionNative::native_contact);
	ClassDB::bind_method(D_METHOD("native_weights"), &AnonMotionNative::native_weights);
	ClassDB::bind_method(D_METHOD("global_at", "index"), &AnonMotionNative::global_at);
	ClassDB::bind_method(D_METHOD("set_amount", "value"), &AnonMotionNative::set_amount);
	ClassDB::bind_method(D_METHOD("get_amount"), &AnonMotionNative::get_amount);
	ClassDB::bind_method(D_METHOD("set_feet_amount", "value"), &AnonMotionNative::set_feet_amount);
	ClassDB::bind_method(D_METHOD("get_feet_amount"), &AnonMotionNative::get_feet_amount);
	ClassDB::bind_method(D_METHOD("set_leg_yaw", "value"), &AnonMotionNative::set_leg_yaw);
	ClassDB::bind_method(D_METHOD("get_leg_yaw"), &AnonMotionNative::get_leg_yaw);
	ClassDB::bind_method(D_METHOD("set_seated", "value"), &AnonMotionNative::set_seated);
	ClassDB::bind_method(D_METHOD("get_seated"), &AnonMotionNative::get_seated);
	ClassDB::bind_method(D_METHOD("set_globals", "value"), &AnonMotionNative::set_globals);
	ClassDB::bind_method(D_METHOD("get_globals"), &AnonMotionNative::get_globals);
	ClassDB::bind_method(D_METHOD("set_phase", "value"), &AnonMotionNative::set_phase);
	ClassDB::bind_method(D_METHOD("get_phase"), &AnonMotionNative::get_phase);
	ClassDB::bind_method(D_METHOD("set_air", "value"), &AnonMotionNative::set_air);
	ClassDB::bind_method(D_METHOD("get_air"), &AnonMotionNative::get_air);
	ClassDB::bind_method(D_METHOD("set_land", "value"), &AnonMotionNative::set_land);
	ClassDB::bind_method(D_METHOD("get_land"), &AnonMotionNative::get_land);
	ClassDB::bind_method(D_METHOD("set_was_airborne", "value"), &AnonMotionNative::set_was_airborne);
	ClassDB::bind_method(D_METHOD("get_was_airborne"), &AnonMotionNative::get_was_airborne);
	ClassDB::bind_method(D_METHOD("set_crouch", "value"), &AnonMotionNative::set_crouch);
	ClassDB::bind_method(D_METHOD("get_crouch"), &AnonMotionNative::get_crouch);
	// The script's variables, same names; not stored or shown (they were plain script variables).
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "amount", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_amount", "get_amount");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "feet_amount", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_feet_amount", "get_feet_amount");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "leg_yaw", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_leg_yaw", "get_leg_yaw");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "seated", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_seated", "get_seated");
	ADD_PROPERTY(PropertyInfo(Variant::ARRAY, "globals", PROPERTY_HINT_ARRAY_TYPE, "Transform3D", PROPERTY_USAGE_NONE), "set_globals", "get_globals");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "_phase", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_phase", "get_phase");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "_air", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_air", "get_air");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "_land", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_land", "get_land");
	ADD_PROPERTY(PropertyInfo(Variant::BOOL, "_was_airborne", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_was_airborne", "get_was_airborne");
	ADD_PROPERTY(PropertyInfo(Variant::FLOAT, "_crouch", PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "set_crouch", "get_crouch");
}
