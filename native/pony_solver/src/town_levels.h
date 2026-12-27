#pragma once

#include <godot_cpp/classes/triangle_mesh.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/aabb.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <algorithm>
#include <cmath>
#include <vector>

namespace godot {

// Same work unit as true_levels.gd. All temporaries are worker-local and
// no reference to the source arrays survives the call.
class TownLevelsNative : public RefCounted {
	GDCLASS(TownLevelsNative, RefCounted)

protected:
	static void _bind_methods() {
		ClassDB::bind_static_method("TownLevelsNative", D_METHOD("measure", "vertices", "indices", "count"), &TownLevelsNative::measure);
		ClassDB::bind_static_method("TownLevelsNative", D_METHOD("residual", "points", "normals", "vertices", "level", "reach", "minimum"), &TownLevelsNative::residual);
	}

public:
	static Array measure(const PackedVector3Array &vertices, const PackedInt32Array &indices, int count) {
		const int64_t n = indices.size();
		if (!vertices.size() || !n || n % 3 || count < 3 || count > 4096) {
			return {};
		}
		const int32_t *ix = indices.ptr();
		const Vector3 *v = vertices.ptr();
		std::vector<double> areas(n / 3);
		AABB bounds;
		double total = 0.0;
		for (int64_t i = 0; i < n; i += 3) {
			for (int j = 0; j < 3; ++j) {
				const int32_t index = ix[i + j];
				if (index < 0 || index >= vertices.size() || !v[index].is_finite()) {
					return {};
				}
				if (i + j == 0) {
					bounds.position = v[index];
				} else {
					bounds.expand_to(v[index]);
				}
			}
			const Vector3 a = v[ix[i]];
			total += (v[ix[i + 1]] - a).cross(v[ix[i + 2]] - a).length();
			areas[i / 3] = total;
		}
		if (!std::isfinite(total) || total <= 0.0) {
			return {};
		}
		PackedVector3Array points, normals;
		if (points.resize(count) != 0 || normals.resize(count) != 0) {
			return {};
		}
		Vector3 *p = points.ptrw();
		Vector3 *dirs = normals.ptrw();
		for (int k = 0; k < count; ++k) {
			const double wanted = (k + 0.5) / count * total;
			auto at = std::lower_bound(areas.begin(), areas.end(), wanted);
			if (at == areas.end()) {
				return {};
			}
			const int64_t t = 3 * (at - areas.begin());
			const Vector3 a = v[ix[t]], b = v[ix[t + 1]] - a, c = v[ix[t + 2]] - a;
			double u = Math::fposmod(k * 0.754877666, 1.0);
			double w = Math::fposmod(k * 0.569840291, 1.0);
			if (u + w > 1.0) {
				u = 1.0 - u;
				w = 1.0 - w;
			}
			p[k] = a + b * real_t(u) + c * real_t(w);
			dirs[k] = b.cross(c).normalized();
		}
		return Array::make(points, normals, double(bounds.size.length()) * 0.5);
	}

	// For each point the measured residual can only decrease as directions
	// are tested. Stop when its rounded value cannot displace the third
	// largest value already found, or the level's own lower bound.
	static double residual(const PackedVector3Array &points, const PackedVector3Array &normals,
			const PackedVector3Array &vertices, const PackedInt32Array &level, double reach, double minimum) {
		if (points.size() < 3 || normals.size() != points.size() || !level.size() || level.size() % 3 ||
				!std::isfinite(reach) || reach <= 0.0 || !std::isfinite(minimum) || minimum < 0.0) {
			return -1.0;
		}
		const double ceiling = float(reach);
		if (minimum >= ceiling) {
			return minimum;
		}
		PackedVector3Array faces;
		if (faces.resize(level.size()) != 0) {
			return -1.0;
		}
		const Vector3 *v = vertices.ptr();
		const int32_t *ix = level.ptr();
		Vector3 *tri = faces.ptrw();
		for (int64_t i = 0; i < level.size(); ++i) {
			if (ix[i] < 0 || ix[i] >= vertices.size()) {
				return -1.0;
			}
			tri[i] = v[ix[i]];
		}
		Ref<TriangleMesh> shape;
		shape.instantiate();
		if (!shape->create_from_faces(faces)) {
			return -1.0;
		}
		double first = minimum, second = minimum, third = minimum;
		const Vector3 *at = points.ptr();
		const Vector3 *dirs = normals.ptr();
		const String position("position");
		const real_t hair = real_t(reach * 0.0005);
		const double stop = reach * 0.002;
		for (int64_t i = 0; i < points.size(); ++i) {
			const Vector3 ways[] = {dirs[i], -dirs[i], {1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}};
			double best = reach;
			for (const Vector3 &way : ways) {
				if (best < stop || float(best) <= third) {
					break;
				}
				const Dictionary hit = shape->intersect_ray(at[i] - way * hair, way);
				if (!hit.is_empty()) {
					const Vector3 point = hit[position];
					const double gap = std::abs((point - at[i]).dot(way));
					if (!std::isfinite(gap)) {
						return -1.0;
					}
					best = std::min(best, gap);
				}
			}
			const double d = float(best); // GDScript stores these in PackedFloat32Array.
			if (d > third) {
				third = d;
				if (third > second) {
					std::swap(second, third);
					if (second > first) {
						std::swap(first, second);
					}
				}
				if (third >= ceiling) {
					break;
				}
			}
		}
		return third;
	}
};

} // namespace godot
