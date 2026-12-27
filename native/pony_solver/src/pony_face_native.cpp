// The hybrid mare's face helpers in C++ (see pony_face_native.h).
#include "pony_face_native.h"

#include "face_modifiers_native.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <cmath>
#include <limits>

using namespace godot;

namespace {

// GDScript's maxf/minf/clampf/signf/absf are Godot's MAX/MIN/CLAMP/SIGN/ABS (core/typedefs.h),
// lerpf and move_toward are Math::lerp and Math::move_toward (core/math/math_funcs.h).
inline double pf_max(double a, double b) { return a > b ? a : b; }
inline double pf_min(double a, double b) { return a < b ? a : b; }
inline double pf_clamp(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }
inline double pf_sign(double v) { return v == 0 ? 0.0 : (v < 0 ? -1.0 : 1.0); }
inline double pf_lerp(double from, double to, double weight) { return from + (to - from) * weight; }
inline double pf_move_toward(double from, double to, double delta) {
	return std::abs(to - from) <= delta ? to : from + pf_sign(to - from) * delta;
}
// hybrid_expressions.gd _ease().
inline double pf_ease(double value) {
	const double t = pf_clamp(value, 0.0, 1.0);
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// RandomNumberGenerator.randf_range as GDScript calls it (real_t arguments and result).
double pf_randf_range(RandomNumberGenerator *p_rng, double p_from, double p_to) {
	return (double)p_rng->randf_range((float)p_from, (float)p_to);
}

// The live object behind an id, or null once it is freed (GDScript is_instance_valid()).
Object *pf_object(ObjectID p_id) {
	return p_id.is_valid() ? ObjectDB::get_instance(uint64_t(p_id)) : nullptr;
}

// A Variant's object, or null when it holds none or a freed one (read through its id).
Object *pf_variant_object(const Variant &p_value) {
	if (p_value.get_type() != Variant::OBJECT) {
		return nullptr;
	}
	return pf_object(ObjectID(p_value));
}

ObjectID pf_id(const Object *p_object) {
	return p_object != nullptr ? ObjectID(p_object->get_instance_id()) : ObjectID();
}

} // namespace

// ---------------------------------------------------------------------------------------------
// HybridAttentionNative: hybrid_attention.gd
// ---------------------------------------------------------------------------------------------

HybridAttentionNative::HybridAttentionNative() {
	// The script's member defaults, from the engine's own deg_to_rad().
	// (Math::deg_to_rad(double) is the engine's p_y * (Math_PI / 180.0).)
	field_of_view = Math::deg_to_rad(80.0);
	pitch_limits = Vector2((real_t)Math::deg_to_rad(-25.0), (real_t)Math::deg_to_rad(40.0));
	yaw_limit = Math::deg_to_rad(50.0);
	rng.instantiate();
}

bool HybridAttentionNative::native_quiet() const {
	return !head_hold && !holding && !engaged && interest == 0.0 && session == 0.0 && idle_time <= 0.0 &&
			min_distance == 0.05;
}

// hybrid_attention.gd _script_advance(), line for line. `mare.secondary` is read where the script
// read it. The fallback head height (profile hip height) is only computed when she has no
// listen_point(), which the script then overwrote anyway; both reads are plain member reads.
void HybridAttentionNative::_native_advance(double delta, Object *p_mare, const Variant &p_target, bool resting,
		bool conversation) {
	static const StringName secondary_name("secondary");
	static const StringName gaze_angles_name("gaze_angles");
	static const StringName look_toward_name("look_toward");
	static const StringName profile_name("profile");
	static const StringName hip_height_name("hip_height");
	static const StringName listen_point_name("listen_point");
	static const StringName start_idle_look_name("_start_idle_look");

	Node3D *mare = Object::cast_to<Node3D>(p_mare);
	if (mare == nullptr) {
		return;
	}
	Node3D *target = Object::cast_to<Node3D>(pf_variant_object(p_target));
	if (head_hold) {
		// Where her head is now, not where it was still turning to.
		if (!holding) {
			Object *secondary = pf_variant_object(mare->get(secondary_name));
			held_angles = secondary != nullptr ? (Vector3)secondary->get(gaze_angles_name) : Vector3();
		}
		holding = true;
		if (target != nullptr) {
			eye_target = target->get_global_position();
		}
		engaged = true;
		interest = pf_move_toward(interest, 1.0, delta / 0.6);
		Object *secondary = pf_variant_object(mare->get(secondary_name));
		if (secondary != nullptr) {
			secondary->call(look_toward_name, held_angles, 0.4);
		}
		return;
	}
	holding = false;
	bool visible = false;
	Vector3 angles;
	double closeness = 0.0;
	if (target != nullptr) {
		Vector3 head_height;
		if (mare->has_method(listen_point_name)) {
			head_height = mare->call(listen_point_name);
		} else {
			const Variant profile = mare->get(profile_name);
			Object *profile_object = pf_variant_object(profile);
			const double hip = profile_object != nullptr ? (double)profile_object->get(hip_height_name) : 0.6;
			head_height = mare->get_global_position() + Vector3(0, 1, 0) * (real_t)hip * (real_t)1.4;
		}
		const Vector3 to_target = target->get_global_position() - head_height;
		const double distance = (double)to_target.length();
		if (std::isfinite(distance) && (conversation || distance < notice_distance) && distance > min_distance) {
			const Vector3 local = mare->get_global_basis().inverse().xform(to_target);
			double yaw_now = UtilityFunctions::atan2((double)-local.x, (double)-local.z);
			const bool seen = std::abs(yaw_now) < field_of_view;
			// Keep the close hold. Release past the shoulder before atan2 changes sign.
			const double flat = (double)Vector2(local.x, local.z).length();
			double reach = 1.0;
			if (flat < 0.25) { // FLAT_DEAD_ZONE
				yaw_now = yaw;
			} else if (std::abs(yaw_now) > Math_PI * .5) {
				reach = 1.0 - UtilityFunctions::smoothstep(Math_PI * .5, Math::deg_to_rad(165.0), std::abs(yaw_now));
			}
			yaw = pf_clamp(yaw_now, -yaw_limit, yaw_limit) * reach;
			if (conversation || seen) {
				const double pitch = UtilityFunctions::atan2((double)local.y, flat);
				angles = Vector3((real_t)(pf_clamp(pitch, (double)pitch_limits.x, (double)pitch_limits.y) * reach),
						(real_t)yaw, (real_t)0.0);
				visible = true;
				closeness = 1.0 - UtilityFunctions::smoothstep(close_distance, notice_distance, distance);
				eye_target = target->get_global_position();
			}
		}
	}
	// Sessions: a look lasts longer and the breaks get shorter the closer the player is.
	if (visible && conversation) {
		session = 0.5;
	} else if (visible) {
		if (session == 0.0) {
			session = pf_randf_range(rng.ptr(), 3.0, 7.0) + closeness * 6.0;
		} else if (session > 0.0) {
			session = pf_max(session - delta, 0.0);
			if (session == 0.0) {
				session = -(pf_randf_range(rng.ptr(), 1.5, 4.0) * pf_lerp(1.0, 0.25, closeness));
				call(start_idle_look_name, true);
			}
		} else {
			session = pf_min(session + delta, 0.0);
		}
	} else {
		session = 0.0;
	}
	// A timed look expires before the secondary spring forgets its target.
	if (engaged && !visible) {
		Object *secondary = pf_variant_object(mare->get(secondary_name));
		if (secondary != nullptr) {
			secondary->call(look_toward_name, Vector3(), 0.4);
		}
	}
	engaged = visible && session > 0.0;
	interest = pf_move_toward(interest, engaged ? 1.0 : 0.0, delta / 0.6);
	if (engaged) {
		last_angles = angles;
		Object *secondary = pf_variant_object(mare->get(secondary_name));
		if (secondary != nullptr) {
			secondary->call(look_toward_name, angles, 0.4);
		}
		return;
	}
	if (!resting) {
		return;
	}
	// Idle head life.
	if (idle_time > 0.0) {
		idle_time -= delta;
		Object *secondary = pf_variant_object(mare->get(secondary_name));
		if (secondary != nullptr) {
			secondary->call(look_toward_name, idle_angles, 0.4);
		}
		return;
	}
	idle_wait -= delta;
	if (idle_wait <= 0.0) {
		call(start_idle_look_name, false);
	}
}

#define PF_BIND(m_class, m_vtype, m_name, m_member) \
	ClassDB::bind_method(D_METHOD("pf_get_" #m_member), &m_class::pf_get_##m_member); \
	ClassDB::bind_method(D_METHOD("pf_set_" #m_member, "value"), &m_class::pf_set_##m_member); \
	ADD_PROPERTY(PropertyInfo(m_vtype, m_name, PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE), "pf_set_" #m_member, "pf_get_" #m_member);

#define PF_BIND_OBJECT(m_class, m_name, m_member, m_class_name) \
	ClassDB::bind_method(D_METHOD("pf_get_" #m_member), &m_class::pf_get_##m_member); \
	ClassDB::bind_method(D_METHOD("pf_set_" #m_member, "value"), &m_class::pf_set_##m_member); \
	ADD_PROPERTY(PropertyInfo(Variant::OBJECT, m_name, PROPERTY_HINT_NONE, "", PROPERTY_USAGE_NONE, m_class_name), "pf_set_" #m_member, "pf_get_" #m_member);

void HybridAttentionNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("_native_advance", "delta", "mare", "target", "resting", "conversation"),
			&HybridAttentionNative::_native_advance);
	ClassDB::bind_method(D_METHOD("native_quiet"), &HybridAttentionNative::native_quiet);
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "notice_distance", notice_distance)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "close_distance", close_distance)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "field_of_view", field_of_view)
	PF_BIND(HybridAttentionNative, Variant::VECTOR2, "pitch_limits", pitch_limits)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "yaw_limit", yaw_limit)
	PF_BIND(HybridAttentionNative, Variant::BOOL, "engaged", engaged)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "interest", interest)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "min_distance", min_distance)
	PF_BIND(HybridAttentionNative, Variant::BOOL, "head_hold", head_hold)
	PF_BIND(HybridAttentionNative, Variant::VECTOR3, "eye_target", eye_target)
	PF_BIND(HybridAttentionNative, Variant::VECTOR3, "last_angles", last_angles)
	PF_BIND(HybridAttentionNative, Variant::INT, "idle_looks", idle_looks)
	PF_BIND_OBJECT(HybridAttentionNative, "rng", rng, "RandomNumberGenerator")
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "_session", session)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "_idle_wait", idle_wait)
	PF_BIND(HybridAttentionNative, Variant::VECTOR3, "_idle_angles", idle_angles)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "_idle_time", idle_time)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "_idle_duration", idle_duration)
	PF_BIND(HybridAttentionNative, Variant::FLOAT, "_yaw", yaw)
	PF_BIND(HybridAttentionNative, Variant::BOOL, "_holding", holding)
	PF_BIND(HybridAttentionNative, Variant::VECTOR3, "_held_angles", held_angles)
}

