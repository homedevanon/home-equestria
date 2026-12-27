// Closed houses in the show's shape (tools/house_redesign/art/showlook.py, only()): one mesh holds the parts of three houses.
// The fraction of UV2.x * 64 names them: three bits for the houses that have the part (none or all: every one), and the
// fourth for parts that never change sides, such as the door. Each lot shows one house, and half of the lots mirror it.
varying flat int turned;

// 1 when this part stands mirrored. Only vertex() may write a varying.
int house_parts(mat4 model, vec2 paint, inout vec3 vertex, inout vec3 normal) {
	int tag = int(fract(paint.x * 64.0) * 16.0);
	// The offset keeps every lot of the town clear of the rounding step, the two factors keep like houses apart.
	vec2 lot = round(model[3].xz * 10.0 + 0.050);
	int pick = int(fract(dot(lot, vec2(0.182899, 0.133385))) * 6.0);
	int mirrored = (tag & 8) == 0 && pick >= 3 ? 1 : 0;
	int mask = tag & 7;
	if (mask != 0 && ((mask >> (pick % 3)) & 1) == 0) {
		// A part of another house: all its corners meet in one point.
		vertex = vec3(0.0, 1.0, 0.0);
	} else if (mirrored == 1) {
		vertex.x = -vertex.x;
		normal.x = -normal.x;
	}
	return mirrored;
}
