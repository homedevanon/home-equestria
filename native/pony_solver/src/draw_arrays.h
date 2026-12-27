#pragma once

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/variant/aabb.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/vector4.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <cstdint>
#include <cstring>
#include <cmath>

namespace pony_draw {

// Input is a snapshot of one ordinary Godot 4.5 ArrayMesh surface, never a
// live render resource. Return an empty array to request the engine path for
// any other layout. Mirrors RenderingServer::_get_array_from_surface.
template <class T>
static inline T read_channel(const uint8_t *bytes) {
	T value;
	std::memcpy(&value, bytes, sizeof(value));
	return value;
}

static inline godot::Array read_surface_arrays(const godot::Dictionary &surface) {
	using namespace godot;
	constexpr uint64_t v2 = uint64_t(1) << 35;
	constexpr uint64_t channels = Mesh::ARRAY_FORMAT_VERTEX | Mesh::ARRAY_FORMAT_NORMAL |
			Mesh::ARRAY_FORMAT_TANGENT | Mesh::ARRAY_FORMAT_COLOR | Mesh::ARRAY_FORMAT_TEX_UV |
			Mesh::ARRAY_FORMAT_TEX_UV2 | Mesh::ARRAY_FORMAT_BONES | Mesh::ARRAY_FORMAT_WEIGHTS |
			Mesh::ARRAY_FORMAT_INDEX | Mesh::ARRAY_FLAG_USE_8_BONE_WEIGHTS | Mesh::ARRAY_FLAG_COMPRESS_ATTRIBUTES;
	const int64_t raw_format = surface.get("format", 0);
	const uint64_t format = static_cast<uint64_t>(raw_format);
	const int64_t n = surface.get("vertex_count", 0);
	const int64_t ni = surface.get("index_count", 0);
	if ((format & ~channels) != v2 || !(format & Mesh::ARRAY_FORMAT_VERTEX) ||
			n <= 0 || n > INT32_MAX / 8 || ni < 0 || ni > INT32_MAX) {
		return {};
	}
	const bool normal = (format & Mesh::ARRAY_FORMAT_NORMAL) != 0;
	const bool tangent = (format & Mesh::ARRAY_FORMAT_TANGENT) != 0;
	const bool color = (format & Mesh::ARRAY_FORMAT_COLOR) != 0;
	const bool uv = (format & Mesh::ARRAY_FORMAT_TEX_UV) != 0;
	const bool uv2 = (format & Mesh::ARRAY_FORMAT_TEX_UV2) != 0;
	const bool bones = (format & Mesh::ARRAY_FORMAT_BONES) != 0;
	const bool weights = (format & Mesh::ARRAY_FORMAT_WEIGHTS) != 0;
	const bool eight = (format & Mesh::ARRAY_FLAG_USE_8_BONE_WEIGHTS) != 0;
	const bool indexed = (format & Mesh::ARRAY_FORMAT_INDEX) != 0;
	const bool compressed = (format & Mesh::ARRAY_FLAG_COMPRESS_ATTRIBUTES) != 0;
	if ((tangent && !normal) || bones != weights || (eight && !bones) || indexed != (ni != 0)) {
		return {};
	}
	// In 4.5 the engine takes a different path for a quantized
	// position stream without a tangent frame. Keep that fallback.
	if (compressed && ((!normal || !tangent) || surface.get("aabb", Variant()).get_type() != Variant::AABB ||
			((uv || uv2) && surface.get("uv_scale", Variant()).get_type() != Variant::VECTOR4))) {
		return {};
	}
	const int position_bytes = compressed ? 8 : 12;
	const int uv_bytes = compressed ? 4 : 8;
	const int strides = (normal ? 4 : 0) + (tangent && !compressed ? 4 : 0);
	const int attributes = (color ? 4 : 0) + (uv ? uv_bytes : 0) + (uv2 ? uv_bytes : 0);
	const int influences = bones ? (eight ? 8 : 4) : 0;
	const int index_size = n <= 65536 ? 2 : 4;

	const PackedByteArray vertices = surface.get("vertex_data", PackedByteArray());
	const PackedByteArray attrs = surface.get("attribute_data", PackedByteArray());
	const PackedByteArray skin = surface.get("skin_data", PackedByteArray());
	const PackedByteArray indices = surface.get("index_data", PackedByteArray());
	if (vertices.size() != n * (position_bytes + strides) || attrs.size() != n * attributes ||
			skin.size() != n * influences * 4 || indices.size() != ni * index_size) {
		return {};
	}

	Array result;
	if (result.resize(Mesh::ARRAY_MAX) != 0) {
		return {};
	}
	PackedVector3Array positions;
	if (positions.resize(n) != 0) {
		return {};
	}
	const uint8_t *encoded = vertices.ptr();
	const uint8_t *v = encoded;
	Vector3 *p = positions.ptrw();
	if (compressed) {
		const AABB box = surface["aabb"];
		for (int64_t i = 0; i < n; ++i, v += 8) {
			const Vector3 unit(read_channel<uint16_t>(v) / 65535.0,
					read_channel<uint16_t>(v + 2) / 65535.0, read_channel<uint16_t>(v + 4) / 65535.0);
			p[i] = unit * box.size + box.position;
		}
	} else {
		for (int64_t i = 0; i < n; ++i, v += 12) {
			p[i] = Vector3(read_channel<float>(v), read_channel<float>(v + 4), read_channel<float>(v + 8));
		}
	}
	result[Mesh::ARRAY_VERTEX] = positions;

	// Normals and tangents are a second interleaved stream after xyz.
	if (normal) {
		PackedVector3Array directions;
		PackedFloat32Array tangents;
		if (directions.resize(n) != 0 || (tangent && tangents.resize(n * 4) != 0)) {
			return {};
		}
		Vector3 *normals = directions.ptrw();
		float *out = tangent ? tangents.ptrw() : nullptr;
		const auto oct = [](const uint8_t *at) {
			return Vector2(read_channel<uint16_t>(at) / 65535.0, read_channel<uint16_t>(at + 2) / 65535.0);
		};
		for (int64_t i = 0; i < n; ++i, v += strides) {
			if (compressed) {
				// The fourth coordinate stores rotation and handedness.
				// Preserve the intermediate float rounding of Godot's 4.5 decoder.
				const float code = static_cast<float>(read_channel<uint16_t>(encoded + 8 * i + 6) / 65535.0);
				const float angle = static_cast<float>(std::abs(code * 2.0 - 1.0) * Math_PI);
				const Basis axes(Vector3::octahedron_decode(oct(v)), angle);
				normals[i] = axes.rows[2];
				out[0] = axes.rows[0].x;
				out[1] = axes.rows[0].y;
				out[2] = axes.rows[0].z;
				out[3] = code > 0.5f ? 1.0f : -1.0f;
				out += 4;
				continue;
			}
			normals[i] = Vector3::octahedron_decode(oct(v));
			if (tangent) {
				const Vector3 dir = Vector3::octahedron_tangent_decode(oct(v + 4), out + 3);
				out[0] = dir.x;
				out[1] = dir.y;
				out[2] = dir.z;
				out += 4;
			}
		}
		result[Mesh::ARRAY_NORMAL] = directions;
		if (tangent) {
			result[Mesh::ARRAY_TANGENT] = tangents;
		}
	}

	if (attributes) {
		PackedColorArray colors;
		PackedVector2Array primary;
		PackedVector2Array secondary;
		if ((color && colors.resize(n) != 0) || (uv && primary.resize(n) != 0) ||
				(uv2 && secondary.resize(n) != 0)) {
			return {};
		}
		Color *c = color ? colors.ptrw() : nullptr;
		Vector2 *a = uv ? primary.ptrw() : nullptr;
		Vector2 *b = uv2 ? secondary.ptrw() : nullptr;
		const uint8_t *src = attrs.ptr();
		const Vector4 scale = surface.get("uv_scale", Vector4());
		const bool scaled = compressed && !scale.is_zero_approx();
		const auto read_uv = [&](const Vector2 &span) {
			if (!compressed) {
				return Vector2(read_channel<float>(src), read_channel<float>(src + 4));
			}
			const Vector2 unit(read_channel<uint16_t>(src) / 65535.0, read_channel<uint16_t>(src + 2) / 65535.0);
			return scaled ? (unit - Vector2(0.5, 0.5)) * span : unit;
		};
		for (int64_t i = 0; i < n; ++i) {
			if (color) {
				c[i] = Color(src[0] / 255.0, src[1] / 255.0, src[2] / 255.0, src[3] / 255.0);
				src += 4;
			}
			if (uv) {
				a[i] = read_uv(Vector2(scale.x, scale.y));
				src += uv_bytes;
			}
			if (uv2) {
				b[i] = read_uv(Vector2(scale.z, scale.w));
				src += uv_bytes;
			}
		}
		if (color) {
			result[Mesh::ARRAY_COLOR] = colors;
		}
		if (uv) {
			result[Mesh::ARRAY_TEX_UV] = primary;
		}
		if (uv2) {
			result[Mesh::ARRAY_TEX_UV2] = secondary;
		}
	}

	if (bones) {
		PackedInt32Array ids;
		PackedFloat32Array amounts;
		if (ids.resize(n * influences) != 0 || amounts.resize(n * influences) != 0) {
			return {};
		}
		int32_t *bone = ids.ptrw();
		float *weight = amounts.ptrw();
		const uint8_t *src = skin.ptr();
		for (int64_t i = 0; i < n; ++i) {
			for (int k = 0; k < influences; ++k, src += 2) {
				*bone++ = read_channel<uint16_t>(src);
			}
			for (int k = 0; k < influences; ++k, src += 2) {
				*weight++ = static_cast<float>(read_channel<uint16_t>(src) / 65535.0);
			}
		}
		result[Mesh::ARRAY_BONES] = ids;
		result[Mesh::ARRAY_WEIGHTS] = amounts;
	}

	if (indexed) {
		PackedInt32Array order;
		if (order.resize(ni) != 0) {
			return {};
		}
		int32_t *out = order.ptrw();
		const uint8_t *src = indices.ptr();
		for (int64_t i = 0; i < ni; ++i, src += index_size) {
			const uint32_t index = index_size == 2 ? read_channel<uint16_t>(src) : read_channel<uint32_t>(src);
			if (index >= static_cast<uint64_t>(n)) {
				return {};
			}
			out[i] = static_cast<int32_t>(index);
		}
		result[Mesh::ARRAY_INDEX] = order;
	}
	return result;
}

} // namespace pony_draw