// ---------------------------------------------------------------------------------------------
// HybridExpressionsNative: hybrid_expressions.gd
// ---------------------------------------------------------------------------------------------

HybridExpressionsNative::HybridExpressionsNative() {
	eye_accent_age = std::numeric_limits<double>::infinity();
	rng.instantiate();
}

Node *HybridExpressionsNative::pf_get_show_head() const { return Object::cast_to<Node>(pf_object(show_head)); }
void HybridExpressionsNative::pf_set_show_head(Node *p_value) { show_head = pf_id(p_value); }
SkeletonModifier3D *HybridExpressionsNative::pf_get_mouth() const { return Object::cast_to<SkeletonModifier3D>(pf_object(mouth)); }
void HybridExpressionsNative::pf_set_mouth(Node *p_value) { mouth = pf_id(p_value); }
SkeletonModifier3D *HybridExpressionsNative::pf_get_eyes() const { return Object::cast_to<SkeletonModifier3D>(pf_object(eyes)); }
void HybridExpressionsNative::pf_set_eyes(Node *p_value) { eyes = pf_id(p_value); }

bool HybridExpressionsNative::native_quiet() const {
	if (preview >= 0) {
		return true; // advance() does nothing at all
	}
	// touch_weights eases to zero through a float32 lerp and sticks at a denormal (about 1e-45),
	// never exact zero. Zero or denormal counts as settled: no output can show it.
	const bool touch_settled = std::abs(touch_weights.x) < std::numeric_limits<float>::min() &&
			std::abs(touch_weights.y) < std::numeric_limits<float>::min();
	return dialogue_face.is_empty() && line_mix == 0.0 && line_release < 0.0 && touches.is_empty() &&
			touch_settled && fluster_amount == 0.0 && fluster_left == 0.0 && boop_time < 0.0 &&
			kiss_time < 0.0 && time < 0.0 && cancel_time < 0.0 && stare_goal == 0.0 && stare_mix == 0.0 && gaze_mood.is_empty() &&
			eye_accent_wait == 0.0 && rest == rest_smile && brace_weight == 0.0;
}

