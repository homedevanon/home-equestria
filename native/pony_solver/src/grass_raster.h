// GroundGrass.rebuild_mask: keep the dense collision triangles and the
// scanline raster in one synchronous pass over Terrain3D's current maps.
// GDScript owns collider selection, simple shapes, water and the GPU window.
#pragma once

#include "terrain_reads.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/rect2.hpp>
#include <godot_cpp/variant/transform3d.hpp>

#include <array>
#include <vector>

namespace godot {

class GrassRasterNative : public RefCounted {
	GDCLASS(GrassRasterNative, RefCounted)

	// Direct-mapped, exact coordinates. A collision evicts the old sample.
	struct Sample {
		Vector2 position;
		double ground = 0.0;
		bool valid = false;
	};
	std::array<Sample, 4096> samples{};
	pony::TerrainReads terrain;
	std::vector<Vector2> vertices;
	std::vector<size_t> ends;
	Rect2 bounds;
	double spacing = 0.0;

	double contact(const Vector3 &p_vertex);
	void project(const Vector3 &p_a, const Vector3 &p_b, const Vector3 &p_c);
	void append(const Vector2 *p_polygon, int p_size);

protected:
	static void _bind_methods();

public:
	bool start(Object *p_world, double p_spacing);
	bool add_faces(const Transform3D &p_transform, const PackedVector3Array &p_faces);
	bool add_convex(const Transform3D &p_transform, const PackedVector3Array &p_points);
	void add_polygon(const PackedVector2Array &p_polygon);
	bool has_contacts() const { return !ends.empty(); }
	Rect2 get_bounds() const { return bounds; }
	Dictionary rasterize(const Vector2 &p_origin, const Vector2i &p_size, int p_page) const;
};

} // namespace godot
