#include "grass_raster.h"

#include <godot_cpp/classes/geometry2d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/aabb.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <unordered_map>

using namespace godot;

void GrassRasterNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("start", "world", "spacing"), &GrassRasterNative::start);
	ClassDB::bind_method(D_METHOD("add_faces", "transform", "faces"), &GrassRasterNative::add_faces);
	ClassDB::bind_method(D_METHOD("add_convex", "transform", "points"), &GrassRasterNative::add_convex);
	ClassDB::bind_method(D_METHOD("add_polygon", "polygon"), &GrassRasterNative::add_polygon);
	ClassDB::bind_method(D_METHOD("has_contacts"), &GrassRasterNative::has_contacts);
	ClassDB::bind_method(D_METHOD("get_bounds"), &GrassRasterNative::get_bounds);
	ClassDB::bind_method(D_METHOD("rasterize", "origin", "size", "page"), &GrassRasterNative::rasterize);
}

bool GrassRasterNative::start(Object *p_world, double p_spacing) {
	vertices.clear();
	ends.clear();
	samples.fill(Sample{});
	bounds = Rect2();
	spacing = 0.0;
	if (!std::isfinite(p_spacing) || p_spacing <= 0.0 || !terrain.bind(p_world)) {
		return false;
	}
	spacing = p_spacing;
	return true;
}

double GrassRasterNative::contact(const Vector3 &p_vertex) {
	const Vector2 xz(p_vertex.x, p_vertex.z);
	uint32_t x, z;
	static_assert(sizeof(real_t) == sizeof(uint32_t));
	std::memcpy(&x, &xz.x, sizeof(x));
	std::memcpy(&z, &xz.y, sizeof(z));
	const uint32_t hash = x * 73856093u ^ z * 19349663u;
	Sample &entry = samples[(hash ^ (hash >> 16)) % samples.size()];
	if (!entry.valid || entry.position != xz) {
		entry.ground = terrain.height_at(p_vertex);
		entry.position = xz;
		entry.valid = true;
	}
	return double(p_vertex.y) - entry.ground - 2.5;
}

void GrassRasterNative::append(const Vector2 *p_polygon, int p_size) {
	// A clipped edge can end in a terrain hole. Never admit a non-finite
	// projection to the page dimensions or to the integer scanline loop.
	for (int i = 0; i < p_size; ++i) {
		if (!p_polygon[i].is_finite()) {
			return;
		}
	}
	if (ends.empty()) {
		bounds = Rect2(p_polygon[0], Vector2());
	}
	for (int i = 0; i < p_size; ++i) {
		bounds.expand_to(p_polygon[i]);
		vertices.push_back(p_polygon[i]);
	}
	ends.push_back(vertices.size());
}

void GrassRasterNative::add_polygon(const PackedVector2Array &p_polygon) {
	if (p_polygon.size() >= 3) {
		append(p_polygon.ptr(), p_polygon.size());
	}
}

void GrassRasterNative::project(const Vector3 &p_a, const Vector3 &p_b, const Vector3 &p_c) {
	// Match _clip_ground_face. The plane clips a triangle to at most four points.
	const Vector3 v[] = { p_a, p_b, p_c };
	const double height[] = { contact(p_a), contact(p_b), contact(p_c) };
	Vector2 footprint[4];
	int count = 0;
	for (int i = 0, last = 2; i < 3; last = i, ++i) {
		const bool keep = height[i] <= 0.0;
		if (keep != (height[last] <= 0.0)) {
			const double t = height[last] / (height[last] - height[i]);
			const Vector3 point = v[last].lerp(v[i], real_t(t));
			footprint[count++] = Vector2(point.x, point.z);
		}
		if (keep) {
			footprint[count++] = Vector2(v[i].x, v[i].z);
		}
	}
	if (count < 3) {
		return;
	}

	// _project_contact expands an edge-on wall only to a single cell.
	double area = 0.0;
	for (int i = 0; i < count; ++i) {
		area += footprint[i].cross(footprint[(i + 1) % count]);
	}
	if (std::abs(area) > 0.00001) {
		append(footprint, count);
		return;
	}
	const Vector2 a = footprint[0];
	Vector2 b = a;
	for (int i = 1; i < count; ++i) {
		if (a.distance_squared_to(footprint[i]) > a.distance_squared_to(b)) {
			b = footprint[i];
		}
	}
	if (a.distance_squared_to(b) < 0.00001) {
		return;
	}
	const Vector2 side = (b - a).orthogonal().normalized() * real_t(spacing) * 0.5f;
	const Vector2 strip[] = { a + side, b + side, b - side, a - side };
	append(strip, 4);
}

bool GrassRasterNative::add_faces(const Transform3D &p_transform, const PackedVector3Array &p_faces) {
	if (spacing <= 0 || p_faces.size() % 3 != 0 || !p_transform.is_finite()) {
		return false;
	}
	if (p_faces.is_empty()) {
		return true;
	}
	const Vector3 *faces = p_faces.ptr();
	AABB local(faces[0], Vector3());
	for (int64_t i = 1; i < p_faces.size(); ++i) {
		local.expand_to(faces[i]);
	}
	const AABB box = p_transform.xform(local);
	if (double(box.size.x) * box.size.z > 4000.0) {
		return true;
	}
	for (int64_t i = 0; i < p_faces.size(); i += 3) {
		project(p_transform.xform(faces[i]), p_transform.xform(faces[i + 1]), p_transform.xform(faces[i + 2]));
	}
	return terrain.usable();
}