// _update_gaze_mood().
void HybridExpressionsNative::update_gaze_mood(Object *p_eyes) {
	static const String shy("shy");
	static const String sleepy("sleepy");
	static const String relaxed("relaxed");
	static const String sleep("sleep");
	static const String drowse("drowse");
	static const StringName set_gaze_mood_name("set_gaze_mood");
	String mood = dialogue_face;
	if (fluster_amount > .3) {
		mood = shy;
	} else if (touches.has(sleep) || touches.has(drowse)) {
		mood = sleepy;
	} else if (mood.is_empty() && (stare_goal > 0.0 || touch_weights.y > .35)) {
		mood = relaxed;
	}
	if (mood == gaze_mood) {
		return;
	}
	gaze_mood = mood;
	if (p_eyes != nullptr && p_eyes->has_method(set_gaze_mood_name)) {
		p_eyes->call(set_gaze_mood_name, mood);
	}
}

// _kiss(delta).
double HybridExpressionsNative::kiss(double delta) {
	if (kiss_time < 0.0) {
		return 0.0;
	}
	kiss_time += delta;
	if (kiss_time < 0.12) {
		return UtilityFunctions::smoothstep(0.0, 0.12, kiss_time);
	}
	if (kiss_time < 0.85) {
		return 1.0;
	}
	if (kiss_time < 1.25) {
		return 1.0 - UtilityFunctions::smoothstep(0.85, 1.25, kiss_time);
	}
	kiss_time = -1.0;
	return 0.0;
}

