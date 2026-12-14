// FrameOwnersNative: see frame_owners_native.h.
#include "frame_owners_native.h"

#include <godot_cpp/classes/camera3d.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/plane.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <algorithm>
#include <cmath>

namespace godot {

void FrameOwnersNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("thread_cpu_usec"), &FrameOwnersNative::thread_cpu_usec);
	ClassDB::bind_method(D_METHOD("crowd_view_changes", "camera", "xr", "members", "pivots", "radii"),
			&FrameOwnersNative::crowd_view_changes);
	ClassDB::bind_method(D_METHOD("apply_crowd_visibility", "camera", "xr", "members", "pivots", "radii"),
			&FrameOwnersNative::apply_crowd_visibility);
	ClassDB::bind_method(D_METHOD("crowd_view_radii", "members"), &FrameOwnersNative::crowd_view_radii);
}

// pony_crowd.gd _unprofiled_process, the loop after the camera test:
//   center = pony.global_position + Vector3.UP * .7      (Vector3 * double: the double is cast to float)
//   xr:   draw = (center - camera.global_position).dot(-camera.global_basis.z) >= -radius
//   else: draw is false at the first frustum plane with plane.distance_to(center) > radius
//   if not draw and visual.visible: hide   elif draw and pony.has_meta(HIDDEN): show
// The camera is read once: nothing in the loop moves it (the script applies the changes after).
PackedInt32Array FrameOwnersNative::crowd_view_changes(Object *p_camera, bool p_xr, const Array &p_members,
		const Array &p_pivots, const PackedFloat32Array &p_radii) const {
	PackedInt32Array changes;
	PackedInt32Array decline;
	decline.push_back(-1);
	Camera3D *camera = Object::cast_to<Camera3D>(p_camera);
	const int64_t count = p_members.size();
	if (camera == nullptr || p_pivots.size() != count || p_radii.size() != count) {
		return decline;
	}
	static const StringName hidden_meta("crowd_hidden");
	const Vector3 up_offset = Vector3(0, 1, 0) * (real_t)0.7;
	Vector3 eye;
	Vector3 ahead;
	TypedArray<Plane> plane_array;
	Plane planes[16];
	int64_t plane_count = 0;
	if (p_xr) {
		eye = camera->get_global_position();
		ahead = -camera->get_global_basis().get_column(2);
	} else {
		plane_array = camera->get_frustum();
		plane_count = plane_array.size();
		if (plane_count > 16) {
			return decline;
		}
		for (int64_t i = 0; i < plane_count; i++) {
			planes[i] = plane_array[i];
		}
	}
	const float *radii = p_radii.ptr();
	for (int64_t index = 0; index < count; index++) {
		Object *pony_object = p_members[index].get_validated_object();
		if (pony_object == nullptr) {
			continue;
		}
		Node3D *pony = Object::cast_to<Node3D>(pony_object);
		if (pony == nullptr) {
			return decline;
		}
		if (!pony->is_inside_tree()) {
			continue;
		}
		const Vector3 center = pony->get_global_position() + up_offset;
		const float radius = radii[index];
		bool draw = true;
		if (p_xr) {
			draw = (center - eye).dot(ahead) >= -radius;
		} else {
			for (int64_t i = 0; i < plane_count; i++) {
				if (planes[i].distance_to(center) > radius) {
					draw = false;
					break;
				}
			}
		}
		Node3D *visual = Object::cast_to<Node3D>(p_pivots[index].get_validated_object());
		if (visual == nullptr) {
			continue;
		}
		if (!draw && visual->is_visible()) {
			changes.push_back(int32_t(index * 2 + 1));
		} else if (draw && pony->has_meta(hidden_meta)) {
			changes.push_back(int32_t(index * 2));
		}
	}
	return changes;
}

bool FrameOwnersNative::apply_crowd_visibility(Object *p_camera, bool p_xr, const Array &p_members,
		const Array &p_pivots, const PackedFloat32Array &p_radii) const {
	const PackedInt32Array changes = crowd_view_changes(p_camera, p_xr, p_members, p_pivots, p_radii);
	if (changes.size() == 1 && changes[0] < 0) {
		return false;
	}
	static const StringName hidden_meta("crowd_hidden");
	static const StringName set_hidden("set_crowd_hidden");
	static const StringName refresh_clip("refresh_hidden_clip");
	for (int64_t i = 0; i < changes.size(); i++) {
		const int32_t code = changes[i];
		const int32_t index = code >> 1;
		if (index >= p_members.size() || index >= p_pivots.size()) {
			continue;
		}
		Node3D *pony = Object::cast_to<Node3D>(p_members[index].get_validated_object());
		Node3D *pivot = Object::cast_to<Node3D>(p_pivots[index].get_validated_object());
		if (pony == nullptr || pivot == nullptr || !pony->is_inside_tree()) {
			continue;
		}
		// Visibility signals and script hooks can free either node synchronously.
		const uint64_t pony_id = pony->get_instance_id();
		const uint64_t pivot_id = pivot->get_instance_id();
		if (code & 1) {
			pony->set_meta(hidden_meta, true);
			pivot->hide();
			pony = Object::cast_to<Node3D>(ObjectDB::get_instance(pony_id));
			if (pony != nullptr && pony->has_method(set_hidden)) {
				pony->call(set_hidden, true);
			}
			continue;
		}
		pony->call(refresh_clip);
		pony = Object::cast_to<Node3D>(ObjectDB::get_instance(pony_id));
		if (pony == nullptr) {
			continue;
		}
		pony->remove_meta(hidden_meta);
		if (pony->has_method(set_hidden)) {
			pony->call(set_hidden, false);
		}
		pivot = Object::cast_to<Node3D>(ObjectDB::get_instance(pivot_id));
		if (pivot != nullptr) {
			pivot->show();
		}
	}
	return true;
}

PackedFloat32Array FrameOwnersNative::crowd_view_radii(const Array &p_members) const {
	PackedFloat32Array radii;
	radii.resize(p_members.size());
	float *values = radii.ptrw();
	const double norm = std::sqrt(3.0);
	for (int64_t i = 0; i < p_members.size(); i++) {
		Node3D *pony = Object::cast_to<Node3D>(p_members[i].get_validated_object());
		const double scale = pony == nullptr ? 1.0 : pony->get_global_basis().get_scale().length() / norm;
		values[i] = float(2.5 * std::max(1.0, scale));
	}
	return radii;
}

} // namespace godot

// Keep Windows macros out of the scene code above.
#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#elif defined(__linux__) || defined(__ANDROID__)
#include <time.h>
#endif

int64_t godot::FrameOwnersNative::thread_cpu_usec() const {
#if defined(_WIN32)
	FILETIME creation{}, exit_time{}, kernel{}, user{};
	if (GetThreadTimes(GetCurrentThread(), &creation, &exit_time, &kernel, &user)) {
		const auto ticks = [](FILETIME t) { return (uint64_t(t.dwHighDateTime) << 32) | t.dwLowDateTime; };
		return int64_t((ticks(kernel) + ticks(user)) / 10);
	}
#elif (defined(__linux__) || defined(__ANDROID__)) && defined(CLOCK_THREAD_CPUTIME_ID)
	timespec ts{};
	if (clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts) == 0) {
		return int64_t(ts.tv_sec) * 1000000 + ts.tv_nsec / 1000;
	}
#endif
	return -1;
}
