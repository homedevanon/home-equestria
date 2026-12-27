#include "world_selection_native.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/plane.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <algorithm>
#include <cmath>

using namespace godot;

void WorldSelectionNative::_bind_methods() {
	ClassDB::bind_static_method("WorldSelectionNative", D_METHOD("ocean", "eye", "far_dist", "planes", "behind",
			"sea_level", "dry", "dry_size", "dry_origin", "ranges", "morph", "behind_reach", "buffer"),
			&WorldSelectionNative::ocean);
}

namespace {
// Keep aligned with WorldOcean._select_with/_visit. A node spans LEAF * 2^lod metres.
constexpr int LEVELS = 12, LEAF = 32, STRIDE = 16, MAX_NODES = 1024;
struct Dry {
	PackedByteArray map;
	const uint8_t *bytes = nullptr;
	int w = 0, h = 0;
};
struct Cut {
	Plane plane;
	double x, y, z;
};
struct OceanSelection {
	Vector3 eye, behind;
	Vector2 origin;
	double sea, far_dist;
	Cut cuts[6];
	int cut_count = 0;
	Dry masks[LEVELS];
	const double *ranges, *morph, *behind_reach;
	int count = 0;
	PackedFloat32Array buffer;
	const float *last;
	float *out = nullptr;

	void visit(double x, double z, double size, int lod) {
		const double nx = std::clamp(double(eye.x), x, x + size);
		const double nz = std::clamp(double(eye.z), z, z + size);
		// GDScript constructs a Vector3 after scalar subtraction. Preserve the float32
		// vector rounding and the strict thresholds, including on the split rings.
		const double distance = Vector3(eye.x - nx, eye.y - sea, eye.z - nz).length();
		if (distance > far_dist) return;
		const double half = size * 0.5;
		const Vector3 centre(x + half, sea, z + half);
		const double extent = half + 60.0;
		for (int i = 0; i < cut_count; ++i) {
			const Cut &p = cuts[i];
			if (p.plane.distance_to(centre) > p.x * extent + p.y * 40.0 + p.z * extent) return;
		}
		if (!cut_count && behind != Vector3() && (centre - eye).dot(behind) < -behind_reach[lod]) return;
		const Dry &dry = masks[lod];
		if (dry.bytes) {
			const double ix = std::floor((x - origin.x) / size);
			const double iz = std::floor((z - origin.y) / size);
			if (ix >= 0 && ix < dry.w && iz >= 0 && iz < dry.h && dry.bytes[int(iz) * dry.w + int(ix)] == 1) return;
		}
		if (lod && distance < ranges[lod - 1]) {
			visit(x, z, half, lod - 1);
			visit(x + half, z, half, lod - 1);
			visit(x, z + half, half, lod - 1);
			visit(x + half, z + half, half, lod - 1);
			return;
		}
		if (count < MAX_NODES) {
			const int j = count * STRIDE;
			// Size and origin uniquely identify a patch including its lod. The
			// original buffer is shared until the first change, even on a turn.
			if (!out && (last[j] != size || last[j + 3] != x || last[j + 11] != z ||
					last[j + 10] != size || last[j + 12] != lod ||
					last[j + 13] != float(morph[lod]) || last[j + 14] != float(ranges[lod]))) {
				out = buffer.ptrw();
			}
			if (out) {
				out[j] = size;
				out[j + 3] = x;
				out[j + 10] = size;
				out[j + 11] = z;
				out[j + 12] = lod;
				out[j + 13] = morph[lod];
				out[j + 14] = ranges[lod];
			}
		}
		++count;
	}
};
} // namespace

Array WorldSelectionNative::ocean(const Vector3 &eye, double far_dist, const Array &planes, const Vector3 &behind,
		double sea_level, const Array &dry, const Vector2i &dry_size, const Vector2 &dry_origin,
		const PackedFloat64Array &ranges, const PackedFloat64Array &morph, const PackedFloat64Array &behind_reach,
		const PackedFloat32Array &buffer) {
	if (ranges.size() != LEVELS || morph.size() != LEVELS || behind_reach.size() != LEVELS ||
			planes.size() > 6 || dry.size() > LEVELS || buffer.size() != MAX_NODES * STRIDE ||
			!eye.is_finite() || !std::isfinite(sea_level) || !dry_origin.is_finite() ||
			dry_origin.x != std::floor(dry_origin.x) || dry_origin.y != std::floor(dry_origin.y) ||
			std::abs(eye.x) > 1e6 || std::abs(eye.z) > 1e6 ||
			std::abs(dry_origin.x) > 1e6 || std::abs(dry_origin.y) > 1e6) return {};
	OceanSelection s;
	s.eye = eye;
	s.far_dist = far_dist;
	s.sea = sea_level;
	s.behind = behind;
	s.origin = dry_origin;
	s.ranges = ranges.ptr();
	for (int l = 0; l < LEVELS; ++l) {
		if (s.ranges[l] != LEAF * (2 << l)) return {};
	}
	s.morph = morph.ptr();
	s.behind_reach = behind_reach.ptr();
	s.buffer = buffer;
	s.last = buffer.ptr();
	s.cut_count = planes.size();
	for (int i = 0; i < s.cut_count; ++i) {
		if (planes[i].get_type() != Variant::PLANE) return {};
		const Plane p = planes[i];
		s.cuts[i] = {p, std::abs(p.normal.x), std::abs(p.normal.y), std::abs(p.normal.z)};
	}
	for (int l = 0; l < dry.size(); ++l) {
		// Every node starts on a multiple of its size. With integral origins
		// alignment therefore depends only on lod, even west of the origin.
		const int scale = 1 << l;
		if (int(dry_origin.x) % (LEAF * scale) || int(dry_origin.y) % (LEAF * scale)) continue;
		if (dry[l].get_type() != Variant::PACKED_BYTE_ARRAY) return {};
		Dry &m = s.masks[l];
		m.map = dry[l];
		m.w = std::ceil(double(dry_size.x) / scale);
		m.h = std::ceil(double(dry_size.y) / scale);
		if (m.w <= 0 || m.h <= 0 || int64_t(m.w) * m.h != m.map.size() || m.map.size() > 0x7fffffff) return {};
		m.bytes = m.map.ptr();
	}
	constexpr double root = LEAF * (1 << (LEVELS - 1));
	const double cx = std::floor(eye.x / root), cz = std::floor(eye.z / root);
	for (int dz = -1; dz <= 1; ++dz) {
		for (int dx = -1; dx <= 1; ++dx) {
			s.visit((cx + dx) * root, (cz + dz) * root, root, LEVELS - 1);
		}
	}
	return Array::make(s.count, s.buffer);
}