// _fluster(delta).
Vector2 HybridExpressionsNative::fluster(double delta, Object *p_eyes) {
	static const String ears_pinned("ears_pinned");
	fluster_left = pf_max(0.0, fluster_left - delta);
	fluster_amount = pf_move_toward(fluster_amount, fluster_left > 0.0 ? 1.0 : 0.0, delta / (fluster_left > 0.0 ? .25 : .9));
	if (p_eyes != nullptr) {
		PonyEyeMotionNative *pe = Object::cast_to<PonyEyeMotionNative>(p_eyes);
		if (fluster_amount > .001) {
			pe->expression_ears[ears_pinned] = .9 * fluster_amount;
		} else {
			pe->expression_ears.erase(ears_pinned);
		}
	}
	if (fluster_amount <= 0.0) {
		return Vector2();
	}
	fluster_step -= delta;
	if (fluster_step <= 0.0) {
		// Mostly squeezed shut; now and then a peek or a soft half-lid.
		const double roll = (double)rng->randf();
		const double shut = fluster_peeks ? .55 : .85;
		fluster_goal = roll < shut ? 1.0 : (roll < shut + (1.0 - shut) * .55 ? .1 : .55);
		fluster_step = fluster_goal > .99 ? pf_randf_range(rng.ptr(), .4, 1.2) : pf_randf_range(rng.ptr(), .15, .45);
	}
	fluster_lids = pf_move_toward(fluster_lids, fluster_goal, delta / .09);
	return Vector2((real_t).55, (real_t)fluster_lids) * (real_t)fluster_amount;
}

