#pragma once

#include "draw_arrays.h"

// For the local 4.5 renderer. A SurfaceTool commit with flags 0 and ordinary
// attributes retains xyz, UVs and indices but quantizes directions and colors.
// Reproduce only those conversions, so LOD generation sees the exact same
// arrays as mesh.surface_get_arrays(0). Reject unsupported inputs.
namespace pony_draw {
inline godot::Array committed(const godot::Array &input) {
	using namespace godot;
	if (sizeof(real_t) != 4 || input.size() != Mesh::ARRAY_MAX ||
			input[Mesh::ARRAY_VERTEX].get_type() != Variant::PACKED_VECTOR3_ARRAY ||
			input[Mesh::ARRAY_NORMAL].get_type() != Variant::PACKED_VECTOR3_ARRAY) {
		return {};
	}
	for (int i = Mesh::ARRAY_CUSTOM0; i < Mesh::ARRAY_INDEX; ++i) {
		if (input[i].get_type() != Variant::NIL) return {};
	}
	const int64_t n = PackedVector3Array(input[Mesh::ARRAY_VERTEX]).size();
	const PackedVector3Array normals = input[Mesh::ARRAY_NORMAL];
	const Variant &source = input[Mesh::ARRAY_TANGENT];
	const bool generated = source.get_type() == Variant::NIL;
	if (n <= 0 || n > 2000000 || normals.size() != n ||
			(!generated && source.get_type() != Variant::PACKED_FLOAT32_ARRAY)) return {};
	const PackedFloat32Array tangents = generated ? PackedFloat32Array() : PackedFloat32Array(source);
	if (!generated && tangents.size() != n * 4) return {};
	PackedVector3Array directions;
	PackedFloat32Array frames;
	if (directions.resize(n) || frames.resize(4 * n)) return {};
	const Vector3 *v = normals.ptr();
	const float *t = tangents.ptr();
	Vector3 *out = directions.ptrw();
	float *w = frames.ptrw();
	auto packed = [](Vector2 p, bool tangent) -> Vector2 {
		int x = int(Math::clamp(p.x * 65535.0f, 0.0f, 65535.0f));
		int y = int(Math::clamp(p.y * 65535.0f, 0.0f, 65535.0f));
		if (tangent && !x && y == 65535) x = 65535;
		return Vector2(x / 65535.0, y / 65535.0);
	};
	for (int64_t i = 0; i < n; ++i, w += 4) {
		const Vector3 normal = v[i];
		if (!normal.is_finite() || normal.length_squared() < 1e-12f) return {};
		const Vector3 tangent = generated ? Vector3(normal.z, -normal.x, normal.y).cross(normal.normalized()).normalized() :
				Vector3(t[i * 4], t[i * 4 + 1], t[i * 4 + 2]);
		if (!tangent.is_finite() || tangent.length_squared() < 1e-12f) return {};
		const float sign = generated ? 1.0f : t[i * 4 + 3];
		out[i] = Vector3::octahedron_decode(packed(normal.octahedron_encode(), false));
		const Vector3 x = Vector3::octahedron_tangent_decode(packed(tangent.octahedron_tangent_encode(sign), true), w + 3);
		w[0] = x.x;
		w[1] = x.y;
		w[2] = x.z;
	}
	Array result = input.duplicate(false);
	result[Mesh::ARRAY_NORMAL] = directions;
	result[Mesh::ARRAY_TANGENT] = frames;
	if (input[Mesh::ARRAY_COLOR].get_type() != Variant::NIL) {
		if (input[Mesh::ARRAY_COLOR].get_type() != Variant::PACKED_COLOR_ARRAY) return {};
		PackedColorArray colors = input[Mesh::ARRAY_COLOR];
		if (colors.size() != n) return {};
		auto channel = [](double x) -> float {
			return uint8_t(Math::clamp(x * 255.0, 0.0, 255.0)) / 255.0;
		};
		Color *c = colors.ptrw();
		for (int64_t i = 0; i < n; ++i, ++c) {
			if (!std::isfinite(c->r) || !std::isfinite(c->g) || !std::isfinite(c->b) || !std::isfinite(c->a)) return {};
			*c = Color(channel(c->r), channel(c->g), channel(c->b), channel(c->a));
		}
		result[Mesh::ARRAY_COLOR] = colors;
	}
	return result;
}
} // namespace pony_draw