bool GrassRasterNative::add_convex(const Transform3D &p_transform, const PackedVector3Array &p_points) {
	if (spacing <= 0 || !p_transform.is_finite()) {
		return false;
	}
	if (p_points.is_empty()) {
		return true;
	}
	// Match _footprints. Keep the single-precision height offsets used by
	// PackedFloat32Array, but subtract and divide them as GDScript scalars.
	std::vector<Vector3> points(p_points.size());
	std::vector<float> heights(p_points.size());
	const Vector3 *local = p_points.ptr();
	AABB box(p_transform.xform(local[0]), Vector3());
	for (size_t i = 0; i < points.size(); ++i) {
		points[i] = p_transform.xform(local[i]);
		box.expand_to(points[i]);
	}
	if (double(box.size.x) * box.size.z > 4000.0) {
		return true;
	}
	PackedVector2Array projected;
	for (size_t i = 0; i < points.size(); ++i) {
		heights[i] = float(contact(points[i]));
		if (heights[i] <= 0) {
			projected.push_back(Vector2(points[i].x, points[i].z));
		}
	}
	if (!terrain.usable()) {
		return false;
	}
	if (projected.is_empty()) {
		return true;
	}
	if (projected.size() < p_points.size()) {
		for (size_t i = 0; i < points.size(); ++i) {
			for (size_t j = i + 1; j < points.size(); ++j) {
				if ((heights[i] <= 0) == (heights[j] <= 0)) {
					continue;
				}
				const double t = heights[i] / (double(heights[i]) - heights[j]);
				if (!std::isfinite(t)) {
					continue;
				}
				const Vector3 v = points[i].lerp(points[j], real_t(t));
				projected.push_back(Vector2(v.x, v.z));
			}
		}
	}
	if (projected.size() >= 3) {
		add_polygon(Geometry2D::get_singleton()->convex_hull(projected));
	}
	return true;
}

Dictionary GrassRasterNative::rasterize(const Vector2 &p_origin, const Vector2i &p_size, int p_page) const {
	Dictionary result;
	if (spacing <= 0 || p_page <= 0 || p_page > 1024 || p_size.x <= 0 || p_size.y <= 0 || !p_origin.is_finite()) {
		return result;
	}
	std::unordered_map<uint64_t, PackedByteArray> pages;
	const auto mark = [&](int start, int end, int row) {
		const uint64_t row_key = uint64_t(row / p_page) << 32;
		const int offset = row % p_page * p_page;
		while (start <= end) {
			auto &page = pages[row_key | uint32_t(start / p_page)];
			if (page.is_empty()) {
				page.resize(p_page * p_page);
				page.fill(0);
			}
			const int x = start % p_page;
			const int length = std::min(p_page - x, end - start + 1);
			std::memset(page.ptrw() + offset + x, 255, length);
			start += length;
		}
	};
	// _fill uses 64-bit scalar arithmetic on 32-bit Godot vectors. Preserve
	// the same order and the inclusive cell at a horizontal edge.
	size_t start = 0;
	for (size_t end : ends) {
		const Vector2 *points = vertices.data() + start;
		const size_t count = end - start;
		start = end;
		double bottom = std::numeric_limits<double>::infinity();
		double top = -bottom;
		for (size_t i = 0; i < count; ++i) {
			bottom = std::min(bottom, double(points[i].y));
			top = std::max(top, double(points[i].y));
		}
		const double first = std::max(0.0, std::trunc((bottom - p_origin.y) / spacing));
		const double last = std::min(double(p_size.y - 1), std::trunc((top - p_origin.y) / spacing));
		if (!(first <= last)) {
			continue;
		}
		for (int row = int(first); row <= int(last); ++row) {
			const double y = p_origin.y + (row + 0.5) * spacing;
			double lo = std::numeric_limits<double>::infinity();
			double hi = -lo;
			for (size_t i = 0; i < count; ++i) {
				const Vector2 &a = points[i];
				const Vector2 &b = points[i + 1 == count ? 0 : i + 1];
				if ((a.y <= y && b.y >= y) || (b.y <= y && a.y >= y)) {
					const double dy = double(b.y) - a.y;
					const double t = std::abs(dy) < 1e-6 ? 0.5 : (y - a.y) / dy;
					const double x = a.x + (double(b.x) - a.x) * t;
					lo = std::min(lo, x);
					hi = std::max(hi, x);
				}
			}
			const double left = std::max(0.0, std::trunc((lo - p_origin.x) / spacing));
			const double right = std::min(double(p_size.x - 1), std::trunc((hi - p_origin.x) / spacing));
			if (left <= right) {
				mark(int(left), int(right), row);
			}
		}
	}
	for (const auto &page : pages) {
		const Vector2i key(int(page.first & 0xffffffffu), int(page.first >> 32));
		result[key] = Image::create_from_data(p_page, p_page, false, Image::FORMAT_R8, page.second);
	}
	return result;
}