// _boop(delta).
Vector2 HybridExpressionsNative::boop(double delta) {
	if (boop_time < 0.0) {
		return Vector2();
	}
	boop_time += delta;
	const double t = boop_time;
	double shut;
	if (t < boop_shut_rise) {
		shut = UtilityFunctions::smoothstep(0.0, 1.0, t / boop_shut_rise);
	} else if (t < boop_shut_rise + boop_shut_hold) {
		shut = 1.0;
	} else {
		shut = 1.0 - UtilityFunctions::smoothstep(0.0, 1.0, (t - boop_shut_rise - boop_shut_hold) / boop_shut_release);
	}
	const double big_smile = 0.75 * pf_ease(t / 0.3) * (1.0 - pf_ease((t - boop_smile_length + 0.9) / 0.9));
	if (t >= boop_smile_length) {
		boop_time = -1.0;
		return Vector2();
	}
	return Vector2((real_t)big_smile, (real_t)shut);
}

// _amount().
double HybridExpressionsNative::amount() const {
	if (time < 0.0) {
		return 0.0;
	}
	return pf_ease(time / 0.9) * (1.0 - pf_ease((time - 0.9 - hold) / 1.3));
}

// _episode(delta, resting).
Vector2 HybridExpressionsNative::episode(double delta, bool resting) {
	if (!resting && time >= 0.0 && cancel_time < 0.0) {
		cancel_time = 0.0;
		cancel_smile = smile * amount();
		cancel_lids = lids * amount();
	}
	if (cancel_time >= 0.0) {
		cancel_time += delta;
		const double fading = 1.0 - pf_ease(cancel_time / 0.55);
		if (cancel_time >= 0.55) {
			cancel_time = -1.0;
			time = -1.0;
			wait = pf_randf_range(rng.ptr(), 8.0, 16.0);
			return Vector2();
		}
		return Vector2((real_t)(cancel_smile * fading), (real_t)(cancel_lids * fading));
	}
	if (time < 0.0) {
		// Require a quiet rest before starting; movement does not bank a smile.
		if (!resting) {
			wait = pf_max(wait, 3.0);
			return Vector2();
		}
		wait -= delta;
		if (wait > 0.0) {
			return Vector2();
		}
		time = 0.0;
		hold = pf_randf_range(rng.ptr(), 2.0, 4.0);
		smile = pf_randf_range(rng.ptr(), 0.5, 0.75);
		lids = (idle_lids_enabled && (double)rng->randf() < 0.4) ? pf_randf_range(rng.ptr(), 0.36, 0.45) : 0.0;
	}
	time += delta;
	const double now = amount();
	if (time >= 0.9 + hold + 1.3) {
		time = -1.0;
		wait = pf_randf_range(rng.ptr(), 12.0, 24.0);
	}
	return Vector2((real_t)(smile * now), (real_t)(lids * now));
}

// _apply_brow_ink().
void HybridExpressionsNative::apply_brow_ink(Object *p_eyes) {
	static const StringName write_brow_ink_name("_write_brow_ink");
	PonyEyeMotionNative *pe = Object::cast_to<PonyEyeMotionNative>(p_eyes);
	brow_amount = 0.0;
	if (!pe->expression_brows.is_empty()) {
		const Array values = pe->expression_brows.values();
		for (int64_t i = 0; i < values.size(); i++) {
			brow_amount = pf_max(brow_amount, (double)values[i]);
		}
	}
	if (brow_amount < 0.0001) {
		brow_amount = 0.0;
	}
	if (brow_amount == brow_written) {
		return;
	}
	brow_written = brow_amount;
	const TypedArray<MeshInstance3D> meshes = brow_visuals;
	for (int64_t i = 0; i < meshes.size(); i++) {
		const Variant mesh = meshes[i];
		if (pf_variant_object(mesh) != nullptr) {
			call(write_brow_ink_name, mesh);
		}
	}
}

// _apply(smile, lids).
void HybridExpressionsNative::apply(double p_smile, double p_lids, Object *p_eyes, Object *p_mouth) {
	static const StringName set_expression_name("set_expression");
	static const StringName set_lid_shine_name("set_lid_shine");
	static const String smile_shape("smile");
	PonyEyeMotionNative *pe = Object::cast_to<PonyEyeMotionNative>(p_eyes);
	apply_brow_ink(p_eyes);
	p_lids = pf_lerp(p_lids, stare_lids, stare_mix);
	smile_weight = p_smile;
	lid_weight = p_lids;
	p_mouth->call(set_expression_name, smile_shape, p_smile);
	pe->expression_closure = p_lids;
	// Her eye shines move down as her lids close (blink and expression together).
	Object *head = pf_object(show_head);
	if (head != nullptr && head->has_method(set_lid_shine_name)) {
		const double closed = 1.0 - (1.0 - pf_clamp(pe->closure, 0.0, 1.0)) * (1.0 - pf_clamp(p_lids, 0.0, 1.0));
		head->call(set_lid_shine_name, .3 * UtilityFunctions::smoothstep(.1, .9, closed)); // SHINE_LID_DROP
	}
}

// hybrid_expressions.gd _script_advance() on the default face, line for line.
bool HybridExpressionsNative::_native_advance(double delta, bool resting, double interest, bool speaking) {
	static const StringName clear_dialogue_name("clear_dialogue");
	static const String pet("pet");
	static const String scratch("scratch");
	static const String flank("flank");
	static const String hoof("hoof");
	if (preview >= 0) {
		return true;
	}
	Object *eyes_object = pf_object(eyes);
	PonyEyeMotionNative *pe = Object::cast_to<PonyEyeMotionNative>(eyes_object);
	Object *mouth_object = pf_object(mouth);
	if (pe == nullptr || mouth_object == nullptr) {
		return false;
	}
	// The line-face branch (a face up, or one still fading) stays in script; decide before any
	// write. Only the release countdown below can empty dialogue_face before that test.
	const bool releases = line_release >= 0.0 && line_release - delta <= 0.0;
	if (!(dialogue_face.is_empty() || releases) || !(line_mix <= 0.0)) {
		return false;
	}
	update_gaze_mood(eyes_object);
	eye_accent_wait = pf_max(0.0, eye_accent_wait - delta);
	eye_accent_age += delta;
	if (line_release >= 0.0) {
		line_release -= delta;
		if (line_release <= 0.0) {
			call(clear_dialogue_name);
		}
	}
	stare_mix = pf_move_toward(stare_mix, stare_goal, delta / .25);
	// Talking keeps most of it: the mouth shapes yield to it in PonyMouth anyway.
	rest = pf_move_toward(rest, rest_smile * (speaking ? 0.6 : 1.0), delta / 0.6); // SPEAKING_SMILE
	const Vector2 ep = episode(delta, resting);
	const double warm = pf_clamp(interest, 0.0, 1.0);
	const Vector2 booped_first = boop(delta);
	const Vector2 booped = booped_first.max(fluster(delta, eyes_object));
	const double kissed = kiss(delta);
	Vector2 tactile;
	const bool talking = speaking || !dialogue_face.is_empty();
	if (!touches.is_empty()) {
		const Array keys = touches.keys();
		for (int64_t i = 0; i < keys.size(); i++) {
			const Variant key = keys[i];
			const String source = key;
			Vector2 value = touches[key];
			// CONTENT_TOUCHES, SPEAKING_TOUCH_LIDS
			if (talking && (source == pet || source == scratch || source == flank || source == hoof)) {
				value.y = (real_t)pf_min((double)value.y, 0.15);
			}
			tactile = tactile.max(value);
		}
	}
	touch_weights = touch_weights.lerp(tactile, (real_t)(1.0 - UtilityFunctions::exp(-delta / .22)));
	// dialogue_face is empty and _line_mix is 0 here (the script's default-face branch).
	brace_weight = 0.0;
	pe->blink_strength = 1.0;
	apply(pf_max(pf_max(pf_max(rest, (double)ep.x), interest_smile * warm), pf_max((double)booped.x, (double)touch_weights.x)),
			pf_max(pf_max(pf_max((double)ep.y, interest_lids * warm), pf_max((double)booped.y, kissed)), (double)touch_weights.y),
			eyes_object, mouth_object);
	return true;
}

void HybridExpressionsNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("_native_advance", "delta", "resting", "interest", "speaking"),
			&HybridExpressionsNative::_native_advance);
	ClassDB::bind_method(D_METHOD("native_quiet"), &HybridExpressionsNative::native_quiet);
	PF_BIND(HybridExpressionsNative, Variant::STRING, "dialogue_face", dialogue_face)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "brace_weight", brace_weight)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_line_mix", line_mix)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_line_release", line_release)
	ClassDB::bind_method(D_METHOD("pf_get_brow_visuals"), &HybridExpressionsNative::pf_get_brow_visuals);
	ClassDB::bind_method(D_METHOD("pf_set_brow_visuals", "value"), &HybridExpressionsNative::pf_set_brow_visuals);
	ADD_PROPERTY(PropertyInfo(Variant::ARRAY, "brow_visuals", PROPERTY_HINT_ARRAY_TYPE, "MeshInstance3D", PROPERTY_USAGE_NONE),
			"pf_set_brow_visuals", "pf_get_brow_visuals");
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "brow_amount", brow_amount)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_brow_written", brow_written)
	PF_BIND_OBJECT(HybridExpressionsNative, "show_head", show_head, "Node")
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_eye_accent_age", eye_accent_age)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_eye_accent_wait", eye_accent_wait)
	PF_BIND_OBJECT(HybridExpressionsNative, "mouth", mouth, "SkeletonModifier3D")
	PF_BIND_OBJECT(HybridExpressionsNative, "eyes", eyes, "SkeletonModifier3D")
	PF_BIND_OBJECT(HybridExpressionsNative, "rng", rng, "RandomNumberGenerator")
	PF_BIND(HybridExpressionsNative, Variant::INT, "preview", preview)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "rest_smile", rest_smile)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "interest_smile", interest_smile)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "interest_lids", interest_lids)
	PF_BIND(HybridExpressionsNative, Variant::BOOL, "idle_lids_enabled", idle_lids_enabled)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "smile_weight", smile_weight)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "lid_weight", lid_weight)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_rest", rest)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_wait", wait)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_time", time)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_hold", hold)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_smile", smile)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_lids", lids)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_cancel_time", cancel_time)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_cancel_smile", cancel_smile)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_cancel_lids", cancel_lids)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_boop_time", boop_time)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_kiss_time", kiss_time)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "boop_shut_rise", boop_shut_rise)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "boop_shut_hold", boop_shut_hold)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "boop_shut_release", boop_shut_release)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "boop_smile_length", boop_smile_length)
	PF_BIND(HybridExpressionsNative, Variant::DICTIONARY, "_touches", touches)
	PF_BIND(HybridExpressionsNative, Variant::VECTOR2, "_touch_weights", touch_weights)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "fluster_amount", fluster_amount)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_fluster_left", fluster_left)
	PF_BIND(HybridExpressionsNative, Variant::BOOL, "_fluster_peeks", fluster_peeks)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_fluster_step", fluster_step)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_fluster_lids", fluster_lids)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_fluster_goal", fluster_goal)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "stare_lids", stare_lids)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_stare_goal", stare_goal)
	PF_BIND(HybridExpressionsNative, Variant::FLOAT, "_stare_mix", stare_mix)
	PF_BIND(HybridExpressionsNative, Variant::STRING, "_gaze_mood", gaze_mood)
}
